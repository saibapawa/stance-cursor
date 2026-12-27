/// Lets a run of changes through only once: a change counts if none came in the `seconds` before it.
public struct QuietGap: Sendable {
    private let seconds: Double
    private var lastChange = -Double.infinity

    public init(seconds: Double) {
        self.seconds = seconds
    }

    public mutating func pulse(changed: Bool, at time: Double) -> Bool {
        guard changed else { return false }
        defer { lastChange = time }
        return time - lastChange >= seconds
    }
}
