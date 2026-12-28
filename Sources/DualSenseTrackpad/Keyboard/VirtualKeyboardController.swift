import Foundation
import Combine

/// Actions emitted by `VirtualKeyboardController` when navigating or typing with the DualSense.
public enum KeyboardOutput: Equatable, Sendable {
    case text(String)
    case space
    case backspace
    case enter
    case close
}

public enum KeyboardLayoutMode: Equatable, Sendable {
    case letters
    case symbols
}

public struct VirtualKey: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let kind: Kind
    public let weight: Double

    public enum Kind: Equatable, Sendable {
        case character(String)
        case shift
        case symbols
        case space
        case backspace
        case enter
        case done
    }

    public init(id: String, label: String, kind: Kind, weight: Double = 1.0) {
        self.id = id
        self.label = label
        self.kind = kind
        self.weight = weight
    }
}

/// Pure, PS5-authentic On-Screen Keyboard state machine driven by DualSense controls:
/// - **D-Pad / Left Stick**: Move highlight using true visual horizontal-center matching
/// - **Cross (✕)**: Type / activate highlighted key
/// - **Square (□)**: Backspace / Delete
/// - **L2**: Shift toggle (`abc` ↔ `ABC`)
/// - **R2**: Enter / Return
/// - **L1 / R1**: Letters (`abc`) ↔ Numbers & Symbols (`123`)
/// - **Circle (◯)**: Close keyboard
/// (Triangle `△` is intentionally left free so Spotlight toggle never conflicts!)
public final class VirtualKeyboardController: ObservableObject {
    @Published public private(set) var isVisible: Bool = false
    @Published public private(set) var isShifted: Bool = false
    @Published public private(set) var layoutMode: KeyboardLayoutMode = .letters
    @Published public private(set) var selectedRow: Int = 1
    @Published public private(set) var selectedCol: Int = 4

    /// Configurable hold-repeat interval in seconds (lower = faster).
    public var repeatInterval: TimeInterval = 0.085

    // Previous button edges
    private var prevCross = false
    private var prevSquare = false
    private var prevTriangle = false
    private var prevCircle = false
    private var prevL1 = false
    private var prevR1 = false
    private var prevL2 = false
    private var prevR2 = false
    private var l2UsedAsChord = false

    /// When true, `L2` toggles Shift on release (only if not used in an `L2 + □ / △` chord),
    /// allowing seamless Copy (`⌘C`) and Paste (`⌘V`) right inside keyboard mode!
    public var allowL2CopyPasteChords: Bool = true

    // Smooth hold-repeat navigation timers
    private var prevDir: (dx: Int, dy: Int) = (0, 0)
    private var nextNavRepeatAt: TimeInterval = 0

    public init() {}

    public var rows: [[VirtualKey]] {
        switch layoutMode {
        case .letters:
            let c = isShifted ? { (s: String) in s.uppercased() } : { (s: String) in s }
            return [
                ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map {
                    VirtualKey(id: "num_\($0)", label: $0, kind: .character($0))
                },
                ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"].map {
                    let ch = c($0)
                    return VirtualKey(id: "l1_\($0)", label: ch, kind: .character(ch))
                },
                ["a", "s", "d", "f", "g", "h", "j", "k", "l", "-"].map {
                    let ch = ($0 == "-") ? "-" : c($0)
                    return VirtualKey(id: "l2_\($0)", label: ch, kind: .character(ch))
                },
                [VirtualKey(id: "shift", label: isShifted ? "⇧ ON" : "⇧", kind: .shift, weight: 1.45)]
                    + ["z", "x", "c", "v", "b", "n", "m", ","].map {
                        let ch = ($0 == ",") ? "," : c($0)
                        return VirtualKey(id: "l3_\($0)", label: ch, kind: .character(ch))
                    }
                    + [VirtualKey(id: "bksp", label: "⌫", kind: .backspace, weight: 1.45)],
                [
                    VirtualKey(id: "sym", label: "123", kind: .symbols, weight: 1.35),
                    VirtualKey(id: "at", label: "@", kind: .character("@"), weight: 0.9),
                    VirtualKey(id: "space", label: "Space", kind: .space, weight: 3.65),
                    VirtualKey(id: "dot", label: ".", kind: .character("."), weight: 0.9),
                    VirtualKey(id: "enter", label: "↵ Return", kind: .enter, weight: 1.65),
                    VirtualKey(id: "done", label: "✓ Done", kind: .done, weight: 1.45)
                ]
            ]

        case .symbols:
            return [
                ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map {
                    VirtualKey(id: "s0_\($0)", label: $0, kind: .character($0))
                },
                ["!", "@", "#", "$", "%", "^", "&", "*", "(", ")"].map {
                    VirtualKey(id: "s1_\($0)", label: $0, kind: .character($0))
                },
                ["-", "_", "=", "+", "[", "]", "{", "}", "\\", "|"].map {
                    VirtualKey(id: "s2_\($0)", label: $0, kind: .character($0))
                },
                [VirtualKey(id: "shift2", label: "abc", kind: .symbols, weight: 1.45)]
                    + [":", ";", "\"", "'", "<", ">", ",", "?", "/"].map {
                        VirtualKey(id: "s3_\($0)", label: $0, kind: .character($0))
                    }
                    + [VirtualKey(id: "bksp2", label: "⌫", kind: .backspace, weight: 1.45)],
                [
                    VirtualKey(id: "abc", label: "ABC", kind: .symbols, weight: 1.35),
                    VirtualKey(id: "tilde", label: "~", kind: .character("~"), weight: 0.9),
                    VirtualKey(id: "space2", label: "Space", kind: .space, weight: 3.65),
                    VirtualKey(id: "dot2", label: ".", kind: .character("."), weight: 0.9),
                    VirtualKey(id: "enter2", label: "↵ Return", kind: .enter, weight: 1.65),
                    VirtualKey(id: "done2", label: "✓ Done", kind: .done, weight: 1.45)
                ]
            ]
        }
    }

    public func show(syncingEdgesFrom state: DualSenseState? = nil) {
        isVisible = true
        clampSelection()
        if let state {
            syncButtonEdges(from: state)
        } else {
            clearButtonEdges()
        }
        prevDir = (0, 0)
        nextNavRepeatAt = 0
    }

    public func hide() {
        isVisible = false
        prevDir = (0, 0)
    }

    /// Computes normalized horizontal centers `[0, 1]` for every key in a row based on exact weights.
    private func normalizedCenters(for row: [VirtualKey]) -> [Double] {
        let total = max(row.reduce(0.0) { $0 + $1.weight }, 0.001)
        var cursor = 0.0
        return row.map { key in
            let mid = (cursor + key.weight * 0.5) / total
            cursor += key.weight
            return mid
        }
    }

    public func moveSelection(dx: Int, dy: Int) {
        let grid = rows
        guard !grid.isEmpty else { return }

        let safeRow = min(max(selectedRow, 0), grid.count - 1)
        let safeCol = min(max(selectedCol, 0), grid[safeRow].count - 1)

        var newRow = safeRow
        var newCol = safeCol

        if dy != 0 {
            let currentCenter = normalizedCenters(for: grid[safeRow])[safeCol]
            newRow = (safeRow + dy + grid.count) % grid.count
            let targetCenters = normalizedCenters(for: grid[newRow])
            // Pick the key whose visual center is closest to the previous key's center
            var bestIndex = 0
            var bestDist = Double.greatestFiniteMagnitude
            for (idx, cx) in targetCenters.enumerated() {
                let d = abs(cx - currentCenter)
                if d < bestDist {
                    bestDist = d
                    bestIndex = idx
                }
            }
            newCol = bestIndex
        }

        if dx != 0 {
            let count = grid[newRow].count
            newCol = (newCol + dx + count) % count
        }

        selectedRow = newRow
        selectedCol = newCol
    }

    public func selectKey(row: Int, col: Int) {
        let grid = rows
        guard row >= 0, row < grid.count, col >= 0, col < grid[row].count else { return }
        selectedRow = row
        selectedCol = col
    }

    public func activateKey(_ key: VirtualKey) -> KeyboardOutput? {
        switch key.kind {
        case .character(let ch):
            return .text(ch)
        case .shift:
            isShifted.toggle()
            return nil
        case .symbols:
            layoutMode = (layoutMode == .letters) ? .symbols : .letters
            clampSelection()
            return nil
        case .space:
            return .space
        case .backspace:
            return .backspace
        case .enter:
            return .enter
        case .done:
            hide()
            return .close
        }
    }

    public func activateSelectedKey() -> KeyboardOutput? {
        let grid = rows
        guard selectedRow >= 0, selectedRow < grid.count,
              selectedCol >= 0, selectedCol < grid[selectedRow].count else {
            return nil
        }
        return activateKey(grid[selectedRow][selectedCol])
    }

    /// Processes a DualSense state snapshot while the PS5 keyboard overlay is open.
    public func process(state: DualSenseState) -> [KeyboardOutput] {
        guard isVisible else {
            syncButtonEdges(from: state)
            return []
        }

        var outputs: [KeyboardOutput] = []
        let now = state.timestamp

        // 1. Directional navigation (D-Pad OR Left Stick with deadzone)
        var dx = 0
        var dy = 0
        if state.dpadLeft { dx -= 1 }
        if state.dpadRight { dx += 1 }
        if state.dpadUp { dy -= 1 }
        if state.dpadDown { dy += 1 }

        if dx == 0 && dy == 0 {
            let sx = Int(state.leftStickX) - 128
            let sy = Int(state.leftStickY) - 128
            let deadzone = 46
            if abs(sx) > deadzone && abs(sx) >= abs(sy) {
                dx = sx > 0 ? 1 : -1
            } else if abs(sy) > deadzone {
                dy = sy > 0 ? 1 : -1
            }
        }

        let currDir = (dx, dy)
        if dx == 0 && dy == 0 {
            prevDir = (0, 0)
            nextNavRepeatAt = 0
        } else if currDir != prevDir {
            moveSelection(dx: dx, dy: dy)
            prevDir = currDir
            nextNavRepeatAt = now + 0.28
        } else if now >= nextNavRepeatAt {
            moveSelection(dx: dx, dy: dy)
            nextNavRepeatAt = now + max(repeatInterval, 0.045)
        }

        // 2. PS5-authentic face & shoulder button actions
        if state.crossButton && !prevCross {
            if let out = activateSelectedKey() {
                outputs.append(out)
            }
        }
        // Reset chord flag BEFORE checking chord usage so simultaneous L2+□/△ presses work cleanly
        if allowL2CopyPasteChords {
            if state.l2Button && !prevL2 {
                l2UsedAsChord = false
            }
        }
        // Only treat Square as Backspace when L2 isn't held for Copy (⌘C) chord
        let l2ChordActive = allowL2CopyPasteChords && state.l2Button
        if state.squareButton && !prevSquare && !l2ChordActive {
            outputs.append(.backspace)
        }
        if l2ChordActive && ((state.squareButton && !prevSquare) || (state.triangleButton && !prevTriangle)) {
            l2UsedAsChord = true
        }
        if state.circleButton && !prevCircle {
            hide()
            outputs.append(.close)
        }
        if (state.l1Button && !prevL1) || (state.r1Button && !prevR1) {
            layoutMode = (layoutMode == .letters) ? .symbols : .letters
            clampSelection()
        }
        if allowL2CopyPasteChords {
            if !state.l2Button && prevL2 {
                if !l2UsedAsChord {
                    isShifted.toggle()
                }
                l2UsedAsChord = false
            }
        } else if state.l2Button && !prevL2 {
            isShifted.toggle()
        }
        if state.r2Button && !prevR2 {
            outputs.append(.enter)
        }

        syncButtonEdges(from: state)
        return outputs
    }

    private func clampSelection() {
        let grid = rows
        selectedRow = min(max(selectedRow, 0), grid.count - 1)
        selectedCol = min(max(selectedCol, 0), grid[selectedRow].count - 1)
    }

    private func syncButtonEdges(from state: DualSenseState) {
        prevCross = state.crossButton
        prevSquare = state.squareButton
        prevTriangle = state.triangleButton
        prevCircle = state.circleButton
        prevL1 = state.l1Button
        prevR1 = state.r1Button
        prevL2 = state.l2Button
        prevR2 = state.r2Button
    }

    private func clearButtonEdges() {
        prevCross = false
        prevSquare = false
        prevTriangle = false
        prevCircle = false
        prevL1 = false
        prevR1 = false
        prevL2 = false
        prevR2 = false
        l2UsedAsChord = false
    }
}
