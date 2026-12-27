import Testing

@testable import StanceCore

@Test func draggingPulsesOnce() {
    var gap = QuietGap(seconds: 0.6)
    // A 3 s drag, seen changing every 0.1 s.
    let pulses = (0..<30).filter { gap.pulse(changed: true, at: 100 + Double($0) * 0.1) }
    #expect(pulses == [0])
}

@Test func pulsesAgainAfterQuiet() {
    var gap = QuietGap(seconds: 0.6)
    let steps: [(changed: Bool, time: Double)] = [(true, 1), (false, 1.5), (true, 1.5), (false, 3), (true, 3)]
    let pulses = steps.map { gap.pulse(changed: $0.changed, at: $0.time) }
    #expect(pulses == [true, false, false, false, true])
}
