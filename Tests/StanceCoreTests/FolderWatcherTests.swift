import Foundation
import Testing
@testable import StanceCore

/// A root holding one car folder with a car.json, and a watcher on it that counts its calls.
@MainActor
private final class Watched {
    /// The test's own folder, so that a watcher on a deleted root's parent sees nothing of others.
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var root: URL { home.appendingPathComponent("root") }
    var calls = 0
    var json: URL { root.appendingPathComponent("car/car.json") }
    private var watcher: FolderWatcher?

    init() throws {
        try FileManager.default.createDirectory(
            at: json.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: json)
        watcher = FolderWatcher(url: root) { [weak self] in self?.calls += 1 }
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    func stop() { watcher?.stop() }

    /// Lets go of the watcher without stopping it.
    func drop() { watcher = nil }

    /// What of this test's folder the process holds open, as paths from the root, sorted.
    func held() -> [String] {
        let marker = home.lastPathComponent + "/root"
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return (Int32(0)..<1024).compactMap { file -> String? in
            guard fcntl(file, F_GETPATH, &buffer) == 0 else { return nil }
            let path = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
            guard let found = path.range(of: marker) else { return nil }
            return "." + path[found.upperBound...]
        }.sorted()
    }

    /// Changes a file where it is, as an editor that does not replace files does.
    func edit(_ url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(" ".utf8))
    }

    /// Waits up to a second for the count to reach `count`.
    func reaches(_ count: Int) async throws -> Bool {
        for _ in 0..<100 where calls < count {
            try await Task.sleep(for: .milliseconds(10))
        }
        return calls >= count
    }
}

@MainActor
@Suite(.serialized)
struct FolderWatcherTests {
    @Test func firesOnFileChange() async throws {
        let watched = try Watched()
        try watched.edit(watched.json)
        #expect(try await watched.reaches(1))
    }

    @Test func debouncesBursts() async throws {
        let watched = try Watched()
        for _ in 0..<5 {
            try watched.edit(watched.json)
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(600))
        #expect(watched.calls == 1)
    }

    /// Blender saves by writing a new file and renaming it over the old one.
    @Test func firesOnAtomicReplace() async throws {
        let watched = try Watched()
        try Data("{ }".utf8).write(to: watched.json, options: .atomic)
        #expect(try await watched.reaches(1))
        // The new file is watched in the old one's place.
        try watched.edit(watched.json)
        #expect(try await watched.reaches(2))
    }

    @Test func watchesAFolderThatAppearsLater() async throws {
        let watched = try Watched()
        let folder = watched.root.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try await watched.reaches(1))
        let file = folder.appendingPathComponent("body.usda")
        try Data("a".utf8).write(to: file)
        #expect(try await watched.reaches(2))
        try watched.edit(file)
        #expect(try await watched.reaches(3))
    }

    @Test func noticesARootThatIsDeletedAndMadeAgain() async throws {
        let watched = try Watched()
        try FileManager.default.removeItem(at: watched.root)
        #expect(try await watched.reaches(1))
        try FileManager.default.createDirectory(at: watched.root, withIntermediateDirectories: true)
        #expect(try await watched.reaches(2))
    }

    /// A GUI app may hold only 256 files open, so only what a car is read from is watched.
    @Test func watchesOnlyFoldersAndCarFiles() async throws {
        let watched = try Watched()
        let car = watched.root.appendingPathComponent("car")
        try FileManager.default.createDirectory(
            at: car.appendingPathComponent("textures"), withIntermediateDirectories: true)
        for name in ["car/body.usdz", "car/notes.txt", "car/textures/paint.png", "stray.txt"] {
            try Data("a".utf8).write(to: watched.root.appendingPathComponent(name))
        }
        #expect(try await watched.reaches(1))
        // The files watched before close a moment after the new ones open.
        try await Task.sleep(for: .milliseconds(100))
        #expect(watched.held() == [".", "./car", "./car/body.usdz", "./car/car.json"])
    }

    @Test func droppedWatcherClosesItsFiles() async throws {
        let watched = try Watched()
        #expect(!watched.held().isEmpty)
        watched.drop()
        // The files are closed on the main queue, after the sources are cancelled.
        try await Task.sleep(for: .milliseconds(100))
        #expect(watched.held() == [])
    }

    @Test func stoppedWatcherIsSilent() async throws {
        let watched = try Watched()
        try watched.edit(watched.json)
        watched.stop()
        try watched.edit(watched.json)
        try await Task.sleep(for: .milliseconds(500))
        #expect(watched.calls == 0)
    }
}
