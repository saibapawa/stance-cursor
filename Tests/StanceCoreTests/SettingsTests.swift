import Foundation
import Testing
@testable import StanceCore

private func tempFile() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent("settings.json")
}

private func spec(_ id: String) throws -> CarSpec {
    let url = try #require(Bundle.module.url(forResource: "car", withExtension: "json", subdirectory: "Fixtures/good"))
    var spec = try CarSpec.load(from: url)
    spec.id = id
    return spec
}

struct SettingsTests {
    @Test func settingsRoundTrip() throws {
        // A folder that is not there yet, as on first launch.
        let url = try tempFile().deletingLastPathComponent().appendingPathComponent("new/settings.json")
        let settings = Settings(enabled: false, carId: "wide-gt", paintName: "Chalk", size: .large, sounds: false)
        settings.save(to: url)
        #expect(Settings.load(from: url) == settings)
    }

    @Test func missingSettingsFileGivesDefaults() throws {
        let url = try tempFile()
        #expect(Settings.load(from: url) == Settings())
        #expect(Settings() == Settings(enabled: true, carId: "", paintName: "", size: .medium, sounds: true))
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).isEmpty)
    }

    @Test func badSettingsFileFallsBackAndKeepsCopy() throws {
        let url = try tempFile()
        try Data("{ not json".utf8).write(to: url)
        #expect(Settings.load(from: url) == Settings())
        let copy = url.deletingLastPathComponent().appendingPathComponent("settings.bad.json")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "{ not json")

        // A later bad file replaces the copy.
        try Data("[]".utf8).write(to: url)
        _ = Settings.load(from: url)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "[]")
    }

    @Test func smoothMotionRoundTripsAndDefaultsOn() throws {
        #expect(Settings().smoothMotion)
        let url = try tempFile()
        var settings = Settings(carId: "b", paintName: "Chalk")
        settings.smoothMotion = false
        settings.save(to: url)
        #expect(Settings.load(from: url) == settings)
    }

    @Test func olderSettingsFileWithoutSmoothMotionKeepsItsChoices() throws {
        let url = try tempFile()
        try Data(#"{"enabled":false,"carId":"b","paintName":"Chalk","size":"large","sounds":false}"#.utf8)
            .write(to: url)
        let loaded = Settings.load(from: url)
        #expect(loaded == Settings(enabled: false, carId: "b", paintName: "Chalk", size: .large, sounds: false))
        #expect(loaded.smoothMotion)
        #expect(!FileManager.default.fileExists(
            atPath: url.deletingLastPathComponent().appendingPathComponent("settings.bad.json").path))
    }

    @Test func sizePoints() {
        #expect(Settings.Size.small.points == 34)
        #expect(Settings.Size.medium.points == 46)
        #expect(Settings.Size.large.points == 60)
    }

    @Test func savedCarAndPaintAreKept() throws {
        var settings = Settings(carId: "b", paintName: "Chalk")
        let changed = settings.reconcile(with: [try spec("a"), try spec("b")])
        #expect(!changed)
        #expect(settings.carId == "b" && settings.paintName == "Chalk")
    }

    @Test(arguments: [("gone", "Chalk"), ("", "")])
    func unknownCarFallsBackToTheFirst(carId: String, paintName: String) throws {
        var settings = Settings(enabled: false, carId: carId, paintName: paintName)
        let changed = settings.reconcile(with: [try spec("a"), try spec("b")])
        #expect(changed)
        #expect(settings == Settings(enabled: false, carId: "a", paintName: "Signal Red"))
    }

    @Test(arguments: [("b", "Gone")])
    func unknownPaintKeepsTheCar(carId: String, paintName: String) throws {
        // A paint can be renamed or removed in a car's file while the car stays (Hot Hatch's
        // "Rally Red" became "Hot Red"); the owner chose that car, so it is kept, with its first
        // paint, rather than swapped for the first car.
        var settings = Settings(enabled: false, carId: carId, paintName: paintName)
        let changed = settings.reconcile(with: [try spec("a"), try spec("b")])
        #expect(changed)
        #expect(settings == Settings(enabled: false, carId: "b", paintName: "Signal Red"))
    }

    @Test func noCarsKeepsTheSavedChoice() {
        var settings = Settings(carId: "a", paintName: "Chalk")
        let changed = settings.reconcile(with: [])
        #expect(!changed)
        #expect(settings.carId == "a" && settings.paintName == "Chalk")
    }

    @Test func topDownRoundTripsAndDefaultsUp() throws {
        #expect(!Settings().topDown)
        let old = #"{"enabled":true,"carId":"a","paintName":"b","size":"medium","sounds":true}"#
        #expect(try !JSONDecoder().decode(Settings.self, from: Data(old.utf8)).topDown)
        var settings = Settings()
        settings.topDown = true
        let copy = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
        #expect(copy.topDown)
    }

    @Test func keypadControlsStartOffWithTheStandardKeys() throws {
        #expect(!Settings().keypadControls)
        let old = #"{"enabled":true,"carId":"a","paintName":"b","size":"medium","sounds":true}"#
        let read = try JSONDecoder().decode(Settings.self, from: Data(old.utf8))
        #expect(!read.keypadControls && read.keyBindings == .standard)
        var settings = Settings()
        settings.keypadControls = true
        settings.keyBindings.set(0x69, for: .horn)
        let copy = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
        #expect(copy == settings)
    }
}
