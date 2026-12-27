import CoreGraphics
import StanceCore
import simd

/// Headlight white and indicator amber.
let lightWhite = SIMD3<Float>(0xFF, 0xF6, 0xD8) / 255
let lightAmber = SIMD3<Float>(0xFF, 0xA3, 0x1A) / 255

/// A soft round blob. Must match `Sprite` in Shaders.swift.
struct Sprite {
    /// The center, then half the size, in view points.
    var frame: SIMD4<Float>
    /// The color, and the alpha at the center.
    var color: SIMD4<Float>
    /// x: how much it hides what is under it, 0...1. y: 1 for the pointer's dot, whose x is
    /// then where its dark rim starts, as a share of its radius.
    var shape: SIMD4<Float>

    init(at center: SIMD2<Float>, radius: Float, color: SIMD3<Float>, alpha: Float, cover: Float) {
        frame = SIMD4(center.x, center.y, radius, radius)
        self.color = SIMD4(color, alpha)
        shape = SIMD4(cover, 0, 0, 0)
    }

    /// The dot that marks the click point: white with a dark rim one point wide.
    static func dot(at center: SIMD2<Float>) -> Sprite {
        let radius: Float = 4.5
        var sprite = Sprite(at: center, radius: radius, color: [1, 1, 1], alpha: 1, cover: 1 - 1 / radius)
        sprite.shape.y = 1
        return sprite
    }
}

/// Light on the ground. Must match `BeamUniforms` in Shaders.swift.
struct BeamUniforms {
    /// xy: the lamps, z: their radius, w: the spot's radius.
    var from: SIMD4<Float>
    /// xy: the target, z: how much the camera squashes the ground in y, w: brightness.
    var to: SIMD4<Float>
    var color = SIMD4<Float>()
    /// xy: half the view's size in points.
    var view = SIMD4<Float>()
}

/// The shape of the light a flash throws: a cone from the lamps that ends in a spot on the target.
struct Beam {
    /// The middle of the head lamps and the target, in view points.
    var lamps: SIMD2<Float>
    var target: SIMD2<Float>
    var lampRadius: Float
    var spotRadius: Float

    /// Nil when no flash is lit.
    init?(_ scene: FrameScene, mesh: CarMesh, rig: Rig, uniforms: Uniforms, origin: CGPoint) {
        guard let aim = scene.reaction.beamTarget,
              scene.reaction.headlight > 0 || scene.reaction.amber > 0, !mesh.headLamps.isEmpty
        else { return nil }
        lamps = mesh.headLamps.reduce(SIMD2<Float>()) { $0 + uniforms[$1.slot].point($1.position) }
            / Float(mesh.headLamps.count)
        target = SIMD2(Float(aim.x - origin.x), Float(aim.y - origin.y))
        lampRadius = 0.12 * rig.length
        spotRadius = 0.3 * rig.length
    }

    /// The box that holds all of the light, in view points.
    var bounds: CGRect {
        // The soft edge fades out a way past the shape.
        let reach = Double(spotRadius) * 1.6
        let low = simd_min(lamps, target), high = simd_max(lamps, target)
        return CGRect(
            x: Double(low.x) - reach, y: Double(low.y) - reach,
            width: Double(high.x - low.x) + 2 * reach, height: Double(high.y - low.y) + 2 * reach)
    }

    func uniforms(color: SIMD3<Float>, brightness: Double, viewSize: CGSize) -> BeamUniforms {
        BeamUniforms(
            from: SIMD4(lamps.x, lamps.y, lampRadius, spotRadius),
            to: SIMD4(target.x, target.y, sin(cameraTilt), Float(brightness)),
            color: SIMD4(color, 1),
            view: SIMD4(Float(viewSize.width / 2), Float(viewSize.height / 2), 0, 0))
    }
}

/// Adds the glows around the car's lit lamps to `sprites`, and returns how many it added.
func glows(
    _ scene: FrameScene, mesh: CarMesh, rig: Rig, uniforms: Uniforms,
    into sprites: UnsafeMutableBufferPointer<Sprite>
) -> Int {
    var count = 0
    func add(_ at: SIMD2<Float>, _ color: SIMD3<Float>, _ level: Double) {
        guard level > 0.01, count < sprites.count else { return }
        let level = Float(level)
        sprites[count] = Sprite(
            at: at, radius: rig.length * (0.12 + 0.1 * level), color: color, alpha: 0.85 * level, cover: 0.6)
        count += 1
    }
    for lamp in mesh.headLamps {
        let at = uniforms[lamp.slot].point(lamp.position)
        add(at, lightWhite, scene.reaction.headlight)
        add(at, lightAmber, scene.reaction.amber)
    }
    if scene.reaction.hazardLit {
        for corner in mesh.corners { add(rig.body.point(corner), lightAmber, 1) }
    }
    return count
}
