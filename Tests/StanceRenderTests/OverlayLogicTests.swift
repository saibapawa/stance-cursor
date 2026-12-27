import CoreGraphics
import StanceCore
import Testing

@testable import StanceRender

@Suite struct OverlayLogicTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func frame(
        at p: CGPoint = CGPoint(x: 400, y: 300), heading: Double = 0, pointer: CGPoint = CGPoint(x: 423, y: 300),
        reaction: ReactionState = ReactionState()
    ) -> OverlayLogic.Frame {
        OverlayLogic.Frame(
            pose: CarPose(position: p, heading: heading), motion: BodyMotion(), reaction: reaction, pointer: pointer)
    }

    // MARK: settled

    @Test func anUnchangedCarIsSettled() {
        #expect(OverlayLogic.settled(from: frame(), to: frame()))
    }

    @Test func aMovedCarOrPointerIsNotSettled() {
        #expect(!OverlayLogic.settled(from: frame(), to: frame(at: CGPoint(x: 400.05, y: 300))))
        #expect(!OverlayLogic.settled(from: frame(), to: frame(heading: 0.002)))
        #expect(!OverlayLogic.settled(from: frame(), to: frame(pointer: CGPoint(x: 424, y: 300))))
    }

    @Test func movementTooSmallToSeeIsSettled() {
        #expect(OverlayLogic.settled(from: frame(), to: frame(at: CGPoint(x: 400.004, y: 300), heading: 0.0001)))
    }

    @Test func aBodyStillRockingIsNotSettled() {
        var rocking = frame()
        rocking.motion.pitch = 0.001
        #expect(!OverlayLogic.settled(from: frame(), to: rocking))
        var rolling = frame()
        rolling.motion.wheelSpin = 0.01
        #expect(!OverlayLogic.settled(from: frame(), to: rolling))
    }

    @Test func aCarWithItsLightsOnIsNeverSettled() {
        var flashing = ReactionState()
        flashing.headlight = 0.4
        #expect(!OverlayLogic.settled(from: frame(reaction: flashing), to: frame(reaction: flashing)))
        var amber = ReactionState()
        amber.amber = 0.2
        #expect(!OverlayLogic.settled(from: frame(reaction: amber), to: frame(reaction: amber)))
        var hazards = ReactionState()
        hazards.hazardsOn = true
        #expect(!OverlayLogic.settled(from: frame(reaction: hazards), to: frame(reaction: hazards)))
    }

    @Test func lightsGoingOutIsAChange() {
        var hazards = ReactionState()
        hazards.hazardsOn = true
        #expect(!OverlayLogic.settled(from: frame(reaction: hazards), to: frame()))
        var flash = ReactionState()
        flash.headlight = 0.04
        #expect(!OverlayLogic.settled(from: frame(reaction: flash), to: frame()))
        var amber = ReactionState()
        amber.amber = 0.04
        #expect(!OverlayLogic.settled(from: frame(reaction: amber), to: frame()))
    }

    @Test func theFirstStillFrameIsDrawnAndLaterOnesAreNot() {
        // Moving, or just stopped: the frame is drawn, so what switched off is seen to be off.
        #expect(OverlayLogic.draws(still: false, wasResting: false, stale: false))
        #expect(OverlayLogic.draws(still: true, wasResting: false, stale: false))
        #expect(!OverlayLogic.draws(still: true, wasResting: true, stale: false))
        // A new car, outline or screen is drawn even at rest.
        #expect(OverlayLogic.draws(still: true, wasResting: true, stale: true))
    }

    @Test func fallingAsleepIsAChange() {
        var asleep = ReactionState()
        asleep.sleeping = true
        #expect(!OverlayLogic.settled(from: frame(), to: frame(reaction: asleep)))
        #expect(OverlayLogic.settled(from: frame(reaction: asleep), to: frame(reaction: asleep)))
    }

    // MARK: wheel spin

    @Test func wheelsTurnForwardWhenTheCarMovesAlongItsHeading() {
        let turn = OverlayLogic.signedTurn(0.3, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 2, y: 0), heading: 0)
        #expect(turn == 0.3)
    }

    @Test func wheelsTurnBackwardWhenTheCarBacksUp() {
        let turn = OverlayLogic.signedTurn(0.3, from: CGPoint(x: 0, y: 0), to: CGPoint(x: -2, y: 0), heading: 0)
        #expect(turn == -0.3)
        // Heading up the screen, moving down it.
        let down = OverlayLogic.signedTurn(0.3, from: CGPoint(x: 5, y: 9), to: CGPoint(x: 5, y: 7), heading: .pi / 2)
        #expect(down == -0.3)
    }

    @Test func aCarThatDidNotMoveKeepsItsWheelsTurningForward() {
        #expect(OverlayLogic.signedTurn(0.3, from: .zero, to: .zero, heading: 1) == 0.3)
    }

    // MARK: which screen runs the frames

    @Test func thePointersScreenRunsTheFrames() {
        let second = CGRect(x: 1440, y: 0, width: 1080, height: 1920)
        #expect(OverlayLogic.drivingScreen(for: second, among: [screen, second]) == 1)
        #expect(OverlayLogic.drivingScreen(for: screen, among: [screen, second]) == 0)
    }

    @Test func anUnknownScreenFallsBackToTheFirst() {
        let gone = CGRect(x: 5000, y: 0, width: 800, height: 600)
        #expect(OverlayLogic.drivingScreen(for: gone, among: [screen]) == 0)
        #expect(OverlayLogic.drivingScreen(for: gone, among: []) == nil)
    }

    // MARK: where the views go

    private func place(
        car: CGPoint, pointer: CGPoint?, beam: CGRect? = nil, isDot: Bool = true, covered: CGRect = .null
    ) -> OverlayLogic.Placement {
        OverlayLogic.place(
            car: car, pointer: pointer, beam: beam, isDot: isDot, covered: covered, screen: screen,
            reach: 138, room: 184, scale: 2)
    }

    @Test func theCarsViewHoldsTheCarAndItsGlows() {
        let car = CGPoint(x: 400, y: 300)
        let plan = place(car: car, pointer: CGPoint(x: 423, y: 300))
        #expect(plan.car.width == 184)
        #expect(plan.car.height == 184)
        #expect(plan.car.contains(CGRect(x: car.x - 69, y: car.y - 69, width: 138, height: 138)))
        #expect(plan.carLayers == .all)
        #expect(plan.beam.isNull)
    }

    @Test func theViewLeansTowardThePointer() {
        let plan = place(car: CGPoint(x: 400, y: 300), pointer: CGPoint(x: 700, y: 300))
        #expect(plan.car.midX > 400)
        #expect(plan.car.midY == 300)
    }

    @Test func theViewStaysPutWhileTheCarIsInsideIt() {
        let first = place(car: CGPoint(x: 400, y: 300), pointer: CGPoint(x: 423, y: 300))
        let next = place(car: CGPoint(x: 405, y: 303), pointer: CGPoint(x: 430, y: 300), covered: first.car)
        #expect(next.car == first.car)
    }

    @Test func theViewMovesWhenTheCarNearsItsEdge() {
        let first = place(car: CGPoint(x: 400, y: 300), pointer: CGPoint(x: 423, y: 300))
        let car = CGPoint(x: 460, y: 300)
        let next = place(car: car, pointer: CGPoint(x: 500, y: 300), covered: first.car)
        #expect(next.car != first.car)
        #expect(next.car.contains(CGRect(x: car.x - 69, y: car.y - 69, width: 138, height: 138)))
    }

    @Test func theViewSitsOnWholePixels() {
        let plan = place(car: CGPoint(x: 400.3, y: 300.7), pointer: CGPoint(x: 411.1, y: 302.9))
        #expect((plan.car.minX * 2).rounded() == plan.car.minX * 2)
        #expect((plan.car.minY * 2).rounded() == plan.car.minY * 2)
    }

    @Test func aCarOnAnotherScreenHasNoViewHere() {
        let plan = place(car: CGPoint(x: 2000, y: 300), pointer: nil)
        #expect(plan.car.isNull)
        #expect(plan.dot == nil)
        #expect(plan.glyph == nil)
    }

    @Test func aCarStraddlingTheEdgeIsDrawnHere() {
        let plan = place(car: CGPoint(x: 1470, y: 300), pointer: nil)
        #expect(!plan.car.isNull)
    }

    @Test func aBeamInsideTheCarsViewIsDrawnWithTheCar() {
        let plan = place(
            car: CGPoint(x: 400, y: 300), pointer: CGPoint(x: 440, y: 300),
            beam: CGRect(x: 410, y: 280, width: 50, height: 40))
        #expect(plan.carLayers == .all)
        #expect(plan.beam.isNull)
    }

    @Test func aBeamReachingOutsideGetsItsOwnView() {
        let beam = CGRect(x: 410, y: 280, width: 300, height: 40)
        let plan = place(car: CGPoint(x: 400, y: 300), pointer: CGPoint(x: 700, y: 300), beam: beam)
        #expect(plan.carLayers == .car)
        #expect(plan.beam.contains(beam))
        // On a coarse grid, so the view is not resized on every frame of a flash.
        #expect(plan.beam.minX.truncatingRemainder(dividingBy: 32) == 0)
        #expect(plan.beam.width.truncatingRemainder(dividingBy: 32) == 0)
    }

    @Test func aBeamIsCutOffAtTheScreensEdge() {
        let plan = place(
            car: CGPoint(x: 1300, y: 300), pointer: CGPoint(x: 1439, y: 300),
            beam: CGRect(x: 1310, y: 280, width: 400, height: 40))
        #expect(plan.beam.maxX == screen.maxX)
    }

    @Test func aBeamFromACarOnAnotherScreenStillShowsHere() {
        let plan = place(car: CGPoint(x: 1700, y: 300), pointer: nil, beam: CGRect(x: 1300, y: 280, width: 300, height: 40))
        #expect(plan.car.isNull)
        #expect(!plan.beam.isNull)
    }

    @Test func theDotIsDrawnWithTheCarWhenItIsInReach() {
        let pointer = CGPoint(x: 423, y: 300)
        let plan = place(car: CGPoint(x: 400, y: 300), pointer: pointer)
        #expect(plan.dot == pointer)
        #expect(plan.glyph == nil)
    }

    @Test func aPointerFarFromTheCarGetsTheGlyphLayer() {
        let pointer = CGPoint(x: 900, y: 600)
        let plan = place(car: CGPoint(x: 400, y: 300), pointer: pointer)
        #expect(plan.dot == nil)
        #expect(plan.glyph == pointer)
    }

    @Test func anIBeamOrHandIsAlwaysTheGlyphLayer() {
        let pointer = CGPoint(x: 423, y: 300)
        let plan = place(car: CGPoint(x: 400, y: 300), pointer: pointer, isDot: false)
        #expect(plan.dot == nil)
        #expect(plan.glyph == pointer)
    }

    @Test func aPointerOnAnotherScreenShowsNothingHere() {
        let plan = place(car: CGPoint(x: 400, y: 300), pointer: nil)
        #expect(plan.dot == nil)
        #expect(plan.glyph == nil)
    }

    // MARK: slow frames

    @Test func aRunOfSlowFramesIsReportedOnce() {
        var watch = SlowFrameWatch()
        var reports = 0
        for _ in 0..<29 where watch.note(0.012) { reports += 1 }
        #expect(reports == 0)
        let thirtieth = watch.note(0.012)
        #expect(thirtieth)
        for _ in 0..<100 where watch.note(0.02) { reports += 1 }
        #expect(reports == 0)
    }

    @Test func oneQuickFrameStartsTheCountAgain() {
        var watch = SlowFrameWatch()
        for _ in 0..<29 { _ = watch.note(0.012) }
        let quick = watch.note(0.002)
        #expect(!quick)
        var reports = 0
        for _ in 0..<29 where watch.note(0.012) { reports += 1 }
        #expect(reports == 0)
        let thirtieth = watch.note(0.012)
        #expect(thirtieth)
    }
}
