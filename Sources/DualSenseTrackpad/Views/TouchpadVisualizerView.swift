import SwiftUI

/// Live 1920x1080 interactive visualization of the DualSense touchpad surface,
/// showing real-time touch contacts, click state, bottom-right click zone, and gesture badge.
public struct TouchpadVisualizerView: View {
    @ObservedObject var manager: DualSenseManager
    var showCoordinates: Bool = true

    public init(manager: DualSenseManager, showCoordinates: Bool = true) {
        self.manager = manager
        self.showCoordinates = showCoordinates
    }

    public var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Touchpad surface inspired by the DualSense matte-white/glass pad
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: manager.latestState?.touchpadButton == true
                                ? [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.14)]
                                : [Color(nsColor: .controlBackgroundColor), Color(nsColor: .windowBackgroundColor)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                manager.latestState?.touchpadButton == true
                                    ? Color.accentColor.opacity(0.9)
                                    : Color.primary.opacity(0.16),
                                lineWidth: manager.latestState?.touchpadButton == true ? 2 : 1
                            )
                    )

                // Subtle center & bottom-right zone guide
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height

                    // Optional bottom-right right-click corner indicator
                    if manager.settings.bottomRightCornerRightClick {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.secondary.opacity(0.08))
                            .overlay(
                                Text("R-Click")
                                    .font(.system(size: 8, weight: .medium))
                                    .foregroundStyle(.secondary.opacity(0.7))
                            )
                            .frame(width: w * 0.35, height: h * 0.38)
                            .position(x: w * 0.825, y: h * 0.81)
                    }

                    // Edge swipe guide bars
                    if manager.settings.edgeSwipeMode == .missionControlAndExpose {
                        Capsule()
                            .fill(Color.accentColor.opacity(0.25))
                            .frame(width: 44, height: 3)
                            .position(x: w / 2, y: 7)
                        Capsule()
                            .fill(Color.accentColor.opacity(0.25))
                            .frame(width: 44, height: 3)
                            .position(x: w / 2, y: h - 7)
                    }

                    // Live finger touch points
                    if let state = manager.latestState {
                        if state.touch0.isActive {
                            fingerDot(point: state.touch0, color: .accentColor, label: "1", size: geo.size)
                        }
                        if state.touch1.isActive {
                            fingerDot(point: state.touch1, color: .teal, label: "2", size: geo.size)
                        }
                    } else if !manager.isConnected {
                        Text("No DualSense Connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .position(x: w / 2, y: h / 2)
                    }
                }

                // Active gesture pill in top-left corner
                VStack {
                    HStack {
                        Text(manager.activeGesture.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(manager.activeGesture == .paused ? .orange : .primary)
                        Spacer()
                        if manager.latestState?.l1Button == true {
                            Text("L1")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.22), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(8)
                    Spacer()
                }
            }
            .aspectRatio(1920.0 / 1080.0, contentMode: .fit)

            if showCoordinates {
                HStack(spacing: 12) {
                    coordinateLabel(title: "F1", point: manager.latestState?.touch0)
                    coordinateLabel(title: "F2", point: manager.latestState?.touch1)
                    Spacer()
                    if manager.isConnected {
                        Text("\(manager.reportRateHz) Hz")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func fingerDot(point: TouchPoint, color: Color, label: String, size: CGSize) -> some View {
        let px = CGFloat(point.normalizedX) * size.width
        let py = CGFloat(point.normalizedY) * size.height
        return ZStack {
            Circle()
                .fill(color.opacity(0.22))
                .frame(width: 34, height: 34)
            Circle()
                .fill(color)
                .frame(width: 18, height: 18)
                .shadow(color: color.opacity(0.45), radius: 5, x: 0, y: 2)
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
        }
        .position(x: px, y: py)
    }

    private func coordinateLabel(title: String, point: TouchPoint?) -> some View {
        let text: String
        if let point, point.isActive {
            text = "\(title): \(point.x), \(point.y)"
        } else {
            text = "\(title): —"
        }
        return Text(text)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(point?.isActive == true ? .primary : .secondary)
    }
}
