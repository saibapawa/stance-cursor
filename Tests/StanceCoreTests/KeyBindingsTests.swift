import Foundation
import Testing
@testable import StanceCore

struct KeyBindingsTests {
    @Test func standardKeysAreKeypadOneToSevenInOrder() {
        let names = KeyAction.allCases.map { KeyBindings.standard.key(for: $0).flatMap(KeyBindings.name) }
        #expect(names == (1...7).map { "Keypad \($0)" })
    }

    @Test func eachKeyFindsItsReaction() {
        for action in KeyAction.allCases {
            let key = KeyBindings.standard.key(for: action)!
            #expect(KeyBindings.standard.action(for: key) == action)
        }
        #expect(KeyBindings.standard.action(for: 0x00) == nil)
    }

    @Test func givingAKeyTakesItFromTheReactionThatHadIt() {
        var keys = KeyBindings.standard
        let hornKey = keys.key(for: .horn)!
        let taken = keys.set(hornKey, for: .headlights)
        #expect(taken)
        #expect(keys.key(for: .headlights) == hornKey)
        #expect(keys.key(for: .horn) == nil)
        #expect(keys.action(for: hornKey) == .headlights)
    }

    @Test func lettersAndNumbersRowCannotBeUsed() {
        var keys = KeyBindings.standard
        // A, the 1 above the letters, and the space bar.
        for code: UInt16 in [0x00, 0x12, 0x31] {
            let taken = keys.set(code, for: .horn)
            #expect(!taken)
        }
        #expect(keys == .standard)
    }

    @Test func functionKeysCanBeUsed() {
        var keys = KeyBindings.standard
        let taken = keys.set(0x69, for: .horn)
        #expect(taken)
        #expect(KeyBindings.name(of: 0x69) == "F13")
        #expect(KeyBindings.name(of: 0x7A) == "F1")
    }

    @Test func savedAndReadBack() throws {
        var keys = KeyBindings.standard
        keys.set(0x69, for: .horn)
        keys.clear(.amber)
        let copy = try JSONDecoder().decode(KeyBindings.self, from: JSONEncoder().encode(keys))
        #expect(copy == keys)
    }

    @Test func unknownNamesAndKeysInTheFileAreDropped() throws {
        let json = #"{"headlights":83,"warpDrive":84,"horn":0}"#
        let keys = try JSONDecoder().decode(KeyBindings.self, from: Data(json.utf8))
        #expect(keys.keys == [.headlights: 0x53])
    }
}
