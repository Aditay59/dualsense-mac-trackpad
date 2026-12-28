import Foundation
import Combine

/// Controls what two-finger quick horizontal flicks trigger.
public enum HorizontalSwipeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case scroll = "Horizontal Scroll"
    case browserNavigation = "Browser Back / Forward"
    case switchSpaces = "Switch Spaces"

    public var id: String { rawValue }
}

/// Controls how pinch-to-zoom is dispatched to macOS.
public enum PinchZoomMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case nativeMagnify = "Native Smooth Zoom"
    case keyboardShortcut = "Keyboard (⌘+ / ⌘−)"

    public var id: String { rawValue }
}

/// Controls what edge swipes from top/bottom of the touchpad trigger.
public enum EdgeSwipeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case missionControlAndExpose = "Mission Control / App Exposé"
    case disabled = "Disabled"

    public var id: String { rawValue }
}

/// Controls which battery drives the DualSense RGB lightbar and 5 player LEDs.
public enum BatteryLEDSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case mac = "Mac Battery & AC"
    case controller = "DualSense Battery"

    public var id: String { rawValue }
}

/// Controls what the DualSense RGB lightbar displays.
public enum LightbarMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case batteryAndPower = "Battery & Power Status"
    case activePaused = "Active / Paused"
    case off = "Controller Default"

    public var id: String { rawValue }
}

/// Controls how horizontal Air Gesture (gyro) movement maps to cursor X.
public enum AirMouseHorizontalMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case smartGravity = "Smart (Auto Tilt + Turn)"
    case yawOnly = "Yaw Only (Turn Flat)"
    case rollOnly = "Roll Only (Twist)"

    public var id: String { rawValue }
}

/// Controls how Air Gesture (Gyroscope Pointer) is activated.
public enum AirMouseActivationMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case holdR2 = "Hold R2"
    case holdL2 = "Hold L2"
    case alwaysOn = "Always On"

    public var id: String { rawValue }
}

/// Controls where the floating PS5 On-Screen Keyboard appears on screen.
public enum KeyboardPositionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "Auto (Avoid Text Field)"
    case bottom = "Bottom"
    case top = "Top"

    public var id: String { rawValue }
}

/// Modifier key held with the D-Pad to trigger Now Playing media controls.
/// (`Hold R2` is intentionally excluded so it never conflicts with Air Gesture aiming.)
public enum MediaChordModifier: String, CaseIterable, Identifiable, Codable, Sendable {
    case r1 = "Hold R1"
    case l2 = "Hold L2"
    case disabled = "Disabled"

    public var id: String { rawValue }
}

/// Assignable media action for Modifier + D-Pad directions.
public enum MediaControlAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "None"
    case playPause = "Play / Pause"
    case nextTrack = "Next Track"
    case previousTrack = "Previous Track"
    case muteAudio = "Mute / Unmute"
    case volumeUp = "Volume Up"
    case volumeDown = "Volume Down"
    case brightnessUp = "Brightness Up"
    case brightnessDown = "Brightness Down"

    public var id: String { rawValue }
}

/// Controls when mapped controller face/shoulder buttons trigger macOS actions.
public enum ButtonMappingScope: String, CaseIterable, Identifiable, Codable, Sendable {
    case airGestureOnly = "Only with Air Gesture"
    case always = "Always (Trackpad + Air)"

    public var id: String { rawValue }
}

/// Customizable macOS action assignable to any DualSense button.
public enum ControllerButtonAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "None"
    case leftClick = "Left Click (Hold to Drag)"
    case rightClick = "Right Click"
    case middleClick = "Middle Click"
    case playPause = "Play / Pause (Space)"
    case spotlight = "Spotlight Search (⌘Space)"
    case closeTab = "Close Tab / Window (⌘W)"
    case copySelection = "Copy (⌘C)"
    case pasteSelection = "Paste (⌘V)"
    case quitApp = "Quit App (⌘Q)"
    case switchApp = "Switch App (⌘Tab)"
    case toggleKeyboard = "Toggle PS5 Keyboard"
    case browserBack = "Back (⌘[)"
    case browserForward = "Forward (⌘])"
    case scrollUp = "Scroll Up"
    case scrollDown = "Scroll Down"
    case missionControl = "Mission Control (⌃↑)"
    case showDesktop = "Show Desktop (F11)"
    case toggleAirMouse = "Toggle Air Gesture"
    case togglePause = "Pause / Resume App"

    public var id: String { rawValue }
}

/// Snapshot of gesture-engine configuration (value type for deterministic testing).
public struct GestureConfiguration: Equatable, Sendable {
    // Recalibrated for the small 52×34 mm DualSense touchpad (1920×1080 raw units)
    public var cursorSensitivity: Double = 1.0
    public var acceleration: Double = 0.45
    public var scrollSensitivity: Double = 0.85
    public var naturalScrolling: Bool = true
    public var scrollMomentum: Bool = true
    public var tapToClick: Bool = true
    public var twoFingerTapRightClick: Bool = true
    public var bottomRightCornerRightClick: Bool = true
    public var pinchToZoomEnabled: Bool = true
    public var pinchZoomMode: PinchZoomMode = .nativeMagnify
    public var twoFingerDoubleTapSmartZoom: Bool = false
    // Default to native Horizontal Scroll so diagonal two-finger scrolling never misfires Browser Back
    public var horizontalSwipeMode: HorizontalSwipeMode = .scroll
    // Default to disabled so normal pointing never accidentally triggers Mission Control/Exposé;
    // hold L1 + swipe/pinch for intentional system gestures.
    public var edgeSwipeMode: EdgeSwipeMode = .disabled
    public var l1ModifierGestures: Bool = true
    public var muteTogglesPause: Bool = true
    public var axisLockScroll: Bool = true
    public var tapMaxDuration: TimeInterval = 0.26
    public var tapMaxMovement: Double = 64.0
    // Usability & anti-jitter safeguards
    public var pointerSmoothing: Double = 0.42
    public var twoFingerLandingGrace: TimeInterval = 0.075
    public var twoFingerExitCooldown: TimeInterval = 0.22
    public var clickFreezeDuration: TimeInterval = 0.050
    public var palmEdgeRejectionEnabled: Bool = true

    public init() {}
}

/// Configuration for the Gyroscope Air Mouse pointer controller.
public struct AirMouseConfiguration: Equatable, Sendable {
    public var isEnabled: Bool = false
    public var activationMode: AirMouseActivationMode = .holdR2
    public var sensitivity: Double = 1.0
    public var horizontalBoost: Double = 1.65
    public var deadzoneDegPerSec: Double = 1.2
    public var smoothing: Double = 0.30
    public var invertY: Bool = false
    public var horizontalMode: AirMouseHorizontalMode = .smartGravity
    public var useRollForHorizontal: Bool = false

    public init() {}
}

/// UserDefaults-backed observable application preferences.
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let settingsVersion = "settingsVersion"
        static let cursorSensitivity = "cursorSensitivity"
        static let acceleration = "acceleration"
        static let scrollSensitivity = "scrollSensitivity"
        static let naturalScrolling = "naturalScrolling"
        static let scrollMomentum = "scrollMomentum"
        static let tapToClick = "tapToClick"
        static let twoFingerTapRightClick = "twoFingerTapRightClick"
        static let bottomRightCornerRightClick = "bottomRightCornerRightClick"
        static let pinchToZoomEnabled = "pinchToZoomEnabled"
        static let pinchZoomMode = "pinchZoomMode"
        static let twoFingerDoubleTapSmartZoom = "twoFingerDoubleTapSmartZoom"
        static let horizontalSwipeMode = "horizontalSwipeMode"
        static let edgeSwipeMode = "edgeSwipeMode"
        static let l1ModifierGestures = "l1ModifierGestures"
        static let muteTogglesPause = "muteTogglesPause"
        static let axisLockScroll = "axisLockScroll"
        static let pointerSmoothing = "pointerSmoothing"
        static let lightbarMode = "lightbarMode"
        static let batteryLEDSource = "batteryLEDSource"
        static let playerLEDsBatteryEnabled = "playerLEDsBatteryEnabled"
        static let airMouseEnabled = "airMouseEnabled"
        static let airMouseActivationMode = "airMouseActivationMode"
        static let airMouseSensitivity = "airMouseSensitivity"
        static let airMouseHorizontalBoost = "airMouseHorizontalBoost"
        static let airMouseHorizontalMode = "airMouseHorizontalMode"
        static let airMouseDeadzone = "airMouseDeadzone"
        static let airMouseInvertY = "airMouseInvertY"
        static let airMouseUseRoll = "airMouseUseRoll"
        static let palmEdgeRejectionEnabled = "palmEdgeRejectionEnabled"
        static let buttonMappingScope = "buttonMappingScope"
        static let crossAction = "crossAction"
        static let circleAction = "circleAction"
        static let squareAction = "squareAction"
        static let triangleAction = "triangleAction"
        static let r1Action = "r1Action"
        static let dpadMediaControlsEnabled = "dpadMediaControlsEnabled"
        static let r2CloseTabChordEnabled = "r2CloseTabChordEnabled"
        static let l2CopyPasteChordsEnabled = "l2CopyPasteChordsEnabled"
        static let l2AppSwitcherChordEnabled = "l2AppSwitcherChordEnabled"
        static let l1QuitAppChordEnabled = "l1QuitAppChordEnabled"
        static let mediaChordModifier = "mediaChordModifier"
        static let mediaUpAction = "mediaUpAction"
        static let mediaDownAction = "mediaDownAction"
        static let mediaLeftAction = "mediaLeftAction"
        static let mediaRightAction = "mediaRightAction"
        static let virtualKeyboardEnabled = "virtualKeyboardEnabled"
        static let virtualKeyboardAutoOpen = "virtualKeyboardAutoOpen"
        static let virtualKeyboardPosition = "virtualKeyboardPosition"
        static let virtualKeyboardRepeatRate = "virtualKeyboardRepeatRate"
        static let virtualKeyboardAutoCloseOnReturn = "virtualKeyboardAutoCloseOnReturn"
        static let enabled = "enabled"
    }

    private static let currentVersion = 8
    private let defaults: UserDefaults

    @Published public var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: Keys.enabled) } }
    @Published public var cursorSensitivity: Double { didSet { defaults.set(cursorSensitivity, forKey: Keys.cursorSensitivity) } }
    @Published public var acceleration: Double { didSet { defaults.set(acceleration, forKey: Keys.acceleration) } }
    @Published public var scrollSensitivity: Double { didSet { defaults.set(scrollSensitivity, forKey: Keys.scrollSensitivity) } }
    @Published public var naturalScrolling: Bool { didSet { defaults.set(naturalScrolling, forKey: Keys.naturalScrolling) } }
    @Published public var scrollMomentum: Bool { didSet { defaults.set(scrollMomentum, forKey: Keys.scrollMomentum) } }
    @Published public var tapToClick: Bool { didSet { defaults.set(tapToClick, forKey: Keys.tapToClick) } }
    @Published public var twoFingerTapRightClick: Bool { didSet { defaults.set(twoFingerTapRightClick, forKey: Keys.twoFingerTapRightClick) } }
    @Published public var bottomRightCornerRightClick: Bool { didSet { defaults.set(bottomRightCornerRightClick, forKey: Keys.bottomRightCornerRightClick) } }
    @Published public var pinchToZoomEnabled: Bool { didSet { defaults.set(pinchToZoomEnabled, forKey: Keys.pinchToZoomEnabled) } }
    @Published public var pinchZoomMode: PinchZoomMode { didSet { defaults.set(pinchZoomMode.rawValue, forKey: Keys.pinchZoomMode) } }
    @Published public var twoFingerDoubleTapSmartZoom: Bool { didSet { defaults.set(twoFingerDoubleTapSmartZoom, forKey: Keys.twoFingerDoubleTapSmartZoom) } }
    @Published public var horizontalSwipeMode: HorizontalSwipeMode { didSet { defaults.set(horizontalSwipeMode.rawValue, forKey: Keys.horizontalSwipeMode) } }
    @Published public var edgeSwipeMode: EdgeSwipeMode { didSet { defaults.set(edgeSwipeMode.rawValue, forKey: Keys.edgeSwipeMode) } }
    @Published public var l1ModifierGestures: Bool { didSet { defaults.set(l1ModifierGestures, forKey: Keys.l1ModifierGestures) } }
    @Published public var muteTogglesPause: Bool { didSet { defaults.set(muteTogglesPause, forKey: Keys.muteTogglesPause) } }
    @Published public var axisLockScroll: Bool { didSet { defaults.set(axisLockScroll, forKey: Keys.axisLockScroll) } }
    @Published public var pointerSmoothing: Double { didSet { defaults.set(pointerSmoothing, forKey: Keys.pointerSmoothing) } }
    @Published public var lightbarMode: LightbarMode { didSet { defaults.set(lightbarMode.rawValue, forKey: Keys.lightbarMode) } }
    @Published public var batteryLEDSource: BatteryLEDSource { didSet { defaults.set(batteryLEDSource.rawValue, forKey: Keys.batteryLEDSource) } }
    @Published public var playerLEDsBatteryEnabled: Bool { didSet { defaults.set(playerLEDsBatteryEnabled, forKey: Keys.playerLEDsBatteryEnabled) } }
    @Published public var airMouseEnabled: Bool { didSet { defaults.set(airMouseEnabled, forKey: Keys.airMouseEnabled) } }
    @Published public var airMouseActivationMode: AirMouseActivationMode { didSet { defaults.set(airMouseActivationMode.rawValue, forKey: Keys.airMouseActivationMode) } }
    @Published public var airMouseSensitivity: Double { didSet { defaults.set(airMouseSensitivity, forKey: Keys.airMouseSensitivity) } }
    @Published public var airMouseHorizontalBoost: Double { didSet { defaults.set(airMouseHorizontalBoost, forKey: Keys.airMouseHorizontalBoost) } }
    @Published public var airMouseHorizontalMode: AirMouseHorizontalMode { didSet { defaults.set(airMouseHorizontalMode.rawValue, forKey: Keys.airMouseHorizontalMode) } }
    @Published public var airMouseDeadzone: Double { didSet { defaults.set(airMouseDeadzone, forKey: Keys.airMouseDeadzone) } }
    @Published public var airMouseInvertY: Bool { didSet { defaults.set(airMouseInvertY, forKey: Keys.airMouseInvertY) } }
    @Published public var airMouseUseRoll: Bool { didSet { defaults.set(airMouseUseRoll, forKey: Keys.airMouseUseRoll) } }
    @Published public var palmEdgeRejectionEnabled: Bool { didSet { defaults.set(palmEdgeRejectionEnabled, forKey: Keys.palmEdgeRejectionEnabled) } }
    @Published public var buttonMappingScope: ButtonMappingScope { didSet { defaults.set(buttonMappingScope.rawValue, forKey: Keys.buttonMappingScope) } }
    @Published public var crossAction: ControllerButtonAction { didSet { defaults.set(crossAction.rawValue, forKey: Keys.crossAction) } }
    @Published public var circleAction: ControllerButtonAction { didSet { defaults.set(circleAction.rawValue, forKey: Keys.circleAction) } }
    @Published public var squareAction: ControllerButtonAction { didSet { defaults.set(squareAction.rawValue, forKey: Keys.squareAction) } }
    @Published public var triangleAction: ControllerButtonAction { didSet { defaults.set(triangleAction.rawValue, forKey: Keys.triangleAction) } }
    @Published public var r1Action: ControllerButtonAction { didSet { defaults.set(r1Action.rawValue, forKey: Keys.r1Action) } }
    @Published public var dpadMediaControlsEnabled: Bool { didSet { defaults.set(dpadMediaControlsEnabled, forKey: Keys.dpadMediaControlsEnabled) } }
    @Published public var r2CloseTabChordEnabled: Bool { didSet { defaults.set(r2CloseTabChordEnabled, forKey: Keys.r2CloseTabChordEnabled) } }
    @Published public var l2CopyPasteChordsEnabled: Bool { didSet { defaults.set(l2CopyPasteChordsEnabled, forKey: Keys.l2CopyPasteChordsEnabled) } }
    @Published public var l2AppSwitcherChordEnabled: Bool { didSet { defaults.set(l2AppSwitcherChordEnabled, forKey: Keys.l2AppSwitcherChordEnabled) } }
    @Published public var l1QuitAppChordEnabled: Bool { didSet { defaults.set(l1QuitAppChordEnabled, forKey: Keys.l1QuitAppChordEnabled) } }
    @Published public var mediaChordModifier: MediaChordModifier { didSet { defaults.set(mediaChordModifier.rawValue, forKey: Keys.mediaChordModifier) } }
    @Published public var mediaUpAction: MediaControlAction { didSet { defaults.set(mediaUpAction.rawValue, forKey: Keys.mediaUpAction) } }
    @Published public var mediaDownAction: MediaControlAction { didSet { defaults.set(mediaDownAction.rawValue, forKey: Keys.mediaDownAction) } }
    @Published public var mediaLeftAction: MediaControlAction { didSet { defaults.set(mediaLeftAction.rawValue, forKey: Keys.mediaLeftAction) } }
    @Published public var mediaRightAction: MediaControlAction { didSet { defaults.set(mediaRightAction.rawValue, forKey: Keys.mediaRightAction) } }
    @Published public var virtualKeyboardEnabled: Bool { didSet { defaults.set(virtualKeyboardEnabled, forKey: Keys.virtualKeyboardEnabled) } }
    @Published public var virtualKeyboardAutoOpen: Bool { didSet { defaults.set(virtualKeyboardAutoOpen, forKey: Keys.virtualKeyboardAutoOpen) } }
    @Published public var virtualKeyboardPosition: KeyboardPositionMode { didSet { defaults.set(virtualKeyboardPosition.rawValue, forKey: Keys.virtualKeyboardPosition) } }
    @Published public var virtualKeyboardRepeatRate: Double { didSet { defaults.set(virtualKeyboardRepeatRate, forKey: Keys.virtualKeyboardRepeatRate) } }
    @Published public var virtualKeyboardAutoCloseOnReturn: Bool { didSet { defaults.set(virtualKeyboardAutoCloseOnReturn, forKey: Keys.virtualKeyboardAutoCloseOnReturn) } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let base = GestureConfiguration()
        let airBase = AirMouseConfiguration()

        // Migrate v1 -> v2 defaults so existing installs immediately receive recalibrated
        // pointer sensitivity and safer horizontal scroll defaults.
        let savedVersion = defaults.integer(forKey: Keys.settingsVersion)
        if savedVersion < 2 {
            defaults.set(base.cursorSensitivity, forKey: Keys.cursorSensitivity)
            defaults.set(base.acceleration, forKey: Keys.acceleration)
            defaults.set(base.scrollSensitivity, forKey: Keys.scrollSensitivity)
            defaults.set(base.horizontalSwipeMode.rawValue, forKey: Keys.horizontalSwipeMode)
        }
        if savedVersion < 3 {
            // Restrict Mission Control / Exposé / Spaces shortcuts to L1 by default
            defaults.set(EdgeSwipeMode.disabled.rawValue, forKey: Keys.edgeSwipeMode)
            defaults.set(HorizontalSwipeMode.scroll.rawValue, forKey: Keys.horizontalSwipeMode)
            defaults.set(true, forKey: Keys.l1ModifierGestures)
        }
        if savedVersion < 4 {
            // Default Triangle to Spotlight Search (⌘Space) if unmapped
            if defaults.string(forKey: Keys.triangleAction) == nil ||
                defaults.string(forKey: Keys.triangleAction) == ControllerButtonAction.none.rawValue {
                defaults.set(ControllerButtonAction.spotlight.rawValue, forKey: Keys.triangleAction)
            }
        }
        if savedVersion < 5 {
            // Default Square to Toggle PS5 Keyboard if unmapped
            if defaults.string(forKey: Keys.squareAction) == nil ||
                defaults.string(forKey: Keys.squareAction) == ControllerButtonAction.none.rawValue {
                defaults.set(ControllerButtonAction.toggleKeyboard.rawValue, forKey: Keys.squareAction)
            }
        }
        if savedVersion < 6 {
            // Reliable manual open/close (Square □ / Circle ◯) avoids Chromium/Electron focus glitches
            defaults.set(false, forKey: Keys.virtualKeyboardAutoOpen)
            defaults.set(KeyboardPositionMode.bottom.rawValue, forKey: Keys.virtualKeyboardPosition)
        }
        if savedVersion < 7 {
            // Legacy placeholder
        }
        if savedVersion < 8 {
            // Prevent accidental tab closes from bare R1 bumps; use Hold R2 + R1 chord instead!
            if defaults.string(forKey: Keys.r1Action) == ControllerButtonAction.closeTab.rawValue {
                defaults.set(ControllerButtonAction.none.rawValue, forKey: Keys.r1Action)
            }
            defaults.set(true, forKey: Keys.r2CloseTabChordEnabled)
            defaults.set(Self.currentVersion, forKey: Keys.settingsVersion)
        }

        self.isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        self.cursorSensitivity = defaults.object(forKey: Keys.cursorSensitivity) as? Double ?? base.cursorSensitivity
        self.acceleration = defaults.object(forKey: Keys.acceleration) as? Double ?? base.acceleration
        self.scrollSensitivity = defaults.object(forKey: Keys.scrollSensitivity) as? Double ?? base.scrollSensitivity
        self.naturalScrolling = defaults.object(forKey: Keys.naturalScrolling) as? Bool ?? base.naturalScrolling
        self.scrollMomentum = defaults.object(forKey: Keys.scrollMomentum) as? Bool ?? base.scrollMomentum
        self.tapToClick = defaults.object(forKey: Keys.tapToClick) as? Bool ?? base.tapToClick
        self.twoFingerTapRightClick = defaults.object(forKey: Keys.twoFingerTapRightClick) as? Bool ?? base.twoFingerTapRightClick
        self.bottomRightCornerRightClick = defaults.object(forKey: Keys.bottomRightCornerRightClick) as? Bool ?? base.bottomRightCornerRightClick
        self.pinchToZoomEnabled = defaults.object(forKey: Keys.pinchToZoomEnabled) as? Bool ?? base.pinchToZoomEnabled
        self.pinchZoomMode = PinchZoomMode(rawValue: defaults.string(forKey: Keys.pinchZoomMode) ?? "") ?? base.pinchZoomMode
        self.twoFingerDoubleTapSmartZoom = defaults.object(forKey: Keys.twoFingerDoubleTapSmartZoom) as? Bool ?? base.twoFingerDoubleTapSmartZoom
        self.horizontalSwipeMode = HorizontalSwipeMode(rawValue: defaults.string(forKey: Keys.horizontalSwipeMode) ?? "") ?? base.horizontalSwipeMode
        self.edgeSwipeMode = EdgeSwipeMode(rawValue: defaults.string(forKey: Keys.edgeSwipeMode) ?? "") ?? base.edgeSwipeMode
        self.l1ModifierGestures = defaults.object(forKey: Keys.l1ModifierGestures) as? Bool ?? base.l1ModifierGestures
        self.muteTogglesPause = defaults.object(forKey: Keys.muteTogglesPause) as? Bool ?? base.muteTogglesPause
        self.axisLockScroll = defaults.object(forKey: Keys.axisLockScroll) as? Bool ?? base.axisLockScroll
        self.pointerSmoothing = defaults.object(forKey: Keys.pointerSmoothing) as? Double ?? base.pointerSmoothing
        self.lightbarMode = LightbarMode(rawValue: defaults.string(forKey: Keys.lightbarMode) ?? "") ?? .batteryAndPower
        self.batteryLEDSource = BatteryLEDSource(rawValue: defaults.string(forKey: Keys.batteryLEDSource) ?? "") ?? .mac
        self.playerLEDsBatteryEnabled = defaults.object(forKey: Keys.playerLEDsBatteryEnabled) as? Bool ?? true
        self.airMouseEnabled = defaults.object(forKey: Keys.airMouseEnabled) as? Bool ?? airBase.isEnabled
        self.airMouseActivationMode = AirMouseActivationMode(rawValue: defaults.string(forKey: Keys.airMouseActivationMode) ?? "") ?? airBase.activationMode
        self.airMouseSensitivity = defaults.object(forKey: Keys.airMouseSensitivity) as? Double ?? airBase.sensitivity
        self.airMouseHorizontalBoost = defaults.object(forKey: Keys.airMouseHorizontalBoost) as? Double ?? airBase.horizontalBoost
        self.airMouseHorizontalMode = AirMouseHorizontalMode(rawValue: defaults.string(forKey: Keys.airMouseHorizontalMode) ?? "") ?? airBase.horizontalMode
        self.airMouseDeadzone = defaults.object(forKey: Keys.airMouseDeadzone) as? Double ?? airBase.deadzoneDegPerSec
        self.airMouseInvertY = defaults.object(forKey: Keys.airMouseInvertY) as? Bool ?? airBase.invertY
        self.airMouseUseRoll = defaults.object(forKey: Keys.airMouseUseRoll) as? Bool ?? airBase.useRollForHorizontal
        self.palmEdgeRejectionEnabled = defaults.object(forKey: Keys.palmEdgeRejectionEnabled) as? Bool ?? base.palmEdgeRejectionEnabled
        self.buttonMappingScope = ButtonMappingScope(rawValue: defaults.string(forKey: Keys.buttonMappingScope) ?? "") ?? .always
        self.crossAction = ControllerButtonAction(rawValue: defaults.string(forKey: Keys.crossAction) ?? "") ?? .leftClick
        self.circleAction = ControllerButtonAction(rawValue: defaults.string(forKey: Keys.circleAction) ?? "") ?? .rightClick
        self.squareAction = ControllerButtonAction(rawValue: defaults.string(forKey: Keys.squareAction) ?? "") ?? .toggleKeyboard
        self.triangleAction = ControllerButtonAction(rawValue: defaults.string(forKey: Keys.triangleAction) ?? "") ?? .spotlight
        self.r1Action = ControllerButtonAction(rawValue: defaults.string(forKey: Keys.r1Action) ?? "") ?? .none
        self.dpadMediaControlsEnabled = defaults.object(forKey: Keys.dpadMediaControlsEnabled) as? Bool ?? true
        self.r2CloseTabChordEnabled = defaults.object(forKey: Keys.r2CloseTabChordEnabled) as? Bool ?? true
        self.l2CopyPasteChordsEnabled = defaults.object(forKey: Keys.l2CopyPasteChordsEnabled) as? Bool ?? true
        self.l2AppSwitcherChordEnabled = defaults.object(forKey: Keys.l2AppSwitcherChordEnabled) as? Bool ?? true
        self.l1QuitAppChordEnabled = defaults.object(forKey: Keys.l1QuitAppChordEnabled) as? Bool ?? true
        self.mediaChordModifier = MediaChordModifier(rawValue: defaults.string(forKey: Keys.mediaChordModifier) ?? "") ?? .r1
        self.mediaUpAction = MediaControlAction(rawValue: defaults.string(forKey: Keys.mediaUpAction) ?? "") ?? .playPause
        self.mediaDownAction = MediaControlAction(rawValue: defaults.string(forKey: Keys.mediaDownAction) ?? "") ?? .muteAudio
        self.mediaLeftAction = MediaControlAction(rawValue: defaults.string(forKey: Keys.mediaLeftAction) ?? "") ?? .previousTrack
        self.mediaRightAction = MediaControlAction(rawValue: defaults.string(forKey: Keys.mediaRightAction) ?? "") ?? .nextTrack
        self.virtualKeyboardEnabled = defaults.object(forKey: Keys.virtualKeyboardEnabled) as? Bool ?? true
        self.virtualKeyboardAutoOpen = defaults.object(forKey: Keys.virtualKeyboardAutoOpen) as? Bool ?? false
        self.virtualKeyboardPosition = KeyboardPositionMode(rawValue: defaults.string(forKey: Keys.virtualKeyboardPosition) ?? "") ?? .bottom
        self.virtualKeyboardRepeatRate = defaults.object(forKey: Keys.virtualKeyboardRepeatRate) as? Double ?? 0.085
        self.virtualKeyboardAutoCloseOnReturn = defaults.object(forKey: Keys.virtualKeyboardAutoCloseOnReturn) as? Bool ?? true
    }

    public var gestureConfiguration: GestureConfiguration {
        var config = GestureConfiguration()
        config.cursorSensitivity = cursorSensitivity
        config.acceleration = acceleration
        config.scrollSensitivity = scrollSensitivity
        config.naturalScrolling = naturalScrolling
        config.scrollMomentum = scrollMomentum
        config.tapToClick = tapToClick
        config.twoFingerTapRightClick = twoFingerTapRightClick
        config.bottomRightCornerRightClick = bottomRightCornerRightClick
        config.pinchToZoomEnabled = pinchToZoomEnabled
        config.pinchZoomMode = pinchZoomMode
        config.twoFingerDoubleTapSmartZoom = twoFingerDoubleTapSmartZoom
        config.horizontalSwipeMode = horizontalSwipeMode
        config.edgeSwipeMode = edgeSwipeMode
        config.l1ModifierGestures = l1ModifierGestures
        config.muteTogglesPause = muteTogglesPause
        config.axisLockScroll = axisLockScroll
        config.pointerSmoothing = pointerSmoothing
        config.palmEdgeRejectionEnabled = palmEdgeRejectionEnabled
        return config
    }

    public var airMouseConfiguration: AirMouseConfiguration {
        var cfg = AirMouseConfiguration()
        cfg.isEnabled = airMouseEnabled
        cfg.activationMode = airMouseActivationMode
        cfg.sensitivity = airMouseSensitivity
        cfg.horizontalBoost = airMouseHorizontalBoost
        cfg.horizontalMode = airMouseHorizontalMode
        cfg.deadzoneDegPerSec = airMouseDeadzone
        cfg.invertY = airMouseInvertY
        cfg.useRollForHorizontal = (airMouseHorizontalMode == .rollOnly)
        return cfg
    }

    public func resetToDefaults() {
        let base = GestureConfiguration()
        let airBase = AirMouseConfiguration()
        cursorSensitivity = base.cursorSensitivity
        acceleration = base.acceleration
        scrollSensitivity = base.scrollSensitivity
        naturalScrolling = base.naturalScrolling
        scrollMomentum = base.scrollMomentum
        tapToClick = base.tapToClick
        twoFingerTapRightClick = base.twoFingerTapRightClick
        bottomRightCornerRightClick = base.bottomRightCornerRightClick
        pinchToZoomEnabled = base.pinchToZoomEnabled
        pinchZoomMode = base.pinchZoomMode
        twoFingerDoubleTapSmartZoom = base.twoFingerDoubleTapSmartZoom
        horizontalSwipeMode = base.horizontalSwipeMode
        edgeSwipeMode = base.edgeSwipeMode
        l1ModifierGestures = base.l1ModifierGestures
        muteTogglesPause = base.muteTogglesPause
        axisLockScroll = base.axisLockScroll
        pointerSmoothing = base.pointerSmoothing
        lightbarMode = .batteryAndPower
        batteryLEDSource = .mac
        playerLEDsBatteryEnabled = true
        airMouseEnabled = airBase.isEnabled
        airMouseActivationMode = airBase.activationMode
        airMouseSensitivity = airBase.sensitivity
        airMouseHorizontalBoost = airBase.horizontalBoost
        airMouseHorizontalMode = airBase.horizontalMode
        airMouseDeadzone = airBase.deadzoneDegPerSec
        airMouseInvertY = airBase.invertY
        airMouseUseRoll = airBase.useRollForHorizontal
        palmEdgeRejectionEnabled = base.palmEdgeRejectionEnabled
        buttonMappingScope = .always
        crossAction = .leftClick
        circleAction = .rightClick
        squareAction = .toggleKeyboard
        triangleAction = .spotlight
        r1Action = .none
        dpadMediaControlsEnabled = true
        r2CloseTabChordEnabled = true
        l2CopyPasteChordsEnabled = true
        l2AppSwitcherChordEnabled = true
        l1QuitAppChordEnabled = true
        mediaChordModifier = .r1
        mediaUpAction = .playPause
        mediaDownAction = .muteAudio
        mediaLeftAction = .previousTrack
        mediaRightAction = .nextTrack
        virtualKeyboardEnabled = true
        virtualKeyboardAutoOpen = false
        virtualKeyboardPosition = .bottom
        virtualKeyboardRepeatRate = 0.085
        virtualKeyboardAutoCloseOnReturn = true
    }
}
