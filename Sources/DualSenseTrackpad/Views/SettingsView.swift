import SwiftUI

public struct SettingsView: View {
    private enum SettingsTab: String, CaseIterable, Identifiable {
        case trackpad = "Trackpad"
        case airGesture = "Air Gesture"
        case keyboard = "Keyboard"
        case buttons = "Buttons"
        case gestures = "Gestures"
        case controller = "Controller"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .trackpad: return "rectangle.and.hand.point.up.left"
            case .airGesture: return "gyroscope"
            case .keyboard: return "keyboard"
            case .buttons: return "button.horizontal.top.press"
            case .gestures: return "hand.draw"
            case .controller: return "gamecontroller"
            }
        }
    }

    @ObservedObject var manager: DualSenseManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionsManager
    @State private var selectedTab: SettingsTab = .trackpad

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
        VStack(spacing: 0) {
            // Classic native macOS preferences tab bar: all 6 tabs ALWAYS visible, never collapsed into a popup!
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { tab in
                    let isActive = (selectedTab == tab)
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 16, weight: isActive ? .semibold : .regular))
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            Group {
                switch selectedTab {
                case .trackpad: trackpadTab
                case .airGesture: airMouseTab
                case .keyboard: keyboardTab
                case .buttons: buttonsTab
                case .gestures: gesturesTab
                case .controller: diagnosticsTab
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 640, height: 550)
        .onAppear { manager.setUISurfaceVisible(true) }
        .onDisappear { manager.setUISurfaceVisible(false) }
    }

    private var trackpadTab: some View {
        Form {
            Section("Pointer & Precision") {
                Toggle("Enable Touchpad Control", isOn: $settings.isEnabled)
                Toggle("Mute button toggles Pause / Resume", isOn: $settings.muteTogglesPause)

                LabeledContent("Cursor Speed") {
                    HStack {
                        Slider(value: $settings.cursorSensitivity, in: 0.15...2.5, step: 0.05)
                        Text(String(format: "%.2fx", settings.cursorSensitivity))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Pointer Acceleration") {
                    HStack {
                        Slider(value: $settings.acceleration, in: 0.0...1.2, step: 0.05)
                        Text(String(format: "%.2f", settings.acceleration))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Jitter Smoothing") {
                    HStack {
                        Slider(value: $settings.pointerSmoothing, in: 0.0...0.8, step: 0.05)
                        Text(String(format: "%.0f%%", settings.pointerSmoothing * 100))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                .help("Filters tiny capacitive jitter so small buttons are easier to click accurately.")
            }

            Section("Clicking") {
                Toggle("Tap to click (1 finger)", isOn: $settings.tapToClick)
                Toggle("Two-finger tap to right-click", isOn: $settings.twoFingerTapRightClick)
                Toggle("Bottom-right corner physical click = Right-click", isOn: $settings.bottomRightCornerRightClick)
                Toggle("Reject palm & outer-edge thumb grazes", isOn: $settings.palmEdgeRejectionEnabled)
                    .help("Ignores light resting touches on the outer bezel so normal left taps never turn into right clicks.")
            }

            Section("Scrolling") {
                Toggle("Natural scrolling direction", isOn: $settings.naturalScrolling)
                Toggle("Smooth momentum / inertia", isOn: $settings.scrollMomentum)
                Toggle("Axis lock (prevent diagonal drift)", isOn: $settings.axisLockScroll)

                LabeledContent("Scroll Speed") {
                    HStack {
                        Slider(value: $settings.scrollSensitivity, in: 0.3...2.5, step: 0.05)
                        Text(String(format: "%.2fx", settings.scrollSensitivity))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        settings.resetToDefaults()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var airMouseTab: some View {
        Form {
            Section("Gyroscope Air Gesture Cursor") {
                Toggle("Enable Air Gesture (Gyro Cursor)", isOn: $settings.airMouseEnabled)

                Picker("Activation", selection: $settings.airMouseActivationMode) {
                    ForEach(AirMouseActivationMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .help("Hold R2 (recommended) lets you aim only while squeezing R2 so setting the controller down never moves the cursor.")

                Picker("Horizontal Mode", selection: $settings.airMouseHorizontalMode) {
                    ForEach(AirMouseHorizontalMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .help("Smart mode uses the accelerometer gravity vector so turning left/right works effortlessly at any holding angle.")

                LabeledContent("Gyro Sensitivity") {
                    HStack {
                        Slider(value: $settings.airMouseSensitivity, in: 0.3...2.8, step: 0.05)
                        Text(String(format: "%.2fx", settings.airMouseSensitivity))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Horizontal Boost") {
                    HStack {
                        Slider(value: $settings.airMouseHorizontalBoost, in: 0.8...3.0, step: 0.05)
                        Text(String(format: "%.2fx", settings.airMouseHorizontalBoost))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                .help("Boosts horizontal speed to match wide Mac screens and natural wrist motion.")

                LabeledContent("Hand Tremor Deadzone") {
                    HStack {
                        Slider(value: $settings.airMouseDeadzone, in: 0.3...4.0, step: 0.1)
                        Text(String(format: "%.1f°/s", settings.airMouseDeadzone))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 48, alignment: .trailing)
                    }
                }

                Toggle("Invert vertical axis (Y)", isOn: $settings.airMouseInvertY)
            }

            Section("Calibration & Live Sensor") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manager.gyroCalibrated ? "Gyroscope calibrated" : "Hold controller still to calibrate…")
                            .font(.system(size: 12, weight: .medium))
                        if let gyro = manager.latestState?.gyro {
                            Text(String(format: "Pitch: %+5.1f  Yaw: %+5.1f  Roll: %+5.1f °/s", gyro.degPerSecX, gyro.degPerSecY, gyro.degPerSecZ))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Calibrate Now") {
                        manager.calibrateGyro()
                    }
                    .disabled(!manager.isConnected)
                }

                Text("Tip: Air Gesture automatically pauses while your finger touches the trackpad, so both modes work together seamlessly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var keyboardTab: some View {
        Form {
            Section("PS5 On-Screen Keyboard") {
                Toggle("Enable PS5 On-Screen Keyboard Mode", isOn: $settings.virtualKeyboardEnabled)
                    .help("Master toggle. When off, the keyboard never opens automatically or via Square (□).")

                Toggle("Auto-open on text fields (Experimental)", isOn: $settings.virtualKeyboardAutoOpen)
                    .disabled(!settings.virtualKeyboardEnabled)
                    .help("Off by default because some web/Electron apps don't report text focus reliably. Press Square (□) anytime to open/close cleanly.")

                Toggle("Auto-close after R2 (Return / Submit)", isOn: $settings.virtualKeyboardAutoCloseOnReturn)
                    .disabled(!settings.virtualKeyboardEnabled)
                    .help("Matches PS5 behavior: pressing R2 submits the field and smoothly hides the keyboard.")

                Picker("Screen Position", selection: $settings.virtualKeyboardPosition) {
                    ForEach(KeyboardPositionMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .disabled(!settings.virtualKeyboardEnabled)
                .help("Auto mode places the keyboard at the top when your focused text field is near the bottom of the screen.")

                LabeledContent("Key Repeat Speed") {
                    HStack {
                        Slider(value: $settings.virtualKeyboardRepeatRate, in: 0.05...0.16, step: 0.005)
                            .disabled(!settings.virtualKeyboardEnabled)
                        Text(String(format: "%.0f ms", settings.virtualKeyboardRepeatRate * 1000))
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 48, alignment: .trailing)
                    }
                }

                HStack {
                    Button(manager.keyboardController.isVisible ? "Hide Keyboard Preview" : "Preview Keyboard Now") {
                        manager.toggleVirtualKeyboard()
                    }
                    .disabled(!settings.virtualKeyboardEnabled)

                    Spacer()

                    Button("Open macOS Keyboard Viewer") {
                        let url = URL(fileURLWithPath: "/System/Library/Input Methods/KeyboardViewer.app")
                        NSWorkspace.shared.open(url)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }

                LabeledContent("Focus Detector") {
                    Text(manager.keyboardFocusDebug)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(permissions.hasAccessibilityPermission ? Color.secondary : Color.orange)
                }
            }

            Section("PS5 Controller Mapping") {
                gestureRow("D-Pad / Left Stick", "Navigate keys (wraps smoothly)")
                gestureRow("Cross (✕)", "Type / press highlighted key")
                gestureRow("Square (□)", "Open keyboard when closed · Backspace when open")
                gestureRow("Triangle (△)", "Spotlight Search toggle (no Space conflict)")
                gestureRow("L2 / R2", "Shift (abc ↔ ABC) / ↵ Return")
                gestureRow("L1 / R1", "Switch Letters ↔ Numbers & Symbols (123)")
                gestureRow("Circle (◯) or ✕", "Close keyboard")
            }
        }
        .formStyle(.grouped)
    }

    private var buttonsTab: some View {
        Form {
            Section("When Custom Buttons Are Active") {
                Picker("Active Mode", selection: $settings.buttonMappingScope) {
                    ForEach(ButtonMappingScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                Text("Tip: Hold any button mapped to Left Click while moving the cursor (Air Gesture OR Trackpad) to drag sliders & windows smoothly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Face & Shoulder Button Mapping") {
                Picker("Cross (✕)", selection: $settings.crossAction) {
                    ForEach(ControllerButtonAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                Picker("Circle (◯)", selection: $settings.circleAction) {
                    ForEach(ControllerButtonAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                Picker("Square (□)", selection: $settings.squareAction) {
                    ForEach(ControllerButtonAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                Picker("Triangle (△)", selection: $settings.triangleAction) {
                    ForEach(ControllerButtonAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                Picker("R1 Shoulder", selection: $settings.r1Action) {
                    ForEach(ControllerButtonAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
            }

            Section("Safe Trigger Chords") {
                Toggle("Hold R1 + press Circle (◯) = Close Tab / Window (⌘W)", isOn: $settings.r2CloseTabChordEnabled)
                    .help("Two separate fingers confirm closing a tab or window so accidental bumps can't close anything.")
                Toggle("Hold L2 + Square (□) / Triangle (△) = Copy (⌘C) / Paste (⌘V)", isOn: $settings.l2CopyPasteChordsEnabled)
                    .help("Uses L2 as a safe chord modifier while the keyboard is closed.")
                Toggle("Hold L2 + press Cross (✕) = Switch App (⌘Tab)", isOn: $settings.l2AppSwitcherChordEnabled)
                    .help("Hold L2 and tap ✕ to cycle open apps; release L2 to switch. Disabled automatically when Air Gesture uses Hold L2.")
                Toggle("Hold L1 + hold Circle (◯) (0.65 s) = Quit App (⌘Q)", isOn: $settings.l1QuitAppChordEnabled)
                    .help("Requires a deliberate 0.65 second hold so apps are never quit accidentally.")
            }

            Section("D-Pad Volume & Brightness") {
                Toggle("Enable D-Pad Volume & Brightness", isOn: $settings.dpadMediaControlsEnabled)
                gestureRow("D-Pad ↑ / ↓", "Volume Up / Down (hold to repeat)")
                gestureRow("D-Pad ← / →", "Brightness Down / Up (hold to repeat)")
            }

            Section("Now Playing Media Controls (Modifier + D-Pad)") {
                Picker("Modifier Key", selection: $settings.mediaChordModifier) {
                    ForEach(MediaChordModifier.allCases) { mod in
                        Text(mod.rawValue).tag(mod)
                    }
                }
                .help("Hold this button while pressing the D-Pad to control Spotify, Apple Music, YouTube, Netflix, etc.")

                Picker("Modifier + D-Pad ↑", selection: $settings.mediaUpAction) {
                    ForEach(MediaControlAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                .disabled(settings.mediaChordModifier == .disabled)

                Picker("Modifier + D-Pad ↓", selection: $settings.mediaDownAction) {
                    ForEach(MediaControlAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                .disabled(settings.mediaChordModifier == .disabled)

                Picker("Modifier + D-Pad ←", selection: $settings.mediaLeftAction) {
                    ForEach(MediaControlAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                .disabled(settings.mediaChordModifier == .disabled)

                Picker("Modifier + D-Pad →", selection: $settings.mediaRightAction) {
                    ForEach(MediaControlAction.allCases) { action in
                        Text(action.rawValue).tag(action)
                    }
                }
                .disabled(settings.mediaChordModifier == .disabled)
            }
        }
        .formStyle(.grouped)
    }

    private var gesturesTab: some View {
        Form {
            Section("Multi-Touch Gestures") {
                Toggle("Pinch to zoom (2 fingers)", isOn: $settings.pinchToZoomEnabled)
                Picker("Zoom Method", selection: $settings.pinchZoomMode) {
                    ForEach(PinchZoomMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .disabled(!settings.pinchToZoomEnabled)

                Toggle("Two-finger double-tap Smart Zoom", isOn: $settings.twoFingerDoubleTapSmartZoom)
                    .help("Adds a short 240 ms wait on two-finger tap to detect double-tap.")

                Picker("Two-finger horizontal flick", selection: $settings.horizontalSwipeMode) {
                    ForEach(HorizontalSwipeMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                Picker("Edge swipe (without L1)", selection: $settings.edgeSwipeMode) {
                    ForEach(EdgeSwipeMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .help("Disabled by default to prevent accidental swipes during normal cursor use. Use L1 + swipe instead.")

                Toggle("Hold L1 + swipe / pinch for Spaces & Mission Control", isOn: $settings.l1ModifierGestures)
            }

            Section("Gesture Cheat Sheet (2-Finger Hardware Limit)") {
                gestureRow("Move cursor", "1 finger drag (smooth precision curve)")
                gestureRow("Air gesture cursor", "Enable Air Gesture, hold R2 & point")
                gestureRow("Left click / drag", "Tap or press pad")
                gestureRow("Right click", "2-finger tap / press or bottom-right press")
                gestureRow("Scroll + inertia", "2 fingers up / down / sideways")
                gestureRow("Pinch to zoom", "2 fingers pinch in / out")
                gestureRow("Mission Control", "Hold L1 + swipe ↑")
                gestureRow("App Exposé", "Hold L1 + swipe ↓")
                gestureRow("Switch Spaces", "Hold L1 + swipe ← / →")
                gestureRow("Show Desktop", "Hold L1 + 2-finger pinch in/out")
                gestureRow("Pause / Resume", "Press Mute button on controller")
            }
        }
        .formStyle(.grouped)
    }

    private var diagnosticsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            TouchpadVisualizerView(manager: manager, showCoordinates: true)
                .frame(maxHeight: 165)

            GroupBox("LED Battery & Power Indicator") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Picker("Lightbar Mode", selection: $settings.lightbarMode) {
                            ForEach(LightbarMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        Spacer()
                        Circle()
                            .fill(ledColor)
                            .frame(width: 12, height: 12)
                            .shadow(color: ledColor.opacity(0.6), radius: 3)
                    }
                    Picker("Battery Source", selection: $settings.batteryLEDSource) {
                        ForEach(BatteryLEDSource.allCases) { source in
                            Text(source.rawValue).tag(source)
                        }
                    }
                    Toggle("Show battery level bar on the 5 Player LEDs below touchpad", isOn: $settings.playerLEDsBatteryEnabled)
                        .font(.caption)

                    HStack(spacing: 10) {
                        ledLegendDot(.cyan, "Full / AC")
                        ledLegendDot(.orange, "Charging")
                        ledLegendDot(.green, "80%+")
                        ledLegendDot(Color(red: 0.65, green: 0.9, blue: 0.1), "50%+")
                        ledLegendDot(.red, "<25%")
                    }
                    .font(.system(size: 10))
                }
                .padding(4)
            }

            GroupBox("Connection & Permissions") {
                VStack(spacing: 6) {
                    infoRow("Controller", manager.isConnected ? "\(manager.controllerModel.rawValue) (\(manager.transport.rawValue))" : "Disconnected")
                    infoRow("Mac Battery / AC", manager.macBattery.detailedStatusText)
                    infoRow("DualSense Battery", manager.battery.detailedStatusText)
                    infoRow("Last Click Event", manager.lastClickDebug)
                    infoRow("Report Stream", manager.isConnected ? String(format: "0x%02X (%d bytes) @ %d Hz", manager.lastReportID, manager.lastReportLength, manager.reportRateHz) : "—")
                    Divider()
                    HStack {
                        Label(
                            permissions.hasAccessibilityPermission ? "Accessibility: Granted" : "Accessibility: Missing",
                            systemImage: permissions.hasAccessibilityPermission ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(permissions.hasAccessibilityPermission ? .green : .orange)
                        Spacer()
                        Button("Open Accessibility") { permissions.openAccessibilitySettings() }
                            .controlSize(.small)
                        Button("Input Monitoring") { permissions.openInputMonitoringSettings() }
                            .controlSize(.small)
                    }
                }
                .padding(4)
            }
        }
    }

    private var ledColor: Color {
        Color(
            red: Double(manager.currentLEDColor.r) / 255.0,
            green: Double(manager.currentLEDColor.g) / 255.0,
            blue: Double(manager.currentLEDColor.b) / 255.0
        )
    }

    private func ledLegendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundStyle(.secondary)
        }
    }

    private func gestureRow(_ name: String, _ trigger: String) -> some View {
        HStack {
            Text(name)
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Text(trigger)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium))
        }
    }
}
