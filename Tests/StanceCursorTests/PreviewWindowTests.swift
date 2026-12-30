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

/// Choosing keys in the window, without showing it.
@MainActor
struct PreviewKeyTests {
    private func window() -> (PreviewWindow, () -> [KeyBindings]) {
        _ = NSApplication.shared
        let window = PreviewWindow(
            userCars: FileManager.default.temporaryDirectory, sounds: SoundPlayer(folder: nil), carPoints: { 46 })
        var saved: [KeyBindings] = []
        window.onKeysChange = { keys, _ in saved.append(keys) }
        return (window, { saved })
    }

    @Test func aFunctionKeyBecomesTheChosenReactionsKey() {
        let (window, saved) = window()
        window.startChoosing(.horn)
        #expect(window.handleKey(0x69))
        #expect(window.keys.key(for: .horn) == 0x69)
        #expect(window.choosingKey == nil)
        #expect(saved() == [window.keys])
    }

    @Test func aLetterKeyIsRefusedAndNothingChanges() {
        let (window, saved) = window()
        window.startChoosing(.horn)
        #expect(window.handleKey(0x00))
        #expect(window.keys == .standard)
        #expect(window.choosingKey == nil)
        #expect(saved().isEmpty)
    }

    @Test func escapeKeepsTheKeyAndDeleteRemovesIt() {
        let (window, saved) = window()
        window.startChoosing(.amber)
        window.handleKey(0x35)
        #expect(window.keys == .standard && saved().isEmpty)
        window.startChoosing(.amber)
        window.handleKey(0x33)
        #expect(window.keys.key(for: .amber) == nil)
        #expect(saved().count == 1)
    }

    @Test func choosingAKeyAnotherReactionHadMovesIt() {
        let (window, _) = window()
        let hornKey = KeyBindings.standard.key(for: .horn)!
        window.startChoosing(.headlights)
        window.handleKey(hornKey)
        #expect(window.keys.action(for: hornKey) == .headlights)
        #expect(window.keys.key(for: .horn) == nil)
    }

    @Test func boundKeysAreUsedAndOthersPassOn() {
        let (window, _) = window()
        #expect(window.handleKey(KeyBindings.standard.key(for: .horn)!))
        #expect(!window.handleKey(0x00))
    }

    @Test func choosingTellsTheAppToLetKeysThrough() {
        let (window, _) = window()
        var states: [Bool] = []
        window.onChoosingKey = { states.append($0) }
        window.startChoosing(.horn)
        window.handleKey(0x69)
        #expect(states == [true, false])
    }
}
