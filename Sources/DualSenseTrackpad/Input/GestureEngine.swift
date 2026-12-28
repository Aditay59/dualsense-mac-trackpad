import Foundation

/// Pure, deterministic state machine translating `DualSenseState` snapshots
/// into high-level macOS pointer & gesture actions.
///
/// Key usability optimizations tuned specifically for the compact DualSense touchpad:
/// - Calibrated sub-linear precision curve so slow movements are pixel-accurate
/// - Adaptive EMA low-pass filter to remove capacitive micro-jitter without lag
/// - 2-finger landing grace window (`55 ms` / `14` raw units) so placing two fingers
///   to scroll doesn't move the cursor before finger 2 lands
/// - Post-2-finger exit cooldown (`220 ms`) so lifting one finger early after scrolling
///   or a brief capacitive dropout never jerks the cursor
/// - Physical click-press freeze window (`85 ms`) so clicking doesn't nudge the pointer
/// - Scroll axis locking + gentle smoothing + natural inertia
public final class GestureEngine {
    public var configuration: GestureConfiguration
    public private(set) var activeGesture: ActiveGestureKind = .idle
    public private(set) var lastScrollVelocity: (vx: Double, vy: Double) = (0, 0)

    private enum TwoFingerLock {
        case undecided
        case scrolling
        case pinching
        case horizontalFlickDone
    }

    private enum ScrollAxisLock {
        case none
        case vertical
        case horizontal
    }

    private struct TrackedFinger {
        let id: UInt8
        var x: Double
        var y: Double
        var startX: Double
        var startY: Double
        var totalDistance: Double = 0
    }

    private var trackedFingers: [UInt8: TrackedFinger] = [:]
    private var previousTimestamp: TimeInterval?

    // Gesture session state
    private var touchSessionStartTime: TimeInterval?
    private var maxFingersInSession: Int = 0
    private var twoFingerConfirmedForTap: Bool = false
    private var twoFingerFramesInSession: Int = 0
    private var twoFingerElapsedInSession: TimeInterval = 0
    private var sessionMovedExceedsTap: Bool = false
    private var edgeSwipeFired: Bool = false
    private var l1GestureFired: Bool = false
    private var l1StartPoint: (x: Double, y: Double)?

    // Precision & anti-jitter state
    private var singleFingerConfirmedMove: Bool = false
    private var smoothCursorDx: Double = 0
    private var smoothCursorDy: Double = 0
    private var twoFingerCooldownUntil: TimeInterval = 0
    private var hadTwoFingerGestureInSession: Bool = false
    private var clickFreezeUntil: TimeInterval = 0
    private var clickPressStartPos: (x: Double, y: Double)?

    // Two-finger gesture state
    private var twoFingerLock: TwoFingerLock = .undecided
    private var scrollAxisLock: ScrollAxisLock = .none
    private var twoFingerStartMid: (x: Double, y: Double)?
    private var twoFingerPrevMid: (x: Double, y: Double)?
    private var twoFingerPrevDistance: Double?
    private var twoFingerStartDistance: Double?
    private var twoFingerStartFingers: [UInt8: (x: Double, y: Double)] = [:]
    private var smoothedVelocity: (vx: Double, vy: Double) = (0, 0)
    private var smoothedScrollDx: Double = 0
    private var smoothedScrollDy: Double = 0
    private var isScrollActive: Bool = false
    private var isMagnifyActive: Bool = false

    // Physical button tracking
    private var prevTouchpadButton: Bool = false
    private var prevMuteButton: Bool = false
    private var activePhysicalButton: MouseButtonKind?

    private enum MouseButtonKind {
        case left
        case right
    }

    // Delayed two-finger tap state (for optional Smart Zoom double-tap)
    private var pendingTwoFingerTapAt: TimeInterval?

    public init(configuration: GestureConfiguration = GestureConfiguration()) {
        self.configuration = configuration
    }

    public func reset() {
        trackedFingers.removeAll()
        previousTimestamp = nil
        resetTouchSession()
        prevTouchpadButton = false
        prevMuteButton = false
        activePhysicalButton = nil
        pendingTwoFingerTapAt = nil
        smoothedVelocity = (0, 0)
        lastScrollVelocity = (0, 0)
        activeGesture = .idle
    }

    /// Processes any timed deferred actions (used for two-finger double-tap Smart Zoom).
    public func tick(now: TimeInterval) -> [GestureAction] {
        guard configuration.twoFingerDoubleTapSmartZoom,
              let pending = pendingTwoFingerTapAt,
              now - pending >= 0.24 else {
            return []
        }
        pendingTwoFingerTapAt = nil
        activeGesture = .rightClick
        return [.rightClick]
    }

    public func process(state: DualSenseState, isEnabled: Bool) -> [GestureAction] {
        var actions: [GestureAction] = []

        // Mute button toggle always works even while paused
        if configuration.muteTogglesPause && state.muteButton && !prevMuteButton {
            actions.append(.togglePause)
        }
        prevMuteButton = state.muteButton

        guard isEnabled else {
            if activePhysicalButton == .left {
                actions.append(.leftMouseUp)
            } else if activePhysicalButton == .right {
                actions.append(.rightMouseUp)
            }
            activePhysicalButton = nil
            prevTouchpadButton = state.touchpadButton
            activeGesture = .paused
            trackedFingers.removeAll()
            resetTouchSession()
            return actions
        }

        let now = state.timestamp
        let dt = computeDeltaTime(now: now)
        let rawActiveList = state.activeTouches
        // Reject tiny palm/thumb grazes resting on the outer 3.5% bezel when palm rejection is ON,
        // while keeping full pad active during physical drag so slider drags never drop.
        let activeList: [TouchPoint]
        if configuration.palmEdgeRejectionEnabled && activePhysicalButton == nil && rawActiveList.count >= 2 {
            let filtered = rawActiveList.filter { !isOuterBezelGraze($0) }
            activeList = filtered.isEmpty ? rawActiveList : filtered
        } else {
            activeList = rawActiveList
        }
        let activeIDs = Set(activeList.map(\.trackingID))

        let prevTracked = trackedFingers

        // Update tracked finger map by trackingID
        var newTracked: [UInt8: TrackedFinger] = [:]
        for pt in activeList {
            let fx = Double(pt.x)
            let fy = Double(pt.y)
            if var existing = prevTracked[pt.trackingID] {
                let step = hypot(fx - existing.x, fy - existing.y)
                if step < 300 {
                    existing.totalDistance += step
                }
                existing.x = fx
                existing.y = fy
                newTracked[pt.trackingID] = existing
            } else {
                newTracked[pt.trackingID] = TrackedFinger(
                    id: pt.trackingID,
                    x: fx,
                    y: fy,
                    startX: fx,
                    startY: fy,
                    totalDistance: 0
                )
            }
        }
        trackedFingers = newTracked

        // Physical touchpad click transitions
        if state.touchpadButton && !prevTouchpadButton {
            let isRight = shouldTriggerPhysicalRightClick(activeTouches: activeList)
            if isRight {
                activePhysicalButton = .right
                actions.append(.rightMouseDown)
                activeGesture = .rightClick
            } else {
                activePhysicalButton = .left
                actions.append(.leftMouseDown)
                activeGesture = .leftClick
            }
            // Freeze tiny thumb-roll jitter right as the physical click engages
            clickFreezeUntil = now + configuration.clickFreezeDuration
            if let f = activeList.first {
                clickPressStartPos = (Double(f.x), Double(f.y))
            }
            sessionMovedExceedsTap = true
            singleFingerConfirmedMove = false
        } else if !state.touchpadButton && prevTouchpadButton {
            if activePhysicalButton == .right {
                actions.append(.rightMouseUp)
            } else if activePhysicalButton == .left {
                actions.append(.leftMouseUp)
            }
            activePhysicalButton = nil
            clickPressStartPos = nil
        }
        prevTouchpadButton = state.touchpadButton

        // Touch count lifecycle
        let prevCount = prevTracked.count
        let currCount = newTracked.count

        if prevCount == 0 && currCount > 0 {
            touchSessionStartTime = now
            maxFingersInSession = currCount
            twoFingerConfirmedForTap = false
            twoFingerFramesInSession = 0
            twoFingerElapsedInSession = 0
            sessionMovedExceedsTap = (activePhysicalButton != nil)
            edgeSwipeFired = false
            l1GestureFired = false
            l1StartPoint = nil
            singleFingerConfirmedMove = false
            hadTwoFingerGestureInSession = false
            smoothCursorDx = 0
            smoothCursorDy = 0
            smoothedScrollDx = 0
            smoothedScrollDy = 0
            twoFingerLock = .undecided
            scrollAxisLock = .none
            smoothedVelocity = (0, 0)
            lastScrollVelocity = (0, 0)
        }

        if currCount > maxFingersInSession {
            maxFingersInSession = currCount
        }

        // Confirm genuine two-finger contact (rejects 1-frame capacitive ghost touches AND
        // resting opposite-edge thumbs that are > 950 units apart, which otherwise turn
        // normal 1-finger left-side taps into accidental Right Clicks!).
        if currCount >= 2 && activePhysicalButton == nil {
            let sorted = newTracked.values.sorted { $0.id < $1.id }
            let sep = hypot(sorted[1].x - sorted[0].x, sorted[1].y - sorted[0].y)
            if sep >= 100.0 && sep <= 950.0 {
                twoFingerFramesInSession += 1
                twoFingerElapsedInSession += dt
                if twoFingerFramesInSession >= 3 || twoFingerElapsedInSession >= 0.018 {
                    twoFingerConfirmedForTap = true
                    hadTwoFingerGestureInSession = true
                }
            }
        }

        // Check tap movement threshold using NET displacement from touchdown (so capacitive
        // micro-jitter bouncing back and forth while tapping never cancels a left click!).
        for finger in newTracked.values {
            let netDisplacement = hypot(finger.x - finger.startX, finger.y - finger.startY)
            if netDisplacement > configuration.tapMaxMovement {
                sessionMovedExceedsTap = true
            }
        }

        // Handle lifting all fingers
        if prevCount > 0 && currCount == 0 {
            if isScrollActive {
                actions.append(.scroll(dx: 0, dy: 0, phase: .ended))
                isScrollActive = false
                lastScrollVelocity = smoothedVelocity
            }
            if isMagnifyActive {
                actions.append(.magnify(delta: 0, phase: .ended))
                isMagnifyActive = false
            }

            if let start = touchSessionStartTime,
               (now - start) <= configuration.tapMaxDuration,
               !sessionMovedExceedsTap,
               activePhysicalButton == nil,
               !edgeSwipeFired,
               !l1GestureFired {
                if twoFingerConfirmedForTap && configuration.twoFingerTapRightClick {
                    if configuration.twoFingerDoubleTapSmartZoom {
                        if let prevTap = pendingTwoFingerTapAt, (now - prevTap) < 0.24 {
                            pendingTwoFingerTapAt = nil
                            actions.append(.smartZoom)
                            activeGesture = .smartZoom
                        } else {
                            pendingTwoFingerTapAt = now
                        }
                    } else {
                        actions.append(.rightClick)
                        activeGesture = .rightClick
                    }
                } else if configuration.tapToClick {
                    actions.append(.leftClick)
                    activeGesture = .leftClick
                }
            } else {
                activeGesture = (lastScrollVelocity.vx != 0 || lastScrollVelocity.vy != 0) ? .momentum : .idle
            }

            resetTouchSession()
            return actions
        }

        // Physical Left Click Drag Priority (handles BOTH 1-finger drag AND MacBook-style
        // "hold click with thumb, slide right with second finger" for sliders & text selection!)
        if activePhysicalButton == .left && currCount >= 1 {
            // Find whichever active finger actually moved the most (ignores stationary click-thumb)
            var bestFinger: TrackedFinger?
            var bestDx = 0.0
            var bestDy = 0.0
            var bestDist = 0.0
            for finger in newTracked.values {
                guard let prev = prevTracked[finger.id], activeIDs.contains(finger.id) else { continue }
                let dx = finger.x - prev.x
                let dy = finger.y - prev.y
                let d = hypot(dx, dy)
                if d > bestDist && d < 260 {
                    bestDist = d
                    bestDx = dx
                    bestDy = dy
                    bestFinger = finger
                }
            }
            if let moving = bestFinger, bestDist > 0 {
                if now < clickFreezeUntil {
                    if let startPos = clickPressStartPos, hypot(moving.x - startPos.x, moving.y - startPos.y) < 18 {
                        return actions
                    }
                }
                let (scaledDx, scaledDy) = applyPointerAcceleration(rawDx: bestDx, rawDy: bestDy, dt: dt)
                let (filteredDx, filteredDy) = applyAdaptiveSmoothing(dx: scaledDx, dy: scaledDy, rawSpeed: bestDist / max(dt, 0.002))
                if hypot(filteredDx, filteredDy) > 0.005 {
                    actions.append(.moveCursor(dx: filteredDx, dy: filteredDy))
                    activeGesture = .dragging
                }
            }
            return actions
        }

        // L1 Modifier Mode (emulates 3- and 4-finger Mac gestures reliably)
        if configuration.l1ModifierGestures && state.l1Button && currCount >= 1 {
            if currCount == 2 {
                let sorted = activeList.sorted { $0.trackingID < $1.trackingID }
                let dist = hypot(Double(sorted[1].x - sorted[0].x), Double(sorted[1].y - sorted[0].y))
                if let startDist = twoFingerStartDistance {
                    if !l1GestureFired && abs(dist - startDist) > 120 {
                        l1GestureFired = true
                        sessionMovedExceedsTap = true
                        actions.append(.showDesktop)
                        activeGesture = .showDesktop
                    }
                } else {
                    twoFingerStartDistance = dist
                }
                return actions
            }

            if let finger = newTracked.values.first {
                if let start = l1StartPoint {
                    if !l1GestureFired {
                        let dx = finger.x - start.x
                        let dy = finger.y - start.y
                        let threshold = 150.0
                        if abs(dx) > threshold || abs(dy) > threshold {
                            l1GestureFired = true
                            sessionMovedExceedsTap = true
                            if abs(dx) >= abs(dy) {
                                if dx < 0 {
                                    actions.append(.switchSpaceRight)
                                    activeGesture = .swipeSpaceRight
                                } else {
                                    actions.append(.switchSpaceLeft)
                                    activeGesture = .swipeSpaceLeft
                                }
                            } else {
                                if dy < 0 {
                                    actions.append(.missionControl)
                                    activeGesture = .missionControl
                                } else {
                                    actions.append(.appExpose)
                                    activeGesture = .appExpose
                                }
                            }
                        }
                    }
                } else {
                    l1StartPoint = (finger.x, finger.y)
                }
            }
            return actions
        } else {
            l1StartPoint = nil
        }

        // Handle dropping from 2 fingers down to 1:
        // Lock out cursor movement for `twoFingerExitCooldown` so lifting one finger slightly
        // before the other after scrolling/pinching NEVER jerks the cursor!
        if prevCount >= 2 && currCount == 1 {
            if isScrollActive {
                actions.append(.scroll(dx: 0, dy: 0, phase: .ended))
                isScrollActive = false
                lastScrollVelocity = smoothedVelocity
            }
            if isMagnifyActive {
                actions.append(.magnify(delta: 0, phase: .ended))
                isMagnifyActive = false
            }
            twoFingerCooldownUntil = now + configuration.twoFingerExitCooldown
            smoothCursorDx = 0
            smoothCursorDy = 0
            singleFingerConfirmedMove = false
            twoFingerLock = .undecided
            twoFingerStartMid = nil
            twoFingerPrevMid = nil
            twoFingerPrevDistance = nil
            twoFingerStartDistance = nil
            twoFingerStartFingers.removeAll()
            scrollAxisLock = .none
            return actions
        }

        // Single-finger cursor move / edge swipe
        if currCount == 1, let finger = newTracked.values.first {
            // Stay locked out during post-two-finger exit cooldown OR while still inside a
            // two-finger session until the user completely lifts all fingers.
            if now < twoFingerCooldownUntil || (hadTwoFingerGestureInSession && twoFingerLock != .undecided) {
                return actions
            }

            // If user had a 2-finger gesture in this session and still hasn't lifted both fingers,
            // keep cursor frozen to prevent any accidental drift after scrolling/pinching.
            if hadTwoFingerGestureInSession && activePhysicalButton == nil {
                return actions
            }

            // Check top/bottom edge swipes (Mission Control / App Exposé)
            if configuration.edgeSwipeMode == .missionControlAndExpose &&
                activePhysicalButton == nil &&
                !edgeSwipeFired &&
                maxFingersInSession == 1 {
                let startNormY = finger.startY / TouchPoint.maxY
                let totalDx = finger.x - finger.startX
                let totalDy = finger.y - finger.startY
                if startNormY > 0.78 && totalDy < -180 && abs(totalDy) > abs(totalDx) * 1.4 {
                    edgeSwipeFired = true
                    sessionMovedExceedsTap = true
                    actions.append(.missionControl)
                    activeGesture = .missionControl
                    return actions
                } else if startNormY < 0.22 && totalDy > 180 && abs(totalDy) > abs(totalDx) * 1.4 {
                    edgeSwipeFired = true
                    sessionMovedExceedsTap = true
                    actions.append(.appExpose)
                    activeGesture = .appExpose
                    return actions
                }
            }

            if edgeSwipeFired {
                return actions
            }

            // Physical click-press freeze window so thumb roll doesn't pull cursor off target
            if activePhysicalButton != nil && now < clickFreezeUntil {
                if let startPos = clickPressStartPos {
                    if hypot(finger.x - startPos.x, finger.y - startPos.y) < 18 {
                        return actions
                    }
                } else {
                    return actions
                }
            }

            // Landing & tap stability grace window:
            // When Finger 1 touches down, absorb slight thumb-roll wobble (24 raw units / 75 ms)
            // so taps stay rock-solid on small buttons AND Finger 2 has time to land for scrolling.
            if !singleFingerConfirmedMove && activePhysicalButton == nil {
                let elapsed = now - (touchSessionStartTime ?? now)
                let distFromStart = hypot(finger.x - finger.startX, finger.y - finger.startY)
                if elapsed < configuration.twoFingerLandingGrace && distFromStart < 24.0 {
                    return actions
                }
                singleFingerConfirmedMove = true
            }

            if let prev = prevTracked[finger.id], activeIDs.contains(finger.id) {
                let rawDx = finger.x - prev.x
                let rawDy = finger.y - prev.y
                let stepDist = hypot(rawDx, rawDy)
                if stepDist < 260 && (rawDx != 0 || rawDy != 0) {
                    let (scaledDx, scaledDy) = applyPointerAcceleration(rawDx: rawDx, rawDy: rawDy, dt: dt)
                    let (filteredDx, filteredDy) = applyAdaptiveSmoothing(dx: scaledDx, dy: scaledDy, rawSpeed: stepDist / max(dt, 0.002))
                    if hypot(filteredDx, filteredDy) > 0.005 {
                        actions.append(.moveCursor(dx: filteredDx, dy: filteredDy))
                        activeGesture = (activePhysicalButton == .left) ? .dragging : .moving
                    }
                }
            }
            return actions
        }

        // Two-finger gestures: Scroll, Pinch-to-Zoom, Horizontal Flick
        if currCount >= 2 {
            // Clear any pending single-finger cursor movement immediately
            smoothCursorDx = 0
            smoothCursorDy = 0
            twoFingerCooldownUntil = 0

            let sorted = newTracked.values.sorted { $0.id < $1.id }
            let f0 = sorted[0]
            let f1 = sorted[1]
            let midX = (f0.x + f1.x) * 0.5
            let midY = (f0.y + f1.y) * 0.5
            let dist = hypot(f1.x - f0.x, f1.y - f0.y)

            // Initialize two-finger reference on transition into 2 fingers
            if twoFingerPrevMid == nil || prevCount < 2 {
                twoFingerStartMid = (midX, midY)
                twoFingerPrevMid = (midX, midY)
                twoFingerStartDistance = dist
                twoFingerPrevDistance = dist
                twoFingerStartFingers = [f0.id: (f0.x, f0.y), f1.id: (f1.x, f1.y)]
                twoFingerLock = .undecided
                scrollAxisLock = .none
                smoothedScrollDx = 0
                smoothedScrollDy = 0
                return actions
            }

            guard let startMid = twoFingerStartMid,
                  let prevMid = twoFingerPrevMid,
                  let startDist = twoFingerStartDistance,
                  let prevDist = twoFingerPrevDistance else {
                return actions
            }

            let stepMidX = midX - prevMid.x
            let stepMidY = midY - prevMid.y
            let totalMidX = midX - startMid.x
            let totalMidY = midY - startMid.y
            let stepDist = dist - prevDist
            let totalDist = dist - startDist

            // Sanity spike filter
            if hypot(stepMidX, stepMidY) > 280 || abs(stepDist) > 280 {
                twoFingerPrevMid = (midX, midY)
                twoFingerPrevDistance = dist
                return actions
            }

            // Decide gesture lock if undecided
            if twoFingerLock == .undecided {
                let s0 = twoFingerStartFingers[f0.id]
                let s1 = twoFingerStartFingers[f1.id]
                var dot = 1.0
                if let s0, let s1 {
                    let v0x = f0.x - s0.x
                    let v0y = f0.y - s0.y
                    let v1x = f1.x - s1.x
                    let v1y = f1.y - s1.y
                    let len0 = hypot(v0x, v0y)
                    let len1 = hypot(v1x, v1y)
                    if len0 > 12 && len1 > 12 {
                        dot = (v0x * v1x + v0y * v1y) / (len0 * len1)
                    }
                }

                let midMag = hypot(totalMidX, totalMidY)

                if configuration.pinchToZoomEnabled &&
                    abs(totalDist) > 54 &&
                    (dot < 0.05 || abs(totalDist) > midMag * 1.35) {
                    twoFingerLock = .pinching
                    isMagnifyActive = true
                    sessionMovedExceedsTap = true
                    actions.append(.magnify(delta: 0, phase: .began))
                    activeGesture = .pinching
                } else if configuration.horizontalSwipeMode != .scroll &&
                            abs(totalMidX) > 260 &&
                            abs(totalMidX) > abs(totalMidY) * 2.1 {
                    twoFingerLock = .horizontalFlickDone
                    sessionMovedExceedsTap = true
                    if configuration.horizontalSwipeMode == .browserNavigation {
                        if totalMidX > 0 {
                            actions.append(.browserBack)
                            activeGesture = .browserBack
                        } else {
                            actions.append(.browserForward)
                            activeGesture = .browserForward
                        }
                    } else if configuration.horizontalSwipeMode == .switchSpaces {
                        if totalMidX > 0 {
                            actions.append(.switchSpaceLeft)
                            activeGesture = .swipeSpaceLeft
                        } else {
                            actions.append(.switchSpaceRight)
                            activeGesture = .swipeSpaceRight
                        }
                    }
                    twoFingerPrevMid = (midX, midY)
                    twoFingerPrevDistance = dist
                    return actions
                } else if midMag > 12 {
                    twoFingerLock = .scrolling
                    isScrollActive = true
                    sessionMovedExceedsTap = true
                    if configuration.axisLockScroll {
                        if abs(totalMidY) > abs(totalMidX) * 1.55 {
                            scrollAxisLock = .vertical
                        } else if abs(totalMidX) > abs(totalMidY) * 1.55 {
                            scrollAxisLock = .horizontal
                        } else {
                            scrollAxisLock = .none
                        }
                    }
                    actions.append(.scroll(dx: 0, dy: 0, phase: .began))
                    activeGesture = .scrolling
                }
            }

            switch twoFingerLock {
            case .pinching:
                if abs(stepDist) > 0.01 {
                    let normDelta = stepDist / 440.0
                    actions.append(.magnify(delta: normDelta, phase: .changed))
                    activeGesture = .pinching
                }

            case .scrolling:
                var scrollDx = stepMidX
                var scrollDy = stepMidY
                if configuration.axisLockScroll {
                    switch scrollAxisLock {
                    case .vertical: scrollDx = 0
                    case .horizontal: scrollDy = 0
                    case .none: break
                    }
                }
                let sign = configuration.naturalScrolling ? 1.0 : -1.0
                let scale = 0.22 * configuration.scrollSensitivity
                let targetDx = scrollDx * scale * sign
                let targetDy = scrollDy * scale * sign

                // Light smoothing for silky scrolling without micro-stutter
                smoothedScrollDx = smoothedScrollDx * 0.25 + targetDx * 0.75
                smoothedScrollDy = smoothedScrollDy * 0.25 + targetDy * 0.75

                if abs(smoothedScrollDx) > 0.01 || abs(smoothedScrollDy) > 0.01 {
                    actions.append(.scroll(dx: smoothedScrollDx, dy: smoothedScrollDy, phase: .changed))
                    let safeDt = max(dt, 0.002)
                    let instVx = smoothedScrollDx / safeDt
                    let instVy = smoothedScrollDy / safeDt
                    smoothedVelocity = (
                        vx: smoothedVelocity.vx * 0.6 + instVx * 0.4,
                        vy: smoothedVelocity.vy * 0.6 + instVy * 0.4
                    )
                    activeGesture = .scrolling
                }

            case .undecided, .horizontalFlickDone:
                break
            }

            twoFingerPrevMid = (midX, midY)
            twoFingerPrevDistance = dist
        }

        return actions
    }

    private func isOuterBezelGraze(_ point: TouchPoint) -> Bool {
        let nx = point.normalizedX
        let ny = point.normalizedY
        return nx < 0.035 || nx > 0.965 || ny > 0.965
    }

    private func shouldTriggerPhysicalRightClick(activeTouches: [TouchPoint]) -> Bool {
        let usable = configuration.palmEdgeRejectionEnabled
            ? activeTouches.filter { !isOuterBezelGraze($0) }
            : activeTouches
        let candidates = usable.isEmpty ? activeTouches : usable

        // Genuine two-finger physical press: fingers must be close enough to be a pair
        // (100...950 raw units), never opposite-edge thumb rests!
        if candidates.count >= 2 {
            let sep = hypot(
                Double(candidates[1].x - candidates[0].x),
                Double(candidates[1].y - candidates[0].y)
            )
            if sep >= 100.0 && sep <= 950.0 {
                return true
            }
        }

        // Reliable bottom-right corner zone (matches visualizer: x >= 65%, y >= 62%).
        // Only checks the primary non-edge touch so resting left thumb never breaks it.
        if configuration.bottomRightCornerRightClick, let f = candidates.last {
            if f.normalizedX >= 0.65 && f.normalizedY >= 0.62 &&
                !candidates.contains(where: { $0.normalizedX < 0.55 }) {
                return true
            }
        }
        return false
    }

    /// Mac-style precision curve calibrated for the compact 52×34 mm DualSense touchpad:
    /// - Slow movements are damped sub-linearly (~0.55×–0.85×) for pixel-perfect clicking
    /// - Brisk flicks accelerate smoothly up to a controlled cap
    private func applyPointerAcceleration(rawDx: Double, rawDy: Double, dt: TimeInterval) -> (Double, Double) {
        let baseScale = 0.21 * configuration.cursorSensitivity
        let dist = hypot(rawDx, rawDy)
        let speed = dist / max(dt, 0.002) // raw units per second

        let gain: Double
        if speed < 360 {
            // Precision zone for hitting small buttons / text selection
            let t = speed / 360.0
            gain = 0.55 + 0.45 * t
        } else {
            let accelNorm = min((speed - 360.0) / 1400.0, 2.8)
            gain = min(1.0 + configuration.acceleration * pow(accelNorm, 1.05), 3.2)
        }

        let scale = baseScale * gain
        return (rawDx * scale, rawDy * scale)
    }

    /// Adaptive EMA low-pass filter: stronger smoothing when moving slowly to remove
    /// capacitive jitter, minimal lag when moving rapidly.
    private func applyAdaptiveSmoothing(dx: Double, dy: Double, rawSpeed: Double) -> (Double, Double) {
        let strength = min(max(configuration.pointerSmoothing, 0.0), 0.85)
        guard strength > 0.01 else { return (dx, dy) }

        // Blend smoothing down as hand speed increases
        let speedFactor = min(rawSpeed / 1200.0, 1.0)
        let alpha = 1.0 - strength * (1.0 - 0.65 * speedFactor) // higher alpha = more responsive
        smoothCursorDx = smoothCursorDx * (1.0 - alpha) + dx * alpha
        smoothCursorDy = smoothCursorDy * (1.0 - alpha) + dy * alpha
        return (smoothCursorDx, smoothCursorDy)
    }

    private func computeDeltaTime(now: TimeInterval) -> TimeInterval {
        defer { previousTimestamp = now }
        guard let prev = previousTimestamp, now > prev else {
            return 1.0 / 250.0
        }
        return min(max(now - prev, 0.001), 0.1)
    }

    private func resetTouchSession() {
        touchSessionStartTime = nil
        maxFingersInSession = 0
        twoFingerConfirmedForTap = false
        twoFingerFramesInSession = 0
        twoFingerElapsedInSession = 0
        sessionMovedExceedsTap = false
        edgeSwipeFired = false
        l1GestureFired = false
        l1StartPoint = nil
        singleFingerConfirmedMove = false
        hadTwoFingerGestureInSession = false
        smoothCursorDx = 0
        smoothCursorDy = 0
        smoothedScrollDx = 0
        smoothedScrollDy = 0
        twoFingerLock = .undecided
        scrollAxisLock = .none
        twoFingerStartMid = nil
        twoFingerPrevMid = nil
        twoFingerStartDistance = nil
        twoFingerPrevDistance = nil
        twoFingerStartFingers.removeAll()
        smoothedVelocity = (0, 0)
    }
}
