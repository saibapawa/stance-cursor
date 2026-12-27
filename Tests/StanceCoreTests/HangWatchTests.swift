import Testing

@testable import StanceCore

/// Runs a watcher that checks every 0.5 s from `start` to `end`, with the main thread beating at
/// `beats`; returns the times the arrow was shown and the times it was hidden again.
private func run(
    beats: [Double], from start: Double = 0, to end: Double, holding: Bool = true
) -> (shown: [Double], hidden: [Double]) {
    var watch = HangWatch(limit: 2, now: start)
    var shown: [Double] = []
    var hidden: [Double] = []
    var pending = beats.sorted()
    var t = start
    while t <= end {
        while let b = pending.first, b <= t {
            pending.removeFirst()
            if watch.beat(at: b) { hidden.append(b) }
        }
        if watch.check(at: t, holding: holding) { shown.append(t) }
        t += 0.5
    }
    return (shown, hidden)
}

@Test func healthyMainThreadNeverShowsTheArrow() {
    // Beats every 0.5 s, slightly late each time, as a main-queue timer does.
    let beats = stride(from: 0.0, through: 60, by: 0.5).map { $0 + 0.05 }
    let result = run(beats: beats, to: 60)
    #expect(result.shown.isEmpty)
    #expect(result.hidden.isEmpty)
}

@Test func hungMainThreadShowsTheArrowOnceAndHidesItOnRecovery() {
    // Beats until 10 s, hangs for 8 s, then beats again.
    let beats = stride(from: 0.0, through: 10, by: 0.5).map { $0 }
        + stride(from: 18.0, through: 30, by: 0.5).map { $0 + 0.01 }
    let result = run(beats: beats, to: 30)
    #expect(result.shown == [12.5])
    #expect(result.hidden == [18.01])
}

@Test func shortStallsAreLeftAlone() {
    // A 1.9 s gap in the beats: under the limit.
    let beats = [0.0, 0.5, 1.0, 2.9, 3.4, 3.9, 4.4, 4.9]
    #expect(run(beats: beats, to: 5).shown.isEmpty)
}

@Test func nothingHappensWithoutAHide() {
    #expect(run(beats: [0], to: 20, holding: false).shown.isEmpty)
}

@Test func aStoppedProcessIsNotAHang() {
    var watch = HangWatch(limit: 2, now: 0)
    _ = watch.beat(at: 0)
    let early = watch.check(at: 0.5, holding: true)
    // The Mac slept, or App Nap held both timers back, for 30 s.
    let afterStop = watch.check(at: 30.5, holding: true)
    // The main thread's beat comes in just after.
    _ = watch.beat(at: 30.6)
    let afterBeat = watch.check(at: 31, holding: true)
    #expect(!early && !afterStop && !afterBeat)
    #expect(!watch.released)
}

@Test func aHangRightAfterAStopIsStillCaught() {
    var watch = HangWatch(limit: 2, now: 0)
    let afterStop = watch.check(at: 30, holding: true)
    #expect(!afterStop)
    let shown = stride(from: 30.5, through: 34, by: 0.5).filter { watch.check(at: $0, holding: true) }
    #expect(shown == [32.5])
}
