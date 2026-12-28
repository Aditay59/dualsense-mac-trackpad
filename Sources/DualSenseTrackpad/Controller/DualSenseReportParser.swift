import Foundation

/// Parses raw Sony DualSense (USB `0x01` & Bluetooth `0x31`) HID input reports
/// into strongly-typed `DualSenseState` values, and builds RGB + Player LED output reports.
///
/// Layout verified against Linux `hid-playstation.c` (`struct dualsense_input_report`):
/// - USB report `0x01` (64 bytes): 1-byte header (`[0] = 0x01`), payload starts at index 1.
/// - Bluetooth report `0x31` (78 bytes): 2-byte header (`[0] = 0x31`, `[1] = seq/tag`), payload starts at index 2.
///
/// Payload offsets (relative to payload start):
/// - `4`: `z` (L2 analog trigger 0..255)
/// - `5`: `rz` (R2 analog trigger 0..255)
/// - `7`: `buttons[0]` (D-pad low nibble, Square/Cross/Circle/Triangle high nibble)
/// - `8`: `buttons[1]` (L1=0x01, R1=0x02, L2=0x04, R2=0x08, Create=0x10, Options=0x20, L3=0x40, R3=0x80)
/// - `9`: `buttons[2]` (PS=0x01, TouchpadClick=0x02, Mute=0x04)
/// - `15..20`: `gyro[3]` (signed 16-bit LE: pitch X, yaw Y, roll Z)
/// - `32..35`: `points[0]` (contact, x_lo, x_hi:4 | y_lo:4, y_hi)
/// - `36..39`: `points[1]` (contact, x_lo, x_hi:4 | y_lo:4, y_hi)
/// - `52`: `status[0]` (battery capacity 0..10 in low nibble, charging/AC status in high nibble)
public enum DualSenseReportParser {
    public static let sonyVendorID: Int = 0x054C
    public static let dualSenseProductID: Int = 0x0CE6
    public static let dualSenseEdgeProductID: Int = 0x0DF2

    public static let usbReportID: UInt8 = 0x01
    public static let bluetoothFullReportID: UInt8 = 0x31

    public static let minimumUSBReportLength = 41
    public static let minimumBTReportLength = 42

    public static func parse(
        bytes: [UInt8],
        transport: ControllerTransport = .unknown,
        timestamp: TimeInterval = 0
    ) -> DualSenseState? {
        guard let reportID = bytes.first else { return nil }

        let payloadOffset: Int
        let resolvedTransport: ControllerTransport

        if reportID == bluetoothFullReportID && bytes.count >= minimumBTReportLength {
            payloadOffset = 2
            resolvedTransport = .bluetooth
        } else if reportID == usbReportID && bytes.count >= minimumUSBReportLength {
            payloadOffset = 1
            resolvedTransport = (transport == .unknown) ? .usb : transport
        } else {
            return nil
        }

        let lx = bytes[payloadOffset + 0]
        let ly = bytes[payloadOffset + 1]
        let l2Value = bytes[payloadOffset + 4]
        let r2Value = bytes[payloadOffset + 5]
        let b0 = bytes[payloadOffset + 7]
        let b1 = bytes[payloadOffset + 8]
        let b2 = bytes[payloadOffset + 9]

        let dpad = b0 & 0x0F
        let dpadUp = (dpad == 0 || dpad == 1 || dpad == 7)
        let dpadRight = (dpad == 1 || dpad == 2 || dpad == 3)
        let dpadDown = (dpad == 3 || dpad == 4 || dpad == 5)
        let dpadLeft = (dpad == 5 || dpad == 6 || dpad == 7)

        let gyro = GyroData(
            x: readInt16LE(bytes: bytes, offset: payloadOffset + 15),
            y: readInt16LE(bytes: bytes, offset: payloadOffset + 17),
            z: readInt16LE(bytes: bytes, offset: payloadOffset + 19)
        )

        let accel = AccelData(
            x: readInt16LE(bytes: bytes, offset: payloadOffset + 21),
            y: readInt16LE(bytes: bytes, offset: payloadOffset + 23),
            z: readInt16LE(bytes: bytes, offset: payloadOffset + 25)
        )

        let touch0 = parseTouchPoint(bytes: bytes, offset: payloadOffset + 32)
        let touch1 = parseTouchPoint(bytes: bytes, offset: payloadOffset + 36)

        let battery: BatteryState
        if bytes.count > payloadOffset + 52 {
            battery = parseBattery(statusByte: bytes[payloadOffset + 52])
        } else {
            battery = .unknown
        }

        return DualSenseState(
            reportID: reportID,
            transport: resolvedTransport,
            touch0: touch0,
            touch1: touch1,
            touchpadButton: (b2 & 0x02) != 0,
            muteButton: (b2 & 0x04) != 0,
            psButton: (b2 & 0x01) != 0,
            l1Button: (b1 & 0x01) != 0,
            r1Button: (b1 & 0x02) != 0,
            l2Value: l2Value,
            r2Value: r2Value,
            l2Button: (b1 & 0x04) != 0 || l2Value > 70,
            r2Button: (b1 & 0x08) != 0 || r2Value > 70,
            createButton: (b1 & 0x10) != 0,
            optionsButton: (b1 & 0x20) != 0,
            dpadUp: dpadUp,
            dpadDown: dpadDown,
            dpadLeft: dpadLeft,
            dpadRight: dpadRight,
            leftStickX: lx,
            leftStickY: ly,
            squareButton: (b0 & 0x10) != 0,
            crossButton: (b0 & 0x20) != 0,
            circleButton: (b0 & 0x40) != 0,
            triangleButton: (b0 & 0x80) != 0,
            gyro: gyro,
            accel: accel,
            battery: battery,
            timestamp: timestamp
        )
    }

    /// Returns true if the incoming packet is the short Bluetooth report `0x01`
    /// that indicates the controller has not yet been switched to full report `0x31`.
    public static func isShortBluetoothReport(bytes: [UInt8], transport: ControllerTransport) -> Bool {
        guard let reportID = bytes.first else { return false }
        return reportID == usbReportID && bytes.count < minimumUSBReportLength && transport == .bluetooth
    }

    private static func readInt16LE(bytes: [UInt8], offset: Int) -> Int16 {
        guard offset + 1 < bytes.count else { return 0 }
        let raw = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        return Int16(bitPattern: raw)
    }

    private static func parseTouchPoint(bytes: [UInt8], offset: Int) -> TouchPoint {
        guard offset + 3 < bytes.count else { return .inactive }
        let contact = bytes[offset]
        let isActive = (contact & 0x80) == 0
        let trackingID = contact & 0x7F
        let x = Int(bytes[offset + 1]) | (Int(bytes[offset + 2] & 0x0F) << 8)
        let y = (Int(bytes[offset + 2] & 0xF0) >> 4) | (Int(bytes[offset + 3]) << 4)
        return TouchPoint(trackingID: trackingID, isActive: isActive, x: x, y: y)
    }

    private static func parseBattery(statusByte: UInt8) -> BatteryState {
        let rawLevel = Int(statusByte & 0x0F)
        let chargingStatus = (statusByte >> 4) & 0x0F
        let clampedLevel = min(rawLevel, 10)
        let percent = min(clampedLevel * 10 + 5, 100)

        switch chargingStatus {
        case 0x00:
            // Discharging: 0..10 maps cleanly to 0%..100%
            return .discharging(percent: min(clampedLevel * 10, 100))
        case 0x01:
            // Actively charging via USB / dock
            return .charging(percent: percent)
        case 0x02:
            // Fully charged while on external power -> DualSense uses AC/USB directly
            return .fullAC
        default:
            // Fault / temperature / voltage / unsupported charger nibble
            return .fault(code: chargingStatus, percent: min(clampedLevel * 10, 100))
        }
    }

    /// Computes a 5-LED bar bitmask (under the touchpad) representing battery charge 0..100%.
    public static func playerLEDMask(for battery: BatteryState) -> UInt8 {
        guard let percent = battery.percentValue else { return 0x00 }
        switch percent {
        case 85...100: return 0x1F // 5 LEDs
        case 65..<85:  return 0x0F // 4 LEDs
        case 45..<65:  return 0x07 // 3 LEDs
        case 25..<45:  return 0x03 // 2 LEDs
        case 1..<25:   return 0x01 // 1 LED
        default:       return 0x00
        }
    }

    /// Builds an output report setting the DualSense RGB lightbar and optionally the 5 player LEDs.
    /// - USB Output Report `0x02` (48 bytes): `valid_flag1` at index 2, `player_leds` at 44, RGB at 45..47.
    /// - BT Output Report `0x31` (78 bytes): `valid_flag1` at index 4, `player_leds` at 46, RGB at 47..49, CRC-32 at 74..77.
    public static func buildLEDReport(
        transport: ControllerTransport,
        red: UInt8,
        green: UInt8,
        blue: UInt8,
        playerLEDs: UInt8? = nil,
        btSequence: UInt8 = 0
    ) -> [UInt8]? {
        var validFlag1: UInt8 = 0x04 // Lightbar control enable
        if playerLEDs != nil {
            validFlag1 |= 0x10 // Player indicator LEDs control enable
        }

        switch transport {
        case .usb:
            var report = [UInt8](repeating: 0, count: 48)
            report[0] = 0x02          // USB Output Report ID
            report[1] = 0x00          // valid_flag0
            report[2] = validFlag1
            if let leds = playerLEDs {
                report[44] = leds & 0x1F
            }
            report[45] = red
            report[46] = green
            report[47] = blue
            return report

        case .bluetooth:
            var report = [UInt8](repeating: 0, count: 78)
            report[0] = 0x31          // BT Output Report ID
            report[1] = ((btSequence & 0x0F) << 4) // seq_tag
            report[2] = 0x10          // DS_OUTPUT_TAG
            report[3] = 0x00          // valid_flag0
            report[4] = validFlag1
            if let leds = playerLEDs {
                report[46] = leds & 0x1F
            }
            report[47] = red
            report[48] = green
            report[49] = blue
            DualSenseCRC32.appendBluetoothCRC32(to: &report, seed: 0xA2)
            return report

        case .unknown:
            return nil
        }
    }

    /// Convenience wrapper preserving earlier API.
    public static func buildLightbarReport(
        transport: ControllerTransport,
        red: UInt8,
        green: UInt8,
        blue: UInt8,
        btSequence: UInt8 = 0
    ) -> [UInt8]? {
        buildLEDReport(transport: transport, red: red, green: green, blue: blue, playerLEDs: nil, btSequence: btSequence)
    }
}
