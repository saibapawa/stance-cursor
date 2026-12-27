import Foundation
import ModelIO
import StanceCore
import simd

/// A boxy test coupe written to disk as a real car folder, so tests go through `Car.load`.
enum FixtureCar {
    private struct Box {
        var material: String
        var extent: SIMD3<Float>
        var center: SIMD3<Float>
        /// A box has 12 × segments² triangles.
        var segments: UInt32 = 1
    }

    /// Z-up, front toward +Y, 3.8 m long and 1.74 m wide.
    private static let body: [Box] = [
        Box(material: "paint", extent: [1.7, 3.8, 0.45], center: [0, 0, 0.4], segments: 4),
        Box(material: "glass", extent: [1.4, 1.7, 0.36], center: [0, -0.3, 0.8], segments: 2),
        Box(material: "paint", extent: [1.44, 1.5, 0.06], center: [0, -0.3, 1.0]),
        Box(material: "accent", extent: [0.3, 3.82, 0.02], center: [0, 0, 0.63]),
        Box(material: "trim", extent: [1.74, 3.0, 0.1], center: [0, 0, 0.12], segments: 2),
        Box(material: "light_tail", extent: [0.5, 0.06, 0.12], center: [-0.5, -1.91, 0.47]),
        Box(material: "light_tail", extent: [0.5, 0.06, 0.12], center: [0.5, -1.91, 0.47]),
        Box(material: "light_amber", extent: [0.14, 0.06, 0.1], center: [-0.78, 1.91, 0.45]),
        Box(material: "light_amber", extent: [0.14, 0.06, 0.1], center: [0.78, 1.91, 0.45]),
        Box(material: "light_amber", extent: [0.14, 0.06, 0.1], center: [-0.78, -1.91, 0.45]),
        Box(material: "light_amber", extent: [0.14, 0.06, 0.1], center: [0.78, -1.91, 0.45]),
    ]
    private static let fixedLamps: [Box] = [
        Box(material: "light_head", extent: [0.4, 0.06, 0.14], center: [-0.5, 1.91, 0.45]),
        Box(material: "light_head", extent: [0.4, 0.06, 0.14], center: [0.5, 1.91, 0.45]),
    ]
    /// A pop-up lamp, measured from its hinge: a painted lid with the lamp under its front edge.
    private static let popup: [Box] = [
        Box(material: "paint", extent: [0.4, 0.4, 0.04], center: [0, 0.2, 0.01]),
        Box(material: "light_head", extent: [0.34, 0.05, 0.12], center: [0, 0.36, -0.07]),
    ]
    private static let hinges: [(name: String, at: SIMD3<Float>)] = [
        ("popup_L", [-0.5, 1.4, 0.625]), ("popup_R", [0.5, 1.4, 0.625]),
    ]

    /// Writes `car.json` and `body.usda` into `folder` and loads them.
    static func make(in folder: URL, popups: Bool = false, rimStyle: String = "fiveSpoke") throws -> Car {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let asset = MDLAsset()
        // One material per name: the exporter renames a second material that reuses one.
        var materials: [String: MDLMaterial] = [:]
        func mesh(_ box: Box) -> MDLMesh {
            let mesh = MDLMesh(
                boxWithExtent: box.extent, segments: SIMD3(repeating: box.segments),
                inwardNormals: false, geometryType: .triangles, allocator: nil)
            let material = materials[box.material]
                ?? MDLMaterial(name: box.material, scatteringFunction: MDLScatteringFunction())
            materials[box.material] = material
            for case let submesh as MDLSubmesh in mesh.submeshes ?? [] { submesh.material = material }
            var matrix = matrix_identity_float4x4
            matrix.columns.3 = [box.center.x, box.center.y, box.center.z, 1]
            mesh.transform = MDLTransform(matrix: matrix)
            return mesh
        }
        for (index, box) in (body + (popups ? [] : fixedLamps)).enumerated() {
            let part = mesh(box)
            part.name = "part\(index)"
            asset.add(part)
        }
        if popups {
            for hinge in hinges {
                let holder = MDLObject()
                holder.name = hinge.name
                for (index, box) in popup.enumerated() {
                    let part = mesh(box)
                    part.name = "\(hinge.name)_part\(index)"
                    holder.addChild(part)
                }
                asset.add(holder)
            }
        }
        asset.upAxis = [0, 0, 1]
        let url = folder.appendingPathComponent("body.usda")
        try asset.export(to: url)

        // ModelIO writes a holder as a Scope with no transform; Blender writes an Xform, so do the same.
        var text = try String(contentsOf: url, encoding: .utf8)
        for hinge in hinges where popups {
            guard let scope = text.firstRange(of: "def Scope \"\(hinge.name)\""),
                  let brace = text[scope.upperBound...].firstIndex(of: "{")
            else { throw CocoaError(.fileWriteUnknown) }
            text.insert(
                contentsOf: """

                    double3 xformOp:translate = (\(hinge.at.x), \(hinge.at.y), \(hinge.at.z))
                    uniform token[] xformOpOrder = ["xformOp:translate"]
                    """, at: text.index(after: brace))
            text.replaceSubrange(scope, with: "def Xform \"\(hinge.name)\"")
        }
        try Data(text.utf8).write(to: url)

        let json = """
            {
              "id": "fixture-coupe", "name": "Fixture Coupe", "category": "Coupe",
              "paints": [
                { "name": "Signal Red", "paint": "C8102E", "accent": "F2F2F2" },
                { "name": "Chalk", "paint": "E8E6DF", "accent": "B08D57" }
              ],
              "wheelDiameter": 0.68, "tireWidth": 0.24, "rimStyle": "\(rimStyle)",
              "trackWidth": 1.5, "wheelbase": 2.5, "wheelPoke": 0.02,
              "camberFront": -3, "camberRear": -5, "rideHeight": 0.12,
              "stiffness": 0.6, "damping": 0.6, "popups": \(popups), "hornPitch": 440
            }
            """
        try Data(json.utf8).write(to: folder.appendingPathComponent("car.json"))
        return try Car.load(folder: folder)
    }
}
