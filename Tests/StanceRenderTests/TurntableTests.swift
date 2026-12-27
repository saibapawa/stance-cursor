import CoreGraphics
import Foundation
import StanceCore
import Testing
import simd
@testable import StanceRender

struct TurntableTests {
    /// However far it is turned, the middle of the car's footprint stays on one spot.
    @Test func theCarTurnsAboutItsMiddle() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let car = try FixtureCar.make(in: folder)
        let bounds = car.body.bounds
        let length = 138.0
        let middle = CGPoint(x: 250, y: 200)
        var uniforms = Uniforms()
        for angle in stride(from: 0.0, to: 7, by: 0.7) {
            let scene = FrameScene(
                car: car, paint: car.spec.paints[0],
                pose: .turntable(middle: middle, angle: angle, length: length),
                motion: BodyMotion(), reaction: ReactionState(),
                pointsPerMeter: length / Double(bounds.max.y - bounds.min.y))
            let rig = Rig(scene, origin: middle, reduceMotion: false, into: &uniforms)
            let at = rig.base.point([0, (bounds.min.y + bounds.max.y) / 2, 0])
            #expect(simd_length(at) < 0.01, "at \(angle) the middle is \(at) off")
            // The nose points the way the angle says, seen from above.
            let nose = rig.base.point([0, bounds.max.y, 0]) - at
            #expect(abs(atan2(Double(nose.y / sin(cameraTilt)), Double(nose.x))
                - atan2(sin(angle), cos(angle))) < 0.001)
        }
    }
}
