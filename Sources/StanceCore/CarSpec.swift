import Foundation

/// The settings of one car, as written in its car.json. Lengths are in meters, camber in degrees.
public struct CarSpec: Codable, Equatable, Sendable {
    public struct Paint: Codable, Equatable, Sendable {
        public var name: String
        /// Six hex digits, no `#`.
        public var paint: String
        public var accent: String
    }

    public enum RimStyle: String, Codable, Sendable {
        case fiveSpoke, mesh, sixSpoke, steelie, dish
    }

    public var id: String
    public var name: String
    public var category: String
    /// The first paint is the default.
    public var paints: [Paint]
    public var wheelDiameter: Double
    public var tireWidth: Double
    public var rimStyle: RimStyle
    public var trackWidth: Double
    public var wheelbase: Double
    public var wheelPoke: Double
    /// Negative camber tilts the top of the wheel inward.
    public var camberFront: Double
    public var camberRear: Double
    public var rideHeight: Double
    public var stiffness: Double
    public var damping: Double
    public var popups: Bool
    /// In Hz.
    public var hornPitch: Double

    public static func load(from url: URL) throws -> CarSpec {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            throw CarLoadError.missingFile(url.path)
        } catch {
            throw CarLoadError.badJSON("\(url.path) could not be read")
        }

        let spec: CarSpec
        do {
            spec = try JSONDecoder().decode(CarSpec.self, from: data)
        } catch let error as DecodingError {
            throw CarLoadError.badJSON("\(url.path) \(problem(in: error))")
        }
        try spec.validate()
        return spec
    }

    private func validate() throws {
        let ranges: [(String, Double, ClosedRange<Double>)] = [
            ("wheelDiameter", wheelDiameter, 0.4...1.0),
            ("tireWidth", tireWidth, 0.15...0.40),
            ("trackWidth", trackWidth, 1.0...2.0),
            ("wheelbase", wheelbase, 1.6...3.5),
            ("wheelPoke", wheelPoke, -0.05...0.10),
            ("camberFront", camberFront, -15...5),
            ("camberRear", camberRear, -15...5),
            ("rideHeight", rideHeight, 0.05...0.45),
            ("stiffness", stiffness, 0...1),
            ("damping", damping, 0...1),
            ("hornPitch", hornPitch, 200...1200),
        ]
        for (field, value, allowed) in ranges where !allowed.contains(value) {
            throw CarLoadError.outOfRange(field: field, value: value, allowed: allowed)
        }

        guard !paints.isEmpty else { throw CarLoadError.noPaint }
        for color in paints.flatMap({ [$0.paint, $0.accent] }) {
            guard color.count == 6, color.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
                throw CarLoadError.badColor(color)
            }
        }
    }

    private static func problem(in error: DecodingError) -> String {
        func field(_ path: [any CodingKey]) -> String {
            path.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "is missing the setting \(field(context.codingPath + [key]))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            return context.codingPath.isEmpty
                ? "is not valid JSON"
                : "has the wrong kind of value for \(field(context.codingPath))"
        @unknown default:
            return "could not be understood"
        }
    }
}
