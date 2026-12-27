import CoreGraphics
import Foundation

/// Drives the car after the pointer.
public final class Follower {
    public var lengthPoints: Double

    /// The leash length as a share of the car's length.
    private let leashShare = 0.3
    /// Pointer travel, in points, that the leash ignores, so a resting hand does not steer.
    private let wiggleRoom = 4.0
    private let maxTurnRate = 9.0
    private let settleDelay = 0.4
    /// The two 3/4-front headings a parked car may take.
    private let parkedHeadings = [-0.8, -2.35]

    private var pose = CarPose(position: .zero, heading: -2.35)
    /// The trailing end of the leash.
    private var leash = CGPoint.zero
    /// The leading end of the leash: the pointer, less its wiggles.
    private var anchor = CGPoint.zero
    private var leashHeading = -2.35
    private var restPoint = CGPoint.zero
    private var stillTime = 0.0
    private var faded = false
    private var forwardSpeed = 0.0
    private var lastTarget = CGPoint.zero
    private var lastRadius = 0.0
    private var started = false
    /// True until the first step after a jump.
    private var justJumped = false

    public init(lengthPoints: Double) {
        self.lengthPoints = lengthPoints
    }

    /// Puts the car at rest just behind `p`, keeping its heading.
    public func jump(to p: CGPoint) {
        let heading = pose.heading
        pose = CarPose(position: .zero, heading: heading)
        pose.position = behind(p, heading: heading)
        leash = point(p, back: leashShare * lengthPoints, heading: heading)
        anchor = p
        leashHeading = heading
        restPoint = p
        stillTime = 0
        faded = false
        forwardSpeed = 0
        lastTarget = pose.position
        started = true
        justJumped = true
    }

    public func step(dt: Double, _ m: MouseSample) -> CarPose {
        if !started { jump(to: m.p) }
        guard dt > 0, dt.isFinite else { return pose }

        if m.typed { faded = true }
        if distance(m.p, restPoint) > 0.5 {
            restPoint = m.p
            stillTime = 0
            faded = false
        } else {
            stillTime += dt
        }
        let parked = stillTime >= settleDelay

        let oldHeading = pose.heading
        pose.heading = parked ? settledHeading(dt: dt, pointer: m.p) : steeredHeading(dt: dt, pointer: m.p)

        pose.scale = ease(pose.scale, to: m.menuOpen ? 0.62 : 1, k: 12, dt: dt)
        pose.opacity = ease(pose.opacity, to: faded ? 0.25 : 1, k: 12, dt: dt)

        let old = pose.position
        move(dt: dt, m, parked: parked)
        measure(dt: dt, from: old, heading: oldHeading)
        return pose
    }

    /// Drags the leash and turns the car toward the way it points.
    private func steeredHeading(dt: Double, pointer: CGPoint) -> Double {
        let slip = distance(pointer, anchor)
        if slip > wiggleRoom {
            anchor = point(pointer, back: wiggleRoom, heading: atan2(pointer.y - anchor.y, pointer.x - anchor.x))
        }
        let leashLength = leashShare * lengthPoints
        if distance(anchor, leash) >= leashLength {
            leashHeading = atan2(anchor.y - leash.y, anchor.x - leash.x)
            leash = point(anchor, back: leashLength, heading: leashHeading)
        }
        return turned(pose.heading, by: remainder(leashHeading - pose.heading, 2 * .pi), dt: dt)
    }

    /// Turns toward the nearer parked heading and lines the leash up behind the car.
    private func settledHeading(dt: Double, pointer: CGPoint) -> Double {
        let turns = parkedHeadings.map { remainder($0 - pose.heading, 2 * .pi) }
        let turn = turns.min { abs($0) < abs($1) } ?? 0
        let heading = turned(pose.heading, by: turn * blend(k: 11, dt: dt), dt: dt)
        anchor = pointer
        leashHeading = heading
        leash = point(pointer, back: leashShare * lengthPoints, heading: heading)
        return heading
    }

    private func turned(_ heading: Double, by turn: Double, dt: Double) -> Double {
        let limit = maxTurnRate * dt
        return remainder(heading + min(max(turn, -limit), limit), 2 * .pi)
    }

    /// Eases the car toward its place behind the pointer.
    private func move(dt: Double, _ m: MouseSample, parked: Bool) {
        let radius = 0.5 * lengthPoints * pose.scale
        let room = m.screen.insetBy(dx: radius, dy: radius)
        var target = behind(m.p, heading: pose.heading)
        // While the car crosses to another screen it is not clamped, so it cannot jump.
        // Once the pointer rests, it drives fully onto that screen.
        if parked || justJumped { target = clamp(target, to: room) }

        let wasInside = justJumped
            || clamp(pose.position, to: m.screen.insetBy(dx: lastRadius, dy: lastRadius)) == pose.position

        if justJumped {
            pose.position = clamp(pose.position, to: room)
            lastTarget = target
        }

        // Exact easing toward a target that moved in a straight line during the frame,
        // so the result does not depend on the frame rate.
        let k = m.left || m.right || m.other ? 22.0 : 11.0
        let keep = exp(-k * dt)
        let trail = (1 - keep) / (k * dt)
        var next = CGPoint(
            x: target.x + (pose.position.x - lastTarget.x) * keep - (target.x - lastTarget.x) * trail,
            y: target.y + (pose.position.y - lastTarget.y) * keep - (target.y - lastTarget.y) * trail
        )
        if wasInside { next = clamp(next, to: room) }

        pose.position = next
        lastTarget = target
        lastRadius = radius
        justJumped = false
    }

    /// Works out speed, acceleration and turn rate from how the car actually moved.
    private func measure(dt: Double, from old: CGPoint, heading oldHeading: Double) {
        let vx = (pose.position.x - old.x) / dt
        let vy = (pose.position.y - old.y) / dt
        let forward = ease(forwardSpeed, to: vx * cos(pose.heading) + vy * sin(pose.heading), k: 20, dt: dt)
        pose.accel = (forward - forwardSpeed) / dt
        forwardSpeed = forward
        pose.speed = ease(pose.speed, to: hypot(vx, vy), k: 20, dt: dt)
        pose.turnRate = ease(pose.turnRate, to: remainder(pose.heading - oldHeading, 2 * .pi) / dt, k: 20, dt: dt)
    }

    /// The car center that puts its nose on `p` at the current scale.
    private func behind(_ p: CGPoint, heading: Double) -> CGPoint {
        point(p, back: 0.5 * lengthPoints * pose.scale, heading: heading)
    }

    private func point(_ p: CGPoint, back length: Double, heading: Double) -> CGPoint {
        CGPoint(x: p.x - length * cos(heading), y: p.y - length * sin(heading))
    }

    private func clamp(_ p: CGPoint, to rect: CGRect) -> CGPoint {
        // A screen smaller than the car insets to nothing; there is no room to clamp to.
        guard !rect.isNull else { return p }
        return CGPoint(x: min(max(p.x, rect.minX), rect.maxX), y: min(max(p.y, rect.minY), rect.maxY))
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func blend(k: Double, dt: Double) -> Double {
        1 - exp(-k * dt)
    }

    private func ease(_ value: Double, to target: Double, k: Double, dt: Double) -> Double {
        value + (target - value) * blend(k: k, dt: dt)
    }
}
