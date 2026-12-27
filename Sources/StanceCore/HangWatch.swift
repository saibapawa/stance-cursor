/// Decides when a hung main thread should give the arrow back.
///
/// The main thread beats now and then while it is healthy; a watcher on another thread checks
/// now and then. If a hide is held and no beat has come for `limit` seconds, the watcher shows the
/// arrow. The next beat says to hide it again. Times are seconds on any clock that only moves
/// forward.
public struct HangWatch: Sendable {
    public let limit: Double
    private var lastBeat: Double
    private var lastCheck: Double
    /// The watcher showed the arrow, and the main thread has not beaten since.
    public private(set) var released = false

    public init(limit: Double = 2, now: Double) {
        self.limit = limit
        lastBeat = now
        lastCheck = now
    }

    /// The main thread is alive. Returns true when the watcher had shown the arrow, so it should
    /// be hidden again if the car is still on.
    public mutating func beat(at now: Double) -> Bool {
        lastBeat = now
        defer { released = false }
        return released
    }

    /// Returns true when the arrow should be shown now. `holding` is whether a hide is held.
    ///
    /// If the watcher itself has not run for `limit` seconds, the whole process was stopped (the
    /// Mac slept, or App Nap held its timers back), not just the main thread, so it waits one
    /// more round before judging.
    public mutating func check(at now: Double, holding: Bool) -> Bool {
        defer { lastCheck = now }
        if now - lastCheck > limit {
            lastBeat = max(lastBeat, now)
            return false
        }
        guard holding, !released, now - lastBeat > limit else { return false }
        released = true
        return true
    }
}
