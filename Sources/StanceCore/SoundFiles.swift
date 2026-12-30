import Foundation

extension SoundCue {
    /// The cue's file in the Sounds folder. The soft top makes the pop-up lamps' click.
    public var fileName: String { self == .softTop ? "popup.wav" : "\(self).wav" }

    /// Only a car with pop-up headlights makes their noise.
    public func isHeard(carHasPopups: Bool) -> Bool { self != .popup || carHasPopups }
}

/// A copy of `wav` that plays `ratio` times as high (and as much shorter), by restating its sample
/// rate. Needs the plain 44-byte header that `scripts/make-sounds.swift` writes.
public func repitched(wav: Data, by ratio: Double) -> Data {
    guard wav.count > 44, ratio > 0, ratio != 1 else { return wav }
    var copy = Data(wav)
    // The sample rate and the byte rate.
    for offset in [24, 28] {
        let old = copy[offset..<offset + 4].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        withUnsafeBytes(of: UInt32((Double(old) * ratio).rounded()).littleEndian) {
            copy.replaceSubrange(offset..<offset + 4, with: $0)
        }
    }
    return copy
}
