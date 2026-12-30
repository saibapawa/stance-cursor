import Metal
import StanceCore
import simd

/// One corner of a triangle, as the shaders read it.
struct Vertex {
    /// w: the `Slot` that moves it.
    var position: SIMD4<Float>
    /// The face's own direction, for flat shading. w: the `Tint` that colors it.
    var normal: SIMD4<Float>
    /// The direction averaged over the faces that meet here, for pushing the outline hull out.
    var smooth: SIMD4<Float>

    init(_ position: SIMD3<Float>, normal: SIMD3<Float>, tint: Tint, slot: Slot = .body) {
        self.position = SIMD4(position, Float(slot.rawValue))
        self.normal = SIMD4(normal, Float(tint.rawValue))
        smooth = SIMD4(normal, 0)
    }
}

/// A lamp, as a point that can glow.
struct Lamp {
    var position: SIMD3<Float>
    var slot: Slot
}

/// A car's triangles and the points its lights and smoke come from, built once per car.
struct CarMesh {
    var vertices: [Vertex]
    var headLamps: [Lamp]
    /// Front left, front right, rear left, rear right: where the hazards glow.
    var corners: [SIMD3<Float>]
    /// Where the rear tires touch the ground.
    var rearContacts: [SIMD3<Float>]
    var exhaust: SIMD3<Float>

    init(_ car: Car) {
        let body = car.body
        var bodyVertices: [Vertex] = []
        for part in body.parts {
            bodyVertices += zip(part.positions, part.normals).map {
                Vertex($0, normal: $1, tint: part.role.tint)
            }
        }
        smoothNormals(&bodyVertices)
        vertices = bodyVertices
        headLamps = Self.lamps(in: body.parts.filter { $0.role == .lightHead }, slot: .body, width: body.bounds)

        for side in Side.allCases {
            let slot = side == .left ? Slot.popupLeft : .popupRight
            let parts = body.popups.filter { $0.side == side }.map(\.part)
            var popup: [Vertex] = []
            for part in parts {
                popup += zip(part.positions, part.normals).map {
                    Vertex($0, normal: $1, tint: part.role.tint, slot: slot)
                }
            }
            smoothNormals(&popup)
            vertices += popup
            headLamps += Self.lamps(in: parts.filter { $0.role == .lightHead }, slot: slot, width: body.bounds)
        }

        if let top = body.softTop {
            var fabric: [Vertex] = []
            for part in top.parts {
                fabric += zip(part.positions, part.normals).map {
                    Vertex($0, normal: $1, tint: part.role.tint, slot: .softTop)
                }
            }
            smoothNormals(&fabric)
            vertices += fabric
        }

        let wheel = wheelMesh(car.spec)
        for slot in [Slot.wheelFrontLeft, .wheelFrontRight, .wheelRearLeft, .wheelRearRight] {
            vertices += wheel.map {
                var vertex = $0
                vertex.position.w = Float(slot.rawValue)
                return vertex
            }
        }

        let (low, high) = body.bounds
        let size = high - low
        let x = size.x * 0.46
        let z = low.z + size.z * 0.45
        let inset = size.y * 0.04
        let centerX = (low.x + high.x) / 2
        corners = [
            [centerX - x, high.y - inset, z], [centerX + x, high.y - inset, z],
            [centerX - x, low.y + inset, z], [centerX + x, low.y + inset, z],
        ]
        let halfTrack = Float(car.spec.trackWidth / 2 + car.spec.wheelPoke)
        let rear = -Float(car.spec.wheelbase / 2 + car.spec.wheelDiameter * 0.3)
        rearContacts = [[-halfTrack, rear, 0], [halfTrack, rear, 0]]
        exhaust = [centerX + size.x * 0.25, low.y, low.z + size.z * 0.2]
    }

    /// One lamp per group of faces: left of the middle, on it, and right of it.
    private static func lamps(
        in parts: [BodyPart], slot: Slot, width bounds: (min: SIMD3<Float>, max: SIMD3<Float>)
    ) -> [Lamp] {
        let middle = (bounds.min.x + bounds.max.x) / 2
        let band = (bounds.max.x - bounds.min.x) * 0.08
        // Area-weighted centers.
        var sums = [SIMD4<Float>](repeating: .zero, count: 3)
        for part in parts {
            for first in stride(from: 0, to: part.positions.count - 2, by: 3) {
                let (a, b, c) = (part.positions[first], part.positions[first + 1], part.positions[first + 2])
                let center = (a + b + c) / 3
                let area = simd_length(simd_cross(b - a, c - a))
                let group = center.x < middle - band ? 0 : center.x > middle + band ? 2 : 1
                sums[group] += SIMD4(center * area, area)
            }
        }
        return sums.filter { $0.w > 0 }.map { Lamp(position: SIMD3($0.x, $0.y, $0.z) / $0.w, slot: slot) }
    }
}

/// Gives every vertex the average of the distinct face directions that meet at its position.
func smoothNormals(_ vertices: inout [Vertex]) {
    func key(_ p: SIMD4<Float>) -> SIMD3<Int32> {
        SIMD3(Int32((p.x * 2000).rounded()), Int32((p.y * 2000).rounded()), Int32((p.z * 2000).rounded()))
    }
    var meeting: [SIMD3<Int32>: [SIMD3<Float>]] = [:]
    for vertex in vertices {
        let normal = SIMD3(vertex.normal.x, vertex.normal.y, vertex.normal.z)
        // A flat face split into triangles counts once.
        if !meeting[key(vertex.position), default: []].contains(where: { simd_dot($0, normal) > 0.999 }) {
            meeting[key(vertex.position), default: []].append(normal)
        }
    }
    for index in vertices.indices {
        let sum = meeting[key(vertices[index].position)]!.reduce(SIMD3<Float>(), +)
        if simd_length(sum) > 0.001 {
            vertices[index].smooth = SIMD4(simd_normalize(sum), 0)
        }
    }
}

private extension PartRole {
    var tint: Tint {
        switch self {
        case .paint: .paint
        case .accent: .accent
        case .glass: .glass
        case .trim: .trim
        case .lightHead: .lightHead
        case .lightTail: .lightTail
        case .lightAmber: .lightAmber
        }
    }
}
