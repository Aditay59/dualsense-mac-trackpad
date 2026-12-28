import Foundation
import AppKit
import IOKit.hid
import ApplicationServices
import Combine

/// Manages Sony DualSense / DualSense Edge connections over both USB and Bluetooth
/// using `IOHIDManager`, handles Bluetooth feature report `0x05` activation to unlock
/// full report `0x31` touchpad + gyro telemetry, feeds `GestureEngine` and `AirMouseEngine`,
/// and updates the DualSense lightbar + 5 player LEDs with battery / charging / AC direct status.
public final class DualSenseManager: ObservableObject {
    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var controllerModel: ControllerModel = .dualSense
    @Published public private(set) var transport: ControllerTransport = .unknown
    @Published public private(set) var battery: BatteryState = .unknown
    @Published public private(set) var macBattery: BatteryState = .unknown
    @Published public private(set) var latestState: DualSenseState?
    @Published public private(set) var activeGesture: ActiveGestureKind = .idle
    @Published public private(set) var reportRateHz: Int = 0
    @Published public private(set) var lastReportID: UInt8 = 0
    @Published public private(set) var lastReportLength: Int = 0
    @Published public private(set) var rawHexPreview: String = "Waiting for controller…"
    @Published public private(set) var statusMessage: String = "Connect DualSense via USB or Bluetooth"
    @Published public private(set) var lastClickDebug: String = "No click yet"
    @Published public private(set) var keyboardFocusDebug: String = "Idle"
    @Published public private(set) var currentLEDColor: (r: UInt8, g: UInt8, b: UInt8) = (18, 120, 255)
    @Published public private(set) var airMouseActiveNow: Bool = false
    @Published public private(set) var gyroCalibrated: Bool = false

    public let settings: AppSettings
    public let keyboardController = VirtualKeyboardController()
    private var keyboardPanel: VirtualKeyboardPanelController?

    private var manager: IOHIDManager?
    private var activeDevice: IOHIDDevice?
    private let inputBufferCapacity = 128
    private let inputBuffer: UnsafeMutablePointer<UInt8>
    private var btSequence: UInt8 = 0
    private var btUnlockAttempted: Bool = false

    private let gestureEngine: GestureEngine
    private let airMouseEngine: AirMouseEngine
    private let eventInjector: MacEventInjector
    private var tickTimer: Timer?
    private var ledTimer: Timer?
    private var macBatteryTimer: Timer?
    private var settingsCancellable: AnyCancellable?

    // Throttled UI publish & LED state (zero SwiftUI churn when popover/settings are closed!)
    private var visibleUICount: Int = 0
    private var lastUIPublishTime: TimeInterval = 0
    private var reportCounter: Int = 0
    private var rateWindowStart: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var lastSentLED: (r: UInt8, g: UInt8, b: UInt8, player: UInt8?)?
    private var pulsePhase: Double = 0
    private var isLEDPulseNeeded: Bool = false
    private var prevButtonStates: [String: Bool] = [:]
    private var heldButtonActions: [String: ControllerButtonAction] = [:]
    private var dpadNextRepeatTime: [String: TimeInterval] = [:]
    private var l1CircleHoldStartTime: TimeInterval?
    private var l1CircleQuitFired: Bool = false
    private var leftHoldSources: Set<String> = []
    private var rightHoldSources: Set<String> = []
    private var middleHoldSources: Set<String> = []
    private var dismissedForCurrentTextFocus: Bool = false
    private var wasTextFieldFocused: Bool = false
    private var openedManually: Bool = false
    private var lastFocusedFieldFrame: CGRect?
    private var lastFocusedAppPID: pid_t = 0
    private var enabledAXManualForPIDs: Set<pid_t> = []
    private var enabledAXEnhancedForPIDs: Set<pid_t> = []
    private var spotlightOpenViaToggle: Bool = false
    private var spotlightOpenedAt: TimeInterval = 0
    private var focusCheckTimer: Timer?

    /// Tracks whether any SwiftUI view (menu bar popover or Settings window) is currently onscreen.
    /// When 0, high-frequency `@Published` UI mutations are skipped for near-zero idle CPU usage.
    public func setUISurfaceVisible(_ visible: Bool) {
        if visible {
            visibleUICount += 1
            if let s = latestState {
                latestState = s
            }
        } else {
            visibleUICount = max(0, visibleUICount - 1)
        }
    }

    public init(settings: AppSettings) {
        self.settings = settings
        self.inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: inputBufferCapacity)
        self.inputBuffer.initialize(repeating: 0, count: inputBufferCapacity)
        self.gestureEngine = GestureEngine(configuration: settings.gestureConfiguration)
        self.airMouseEngine = AirMouseEngine(configuration: settings.airMouseConfiguration)
        self.keyboardController.repeatInterval = self.settings.virtualKeyboardRepeatRate
        self.keyboardController.allowL2CopyPasteChords = settings.l2CopyPasteChordsEnabled
        self.eventInjector = MacEventInjector()

        settingsCancellable = settings.objectWillChange.sink { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.gestureEngine.configuration = self.settings.gestureConfiguration
                self.airMouseEngine.configuration = self.settings.airMouseConfiguration
                self.keyboardController.repeatInterval = self.settings.virtualKeyboardRepeatRate
                self.keyboardController.allowL2CopyPasteChords = self.settings.l2CopyPasteChordsEnabled
                self.keyboardPanel?.updatePosition(mode: self.settings.virtualKeyboardPosition, avoidRect: self.lastFocusedFieldFrame)
                self.lastSentLED = nil
                self.updateLEDStatus(force: true)
                self.refreshBackgroundTimers()
                if !self.settings.isEnabled {
                    self.activeGesture = .paused
                    self.airMouseActiveNow = false
                    self.eventInjector.stopMomentum()
                    self.eventInjector.endAppSwitcher()
                    self.setVirtualKeyboardVisible(false)
                } else if !self.settings.virtualKeyboardEnabled && self.keyboardController.isVisible {
                    self.setVirtualKeyboardVisible(false)
                }
            }
        }
    }

    deinit {
        stop()
        inputBuffer.deinitialize(count: inputBufferCapacity)
        inputBuffer.deallocate()
    }

    public func start() {
        guard manager == nil else { return }

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [[String: Any]] = [
            [
                kIOHIDVendorIDKey as String: DualSenseReportParser.sonyVendorID,
                kIOHIDProductIDKey as String: DualSenseReportParser.dualSenseProductID
            ],
            [
                kIOHIDVendorIDKey as String: DualSenseReportParser.sonyVendorID,
                kIOHIDProductIDKey as String: DualSenseReportParser.dualSenseEdgeProductID
            ]
        ]
        IOHIDManagerSetDeviceMatchingMultiple(mgr, matching as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let this = Unmanaged<DualSenseManager>.fromOpaque(ctx).takeUnretainedValue()
            this.handleDeviceConnected(device)
        }, context)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let this = Unmanaged<DualSenseManager>.fromOpaque(ctx).takeUnretainedValue()
            this.handleDeviceDisconnected(device)
        }, context)

        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        if openResult != kIOReturnSuccess {
            DispatchQueue.main.async { [weak self] in
                self?.statusMessage = "HID open error (\(openResult)). Check Input Monitoring."
            }
        }
        self.manager = mgr

        // Poll Mac's internal battery & Direct AC status every 15 seconds with generous coalescing
        self.macBattery = MacPowerMonitor.currentBatteryState()
        let powerTimer = Timer(timeInterval: 15.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.visibleUICount > 0 || (self.isConnected && self.settings.batteryLEDSource == .mac && self.settings.lightbarMode == .batteryAndPower) else {
                return
            }
            let latest = MacPowerMonitor.currentBatteryState()
            if latest != self.macBattery {
                self.macBattery = latest
                self.updateLEDStatus(force: true)
                self.refreshBackgroundTimers()
            }
        }
        powerTimer.tolerance = 5.0
        RunLoop.main.add(powerTimer, forMode: .common)
        macBatteryTimer = powerTimer

        refreshBackgroundTimers()
    }

    /// Starts/stops/tunes background timers dynamically so idle CPU stays near 0%
    /// while keeping every active feature fully responsive.
    private func refreshBackgroundTimers() {
        // 1. Tick timer: only run fast (50 ms) when double-tap Smart Zoom is enabled;
        //    otherwise run at 1.0 s solely for Hz readout (and skip publishing when UI is closed).
        tickTimer?.invalidate()
        let tickInterval: TimeInterval = (isConnected && settings.isEnabled && settings.twoFingerDoubleTapSmartZoom) ? 0.05 : 1.0
        if isConnected {
            let tick = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if self.settings.twoFingerDoubleTapSmartZoom {
                    let actions = self.gestureEngine.tick(now: now)
                    for action in actions {
                        self.eventInjector.execute(action, config: self.gestureEngine.configuration, momentumVelocity: self.gestureEngine.lastScrollVelocity)
                        if action == .rightClick { self.lastClickDebug = "Right (2F Tap)" }
                    }
                }
                if now - self.rateWindowStart >= 1.0 {
                    let hz = self.reportCounter
                    self.reportCounter = 0
                    self.rateWindowStart = now
                    if self.visibleUICount > 0 && abs(self.reportRateHz - hz) >= 2 {
                        self.reportRateHz = hz
                    }
                }
            }
            tick.tolerance = tickInterval * 0.25
            RunLoop.main.add(tick, forMode: .common)
            tickTimer = tick
        } else {
            tickTimer = nil
        }

        // 2. LED pulse timer: ONLY runs when the active LED state actually breathes/pulses
        //    (charging, low battery <25%, or fault). Static colors (AC/Full/Normal) use 0 Hz!
        ledTimer?.invalidate()
        let needsPulse: Bool
        if isConnected && settings.lightbarMode == .batteryAndPower {
            switch activeLEDBattery {
            case .charging, .fault: needsPulse = true
            case .discharging(let p): needsPulse = (p < 25)
            case .fullAC, .unknown: needsPulse = false
            }
        } else {
            needsPulse = false
        }
        isLEDPulseNeeded = needsPulse
        if needsPulse {
            let led = Timer(timeInterval: 0.22, repeats: true) { [weak self] _ in
                guard let self, self.isConnected else { return }
                self.pulsePhase += 0.55
                self.updateLEDStatus(force: false)
            }
            led.tolerance = 0.05
            RunLoop.main.add(led, forMode: .common)
            ledTimer = led
        } else {
            ledTimer = nil
        }

        // 3. AX Focus watcher: ONLY runs when connected + enabled + Auto-open is ON.
        //    Clicks/taps still trigger immediate focus checks, so 0.75 s background interval
        //    gives instant response with 4.5× fewer cross-process AX IPC wakeups!
        focusCheckTimer?.invalidate()
        if isConnected && settings.isEnabled && settings.virtualKeyboardEnabled && settings.virtualKeyboardAutoOpen {
            let focusTimer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
                self?.checkFocusedTextInput()
            }
            focusTimer.tolerance = 0.18
            RunLoop.main.add(focusTimer, forMode: .common)
            focusCheckTimer = focusTimer
        } else {
            focusCheckTimer = nil
        }
    }

    public func stop() {
        tickTimer?.invalidate()
        tickTimer = nil
        ledTimer?.invalidate()
        ledTimer = nil
        macBatteryTimer?.invalidate()
        macBatteryTimer = nil
        focusCheckTimer?.invalidate()
        focusCheckTimer = nil
        eventInjector.stopMomentum()

        if let device = activeDevice {
            IOHIDDeviceRegisterInputReportCallback(device, inputBuffer, inputBufferCapacity, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            activeDevice = nil
        }

        if let mgr = manager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
    }

    public func calibrateGyro() {
        airMouseEngine.requestCalibration()
        gyroCalibrated = false
    }

    public func toggleVirtualKeyboard(syncingEdgesFrom state: DualSenseState? = nil) {
        guard settings.virtualKeyboardEnabled else {
            setVirtualKeyboardVisible(false)
            return
        }
        let willShow = !keyboardController.isVisible
        openedManually = willShow
        setVirtualKeyboardVisible(willShow, syncingEdgesFrom: state ?? latestState)
    }

    public func setVirtualKeyboardVisible(_ visible: Bool, syncingEdgesFrom state: DualSenseState? = nil, avoidRect: CGRect? = nil) {
        if !visible {
            openedManually = false
        }
        if visible {
            // Release any held synthetic mouse buttons so typing starts cleanly
            for src in Array(leftHoldSources) { releaseMouseHold(.left, source: src) }
            for src in Array(rightHoldSources) { releaseMouseHold(.right, source: src) }
            for src in Array(middleHoldSources) { releaseMouseHold(.middle, source: src) }
            keyboardController.show(syncingEdgesFrom: state)
        } else {
            keyboardController.hide()
        }

        let posMode = settings.virtualKeyboardPosition
        let targetAvoid = avoidRect ?? (visible ? focusedTextInputInfo()?.frame : nil)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.keyboardPanel == nil {
                self.keyboardPanel = VirtualKeyboardPanelController(
                    controller: self.keyboardController,
                    onKeyOutput: { [weak self] output in
                        self?.executeKeyboardOutput(output)
                    }
                )
            }
            self.keyboardPanel?.setVisible(visible, positionMode: posMode, avoidRect: targetAvoid)
        }
    }

    private func executeKeyboardOutput(_ output: KeyboardOutput) {
        switch output {
        case .text(let str):
            eventInjector.typeText(str)
            activeGesture = .keyboard
        case .space:
            eventInjector.pressSpace()
            activeGesture = .keyboard
        case .backspace:
            eventInjector.pressBackspace()
            activeGesture = .keyboard
        case .enter:
            eventInjector.pressReturn()
            if settings.virtualKeyboardAutoCloseOnReturn {
                // PS5-native feel: R2 ("Done / Return") submits and dismisses cleanly
                dismissedForCurrentTextFocus = true
                spotlightOpenViaToggle = false
                setVirtualKeyboardVisible(false)
                activeGesture = .idle
            } else {
                activeGesture = .keyboard
            }
        case .close:
            dismissedForCurrentTextFocus = true
            spotlightOpenViaToggle = false
            setVirtualKeyboardVisible(false)
            activeGesture = .idle
        }
    }

    /// Checks onscreen windows directly via WindowServer so Spotlight is detected accurately
    /// (macOS Spotlight is an overlay panel and is NOT reported as `frontmostApplication`).
    private func isSpotlightVisibleOnScreen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for win in list {
            let owner = (win[kCGWindowOwnerName as String] as? String ?? "").lowercased()
            let title = (win[kCGWindowName as String] as? String ?? "").lowercased()
            guard owner.contains("spotlight") || title.contains("spotlight") else { continue }
            if let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let width = bounds["Width"] as? Double,
               let height = bounds["Height"] as? Double,
               width > 180 && height > 24 {
                return true
            }
        }
        return false
    }

    /// Reliably toggles macOS Spotlight via native `⌘Space` on `.hidSystemState` and
    /// re-syncs the PS5 keyboard to Spotlight's ACTUAL WindowServer visibility 220 ms later
    /// so Spotlight and the keyboard can NEVER drift out of phase or invert!
    private func toggleSpotlightAction(state: DualSenseState) {
        let wasVisible = spotlightOpenViaToggle || isSpotlightVisibleOnScreen()
        eventInjector.toggleSpotlightNative()

        if wasVisible {
            spotlightOpenViaToggle = false
            setVirtualKeyboardVisible(false)
            activeGesture = .idle
            lastClickDebug = "Spotlight Closed (△)"
        } else {
            spotlightOpenViaToggle = true
            spotlightOpenedAt = ProcessInfo.processInfo.systemUptime
            activeGesture = .spotlight
            lastClickDebug = "Spotlight Opened (△)"
            if settings.virtualKeyboardEnabled && settings.virtualKeyboardAutoOpen {
                dismissedForCurrentTextFocus = false
                setVirtualKeyboardVisible(true, syncingEdgesFrom: state)
            }
        }

        // Post-toggle WindowServer reconciliation: guarantees keyboard state always matches
        // Spotlight's real onscreen state even if user previously toggled it via Mac keyboard
        // or moved/clicked the cursor.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self else { return }
            let nowOpen = self.isSpotlightVisibleOnScreen()
            self.spotlightOpenViaToggle = nowOpen
            if nowOpen {
                if self.settings.virtualKeyboardEnabled && self.settings.virtualKeyboardAutoOpen && !self.keyboardController.isVisible {
                    self.dismissedForCurrentTextFocus = false
                    self.setVirtualKeyboardVisible(true, syncingEdgesFrom: self.latestState)
                }
            } else if !self.openedManually && self.keyboardController.isVisible {
                // Only auto-hide if no other text field is actively focused
                if !(self.focusedTextInputInfo()?.isText ?? false) {
                    self.setVirtualKeyboardVisible(false)
                    self.activeGesture = .idle
                }
            }
        }
    }

    private func scheduleImmediateFocusCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            self?.checkFocusedTextInput()
        }
    }

    private func enableChromiumAccessibilityIfNeeded(for frontApp: NSRunningApplication, escalateToEnhanced: Bool) {
        let pid = frontApp.processIdentifier
        let bundleID = (frontApp.bundleIdentifier ?? "").lowercased()
        // Never mutate AX flags on our own process or core macOS system apps
        if pid == ProcessInfo.processInfo.processIdentifier ||
            bundleID == "com.apple.finder" ||
            bundleID == "com.apple.spotlight" ||
            bundleID == "com.apple.loginwindow" ||
            bundleID == "com.apple.systempreferences" ||
            bundleID == "com.apple.dock" {
            return
        }

        // Prevent unbounded PID cache growth over long uptimes
        if enabledAXManualForPIDs.count > 128 { enabledAXManualForPIDs.removeAll() }
        if enabledAXEnhancedForPIDs.count > 128 { enabledAXEnhancedForPIDs.removeAll() }

        let appElement = AXUIElementCreateApplication(pid)
        if !enabledAXManualForPIDs.contains(pid) {
            enabledAXManualForPIDs.insert(pid)
            // Standard macOS hint so Electron/Chromium expose web DOM focus instead of "AXWindow".
            _ = AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        if escalateToEnhanced && !enabledAXEnhancedForPIDs.contains(pid) {
            enabledAXEnhancedForPIDs.insert(pid)
            // Secondary hint required by Chrome/Brave/Spotify/webviews to expose live <input>/<textarea> focus.
            _ = AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    private func isEditableAXElement(_ element: AXUIElement) -> (isEditable: Bool, role: String) {
        var roleValue: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
        let role = roleValue as? String ?? "Unknown"

        var subroleValue: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleValue)
        let subrole = subroleValue as? String ?? ""

        let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSecureTextField"]
        let textSubroles: Set<String> = ["AXSearchField", "AXSecureTextField"]
        if textRoles.contains(role) || textSubroles.contains(subrole) {
            return (true, role)
        }

        // Check explicit AXEditable attribute (used by WebKit / Chromium contenteditable nodes)
        var editableValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editableValue) == .success,
           let flag = editableValue as? Bool, flag {
            return (true, role)
        }

        // Exclude non-text controls whose AXValue can also be settable (sliders, checkboxes, etc.)
        let nonTextRoles: Set<String> = ["AXSlider", "AXScrollBar", "AXCheckBox", "AXRadioButton", "AXButton", "AXWindow", "AXMenu", "AXMenuItem", "AXToolbar"]
        if !nonTextRoles.contains(role) {
            var isValueSettable = DarwinBoolean(false)
            let canSetValue = (AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &isValueSettable) == .success) && isValueSettable.boolValue
            if canSetValue {
                var selRange: CFTypeRef?
                var placeholder: CFTypeRef?
                var insertionLine: CFTypeRef?
                let hasTextRange = (AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selRange) == .success)
                let hasPlaceholder = (AXUIElementCopyAttributeValue(element, kAXPlaceholderValueAttribute as CFString, &placeholder) == .success)
                let hasInsertionLine = (AXUIElementCopyAttributeValue(element, "AXInsertionPointLineNumber" as CFString, &insertionLine) == .success)
                if hasTextRange || hasPlaceholder || hasInsertionLine {
                    return (true, role)
                }
            }
        }

        return (false, role)
    }

    private func focusedTextInputInfo() -> (isText: Bool, frame: CGRect?, role: String)? {
        guard AXIsProcessTrusted() else { return nil }
        let frontApp = NSWorkspace.shared.frontmostApplication
        if let frontApp {
            enableChromiumAccessibilityIfNeeded(for: frontApp, escalateToEnhanced: false)
        }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue)

        var targetElement: AXUIElement?
        if status == .success, let focused = focusedValue, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            targetElement = unsafeDowncast(focused, to: AXUIElement.self)
        } else if let frontApp {
            let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
            var appFocused: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &appFocused) == .success,
               let focused = appFocused,
               CFGetTypeID(focused) == AXUIElementGetTypeID() {
                targetElement = unsafeDowncast(focused, to: AXUIElement.self)
            }
        }

        guard var current = targetElement else { return (false, nil, "None") }

        // Check focused element and walk up to 2 parents (web/Electron contenteditable wrappers)
        var detectedRole = "Unknown"
        for depth in 0..<3 {
            let check = isEditableAXElement(current)
            if depth == 0 { detectedRole = check.role }
            if check.isEditable {
                let frame = readAXFrame(element: current) ?? readAXParentFrame(element: current)
                return (true, frame, check.role)
            }
            var parentVal: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentVal) == .success,
                  let parent = parentVal,
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else {
                break
            }
            current = unsafeDowncast(parent, to: AXUIElement.self)
        }

        // If browser/Electron still returned a container shell, escalate to AXEnhancedUserInterface once
        if let frontApp, detectedRole == "AXWindow" || detectedRole == "AXWebArea" || detectedRole == "AXGroup" {
            enableChromiumAccessibilityIfNeeded(for: frontApp, escalateToEnhanced: true)
        }

        return (false, nil, detectedRole)
    }

    private func readAXFrame(element: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let posRef = posVal, let sizeRef = sizeVal,
              CFGetTypeID(posRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        let axPos = unsafeDowncast(posRef, to: AXValue.self)
        let axSize = unsafeDowncast(sizeRef, to: AXValue.self)
        guard AXValueGetValue(axPos, .cgPoint, &pt),
              AXValueGetValue(axSize, .cgSize, &sz),
              sz.width > 0 && sz.height > 0 else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    private func readAXParentFrame(element: AXUIElement) -> CGRect? {
        var parentVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parentVal) == .success,
              let parent = parentVal,
              CFGetTypeID(parent) == AXUIElementGetTypeID() else {
            return nil
        }
        return readAXFrame(element: unsafeDowncast(parent, to: AXUIElement.self))
    }

    private func checkFocusedTextInput() {
        guard AXIsProcessTrusted() else {
            if keyboardFocusDebug != "Needs Accessibility" {
                keyboardFocusDebug = "Needs Accessibility"
            }
            return
        }
        // Sync Spotlight toggle flag cleanly against real WindowServer visibility
        // (allow 0.8 s grace after pressing △ so macOS has time to show Spotlight's panel).
        let now = ProcessInfo.processInfo.systemUptime
        let spotlightVisible = isSpotlightVisibleOnScreen()
        if spotlightOpenViaToggle && !spotlightVisible && (now - spotlightOpenedAt) > 0.8 {
            spotlightOpenViaToggle = false
        }

        guard isConnected, settings.isEnabled, settings.virtualKeyboardEnabled, settings.virtualKeyboardAutoOpen else {
            if keyboardFocusDebug != (settings.virtualKeyboardEnabled ? "Auto-open Off" : "Keyboard Off") {
                keyboardFocusDebug = settings.virtualKeyboardEnabled ? "Auto-open Off" : "Keyboard Off"
            }
            wasTextFieldFocused = false
            dismissedForCurrentTextFocus = false
            lastFocusedFieldFrame = nil
            return
        }

        let info = focusedTextInputInfo()
        let isFocused = info?.isText ?? false
        let frame = info?.frame
        let role = info?.role ?? "None"
        let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let appChanged = (lastFocusedAppPID != 0 && currentPID != lastFocusedAppPID)
        lastFocusedAppPID = currentPID

        if isFocused {
            let desc = frame.map { "\(role) (\(Int($0.origin.x)), \(Int($0.origin.y)), \(Int($0.width))×\(Int($0.height)))" } ?? role
            if keyboardFocusDebug != desc { keyboardFocusDebug = desc }
        } else if keyboardFocusDebug != "None (\(role))" {
            keyboardFocusDebug = "None (\(role))"
        }

        // Switching apps ALWAYS clears dismissal state so clicking a text field in the new app works immediately
        if appChanged {
            dismissedForCurrentTextFocus = false
            lastFocusedFieldFrame = nil
            if !isFocused && !spotlightOpenViaToggle && !openedManually && keyboardController.isVisible {
                setVirtualKeyboardVisible(false)
            }
        }

        // Check if user moved to a different text field inside the same app
        let frameChanged: Bool
        if let f = frame, let prev = lastFocusedFieldFrame {
            frameChanged = abs(f.midY - prev.midY) > 36 || abs(f.midX - prev.midX) > 36
        } else {
            frameChanged = (frame != nil) != (lastFocusedFieldFrame != nil)
        }

        if isFocused {
            if !wasTextFieldFocused || frameChanged || appChanged {
                dismissedForCurrentTextFocus = false
            }
            if !dismissedForCurrentTextFocus {
                if !keyboardController.isVisible {
                    setVirtualKeyboardVisible(true, syncingEdgesFrom: latestState, avoidRect: frame)
                } else {
                    let mode = settings.virtualKeyboardPosition
                    DispatchQueue.main.async { [weak self] in
                        self?.keyboardPanel?.updatePosition(mode: mode, avoidRect: frame)
                    }
                }
            }
            lastFocusedFieldFrame = frame
        } else if !spotlightOpenViaToggle && !openedManually {
            dismissedForCurrentTextFocus = false
            lastFocusedFieldFrame = nil
            if keyboardController.isVisible {
                setVirtualKeyboardVisible(false)
            }
        }
        wasTextFieldFocused = isFocused
    }

    public func resetGestureEngine() {
        eventInjector.stopMomentum()
        eventInjector.endAppSwitcher()
        setVirtualKeyboardVisible(false)
        gestureEngine.reset()
        airMouseEngine.reset()
        activeGesture = settings.isEnabled ? .idle : .paused
    }

    private func handleDeviceConnected(_ device: IOHIDDevice) {
        if activeDevice != nil { return }

        let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            DispatchQueue.main.async { [weak self] in
                self?.statusMessage = "Could not open controller (code \(openResult)). Check Input Monitoring."
            }
            return
        }

        let pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let transportRaw = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? "").lowercased()
        let detectedTransport: ControllerTransport = transportRaw.contains("bluetooth") ? .bluetooth : (transportRaw.contains("usb") ? .usb : .unknown)
        let model: ControllerModel = (pid == DualSenseReportParser.dualSenseEdgeProductID) ? .dualSenseEdge : .dualSense

        activeDevice = device
        btUnlockAttempted = false
        lastSentLED = nil
        prevButtonStates.removeAll()
        heldButtonActions.removeAll()
        dpadNextRepeatTime.removeAll()
        l1CircleHoldStartTime = nil
        l1CircleQuitFired = false
        leftHoldSources.removeAll()
        rightHoldSources.removeAll()
        middleHoldSources.removeAll()
        gestureEngine.reset()
        airMouseEngine.reset()
        airMouseEngine.requestCalibration()

        if detectedTransport == .bluetooth {
            requestBluetoothFullReports(device: device)
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        // CRITICAL: Schedule in `commonModes` (NOT `defaultMode`) so HID reports keep streaming
        // during AppKit modal tracking loops (dragging NSSlider, menus, scrollbars, popovers)!
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputReportCallback(
            device,
            inputBuffer,
            inputBufferCapacity,
            { ctx, _, _, _, reportID, reportPtr, reportLength in
                guard let ctx else { return }
                let this = Unmanaged<DualSenseManager>.fromOpaque(ctx).takeUnretainedValue()
                guard reportLength > 0 && reportLength <= this.inputBufferCapacity else { return }
                let bytes = Array(UnsafeBufferPointer(start: reportPtr, count: reportLength))
                this.handleInputReport(reportID: UInt8(truncatingIfNeeded: reportID), bytes: bytes)
            },
            context
        )

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isConnected = true
            self.controllerModel = model
            self.transport = detectedTransport
            self.statusMessage = "Connected via \(detectedTransport.rawValue)"
            self.activeGesture = self.settings.isEnabled ? .idle : .paused
            self.updateLEDStatus(force: true)
            self.refreshBackgroundTimers()
        }
    }

    private func handleDeviceDisconnected(_ device: IOHIDDevice) {
        guard let active = activeDevice, CFEqual(active, device) else { return }
        // Safely unregister callback & unschedule BEFORE closing device to prevent any in-flight crash
        IOHIDDeviceRegisterInputReportCallback(active, inputBuffer, inputBufferCapacity, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(active, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(active, IOOptionBits(kIOHIDOptionsTypeNone))
        activeDevice = nil
        lastSentLED = nil
        prevButtonStates.removeAll()
        heldButtonActions.removeAll()
        dpadNextRepeatTime.removeAll()
        l1CircleHoldStartTime = nil
        l1CircleQuitFired = false
        leftHoldSources.removeAll()
        rightHoldSources.removeAll()
        middleHoldSources.removeAll()
        enabledAXManualForPIDs.removeAll()
        enabledAXEnhancedForPIDs.removeAll()
        eventInjector.stopMomentum()
        eventInjector.endAppSwitcher()
        setVirtualKeyboardVisible(false)
        gestureEngine.reset()
        airMouseEngine.reset()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isConnected = false
            self.transport = .unknown
            self.battery = .unknown
            self.latestState = nil
            self.reportRateHz = 0
            self.activeGesture = .idle
            self.airMouseActiveNow = false
            self.statusMessage = "Controller disconnected"
            self.refreshBackgroundTimers()
        }
    }

    private func requestBluetoothFullReports(device: IOHIDDevice) {
        guard !btUnlockAttempted else { return }
        btUnlockAttempted = true
        var featureBuf = [UInt8](repeating: 0, count: 41)
        featureBuf[0] = 0x05
        var length: CFIndex = featureBuf.count
        _ = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0x05, &featureBuf, &length)
    }

    private func handleInputReport(reportID: UInt8, bytes: [UInt8]) {
        let now = ProcessInfo.processInfo.systemUptime
        reportCounter += 1

        if DualSenseReportParser.isShortBluetoothReport(bytes: bytes, transport: transport),
           let device = activeDevice {
            requestBluetoothFullReports(device: device)
            return
        }

        guard let state = DualSenseReportParser.parse(bytes: bytes, transport: transport, timestamp: now) else {
            return
        }

        let touchpadActions = gestureEngine.process(state: state, isEnabled: settings.isEnabled)
        for action in touchpadActions {
            switch action {
            case .togglePause:
                settings.isEnabled.toggle()
            case .leftMouseDown:
                acquireMouseHold(.left, source: "pad")
                self.lastClickDebug = "Left Down (Pad)"
            case .leftMouseUp:
                releaseMouseHold(.left, source: "pad")
                scheduleImmediateFocusCheck()
            case .rightMouseDown:
                acquireMouseHold(.right, source: "pad")
                self.lastClickDebug = "Right Down (Pad)"
            case .rightMouseUp:
                releaseMouseHold(.right, source: "pad")
            case .leftClick:
                self.lastClickDebug = "Left (1F Tap)"
                eventInjector.execute(action, config: gestureEngine.configuration, momentumVelocity: gestureEngine.lastScrollVelocity)
                scheduleImmediateFocusCheck()
            case .rightClick:
                self.lastClickDebug = "Right (2F Tap)"
                eventInjector.execute(action, config: gestureEngine.configuration, momentumVelocity: gestureEngine.lastScrollVelocity)
            default:
                eventInjector.execute(
                    action,
                    config: gestureEngine.configuration,
                    momentumVelocity: gestureEngine.lastScrollVelocity
                )
            }
        }

        // Air Gesture (Gyroscope Pointer) yields whenever any finger is touching the pad
        let touchpadActive = !state.activeTouches.isEmpty
        var gyroMoved = false
        if settings.isEnabled,
           let airAction = airMouseEngine.process(state: state, touchpadIsActive: touchpadActive) {
            eventInjector.execute(
                airAction,
                config: gestureEngine.configuration,
                momentumVelocity: (0, 0)
            )
            gyroMoved = true
        }

        // Custom Face, Shoulder & D-Pad Mappings:
        // When the PS5 On-Screen Keyboard is open, capture buttons/D-Pad/L-Stick for typing.
        if settings.isEnabled && settings.virtualKeyboardEnabled && keyboardController.isVisible {
            eventInjector.endAppSwitcher()
            let triWasPressed = prevButtonStates["triangle"] ?? false
            let sqWasPressed = prevButtonStates["square"] ?? false
            let copyChord = settings.l2CopyPasteChordsEnabled && state.l2Button && state.squareButton
            let pasteChord = settings.l2CopyPasteChordsEnabled && state.l2Button && state.triangleButton

            if copyChord && !sqWasPressed {
                eventInjector.execute(.copySelection, config: gestureEngine.configuration, momentumVelocity: (0, 0))
                activeGesture = .copy
                lastClickDebug = "Copy (L2 + □)"
                _ = keyboardController.process(state: state)
                syncIdleButtonEdges(state: state)
            } else if pasteChord && !triWasPressed {
                eventInjector.execute(.pasteSelection, config: gestureEngine.configuration, momentumVelocity: (0, 0))
                activeGesture = .paste
                lastClickDebug = "Paste (L2 + △)"
                _ = keyboardController.process(state: state)
                syncIdleButtonEdges(state: state)
            } else if settings.triangleAction == .spotlight && !state.l2Button && state.triangleButton && !triWasPressed {
                // Pressing bare Triangle ALWAYS toggles Spotlight + syncs keyboard cleanly!
                toggleSpotlightAction(state: state)
                syncIdleButtonEdges(state: state)
            } else if copyChord || pasteChord {
                // Hold suppression: avoid re-firing Copy/Paste/Backspace/Spotlight while chord stays held
                _ = keyboardController.process(state: state)
                syncIdleButtonEdges(state: state)
            } else {
                var kbState = state
                if settings.triangleAction == .spotlight {
                    // Suppress Triangle -> Space while Triangle is mapped to Spotlight
                    kbState = DualSenseState(
                        reportID: state.reportID,
                        transport: state.transport,
                        touch0: state.touch0,
                        touch1: state.touch1,
                        touchpadButton: state.touchpadButton,
                        muteButton: state.muteButton,
                        psButton: state.psButton,
                        l1Button: state.l1Button,
                        r1Button: state.r1Button,
                        l2Value: state.l2Value,
                        r2Value: state.r2Value,
                        l2Button: state.l2Button,
                        r2Button: state.r2Button,
                        createButton: state.createButton,
                        optionsButton: state.optionsButton,
                        dpadUp: state.dpadUp,
                        dpadDown: state.dpadDown,
                        dpadLeft: state.dpadLeft,
                        dpadRight: state.dpadRight,
                        leftStickX: state.leftStickX,
                        leftStickY: state.leftStickY,
                        squareButton: state.squareButton,
                        crossButton: state.crossButton,
                        circleButton: state.circleButton,
                        triangleButton: false,
                        gyro: state.gyro,
                        accel: state.accel,
                        battery: state.battery,
                        timestamp: state.timestamp
                    )
                }
                let outputs = keyboardController.process(state: kbState)
                for out in outputs {
                    executeKeyboardOutput(out)
                }
                // Keep button edge trackers synced so closing the keyboard never triggers stale actions
                syncIdleButtonEdges(state: state)
            }
        } else {
            let mappingActive = settings.isEnabled && (
                settings.buttonMappingScope == .always || settings.airMouseEnabled
            )
            processButtonMappings(state: state, mappingActive: mappingActive)
            processDpadMediaControls(state: state, mappingActive: mappingActive)
        }

        let batteryChanged = (self.battery != state.battery)
        if batteryChanged {
            self.battery = state.battery
            updateLEDStatus(force: true)
            refreshBackgroundTimers()
        }

        // Only mutate `@Published` UI state when a SwiftUI popover/window is actually open!
        // Saves ~80-90% idle CPU & battery while keeping HID input at full 250-1000 Hz.
        if visibleUICount > 0 && (now - lastUIPublishTime >= 0.05 || !touchpadActions.isEmpty) {
            lastUIPublishTime = now
            let gesture: ActiveGestureKind
            if !settings.isEnabled {
                gesture = .paused
            } else if gyroMoved {
                gesture = .airMouse
            } else {
                gesture = gestureEngine.activeGesture
            }

            if self.latestState != state { self.latestState = state }
            if self.activeGesture != gesture { self.activeGesture = gesture }
            if self.airMouseActiveNow != gyroMoved { self.airMouseActiveNow = gyroMoved }
            if self.gyroCalibrated != airMouseEngine.isCalibrated { self.gyroCalibrated = airMouseEngine.isCalibrated }
            if self.transport != state.transport { self.transport = state.transport }
            if self.lastReportID != reportID { self.lastReportID = reportID }
            if self.lastReportLength != bytes.count { self.lastReportLength = bytes.count }
        }
    }

    // MARK: - Custom Controller Button Mappings

    private func processButtonMappings(state: DualSenseState, mappingActive: Bool) {
        // Safe Quit App chord: Hold L1 + hold Circle (◯) for 0.65 s = ⌘Q.
        // Deliberate long-hold prevents accidentally quitting apps!
        let consumedCircleForQuit = settings.l1QuitAppChordEnabled && state.l1Button && state.circleButton
        if consumedCircleForQuit {
            if let start = l1CircleHoldStartTime {
                if !l1CircleQuitFired && (state.timestamp - start) >= 0.65 {
                    l1CircleQuitFired = true
                    eventInjector.execute(.quitApp, config: gestureEngine.configuration, momentumVelocity: (0, 0))
                    activeGesture = .quitApp
                    lastClickDebug = "Quit App (L1 + hold ◯)"
                }
            } else {
                l1CircleHoldStartTime = state.timestamp
                l1CircleQuitFired = false
            }
            prevButtonStates["circle"] = true
        } else {
            l1CircleHoldStartTime = nil
            l1CircleQuitFired = false
        }

        // Safer intentional confirmation chord: Hold R1 + press Circle (◯) closes active tab/window (⌘W).
        // Index on R1 + thumb on ◯ requires two distinct fingers so accidental bumps can't close tabs!
        let circleWasPressed = prevButtonStates["circle"] ?? false
        let consumedCircleForChord = settings.r2CloseTabChordEnabled && state.r1Button && state.circleButton && !state.l1Button
        if consumedCircleForChord && !circleWasPressed {
            eventInjector.execute(.closeTab, config: gestureEngine.configuration, momentumVelocity: (0, 0))
            activeGesture = .closeTab
            lastClickDebug = "Close Tab (R1 + ◯)"
            prevButtonStates["circle"] = true
        }

        // Safe Copy / Paste chords: Hold L2 + Square (□) = ⌘C, Hold L2 + Triangle (△) = ⌘V.
        // Skips bare Square (Keyboard) and Triangle (Spotlight) while held so nothing conflicts!
        let squareWasPressed = prevButtonStates["square"] ?? false
        let triangleWasPressed = prevButtonStates["triangle"] ?? false
        let consumedSquareForChord = settings.l2CopyPasteChordsEnabled && state.l2Button && state.squareButton
        let consumedTriangleForChord = settings.l2CopyPasteChordsEnabled && state.l2Button && state.triangleButton

        if consumedSquareForChord && !squareWasPressed {
            eventInjector.execute(.copySelection, config: gestureEngine.configuration, momentumVelocity: (0, 0))
            activeGesture = .copy
            lastClickDebug = "Copy (L2 + □)"
            prevButtonStates["square"] = true
        }
        if consumedTriangleForChord && !triangleWasPressed {
            eventInjector.execute(.pasteSelection, config: gestureEngine.configuration, momentumVelocity: (0, 0))
            activeGesture = .paste
            lastClickDebug = "Paste (L2 + △)"
            prevButtonStates["triangle"] = true
        }

        // Safe App Switcher chord: Hold L2 + tap Cross (✕) = ⌘Tab (cycles apps while L2 stays held).
        // Automatically skipped if Air Gesture uses Hold L2 so aiming + Cross left-click never conflict.
        let airUsesL2 = settings.airMouseEnabled && settings.airMouseActivationMode == .holdL2
        let crossWasPressed = prevButtonStates["cross"] ?? false
        let consumedCrossForChord = settings.l2AppSwitcherChordEnabled && !airUsesL2 && state.l2Button && state.crossButton
        if !state.l2Button || !settings.l2AppSwitcherChordEnabled || airUsesL2 {
            eventInjector.endAppSwitcher()
        }
        if consumedCrossForChord && !crossWasPressed {
            eventInjector.stepAppSwitcher()
            activeGesture = .switchApp
            lastClickDebug = "Switch App (L2 + ✕)"
            prevButtonStates["cross"] = true
        }

        var bindings: [(String, Bool, ControllerButtonAction)] = [
            ("r1", state.r1Button, settings.r1Action)
        ]
        if !consumedCrossForChord {
            bindings.append(("cross", state.crossButton, settings.crossAction))
        }
        if !consumedCircleForChord && !consumedCircleForQuit {
            bindings.append(("circle", state.circleButton, settings.circleAction))
        }
        if !consumedSquareForChord {
            bindings.append(("square", state.squareButton, settings.squareAction))
        }
        if !consumedTriangleForChord {
            bindings.append(("triangle", state.triangleButton, settings.triangleAction))
        }

        for (key, isPressed, configuredAction) in bindings {
            let wasPressed = prevButtonStates[key] ?? false
            prevButtonStates[key] = isPressed

            // Always release any button that was previously held (even if disabled mid-hold)
            if !isPressed && wasPressed {
                if let held = heldButtonActions.removeValue(forKey: key) {
                    executeButtonRelease(held, source: key)
                }
                continue
            }

            guard mappingActive, configuredAction != .none else { continue }

            // Rising edge press
            if isPressed && !wasPressed {
                heldButtonActions[key] = configuredAction
                executeButtonPress(configuredAction, source: key, state: state)
            } else if isPressed && wasPressed {
                // Continuous scroll while holding Scroll Up / Scroll Down
                if configuredAction == .scrollUp {
                    eventInjector.execute(.scrollStep(dy: 18), config: gestureEngine.configuration, momentumVelocity: (0, 0))
                } else if configuredAction == .scrollDown {
                    eventInjector.execute(.scrollStep(dy: -18), config: gestureEngine.configuration, momentumVelocity: (0, 0))
                }
            }
        }
    }

    private enum HoldButton {
        case left, right, middle
    }

    private func acquireMouseHold(_ button: HoldButton, source: String) {
        let cfg = gestureEngine.configuration
        switch button {
        case .left:
            let wasEmpty = leftHoldSources.isEmpty
            leftHoldSources.insert(source)
            if wasEmpty {
                eventInjector.execute(.leftMouseDown, config: cfg, momentumVelocity: (0, 0))
            }
        case .right:
            let wasEmpty = rightHoldSources.isEmpty
            rightHoldSources.insert(source)
            if wasEmpty {
                eventInjector.execute(.rightMouseDown, config: cfg, momentumVelocity: (0, 0))
            }
        case .middle:
            let wasEmpty = middleHoldSources.isEmpty
            middleHoldSources.insert(source)
            if wasEmpty {
                eventInjector.execute(.middleMouseDown, config: cfg, momentumVelocity: (0, 0))
            }
        }
    }

    private func releaseMouseHold(_ button: HoldButton, source: String) {
        let cfg = gestureEngine.configuration
        switch button {
        case .left:
            leftHoldSources.remove(source)
            if leftHoldSources.isEmpty {
                eventInjector.execute(.leftMouseUp, config: cfg, momentumVelocity: (0, 0))
            }
        case .right:
            rightHoldSources.remove(source)
            if rightHoldSources.isEmpty {
                eventInjector.execute(.rightMouseUp, config: cfg, momentumVelocity: (0, 0))
            }
        case .middle:
            middleHoldSources.remove(source)
            if middleHoldSources.isEmpty {
                eventInjector.execute(.middleMouseUp, config: cfg, momentumVelocity: (0, 0))
            }
        }
    }

    private func executeButtonPress(_ action: ControllerButtonAction, source: String, state: DualSenseState) {
        let cfg = gestureEngine.configuration
        switch action {
        case .none: break
        case .leftClick:
            acquireMouseHold(.left, source: source)
            activeGesture = .leftClick
            lastClickDebug = "Left (\(source.capitalized) Button)"
        case .rightClick:
            acquireMouseHold(.right, source: source)
            activeGesture = .rightClick
            lastClickDebug = "Right (\(source.capitalized) Button)"
        case .middleClick:
            acquireMouseHold(.middle, source: source)
        case .playPause:
            eventInjector.execute(.playPause, config: cfg, momentumVelocity: (0, 0))
        case .spotlight:
            toggleSpotlightAction(state: state)
        case .toggleKeyboard:
            if settings.virtualKeyboardEnabled {
                toggleVirtualKeyboard(syncingEdgesFrom: state)
                activeGesture = .keyboard
            }
        case .closeTab:
            eventInjector.execute(.closeTab, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .closeTab
        case .copySelection:
            eventInjector.execute(.copySelection, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .copy
        case .pasteSelection:
            eventInjector.execute(.pasteSelection, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .paste
        case .quitApp:
            eventInjector.execute(.quitApp, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .quitApp
        case .switchApp:
            eventInjector.execute(.switchApp, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .switchApp
        case .browserBack:
            eventInjector.execute(.browserBack, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .browserBack
        case .browserForward:
            eventInjector.execute(.browserForward, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .browserForward
        case .scrollUp:
            eventInjector.execute(.scrollStep(dy: 28), config: cfg, momentumVelocity: (0, 0))
        case .scrollDown:
            eventInjector.execute(.scrollStep(dy: -28), config: cfg, momentumVelocity: (0, 0))
        case .missionControl:
            eventInjector.execute(.missionControl, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .missionControl
        case .showDesktop:
            eventInjector.execute(.showDesktop, config: cfg, momentumVelocity: (0, 0))
            activeGesture = .showDesktop
        case .toggleAirMouse:
            settings.airMouseEnabled.toggle()
        case .togglePause:
            settings.isEnabled.toggle()
        }
    }

    private func executeButtonRelease(_ action: ControllerButtonAction, source: String) {
        switch action {
        case .leftClick:
            releaseMouseHold(.left, source: source)
            scheduleImmediateFocusCheck()
        case .rightClick:
            releaseMouseHold(.right, source: source)
        case .middleClick:
            releaseMouseHold(.middle, source: source)
        default:
            break
        }
    }

    private func syncIdleButtonEdges(state: DualSenseState) {
        prevButtonStates["cross"] = state.crossButton
        prevButtonStates["circle"] = state.circleButton
        prevButtonStates["square"] = state.squareButton
        prevButtonStates["triangle"] = state.triangleButton
        prevButtonStates["r1"] = state.r1Button
        prevButtonStates["dpadUp"] = state.dpadUp
        prevButtonStates["dpadDown"] = state.dpadDown
        prevButtonStates["dpadLeft"] = state.dpadLeft
        prevButtonStates["dpadRight"] = state.dpadRight
        dpadNextRepeatTime.removeAll()
    }

    private func isMediaModifierHeld(state: DualSenseState) -> Bool {
        switch settings.mediaChordModifier {
        case .r1: return state.r1Button
        case .l2: return state.l2Button
        case .disabled: return false
        }
    }

    private func mappedGestureAction(for mediaAction: MediaControlAction) -> (action: GestureAction, badge: ActiveGestureKind, repeatable: Bool)? {
        switch mediaAction {
        case .none: return nil
        case .playPause: return (.mediaPlayPause, .media, false)
        case .nextTrack: return (.mediaNext, .media, false)
        case .previousTrack: return (.mediaPrevious, .media, false)
        case .muteAudio: return (.mediaMute, .media, false)
        case .volumeUp: return (.volumeUp, .volume, true)
        case .volumeDown: return (.volumeDown, .volume, true)
        case .brightnessUp: return (.brightnessUp, .brightness, true)
        case .brightnessDown: return (.brightnessDown, .brightness, true)
        }
    }

    private func processDpadMediaControls(state: DualSenseState, mappingActive: Bool) {
        let now = state.timestamp
        let useMediaChord = isMediaModifierHeld(state: state)

        let directions: [(String, Bool, (action: GestureAction, badge: ActiveGestureKind, repeatable: Bool)?)]
        if useMediaChord {
            directions = [
                ("dpadUp", state.dpadUp, mappedGestureAction(for: settings.mediaUpAction)),
                ("dpadDown", state.dpadDown, mappedGestureAction(for: settings.mediaDownAction)),
                ("dpadRight", state.dpadRight, mappedGestureAction(for: settings.mediaRightAction)),
                ("dpadLeft", state.dpadLeft, mappedGestureAction(for: settings.mediaLeftAction))
            ]
        } else if settings.dpadMediaControlsEnabled {
            directions = [
                ("dpadUp", state.dpadUp, (.volumeUp, .volume, true)),
                ("dpadDown", state.dpadDown, (.volumeDown, .volume, true)),
                ("dpadRight", state.dpadRight, (.brightnessUp, .brightness, true)),
                ("dpadLeft", state.dpadLeft, (.brightnessDown, .brightness, true))
            ]
        } else {
            directions = [
                ("dpadUp", state.dpadUp, nil),
                ("dpadDown", state.dpadDown, nil),
                ("dpadRight", state.dpadRight, nil),
                ("dpadLeft", state.dpadLeft, nil)
            ]
        }

        let cfg = gestureEngine.configuration
        for (key, isPressed, mapped) in directions {
            let wasPressed = prevButtonStates[key] ?? false
            prevButtonStates[key] = isPressed

            if !isPressed {
                dpadNextRepeatTime.removeValue(forKey: key)
                continue
            }

            guard mappingActive, let mapped else { continue }

            if !wasPressed {
                eventInjector.execute(mapped.action, config: cfg, momentumVelocity: (0, 0))
                activeGesture = mapped.badge
                if mapped.repeatable {
                    dpadNextRepeatTime[key] = now + 0.38
                } else {
                    dpadNextRepeatTime.removeValue(forKey: key)
                }
            } else if mapped.repeatable, let nextTime = dpadNextRepeatTime[key], now >= nextTime {
                eventInjector.execute(mapped.action, config: cfg, momentumVelocity: (0, 0))
                activeGesture = mapped.badge
                dpadNextRepeatTime[key] = now + 0.09
            }
        }
    }

    // MARK: - LED Battery / Charging / Direct AC Power Indicator

    /// Computes RGB lightbar color for the current battery, charging, AC-direct, or pause state.
    public static func computeBatteryLEDColor(
        battery: BatteryState,
        isEnabled: Bool,
        mode: LightbarMode,
        pulsePhase: Double
    ) -> (r: UInt8, g: UInt8, b: UInt8)? {
        switch mode {
        case .off:
            return nil

        case .activePaused:
            return isEnabled ? (18, 120, 255) : (230, 120, 15)

        case .batteryAndPower:
            let dimFactor = isEnabled ? 1.0 : 0.35
            let pulse = 0.45 + 0.55 * (0.5 + 0.5 * sin(pulsePhase))
            let (baseR, baseG, baseB, scale): (Double, Double, Double, Double)

            switch battery {
            case .fullAC:
                // Crisp Cyan / Ice Blue -> Full & running directly on AC/USB power
                (baseR, baseG, baseB, scale) = (0, 215, 255, 1.0)

            case .charging(let percent):
                if percent >= 80 {
                    // Breathing Emerald Green when nearly full & charging
                    (baseR, baseG, baseB, scale) = (15, 240, 95, pulse)
                } else {
                    // Breathing Warm Amber / Gold while actively charging
                    (baseR, baseG, baseB, scale) = (255, 155, 0, pulse)
                }

            case .discharging(let percent):
                if percent >= 80 {
                    (baseR, baseG, baseB, scale) = (20, 225, 75, 1.0)
                } else if percent >= 50 {
                    (baseR, baseG, baseB, scale) = (165, 230, 25, 1.0)
                } else if percent >= 25 {
                    (baseR, baseG, baseB, scale) = (255, 125, 0, 1.0)
                } else {
                    // Pulsing Red warning for low battery
                    (baseR, baseG, baseB, scale) = (255, 22, 22, pulse)
                }

            case .fault:
                // Distinct Magenta / Purple for charger / temperature / voltage alert
                (baseR, baseG, baseB, scale) = (210, 40, 255, pulse)

            case .unknown:
                (baseR, baseG, baseB, scale) = (18, 120, 255, 0.8)
            }

            let finalScale = scale * dimFactor
            return (
                UInt8(min(max((baseR * finalScale).rounded(), 0), 255)),
                UInt8(min(max((baseG * finalScale).rounded(), 0), 255)),
                UInt8(min(max((baseB * finalScale).rounded(), 0), 255))
            )
        }
    }

    public var activeLEDBattery: BatteryState {
        settings.batteryLEDSource == .mac ? macBattery : battery
    }

    public func updateLEDStatus(force: Bool) {
        guard let device = activeDevice, isConnected else { return }
        let sourceBattery = activeLEDBattery
        guard let rgb = Self.computeBatteryLEDColor(
            battery: sourceBattery,
            isEnabled: settings.isEnabled,
            mode: settings.lightbarMode,
            pulsePhase: pulsePhase
        ) else {
            return
        }

        let playerMask: UInt8? = settings.playerLEDsBatteryEnabled
            ? DualSenseReportParser.playerLEDMask(for: sourceBattery)
            : nil

        // Skip redundant output reports to save Bluetooth bandwidth & battery
        if !force, let prev = lastSentLED {
            let colorClose = abs(Int(prev.r) - Int(rgb.r)) < 8
                && abs(Int(prev.g) - Int(rgb.g)) < 8
                && abs(Int(prev.b) - Int(rgb.b)) < 8
            if colorClose && prev.player == playerMask {
                return
            }
        }

        guard var report = DualSenseReportParser.buildLEDReport(
            transport: transport,
            red: rgb.r,
            green: rgb.g,
            blue: rgb.b,
            playerLEDs: playerMask,
            btSequence: btSequence
        ) else { return }

        btSequence = btSequence &+ 1
        let reportID = CFIndex(report[0])
        _ = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, reportID, &report, report.count)
        lastSentLED = (rgb.r, rgb.g, rgb.b, playerMask)
        if visibleUICount > 0 || force {
            currentLEDColor = rgb
        }
    }
}
