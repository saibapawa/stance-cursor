import CoreGraphics
import StanceCore
import simd

/// The camera looks down on the desk from this far above the horizon.
let cameraTilt = 35 * Float.pi / 180
/// How far a raised pop-up lamp turns about its hinge, lifting its front edge.
let popupAngle: Float = 0.9
/// How far a folded soft top turns back about its hinge, and how small it ends up.
let topFoldAngle: Float = 2.6
let topFoldScale: Float = 0.18

/// Which moving piece of the car a vertex belongs to.
enum Slot: Int, CaseIterable {
    case body, popupLeft, popupRight, wheelFrontLeft, wheelFrontRight, wheelRearLeft, wheelRearRight, softTop
}

/// Which color a vertex takes.
enum Tint: Int {
    case paint, accent, glass, trim, lightHead, lightTail, lightAmber, tire, rim, rimGap
}

typealias Matrix = simd_float4x4

/// What the car's shaders read each frame. Must match `Uniforms` in Shaders.swift.
struct Uniforms {
    var slots = (Matrix(1), Matrix(1), Matrix(1), Matrix(1), Matrix(1), Matrix(1), Matrix(1), Matrix(1))
    var palette = (
        SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(),
        SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var outline = SIMD4<Float>()
    var light = SIMD4<Float>()
    var view = SIMD4<Float>()

    subscript(slot: Slot) -> Matrix {
        get {
            withUnsafeBytes(of: slots) {
                $0.load(fromByteOffset: slot.rawValue * MemoryLayout<Matrix>.stride, as: Matrix.self)
            }
        }
        set {
            withUnsafeMutableBytes(of: &slots) {
                $0.storeBytes(
                    of: newValue, toByteOffset: slot.rawValue * MemoryLayout<Matrix>.stride, as: Matrix.self)
            }
        }
    }

    /// `glow` is how much of the color shows unshaded, 0...1.
    mutating func set(_ tint: Tint, _ color: SIMD3<Float>, glow: Float = 0) {
        withUnsafeMutableBytes(of: &palette) {
            $0.storeBytes(
                of: SIMD4(color, glow), toByteOffset: tint.rawValue * MemoryLayout<SIMD4<Float>>.stride,
                as: SIMD4<Float>.self)
        }
    }
}

extension Matrix {
    static func translation(_ t: SIMD3<Float>) -> Matrix {
        var m = Matrix(1)
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    static func scale(_ s: Float) -> Matrix {
        Matrix(diagonal: [s, s, s, 1])
    }

    /// A turn about one axis, counter-clockwise seen from that axis's tip.
    static func turn(x angle: Float) -> Matrix {
        let (s, c) = (sin(angle), cos(angle))
        return Matrix([1, 0, 0, 0], [0, c, s, 0], [0, -s, c, 0], [0, 0, 0, 1])
    }

    static func turn(y angle: Float) -> Matrix {
        let (s, c) = (sin(angle), cos(angle))
        return Matrix([c, 0, -s, 0], [0, 1, 0, 0], [s, 0, c, 0], [0, 0, 0, 1])
    }

    static func turn(z angle: Float) -> Matrix {
        let (s, c) = (sin(angle), cos(angle))
        return Matrix([c, s, 0, 0], [-s, c, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1])
    }

    /// A turn that leaves `pivot` where it is.
    func about(_ pivot: SIMD3<Float>) -> Matrix {
        .translation(pivot) * self * .translation(-pivot)
    }

    /// Ground space (x right, y away, z up) to view space (x right, y up, z toward the camera).
    static let camera: Matrix = {
        let (s, c) = (sin(cameraTilt), cos(cameraTilt))
        return Matrix([1, 0, 0, 0], [0, s, -c, 0], [0, c, s, 0], [0, 0, 0, 1])
    }()

    func point(_ p: SIMD3<Float>) -> SIMD2<Float> {
        let v = self * SIMD4(p, 1)
        return SIMD2(v.x, v.y)
    }
}

/// How an effect moves the car, worked out from how long the effect has run. Each one starts
/// and ends at rest, so nothing jumps when it stops.
struct EffectMotion {
    /// A turn of the whole car about its middle, in radians.
    var yaw: Float = 0
    var pitch: Float = 0
    var roll: Float = 0
    var heave: Float = 0
    /// Extra rotation of the rear wheels, in radians.
    var rearSpin: Float = 0

    init(_ reaction: ReactionState, reduceMotion: Bool) {
        let t = Float(reaction.effectTime)
        switch reaction.effect {
        case .none:
            break
        case .wheelspin:
            rearSpin = 34 * t
            if !reduceMotion { pitch = -0.02 * min(t / 0.1, 1) }
        case .spinOut:
            // One full turn, fast at first.
            let left = 1 - min(t / 0.9, 1)
            yaw = 2 * .pi * (1 - left * left * left)
            rearSpin = 34 * t
        case .rev:
            guard !reduceMotion else { break }
            let swell = sin(.pi * min(t / 0.8, 1))
            pitch = -0.05 * swell * (0.6 + 0.4 * sin(2 * .pi * 9 * t))
        case .rumble:
            guard !reduceMotion else { break }
            let swell = sin(.pi * min(t / 1.2, 1))
            roll = 0.035 * swell * sin(2 * .pi * 12 * t)
            heave = 0.012 * swell * sin(2 * .pi * 24 * t)
        }
    }
}

/// Where each piece of the car sits in a view.
struct Rig {
    /// Model meters to view points, for anything fixed to the ground under the car.
    var base: Matrix
    var body: Matrix
    /// The car's length on the ground, in points.
    var length: Float

    private static let wheels: [(Slot, left: Bool, front: Bool)] = [
        (.wheelFrontLeft, true, true), (.wheelFrontRight, false, true),
        (.wheelRearLeft, true, false), (.wheelRearRight, false, false),
    ]

    /// Fills `uniforms.slots` for a view whose middle shows the screen point `origin`.
    init(
        _ scene: FrameScene, origin: CGPoint, reduceMotion: Bool, into uniforms: inout Uniforms
    ) {
        let spec = scene.car.spec
        let bounds = scene.car.body.bounds
        let pose = scene.pose
        let scale = Float(scene.pointsPerMeter * pose.scale)
        length = (bounds.max.y - bounds.min.y) * scale
        let effect = EffectMotion(scene.reaction, reduceMotion: reduceMotion)

        // The foot of the nose is drawn half a length ahead of the pose, whichever way it heads.
        let ahead = Double(length) / 2
        let nose = SIMD3<Float>(
            Float(pose.position.x + ahead * cos(pose.heading) - origin.x),
            Float(pose.position.y + ahead * sin(pose.heading) - origin.y), 0)
        // The heading on the ground that looks like the pose's heading once the camera squashes it.
        let ground = atan2(sin(pose.heading), Double(sin(cameraTilt)) * cos(pose.heading))
        let middle = SIMD3<Float>(0, (bounds.min.y + bounds.max.y) / 2, 0)
        base = .translation(nose) * .camera * .turn(z: Float(ground) - .pi / 2) * .scale(scale)
            * .translation([0, -bounds.max.y, 0]) * Matrix.turn(z: effect.yaw).about(middle)

        let radius = Float(spec.wheelDiameter / 2)
        let lean = Matrix.turn(x: -(Float(scene.motion.pitch) + effect.pitch))
            * .turn(y: Float(scene.motion.roll) + effect.roll)
        body = base * .translation([0, 0, Float(scene.motion.heave) + effect.heave])
            * lean.about([0, 0, radius])
        uniforms[.body] = body

        let raise = Matrix.turn(x: popupAngle * Float(scene.reaction.popupOpen))
        for popup in scene.car.body.popups {
            uniforms[popup.side == .left ? .popupLeft : .popupRight] = body * raise.about(popup.hinge)
        }
        if let top = scene.car.body.softTop {
            // It swings up and back over its hinge while shrinking into a bundle on the deck.
            let fold = Float(scene.reaction.topFold)
            let fall = Matrix.turn(x: topFoldAngle * fold) * .scale(1 - (1 - topFoldScale) * fold)
            uniforms[.softTop] = body * fall.about(top.hinge)
        }

        let halfTrack = Float(spec.trackWidth / 2 + spec.wheelPoke)
        let halfBase = Float(spec.wheelbase / 2)
        let halfWidth = Float(spec.tireWidth / 2)
        let spin = Float(scene.motion.wheelSpin.remainder(dividingBy: 2 * .pi))
        for (slot, left, front) in Self.wheels {
            // Negative camber leans the top of the wheel toward the car.
            let camber = Float(front ? spec.camberFront : spec.camberRear) * .pi / 180 * (left ? -1 : 1)
            let rolled = spin + (front ? 0 : effect.rearSpin)
            let center = SIMD3<Float>(
                left ? -halfTrack : halfTrack, front ? halfBase : -halfBase,
                radius * cos(camber) + halfWidth * abs(sin(camber)))
            // The wheel is modeled with its outer face toward +x, so a left wheel is turned around.
            uniforms[slot] = base * .translation(center)
                * .turn(z: front ? Float(scene.motion.steer) : 0) * .turn(y: camber)
                * .turn(z: left ? .pi : 0) * .turn(x: left ? rolled : -rolled)
        }
    }
}
