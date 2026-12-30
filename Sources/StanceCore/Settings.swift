import Foundation

/// What the menu chooses, kept between launches.
public struct Settings: Codable, Equatable, Sendable {
    public enum Size: String, Codable, CaseIterable, Sendable {
        case small, medium, large

        /// The car's length on screen.
        public var points: Double {
            switch self {
            case .small: 34
            case .medium: 46
            case .large: 60
            }
        }
    }

    public var enabled: Bool
    public var carId: String
    public var paintName: String
    public var size: Size
    public var sounds: Bool
    /// While the car moves: 60 frames a second when on, 30 when off (about half the CPU).
    public var smoothMotion: Bool
    /// Whether a car with a soft top has it folded away.
    public var topDown: Bool
    /// Whether the keys below fire the car's reactions in any app.
    public var keypadControls: Bool
    public var keyBindings: KeyBindings

    public init(
        enabled: Bool = true, carId: String = "", paintName: String = "",
        size: Size = .medium, sounds: Bool = true, smoothMotion: Bool = true, topDown: Bool = false,
        keypadControls: Bool = false, keyBindings: KeyBindings = .standard
    ) {
        self.enabled = enabled
        self.carId = carId
        self.paintName = paintName
        self.size = size
        self.sounds = sounds
        self.smoothMotion = smoothMotion
        self.topDown = topDown
        self.keypadControls = keypadControls
        self.keyBindings = keyBindings
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, carId, paintName, size, sounds, smoothMotion, topDown, keypadControls, keyBindings
    }

    /// Settings saved by an earlier version lack the newer choices; those take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try c.decode(Bool.self, forKey: .enabled),
            carId: try c.decode(String.self, forKey: .carId),
            paintName: try c.decode(String.self, forKey: .paintName),
            size: try c.decode(Size.self, forKey: .size),
            sounds: try c.decode(Bool.self, forKey: .sounds),
            smoothMotion: try c.decodeIfPresent(Bool.self, forKey: .smoothMotion) ?? true,
            topDown: try c.decodeIfPresent(Bool.self, forKey: .topDown) ?? false,
            keypadControls: try c.decodeIfPresent(Bool.self, forKey: .keypadControls) ?? false,
            keyBindings: try c.decodeIfPresent(KeyBindings.self, forKey: .keyBindings) ?? .standard)
    }

    /// The settings saved at `url`, or the defaults if there are none. A file that cannot be read
    /// is copied to `settings.bad.json` beside it, so the next save does not lose it.
    public static func load(from url: URL) -> Settings {
        guard FileManager.default.fileExists(atPath: url.path) else { return Settings() }
        do {
            return try JSONDecoder().decode(Settings.self, from: Data(contentsOf: url))
        } catch {
            let copy = url.deletingPathExtension().appendingPathExtension("bad.json")
            try? FileManager.default.removeItem(at: copy)
            var kept = ""
            do {
                try FileManager.default.copyItem(at: url, to: copy)
                kept = " A copy is at \(copy.path)"
            } catch {}
            fputs("The settings file could not be read, so the defaults are used.\(kept)\n", stderr)
            return Settings()
        }
    }

    public func save(to url: URL) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(self).write(to: url, options: .atomic)
        } catch {
            fputs("The settings could not be saved: \(error.localizedDescription)\n", stderr)
        }
    }

    /// If the saved car is not among `cars`, chooses the first car and its first paint; if the
    /// car is there but its paint is not, keeps the car with its first paint. Returns whether
    /// anything changed. With no cars, the saved choice is kept.
    public mutating func reconcile(with cars: [CarSpec]) -> Bool {
        let saved = cars.first { $0.id == carId }
        if let saved, saved.paints.contains(where: { $0.name == paintName }) {
            return false
        }
        guard let car = saved ?? cars.first, let paint = car.paints.first else { return false }
        carId = car.id
        paintName = paint.name
        return true
    }
}
