import Foundation

/// Transport type used by the connected DualSense controller.
public enum ControllerTransport: String, Codable, Sendable {
    case usb = "USB"
    case bluetooth = "Bluetooth"
    case unknown = "Unknown"
}

/// Model identifier for Sony DualSense family controllers.
public enum ControllerModel: String, Codable, Sendable {
    case dualSense = "DualSense"
    case dualSenseEdge = "DualSense Edge"
}

/// Raw 3-axis gyroscope reading from the DualSense IMU (`Int16` LE, ~16.384 LSB per deg/s).
public struct GyroData: Equatable, Sendable {
    public let x: Int16 // Pitch (tilt up/down)
    public let y: Int16 // Yaw (turn left/right)
    public let z: Int16 // Roll (twist left/right)

    public init(x: Int16 = 0, y: Int16 = 0, z: Int16 = 0) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = GyroData()

    /// Approximate angular velocity in degrees per second (raw DualSense ±2000 dps range).
    public var degPerSecX: Double { Double(x) / 16.384 }
    public var degPerSecY: Double { Double(y) / 16.384 }
    public var degPerSecZ: Double { Double(z) / 16.384 }
}

/// Raw 3-axis accelerometer reading from the DualSense IMU (`Int16` LE, ~8192 LSB per g).
public struct AccelData: Equatable, Sendable {
    public let x: Int16
    public let y: Int16
    public let z: Int16

    public init(x: Int16 = 0, y: Int16 = 0, z: Int16 = 0) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = AccelData()

    public var gx: Double { Double(x) / 8192.0 }
    public var gy: Double { Double(y) / 8192.0 }
    public var gz: Double { Double(z) / 8192.0 }
}

/// Represents a single touch contact reported by the DualSense touchpad.
/// Raw DualSense coordinates span X: 0...1919, Y: 0...1079.
public struct TouchPoint: Equatable, Sendable {
    public static let maxX: Double = 1919.0
    public static let maxY: Double = 1079.0

    public let trackingID: UInt8
    public let isActive: Bool
    public let x: Int
    public let y: Int

    public var normalizedX: Double {
        min(max(Double(x) / Self.maxX, 0.0), 1.0)
    }

    public var normalizedY: Double {
        min(max(Double(y) / Self.maxY, 0.0), 1.0)
    }

    public init(trackingID: UInt8, isActive: Bool, x: Int, y: Int) {
        self.trackingID = trackingID
        self.isActive = isActive
        self.x = x
        self.y = y
    }

    public static let inactive = TouchPoint(trackingID: 0, isActive: false, x: 0, y: 0)
}

/// Battery and power delivery state decoded from DualSense `status[0]`.
public enum BatteryState: Equatable, Sendable {
    case discharging(percent: Int)
    case charging(percent: Int)
    /// Fully charged while connected to power — DualSense bypasses battery and runs on AC/USB directly.
    case fullAC
    /// Controller reported an abnormal/not-charging power status nibble.
    case fault(code: UInt8, percent: Int)
    case unknown

    public var displayText: String {
        switch self {
        case .discharging(let percent): return "\(percent)%"
        case .charging(let percent): return "\(percent)% ⚡"
        case .fullAC: return "100% AC"
        case .fault(_, let percent): return "\(percent)% !"
        case .unknown: return "—"
        }
    }

    public var detailedStatusText: String {
        switch self {
        case .discharging(let percent):
            if percent <= 20 { return "Low Battery (\(percent)%)" }
            return "On Battery (\(percent)%)"
        case .charging(let percent):
            return "Charging (\(percent)%)"
        case .fullAC:
            return "Full • Direct AC Power"
        case .fault(let code, let percent):
            return "Power Alert 0x\(String(code, radix: 16).uppercased()) (\(percent)%)"
        case .unknown:
            return "Unknown"
        }
    }

    public var percentValue: Int? {
        switch self {
        case .discharging(let percent), .charging(let percent), .fault(_, let percent):
            return percent
        case .fullAC:
            return 100
        case .unknown:
            return nil
        }
    }

    public var isCharging: Bool {
        if case .charging = self { return true }
        return false
    }

    public var isDirectAC: Bool {
        if case .fullAC = self { return true }
        return false
    }
}

/// Parsed button, analog trigger, gyroscope, battery, and touchpad snapshot from a DualSense HID report.
public struct DualSenseState: Equatable, Sendable {
    public let reportID: UInt8
    public let transport: ControllerTransport
    public let touch0: TouchPoint
    public let touch1: TouchPoint
    public let touchpadButton: Bool
    public let muteButton: Bool
    public let psButton: Bool
    public let l1Button: Bool
    public let r1Button: Bool
    public let l2Value: UInt8
    public let r2Value: UInt8
    public let l2Button: Bool
    public let r2Button: Bool
    public let createButton: Bool
    public let optionsButton: Bool
    public let dpadUp: Bool
    public let dpadDown: Bool
    public let dpadLeft: Bool
    public let dpadRight: Bool
    public let leftStickX: UInt8
    public let leftStickY: UInt8
    public let squareButton: Bool
    public let crossButton: Bool
    public let circleButton: Bool
    public let triangleButton: Bool
    public let gyro: GyroData
    public let accel: AccelData
    public let battery: BatteryState
    public let timestamp: TimeInterval

    public var activeTouches: [TouchPoint] {
        var result: [TouchPoint] = []
        if touch0.isActive { result.append(touch0) }
        if touch1.isActive { result.append(touch1) }
        return result
    }

    public init(
        reportID: UInt8,
        transport: ControllerTransport,
        touch0: TouchPoint,
        touch1: TouchPoint,
        touchpadButton: Bool,
        muteButton: Bool,
        psButton: Bool = false,
        l1Button: Bool = false,
        r1Button: Bool = false,
        l2Value: UInt8 = 0,
        r2Value: UInt8 = 0,
        l2Button: Bool = false,
        r2Button: Bool = false,
        createButton: Bool = false,
        optionsButton: Bool = false,
        dpadUp: Bool = false,
        dpadDown: Bool = false,
        dpadLeft: Bool = false,
        dpadRight: Bool = false,
        leftStickX: UInt8 = 128,
        leftStickY: UInt8 = 128,
        squareButton: Bool = false,
        crossButton: Bool = false,
        circleButton: Bool = false,
        triangleButton: Bool = false,
        gyro: GyroData = .zero,
        accel: AccelData = .zero,
        battery: BatteryState = .unknown,
        timestamp: TimeInterval = 0
    ) {
        self.reportID = reportID
        self.transport = transport
        self.touch0 = touch0
        self.touch1 = touch1
        self.touchpadButton = touchpadButton
        self.muteButton = muteButton
        self.psButton = psButton
        self.l1Button = l1Button
        self.r1Button = r1Button
        self.l2Value = l2Value
        self.r2Value = r2Value
        self.l2Button = l2Button
        self.r2Button = r2Button
        self.createButton = createButton
        self.optionsButton = optionsButton
        self.dpadUp = dpadUp
        self.dpadDown = dpadDown
        self.dpadLeft = dpadLeft
        self.dpadRight = dpadRight
        self.leftStickX = leftStickX
        self.leftStickY = leftStickY
        self.squareButton = squareButton
        self.crossButton = crossButton
        self.circleButton = circleButton
        self.triangleButton = triangleButton
        self.gyro = gyro
        self.accel = accel
        self.battery = battery
        self.timestamp = timestamp
    }
}

/// High-level macOS pointer/gesture actions emitted by `GestureEngine` or `AirMouseEngine`.
public enum GestureAction: Equatable, Sendable {
    case moveCursor(dx: Double, dy: Double)
    case leftMouseDown
    case leftMouseUp
    case leftClick
    case rightMouseDown
    case rightMouseUp
    case rightClick
    case middleMouseDown
    case middleMouseUp
    case scroll(dx: Double, dy: Double, phase: ScrollPhase)
    case magnify(delta: Double, phase: GesturePhase)
    case smartZoom
    case switchSpaceLeft
    case switchSpaceRight
    case missionControl
    case appExpose
    case showDesktop
    case browserBack
    case browserForward
    case playPause
    case spotlight
    case closeTab
    case copySelection
    case pasteSelection
    case quitApp
    case switchApp
    case toggleKeyboard
    case volumeUp
    case volumeDown
    case brightnessUp
    case brightnessDown
    case mediaPlayPause
    case mediaNext
    case mediaPrevious
    case mediaMute
    case scrollStep(dy: Double)
    case toggleAirMouse
    case togglePause
}

public enum ScrollPhase: Equatable, Sendable {
    case began
    case changed
    case ended
}

public enum GesturePhase: Equatable, Sendable {
    case began
    case changed
    case ended
}

/// Human-readable active gesture badge for the visualizer UI.
public enum ActiveGestureKind: String, Sendable {
    case idle = "Ready"
    case moving = "Move"
    case dragging = "Drag"
    case scrolling = "Scroll"
    case momentum = "Momentum"
    case pinching = "Pinch Zoom"
    case swipeSpaceLeft = "Space ←"
    case swipeSpaceRight = "Space →"
    case browserBack = "Back ←"
    case browserForward = "Forward →"
    case missionControl = "Mission Control"
    case appExpose = "App Exposé"
    case showDesktop = "Show Desktop"
    case leftClick = "Left Click"
    case rightClick = "Right Click"
    case smartZoom = "Smart Zoom"
    case spotlight = "Spotlight"
    case closeTab = "Close (⌘W)"
    case copy = "Copy (⌘C)"
    case paste = "Paste (⌘V)"
    case quitApp = "Quit App (⌘Q)"
    case switchApp = "Switch App (⌘Tab)"
    case keyboard = "Keyboard"
    case volume = "Volume"
    case brightness = "Brightness"
    case media = "Media"
    case airMouse = "Air Gesture"
    case paused = "Paused"
}
