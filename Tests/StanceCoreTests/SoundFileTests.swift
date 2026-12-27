import Foundation
import Testing
@testable import StanceCore

/// The committed sound files.
private let sounds = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("../../Sounds").standardized

private func word(_ data: Data, at offset: Int) -> UInt32 {
    data.subdata(in: offset..<offset + 4).withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
}

struct SoundFileTests {
    /// Each cue has a short mono 16-bit file with the plain header that re-pitching relies on.
    @Test(arguments: SoundCue.allCases)
    func cueHasItsFile(cue: SoundCue) throws {
        let data = try Data(contentsOf: sounds.appendingPathComponent(cue.fileName))
        #expect(String(decoding: data[36..<40], as: UTF8.self) == "data")
        // One channel, 16 bits per sample.
        #expect(word(data, at: 22) & 0xFFFF == 1)
        #expect(word(data, at: 34) & 0xFFFF == 16)
        #expect(word(data, at: 24) == 44100)
        #expect(word(data, at: 28) == 88200)
        let seconds = Double(word(data, at: 40)) / 88200
        #expect(seconds > 0.02 && seconds < 1.5)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let peak = samples.map { abs(Int($0)) }.max() ?? 0
        // -6 dBFS is half of full scale.
        #expect((15000...16500).contains(peak))
    }

    @Test func repitchingScalesTheSampleRate() throws {
        let data = try Data(contentsOf: sounds.appendingPathComponent(SoundCue.horn.fileName))
        let higher = repitched(wav: data, by: 1.5)
        #expect(word(higher, at: 24) == 66150)
        #expect(word(higher, at: 28) == 132_300)
        #expect(higher.count == data.count && higher.dropFirst(44) == data.dropFirst(44))
        #expect(repitched(wav: data, by: 1) == data)
        #expect(repitched(wav: Data("short".utf8), by: 2) == Data("short".utf8))
    }

    @Test func popupIsSilentWithoutPopups() {
        #expect(SoundCue.allCases.filter { !$0.isHeard(carHasPopups: false) } == [.popup])
        #expect(SoundCue.allCases.allSatisfy { $0.isHeard(carHasPopups: true) })
    }
}
