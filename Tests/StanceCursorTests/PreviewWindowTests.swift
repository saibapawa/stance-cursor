import AppKit
import Testing
@testable import StanceCore
@testable import StanceCursor

/// The window is made but never shown.
@MainActor
struct PreviewWindowTests {
    @Test func theDrivingCarStandsOnTheStageThoughItsFilesAreBroken() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("coupe")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: folder.appendingPathComponent("car.json"))
        let catalog = CarCatalog(roots: [root])

        // As the car was when it last loaded.
        let spec = try JSONDecoder().decode(CarSpec.self, from: Data("""
            { "id": "coupe", "name": "Coupe", "category": "Coupe",
              "paints": [{ "name": "Red", "paint": "C8102E", "accent": "F2F2F2" }],
              "wheelDiameter": 0.65, "tireWidth": 0.22, "rimStyle": "mesh", "trackWidth": 1.5,
              "wheelbase": 2.5, "wheelPoke": 0, "camberFront": 0, "camberRear": 0,
              "rideHeight": 0.1, "stiffness": 0.5, "damping": 0.5, "popups": false, "hornPitch": 440 }
            """.utf8))
        let body = BodyModel(parts: [], popups: [], bounds: (.zero, .one), triangleCount: 0)
        let driving = Car(spec: spec, body: body, folder: try #require(catalog.folders.first).url)

        let window = PreviewWindow(userCars: root, sounds: SoundPlayer(folder: nil), carPoints: { 46 })
        window.update(catalog, driving: driving)
        #expect(window.car?.spec == spec)
    }
}
