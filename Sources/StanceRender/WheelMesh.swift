import StanceCore
import simd

/// How one rim style is cut up: `spokes(wedge)` and `hub(wedge)` say whether a wedge of the
/// outer or inner ring of the rim face is metal (true) or a dark gap.
private struct RimPattern {
    var wedges: Int
    /// How far the face sits inside the tire, as a share of the tire's width.
    var recess: Float
    /// Where the inner ring ends, as a share of the rim's radius.
    var hubShare: Float
    var spokes: (Int) -> Bool
    var hub: (Int) -> Bool
}

private func pattern(_ style: CarSpec.RimStyle) -> RimPattern {
    switch style {
    case .fiveSpoke:
        RimPattern(wedges: 20, recess: 0.16, hubShare: 0.3, spokes: { $0 % 4 < 2 }, hub: { _ in true })
    case .sixSpoke:
        RimPattern(wedges: 24, recess: 0.16, hubShare: 0.3, spokes: { $0 % 4 < 2 }, hub: { _ in true })
    case .mesh:
        RimPattern(wedges: 24, recess: 0.12, hubShare: 0.25, spokes: { $0 % 2 == 0 }, hub: { _ in true })
    case .steelie:
        // A plain disc with a ring of small holes.
        RimPattern(wedges: 18, recess: 0.1, hubShare: 0.55, spokes: { $0 % 3 != 0 }, hub: { _ in true })
    case .dish:
        // A deep polished dish; dark bolts on the hub show it turning.
        RimPattern(wedges: 16, recess: 0.34, hubShare: 0.34, spokes: { _ in true }, hub: { $0 % 4 != 0 })
    }
}

/// A wheel in meters, centered on its axle along x, with its outer face toward +x.
func wheelMesh(_ spec: CarSpec) -> [Vertex] {
    let style = pattern(spec.rimStyle)
    let radius = Float(spec.wheelDiameter / 2)
    let half = Float(spec.tireWidth / 2)
    // A toy's rim is large in its tire.
    let rim = radius * 0.68
    let shoulder = radius * 0.9
    let face = half - Float(spec.tireWidth) * style.recess
    var vertices: [Vertex] = []

    /// A point at `x` along the axle, `r` from it, at `step` wedges around.
    func point(_ x: Float, _ r: Float, _ step: Int) -> SIMD3<Float> {
        let angle = 2 * Float.pi * Float(step) / Float(style.wedges)
        return [x, r * cos(angle), r * sin(angle)]
    }
    func triangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ tint: Tint) {
        let cross = simd_cross(b - a, c - a)
        guard simd_length(cross) > 0 else { return }
        let normal = simd_normalize(cross)
        vertices += [a, b, c].map { Vertex($0, normal: normal, tint: tint) }
    }
    /// A band from one ring to the next. It faces away from the axle when the second ring is
    /// toward -x, and toward +x when the second ring is the wider one.
    func band(_ x0: Float, _ r0: Float, _ x1: Float, _ r1: Float, _ step: Int, _ tint: Tint) {
        let (a, b) = (point(x0, r0, step), point(x0, r0, step + 1))
        let (c, d) = (point(x1, r1, step), point(x1, r1, step + 1))
        triangle(a, d, b, tint)
        triangle(a, c, d, tint)
    }

    for step in 0..<style.wedges {
        // The tread and its two shoulders.
        band(half * 0.6, radius, -half * 0.6, radius, step, .tire)
        band(half, shoulder, half * 0.6, radius, step, .tire)
        band(-half * 0.6, radius, -half, shoulder, step, .tire)
        // The outer sidewall, the rim's lip, and the face in two rings.
        band(half, rim, half, shoulder, step, .tire)
        band(face, rim * 0.9, half, rim, step, .rim)
        band(face, rim * style.hubShare, face, rim * 0.9, step, style.spokes(step) ? .rim : .rimGap)
        triangle(
            point(face, 0, 0), point(face, rim * style.hubShare, step),
            point(face, rim * style.hubShare, step + 1), style.hub(step) ? .rim : .rimGap)
        // The inner side, which only shows under the car.
        triangle(point(-half, 0, 0), point(-half, shoulder, step + 1), point(-half, shoulder, step), .tire)
    }
    smoothNormals(&vertices)
    return vertices
}
