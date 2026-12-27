import CoreGraphics
import Testing

@testable import StanceCore

private let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let right = CGRect(x: 1440, y: 0, width: 2560, height: 1440)

@Test func screenFrameContainingPointer() {
    let frame = MouseSample.screenFrame(containing: CGPoint(x: 2000, y: 100), among: [left, right], main: left)
    #expect(frame == right)
}

/// The pointer can sit exactly on a screen's top edge, which no rect contains.
@Test func screenFrameFallsBackToNearest() {
    let frame = MouseSample.screenFrame(containing: CGPoint(x: 3000, y: 1440), among: [left, right], main: left)
    #expect(frame == right)
}

@Test func screenFrameIsNeverEmpty() {
    let p = CGPoint(x: 10, y: 10)
    #expect(MouseSample.screenFrame(containing: p, among: [], main: right) == right)
    #expect(MouseSample.screenFrame(containing: p, among: [.zero], main: nil) == left)
    #expect(MouseSample.screenFrame(containing: p, among: [], main: .zero) == left)
}
