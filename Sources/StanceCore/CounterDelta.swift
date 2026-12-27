/// How far a system event counter advanced. The counters wrap around at `UInt32.max`.
public func counterDelta(_ old: UInt32, _ new: UInt32) -> Int {
    Int(new &- old)
}
