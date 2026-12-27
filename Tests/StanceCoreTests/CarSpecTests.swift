import Foundation
import Testing
@testable import StanceCore

private func goodURL() throws -> URL {
    try #require(Bundle.module.url(forResource: "car", withExtension: "json", subdirectory: "Fixtures/good"))
}

/// Loads a copy of the good fixture after changing it.
private func load(changing change: (inout CarSpec) -> Void) throws -> CarSpec {
    var spec = try JSONDecoder().decode(CarSpec.self, from: Data(contentsOf: goodURL()))
    change(&spec)
    return try load(text: String(decoding: JSONEncoder().encode(spec), as: UTF8.self))
}

private func load(text: String) throws -> CarSpec {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    try Data(text.utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    return try CarSpec.load(from: url)
}

private func loadError(_ body: () throws -> CarSpec) throws -> CarLoadError {
    try #require(throws: CarLoadError.self) { _ = try body() }
}

struct CarSpecTests {
    @Test func loadsValidCar() throws {
        let spec = try CarSpec.load(from: goodURL())
        #expect(spec.paints.first == CarSpec.Paint(name: "Signal Red", paint: "C8102E", accent: "1A1A1A"))
        #expect(spec.rimStyle == .mesh)
        #expect(spec.camberRear == -5)
        let again = try JSONDecoder().decode(CarSpec.self, from: JSONEncoder().encode(spec))
        #expect(again == spec)
    }

    @Test func rejectsCamberOutOfRange() throws {
        let error = try loadError { try load { $0.camberFront = -20 } }
        guard case let .outOfRange(field, value, allowed) = error else {
            Issue.record("expected outOfRange, got \(error)")
            return
        }
        #expect(field == "camberFront")
        #expect(value == -20)
        #expect(allowed == -15...5)
        #expect(error.description.contains("camberFront"))
        #expect(error.description.contains("\u{2212}15"))
    }

    static let ranges: [(String, WritableKeyPath<CarSpec, Double> & Sendable, Double, Double)] = [
        ("wheelDiameter", \.wheelDiameter, 0.4, 1.0),
        ("tireWidth", \.tireWidth, 0.15, 0.40),
        ("trackWidth", \.trackWidth, 1.0, 2.0),
        ("wheelbase", \.wheelbase, 1.6, 3.5),
        ("wheelPoke", \.wheelPoke, -0.05, 0.10),
        ("camberFront", \.camberFront, -15, 5),
        ("camberRear", \.camberRear, -15, 5),
        ("rideHeight", \.rideHeight, 0.05, 0.45),
        ("stiffness", \.stiffness, 0, 1),
        ("damping", \.damping, 0, 1),
        ("hornPitch", \.hornPitch, 200, 1200),
    ]

    @Test(arguments: ranges)
    func enforcesRange(field: String, path: WritableKeyPath<CarSpec, Double> & Sendable, low: Double, high: Double) throws {
        for edge in [low, high] {
            #expect(try load { $0[keyPath: path] = edge }[keyPath: path] == edge)
        }
        for outside in [low - 0.001, high + 0.001] {
            let error = try loadError { try load { $0[keyPath: path] = outside } }
            guard case .outOfRange(field, outside, low...high) = error else {
                Issue.record("\(field) = \(outside) gave \(error)")
                continue
            }
        }
    }

    @Test(arguments: ["GG0000", "#FF0000", "FFF", ""])
    func rejectsBadHex(color: String) throws {
        for path in [\CarSpec.Paint.paint, \CarSpec.Paint.accent] {
            let error = try loadError { try load { $0.paints[1][keyPath: path] = color } }
            guard case .badColor(color) = error else {
                Issue.record("expected badColor, got \(error)")
                continue
            }
        }
    }

    @Test func rejectsEmptyPaints() throws {
        let error = try loadError { try load { $0.paints = [] } }
        guard case .noPaint = error else {
            Issue.record("expected noPaint, got \(error)")
            return
        }
    }

    @Test func missingFileIsPlain() throws {
        let url = URL(fileURLWithPath: "/nowhere/ghost/car.json")
        let error = try loadError { try CarSpec.load(from: url) }
        #expect(error.description.contains("/nowhere/ghost/car.json"))
        #expect(error.description.contains("not found"))
    }

    @Test func badJSONNamesTheFileAndField() throws {
        let good = try String(contentsOf: goodURL(), encoding: .utf8)
        let cases = [
            (good.replacingOccurrences(of: "\"wheelbase\": 2.5,", with: ""), "wheelbase"),
            (good.replacingOccurrences(of: "\"mesh\"", with: "\"spinner\""), "rimStyle"),
            (good.replacingOccurrences(of: "\"popups\": true", with: "\"popups\": 3"), "popups"),
            ("{ not json", "not valid JSON"),
        ]
        for (text, expected) in cases {
            let error = try loadError { try load(text: text) }
            guard case .badJSON = error else {
                Issue.record("expected badJSON, got \(error)")
                continue
            }
            #expect(error.description.contains(expected))
            #expect(error.description.contains(".json"))
        }
    }
}
