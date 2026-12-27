import Testing

@testable import StanceCore

@Test func counterDeltaNormal() {
    #expect(counterDelta(5, 8) == 3)
    #expect(counterDelta(7, 7) == 0)
}

@Test func counterDeltaWraps() {
    #expect(counterDelta(UInt32.max, 1) == 2)
}
