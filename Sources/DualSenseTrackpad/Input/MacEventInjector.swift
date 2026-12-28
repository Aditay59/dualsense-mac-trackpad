import Foundation
import AppKit
import CoreGraphics

/// Injects macOS mouse, click (with proper multi-click `clickState`), smooth drag,
/// pixel-scroll (with momentum), pinch-magnify, and system gesture shortcut events.
public final class MacEventInjector {
    private let eventSource: CGEventSource?
    /// Dedicated private event source for keyboard shortcuts (Ctrl+Arrow, Cmd+[, etc.)
    /// so synthetic Control/Command modifier flags NEVER leak onto mouse clicks!
    private let keyEventSource: CGEventSource?
    private var fractionalX: Double = 0
    private var fractionalY: Double = 0
    private var fractionalScrollX: Double = 0
    private var fractionalScrollY: Double = 0
    private var isLeftDragging: Bool = false
    private var isRightDragging: Bool = false
    private var isMiddleDragging: Bool = false

    // Reliable cursor tracking during high-rate drags (sliders, text selection, windows)
    private var trackedCursorLocation: CGPoint?
    private var lastLeftClickTime: TimeInterval = 0
    private var lastLeftClickLocation: CGPoint = .zero
    private var currentClickState: Int64 = 1

    // Momentum scroll state (runs on main queue to eliminate data races with gesture input)
    private var momentumTimer: DispatchSourceTimer?
    private var momentumVX: Double = 0
    private var momentumVY: Double = 0

    // Keyboard pinch accumulator (used when PinchZoomMode == .keyboardShortcut)
    private var pinchShortcutAccumulator: Double = 0
    private var smartZoomToggleState: Bool = false
    private let keyQueue = DispatchQueue(label: "com.dualsensetrackpad.keys", qos: .userInteractive)
    // Accessed strictly on `keyQueue` (and released synchronously in `deinit`)
    private var isAppSwitcherCmdHeld: Bool = false

    // Dynamically resolved CoreDockSendNotification for instant native Mission Control / Exposé / Show Desktop
    private typealias CoreDockSendNotificationFunc = @convention(c) (CFString, AnyObject?) -> Int32
    private let hiServicesHandle: UnsafeMutableRawPointer?
    private let coreDockSendNotification: CoreDockSendNotificationFunc?

    public init() {
        self.eventSource = CGEventSource(stateID: .hidSystemState)
        self.keyEventSource = CGEventSource(stateID: .privateState)

        let path = "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices"
        // Prefer RTLD_NOLOAD since HIServices is already loaded in macOS AppKit processes.
        let handle = dlopen(path, RTLD_LAZY | RTLD_NOLOAD) ?? dlopen(path, RTLD_LAZY)
        self.hiServicesHandle = handle
        if let handle, let sym = dlsym(handle, "CoreDockSendNotification") {
            self.coreDockSendNotification = unsafeBitCast(sym, to: CoreDockSendNotificationFunc.self)
        } else {
            self.coreDockSendNotification = nil
        }
    }

    deinit {
        stopMomentum()
        let source = self.eventSource
        keyQueue.sync {
            if isAppSwitcherCmdHeld {
                let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: false)
                cmdUp?.flags = []
                cmdUp?.post(tap: .cghidEventTap)
                isAppSwitcherCmdHeld = false
            }
        }
        if let handle = hiServicesHandle {
            dlclose(handle)
        }
    }

    public func stopMomentum() {
        momentumTimer?.cancel()
        momentumTimer = nil
        momentumVX = 0
        momentumVY = 0
    }

    public func execute(_ action: GestureAction, config: GestureConfiguration, momentumVelocity: (vx: Double, vy: Double)) {
        switch action {
        case .moveCursor(let dx, let dy):
            stopMomentum()
            moveCursor(dx: dx, dy: dy)

        case .leftMouseDown:
            stopMomentum()
            let loc = freshCursorLocation()
            trackedCursorLocation = loc
            let count = nextLeftClickState(at: loc)
            currentClickState = count
            isLeftDragging = true
            postMouseButton(.leftMouseDown, button: .left, at: loc, clickState: count)

        case .leftMouseUp:
            let loc = trackedCursorLocation ?? freshCursorLocation()
            postMouseButton(.leftMouseUp, button: .left, at: loc, clickState: currentClickState)
            isLeftDragging = false
            trackedCursorLocation = nil

        case .leftClick:
            stopMomentum()
            let loc = freshCursorLocation()
            let count = nextLeftClickState(at: loc)
            currentClickState = count
            postMouseButton(.leftMouseDown, button: .left, at: loc, clickState: count)
            postMouseButton(.leftMouseUp, button: .left, at: loc, clickState: count)

        case .rightMouseDown:
            stopMomentum()
            let loc = freshCursorLocation()
            trackedCursorLocation = loc
            isRightDragging = true
            postMouseButton(.rightMouseDown, button: .right, at: loc, clickState: 1)

        case .rightMouseUp:
            let loc = trackedCursorLocation ?? freshCursorLocation()
            postMouseButton(.rightMouseUp, button: .right, at: loc, clickState: 1)
            isRightDragging = false
            trackedCursorLocation = nil

        case .rightClick:
            stopMomentum()
            let loc = freshCursorLocation()
            postMouseButton(.rightMouseDown, button: .right, at: loc, clickState: 1)
            postMouseButton(.rightMouseUp, button: .right, at: loc, clickState: 1)

        case .middleMouseDown:
            stopMomentum()
            let loc = freshCursorLocation()
            trackedCursorLocation = loc
            isMiddleDragging = true
            postMouseButton(.otherMouseDown, button: .center, at: loc, clickState: 1)

        case .middleMouseUp:
            let loc = trackedCursorLocation ?? freshCursorLocation()
            postMouseButton(.otherMouseUp, button: .center, at: loc, clickState: 1)
            isMiddleDragging = false
            trackedCursorLocation = nil

        case .scroll(let dx, let dy, let phase):
            if phase == .began {
                stopMomentum()
                fractionalScrollX = 0
                fractionalScrollY = 0
            } else if phase == .changed {
                postPixelScroll(dx: dx, dy: dy)
            } else if phase == .ended && config.scrollMomentum {
                startMomentum(vx: momentumVelocity.vx, vy: momentumVelocity.vy)
            }

        case .scrollStep(let dy):
            stopMomentum()
            postPixelScroll(dx: 0, dy: dy)

        case .magnify(let delta, let phase):
            stopMomentum()
            switch config.pinchZoomMode {
            case .nativeMagnify:
                postMagnifyEvent(delta: delta, phase: phase)
            case .keyboardShortcut:
                handleShortcutPinch(delta: delta, phase: phase)
            }

        case .smartZoom:
            // Toggle between zooming in and resetting zoom (Safari, Chrome, Preview, Finder)
            smartZoomToggleState.toggle()
            if smartZoomToggleState {
                postKeyCombo(keyCode: 24, flags: .maskCommand) // Cmd + '+'
                postKeyCombo(keyCode: 24, flags: .maskCommand)
            } else {
                postKeyCombo(keyCode: 29, flags: .maskCommand) // Cmd + '0' reset
            }

        case .switchSpaceLeft:
            postArrowShortcut(keyCode: 123, flags: .maskControl) // Ctrl + Left Arrow

        case .switchSpaceRight:
            postArrowShortcut(keyCode: 124, flags: .maskControl) // Ctrl + Right Arrow

        case .missionControl:
            triggerMissionControl()

        case .appExpose:
            triggerAppExpose()

        case .showDesktop:
            triggerShowDesktop()

        case .browserBack:
            postKeyCombo(keyCode: 33, flags: .maskCommand) // Cmd + [

        case .browserForward:
            postKeyCombo(keyCode: 30, flags: .maskCommand) // Cmd + ]

        case .playPause:
            postKeyCombo(keyCode: 49, flags: []) // Spacebar

        case .spotlight:
            postKeyCombo(keyCode: 49, flags: .maskCommand) // Cmd + Space

        case .closeTab:
            postKeyCombo(keyCode: 13, flags: .maskCommand) // Cmd + W

        case .copySelection:
            postKeyCombo(keyCode: 8, flags: .maskCommand) // Cmd + C

        case .pasteSelection:
            postKeyCombo(keyCode: 9, flags: .maskCommand) // Cmd + V

        case .quitApp:
            postKeyCombo(keyCode: 12, flags: .maskCommand) // Cmd + Q

        case .switchApp:
            postAppSwitcherSingleTap()

        case .toggleKeyboard:
            break

        case .volumeUp:
            postSystemMediaKey(NX_KEYTYPE_SOUND_UP)

        case .volumeDown:
            postSystemMediaKey(NX_KEYTYPE_SOUND_DOWN)

        case .brightnessUp:
            postSystemMediaKey(NX_KEYTYPE_BRIGHTNESS_UP)

        case .brightnessDown:
            postSystemMediaKey(NX_KEYTYPE_BRIGHTNESS_DOWN)

        case .mediaPlayPause:
            postSystemMediaKey(NX_KEYTYPE_PLAY)

        case .mediaNext:
            postSystemMediaKey(NX_KEYTYPE_NEXT)

        case .mediaPrevious:
            postSystemMediaKey(NX_KEYTYPE_PREVIOUS)

        case .mediaMute:
            postSystemMediaKey(NX_KEYTYPE_MUTE)

        case .toggleAirMouse, .togglePause:
            break
        }
    }

    private func freshCursorLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func nextLeftClickState(at location: CGPoint) -> Int64 {
        let now = ProcessInfo.processInfo.systemUptime
        let interval = NSEvent.doubleClickInterval
        let moved = hypot(location.x - lastLeftClickLocation.x, location.y - lastLeftClickLocation.y)
        let state: Int64
        if (now - lastLeftClickTime) <= interval && moved <= 8.0 {
            state = min(currentClickState + 1, 3)
        } else {
            state = 1
        }
        lastLeftClickTime = now
        lastLeftClickLocation = location
        return state
    }

    private func clampedScreenPoint(_ point: CGPoint) -> CGPoint {
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        var displayCount: UInt32 = 0
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: 16)
        if CGGetActiveDisplayList(16, &activeDisplays, &displayCount) == .success && displayCount > 0 {
            for i in 0..<Int(displayCount) {
                let bounds = CGDisplayBounds(activeDisplays[i])
                minX = min(minX, bounds.minX)
                minY = min(minY, bounds.minY)
                maxX = max(maxX, bounds.maxX - 1)
                maxY = max(maxY, bounds.maxY - 1)
            }
        } else {
            let main = CGDisplayBounds(CGMainDisplayID())
            minX = main.minX
            minY = main.minY
            maxX = main.maxX - 1
            maxY = main.maxY - 1
        }

        return CGPoint(
            x: min(max(point.x, minX), maxX),
            y: min(max(point.y, minY), maxY)
        )
    }

    private func moveCursor(dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite else { return }
        let totalX = dx + fractionalX
        let totalY = dy + fractionalY
        guard totalX.isFinite, totalY.isFinite else {
            fractionalX = 0
            fractionalY = 0
            return
        }
        let stepX = totalX.rounded(.towardZero)
        let stepY = totalY.rounded(.towardZero)
        fractionalX = totalX - stepX
        fractionalY = totalY - stepY

        guard stepX != 0 || stepY != 0 else { return }

        // During drag, advance our tracked coordinate directly so rapid 250 Hz drag events
        // never lag behind macOS window server cursor polling (fixes stuck sliders!).
        let base = (isLeftDragging || isRightDragging || isMiddleDragging)
            ? (trackedCursorLocation ?? freshCursorLocation())
            : freshCursorLocation()
        let next = clampedScreenPoint(CGPoint(x: base.x + stepX, y: base.y + stepY))

        let type: CGEventType
        let button: CGMouseButton
        if isLeftDragging {
            type = .leftMouseDragged
            button = .left
            trackedCursorLocation = next
        } else if isRightDragging {
            type = .rightMouseDragged
            button = .right
            trackedCursorLocation = next
        } else if isMiddleDragging {
            type = .otherMouseDragged
            button = .center
            trackedCursorLocation = next
        } else {
            type = .mouseMoved
            button = .left
            trackedCursorLocation = nil
        }

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: next, mouseButton: button) {
            event.flags = sanitizedMouseFlags()
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(stepX))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(stepY))
            if isLeftDragging {
                event.setIntegerValueField(.mouseEventClickState, value: currentClickState)
            }
            event.post(tap: .cghidEventTap)
        }
    }

    private func postMouseButton(_ type: CGEventType, button: CGMouseButton, at loc: CGPoint, clickState: Int64) {
        if let event = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: loc, mouseButton: button) {
            // Preserve genuine physical keyboard modifiers (e.g. Cmd+Click, Shift+Click),
            // while stripping any leaked/sticky Control flag that turns Left Click into Right Click!
            event.flags = sanitizedMouseFlags()
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.post(tap: .cghidEventTap)
        }
    }

    private func sanitizedMouseFlags() -> CGEventFlags {
        var flags = CGEventSource.flagsState(.hidSystemState)
        let leftCtrlDown = CGEventSource.keyState(.hidSystemState, key: 59)
        let rightCtrlDown = CGEventSource.keyState(.hidSystemState, key: 62)
        if !leftCtrlDown && !rightCtrlDown {
            flags.remove(.maskControl)
        }
        return flags
    }

    private func postPixelScroll(dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite else { return }
        let totalX = (dx + fractionalScrollX).rounded(.towardZero)
        let totalY = (dy + fractionalScrollY).rounded(.towardZero)
        guard totalX.isFinite, totalY.isFinite else {
            fractionalScrollX = 0
            fractionalScrollY = 0
            return
        }
        // Clamp to Int32-safe pixel scroll range so extreme spikes can never trap on conversion
        let clampedX = min(max(totalX, -2000), 2000)
        let clampedY = min(max(totalY, -2000), 2000)
        let intX = Int32(clampedX)
        let intY = Int32(clampedY)
        fractionalScrollX = (dx + fractionalScrollX) - Double(intX)
        fractionalScrollY = (dy + fractionalScrollY) - Double(intY)

        guard intX != 0 || intY != 0 else { return }

        if let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: intY,
            wheel2: intX,
            wheel3: 0
        ) {
            event.post(tap: .cghidEventTap)
        }
    }

    private func startMomentum(vx: Double, vy: Double) {
        let speed = hypot(vx, vy)
        guard speed > 140 else { return }

        stopMomentum()
        let maxSpeed = 2400.0
        let scale = speed > maxSpeed ? maxSpeed / speed : 1.0
        momentumVX = vx * scale
        momentumVY = vy * scale

        let timer = DispatchSource.makeTimerSource(queue: .main)
        let interval = 1.0 / 60.0
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.postPixelScroll(dx: self.momentumVX * interval, dy: self.momentumVY * interval)
            let friction = 0.90
            self.momentumVX *= friction
            self.momentumVY *= friction
            if hypot(self.momentumVX, self.momentumVY) < 35.0 {
                self.stopMomentum()
            }
        }
        momentumTimer = timer
        timer.resume()
    }

    private func postMagnifyEvent(delta: Double, phase: GesturePhase) {
        guard delta.isFinite,
              let gestureType = CGEventType(rawValue: 29),
              let fieldType = CGEventField(rawValue: 110),
              let fieldMagnify = CGEventField(rawValue: 113),
              let fieldPhase = CGEventField(rawValue: 132),
              let event = CGEvent(source: eventSource) else {
            return
        }
        event.type = gestureType
        event.setIntegerValueField(fieldType, value: 8)
        event.setDoubleValueField(fieldMagnify, value: delta)
        let rawPhase: Int64
        switch phase {
        case .began: rawPhase = 1
        case .changed: rawPhase = 2
        case .ended: rawPhase = 4
        }
        event.setIntegerValueField(fieldPhase, value: rawPhase)
        event.location = freshCursorLocation()
        event.post(tap: .cghidEventTap)
    }

    private func handleShortcutPinch(delta: Double, phase: GesturePhase) {
        if phase == .began || phase == .ended {
            pinchShortcutAccumulator = 0
            return
        }
        pinchShortcutAccumulator += delta
        let step = 0.14
        if pinchShortcutAccumulator >= step {
            pinchShortcutAccumulator -= step
            postKeyCombo(keyCode: 24, flags: .maskCommand) // Cmd + '+'
        } else if pinchShortcutAccumulator <= -step {
            pinchShortcutAccumulator += step
            postKeyCombo(keyCode: 27, flags: .maskCommand) // Cmd + '-'
        }
    }

    private func postSystemMediaKey(_ keyType: Int32) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0x0A00 : 0x0B00)
            let data1 = Int((keyType << 16) | (down ? 0x0A00 : 0x0B00))
            guard let nsEvent = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ),
            let cgEvent = nsEvent.cgEvent else {
                return
            }
            cgEvent.post(tap: .cghidEventTap)
        }
        send(down: true)
        send(down: false)
    }

    private func triggerMissionControl() {
        if let send = coreDockSendNotification {
            _ = send("com.apple.expose.awake" as CFString, nil)
            return
        }
        let appURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        if FileManager.default.fileExists(atPath: appURL.path) {
            NSWorkspace.shared.open(appURL)
        } else {
            postArrowShortcut(keyCode: 126, flags: .maskControl)
        }
    }

    private func triggerAppExpose() {
        if let send = coreDockSendNotification {
            _ = send("com.apple.expose.front.awake" as CFString, nil)
            return
        }
        postArrowShortcut(keyCode: 125, flags: .maskControl)
    }

    private func triggerShowDesktop() {
        if let send = coreDockSendNotification {
            _ = send("com.apple.showdesktop.awake" as CFString, nil)
            return
        }
        postKeyCombo(keyCode: 103, flags: [])
    }

    /// Sends Arrow-key system shortcuts (e.g. Switch Spaces `Ctrl + ←/→`) with proper
    /// modifier key-down, `fn`/`numpad` flags, and a 15 ms hold so macOS WindowServer
    /// handles them identically to a physical keyboard!
    private func postArrowShortcut(keyCode: CGKeyCode, flags: CGEventFlags) {
        let arrowFlags: CGEventFlags = flags.union([.maskSecondaryFn, .maskNumericPad])
        postKeySequence(modifierKeyCode: flags.contains(.maskControl) ? 59 : nil, keyCode: keyCode, keyFlags: arrowFlags)
    }

    private func postKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) {
        let modKey: CGKeyCode?
        if flags.contains(.maskCommand) {
            modKey = 55
        } else if flags.contains(.maskControl) {
            modKey = 59
        } else if flags.contains(.maskAlternate) {
            modKey = 58
        } else if flags.contains(.maskShift) {
            modKey = 56
        } else {
            modKey = nil
        }
        postKeySequence(modifierKeyCode: modKey, keyCode: keyCode, keyFlags: flags)
    }

    /// Types a layout-independent Unicode character or string into the currently focused macOS app.
    public func typeText(_ text: String) {
        guard !text.isEmpty else { return }
        let source = self.keyEventSource
        let utf16 = Array(text.utf16)
        keyQueue.async {
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                return
            }
            utf16.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                keyDown.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: base)
                keyUp.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: base)
            }
            keyDown.flags = []
            keyUp.flags = []
            keyDown.post(tap: .cghidEventTap)
            usleep(8_000)
            keyUp.post(tap: .cghidEventTap)
        }
    }

    /// Toggles macOS Spotlight directly using `⌘Space` on `.hidSystemState` (matching a real keyboard)
    /// so opening AND closing both work 100% reliably on macOS Sequoia / macOS 27.
    public func toggleSpotlightNative() {
        let source = self.eventSource
        keyQueue.async {
            let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: true)
            let spaceDown = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: true)
            let spaceUp = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: false)
            let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: false)

            cmdDown?.flags = .maskCommand
            spaceDown?.flags = .maskCommand
            spaceUp?.flags = .maskCommand
            cmdUp?.flags = []

            cmdDown?.post(tap: .cghidEventTap)
            spaceDown?.post(tap: .cghidEventTap)
            usleep(25_000)
            spaceUp?.post(tap: .cghidEventTap)
            cmdUp?.post(tap: .cghidEventTap)
        }
    }

    /// Steps forward through macOS `⌘Tab` App Switcher while keeping `⌘` held down
    /// so repeated presses of Cross (✕) cycle apps until `L2` is released.
    public func stepAppSwitcher() {
        let source = self.eventSource
        keyQueue.async {
            if !self.isAppSwitcherCmdHeld {
                let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: true)
                cmdDown?.flags = .maskCommand
                cmdDown?.post(tap: .cghidEventTap)
                self.isAppSwitcherCmdHeld = true
                usleep(10_000)
            }
            let tabDown = CGEvent(keyboardEventSource: source, virtualKey: 48, keyDown: true)
            let tabUp = CGEvent(keyboardEventSource: source, virtualKey: 48, keyDown: false)
            tabDown?.flags = .maskCommand
            tabUp?.flags = .maskCommand
            tabDown?.post(tap: .cghidEventTap)
            usleep(15_000)
            tabUp?.post(tap: .cghidEventTap)
        }
    }

    /// Releases the held `⌘` key so macOS switches to the highlighted app in `⌘Tab`.
    public func endAppSwitcher() {
        let source = self.eventSource
        keyQueue.async {
            guard self.isAppSwitcherCmdHeld else { return }
            let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: false)
            cmdUp?.flags = []
            cmdUp?.post(tap: .cghidEventTap)
            self.isAppSwitcherCmdHeld = false
        }
    }

    private func postAppSwitcherSingleTap() {
        let source = self.eventSource
        keyQueue.async {
            let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: true)
            let tabDown = CGEvent(keyboardEventSource: source, virtualKey: 48, keyDown: true)
            let tabUp = CGEvent(keyboardEventSource: source, virtualKey: 48, keyDown: false)
            let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: 55, keyDown: false)

            cmdDown?.flags = .maskCommand
            tabDown?.flags = .maskCommand
            tabUp?.flags = .maskCommand
            cmdUp?.flags = []

            cmdDown?.post(tap: .cghidEventTap)
            usleep(10_000)
            tabDown?.post(tap: .cghidEventTap)
            usleep(15_000)
            tabUp?.post(tap: .cghidEventTap)
            usleep(10_000)
            cmdUp?.post(tap: .cghidEventTap)
        }
    }

    public func pressSpace() { postKeyCombo(keyCode: 49, flags: []) }
    public func pressBackspace() { postKeyCombo(keyCode: 51, flags: []) }
    public func pressReturn() { postKeyCombo(keyCode: 36, flags: []) }
    public func pressEscape() { postKeyCombo(keyCode: 53, flags: []) }

    private func postKeySequence(modifierKeyCode: CGKeyCode?, keyCode: CGKeyCode, keyFlags: CGEventFlags) {
        let source = self.keyEventSource
        keyQueue.async {
            let modDown = modifierKeyCode.flatMap { CGEvent(keyboardEventSource: source, virtualKey: $0, keyDown: true) }
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
            let modUp = modifierKeyCode.flatMap { CGEvent(keyboardEventSource: source, virtualKey: $0, keyDown: false) }

            modDown?.flags = keyFlags.subtracting([.maskSecondaryFn, .maskNumericPad])
            keyDown?.flags = keyFlags
            keyUp?.flags = keyFlags
            modUp?.flags = []

            modDown?.post(tap: .cghidEventTap)
            keyDown?.post(tap: .cghidEventTap)
            usleep(15_000) // 15 ms hold ensures Dock/WindowServer & browsers never drop synthetic combos
            keyUp?.post(tap: .cghidEventTap)
            modUp?.post(tap: .cghidEventTap)
        }
    }
}
