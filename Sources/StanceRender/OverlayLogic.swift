import CoreGraphics
import StanceCore

/// The overlay's decisions that need no window or screen, kept apart so they can be tested.
public enum OverlayLogic {
    /// What one frame showed.
    public struct Frame {
        public var pose: CarPose
        public var motion: BodyMotion
        public var reaction: ReactionState
        public var pointer: CGPoint

        public init(pose: CarPose, motion: BodyMotion, reaction: ReactionState, pointer: CGPoint) {
            self.pose = pose
            self.motion = motion
            self.reaction = reaction
            self.pointer = pointer
        }
    }

    /// True when the car did not visibly change from `a` to `b` and was doing nothing in either,
    /// so a picture of `a` still stands for `b`.
    public static func settled(from a: Frame, to b: Frame) -> Bool {
        func near(_ x: Double, _ y: Double, _ slack: Double) -> Bool { abs(x - y) < slack }
        func quiet(_ r: ReactionState) -> Bool {
            r.headlight == 0 && r.amber == 0 && !r.hazardsOn && r.effect == .none
        }
        return a.pointer == b.pointer
            && near(a.pose.position.x, b.pose.position.x, 0.01)
            && near(a.pose.position.y, b.pose.position.y, 0.01)
            && near(a.pose.heading, b.pose.heading, 0.0005)
            && near(a.pose.scale, b.pose.scale, 0.001) && near(a.pose.opacity, b.pose.opacity, 0.001)
            && near(a.motion.pitch, b.motion.pitch, 0.0002) && near(a.motion.roll, b.motion.roll, 0.0002)
            && near(a.motion.heave, b.motion.heave, 0.0001) && near(a.motion.steer, b.motion.steer, 0.002)
            && near(a.motion.wheelSpin, b.motion.wheelSpin, 0.002)
            && quiet(a.reaction) && quiet(b.reaction)
            && a.reaction.popupOpen == b.reaction.popupOpen && a.reaction.topFold == b.reaction.topFold
            && a.reaction.sleeping == b.reaction.sleeping
    }

    /// Whether a frame is drawn. The first still frame is, so that whatever switched off on it
    /// (a light, the last wisp of smoke) is seen to be off; only the still frames after it,
    /// which look the same, are not. `stale` is true when something other than the car changed.
    public static func draws(still: Bool, wasResting: Bool, stale: Bool) -> Bool {
        !(still && wasResting && !stale)
    }

    /// The suspension counts wheel turns from speed alone; this gives `turned` its sign, negative
    /// when the car moved against its heading.
    public static func signedTurn(_ turned: Double, from: CGPoint, to: CGPoint, heading: Double) -> Double {
        let forward = (to.x - from.x) * cos(heading) + (to.y - from.y) * sin(heading)
        return forward < 0 ? -turned : turned
    }

    /// Which of `screens` runs the frames when the pointer is on `screen`: that one, or the first
    /// if it is not among them. Nil when there are none.
    public static func drivingScreen(for screen: CGRect, among screens: [CGRect]) -> Int? {
        screens.firstIndex(of: screen) ?? (screens.isEmpty ? nil : 0)
    }

    /// Where one screen's views go for a frame. A null rectangle means the view is hidden.
    public struct Placement: Equatable {
        /// The car's view, in screen points.
        public var car: CGRect
        /// What the car's view draws: the light too, when all of it fits inside.
        public var carLayers: SceneLayers
        /// The light's own view, for a flash that reaches outside the car's.
        public var beam: CGRect
        /// Where the car's view draws the pointer's dot, if it does.
        public var dot: CGPoint?
        /// Where the glyph layer shows the pointer, if it does.
        public var glyph: CGPoint?
    }

    /// Lays out one screen's views.
    /// - Parameters:
    ///   - car: the car's position.
    ///   - pointer: the pointer, or nil when it is on another screen.
    ///   - beam: the light's bounds, or nil when there is no flash.
    ///   - isDot: whether the pointer is the plain arrow, which the dot stands in for.
    ///   - covered: where the car's view is now; it stays there while the car fits inside.
    ///   - screen: this screen's frame.
    ///   - reach: the side of the square around the car that its glows and smoke stay in.
    ///   - room: the side of the car's view.
    ///   - scale: pixels per point.
    public static func place(
        car: CGPoint, pointer: CGPoint?, beam: CGRect?, isDot: Bool, covered: CGRect, screen: CGRect,
        reach: Double, room: Double, scale: Double
    ) -> Placement {
        /// On whole pixels, so the picture is not blurred.
        func snapped(_ rect: CGRect) -> CGRect {
            guard !rect.isNull else { return rect }
            func snap(_ value: Double) -> Double { (value * scale).rounded() / scale }
            return CGRect(x: snap(rect.minX), y: snap(rect.minY), width: snap(rect.width), height: snap(rect.height))
        }
        /// The light's view: grown to a coarse grid, so it is not resized on every frame of a
        /// flash, and cut off at the screen's edge.
        func beamView(_ rect: CGRect) -> CGRect {
            let grid = 32.0
            let low = CGPoint(x: (rect.minX / grid).rounded(.down) * grid, y: (rect.minY / grid).rounded(.down) * grid)
            let high = CGPoint(x: (rect.maxX / grid).rounded(.up) * grid, y: (rect.maxY / grid).rounded(.up) * grid)
            let cut = snapped(
                CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y).intersection(screen))
            return cut.isEmpty ? .null : cut
        }

        let needed = CGRect(x: car.x - reach / 2, y: car.y - reach / 2, width: reach, height: reach)
        guard needed.intersects(screen) else {
            return Placement(
                car: .null, carLayers: .car, beam: beam.map(beamView) ?? .null, dot: nil, glyph: pointer)
        }

        var covered = covered
        if !covered.contains(needed) {
            // Midway between the car and the pointer it is chasing, as far as the car allows.
            let slack = max((room - reach) / 2 - 1, 0)
            let lead = pointer ?? car
            let center = CGPoint(
                x: car.x + min(max((lead.x - car.x) / 2, -slack), slack),
                y: car.y + min(max((lead.y - car.y) / 2, -slack), slack))
            covered = snapped(CGRect(x: center.x - room / 2, y: center.y - room / 2, width: room, height: room))
        }
        let beamFits = beam.map(covered.contains) ?? true
        let dot = pointer.flatMap { isDot && covered.insetBy(dx: 6, dy: 6).contains($0) ? $0 : nil }
        return Placement(
            car: covered, carLayers: beamFits ? .all : .car,
            beam: beamFits ? .null : beam.map(beamView) ?? .null,
            dot: dot, glyph: dot == nil ? pointer : nil)
    }
}

/// Notices a frame callback that stays slow, which is how a runaway loop would show.
public struct SlowFrameWatch {
    /// A frame is slow past this many seconds.
    public static let limit = 0.010
    /// This many slow frames in a row are worth a warning.
    public static let run = 30

    private var slow = 0
    private var reported = false

    public init() {}

    /// Takes one frame's duration in seconds. True once, on the frame that completes the first
    /// run of slow frames.
    public mutating func note(_ seconds: Double) -> Bool {
        slow = seconds > Self.limit ? slow + 1 : 0
        guard slow >= Self.run, !reported else { return false }
        reported = true
        return true
    }
}
