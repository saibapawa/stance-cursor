import CoreGraphics
import Foundation

/// A movement the whole car performs.
public enum Effect: Equatable, Sendable {
    case none, wheelspin, spinOut, rev, rumble
}

/// A sound that starts.
public enum SoundCue: CaseIterable, Sendable {
    case horn, rev, squeal, hazardTick, popup, softTop
}

/// What the car is doing in one frame, beyond where it is.
public struct ReactionState: Equatable, Sendable {
    /// Flash brightness, 0...1.
    public var headlight = 0.0
    public var amber = 0.0
    /// The screen point the flashes are aimed at, while one is lit.
    public var beamTarget: CGPoint?
    public var hazardsOn = false
    public var hazardLit = false
    /// 0 = shut, 1 = fully open.
    public var popupOpen = 0.0
    /// 0 = the soft top is up, 1 = folded away.
    public var topFold = 0.0
    public var effect = Effect.none
    /// Seconds since `effect` began.
    public var effectTime = 0.0
    public var sleeping = false
    /// The sounds starting this frame.
    public var sounds: [SoundCue] = []

    /// A car at rest, awake, with nothing lit.
    public init() {}
}

/// How long the reactions last, in seconds; the preview window goes by these too.
public enum ReactionTiming {
    public static let flash = 0.45
    public static let popupHold = 1.5
    /// From shut to fully open.
    public static let popupTravel = 0.25
    public static let hazardHalfPeriod = 0.33
    /// After the last scroll.
    public static let wheelspin = 0.6
    public static let spinOut = 0.9
    /// The longest gap between the two middle clicks that fold or raise the soft top.
    public static let doubleClick = 0.4
    /// From up to folded away.
    public static let topTravel = 0.5
}

// Tuning. Times in seconds, distances in points.
private let dragThreshold = 6.0
private let revTime = 0.8
private let rumbleTime = 1.2
private let shakeRun = 14.0
/// A pointer that travels no farther than `restSlack` sideways in this long has come to rest.
private let restTime = 0.25
private let restSlack = 4.0
private let shakeReversals = 5
private let shakeWindow = 1.3
private let spinOutSpeed = 1100.0
private let shakeCooldown = 3.0
private let sleepDelay = 40.0

/// Decides how the car reacts to the mouse and the Mac.
public final class Reactor {
    private var time = 0.0

    /// When each light was last fired.
    private var headlightStart = -Double.infinity
    private var amberStart = -Double.infinity
    private var beamTarget = CGPoint.zero
    private var popupOpen = 0.0

    /// Whether the car has a soft top; without one, middle clicks do nothing.
    public var hasSoftTop = false
    /// Whether the soft top is down (or folding down). Set it before the first step to start
    /// with the top down; the fold then starts finished.
    public var topDown = false {
        didSet { if !started { topFold = topDown ? 1 : 0 } }
    }
    /// Told when a double middle click raises or lowers the top, with whether it is now down.
    public var onTopChange: ((Bool) -> Void)?
    private var topFold = 0.0
    private var lastMiddleDown = -Double.infinity
    private var started = false

    /// Where the held left button went down.
    private var pressPoint: CGPoint?
    private var dragStart: Double?
    private var hazardLit = false

    private var effect = Effect.none
    private var effectStart = 0.0
    private var lastScroll = 0.0

    private var shake = ShakeDetector()
    private var lastShake = -Double.infinity

    private var restPoint: CGPoint?
    private var lastInput = 0.0
    private var sleeping = false

    /// Reactions asked for by keys since the last step.
    private var pending: Set<KeyAction> = []
    /// When a key turned the hazards on, or nil while they are off.
    private var keyHazardsStart: Double?

    public init() {}

    /// Fires a reaction on the next step, as a key does. Hazards and the soft top switch on and
    /// off; the rest fire once.
    public func trigger(_ action: KeyAction) {
        pending.insert(action)
    }

    public func step(dt: Double, _ m: MouseSample, pose: CarPose, reduceMotion: Bool) -> ReactionState {
        time += max(dt, 0)
        started = true
        var state = ReactionState()
        let keys = pending
        pending = []
        if !keys.isEmpty { lastInput = time }

        wake(m)
        lights(m, keys, reduceMotion: reduceMotion, into: &state)
        popups(dt: dt, m, into: &state)
        softTop(dt: dt, m, keys, reduceMotion: reduceMotion, into: &state)
        hazards(m, keys, into: &state)
        effects(m, keys, into: &state)
        if m.volumeChanged || keys.contains(.horn) { state.sounds.append(.horn) }

        state.sleeping = sleeping
        state.effect = effect
        if reduceMotion, effect == .spinOut || effect == .wheelspin { state.effect = .none }
        state.effectTime = state.effect == .none ? 0 : time - effectStart
        return state
    }

    private func wake(_ m: MouseSample) {
        let rest = restPoint ?? m.p
        let moved = hypot(m.p.x - rest.x, m.p.y - rest.y) > 0.5
        if moved || restPoint == nil { restPoint = m.p }
        let input = moved || m.left || m.right || m.other || m.scroll != 0 || m.typed
            || m.leftDowns + m.rightDowns + m.otherDowns > 0
        if input { lastInput = time }
        sleeping = time - lastInput >= sleepDelay
    }

    private func lights(
        _ m: MouseSample, _ keys: Set<KeyAction>, reduceMotion: Bool, into state: inout ReactionState
    ) {
        let head = m.leftDowns > 0 || keys.contains(.headlights)
        let amber = m.rightDowns > 0 || keys.contains(.amber)
        if head { headlightStart = time }
        if amber { amberStart = time }
        if head || amber { beamTarget = m.p }

        func brightness(since start: Double) -> Double {
            let left = max(1 - (time - start) / ReactionTiming.flash, 0)
            // A quick drop with a soft tail, or a plain fade.
            return reduceMotion ? left : left * left
        }
        state.headlight = brightness(since: headlightStart)
        state.amber = brightness(since: amberStart)
        if state.headlight > 0 || state.amber > 0 { state.beamTarget = beamTarget }
    }

    private func popups(dt: Double, _ m: MouseSample, into state: inout ReactionState) {
        // The headlights last fired on the last left click.
        let open = time - headlightStart < ReactionTiming.popupHold
        if open, popupOpen == 0 { state.sounds.append(.popup) }
        let travel = max(dt, 0) / ReactionTiming.popupTravel
        popupOpen = open ? min(popupOpen + travel, 1) : max(popupOpen - travel, 0)
        state.popupOpen = popupOpen
    }

    private func softTop(
        dt: Double, _ m: MouseSample, _ keys: Set<KeyAction>, reduceMotion: Bool, into state: inout ReactionState
    ) {
        if hasSoftTop, m.otherDowns > 0 || keys.contains(.softTop) {
            // Two presses in one frame, or a second soon after the first, make a double click.
            // Its key switches the top at once.
            if keys.contains(.softTop) || m.otherDowns >= 2
                || time - lastMiddleDown <= ReactionTiming.doubleClick
            {
                topDown.toggle()
                lastMiddleDown = -.infinity
                state.sounds.append(.softTop)
                onTopChange?(topDown)
            } else {
                lastMiddleDown = time
            }
        }
        let target = topDown ? 1.0 : 0.0
        if reduceMotion {
            topFold = target
        } else {
            let travel = max(dt, 0) / ReactionTiming.topTravel
            topFold = topDown ? min(topFold + travel, 1) : max(topFold - travel, 0)
        }
        state.topFold = hasSoftTop ? topFold : 0
    }

    private func hazards(_ m: MouseSample, _ keys: Set<KeyAction>, into state: inout ReactionState) {
        if keys.contains(.hazards) { keyHazardsStart = keyHazardsStart == nil ? time : nil }
        if m.leftDowns > 0 || !m.left {
            pressPoint = nil
            dragStart = nil
        }
        if m.left {
            let press = pressPoint ?? m.p
            pressPoint = press
            if dragStart == nil, hypot(m.p.x - press.x, m.p.y - press.y) > dragThreshold {
                dragStart = time
            }
        }

        // A drag blinks them while it lasts; their key leaves them on until it is pressed again.
        let since = dragStart ?? keyHazardsStart
        let lit = since.map { Int((time - $0) / ReactionTiming.hazardHalfPeriod).isMultiple(of: 2) } ?? false
        if lit, !hazardLit { state.sounds.append(.hazardTick) }
        hazardLit = lit
        state.hazardsOn = since != nil
        state.hazardLit = lit
    }

    private func effects(_ m: MouseSample, _ keys: Set<KeyAction>, into state: inout ReactionState) {
        if m.scroll != 0 || keys.contains(.wheelspin) { lastScroll = time }
        let age = time - effectStart
        let over = switch effect {
        case .none: false
        case .wheelspin: time - lastScroll >= ReactionTiming.wheelspin
        case .spinOut: age >= ReactionTiming.spinOut
        case .rev: age >= revTime
        case .rumble: age >= rumbleTime
        }
        if over { effect = .none }

        func begin(_ next: Effect, sound: SoundCue?) {
            guard !sleeping, priority(of: next) > priority(of: effect) else { return }
            effect = next
            effectStart = time
            if let sound { state.sounds.append(sound) }
        }

        let speed = shake.step(time: time, x: m.p.x)
        if let speed, time - lastShake >= shakeCooldown {
            lastShake = time
            shake.reset()
            if speed > spinOutSpeed {
                begin(.spinOut, sound: .squeal)
            } else {
                begin(.rumble, sound: nil)
            }
        }
        if m.scroll != 0 || keys.contains(.wheelspin) { begin(.wheelspin, sound: .squeal) }
        if keys.contains(.spinOut) {
            lastShake = time
            begin(.spinOut, sound: .squeal)
        }
        if m.appLaunching { begin(.rev, sound: .rev) }
    }

    /// A higher priority interrupts a lower one. Effects compete only with each other.
    private func priority(of effect: Effect) -> Int {
        switch effect {
        case .none: 0
        case .rev: 1
        case .wheelspin: 2
        case .spinOut, .rumble: 3
        }
    }
}

/// Watches the pointer for quick left-right reversals.
private struct ShakeDetector {
    /// +1 or -1 while running right or left, 0 before the first run.
    private var direction = 0.0
    private var startX: Double?
    private var startTime = 0.0
    /// The farthest point of the current run, and when the pointer first and last was there.
    private var peakX = 0.0
    private var peakReached = 0.0
    private var peakLeft = 0.0
    /// Where and when the pointer last made headway.
    private var movedX = 0.0
    private var movedTime = -Double.infinity
    private var reversals: [(time: Double, speed: Double)] = []

    /// Returns the mean speed of the reversals when there are enough of them.
    mutating func step(time: Double, x: Double) -> Double? {
        if startX == nil { startX = x }

        // A rest ends the run, so that the time spent resting does not slow the next one.
        if abs(x - movedX) > restSlack {
            movedX = x
            movedTime = time
        } else if time - movedTime > restTime {
            direction = 0
            startX = x
            startTime = time
        }

        let start = startX ?? x
        if direction == 0 {
            if abs(x - start) <= 0.5 { startTime = time }
            if abs(x - start) >= shakeRun {
                direction = x > start ? 1 : -1
                peakX = x
                peakReached = time
                peakLeft = time
            }
        } else if (x - peakX) * direction > 0 {
            peakX = x
            peakReached = time
            peakLeft = time
        } else if abs(x - peakX) <= 0.5 {
            peakLeft = time
        } else if (peakX - x) * direction >= shakeRun {
            let duration = peakReached - startTime
            if duration > 0 { reversals.append((time, abs(peakX - start) / duration)) }
            direction = -direction
            startX = peakX
            startTime = peakLeft
            peakX = x
            peakReached = time
            peakLeft = time
        }

        reversals.removeAll { time - $0.time > shakeWindow }
        guard reversals.count >= shakeReversals else { return nil }
        return reversals.reduce(0) { $0 + $1.speed } / Double(reversals.count)
    }

    mutating func reset() {
        reversals = []
    }
}
