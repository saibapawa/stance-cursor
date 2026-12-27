import Foundation
import Testing
@testable import StanceCore

private let length = 46.0
private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let frame = 1.0 / 60

private func sample(_ p: CGPoint, screen: CGRect = screen, held: Bool = false,
                    menuOpen: Bool = false, typed: Bool = false) -> MouseSample {
    MouseSample(p: p, left: held, typed: typed, menuOpen: menuOpen, screen: screen)
}

/// Steps the follower for `seconds`, taking the pointer from `path` (time in seconds).
@discardableResult
private func run(_ follower: Follower, seconds: Double, dt: Double = frame,
                 _ path: (Double) -> MouseSample) -> [CarPose] {
    (1...Int((seconds / dt).rounded())).map { follower.step(dt: dt, path(Double($0) * dt)) }
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

private func angle(_ a: Double, _ b: Double) -> Double { abs(remainder(a - b, 2 * .pi)) }

/// A follower that has been driving east for one second and is now at x = 600, y = 400.
private func drivingEast() -> Follower {
    let follower = Follower(lengthPoints: length)
    follower.jump(to: CGPoint(x: 200, y: 400))
    run(follower, seconds: 1) { sample(CGPoint(x: 200 + 400 * $0, y: 400)) }
    return follower
}

@Test func catchesUpBehindPointer() throws {
    let follower = Follower(lengthPoints: length)
    follower.jump(to: CGPoint(x: 200, y: 200))
    let p = CGPoint(x: 700, y: 500)
    let pose = try #require(run(follower, seconds: 2) { _ in sample(p) }.last)
    let nose = CGPoint(x: p.x - 0.5 * length * cos(pose.heading),
                       y: p.y - 0.5 * length * sin(pose.heading))
    #expect(distance(pose.position, nose) < 1)
}

@Test(arguments: [false, true])
func tinyWigglesDontTurn(justDriven: Bool) {
    let follower = justDriven ? drivingEast() : Follower(lengthPoints: length)
    let p = CGPoint(x: 600, y: 400)
    if !justDriven { follower.jump(to: p) }
    let start = follower.step(dt: frame, sample(p)).heading
    // Sideways to the parked heading first, the hardest case for a resting car.
    let offsets: [(Double, Double)] = [(2, -2), (-2, 2), (2, 2), (-2, -2), (0, 2), (0, -2)]
    var i = 0
    let poses = run(follower, seconds: 1) { _ in
        let (dx, dy) = offsets[i % offsets.count]
        i += 1
        return sample(CGPoint(x: p.x + dx, y: p.y + dy))
    }
    let worst = poses.map { angle($0.heading, start) }.max()!
    #expect(worst < 0.05)
}

@Test func turnRateCapped() {
    let follower = drivingEast()
    var last = follower.step(dt: frame, sample(CGPoint(x: 600, y: 400))).heading
    #expect(angle(last, 0) < 0.01)
    var fastest = 0.0
    for pose in run(follower, seconds: 0.5, { sample(CGPoint(x: 600 - 600 * $0, y: 400)) }) {
        fastest = max(fastest, angle(pose.heading, last) / frame)
        #expect(pose.turnRate.magnitude <= 9 + 1e-9)
        last = pose.heading
    }
    #expect(fastest <= 9 + 1e-9)
    #expect(fastest > 8.9)
    #expect(angle(last, .pi) < 0.05)
}

@Test(arguments: [(CGPoint(x: 900, y: 400), -0.8), (CGPoint(x: 300, y: 400), -2.35)])
func settlesThreeQuarterFront(target: CGPoint, expected: Double) throws {
    let follower = Follower(lengthPoints: length)
    follower.jump(to: CGPoint(x: 600, y: 400))
    run(follower, seconds: 0.5) { sample(CGPoint(x: 600 + (target.x - 600) * $0 * 2, y: 400)) }
    let pose = try #require(run(follower, seconds: 1) { _ in sample(target) }.last)
    #expect(angle(pose.heading, expected) < 0.05)
}

@Test func heldButtonCatchesUpFaster() {
    func gap(held: Bool) -> Double {
        let follower = drivingEast()
        let p = CGPoint(x: 900, y: 400)
        return distance(run(follower, seconds: 0.1) { _ in sample(p, held: held) }.last!.position, p)
    }
    #expect(gap(held: true) < gap(held: false) - 20)
}

@Test func frameRateIndependent() {
    func end(dt: Double) -> CGPoint {
        let follower = Follower(lengthPoints: length)
        follower.jump(to: CGPoint(x: 200, y: 400))
        return run(follower, seconds: 1, dt: dt) {
            sample(CGPoint(x: 200 + 500 * $0, y: 400 + 100 * sin(2 * .pi * $0)))
        }.last!.position
    }
    #expect(distance(end(dt: 1.0 / 60), end(dt: 1.0 / 120)) < 1)
}

/// Review Focus 3.
@Test func staysOnScreenInCorner() {
    let follower = Follower(lengthPoints: length)
    follower.jump(to: .zero)
    var poses = run(follower, seconds: 1) { _ in sample(.zero) }
    poses += run(follower, seconds: 0.5) { sample(CGPoint(x: 600 * $0, y: 400 * $0)) }
    poses += run(follower, seconds: 1.5) { sample(CGPoint(x: max(300 - 900 * $0, 0), y: max(200 - 600 * $0, 0))) }
    for pose in poses {
        let radius = 0.5 * length * pose.scale
        #expect(screen.insetBy(dx: radius - 1e-9, dy: radius - 1e-9).contains(pose.position))
    }
}

/// Review Focus 2.
@Test(arguments: [10.0, 450, 890])
func crossesScreensSmoothly(y: Double) {
    let right = CGRect(x: 1440, y: 0, width: 2560, height: 1440)
    func at(_ x: Double) -> MouseSample {
        sample(CGPoint(x: x, y: y), screen: x < 1440 ? screen : right)
    }
    let follower = Follower(lengthPoints: length)
    follower.jump(to: CGPoint(x: 800, y: y))
    // Get up to speed first: the smoothed speed trails the car while it pulls away.
    var last = run(follower, seconds: 0.5) { at(800 + 800 * $0) }.last!
    var poses = run(follower, seconds: 0.5) { at(1200 + 800 * $0) }
    poses += run(follower, seconds: 1) { _ in at(1600) }
    for pose in poses {
        #expect(distance(pose.position, last.position) <= pose.speed * frame + 2)
        last = pose
    }
    #expect(last.position.x > 1440 + 0.5 * length - 1e-9)
}

@Test func speedAndAccelFollowTheCar() {
    let follower = drivingEast()
    let steady = follower.step(dt: frame, sample(CGPoint(x: 600 + 400 * frame, y: 400)))
    #expect(abs(steady.speed - 400) < 5)
    #expect(abs(steady.accel) < 50)
    let braking = run(follower, seconds: 0.1) { _ in sample(CGPoint(x: 600, y: 400)) }.last!
    #expect(braking.accel < -500)
}

@Test func menuShrinks() {
    let follower = drivingEast()
    let p = CGPoint(x: 600, y: 400)
    let open = run(follower, seconds: 1) { _ in sample(p, menuOpen: true) }
    #expect(open[0].scale < 1 && open[0].scale > 0.62)
    #expect(abs(open.last!.scale - 0.62) < 0.001)
    #expect(abs(run(follower, seconds: 1) { _ in sample(p) }.last!.scale - 1) < 0.001)
}

@Test func typingFades() {
    let follower = drivingEast()
    let p = CGPoint(x: 600, y: 400)
    _ = follower.step(dt: frame, sample(p, typed: true))
    // Stays faded after the keystroke, until the pointer moves.
    #expect(abs(run(follower, seconds: 1) { _ in sample(p) }.last!.opacity - 0.25) < 0.001)
    let moved = CGPoint(x: 601, y: 400)
    #expect(abs(run(follower, seconds: 1) { _ in sample(moved) }.last!.opacity - 1) < 0.001)
}

@Test func menuShrunkNoseStillAtDot() throws {
    let follower = drivingEast()
    let p = CGPoint(x: 700, y: 500)
    let pose = try #require(run(follower, seconds: 2) { _ in sample(p, menuOpen: true) }.last)
    let back = 0.5 * length * pose.scale
    let nose = CGPoint(x: p.x - back * cos(pose.heading), y: p.y - back * sin(pose.heading))
    #expect(abs(pose.scale - 0.62) < 0.001)
    #expect(distance(pose.position, nose) < 1)
}

@Test func degenerateScreenDoesNotProduceNaN() {
    let follower = Follower(lengthPoints: length)
    let poses = run(follower, seconds: 1) { sample(CGPoint(x: 100 * $0, y: 50), screen: .zero) }
    #expect(poses.allSatisfy { $0.position.x.isFinite && $0.position.y.isFinite })
}

@Test private func infiniteDtIgnored() {
    let follower = drivingEast()
    let p = CGPoint(x: 700, y: 400)
    let last = follower.step(dt: frame, sample(p))
    for dt in [Double.infinity, .nan] {
        #expect(follower.step(dt: dt, sample(p)) == last)
    }
    #expect(follower.step(dt: frame, sample(p)).position.x.isFinite)
}
