import Foundation
import IOKit.ps

/// Reads the Mac's live internal battery percentage, charging state, and Direct AC status
/// using `IOKit.ps` (`IOPSCopyPowerSourcesInfo`).
public enum MacPowerMonitor {
    public static func currentBatteryState() -> BatteryState {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty else {
            // Desktop Macs (Mac mini / Studio / Pro / iMac) always run directly on AC power.
            return .fullAC
        }

        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }

            let stateRaw = desc[kIOPSPowerSourceStateKey as String] as? String ?? ""
            let isOnAC = (stateRaw == kIOPSACPowerValue)
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let isCharged = (desc[kIOPSIsChargedKey as String] as? Bool) ?? false

            let current = (desc[kIOPSCurrentCapacityKey as String] as? NSNumber)?.doubleValue ?? 0
            let maxCap = (desc[kIOPSMaxCapacityKey as String] as? NSNumber)?.doubleValue ?? 100
            let percent = maxCap > 0 ? Int(((current / maxCap) * 100.0).rounded()) : 100
            let clamped = min(max(percent, 0), 100)

            if isOnAC && (isCharged || (!isCharging && clamped >= 99)) {
                return .fullAC
            } else if isCharging {
                return .charging(percent: clamped)
            } else if isOnAC {
                // Plugged into power adapter but not actively charging (e.g., macOS Optimized Battery Charging hold at 80%)
                return .fullAC
            } else {
                return .discharging(percent: clamped)
            }
        }

        return .fullAC
    }
}
