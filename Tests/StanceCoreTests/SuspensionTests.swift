import CoreGraphics
import Foundation
import Testing

@testable import StanceCore

private let metersPerPoint = 0.05
private let frame = 1.0 / 60

/// A car that differs from the others only in the settings the suspension reads.
private func car(
    rideHeight: Double = 0.40, stiffness: Double = 0.2, damping: Double = 0.3
) -> CarSpec {
    CarSpec(
        id: "test", name: "Test", category: "test",
        paints: [], wheelDiameter: 0.65, tireWidth: 0.22, rimStyle: .fiveSpoke,
        trackWidth: 1.5, wheelbase: 2.5, wheelPoke: 0, camberFront: 0, camberRear: 0,
        rideHeight: rideHeight, stiffness: stiffness, damping: damping, popups: false, hornPitch: 400
    )
}

private let lifted = car()
private let slammed = car(rideHeight: 0.06, stiffness: 0.9, damping: 0.7)

/// A pose given in car-scale units (m/s, m/s²), converted to screen points.
private func pose(speed: Double = 0, accel: Double = 0, turnRate: Double = 0) -> CarPose {
    CarPose(
        position: .zero, heading: 0, speed: speed / metersPerPoint,
        accel: accel / metersPerPoint, turnRate: turnRate
    )
}

/// Feeds the same pose for `seconds`, returning the motion of every frame.
@discardableResult
private func run(
    _ suspension: Suspension, _ input: CarPose, seconds: Double, reduceMotion: Bool = false
) -> [BodyMotion] {
    (0..<Int((seconds / frame).rounded())).map { _ in
        suspension.step(
            dt: frame, pose: input, metersPerPoint: metersPerPoint, reduceMotion: reduceMotion)
    }
}

private func peakPitch(_ motions: [BodyMotion]) -> Double {
    motions.map { abs($0.pitch) }.max() ?? 0
}

@Test func brakingDivesNose() {
    let motions = run(Suspension(spec: lifted), pose(speed: 10, accel: -8), seconds: 1)

    #expect(motions.last!.pitch > 0)
    #expect(motions.last!.heave < 0)
}

@Test func acceleratingSquats() {
    let motions = run(Suspension(spec: lifted), pose(speed: 10, accel: 8), seconds: 1)

    #expect(motions.last!.pitch < 0)
}

@Test func turnRollsOutward() {
    let left = run(Suspension(spec: lifted), pose(speed: 8, turnRate: 1), seconds: 1)
    let right = run(Suspension(spec: lifted), pose(speed: 8, turnRate: -1), seconds: 1)

    #expect(left.last!.roll > 0)
    #expect(right.last!.roll < 0)
}

@Test func liftedCarBouncesUnderHardBraking() {
    let motions = run(Suspension(spec: lifted), pose(speed: 10, accel: -20), seconds: 2)

    #expect((0.10...0.14).contains(peakPitch(motions)))
    #expect(peakPitch(motions) > motions.last!.pitch * 1.1)
}

@Test func slammedMovesLessThanLifted() {
    let input = pose(speed: 10, accel: -8)
    let low = run(Suspension(spec: slammed), input, seconds: 1)
    let high = run(Suspension(spec: lifted), input, seconds: 1)

    #expect(peakPitch(low) > 0)
    #expect(peakPitch(low) < 0.4 * peakPitch(high))
}

/// Includes the softest, least damped car the car files allow.
@Test(arguments: [lifted, slammed, car(rideHeight: 0.45, stiffness: 0, damping: 0)])
func settlesWhenStill(spec: CarSpec) {
    let suspension = Suspension(spec: spec)
    run(suspension, pose(speed: 10, accel: -8, turnRate: 1), seconds: 1)

    let settled = run(suspension, pose(), seconds: 1.5).last!

    #expect(abs(settled.pitch) < 0.001)
    #expect(abs(settled.roll) < 0.001)
    #expect(abs(settled.heave) < 0.001)
}

@Test func reduceMotionNoOvershoot() {
    let suspension = Suspension(spec: car(damping: 0))
    let input = pose(speed: 10, accel: -8)

    let braking = run(suspension, input, seconds: 2, reduceMotion: true)
    let released = run(suspension, pose(), seconds: 2, reduceMotion: true)

    let steady = braking.last!.pitch
    #expect(steady > 0)
    #expect(braking.allSatisfy { $0.pitch >= 0 && $0.pitch <= steady + 1e-9 })
    #expect(released.allSatisfy { $0.pitch >= 0 })
}

@Test func reduceMotionHalvesTravel() {
    let input = pose(speed: 10, accel: -8)
    let full = run(Suspension(spec: lifted), input, seconds: 3).last!
    let reduced = run(Suspension(spec: lifted), input, seconds: 3, reduceMotion: true).last!

    #expect(abs(reduced.pitch - full.pitch / 2) < 0.001)
}

@Test func wheelsSpinWithDistance() {
    let motions = run(Suspension(spec: lifted), pose(speed: 3), seconds: 2)

    let expected = 3.0 * 2 / (0.65 / 2)
    #expect(abs(motions.last!.wheelSpin - expected) < expected * 0.01)
}

@Test func steerFollowsTurnRate() {
    let motion = run(Suspension(spec: lifted), pose(speed: 10, turnRate: 1), seconds: frame).last!

    #expect(abs(motion.steer - 2.5 / 10) < 1e-9)
}

@Test func steerClamped() {
    let left = run(Suspension(spec: lifted), pose(speed: 0, turnRate: 20), seconds: frame).last!
    let right = run(Suspension(spec: lifted), pose(speed: 0, turnRate: -20), seconds: frame).last!

    #expect(left.steer == 0.6)
    #expect(right.steer == -0.6)
}

@Test func hugeTimeStepStaysBounded() {
    let motion = Suspension(spec: slammed).step(
        dt: 3600, pose: pose(speed: 10, accel: -100, turnRate: 3),
        metersPerPoint: metersPerPoint, reduceMotion: false)

    #expect(abs(motion.pitch) < 0.2)
    #expect(abs(motion.roll) < 0.2)
    #expect(abs(motion.heave) < 0.1)
}

@Test func nonPositiveTimeStepReturnsLastMotion() {
    let suspension = Suspension(spec: lifted)
    let input = pose(speed: 10, accel: -8)
    let last = run(suspension, input, seconds: 0.5).last!

    for dt in [0.0, -1.0] {
        let motion = suspension.step(
            dt: dt, pose: pose(), metersPerPoint: metersPerPoint, reduceMotion: false)
        #expect(motion == last)
    }
}

@Test private func infiniteDtIgnored() {
    let suspension = Suspension(spec: lifted)
    let last = run(suspension, pose(speed: 10, accel: -8), seconds: 0.5).last!

    for dt in [Double.infinity, .nan] {
        let motion = suspension.step(
            dt: dt, pose: pose(), metersPerPoint: metersPerPoint, reduceMotion: false)
        #expect(motion == last)
    }
}
