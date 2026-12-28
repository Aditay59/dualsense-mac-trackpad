import Foundation

/// Translates DualSense gyroscope + accelerometer motion into smooth, drift-calibrated
/// macOS cursor movement ("Air Mouse / Air Gesture").
///
/// Uses **Gravity-Aligned Player-Space Yaw** (`dot(gyro, normalize(accel))`) by default so
/// turning/tilting your wrists horizontally moves the cursor cleanly regardless of whether
/// you hold the controller flat, angled 45° toward the screen, or upright on a couch!
public final class AirMouseEngine {
    public var configuration: AirMouseConfiguration

    // Automatic resting bias calibration (degrees/sec)
    public private(set) var biasX: Double = 0
    public private(set) var biasY: Double = 0
    public private(set) var biasZ: Double = 0
    public private(set) var isCalibrated: Bool = false

    // Smoothed gravity unit vector (controller frame) for shake-free world-space yaw
    private var gravX: Double = 0
    private var gravY: Double = 1
    private var gravZ: Double = 0

    private var calibrationSamples: [(Double, Double, Double)] = []
    private var isCalibrating: Bool = false
    private let calibrationSampleTarget = 40

    private var smoothDx: Double = 0
    private var smoothDy: Double = 0
    private var prevTimestamp: TimeInterval?

    public init(configuration: AirMouseConfiguration = AirMouseConfiguration()) {
        self.configuration = configuration
    }

    public func requestCalibration() {
        calibrationSamples.removeAll()
        isCalibrating = true
        isCalibrated = false
    }

    public func reset() {
        smoothDx = 0
        smoothDy = 0
        prevTimestamp = nil
    }

    public func isActivationHeld(state: DualSenseState) -> Bool {
        switch configuration.activationMode {
        case .holdR2: return state.r2Button
        case .holdL2: return state.l2Button
        case .alwaysOn: return true
        }
    }

    /// Processes a single DualSense snapshot and returns a `.moveCursor` delta if active.
    /// Automatically yields to the touchpad when `touchpadIsActive` is true.
    public func process(state: DualSenseState, touchpadIsActive: Bool) -> GestureAction? {
        let now = state.timestamp
        let dt = computeDeltaTime(now: now)

        // Update smoothed gravity vector when magnitude is close to 1g (ignores linear shakes)
        let ax = state.accel.gx
        let ay = state.accel.gy
        let az = state.accel.gz
        let aMag = sqrt(ax * ax + ay * ay + az * az)
        if aMag > 0.5 && aMag < 1.8 {
            let k = 0.08
            gravX = gravX * (1.0 - k) + (ax / aMag) * k
            gravY = gravY * (1.0 - k) + (ay / aMag) * k
            gravZ = gravZ * (1.0 - k) + (az / aMag) * k
        }

        let rawX = state.gyro.degPerSecX
        let rawY = state.gyro.degPerSecY
        let rawZ = state.gyro.degPerSecZ

        if isCalibrating {
            if abs(rawX) < 18 && abs(rawY) < 18 && abs(rawZ) < 18 {
                calibrationSamples.append((rawX, rawY, rawZ))
                if calibrationSamples.count >= calibrationSampleTarget {
                    let n = Double(calibrationSamples.count)
                    biasX = calibrationSamples.reduce(0) { $0 + $1.0 } / n
                    biasY = calibrationSamples.reduce(0) { $0 + $1.1 } / n
                    biasZ = calibrationSamples.reduce(0) { $0 + $1.2 } / n
                    isCalibrating = false
                    isCalibrated = true
                    calibrationSamples.removeAll()
                }
            }
            return nil
        }

        let isActive = configuration.isEnabled && !touchpadIsActive && isActivationHeld(state: state)
        if !isActive {
            smoothDx = 0
            smoothDy = 0
            if abs(rawX - biasX) < 2.2 && abs(rawY - biasY) < 2.2 && abs(rawZ - biasZ) < 2.2 {
                let k = 0.015
                biasX = biasX * (1.0 - k) + rawX * k
                biasY = biasY * (1.0 - k) + rawY * k
                biasZ = biasZ * (1.0 - k) + rawZ * k
                isCalibrated = true
            }
            return nil
        }

        let gx = rawX - biasX
        let gy = rawY - biasY
        let gz = rawZ - biasZ

        // Determine horizontal steering angular velocity based on selected mode
        let horizRate: Double
        let effectiveMode: AirMouseHorizontalMode = configuration.useRollForHorizontal
            ? .rollOnly
            : configuration.horizontalMode

        switch effectiveMode {
        case .smartGravity:
            // Normalize smoothed gravity vector and project gyro onto world "up".
            // When controller is tilted toward the screen, this seamlessly blends Yaw + Roll!
            let gLen = sqrt(gravX * gravX + gravY * gravY + gravZ * gravZ)
            if gLen > 0.25 {
                let worldYaw = (gx * gravX + gy * gravY + gz * gravZ) / gLen
                // Blend in gentle direct Yaw/Roll responsiveness if accel isn't populated
                horizRate = -worldYaw
            } else {
                horizRate = -gy
            }
        case .yawOnly:
            horizRate = -gy
        case .rollOnly:
            horizRate = -gz
        }

        let vertRate = configuration.invertY ? gx : -gx

        let dz = configuration.deadzoneDegPerSec
        let filteredH = applyDeadzone(horizRate, deadzone: dz)
        let filteredV = applyDeadzone(vertRate, deadzone: dz)

        guard filteredH != 0 || filteredV != 0 else {
            smoothDx *= 0.5
            smoothDy *= 0.5
            return nil
        }

        // Apply separate horizontal boost so wide Mac displays & natural wrist range
        // feel balanced with vertical pitch.
        let boostedH = filteredH * configuration.horizontalBoost
        let mag = hypot(boostedH, filteredV)
        let curve = mag < 14.0 ? (0.58 + 0.42 * (mag / 14.0)) : min(1.0 + (mag - 14.0) / 85.0, 2.3)
        let scale = 13.5 * configuration.sensitivity * curve * dt

        let targetDx = boostedH * scale
        let targetDy = filteredV * scale

        let alpha = 1.0 - min(max(configuration.smoothing, 0.0), 0.8)
        smoothDx = smoothDx * (1.0 - alpha) + targetDx * alpha
        smoothDy = smoothDy * (1.0 - alpha) + targetDy * alpha

        if hypot(smoothDx, smoothDy) < 0.05 {
            return nil
        }
        return .moveCursor(dx: smoothDx, dy: smoothDy)
    }

    private func applyDeadzone(_ value: Double, deadzone: Double) -> Double {
        let absV = abs(value)
        guard absV > deadzone else { return 0 }
        let sign = value >= 0 ? 1.0 : -1.0
        return sign * (absV - deadzone)
    }

    private func computeDeltaTime(now: TimeInterval) -> TimeInterval {
        defer { prevTimestamp = now }
        guard let prev = prevTimestamp, now > prev else {
            return 1.0 / 250.0
        }
        return min(max(now - prev, 0.001), 0.08)
    }
}
