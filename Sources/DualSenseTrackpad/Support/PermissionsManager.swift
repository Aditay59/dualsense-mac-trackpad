import Foundation
import AppKit
import ApplicationServices

/// Tracks macOS Accessibility permission required to inject cursor & gesture events.
@MainActor
public final class PermissionsManager: ObservableObject {
    @Published public private(set) var hasAccessibilityPermission: Bool = false
    private var timer: Timer?

    public init() {
        refresh()
        scheduleTimer()
    }

    deinit {
        timer?.invalidate()
    }

    public func refresh() {
        let granted = AXIsProcessTrusted()
        let changed = (granted != hasAccessibilityPermission)
        if changed {
            hasAccessibilityPermission = granted
            scheduleTimer()
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        // Poll quickly only while waiting for the user to grant permission;
        // once granted, relax to every 15s with tolerance so the CPU stays in deep sleep.
        let interval: TimeInterval = hasAccessibilityPermission ? 15.0 : 1.5
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        t.tolerance = interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }
}
