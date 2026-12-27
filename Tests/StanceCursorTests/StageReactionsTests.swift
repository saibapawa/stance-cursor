import CoreGraphics
import StanceCore
import Testing
@testable import StanceCursor

struct StageReactionsTests {
    private let target = CGPoint(x: 10, y: 20)

    /// Runs `seconds` in frames of 1/100 s and returns the last.
    private func run(_ stage: inout StageReactions, _ seconds: Double, reduceMotion: Bool = false) -> ReactionState {
        var state = ReactionState()
        for _ in 0..<Int((seconds * 100).rounded()) {
            state = stage.step(dt: 0.01, beamTarget: target, reduceMotion: reduceMotion)
        }
        return state
    }

    @Test func headlightsFlashAtTheTargetAndHoldPopupsOpen() {
        var stage = StageReactions()
        stage.headlights()
        var state = run(&stage, 0.01)
        #expect(state.headlight > 0.9 && state.amber == 0 && state.beamTarget == target)
        state = run(&stage, 1)
        #expect(state.headlight == 0 && state.beamTarget == nil && state.popupOpen == 1)
        #expect(run(&stage, 1).popupOpen == 0)
    }

    @Test func amberFlashesWithoutPopups() {
        var stage = StageReactions()
        stage.amber()
        let state = run(&stage, 0.1)
        #expect(state.amber > 0 && state.headlight == 0 && state.popupOpen == 0)
    }

    @Test func theHornOpensPopups() {
        var stage = StageReactions()
        stage.horn()
        let state = run(&stage, 0.5)
        #expect(state.popupOpen == 1 && state.headlight == 0)
    }

    @Test func hazardsBlinkUntilPressedAgain() {
        var stage = StageReactions()
        stage.toggleHazards()
        var state = run(&stage, 0.1)
        #expect(state.hazardsOn && state.hazardLit)
        state = run(&stage, 0.33)
        #expect(state.hazardsOn && !state.hazardLit)
        stage.toggleHazards()
        state = run(&stage, 0.4)
        #expect(!state.hazardsOn && !state.hazardLit)
    }

    @Test(arguments: [(Effect.wheelspin, 0.6), (.spinOut, 0.9)])
    func effectsRunForTheirLength(effect: Effect, length: Double) {
        var stage = StageReactions()
        stage.start(effect)
        let state = run(&stage, length - 0.05)
        #expect(state.effect == effect && state.effectTime > length - 0.1)
        #expect(run(&stage, 0.1).effect == .none)
    }

    @Test func reduceMotionStopsSpins() {
        var stage = StageReactions()
        stage.start(.spinOut)
        #expect(run(&stage, 0.1, reduceMotion: true).effect == .none)
    }
}
