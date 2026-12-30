import Foundation
import ModelIO
import Testing
import simd
@testable import StanceCore

/// One box of a test car, written Z-up with the front along +Y.
private struct Box {
    var name: String
    var material: String
    var extent: SIMD3<Float>
    var center: SIMD3<Float>
    /// A box has 12 × segments² triangles.
    var segments: UInt32 = 1
    /// Wraps the mesh in a named object that holds the transform, as Blender does.
    var wrapped = false
    var mirrored = false
}

/// Every role, plus two pop-ups: 396 triangles.
private let goodCar: [Box] = [
    Box(name: "shell", material: "paint", extent: [1.6, 3.6, 0.5], center: [0, 0, 0.3], segments: 4),
    Box(name: "stripe", material: "accent", extent: [0.2, 1, 0.05], center: [0, 0, 0.58]),
    Box(name: "cabin", material: "glass", extent: [1.2, 1.4, 0.4], center: [0, -0.3, 0.75], segments: 2),
    Box(name: "skirt", material: "trim", extent: [1.7, 1, 0.1], center: [0, 0, 0.1], segments: 2),
    Box(name: "lamp", material: "light_head", extent: [0.3, 0.1, 0.1], center: [0, 1.82, 0.3], segments: 2),
    Box(name: "tail", material: "light_tail", extent: [1, 0.1, 0.1], center: [0, -1.82, 0.4]),
    Box(name: "blinker", material: "light_amber", extent: [0.1, 0.1, 0.1], center: [0.7, 1.82, 0.3]),
    Box(name: "popup_L", material: "light_head", extent: [0.3, 0.3, 0.1], center: [-0.5, 1.4, 0.6]),
    Box(name: "popup_R", material: "paint", extent: [0.3, 0.3, 0.1], center: [0.5, 1.4, 0.6], wrapped: true),
]

private func tempFolder(_ name: String = "car") throws -> URL {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathComponent(name)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func write(_ boxes: [Box], to folder: URL, yUp: Bool = false) throws -> URL {
    // Y-up files hold the same car with up = +Y and the front toward −Z.
    func point(_ p: SIMD3<Float>) -> SIMD3<Float> { yUp ? [p.x, p.z, -p.y] : p }
    let asset = MDLAsset()
    // One material per name: the exporter renames a second material that reuses one.
    var materials: [String: MDLMaterial] = [:]
    var holders: [(name: String, at: SIMD3<Float>)] = []
    for box in boxes {
        let extent = yUp ? SIMD3(box.extent.x, box.extent.z, box.extent.y) : box.extent
        let mesh = MDLMesh(
            boxWithExtent: extent, segments: SIMD3(repeating: box.segments),
            inwardNormals: false, geometryType: .triangles, allocator: nil)
        let material = materials[box.material]
            ?? MDLMaterial(name: box.material, scatteringFunction: MDLScatteringFunction())
        materials[box.material] = material
        for case let submesh as MDLSubmesh in mesh.submeshes ?? [] { submesh.material = material }
        let c = point(box.center)
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = [c.x, c.y, c.z, 1]
        if box.mirrored { matrix.columns.0.x = -1 }
        if box.wrapped {
            mesh.name = "Cube_\(box.name)"
            let holder = MDLObject()
            holder.name = box.name
            holders.append((box.name, c))
            holder.addChild(mesh)
            asset.add(holder)
        } else {
            mesh.name = box.name
            mesh.transform = MDLTransform(matrix: matrix)
            asset.add(mesh)
        }
    }
    asset.upAxis = yUp ? [0, 1, 0] : [0, 0, 1]
    let url = folder.appendingPathComponent("body.usda")
    try asset.export(to: url)

    // ModelIO writes a holder as a Scope with no transform; Blender writes an Xform, so do the same.
    var text = try String(contentsOf: url, encoding: .utf8)
    for (name, at) in holders {
        let scope = try #require(text.firstRange(of: "def Scope \"\(name)\""))
        let brace = try #require(text[scope.upperBound...].firstIndex(of: "{"))
        text.insert(
            contentsOf: """

                double3 xformOp:translate = (\(at.x), \(at.y), \(at.z))
                uniform token[] xformOpOrder = ["xformOp:translate"]
                """, at: text.index(after: brace))
        text.replaceSubrange(scope, with: "def Xform \"\(name)\"")
    }
    try Data(text.utf8).write(to: url)
    return url
}

private func load(_ boxes: [Box], yUp: Bool = false) throws -> BodyModel {
    try BodyModel.load(from: write(boxes, to: tempFolder(), yUp: yUp))
}

private func changed(_ name: String, _ change: (inout Box) -> Void) -> [Box] {
    goodCar.map { box in
        var box = box
        if box.name == name { change(&box) }
        return box
    }
}

private func message(_ boxes: [Box]) throws -> String {
    let error = try #require(throws: CarLoadError.self) { _ = try load(boxes) }
    guard case .body = error else {
        Issue.record("expected body, got \(error)")
        return ""
    }
    return error.description
}

private func isClose(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { simd_distance(a, b) < 0.001 }

/// Every face has one unit normal, pointing away from the middle of its box.
private func expectFlatOutward(_ part: BodyPart, middle: SIMD3<Float>) {
    #expect(part.normals.count == part.positions.count)
    #expect(part.indices == part.positions.indices.map(UInt32.init))
    for i in stride(from: 0, to: part.positions.count, by: 3) {
        let n = part.normals[i]
        #expect(part.normals[i + 1] == n && part.normals[i + 2] == n)
        #expect(abs(simd_length(n) - 1) < 0.001)
        let (a, b, c) = (part.positions[i], part.positions[i + 1], part.positions[i + 2])
        #expect(abs(simd_dot(n, b - a)) < 0.001 && abs(simd_dot(n, c - a)) < 0.001)
        #expect(simd_dot(n, (a + b + c) / 3 - middle) > 0)
        #expect(simd_dot(n, simd_cross(b - a, c - a)) > 0, "winding disagrees with the normal")
    }
}

struct BodyModelTests {
    @Test func loadsRolesFromMaterials() throws {
        let body = try load(goodCar)
        #expect(body.parts.map(\.role) == PartRole.allCases)
        #expect(body.parts.map { $0.indices.count / 3 } == [192, 12, 48, 48, 48, 12, 12])
        #expect(body.triangleCount == 396)
        #expect(isClose(body.bounds.min, [-0.85, -1.87, 0.05]))
        #expect(isClose(body.bounds.max, [0.85, 1.87, 0.95]))
    }

    @Test func popupsFoundWithHinge() throws {
        let popups = try load(goodCar).popups
        #expect(popups.map(\.side) == [.left, .right])
        #expect(popups.map(\.part.role) == [.lightHead, .paint])
        #expect(isClose(popups[0].hinge, [-0.5, 1.4, 0.6]))
        #expect(isClose(popups[1].hinge, [0.5, 1.4, 0.6]))
        #expect(popups.map { $0.part.indices.count } == [36, 36])
        for popup in popups {
            expectFlatOutward(popup.part, middle: popup.hinge)
        }
    }

    @Test func softTopFoundWithHinge() throws {
        let car = goodCar + [
            Box(name: "softtop", material: "accent", extent: [1.2, 0.8, 0.3], center: [0, -0.6, 0.9], wrapped: true),
        ]
        let body = try load(car)
        let top = try #require(body.softTop)
        #expect(isClose(top.hinge, [0, -0.6, 0.9]))
        #expect(top.parts.map(\.role) == [.accent])
        #expect(top.parts[0].indices.count == 36)
        #expect(!body.parts.contains { $0.positions.contains { isClose($0, [0.6, -0.2, 1.05]) } })
        #expect(body.bounds.max.z >= 1.05 - 0.001)
    }

    @Test func carWithoutSoftTopHasNone() throws {
        #expect(try load(goodCar).softTop == nil)
    }

    @Test func flatNormals() throws {
        let body = try load(goodCar)
        let glass = try #require(body.parts.first { $0.role == .glass })
        expectFlatOutward(glass, middle: [0, -0.3, 0.75])
    }

    @Test func mirroredObjectKeepsNormalsOutward() throws {
        let body = try load(changed("cabin") { $0.mirrored = true })
        let glass = try #require(body.parts.first { $0.role == .glass })
        expectFlatOutward(glass, middle: [0, -0.3, 0.75])
    }

    @Test func yUpFileIsConverted() throws {
        let zUp = try load(goodCar)
        let yUp = try load(goodCar, yUp: true)
        #expect(isClose(yUp.bounds.min, zUp.bounds.min))
        #expect(isClose(yUp.bounds.max, zUp.bounds.max))
        #expect(isClose(yUp.popups[0].hinge, [-0.5, 1.4, 0.6]))
        let lamp = try #require(yUp.parts.first { $0.role == .lightHead })
        #expect(lamp.positions.allSatisfy { $0.y > 1.7 }, "headlights stay at the front")
        expectFlatOutward(lamp, middle: [0, 1.82, 0.3])
    }

    @Test func loadsUsdz() throws {
        let folder = try tempFolder()
        _ = try write(goodCar, to: folder)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/usdzip")
        zip.currentDirectoryURL = folder
        zip.arguments = ["body.usdz", "body.usda"]
        try zip.run()
        zip.waitUntilExit()
        try #require(zip.terminationStatus == 0)
        #expect(try BodyModel.load(from: folder.appendingPathComponent("body.usdz")).triangleCount == 396)
    }

    @Test func rejectsUnknownMaterial() throws {
        let text = try message(changed("stripe") { $0.material = "chrome" })
        #expect(text.contains("chrome"))
        for role in PartRole.allCases {
            #expect(text.contains(role.rawValue))
        }
    }

    @Test func rejectsMissingHeadlight() throws {
        let text = try message(goodCar.filter { $0.material != "light_head" }
            + [Box(name: "filler", material: "trim", extent: [0.1, 0.1, 0.1], center: [0, 0, 0.5], segments: 2)])
        #expect(text.contains("light_head"))
    }

    @Test func rejectsTooManyTriangles() throws {
        // 12 × 11² = 1452 in place of 192.
        let text = try message(changed("shell") { $0.segments = 11 })
        #expect(text.contains("1656 triangles"))
        #expect(text.contains("1500"))
    }

    @Test func rejectsTooFewTriangles() throws {
        let text = try message(changed("shell") { $0.segments = 1 })
        #expect(text.contains("216 triangles"))
        #expect(text.contains("300"))
    }

    @Test func rejectsSidewaysCar() throws {
        let sideways = goodCar.map { box in
            var box = box
            box.extent = [box.extent.y, box.extent.x, box.extent.z]
            box.center = [box.center.y, -box.center.x, box.center.z]
            return box
        }
        #expect(try message(sideways).contains("+Y"))
    }

    @Test(arguments: [Float(-0.2), 0.2])
    func rejectsCarOffTheGround(lift: Float) throws {
        let moved = goodCar.map { box in
            var box = box
            box.center.z += lift
            return box
        }
        #expect(try message(moved).contains("ground"))
    }

    @Test(arguments: ["body.usda", "ghost.usda", "body.obj"])
    func rejectsUnreadableFile(name: String) throws {
        let url = try tempFolder().appendingPathComponent(name)
        // An empty stage: readable, but with nothing in it.
        if name != "ghost.usda" { try Data("#usda 1.0\n".utf8).write(to: url) }
        let error = try #require(throws: CarLoadError.self) { _ = try BodyModel.load(from: url) }
        #expect(error.description.contains(name))
    }
}

private func carFolder(_ name: String, boxes: [Box]?, editing: (String) -> String = { $0 }) throws -> URL {
    let folder = try tempFolder(name)
    let good = try #require(Bundle.module.url(forResource: "car", withExtension: "json", subdirectory: "Fixtures/good"))
    let json = editing(try String(contentsOf: good, encoding: .utf8))
    try Data(json.utf8).write(to: folder.appendingPathComponent("car.json"))
    if let boxes { _ = try write(boxes, to: folder) }
    return folder
}

struct CarFolderTests {
    @Test func carLoadsFolder() throws {
        let folder = try carFolder("wide_gt", boxes: goodCar)
        let car = try Car.load(folder: folder)
        #expect(car.spec.rimStyle == .mesh)
        #expect(car.body.triangleCount == 396)
        #expect(car.folder == folder)
    }

    @Test func carErrorsNameTheFolder() throws {
        let cases: [(URL, String)] = [
            (try carFolder("wide_gt", boxes: goodCar) {
                $0.replacingOccurrences(of: "\"wheelbase\": 2.5", with: "\"wheelbase\": 9")
            }, "In car.json, wheelbase is 9"),
            (try carFolder("wide_gt", boxes: nil), "body.usdz was not found"),
            (try carFolder("wide_gt", boxes: changed("stripe") { $0.material = "chrome" }), "chrome"),
        ]
        for (folder, expected) in cases {
            let error = try #require(throws: CarLoadError.self) { _ = try Car.load(folder: folder) }
            #expect(error.description.hasPrefix("wide_gt: "))
            #expect(error.description.contains(expected))
        }
    }
}

struct CarCatalogTests {
    @Test func catalogSkipsBrokenFolder() throws {
        let clean = try carFolder("b_clean", boxes: goodCar)
        let root = clean.deletingLastPathComponent()
        let broken = root.appendingPathComponent("a_broken")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: broken.appendingPathComponent("car.json"))
        // A stray file is not a car folder, and a root that is not there holds no cars.
        try Data().write(to: root.appendingPathComponent("notes.txt"))

        let catalog = CarCatalog(roots: [root.appendingPathComponent("nowhere"), root])
        #expect(catalog.cars.map(\.folder.lastPathComponent) == ["b_clean"])
        #expect(catalog.errors.map(\.folder.lastPathComponent) == ["a_broken"])
        #expect(catalog.errors.first?.message.hasPrefix("a_broken: ") == true)
    }

    @Test func laterRootReplacesACarWithTheSameId() throws {
        let app = try carFolder("app_copy", boxes: goodCar)
        let user = try carFolder("user_copy", boxes: goodCar)
        let catalog = CarCatalog(roots: [app.deletingLastPathComponent(), user.deletingLastPathComponent()])
        #expect(catalog.cars.map(\.folder.lastPathComponent) == ["user_copy"])
        #expect(catalog.errors.isEmpty)
    }

    @Test func catalogListsEveryFolderLoadedOrNot() throws {
        let app = try carFolder("app_copy", boxes: goodCar)
        let user = try carFolder("user_copy", boxes: goodCar)
        let broken = user.deletingLastPathComponent().appendingPathComponent("z_broken")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        let catalog = CarCatalog(roots: [app.deletingLastPathComponent(), user.deletingLastPathComponent()])
        // A car another takes the place of is listed too.
        #expect(catalog.folders.map(\.url.lastPathComponent) == ["app_copy", "user_copy", "z_broken"])
        #expect(catalog.folders.map { $0.car != nil } == [true, true, false])
        #expect(catalog.folders.last?.problem?.hasPrefix("z_broken: ") == true)
    }

    @Test func theDrivenCarFollowsItsFiles() throws {
        let app = try carFolder("app_copy", boxes: goodCar)
        let user = try carFolder("user_copy", boxes: goodCar)
        let roots = [app.deletingLastPathComponent(), user.deletingLastPathComponent()]
        let driven = try #require(CarCatalog(roots: roots).cars.first)
        func edit(_ folder: URL, _ old: String, _ new: String) throws {
            let json = folder.appendingPathComponent("car.json")
            try String(contentsOf: json, encoding: .utf8)
                .replacingOccurrences(of: old, with: new).write(to: json, atomically: true, encoding: .utf8)
        }

        try edit(user, "\"camberFront\": -3", "\"camberFront\": -9")
        #expect(CarCatalog(roots: roots).successor(to: driven).spec.camberFront == -9)

        // A new id in the same folder is the same car.
        try edit(user, driven.spec.id, "renamed")
        #expect(CarCatalog(roots: roots).successor(to: driven).spec.id == "renamed")

        // Broken, the last good one drives on, even with another copy of the car installed.
        try Data("{".utf8).write(to: user.appendingPathComponent("car.json"))
        let still = CarCatalog(roots: roots).successor(to: driven)
        #expect(still.folder == driven.folder && still.spec == driven.spec)

        // Gone, the other copy takes over; with none, it drives on.
        try FileManager.default.removeItem(at: user)
        #expect(CarCatalog(roots: roots).successor(to: driven).folder.lastPathComponent == "app_copy")
        #expect(CarCatalog(roots: []).successor(to: driven).folder == driven.folder)
    }

    @Test func catalogWithNoCarsIsEmpty() throws {
        let catalog = CarCatalog(roots: [try tempFolder("empty")])
        #expect(catalog.cars.isEmpty && catalog.errors.isEmpty)
    }
}
