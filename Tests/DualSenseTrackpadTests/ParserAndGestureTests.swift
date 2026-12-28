import Foundation
import Testing
@testable import DualSenseTrackpad

@Suite("DualSense Parser, LED, Gesture & Air Mouse")
struct ParserAndGestureTests {
    // MARK: - Helpers

    private func makeUSBReport(
        touch0: (active: Bool, id: UInt8, x: Int, y: Int)? = nil,
        touch1: (active: Bool, id: UInt8, x: Int, y: Int)? = nil,
        touchpadClick: Bool = false,
        muteClick: Bool = false,
        l1: Bool = false,
        l2Value: UInt8 = 0,
        r2Value: UInt8 = 0,
        gyro: (x: Int16, y: Int16, z: Int16) = (0, 0, 0),
        batteryByte: UInt8 = 0x07
    ) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 64)
        bytes[0] = 0x01 // USB Report ID
        bytes[1 + 4] = l2Value
        bytes[1 + 5] = r2Value
        bytes[1 + 7] = 0x08 // Neutral D-pad
        bytes[1 + 8] = l1 ? 0x01 : 0x00
        bytes[1 + 9] = (touchpadClick ? 0x02 : 0x00) | (muteClick ? 0x04 : 0x00)

        writeInt16LE(gyro.x, into: &bytes, offset: 1 + 15)
        writeInt16LE(gyro.y, into: &bytes, offset: 1 + 17)
        writeInt16LE(gyro.z, into: &bytes, offset: 1 + 19)

        writeTouchPoint(touch0, into: &bytes, offset: 1 + 32)
        writeTouchPoint(touch1, into: &bytes, offset: 1 + 36)
        bytes[1 + 52] = batteryByte
        return bytes
    }

    private func makeBTReport(
        touch0: (active: Bool, id: UInt8, x: Int, y: Int)? = nil,
        touch1: (active: Bool, id: UInt8, x: Int, y: Int)? = nil,
        touchpadClick: Bool = false,
        batteryByte: UInt8 = 0x15
    ) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 78)
        bytes[0] = 0x31 // BT Full Report ID
        bytes[1] = 0x02 // Sequence/tag byte
        bytes[2 + 7] = 0x08 // Neutral D-pad
        bytes[2 + 9] = touchpadClick ? 0x02 : 0x00

        writeTouchPoint(touch0, into: &bytes, offset: 2 + 32)
        writeTouchPoint(touch1, into: &bytes, offset: 2 + 36)
        bytes[2 + 52] = batteryByte
        return bytes
    }

    private func writeInt16LE(_ value: Int16, into bytes: inout [UInt8], offset: Int) {
        let bits = UInt16(bitPattern: value)
        bytes[offset] = UInt8(bits & 0xFF)
        bytes[offset + 1] = UInt8((bits >> 8) & 0xFF)
    }

    private func writeTouchPoint(_ pt: (active: Bool, id: UInt8, x: Int, y: Int)?, into bytes: inout [UInt8], offset: Int) {
        guard let pt else {
            bytes[offset] = 0x80 // inactive
            return
        }
        bytes[offset] = (pt.active ? 0x00 : 0x80) | (pt.id & 0x7F)
        bytes[offset + 1] = UInt8(pt.x & 0xFF)
        bytes[offset + 2] = UInt8(((pt.x >> 8) & 0x0F) | ((pt.y & 0x0F) << 4))
        bytes[offset + 3] = UInt8((pt.y >> 4) & 0xFF)
    }

    // MARK: - Parser & LED Tests

    @Test("Parses USB report 0x01 coordinates, gyro, triggers, and battery")
    func parseUSBReportCoordinatesAndButtons() throws {
        let bytes = makeUSBReport(
            touch0: (active: true, id: 12, x: 1523, y: 745),
            touch1: (active: false, id: 13, x: 100, y: 200),
            touchpadClick: true,
            muteClick: true,
            l1: true,
            l2Value: 10,
            r2Value: 200,
            gyro: (x: -164, y: 328, z: -82),
            batteryByte: 0x08
        )

        let state = try #require(DualSenseReportParser.parse(bytes: bytes, transport: .usb, timestamp: 1.0))

        #expect(state.transport == .usb)
        #expect(state.reportID == 0x01)
        #expect(state.touch0.x == 1523)
        #expect(state.touch0.y == 745)
        #expect(!state.touch1.isActive)
        #expect(state.touchpadButton)
        #expect(state.muteButton)
        #expect(state.l1Button)
        #expect(!state.l2Button)
        #expect(state.r2Button)
        #expect(state.gyro.x == -164)
        #expect(state.gyro.y == 328)
        #expect(state.gyro.z == -82)
        #expect(state.battery == .discharging(percent: 80))
    }

    @Test("Parses Full Direct AC Power status (0x2x) and fault codes")
    func parseFullACAndFaultBattery() throws {
        let acBytes = makeUSBReport(batteryByte: 0x2A)
        let acState = try #require(DualSenseReportParser.parse(bytes: acBytes, transport: .usb, timestamp: 1.0))
        #expect(acState.battery == .fullAC)
        #expect(acState.battery.isDirectAC)

        let faultBytes = makeUSBReport(batteryByte: 0xA4)
        let faultState = try #require(DualSenseReportParser.parse(bytes: faultBytes, transport: .usb, timestamp: 1.0))
        #expect(faultState.battery == .fault(code: 0x0A, percent: 40))
    }

    @Test("Parses Bluetooth full report 0x31 offsets and charging state")
    func parseBluetoothReportOffsetsAndBattery() throws {
        let bytes = makeBTReport(
            touch0: (active: true, id: 4, x: 960, y: 540),
            touch1: (active: true, id: 5, x: 1919, y: 1079),
            touchpadClick: true,
            batteryByte: 0x15
        )

        let state = try #require(DualSenseReportParser.parse(bytes: bytes, transport: .bluetooth, timestamp: 2.0))
        #expect(state.transport == .bluetooth)
        #expect(state.reportID == 0x31)
        #expect(state.touch0.x == 960)
        #expect(state.touch1.x == 1919)
        #expect(state.battery == .charging(percent: 55))
    }

    @Test("Detects short Bluetooth 0x01 report")
    func shortBluetoothReportDetection() {
        var shortBT = [UInt8](repeating: 0, count: 10)
        shortBT[0] = 0x01
        #expect(DualSenseReportParser.isShortBluetoothReport(bytes: shortBT, transport: .bluetooth))
        #expect(!DualSenseReportParser.isShortBluetoothReport(bytes: shortBT, transport: .usb))
    }

    @Test("Builds valid Bluetooth LED + player LED report 0x31 with CRC-32")
    func bluetoothLEDReportCRC32() throws {
        let report = try #require(DualSenseReportParser.buildLEDReport(
            transport: .bluetooth,
            red: 0,
            green: 215,
            blue: 255,
            playerLEDs: 0x1F,
            btSequence: 3
        ))
        #expect(report.count == 78)
        #expect(report[0] == 0x31)
        #expect(report[4] == 0x14) // lightbar + player LED flags
        #expect(report[46] == 0x1F)
        #expect(report[47] == 0)
        #expect(report[48] == 215)
        #expect(report[49] == 255)

        let expectedCRC = DualSenseCRC32.compute(seed: 0xA2, bytes: report[0..<74])
        let storedCRC = UInt32(report[74])
            | (UInt32(report[75]) << 8)
            | (UInt32(report[76]) << 16)
            | (UInt32(report[77]) << 24)
        #expect(storedCRC == expectedCRC)
    }

    @Test("Battery LED color engine distinguishes AC, charging, discharging, low, and fault")
    func batteryLEDColors() throws {
        let ac = try #require(DualSenseManager.computeBatteryLEDColor(battery: .fullAC, isEnabled: true, mode: .batteryAndPower, pulsePhase: 0))
        #expect(ac.r == 0 && ac.g > 200 && ac.b == 255)

        let charging = try #require(DualSenseManager.computeBatteryLEDColor(battery: .charging(percent: 45), isEnabled: true, mode: .batteryAndPower, pulsePhase: .pi / 2))
        #expect(charging.r > 200 && charging.g > 120 && charging.b == 0)

        let low = try #require(DualSenseManager.computeBatteryLEDColor(battery: .discharging(percent: 15), isEnabled: true, mode: .batteryAndPower, pulsePhase: .pi / 2))
        #expect(low.r > 200 && low.g < 40)

        let high = try #require(DualSenseManager.computeBatteryLEDColor(battery: .discharging(percent: 90), isEnabled: true, mode: .batteryAndPower, pulsePhase: 0))
        #expect(high.g > 200 && high.r < 40)

        #expect(DualSenseReportParser.playerLEDMask(for: .fullAC) == 0x1F)
        #expect(DualSenseReportParser.playerLEDMask(for: .discharging(percent: 50)) == 0x07)
        #expect(DualSenseReportParser.playerLEDMask(for: .discharging(percent: 10)) == 0x01)
    }

    // MARK: - GestureEngine Precision & Stability Tests

    @Test("1-finger move uses calibrated precision speed without overshooting")
    func oneFingerMovePrecisionSpeed() {
        let engine = GestureEngine()
        let s1 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 500, y: 500),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.000
        )
        let s2 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 520, y: 505),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.090
        )

        #expect(engine.process(state: s1, isEnabled: true).isEmpty)
        let actions = engine.process(state: s2, isEnabled: true)
        if case .moveCursor(let dx, let dy)? = actions.first {
            #expect(dx > 0 && dx < 6.0)
            #expect(dy > 0 && dy < 3.0)
        } else {
            Issue.record("Expected moveCursor action, got \(actions)")
        }
    }

    @Test("Two-finger landing grace prevents cursor jump before finger 2 arrives")
    func twoFingerLandingGrace() {
        let engine = GestureEngine()
        let f1Down = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 500, y: 500),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.000
        )
        let f1TinyMove = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 506, y: 504),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.020
        )
        let f2Lands = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 506, y: 504),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 680, y: 504),
            touchpadButton: false, muteButton: false, timestamp: 1.035
        )

        let a1 = engine.process(state: f1Down, isEnabled: true)
        let a2 = engine.process(state: f1TinyMove, isEnabled: true)
        let a3 = engine.process(state: f2Lands, isEnabled: true)
        #expect(a1.isEmpty)
        #expect(a2.isEmpty)
        #expect(a3.isEmpty)
    }

    @Test("Lifting one finger after scroll does NOT move the cursor")
    func postScrollLiftDoesNotMoveCursor() {
        let engine = GestureEngine()
        let start = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 600, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 800, y: 500),
            touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        let scroll = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 600, y: 420),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 800, y: 420),
            touchpadButton: false, muteButton: false, timestamp: 1.02
        )
        let oneLifts = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 620, y: 390),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.04
        )
        let stillDraggingOne = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 660, y: 360),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.08
        )

        _ = engine.process(state: start, isEnabled: true)
        _ = engine.process(state: scroll, isEnabled: true)
        let liftActions = engine.process(state: oneLifts, isEnabled: true)
        let afterActions = engine.process(state: stillDraggingOne, isEnabled: true)

        #expect(!liftActions.contains(where: { if case .moveCursor = $0 { return true }; return false }))
        #expect(!afterActions.contains(where: { if case .moveCursor = $0 { return true }; return false }))
    }

    @Test("Physical click freezes small thumb roll jitter")
    func clickPressFreezeWindow() {
        let engine = GestureEngine()
        let press = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 500, y: 500),
            touch1: .inactive, touchpadButton: true, muteButton: false, timestamp: 1.000
        )
        let slightRoll = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 512, y: 508),
            touch1: .inactive, touchpadButton: true, muteButton: false, timestamp: 1.030
        )

        #expect(engine.process(state: press, isEnabled: true) == [.leftMouseDown])
        #expect(engine.process(state: slightRoll, isEnabled: true).isEmpty)
    }

    @Test("1-finger quick tap produces left click")
    func oneFingerTapProducesLeftClick() {
        let engine = GestureEngine()
        let down = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 400, y: 400),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        let up = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.08
        )

        _ = engine.process(state: down, isEnabled: true)
        #expect(engine.process(state: up, isEnabled: true) == [.leftClick])
    }

    @Test("Jittery thumb-roll 1-finger tap still fires left click without cursor drift")
    func jitteryTapStillProducesStableLeftClick() {
        let engine = GestureEngine()
        let frames: [(Int, Int, Double)] = [
            (600, 500, 1.000),
            (612, 506, 1.015),
            (602, 512, 1.030),
            (618, 504, 1.045),
            (605, 514, 1.060),
            (619, 508, 1.070)
        ]
        var cursorMoved = false
        for (x, y, t) in frames {
            let s = DualSenseState(
                reportID: 0x01, transport: .usb,
                touch0: TouchPoint(trackingID: 1, isActive: true, x: x, y: y),
                touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: t
            )
            let actions = engine.process(state: s, isEnabled: true)
            if actions.contains(where: { if case .moveCursor = $0 { return true }; return false }) {
                cursorMoved = true
            }
        }
        let up = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.12
        )
        #expect(!cursorMoved)
        #expect(engine.process(state: up, isEnabled: true) == [.leftClick])
    }

    @Test("2-finger quick tap produces right click after confirmed multi-frame contact")
    func twoFingerTapProducesRightClick() {
        let engine = GestureEngine()
        let f1 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 400, y: 400),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 580, y: 400),
            touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        let f2 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 402, y: 400),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 582, y: 400),
            touchpadButton: false, muteButton: false, timestamp: 1.01
        )
        let f3 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 402, y: 400),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 582, y: 400),
            touchpadButton: false, muteButton: false, timestamp: 1.02
        )
        let up = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false, timestamp: 1.09
        )

        _ = engine.process(state: f1, isEnabled: true)
        _ = engine.process(state: f2, isEnabled: true)
        _ = engine.process(state: f3, isEnabled: true)
        #expect(engine.process(state: up, isEnabled: true) == [.rightClick])
    }

    @Test("Opposite-edge resting thumbs never turn a left tap into a right click")
    func oppositeEdgeThumbsDoNotTriggerRightClick() {
        let engine = GestureEngine()
        let f1 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 250, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 1750, y: 500), // sep = 1500 > 950
            touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        let f2 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 252, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 1750, y: 500),
            touchpadButton: false, muteButton: false, timestamp: 1.02
        )
        let f3 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 252, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 1750, y: 500),
            touchpadButton: false, muteButton: false, timestamp: 1.04
        )
        let up = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false, timestamp: 1.09
        )

        _ = engine.process(state: f1, isEnabled: true)
        _ = engine.process(state: f2, isEnabled: true)
        _ = engine.process(state: f3, isEnabled: true)
        #expect(engine.process(state: up, isEnabled: true) == [.leftClick])
    }

    @Test("Bottom-right physical click right-clicks; bottom-left left-clicks")
    func bottomRightVsBottomLeftPhysicalClick() {
        let engine = GestureEngine()
        let rightCornerPress = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 1500, y: 800),
            touch1: .inactive, touchpadButton: true, muteButton: false, timestamp: 1.00
        )
        let release1 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 1500, y: 800),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.08
        )
        let leftCornerPress = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 2, isActive: true, x: 400, y: 800),
            touch1: .inactive, touchpadButton: true, muteButton: false, timestamp: 1.20
        )
        let release2 = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 2, isActive: true, x: 400, y: 800),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.28
        )

        #expect(engine.process(state: rightCornerPress, isEnabled: true) == [.rightMouseDown])
        #expect(engine.process(state: release1, isEnabled: true) == [.rightMouseUp])
        #expect(engine.process(state: leftCornerPress, isEnabled: true) == [.leftMouseDown])
        #expect(engine.process(state: release2, isEnabled: true) == [.leftMouseUp])
    }

    @Test("Smart gravity-aligned gyro moves horizontally even when controller is tilted")
    func airMouseSmartGravityHorizontalWhenTilted() {
        var cfg = AirMouseConfiguration()
        cfg.isEnabled = true
        cfg.activationMode = .holdR2
        cfg.horizontalMode = .smartGravity
        cfg.horizontalBoost = 1.65
        let air = AirMouseEngine(configuration: cfg)

        // Feed tilted gravity vector (pure Z) so smart projection blends Z rotation
        for i in 0..<40 {
            let settle = DualSenseState(
                reportID: 0x01, transport: .usb,
                touch0: .inactive, touch1: .inactive,
                touchpadButton: false, muteButton: false,
                r2Button: false,
                gyro: .zero,
                accel: AccelData(x: 0, y: 0, z: 8192),
                timestamp: Double(i) * 0.01
            )
            _ = air.process(state: settle, touchpadIsActive: false)
        }

        let turnRightTilted = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            r2Button: true,
            gyro: GyroData(x: 0, y: 0, z: -400),
            accel: AccelData(x: 0, y: 0, z: 8192),
            timestamp: 0.50
        )
        if case .moveCursor(let dx, _)? = air.process(state: turnRightTilted, touchpadIsActive: false) {
            #expect(dx > 0)
        } else {
            Issue.record("Expected horizontal cursor move when tilted in Smart Gravity mode")
        }
    }

    @Test("Parses accelerometer X/Y/Z from USB input report")
    func parseAccelerometerData() throws {
        var bytes = makeUSBReport()
        writeInt16LE(1024, into: &bytes, offset: 1 + 21)
        writeInt16LE(8192, into: &bytes, offset: 1 + 23)
        writeInt16LE(-2048, into: &bytes, offset: 1 + 25)

        let state = try #require(DualSenseReportParser.parse(bytes: bytes, transport: .usb, timestamp: 1.0))
        #expect(state.accel.x == 1024)
        #expect(state.accel.y == 8192)
        #expect(state.accel.z == -2048)
    }

    @Test("1-frame phantom touch never turns a left-side tap into a right click")
    func ghostTouchDoesNotTurnLeftTapIntoRightClick() {
        let engine = GestureEngine()
        let down = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 300, y: 500),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        // Single 4ms ghost contact spike
        let ghost = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 302, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 1100, y: 520),
            touchpadButton: false, muteButton: false, timestamp: 1.01
        )
        let backToOne = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 302, y: 500),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.02
        )
        let up = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.08
        )

        _ = engine.process(state: down, isEnabled: true)
        _ = engine.process(state: ghost, isEnabled: true)
        _ = engine.process(state: backToOne, isEnabled: true)
        #expect(engine.process(state: up, isEnabled: true) == [.leftClick])
    }

    @Test("Two-finger click-and-drag moves slider right instead of scrolling")
    func leftClickDragWorksEvenWithTwoFingersOnPad() {
        let engine = GestureEngine()
        let press = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 300, y: 800), // thumb holding click
            touch1: .inactive, touchpadButton: true, muteButton: false, timestamp: 1.00
        )
        let secondLands = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 300, y: 800),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 900, y: 500),
            touchpadButton: true, muteButton: false, timestamp: 1.06
        )
        let slideRight = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 300, y: 800), // stationary thumb
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 980, y: 500), // slides right!
            touchpadButton: true, muteButton: false, timestamp: 1.08
        )

        #expect(engine.process(state: press, isEnabled: true) == [.leftMouseDown])
        _ = engine.process(state: secondLands, isEnabled: true)
        let dragActions = engine.process(state: slideRight, isEnabled: true)
        if case .moveCursor(let dx, _)? = dragActions.first {
            #expect(dx > 0)
        } else {
            Issue.record("Expected moveCursor drag action, got \(dragActions)")
        }
    }

    @Test("Parses face buttons Square, Cross, Circle, Triangle")
    func parseFaceButtons() throws {
        var bytes = makeUSBReport()
        bytes[1 + 7] = 0x08 | 0x10 | 0x20 | 0x40 | 0x80
        let state = try #require(DualSenseReportParser.parse(bytes: bytes, transport: .usb, timestamp: 1.0))
        #expect(state.squareButton)
        #expect(state.crossButton)
        #expect(state.circleButton)
        #expect(state.triangleButton)
    }

    @Test("Parses D-Pad cardinal directions for volume and brightness")
    func parseDpadDirections() throws {
        var up = makeUSBReport(); up[1 + 7] = 0x00
        var right = makeUSBReport(); right[1 + 7] = 0x02
        var down = makeUSBReport(); down[1 + 7] = 0x04
        var left = makeUSBReport(); left[1 + 7] = 0x06
        var neutral = makeUSBReport(); neutral[1 + 7] = 0x08

        #expect(try #require(DualSenseReportParser.parse(bytes: up, transport: .usb)).dpadUp)
        #expect(try #require(DualSenseReportParser.parse(bytes: right, transport: .usb)).dpadRight)
        #expect(try #require(DualSenseReportParser.parse(bytes: down, transport: .usb)).dpadDown)
        #expect(try #require(DualSenseReportParser.parse(bytes: left, transport: .usb)).dpadLeft)

        let n = try #require(DualSenseReportParser.parse(bytes: neutral, transport: .usb))
        #expect(!n.dpadUp && !n.dpadDown && !n.dpadLeft && !n.dpadRight)
    }

    @Test("2-finger pinch triggers magnify gesture")
    func twoFingerPinchProducesMagnify() {
        let engine = GestureEngine()
        let start = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 800, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 960, y: 500),
            touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        let spread = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 700, y: 500),
            touch1: TouchPoint(trackingID: 2, isActive: true, x: 1060, y: 500),
            touchpadButton: false, muteButton: false, timestamp: 1.04
        )

        _ = engine.process(state: start, isEnabled: true)
        let actions = engine.process(state: spread, isEnabled: true)
        #expect(actions.contains(.magnify(delta: 0, phase: .began)))
        #expect(actions.contains(where: {
            if case .magnify(let d, .changed) = $0 { return d > 0 }
            return false
        }))
    }

    @Test("Default settings block accidental edge swipes unless L1 is held")
    func defaultBlocksEdgeSwipeWithoutL1() {
        let engine = GestureEngine()
        let start = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 960, y: 880),
            touch1: .inactive, touchpadButton: false, muteButton: false, l1Button: false, timestamp: 1.00
        )
        let swipeUp = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 960, y: 660),
            touch1: .inactive, touchpadButton: false, muteButton: false, l1Button: false, timestamp: 1.08
        )

        _ = engine.process(state: start, isEnabled: true)
        let actions = engine.process(state: swipeUp, isEnabled: true)
        #expect(!actions.contains(.missionControl))
        #expect(!actions.contains(.appExpose))
    }

    @Test("Bottom edge swipe up triggers Mission Control when explicitly enabled")
    func edgeSwipeTriggersMissionControl() {
        var cfg = GestureConfiguration()
        cfg.edgeSwipeMode = .missionControlAndExpose
        let engine = GestureEngine(configuration: cfg)
        let start = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 960, y: 880),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.00
        )
        let swipeUp = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: TouchPoint(trackingID: 1, isActive: true, x: 960, y: 660),
            touch1: .inactive, touchpadButton: false, muteButton: false, timestamp: 1.08
        )

        _ = engine.process(state: start, isEnabled: true)
        #expect(engine.process(state: swipeUp, isEnabled: true) == [.missionControl])
    }

    @Test("L1 + swipe left/right/up/down triggers Spaces, Mission Control, and Exposé")
    func l1SwipesTriggerAllSystemGestures() {
        let engine = GestureEngine()
        let cases: [(Int, Int, Int, Int, GestureAction)] = [
            (1000, 500, 820, 500, .switchSpaceRight),
            (820, 500, 1000, 500, .switchSpaceLeft),
            (960, 600, 960, 420, .missionControl),
            (960, 420, 960, 600, .appExpose)
        ]

        for (i, c) in cases.enumerated() {
            engine.reset()
            let t = Double(i)
            let start = DualSenseState(
                reportID: 0x01, transport: .usb,
                touch0: TouchPoint(trackingID: 1, isActive: true, x: c.0, y: c.1),
                touch1: .inactive, touchpadButton: false, muteButton: false, l1Button: true, timestamp: t
            )
            let end = DualSenseState(
                reportID: 0x01, transport: .usb,
                touch0: TouchPoint(trackingID: 1, isActive: true, x: c.2, y: c.3),
                touch1: .inactive, touchpadButton: false, muteButton: false, l1Button: true, timestamp: t + 0.06
            )
            _ = engine.process(state: start, isEnabled: true)
            #expect(engine.process(state: end, isEnabled: true) == [c.4])
        }
    }

    @Test("MacPowerMonitor returns a valid BatteryState")
    func macPowerMonitorReturnsValidState() {
        let state = MacPowerMonitor.currentBatteryState()
        #expect(state != .unknown)
    }

    @Test("Parses left stick X/Y analog axes")
    func parseLeftStickAxes() throws {
        var bytes = makeUSBReport()
        bytes[1 + 0] = 220
        bytes[1 + 1] = 40
        let state = try #require(DualSenseReportParser.parse(bytes: bytes, transport: .usb))
        #expect(state.leftStickX == 220)
        #expect(state.leftStickY == 40)
    }

    @Test("PS5 Virtual Keyboard navigates with D-Pad/Stick and emits authentic face/trigger actions")
    func ps5VirtualKeyboardNavigationAndActions() {
        let kb = VirtualKeyboardController()
        let initial = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            squareButton: true, timestamp: 1.00
        )
        // Edge-syncing Square on open prevents phantom immediate Backspace
        kb.show(syncingEdgesFrom: initial)
        #expect(kb.isVisible)
        #expect(kb.process(state: initial).isEmpty)

        // Release Square, move right, press Cross to type
        let releaseAll = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false, timestamp: 1.05
        )
        _ = kb.process(state: releaseAll)

        let beforeCol = kb.selectedCol
        let dpadRight = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            dpadRight: true, timestamp: 1.10
        )
        _ = kb.process(state: dpadRight)
        #expect(kb.selectedCol == beforeCol + 1)

        // L2 tap (press + release alone) toggles Shift without chord interference
        let l2ShiftDown = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            l2Button: true, timestamp: 1.15
        )
        let l2ShiftUp = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            l2Button: false, timestamp: 1.17
        )
        _ = kb.process(state: l2ShiftDown)
        _ = kb.process(state: l2ShiftUp)
        #expect(kb.isShifted)

        // Holding L2 + Square (Copy chord) suppresses BOTH Backspace AND Shift toggle!
        let l2CopyDown = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            l2Button: true, squareButton: true, timestamp: 1.18
        )
        let l2CopyUp = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            l2Button: false, squareButton: false, timestamp: 1.19
        )
        #expect(kb.process(state: l2CopyDown).isEmpty)
        #expect(kb.process(state: l2CopyUp).isEmpty)
        #expect(kb.isShifted) // unchanged!

        // Cross types uppercase character
        let crossType = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            crossButton: true, timestamp: 1.20
        )
        let typed = kb.process(state: crossType)
        if case .text(let s)? = typed.first {
            #expect(s == s.uppercased())
        } else {
            Issue.record("Expected uppercase text output, got \(typed)")
        }

        // Triangle is intentionally left free so Spotlight toggle never conflicts
        let tri = DualSenseState(reportID: 0x01, transport: .usb, touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, triangleButton: true, timestamp: 1.25)
        #expect(kb.process(state: tri).isEmpty)

        // R2 = Enter, Square = Backspace, L1 = Symbols, Circle = Close

        let r2 = DualSenseState(reportID: 0x01, transport: .usb, touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, r2Button: true, timestamp: 1.30)
        #expect(kb.process(state: r2) == [.enter])

        let sq = DualSenseState(reportID: 0x01, transport: .usb, touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, squareButton: true, timestamp: 1.35)
        #expect(kb.process(state: sq) == [.backspace])

        let l1 = DualSenseState(reportID: 0x01, transport: .usb, touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, l1Button: true, timestamp: 1.40)
        _ = kb.process(state: l1)
        #expect(kb.layoutMode == .symbols)

        let circle = DualSenseState(reportID: 0x01, transport: .usb, touch0: .inactive, touch1: .inactive, touchpadButton: false, muteButton: false, circleButton: true, timestamp: 1.45)
        #expect(kb.process(state: circle) == [.close])
        #expect(!kb.isVisible)
    }

    @Test("Geometric keyboard navigation reaches Shift, Space, Return, and Done cleanly")
    func keyboardGeometricNavigationReachesSpecialKeys() {
        let kb = VirtualKeyboardController()
        kb.show()

        // Navigate down from middle row (col 4 = 't') -> Row 4 should land directly on Space!
        kb.selectKey(row: 1, col: 4)
        kb.moveSelection(dx: 0, dy: 1) // Row 2
        kb.moveSelection(dx: 0, dy: 1) // Row 3
        kb.moveSelection(dx: 0, dy: 1) // Row 4 (Space!)
        #expect(kb.rows[kb.selectedRow][kb.selectedCol].kind == .space)

        // Move right through '.', 'Return', and 'Done'
        kb.moveSelection(dx: 1, dy: 0) // '.'
        kb.moveSelection(dx: 1, dy: 0) // '↵ Return'
        #expect(kb.rows[kb.selectedRow][kb.selectedCol].kind == .enter)

        kb.moveSelection(dx: 1, dy: 0) // '✓ Done'
        #expect(kb.rows[kb.selectedRow][kb.selectedCol].kind == .done)
        #expect(kb.activateSelectedKey() == .close)
        #expect(!kb.isVisible)

        // Reopen and verify Shift is cleanly reachable on Row 3 col 0
        kb.show()
        kb.selectKey(row: 3, col: 1) // 'z'
        kb.moveSelection(dx: -1, dy: 0) // '⇧'
        #expect(kb.rows[kb.selectedRow][kb.selectedCol].kind == .shift)
        #expect(kb.activateSelectedKey() == nil)
        #expect(kb.isShifted)
    }

    // MARK: - Air Mouse Tests

    @Test("AirMouse respects R2 activation, deadzone, and yields to touchpad")
    func airMouseActivationAndYield() {
        var cfg = AirMouseConfiguration()
        cfg.isEnabled = true
        cfg.activationMode = .holdR2
        cfg.deadzoneDegPerSec = 1.5
        let air = AirMouseEngine(configuration: cfg)

        // Not holding R2 -> no cursor move
        let idle = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            r2Button: false,
            gyro: GyroData(x: 400, y: -400, z: 0),
            timestamp: 1.00
        )
        #expect(air.process(state: idle, touchpadIsActive: false) == nil)

        // Holding R2 with strong yaw right (-Y) & pitch up (+X)
        let aiming = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            r2Button: true,
            gyro: GyroData(x: 400, y: -400, z: 0),
            timestamp: 1.02
        )
        if case .moveCursor(let dx, let dy)? = air.process(state: aiming, touchpadIsActive: false) {
            #expect(dx > 0)
            #expect(dy < 0)
        } else {
            Issue.record("Expected AirMouse moveCursor action when R2 held")
        }

        // Touchpad active -> AirMouse yields immediately
        #expect(air.process(state: aiming, touchpadIsActive: true) == nil)

        // Small tremor inside deadzone -> ignored
        let tremor = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: false,
            r2Button: true,
            gyro: GyroData(x: 10, y: -10, z: 0),
            timestamp: 1.04
        )
        #expect(air.process(state: tremor, touchpadIsActive: false) == nil)
    }

    @Test("Mute button toggles pause even while disabled")
    func muteButtonTogglesPauseEvenWhenDisabled() {
        let engine = GestureEngine()
        let muted = DualSenseState(
            reportID: 0x01, transport: .usb,
            touch0: .inactive, touch1: .inactive,
            touchpadButton: false, muteButton: true, timestamp: 1.0
        )

        #expect(engine.process(state: muted, isEnabled: false) == [.togglePause])
    }

    @Test("L2 + Cross App Switcher chord setting defaults on, persists, and resets cleanly")
    func appSwitcherChordSettingAndActions() {
        let suiteName = "com.local.DualSenseTrackpad.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.l2AppSwitcherChordEnabled == true)
        #expect(ControllerButtonAction.allCases.contains(.switchApp))
        #expect(ActiveGestureKind.switchApp.rawValue == "Switch App (⌘Tab)")

        settings.l2AppSwitcherChordEnabled = false
        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.l2AppSwitcherChordEnabled == false)

        reloaded.resetToDefaults()
        #expect(reloaded.l2AppSwitcherChordEnabled == true)
    }
}
