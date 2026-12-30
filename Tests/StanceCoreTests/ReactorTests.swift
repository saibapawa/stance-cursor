import Foundation
import Testing
@testable import StanceCore

private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let frame = 1.0 / 60
private let home = CGPoint(x: 700, y: 450)

private func sample(_ p: CGPoint = home, left: Bool = false, right: Bool = false,
                    leftDowns: Int = 0, rightDowns: Int = 0, scroll: CGFloat = 0,
                    volume: Bool = false, launching: Bool = false, typed: Bool = false) -> MouseSample {
    MouseSample(p: p, left: left, right: right, leftDowns: leftDowns, rightDowns: rightDowns,
                scroll: scroll, volumeChanged: volume, appLaunching: launching, typed: typed, screen: screen)
}

private let leftPress = sample(left: true, leftDowns: 1)
private let rightPress = sample(right: true, rightDowns: 1)

private extension Reactor {
    @discardableResult
    func step(_ m: MouseSample = sample(), dt: Double = frame, reduceMotion: Bool = false) -> ReactionState {
        step(dt: dt, m, pose: CarPose(position: m.p, heading: 0), reduceMotion: reduceMotion)
    }

    /// Steps for `seconds`, taking the sample from `input` (time in seconds).
    @discardableResult
    func run(_ seconds: Double, reduceMotion: Bool = false,
             _ input: (Double) -> MouseSample = { _ in sample() }) -> [ReactionState] {
        (1...Int((seconds / frame).rounded())).map {
            step(input(Double($0) * frame), reduceMotion: reduceMotion)
        }
    }
}

private func sounds(_ states: [ReactionState]) -> [SoundCue] { states.flatMap(\.sounds) }

/// A left-right zigzag around `home`, each run `width` points long and `runTime` seconds.
private func shake(width: Double, runTime: Double) -> (Double) -> MouseSample {
    { t in
        let phase = (t / runTime).truncatingRemainder(dividingBy: 2)
        return sample(CGPoint(x: home.x + width * (phase < 1 ? phase : 2 - phase), y: home.y))
    }
}

private var fast: (Double) -> MouseSample { shake(width: 200, runTime: 0.1) }
private var slow: (Double) -> MouseSample { shake(width: 60, runTime: 0.2) }

@Test func leftDownFlashesSameFrame() {
    let state = Reactor().step(leftPress)
    #expect(state.headlight == 1)
    #expect(state.amber == 0)
    #expect(state.beamTarget == home)
}

@Test func rightDownIsAmber() {
    let state = Reactor().step(rightPress)
    #expect(state.amber == 1)
    #expect(state.headlight == 0)
    #expect(state.beamTarget == home)
}

@Test func bothButtonsFireBothLights() {
    let state = Reactor().step(sample(left: true, right: true, leftDowns: 1, rightDowns: 1))
    #expect(state.headlight == 1 && state.amber == 1)
}

@Test func flashDecays() {
    let reactor = Reactor()
    reactor.step(leftPress)
    // The pointer leaving does not move the beam off the clicked spot.
    let states = reactor.run(0.5) { _ in sample(CGPoint(x: 900, y: 450)) }
    #expect(states[0].beamTarget == home)
    #expect(zip(states, states.dropFirst()).allSatisfy { $1.headlight <= $0.headlight })
    #expect(states.last!.headlight < 0.05)
    #expect(states.last!.beamTarget == nil)
}

@Test func reduceMotionFadesLinearly() {
    let plain = Reactor(), curved = Reactor()
    plain.step(leftPress, reduceMotion: true)
    curved.step(leftPress)
    #expect(abs(plain.step(dt: 0.225, reduceMotion: true).headlight - 0.5) < 1e-9)
    #expect(curved.step(dt: 0.225).headlight < 0.4)
    #expect(plain.step(dt: 0.23, reduceMotion: true).headlight == 0)
}

/// Review Focus 4.
@Test func doubleClickRestartsNotStacks() {
    let reactor = Reactor()
    reactor.step(leftPress)
    let between = reactor.run(0.15)
    #expect(between.last!.headlight < 1)
    #expect(reactor.step(leftPress).headlight == 1)
}

/// Review Focus 4.
@Test func rightHoldNoHazards() {
    let reactor = Reactor()
    reactor.step(rightPress)
    let states = reactor.run(1) { sample(CGPoint(x: home.x + 200 * $0, y: home.y), right: true) }
    #expect(states.allSatisfy { !$0.hazardsOn && !$0.hazardLit })
    #expect(!sounds(states).contains(.hazardTick))
}

/// Review Focus 4.
@Test func smallWiggleStillAClick() {
    let reactor = Reactor()
    reactor.step(leftPress)
    let states = reactor.run(1) { _ in sample(CGPoint(x: home.x + 3, y: home.y + 4), left: true) }
    #expect(states.allSatisfy { !$0.hazardsOn })
}

@Test func dragBlinksUntilRelease() {
    let reactor = Reactor()
    reactor.step(leftPress)
    let dragged = sample(CGPoint(x: home.x + 7, y: home.y), left: true)
    let start = reactor.step(dragged)
    #expect(start.hazardsOn && start.hazardLit)
    #expect(start.sounds == [.hazardTick])

    func after(_ seconds: Double) -> ReactionState { reactor.step(dragged, dt: seconds) }
    #expect(after(0.32).hazardLit)
    let dark = after(0.02)
    #expect(dark.hazardsOn && !dark.hazardLit && dark.sounds == [])
    #expect(!after(0.31).hazardLit)
    let relit = after(0.02)
    #expect(relit.hazardLit && relit.sounds == [.hazardTick])

    // Back at the press point the drag is still on; only release ends it.
    #expect(reactor.step(sample(left: true)).hazardsOn)
    let released = reactor.step()
    #expect(!released.hazardsOn && !released.hazardLit)
    #expect(sounds(reactor.run(1)) == [])
}

@Test func scrollWheelspin() {
    let reactor = Reactor()
    var states = [reactor.step(sample(scroll: 3))]
    #expect(states[0].effect == .wheelspin)
    #expect(states[0].effectTime == 0)
    states += reactor.run(0.5) { _ in sample(scroll: 3) }
    states += reactor.run(0.55)
    #expect(states.last!.effect == .wheelspin)
    #expect(abs(states.last!.effectTime - 1.05) < 0.02)
    #expect(reactor.run(0.1).last!.effect == .none)
    #expect(sounds(states) == [.squeal])
}

@Test func volumeHorn() {
    #expect(Reactor().step(sample(volume: true)).sounds == [.horn])
}

@Test func launchRev() {
    let reactor = Reactor()
    let start = reactor.step(sample(launching: true))
    #expect(start.effect == .rev)
    #expect(start.sounds == [.rev])
    #expect(reactor.run(0.75).last!.effect == .rev)
    #expect(reactor.run(0.1).last!.effect == .none)
}

@Test func fastShakeSpinsOut() {
    let reactor = Reactor()
    let states = reactor.run(1.3, fast)
    #expect(states.contains { $0.effect == .spinOut })
    #expect(!states.contains { $0.effect == .rumble })
    #expect(sounds(states) == [.squeal])
}

@Test func slowShakeRumbles() {
    let states = Reactor().run(1.3, slow)
    #expect(states.contains { $0.effect == .rumble })
    #expect(!states.contains { $0.effect == .spinOut })
    #expect(sounds(states) == [])
}

@Test func shortRunsAreNotAShake() {
    let states = Reactor().run(2, shake(width: 12, runTime: 0.05))
    #expect(states.allSatisfy { $0.effect == .none })
}

@Test func lazyReversalsAreNotAShake() {
    // Five reversals take longer than the 1.3 s window.
    let states = Reactor().run(4, shake(width: 100, runTime: 0.4))
    #expect(states.allSatisfy { $0.effect == .none })
}

@Test func shakeCoolsDownForThreeSeconds() {
    let states = Reactor().run(5, fast)
    let starts = states.indices.filter {
        states[$0].effect == .spinOut && (states[$0].effectTime == 0)
    }
    #expect(starts.count == 2)
    #expect(Double(starts[1] - starts[0]) * frame >= 3 - 1e-9)
    #expect(states[starts[0] + Int(0.85 / frame)].effect == .spinOut)
    #expect(states[starts[0] + Int(0.95 / frame)].effect == .none)
}

/// Time spent resting is not part of the next run.
@Test(arguments: [(200.0, 0.3), (-60.0, 0.6)])
func shakeAfterRestStillSpinsOut(distance: Double, duration: Double) {
    let reactor = Reactor()
    // One move that ends at `home`, then a rest.
    reactor.step(sample(CGPoint(x: home.x - distance, y: home.y)))
    reactor.run(duration) { sample(CGPoint(x: home.x - distance * (1 - $0 / duration), y: home.y)) }
    reactor.run(10)
    // 1300 pt/s, not far above the spin-out speed.
    let states = reactor.run(1.3, shake(width: 130, runTime: 0.1))
    #expect(states.contains { $0.effect == .spinOut })
    #expect(!states.contains { $0.effect == .rumble })
    #expect(sounds(states) == [.squeal])
}

@Test func spinOutInterruptsScrollAndBlocksRev() {
    let reactor = Reactor()
    reactor.step(sample(scroll: 1))
    let states = reactor.run(0.8) { t in
        var m = fast(t)
        m.scroll = 1
        m.appLaunching = true
        return m
    }
    #expect(states.last!.effect == .spinOut)
    #expect(!sounds(states).contains(.rev))
}

@Test func rumbleInterruptsScroll() {
    let states = Reactor().run(1.3) { t in
        var m = slow(t)
        m.scroll = 1
        return m
    }
    #expect(states.first!.effect == .wheelspin)
    #expect(states.last!.effect == .rumble)
}

@Test func launchRevRightAfterClick() {
    let reactor = Reactor()
    reactor.step(leftPress)
    reactor.run(0.1)
    let launch = reactor.step(sample(launching: true))
    #expect(launch.headlight > 0)
    #expect(launch.effect == .rev)
    #expect(launch.sounds == [.rev])
}

@Test func clickDoesNotCancelRev() {
    let reactor = Reactor()
    reactor.step(sample(launching: true))
    let click = reactor.step(leftPress)
    #expect(click.headlight == 1 && click.effect == .rev)
}

@Test func clicksAndDragsLeaveScrollAlone() {
    let reactor = Reactor()
    reactor.step(sample(scroll: 1))
    #expect(reactor.step(leftPress).effect == .wheelspin)

    let dragging = Reactor()
    dragging.step(leftPress)
    let state = dragging.step(sample(CGPoint(x: home.x + 50, y: home.y), left: true, scroll: 1))
    #expect(state.hazardsOn && state.effect == .wheelspin)
}

@Test func scrollInterruptsRev() {
    let reactor = Reactor()
    reactor.step(sample(launching: true))
    #expect(reactor.step(sample(scroll: 1)).effect == .wheelspin)
}

@Test func sleepsAfter40s() {
    let reactor = Reactor()
    reactor.step()
    #expect(!reactor.step(dt: 39.9).sleeping)
    #expect(reactor.step(dt: 0.2).sleeping)
}

@Test(arguments: [
    sample(CGPoint(x: home.x + 1, y: home.y)), leftPress, sample(left: true),
    sample(scroll: 1), sample(typed: true),
])
func wakesOnMove(input: MouseSample) {
    let reactor = Reactor()
    reactor.step()
    reactor.step(dt: 41)
    #expect(!reactor.step(input).sleeping)
    #expect(!reactor.step(dt: 39).sleeping)
}

@Test func noEffectsStartWhileSleeping() {
    let reactor = Reactor()
    reactor.step()
    reactor.step(dt: 41)
    let state = reactor.step(sample(launching: true))
    #expect(state.sleeping && state.effect == .none && state.sounds == [])
}

@Test func reduceMotionDropsSpin() {
    let spin = Reactor().run(1.3, reduceMotion: true, fast)
    #expect(spin.allSatisfy { $0.effect == .none && $0.effectTime == 0 })
    #expect(sounds(spin) == [.squeal])

    let scroll = Reactor().step(sample(scroll: 1), reduceMotion: true)
    #expect(scroll.effect == .none && scroll.sounds == [.squeal])

    #expect(Reactor().step(sample(launching: true), reduceMotion: true).effect == .rev)
    #expect(Reactor().run(1.3, reduceMotion: true, slow).contains { $0.effect == .rumble })
}

@Test func popupsOpenOnLeftAndClose() {
    let reactor = Reactor()
    let first = reactor.step(leftPress)
    #expect(first.sounds == [.popup])
    #expect(first.popupOpen > 0 && first.popupOpen < 0.1)
    #expect(abs(reactor.run(0.1).last!.popupOpen - 0.5) < 0.1)
    #expect(reactor.run(0.2).last!.popupOpen == 1)
    // A second click restarts the 1.5 s without another sound.
    #expect(reactor.step(leftPress).sounds == [])
    #expect(reactor.run(1.45).last!.popupOpen == 1)
    let closing = reactor.run(0.4)
    #expect(closing.last!.popupOpen == 0)
    #expect(reactor.step(leftPress).sounds == [.popup])
}

@Test func rightClickLeavesPopupsShut() {
    #expect(Reactor().step(rightPress).popupOpen == 0)
}

// MARK: Soft top

private func middle(_ downs: Int = 1) -> MouseSample {
    MouseSample(p: home, other: true, otherDowns: downs, screen: screen)
}

private func roadster() -> Reactor {
    let reactor = Reactor()
    reactor.hasSoftTop = true
    return reactor
}

@Test func doubleMiddleClickFoldsTheTopAndAgainRaisesIt() {
    let reactor = roadster()
    var changes: [Bool] = []
    reactor.onTopChange = { changes.append($0) }
    reactor.step(middle())
    reactor.run(0.2)
    let fold = reactor.step(middle())
    #expect(reactor.topDown)
    #expect(fold.sounds == [.softTop])
    let folded = reactor.run(ReactionTiming.topTravel + 0.05)
    #expect(folded.last?.topFold == 1)
    #expect(folded.map(\.topFold) == folded.map(\.topFold).sorted())

    reactor.step(middle())
    reactor.run(0.1)
    reactor.step(middle())
    #expect(!reactor.topDown)
    #expect(reactor.run(ReactionTiming.topTravel + 0.05).last?.topFold == 0)
    #expect(changes == [true, false])
}

@Test func slowMiddleClicksDoNothing() {
    let reactor = roadster()
    reactor.step(middle())
    reactor.run(ReactionTiming.doubleClick + 0.1)
    let state = reactor.step(middle())
    #expect(!reactor.topDown)
    #expect(state.sounds.isEmpty)
    #expect(reactor.run(1).allSatisfy { $0.topFold == 0 })
}

@Test func twoPressesInOneFrameCountAsADoubleClick() {
    let reactor = roadster()
    reactor.step(middle(2))
    #expect(reactor.topDown)
}

@Test func aThirdClickStartsANewPair() {
    let reactor = roadster()
    reactor.step(middle())
    reactor.step(middle())
    reactor.step(middle())
    #expect(reactor.topDown)
}

@Test func carWithoutATopIgnoresMiddleClicks() {
    let reactor = Reactor()
    let state = reactor.step(middle(2))
    #expect(!reactor.topDown)
    #expect(state.topFold == 0)
    #expect(state.sounds.isEmpty)
}

@Test func reduceMotionFoldsAtOnce() {
    let reactor = roadster()
    #expect(reactor.step(middle(2), reduceMotion: true).topFold == 1)
}

@Test func topSavedDownStartsFolded() {
    let reactor = roadster()
    reactor.topDown = true
    #expect(reactor.step().topFold == 1)
}

// MARK: Keys

@Test func headlightKeyFlashesTheHeadlightsAtThePointer() {
    let reactor = Reactor()
    reactor.trigger(.headlights)
    let state = reactor.step()
    #expect(state.headlight > 0.9 && state.amber == 0 && state.beamTarget == home)
    #expect(reactor.step().headlight < state.headlight)
}

@Test func amberKeyFlashesAmber() {
    let reactor = Reactor()
    reactor.trigger(.amber)
    let state = reactor.step()
    #expect(state.amber > 0.9 && state.headlight == 0)
}

@Test func aKeyFiresOnceOnly() {
    let reactor = Reactor()
    reactor.trigger(.horn)
    #expect(reactor.step().sounds.contains(.horn))
    #expect(!reactor.step().sounds.contains(.horn))
}

@Test func hazardKeyLeavesThemOnUntilPressedAgain() {
    let reactor = Reactor()
    reactor.trigger(.hazards)
    let on = reactor.run(2)
    let allOn = on.allSatisfy { $0.hazardsOn }
    let blinks = on.contains { $0.hazardLit } && on.contains { !$0.hazardLit }
    #expect(allOn && blinks)
    reactor.trigger(.hazards)
    #expect(!reactor.step().hazardsOn)
}

@Test func wheelspinAndSpinOutKeysStartTheirEffects() {
    let reactor = Reactor()
    reactor.trigger(.wheelspin)
    let spin = reactor.step()
    #expect(spin.effect == .wheelspin && spin.sounds.contains(.squeal))
    reactor.trigger(.spinOut)
    #expect(reactor.step().effect == .spinOut)
    reactor.run(ReactionTiming.spinOut + 0.1)
    #expect(reactor.step().effect == .none)
}

@Test func softTopKeySwitchesTheTopAtOnce() {
    let reactor = roadster()
    var changes: [Bool] = []
    reactor.onTopChange = { changes.append($0) }
    reactor.trigger(.softTop)
    #expect(reactor.step().sounds == [.softTop])
    reactor.trigger(.softTop)
    reactor.step()
    #expect(changes == [true, false])
}

@Test func softTopKeyDoesNothingWithoutATop() {
    let reactor = Reactor()
    reactor.trigger(.softTop)
    #expect(reactor.step().sounds.isEmpty)
    #expect(!reactor.topDown)
}

@Test func aKeyWakesASleepingCar() {
    let reactor = Reactor()
    #expect(reactor.run(41).last?.sleeping == true)
    reactor.trigger(.wheelspin)
    let state = reactor.step()
    #expect(!state.sleeping && state.effect == .wheelspin)
}
