import Foundation

// Tuning. Angles in radians, lengths in meters, accelerations in m/s².
/// Static pitch or roll travel of a car at `referenceRideHeight` with no stiffness. Chosen so a
/// lifted soft car under hard braking peaks, bounce included, at about 0.12 rad.
private let baseAngleLimit = 0.13
/// Static heave travel of the same car.
private let baseHeaveLimit = 0.04
private let referenceRideHeight = 0.45
/// How much of the travel full stiffness takes away.
private let stiffnessTravelCut = 0.7
/// The acceleration, forward or sideways, that uses all of the travel.
private let fullTravelAccel = 8.0
/// Natural frequency in Hz, from stiffness 0 to 1.
private let frequencyRange = 2.2...4.0
/// Damping ratio, from damping 0 to 1.
private let dampingRatioRange = 0.25...0.9
private let steerLimit = 0.6
/// Below this many m/s the steer angle stops growing as the car slows.
private let minSteerSpeed = 0.5
private let maxSubstep = 1.0 / 240
/// The springs have long settled after this, so a longer frame needs no more work.
private let maxSpringStep = 2.0

/// How the body and front wheels sit in one frame.
public struct BodyMotion: Equatable, Sendable {
    /// Radians, positive = nose down.
    public var pitch: Double
    /// Radians, positive = leaning to the car's right.
    public var roll: Double
    /// Meters, positive = body up.
    public var heave: Double
    /// Front wheel angle in radians, counter-clockwise positive.
    public var steer: Double
    /// Accumulated wheel rotation in radians.
    public var wheelSpin: Double

    public init(
        pitch: Double = 0, roll: Double = 0, heave: Double = 0, steer: Double = 0,
        wheelSpin: Double = 0
    ) {
        self.pitch = pitch
        self.roll = roll
        self.heave = heave
        self.steer = steer
        self.wheelSpin = wheelSpin
    }
}

/// Turns a car's movement into body lean on damped springs, front wheel steering and wheel spin.
public final class Suspension {
    private struct Spring {
        var value = 0.0
        var velocity = 0.0

        /// Semi-implicit Euler; `dt` must be small against 1 / `omega`.
        mutating func step(dt: Double, target: Double, omega: Double, zeta: Double) {
            velocity += dt * (omega * omega * (target - value) - 2 * zeta * omega * velocity)
            value += dt * velocity
        }
    }

    private let spec: CarSpec
    private var pitch = Spring()
    private var roll = Spring()
    private var heave = Spring()
    private var motion = BodyMotion()

    public init(spec: CarSpec) {
        self.spec = spec
    }

    public func step(
        dt: Double, pose: CarPose, metersPerPoint: Double, reduceMotion: Bool
    ) -> BodyMotion {
        guard dt > 0, dt.isFinite else { return motion }

        let speed = pose.speed * metersPerPoint
        let forward = pose.accel * metersPerPoint
        let lateral = speed * pose.turnRate

        let travel = spec.rideHeight / referenceRideHeight
            * (1 - stiffnessTravelCut * spec.stiffness)
            * (reduceMotion ? 0.5 : 1)
        func share(_ accel: Double) -> Double { min(max(accel / fullTravelAccel, -1), 1) }
        let pitchTarget = -share(forward) * baseAngleLimit * travel
        let rollTarget = share(lateral) * baseAngleLimit * travel
        // Any load, in any direction, presses the body down.
        let heaveTarget = -share(hypot(forward, lateral)) * baseHeaveLimit * travel

        func interpolate(_ range: ClosedRange<Double>, _ t: Double) -> Double {
            range.lowerBound + (range.upperBound - range.lowerBound) * t
        }
        let omega = 2 * .pi * interpolate(frequencyRange, spec.stiffness)
        let zeta = reduceMotion ? 1 : interpolate(dampingRatioRange, spec.damping)

        let springTime = min(dt, maxSpringStep)
        let substeps = Int((springTime / maxSubstep).rounded(.up))
        let h = springTime / Double(substeps)
        for _ in 0..<substeps {
            pitch.step(dt: h, target: pitchTarget, omega: omega, zeta: zeta)
            roll.step(dt: h, target: rollTarget, omega: omega, zeta: zeta)
            heave.step(dt: h, target: heaveTarget, omega: omega, zeta: zeta)
        }

        let steer = pose.turnRate * spec.wheelbase / max(speed, minSteerSpeed)
        motion = BodyMotion(
            pitch: pitch.value,
            roll: roll.value,
            heave: heave.value,
            steer: min(max(steer, -steerLimit), steerLimit),
            wheelSpin: motion.wheelSpin + speed * dt / (spec.wheelDiameter / 2)
        )
        return motion
    }
}
