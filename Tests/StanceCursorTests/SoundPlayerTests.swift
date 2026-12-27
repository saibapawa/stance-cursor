import Foundation
import QuartzCore
import StanceCore
import Testing
@testable import StanceCursor

private let sounds = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("../../Sounds").standardized

/// Every player is silent: these tests are about timing and pooling.
@MainActor
struct SoundPlayerTests {
    private func makePlayer() -> SoundPlayer {
        let player = SoundPlayer(folder: sounds, volume: 0)
        player.carHasPopups = true
        return player
    }

    @Test func preparingBuildsEveryPool() {
        let player = makePlayer()
        player.prepare(pitch: 660)
        #expect(player.state() == .init(players: 15, playing: 0))
        // Another car's horn replaces the last one's.
        player.prepare(pitch: 440)
        #expect(player.state() == .init(players: 15, playing: 0))
    }

    /// `play` is called from the frame callback, so it must not wait for the audio system, which
    /// takes about 10 ms a time.
    @Test func playDoesNotStallTheCaller() {
        let player = makePlayer()
        player.prepare(pitch: 660)
        _ = player.state()
        var slowest = 0.0
        for cue in SoundCue.allCases {
            let before = CACurrentMediaTime()
            player.play(cue, pitch: 660)
            slowest = max(slowest, CACurrentMediaTime() - before)
        }
        #expect(slowest < 0.002, "a play call took \(slowest * 1000) ms")
    }

    @Test func soundsOffPlaysNothing() {
        let player = makePlayer()
        player.enabled = false
        player.prepare(pitch: 440)
        player.play(.horn, pitch: 440)
        #expect(player.state().playing == 0)
    }
}
