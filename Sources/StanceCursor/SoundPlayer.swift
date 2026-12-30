import AVFoundation
import StanceCore

/// Plays the car's noises. Asking the audio system for anything takes milliseconds (about 10 to
/// start even a prepared sound), so the players live on their own queue and `play` only asks.
@MainActor
final class SoundPlayer {
    var enabled = true
    /// Whether the current car has pop-up headlights.
    var carHasPopups = false

    private let queue = DispatchQueue(label: "StanceCursor.sounds", qos: .userInteractive)
    private let voices: Voices

    /// `folder` holds the sound files; `volume` is from 0 to 1.
    init(folder: URL?, volume: Float = 1) {
        voices = Voices(folder: folder, volume: volume)
    }

    /// Loads every sound for a car whose horn is at `pitch` Hz, so that none has to be loaded when
    /// it is first wanted.
    func prepare(pitch: Double) {
        queue.async { [voices] in voices.prepare(pitch: pitch) }
    }

    /// Starts a sound. `pitch` is the car's horn pitch in Hz, which only the horn follows.
    func play(_ cue: SoundCue, pitch: Double) {
        guard enabled, cue.isHeard(carHasPopups: carHasPopups) else { return }
        queue.async { [voices] in voices.play(cue, pitch: pitch) }
    }

    struct State: Equatable {
        var players: Int
        var playing: Int
    }

    /// How many players there are and how many are sounding, once all that was asked is done.
    /// Waits for the queue, so it is not for the frame callback.
    func state() -> State {
        queue.sync { [voices] in voices.state }
    }
}

/// The players. Used only on `SoundPlayer`'s queue.
private final class Voices: @unchecked Sendable {
    /// The pitch horn.wav is made at, in Hz.
    private static let hornPitch = 440.0
    /// How many of one sound can overlap.
    private static let poolSize = 3

    private struct Key: Hashable {
        var cue: SoundCue
        var ratio: Double
    }

    private let folder: URL?
    private let volume: Float
    private var pools: [Key: [AVAudioPlayer]] = [:]

    init(folder: URL?, volume: Float) {
        self.folder = folder
        self.volume = volume
    }

    var state: SoundPlayer.State {
        let all = pools.values.flatMap { $0 }
        return .init(players: all.count, playing: all.filter(\.isPlaying).count)
    }

    func prepare(pitch: Double) {
        let keys = SoundCue.allCases.map { key($0, pitch: pitch) }
        // An earlier car's horn is not wanted again.
        pools = pools.filter { keys.contains($0.key) }
        for key in keys where pools[key] == nil {
            pools[key] = pool(for: key)
        }
    }

    func play(_ cue: SoundCue, pitch: Double) {
        let key = key(cue, pitch: pitch)
        if pools[key] == nil { pools[key] = pool(for: key) }
        // With the pool all sounding, one more would not be heard over it.
        pools[key]?.first { !$0.isPlaying }?.play()
    }

    private func key(_ cue: SoundCue, pitch: Double) -> Key {
        // The soft top makes the pop-up lamps' click, so the two share players.
        Key(cue: cue == .softTop ? .popup : cue, ratio: cue == .horn ? pitch / Self.hornPitch : 1)
    }

    private func pool(for key: Key) -> [AVAudioPlayer] {
        guard let url = folder?.appendingPathComponent(key.cue.fileName),
              let data = try? Data(contentsOf: url)
        else { return [] }
        let wav = repitched(wav: data, by: key.ratio)
        return (0..<Self.poolSize).compactMap { _ in
            guard let player = try? AVAudioPlayer(data: wav) else { return nil }
            player.volume = volume
            player.prepareToPlay()
            return player
        }
    }
}
