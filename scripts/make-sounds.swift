// Synthesizes the car's sounds: swift scripts/make-sounds.swift Sounds/
// Each file is mono 44.1 kHz 16-bit with the plain 44-byte header the app relies on to re-pitch the horn.
import Foundation

let rate = 44100.0
/// -6 dBFS.
let peak = 0.5 * 32767

/// Seeded white noise, so that a rerun gives the same bytes.
var seed: UInt64 = 0x57A4CE
func noise() -> Double {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(seed >> 32) / Double(UInt32.max) * 2 - 1
}

/// A band-pass filter (a state-variable filter); feed it one sample at a time.
struct BandPass {
    var low = 0.0, band = 0.0
    mutating func step(_ x: Double, at frequency: Double, q: Double) -> Double {
        let f = 2 * sin(.pi * frequency / rate)
        low += f * band
        band += f * (x - low - band / q)
        return band
    }
}

/// Fades in over `attack` and out over the last `decay` seconds.
func envelope(_ t: Double, length: Double, attack: Double, decay: Double) -> Double {
    max(min(t / attack, (length - t) / decay, 1), 0)
}

func render(_ length: Double, _ sample: (Double) -> Double) -> [Double] {
    (0..<Int(length * rate)).map { sample(Double($0) / rate) }
}

/// Two notes together, each with a little second harmonic for bite.
func horn() -> [Double] {
    render(0.5) { t in
        let tones = [440.0, 554.37].reduce(0) { $0 + sin(2 * .pi * $1 * t) + 0.35 * sin(4 * .pi * $1 * t) }
        return tones * envelope(t, length: 0.5, attack: 0.015, decay: 0.08)
    }
}

/// A saw that climbs and falls back, with a sine an octave below.
func rev() -> [Double] {
    let length = 0.8
    var phase = 0.0
    var smooth = 0.0
    return render(length) { t in
        let climb = t < 0.35 ? t / 0.35 : 1 - (t - 0.35) / (length - 0.35)
        phase += (65 + 150 * climb) / rate
        let saw = 2 * (phase - phase.rounded(.down)) - 1
        smooth += 0.18 * (saw - smooth)
        return (smooth + 0.4 * sin(.pi * phase)) * envelope(t, length: length, attack: 0.04, decay: 0.2)
    }
}

/// Narrow noise around 2 kHz that wavers.
func squeal() -> [Double] {
    var filter = BandPass()
    return render(0.7) { t in
        let wobble = sin(2 * .pi * 11 * t)
        return filter.step(noise(), at: 2000 + 140 * wobble, q: 18)
            * (1 + 0.25 * wobble) * envelope(t, length: 0.7, attack: 0.03, decay: 0.2)
    }
}

/// A relay: a sharp burst of noise with a short ring.
func hazardTick() -> [Double] {
    var filter = BandPass()
    return render(0.05) { t in
        (filter.step(noise(), at: 3000, q: 4) + 0.5 * sin(2 * .pi * 1800 * t))
            * exp(-t / 0.008) * envelope(t, length: 0.05, attack: 0.001, decay: 0.01)
    }
}

/// A small motor spinning up, then the lamp landing.
func popup() -> [Double] {
    var filter = BandPass()
    var phase = 0.0
    return render(0.27) { t in
        phase += (260 + 500 * min(t / 0.2, 1)) / rate
        let saw = 2 * (phase - phase.rounded(.down)) - 1
        let whir = (0.35 * saw + 0.5 * filter.step(noise(), at: 1200, q: 3))
            * envelope(t, length: 0.21, attack: 0.02, decay: 0.03)
        let since = t - 0.2
        let thunk = since < 0 ? 0 : sin(2 * .pi * 110 * since) * exp(-since / 0.02)
            * envelope(since, length: 0.07, attack: 0.002, decay: 0.02)
        return 0.7 * whir + thunk
    }
}

/// Writes `samples`, scaled so that the loudest is at the peak level.
func write(_ samples: [Double], to url: URL) throws {
    let loudest = samples.map(abs).max() ?? 1
    var data = Data()
    func add<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    let size = UInt32(samples.count * 2)
    data.append(contentsOf: "RIFF".utf8)
    add(36 + size)
    data.append(contentsOf: "WAVEfmt ".utf8)
    add(UInt32(16))
    add(UInt16(1))  // PCM
    add(UInt16(1))  // one channel
    add(UInt32(rate))
    add(UInt32(rate) * 2)  // bytes per second
    add(UInt16(2))  // bytes per frame
    add(UInt16(16))  // bits per sample
    data.append(contentsOf: "data".utf8)
    add(size)
    for sample in samples { add(Int16((sample / loudest * peak).rounded())) }
    try data.write(to: url)
}

guard CommandLine.arguments.count == 2 else {
    fputs("usage: swift scripts/make-sounds.swift <output folder>\n", stderr)
    exit(2)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (name, samples) in [
    ("horn", horn()), ("rev", rev()), ("squeal", squeal()), ("hazardTick", hazardTick()), ("popup", popup()),
] {
    try write(samples, to: folder.appendingPathComponent("\(name).wav"))
    print("\(name).wav: \(String(format: "%.2f", Double(samples.count) / rate)) s")
}
