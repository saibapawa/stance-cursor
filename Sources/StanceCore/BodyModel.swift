import Foundation
import ModelIO
import simd

/// What a surface is, taken from the name of its material.
public enum PartRole: String, CaseIterable, Sendable {
    case paint, accent, glass, trim
    case lightHead = "light_head"
    case lightTail = "light_tail"
    case lightAmber = "light_amber"
}

/// Triangles of one role. Vertices are not shared between faces, so each face is flat-shaded.
public struct BodyPart: Equatable, Sendable {
    public var role: PartRole
    public var positions: [SIMD3<Float>]
    public var normals: [SIMD3<Float>]
    public var indices: [UInt32]
}

public enum Side: CaseIterable, Sendable {
    case left, right
}

/// One role's share of a pop-up headlight; a pop-up with several materials gives several of these.
public struct Popup: Equatable, Sendable {
    public var side: Side
    /// The origin of the `popup_L` or `popup_R` object, in model space.
    public var hinge: SIMD3<Float>
    public var part: BodyPart
}

/// A folding roof: the parts of the `softtop` object, which fold back about its origin.
public struct SoftTop: Equatable, Sendable {
    /// The origin of the `softtop` object, in model space.
    public var hinge: SIMD3<Float>
    public var parts: [BodyPart]
}

/// A car body in meters, Z-up with the front toward +Y and the ground at Z = 0.
public struct BodyModel: Sendable {
    public var parts: [BodyPart]
    public var popups: [Popup]
    /// Nil for a car without a folding top.
    public var softTop: SoftTop?
    /// Covers the pop-ups and the soft top too, as does `triangleCount`.
    public var bounds: (min: SIMD3<Float>, max: SIMD3<Float>)
    public var triangleCount: Int

    private static let triangleLimits = 300...1500

    public static func load(from url: URL) throws -> BodyModel {
        let file = url.lastPathComponent
        guard ["usdz", "usda"].contains(url.pathExtension.lowercased()) else {
            throw CarLoadError.body("\(file) must be a .usdz or .usda file")
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CarLoadError.body("\(file) was not found")
        }

        let asset = MDLAsset(url: url)
        var builder = BodyBuilder()
        // A Y-up file has its front toward −Z, so a quarter turn about X stands it up.
        let toZUp = asset.upAxis.y > 0.5
            ? simd_float4x4([1, 0, 0, 0], [0, 0, 1, 0], [0, -1, 0, 0], [0, 0, 0, 1])
            : matrix_identity_float4x4
        for index in 0..<asset.count {
            try builder.add(asset.object(at: index), parent: toZUp, popup: nil)
        }

        let body = builder.model()
        guard body.triangleCount > 0 else {
            throw CarLoadError.body("\(file) has no shapes in it, or is not a readable 3D file")
        }
        guard triangleLimits.contains(body.triangleCount) else {
            throw CarLoadError.body(
                "\(file) has \(body.triangleCount) triangles but must have from "
                    + "\(triangleLimits.lowerBound) to \(triangleLimits.upperBound)")
        }
        guard (body.parts + body.popups.map(\.part) + (body.softTop?.parts ?? [])).contains(where: { $0.role == .lightHead }) else {
            throw CarLoadError.body("\(file) has no headlights, so give some faces the material light_head")
        }
        let size = body.bounds.max - body.bounds.min
        guard size.y >= size.x else {
            throw CarLoadError.body("\(file) is wider than it is long, so turn the car to face +Y")
        }
        guard (-0.05...0.1).contains(body.bounds.min.z) else {
            throw CarLoadError.body(
                "the lowest point of \(file) is not on the ground, so move the car to sit at Z = 0")
        }
        return body
    }
}

/// Gathers the triangles of a file's objects, sorted by role, pop-up and soft top.
private struct BodyBuilder {
    enum Piece {
        case popup(Side)
        case softTop
    }

    struct PopupPlace {
        var piece: Piece
        var hinge: SIMD3<Float>
    }

    private var parts: [PartRole: BodyPart] = [:]
    private var popups: [Side: (hinge: SIMD3<Float>, parts: [PartRole: BodyPart])] = [:]
    private var softTop: (hinge: SIMD3<Float>, parts: [PartRole: BodyPart])?
    private var low = SIMD3<Float>(repeating: .infinity)
    private var high = SIMD3<Float>(repeating: -.infinity)
    private var triangleCount = 0

    mutating func add(_ object: MDLObject, parent: simd_float4x4, popup: PopupPlace?) throws {
        let world = parent * (object.transform?.matrix ?? matrix_identity_float4x4)
        var popup = popup
        // Blender names the object that holds a mesh, so everything under it belongs to the pop-up.
        let pieces: [String: Piece] = ["popup_L": .popup(.left), "popup_R": .popup(.right), "softtop": .softTop]
        if popup == nil, let piece = pieces[object.name] {
            popup = PopupPlace(piece: piece, hinge: SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z))
        }
        if let mesh = object as? MDLMesh {
            try add(mesh, world: world, popup: popup)
        }
        for child in object.children.objects {
            try add(child, parent: world, popup: popup)
        }
    }

    private mutating func add(_ mesh: MDLMesh, world: simd_float4x4, popup: PopupPlace?) throws {
        guard let vertices = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3)
        else {
            throw CarLoadError.body("the shape \"\(mesh.name)\" has no points")
        }
        // A mirrored object turns its faces inside out unless their winding is reversed.
        let mirrored = world.determinant < 0

        for case let submesh as MDLSubmesh in mesh.submeshes ?? [] {
            let role = try role(of: submesh, in: mesh)
            guard submesh.geometryType == .triangles else {
                throw CarLoadError.body("the shape \"\(mesh.name)\" must be made of faces, not lines or points")
            }
            let buffer = submesh.indexBuffer(asIndexType: .uInt32)
            let map = buffer.map()
            let indices = map.bytes.bindMemory(to: UInt32.self, capacity: submesh.indexCount)

            var part = BodyPart(role: role, positions: [], normals: [], indices: [])
            for first in stride(from: 0, to: submesh.indexCount - 2, by: 3) {
                var corners = (0..<3).map { offset in
                    let start = vertices.dataStart + Int(indices[first + offset]) * vertices.stride
                    let p = start.loadUnaligned(as: (Float, Float, Float).self)
                    let moved = world * SIMD4(p.0, p.1, p.2, 1)
                    return SIMD3(moved.x, moved.y, moved.z)
                }
                if mirrored { corners.swapAt(1, 2) }
                let cross = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
                // A face with no area has no direction; any unit normal does, as it covers no pixels.
                let normal = simd_length(cross) > 0 ? simd_normalize(cross) : [0, 0, 1]
                for corner in corners {
                    part.positions.append(corner)
                    part.normals.append(normal)
                    low = simd_min(low, corner)
                    high = simd_max(high, corner)
                }
                triangleCount += 1
            }
            withExtendedLifetime((buffer, map, vertices)) {}

            switch popup?.piece {
            case .popup(let side):
                popups[side, default: (popup!.hinge, [:])].parts.merge(part)
            case .softTop:
                if softTop == nil { softTop = (popup!.hinge, [:]) }
                softTop!.parts.merge(part)
            case nil:
                parts.merge(part)
            }
        }
    }

    private func role(of submesh: MDLSubmesh, in mesh: MDLMesh) throws -> PartRole {
        let allowed = PartRole.allCases.map(\.rawValue).joined(separator: ", ")
        guard let name = submesh.material?.name else {
            throw CarLoadError.body("the shape \"\(mesh.name)\" has no material; give it one of \(allowed)")
        }
        guard let role = PartRole(rawValue: name) else {
            throw CarLoadError.body("the material \"\(name)\" is not one of the allowed names: \(allowed)")
        }
        return role
    }

    func model() -> BodyModel {
        func ordered(_ parts: [PartRole: BodyPart]) -> [BodyPart] {
            PartRole.allCases.compactMap { parts[$0] }.map { part in
                var part = part
                part.indices = part.positions.indices.map(UInt32.init)
                return part
            }
        }
        return BodyModel(
            parts: ordered(parts),
            popups: Side.allCases.flatMap { side in
                guard let popup = popups[side] else { return [Popup]() }
                return ordered(popup.parts).map { Popup(side: side, hinge: popup.hinge, part: $0) }
            },
            softTop: softTop.map { SoftTop(hinge: $0.hinge, parts: ordered($0.parts)) },
            bounds: (low, high),
            triangleCount: triangleCount)
    }
}

private extension [PartRole: BodyPart] {
    /// Adds a part's vertices to any already gathered for its role.
    mutating func merge(_ part: BodyPart) {
        guard !part.positions.isEmpty else { return }
        self[part.role, default: BodyPart(role: part.role, positions: [], normals: [], indices: [])]
            .positions += part.positions
        self[part.role]!.normals += part.normals
    }
}

/// One car folder: its settings and its body.
public struct Car: Sendable {
    public var spec: CarSpec
    public var body: BodyModel
    public var folder: URL

    /// Reads `car.json` and `body.usdz` (or `body.usda`). Every error it throws names the folder.
    public static func load(folder: URL) throws -> Car {
        do {
            let spec = try CarSpec.load(from: folder.appendingPathComponent("car.json"))
            let candidates = ["body.usdz", "body.usda"].map { folder.appendingPathComponent($0) }
            guard let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
                throw CarLoadError.missingFile(candidates[0].path)
            }
            return Car(spec: spec, body: try BodyModel.load(from: url), folder: folder)
        } catch let error as CarLoadError {
            throw CarLoadError.inCar(folder: folder.lastPathComponent, underlying: error)
        }
    }
}
