import SwiftUI
import AppKit

/// Native macOS frosted-glass wrapper (`NSVisualEffectView`) so the keyboard feels
/// like a built-in part of macOS.
private struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// Sleek native-macOS frosted-glass on-screen keyboard with exact proportional key widths
/// (so Shift, Space, Return, and Done are always cleanly aligned and fully visible).
public struct VirtualKeyboardView: View {
    @ObservedObject var controller: VirtualKeyboardController
    let onKeyOutput: (KeyboardOutput) -> Void

    private let panelWidth: CGFloat = 688
    private let horizontalPadding: CGFloat = 14
    private let keySpacing: CGFloat = 6

    public init(
        controller: VirtualKeyboardController,
        onKeyOutput: @escaping (KeyboardOutput) -> Void
    ) {
        self.controller = controller
        self.onKeyOutput = onKeyOutput
    }

    public var body: some View {
        let innerWidth = panelWidth - (horizontalPadding * 2)

        VStack(spacing: 9) {
            // Minimal native header
            HStack(spacing: 8) {
                Image(systemName: "keyboard")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("Keyboard")
                    .font(.system(size: 12, weight: .semibold))
                Text(controller.layoutMode == .letters ? (controller.isShifted ? "ABC" : "abc") : "123")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.accentColor.opacity(0.20), in: Capsule())
                    .foregroundStyle(Color.accentColor)

                Spacer()

                Text("Drag to move")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)

                Button {
                    controller.hide()
                    onKeyOutput(.close)
                } label: {
                    Text("Done")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.88), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    controller.hide()
                    onKeyOutput(.close)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Close Keyboard")
                }
                .buttonStyle(.plain)
                .help("Close Keyboard (◯)")
            }
            .padding(.horizontal, 2)

            // Exact proportional rows (zero clipping!)
            VStack(spacing: keySpacing) {
                let grid = controller.rows
                ForEach(Array(grid.enumerated()), id: \.offset) { rowIndex, row in
                    let totalWeight = max(row.reduce(0.0) { $0 + $1.weight }, 0.001)
                    let availableForKeys = innerWidth - (keySpacing * CGFloat(max(row.count - 1, 0)))

                    HStack(spacing: keySpacing) {
                        ForEach(Array(row.enumerated()), id: \.element.id) { colIndex, key in
                            let keyWidth = availableForKeys * CGFloat(key.weight / totalWeight)
                            let isSelected = (rowIndex == controller.selectedRow && colIndex == controller.selectedCol)
                            keyButton(key: key, width: keyWidth, isSelected: isSelected, row: rowIndex, col: colIndex)
                        }
                    }
                }
            }

            // Compact PS5 button bar
            HStack(spacing: 11) {
                hintChip("D-Pad / Stick", "Move")
                hintChip("✕", "Type")
                hintChip("□", "Del")
                hintChip("L2", "Shift")
                hintChip("R2", "Return")
                hintChip("L1/R1", "123")
                hintChip("◯", "Close")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 12)
        .frame(width: panelWidth)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.32))
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 8)
    }

    private func keyButton(key: VirtualKey, width: CGFloat, isSelected: Bool, row: Int, col: Int) -> some View {
        let isSpecial: Bool
        switch key.kind {
        case .character: isSpecial = false
        default: isSpecial = true
        }
        let isDone = (key.kind == .done)
        let isShiftOn = (key.kind == .shift && controller.isShifted)

        return Button {
            controller.selectKey(row: row, col: col)
            if let out = controller.activateKey(key) {
                onKeyOutput(out)
            }
        } label: {
            Text(key.label)
                .font(.system(size: isSpecial ? 11.5 : 15, weight: (isSelected || isDone || isShiftOn) ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(
                    (isSelected || isDone || isShiftOn)
                        ? Color.white
                        : Color.primary.opacity(isSpecial ? 0.85 : 0.96)
                )
                .frame(width: width, height: 39)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.accentColor.opacity(0.95)
                                : (isDone
                                    ? Color.accentColor.opacity(0.65)
                                    : (isShiftOn
                                        ? Color.accentColor.opacity(0.55)
                                        : Color.primary.opacity(isSpecial ? 0.14 : 0.10)))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.white.opacity(0.95) : Color.primary.opacity(0.12),
                            lineWidth: isSelected ? 2 : 0.75
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private func hintChip(_ glyph: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(glyph)
                .font(.system(size: 9.5, weight: .bold))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.accentColor.opacity(0.32), in: Capsule())
                .foregroundStyle(Color.white.opacity(0.95))
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.75))
        }
    }
}

/// Manages the floating, non-activating `NSPanel` hosting `VirtualKeyboardView`.
/// Automatically positions itself ABOVE the focused text field when typing near the bottom
/// of the screen (so it never covers chat boxes, terminals, or bottom search bars!).
@MainActor
public final class VirtualKeyboardPanelController {
    private var panel: NSPanel?
    private let controller: VirtualKeyboardController
    private let onKeyOutput: (KeyboardOutput) -> Void
    private var hasBeenManuallyDragged: Bool = false
    private var visibilityGeneration: Int = 0
    private var currentDockIsTop: Bool = false

    /// Silky Apple-style ease-out deceleration curve used for appear & glide transitions.
    private static let fluidCurve = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)

    public init(controller: VirtualKeyboardController, onKeyOutput: @escaping (KeyboardOutput) -> Void) {
        self.controller = controller
        self.onKeyOutput = onKeyOutput
    }

    public func setVisible(_ visible: Bool, positionMode: KeyboardPositionMode, avoidRect: CGRect?) {
        visibilityGeneration &+= 1
        let gen = visibilityGeneration
        if visible {
            showPanel(positionMode: positionMode, avoidRect: avoidRect)
        } else {
            hidePanel(generation: gen)
        }
    }

    private func hidePanel(generation: Int) {
        hasBeenManuallyDragged = false
        guard let p = panel, p.isVisible else { return }
        let slideOffset: CGFloat = currentDockIsTop ? 16.0 : -16.0
        var target = p.frame
        target.origin.y += slideOffset
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 1.0, 1.0)
            p.animator().alphaValue = 0.0
            p.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self, weak p] in
            Task { @MainActor in
                guard let self, self.visibilityGeneration == generation else { return }
                p?.orderOut(nil)
            }
        })
    }

    /// Dynamically glides the open keyboard panel to stay clear of the active text field.
    public func updatePosition(mode: KeyboardPositionMode, avoidRect: CGRect?) {
        guard let p = panel, p.isVisible, !hasBeenManuallyDragged else { return }
        position(panel: p, mode: mode, avoidRect: avoidRect, animated: true)
    }

    private func showPanel(positionMode: KeyboardPositionMode, avoidRect: CGRect?) {
        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            let content = VirtualKeyboardView(controller: controller, onKeyOutput: onKeyOutput)
            let hosting = NSHostingController(rootView: content)
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 688, height: 288),
                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            newPanel.contentViewController = hosting
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = false
            newPanel.level = .floating
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            newPanel.hidesOnDeactivate = false
            newPanel.isMovableByWindowBackground = true
            panel = newPanel
            p = newPanel
        }

        let wasHidden = !p.isVisible
        let targetFrame = computeTargetFrame(panel: p, mode: positionMode, avoidRect: avoidRect, currentlyAtTop: currentDockIsTop)
        currentDockIsTop = (targetFrame.targetIsTop)

        if wasHidden {
            let startOffset: CGFloat = targetFrame.targetIsTop ? 22.0 : -22.0
            var entryFrame = targetFrame.rect
            entryFrame.origin.y += startOffset
            p.setFrame(entryFrame, display: true)
            p.alphaValue = 0.0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = Self.fluidCurve
                p.animator().alphaValue = 1.0
                p.animator().setFrame(targetFrame.rect, display: true)
            }
        } else {
            p.alphaValue = 1.0
            p.orderFrontRegardless()
            if !hasBeenManuallyDragged {
                position(panel: p, mode: positionMode, avoidRect: avoidRect, animated: true)
            }
        }
    }

    private func computeTargetFrame(panel: NSPanel, mode: KeyboardPositionMode, avoidRect: CGRect?, currentlyAtTop: Bool) -> (rect: NSRect, targetIsTop: Bool) {
        let screens = NSScreen.screens
        guard let primaryScreen = screens.first else {
            return (panel.frame, currentlyAtTop)
        }
        let primaryHeight = primaryScreen.frame.height

        // Pick the screen that contains the active text field (or mouse cursor),
        // NOT `NSScreen.main` which is often nil/wrong for a non-activating menu bar app.
        let targetScreen: NSScreen
        let validFieldRect: CGRect?
        if let axRect = avoidRect, axRect.width > 0 && axRect.height > 0 && axRect.height <= 240 {
            validFieldRect = axRect
            let appKitPoint = CGPoint(x: axRect.midX, y: primaryHeight - axRect.midY)
            targetScreen = screens.first(where: { $0.frame.contains(appKitPoint) }) ?? primaryScreen
        } else {
            validFieldRect = nil
            let mousePt = NSEvent.mouseLocation
            targetScreen = screens.first(where: { $0.frame.contains(mousePt) }) ?? primaryScreen
        }

        let visibleFrame = targetScreen.visibleFrame
        let size = panel.frame.size
        let x = visibleFrame.midX - (size.width / 2.0)

        let bottomY = visibleFrame.minY + 28.0
        let topY = visibleFrame.maxY - size.height - 28.0

        let dockTop: Bool
        switch mode {
        case .bottom:
            dockTop = false
        case .top:
            dockTop = true
        case .auto:
            if let axRect = validFieldRect {
                // Clean hysteresis using the field's vertical center ratio on its screen:
                // - Field below 62% down the screen -> dock TOP
                // - Field above 50% down the screen -> dock BOTTOM
                // - Between 50% and 62% -> stay put (prevents jumping / bouncing!)
                let fieldAppKitMidY = primaryHeight - axRect.midY
                let relativeFromTop = (targetScreen.frame.maxY - fieldAppKitMidY) / max(targetScreen.frame.height, 1.0)
                if relativeFromTop > 0.62 {
                    dockTop = true
                } else if relativeFromTop < 0.50 {
                    dockTop = false
                } else {
                    dockTop = currentlyAtTop
                }
            } else {
                // No valid compact field rect (e.g. tall web container) -> stay calmly at Bottom!
                dockTop = false
            }
        }

        let y = dockTop ? topY : bottomY
        let clampedX = min(max(x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
        let clampedY = min(max(y, visibleFrame.minY + 8), visibleFrame.maxY - size.height - 8)
        return (NSRect(origin: NSPoint(x: clampedX, y: clampedY), size: size), dockTop)
    }

    private func position(panel: NSPanel, mode: KeyboardPositionMode, avoidRect: CGRect?, animated: Bool) {
        let result = computeTargetFrame(panel: panel, mode: mode, avoidRect: avoidRect, currentlyAtTop: currentDockIsTop)
        currentDockIsTop = result.targetIsTop
        let targetFrame = result.rect

        guard abs(panel.frame.origin.y - targetFrame.origin.y) > 4 || abs(panel.frame.origin.x - targetFrame.origin.x) > 4 else {
            return
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.30
                ctx.timingFunction = Self.fluidCurve
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }
}
