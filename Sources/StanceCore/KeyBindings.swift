/// A reaction a key can fire, without the mouse.
public enum KeyAction: String, CaseIterable, Codable, Sendable {
    case headlights, amber, hazards, wheelspin, spinOut, horn, softTop

    /// The name shown beside its key.
    public var title: String {
        switch self {
        case .headlights: "Headlights"
        case .amber: "Amber"
        case .hazards: "Hazards"
        case .wheelspin: "Wheelspin"
        case .spinOut: "Spin-out"
        case .horn: "Horn"
        case .softTop: "Soft Top"
        }
    }
}

/// Which key fires which reaction. Only keypad and function keys can be used: the keys work in
/// every app while Keypad Controls is on, and a letter key taken over would stop typing.
public struct KeyBindings: Equatable, Sendable {
    /// Virtual key codes, as macOS numbers the keys.
    public private(set) var keys: [KeyAction: UInt16]

    /// Keypad 1 to 7, in the order of the reactions.
    public static let standard = KeyBindings(keys: [
        .headlights: 0x53, .amber: 0x54, .hazards: 0x55, .wheelspin: 0x56,
        .spinOut: 0x57, .horn: 0x58, .softTop: 0x59,
    ])

    public init(keys: [KeyAction: UInt16]) {
        self.keys = keys.filter { Self.names[$0.value] != nil }
    }

    public func key(for action: KeyAction) -> UInt16? { keys[action] }

    public func action(for keyCode: UInt16) -> KeyAction? {
        keys.first { $0.value == keyCode }?.key
    }

    /// Gives `action` the key, taking it from any reaction that had it. A key that cannot be
    /// used changes nothing and returns false.
    @discardableResult
    public mutating func set(_ keyCode: UInt16, for action: KeyAction) -> Bool {
        guard Self.isAllowed(keyCode) else { return false }
        for (other, code) in keys where code == keyCode { keys[other] = nil }
        keys[action] = keyCode
        return true
    }

    public mutating func clear(_ action: KeyAction) { keys[action] = nil }

    public static func isAllowed(_ keyCode: UInt16) -> Bool { names[keyCode] != nil }

    /// The key's name, as on the key cap, such as "Keypad 1" or "F13".
    public static func name(of keyCode: UInt16) -> String? { names[keyCode] }

    private static let names: [UInt16: String] = {
        var names: [UInt16: String] = [
            0x52: "Keypad 0", 0x53: "Keypad 1", 0x54: "Keypad 2", 0x55: "Keypad 3", 0x56: "Keypad 4",
            0x57: "Keypad 5", 0x58: "Keypad 6", 0x59: "Keypad 7", 0x5B: "Keypad 8", 0x5C: "Keypad 9",
            0x41: "Keypad .", 0x43: "Keypad *", 0x45: "Keypad +", 0x4E: "Keypad −", 0x4B: "Keypad /",
            0x51: "Keypad =", 0x4C: "Keypad Enter", 0x47: "Keypad Clear",
        ]
        let functionKeys: [UInt16] = [
            0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D,
            0x67, 0x6F, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A,
        ]
        for (i, code) in functionKeys.enumerated() { names[code] = "F\(i + 1)" }
        return names
    }()
}

extension KeyBindings: Codable {
    /// Saved as reaction names to key codes; unknown names and keys are dropped.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: UInt16].self)
        var keys: [KeyAction: UInt16] = [:]
        for (name, code) in raw {
            if let action = KeyAction(rawValue: name) { keys[action] = code }
        }
        self.init(keys: keys)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: keys.map { ($0.key.rawValue, $0.value) }))
    }
}
