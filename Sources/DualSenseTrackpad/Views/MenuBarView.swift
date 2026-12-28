import SwiftUI

public struct MenuBarView: View {
    @ObservedObject var manager: DualSenseManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionsManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    public init(
        manager: DualSenseManager,
        settings: AppSettings,
        permissions: PermissionsManager
    ) {
        self.manager = manager
        self.settings = settings
        self.permissions = permissions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(manager.isConnected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: manager.isConnected ? "gamecontroller.fill" : "gamecontroller")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(manager.isConnected ? Color.accentColor : Color.secondary)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(manager.isConnected ? manager.controllerModel.rawValue : "DualSense Trackpad")
                        .font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 6, height: 6)
                        Text(statusSubtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if manager.isConnected {
                    let activeBat = manager.activeLEDBattery
                    let sourceTag = settings.batteryLEDSource == .mac ? "Mac" : "Pad"
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(ledSwiftUIColor)
                                .frame(width: 7, height: 7)
                                .shadow(color: ledSwiftUIColor.opacity(0.6), radius: 2)
                            Image(systemName: batterySymbol(for: activeBat))
                                .font(.system(size: 11))
                            Text("\(sourceTag) \(activeBat.displayText)")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        HStack(spacing: 4) {
                            if activeBat.isDirectAC {
                                Text("Direct AC")
                                    .foregroundStyle(.cyan)
                            } else if activeBat.isCharging {
                                Text("Charging")
                                    .foregroundStyle(.orange)
                            }
                            if settings.batteryLEDSource == .mac && manager.battery != .unknown {
                                Text("• Pad \(manager.battery.displayText)")
                                    .foregroundStyle(.secondary)
                            } else if settings.batteryLEDSource == .controller && manager.macBattery != .unknown {
                                Text("• Mac \(manager.macBattery.displayText)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.system(size: 9, weight: .medium))
                    }
                }
            }

            // Accessibility warning banner if missing
            if !permissions.hasAccessibilityPermission {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility Permission Required")
                            .font(.system(size: 11, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Needed to move cursor & trigger gestures.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 4)
                    Button("Grant") {
                        permissions.requestAccessibilityPermission()
                        permissions.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Live Touchpad Preview
            TouchpadVisualizerView(manager: manager, showCoordinates: true)
                .frame(maxWidth: .infinity)

            Divider()

            // Quick Controls
            VStack(spacing: 8) {
                Toggle("Enable Touchpad Control", isOn: $settings.isEnabled)
                    .toggleStyle(.switch)
                    .font(.system(size: 12, weight: .medium))

                Toggle(isOn: $settings.airMouseEnabled) {
                    HStack(spacing: 5) {
                        Image(systemName: "gyroscope")
                            .foregroundStyle(settings.airMouseEnabled ? Color.accentColor : .secondary)
                        Text("Air Gesture (Gyro Cursor)")
                        if settings.airMouseEnabled {
                            Text(settings.airMouseActivationMode.rawValue)
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .toggleStyle(.switch)
                .font(.system(size: 12))

                HStack {
                    Text("Speed")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Slider(value: $settings.cursorSensitivity, in: 0.15...2.5, step: 0.05)
                    Text(String(format: "%.2fx", settings.cursorSensitivity))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }

            Divider()

            // Footer actions
            HStack {
                Button {
                    // Close the menu bar popover cleanly before opening the Settings window
                    dismiss()
                    if let popoverWindow = NSApp.keyWindow, popoverWindow.title != "DualSense Trackpad Settings" {
                        popoverWindow.close()
                    }
                    openWindow(id: "settings")
                    DispatchQueue.main.async {
                        NSApp.activate(ignoringOtherApps: true)
                    }
                } label: {
                    Label("Settings & Gestures…", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderless)

                Spacer()

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .fixedSize()
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .frame(minWidth: 332, idealWidth: 344, maxWidth: 400)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeInOut(duration: 0.16), value: permissions.hasAccessibilityPermission)
        .animation(.easeInOut(duration: 0.16), value: settings.airMouseEnabled)
        .onAppear { manager.setUISurfaceVisible(true) }
        .onDisappear { manager.setUISurfaceVisible(false) }
    }

    private var ledSwiftUIColor: Color {
        Color(
            red: Double(manager.currentLEDColor.r) / 255.0,
            green: Double(manager.currentLEDColor.g) / 255.0,
            blue: Double(manager.currentLEDColor.b) / 255.0
        )
    }

    private var statusColor: Color {
        if !manager.isConnected { return .gray }
        return settings.isEnabled ? .green : .orange
    }

    private var statusSubtitle: String {
        if !manager.isConnected { return "Disconnected" }
        let mode = settings.isEnabled ? (manager.airMouseActiveNow ? "Air Active" : "Active") : "Paused"
        return "\(manager.transport.rawValue) • \(mode)"
    }

    private func batterySymbol(for state: BatteryState) -> String {
        switch state {
        case .fullAC: return "powerplug.fill"
        case .charging: return "battery.100.bolt"
        case .fault: return "exclamationmark.triangle.fill"
        case .discharging(let p):
            if p >= 75 { return "battery.75" }
            if p >= 50 { return "battery.50" }
            if p >= 25 { return "battery.25" }
            return "battery.0"
        case .unknown:
            return "battery.50"
        }
    }
}
