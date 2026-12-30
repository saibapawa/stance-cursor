import AppKit
import MetalKit
import StanceCore
import StanceRender

/// One screen's share of the overlay: a clear, click-through panel that covers the screen, with
/// small Metal views in it that sit wherever the car and its light are.
@MainActor
private final class Surface: NSObject, MTKViewDelegate {
    let panel: NSPanel
    private let renderer: Renderer
    /// The car, with room to drive about in. Moving a view costs more than drawing in it, so it
    /// stays put until the car nears its edge.
    private let carView = MTKView()
    /// The light on the ground, for the rare flash that reaches outside the car's view.
    private let beamView = MTKView()
    private let glyph = PointerGlyph()
    private(set) var link: CADisplayLink?
    /// The part of the screen, in screen points, that the car's view covers.
    private var covered = CGRect.null
    /// What the view being drawn shows, while its `draw()` runs.
    private var drawing: (scene: FrameScene, center: CGPoint, layers: SceneLayers, dot: CGPoint?)?

    var frame: CGRect { panel.frame }

    init(screen: NSScreen, renderer: Renderer, target: Any, tick: Selector) {
        self.renderer = renderer
        panel = NSPanel(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        super.init()
        // Just under the screen saver: over full-screen apps, the Dock and menus.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.setFrame(screen.frame, display: false)

        let content = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        content.wantsLayer = true
        panel.contentView = content
        for view in [beamView, carView] {
            renderer.prepare(view)
            view.delegate = self
            view.isHidden = true
            content.addSubview(view)
        }
        let top = NSView(frame: content.bounds)
        top.wantsLayer = true
        top.layer?.addSublayer(glyph.layer)
        content.addSubview(top)
        panel.orderFrontRegardless()

        link = panel.displayLink(target: target, selector: tick)
        link?.isPaused = true
        link?.add(to: .main, forMode: .common)
    }

    func close() {
        link?.invalidate()
        link = nil
        panel.close()
    }

    /// Draws this screen's share of a frame. `pointer` is nil when the pointer is on another
    /// screen; `reach` is the side of the square around the car that its glows and smoke stay in,
    /// and `room` the side of the view it drives about in.
    func show(_ scene: FrameScene, beam: CGRect?, pointer: CGPoint?, reach: Double, room: Double) {
        if pointer != nil { glyph.look() }
        let plan = OverlayLogic.place(
            car: scene.pose.position, pointer: pointer, beam: beam, isDot: glyph.isDot, covered: covered,
            screen: frame, reach: reach, room: room, scale: panel.backingScaleFactor)
        covered = plan.car
        place(scene, in: beamView, layers: .beam, rect: plan.beam, dot: nil)
        place(scene, in: carView, layers: plan.carLayers, rect: plan.car, dot: plan.dot)
        if let p = plan.glyph {
            glyph.show(at: CGPoint(x: p.x - frame.minX, y: p.y - frame.minY), scale: panel.backingScaleFactor)
        } else {
            glyph.hide()
        }
    }

    /// Moves `view` over `rect` (in screen points) if it is elsewhere, and draws it; hides it if
    /// `rect` is null.
    private func place(_ scene: FrameScene, in view: MTKView, layers: SceneLayers, rect: CGRect, dot: CGPoint?) {
        guard !rect.isNull else {
            if !view.isHidden { view.isHidden = true }
            return
        }
        let local = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let moved = view.frame != local || view.isHidden
        if moved {
            view.frame = local
            view.isHidden = false
        }
        // A view's new place and its new picture must reach the screen in the same frame; a
        // picture alone is quicker sent on its own.
        if let layer = view.layer as? CAMetalLayer, layer.presentsWithTransaction != moved {
            layer.presentsWithTransaction = moved
        }
        drawing = (scene, CGPoint(x: rect.midX, y: rect.midY), layers, dot)
        view.draw()
        drawing = nil
    }

    func draw(in view: MTKView) {
        guard let drawing else { return }
        renderer.draw(
            drawing.scene, in: view, center: drawing.center, layers: drawing.layers, dot: drawing.dot)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}

/// Draws the car over everything, on every screen, and runs it: each frame it reads the mouse,
/// moves the car and draws it.
@MainActor
final class Overlay: NSObject {
    /// A scripted pointer for trying the car without touching the real one: the arrow stays, and
    /// the car follows a made-up pointer that loops, clicks and drags (`drive`) or sits (`still`).
    enum Demo: String {
        /// `tour` runs every reaction in turn on a 24 s loop, for recording showcase videos.
        case drive, still, tour
    }

    /// In car lengths: the square its glows and smoke stay in, and the view it drives about in.
    static let reachLengths = 3.0
    static let roomLengths = 4.0
    /// Frames per second while nothing moves.
    private static let restRate: Float = 15
    /// Frames per second while moving with smooth motion on, and with it off.
    private static let smoothRate: Float = 60
    private static let economyRate: Float = 30
    /// Frames between checks that the arrow is still hidden.
    private static let hideInterval = 6
    /// Frames between the slow checks: light or dark mode, Reduce Motion.
    private static let slowInterval = 30
    private static let wakeEvents: NSEvent.EventTypeMask = [
        .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]

    var demo: Demo?
    /// Whether the soft top starts folded away; kept up to date as double middle clicks change it.
    var topDown = false
    /// Told when a double middle click raises or lowers the soft top.
    var onTopChange: ((Bool) -> Void)?
    /// Where the tour loops, in global points (y up), and its half-width; nil centres it on the main screen.
    var tourCenter: CGPoint?
    var tourRadius = 230.0
    /// Keeps App Nap away while the car stands in for the pointer.
    private var activity: NSObjectProtocol?
    /// 60 frames a second while moving when on (at most, even on a faster display), 30 when off.
    var smoothMotion = true {
        didSet { setRate() }
    }
    /// Told of each sound as it starts.
    var onSound: ((SoundCue) -> Void)?

    private let renderer: Renderer
    private let sampler = InputSampler()
    private var follower = Follower(lengthPoints: 46)
    private var suspension: Suspension?
    private var reactor = Reactor()
    private var car: Car?
    private var paint: CarSpec.Paint?
    private var size = 46.0

    private var surfaces: [Surface] = []
    /// The screen the pointer is on; its display link drives the frames.
    private var driver: Surface?
    private var running = false

    private var lastTime = 0.0
    private var frames = 0
    private var demoTime = 0.0
    private var reduceMotion = false
    /// The last frame, to tell when nothing is moving.
    private var last: OverlayLogic.Frame?
    private var slowFrames = SlowFrameWatch()
    /// Nothing is moving, so frames come slowly until the mouse does something.
    private var resting = false
    /// Mouse event monitors, kept while the car runs; they only matter while resting.
    private var wakers: [Any] = []
    /// Something other than the car changed, so the next frame must be drawn.
    private var stale = true
    private var lastRawSpin = 0.0
    private var spin = 0.0

    /// Nil on a Mac without Metal.
    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let renderer = Renderer(device: device) else { return nil }
        self.renderer = renderer
        super.init()
    }

    /// Hides the arrow and shows `car`, `size` points long, in its place.
    func start(car: Car, paint: CarSpec.Paint, size: Double) {
        stop()
        self.size = size
        follower = Follower(lengthPoints: size)
        reactor = Reactor()
        reactor.topDown = topDown
        reactor.onTopChange = { [weak self] down in
            self?.topDown = down
            self?.onTopChange?(down)
        }
        setCar(car, paint: paint)
        last = nil
        slowFrames = SlowFrameWatch()
        lastTime = CACurrentMediaTime()
        running = true

        sampler.start()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        screensChanged()
        checkSlowThings()
        watchMouse()
        if demo == nil {
            // App Nap would slow the main thread's heartbeat and set off the hang watchdog.
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Drawing the car in place of the pointer")
            SystemPointer.hide()
        }
    }

    /// Takes the car away and gives the arrow back.
    func stop() {
        guard running else { return }
        running = false
        rest(false)
        wakers.forEach(NSEvent.removeMonitor)
        wakers = []
        NotificationCenter.default.removeObserver(
            self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        surfaces.forEach { $0.close() }
        surfaces = []
        driver = nil
        sampler.stop()
        SystemPointer.show()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// Fires a reaction from a key, waking the car if it rests.
    func trigger(_ action: KeyAction) {
        guard running else { return }
        reactor.trigger(action)
        rest(false)
        step()
    }

    func setCar(_ car: Car, paint: CarSpec.Paint) {
        self.car = car
        self.paint = paint
        suspension = Suspension(spec: car.spec)
        reactor.hasSoftTop = car.body.softTop != nil
        lastRawSpin = 0
        stale = true
    }

    @objc private func screensChanged() {
        guard running else { return }
        surfaces.forEach { $0.close() }
        surfaces = NSScreen.screens.map {
            Surface(screen: $0, renderer: renderer, target: self, tick: #selector(tick))
        }
        driver = nil
        let p = NSEvent.mouseLocation
        drive(from: MouseSample.screenFrame(containing: p, among: surfaces.map(\.frame), main: nil))
        stale = true
    }

    /// Lets the display link of the screen with this frame run the frames, at that screen's rate.
    private func drive(from screen: CGRect) {
        guard screen != driver?.frame,
              let index = OverlayLogic.drivingScreen(for: screen, among: surfaces.map(\.frame)),
              surfaces[index] !== driver
        else { return }
        let next = surfaces[index]
        driver?.link?.isPaused = true
        driver = next
        next.link?.isPaused = false
        setRate()
    }

    /// Slows the frames down while nothing moves; the mouse speeds them up again at once.
    private func rest(_ on: Bool) {
        guard on != resting else { return }
        resting = on
        setRate()
    }

    /// Has the mouse end a rest at once. Installed once while the car runs, as adding and
    /// removing monitors on every wake costs more than the events. Mouse events can be watched
    /// without any permission; keys cannot, so typing is noticed by the slow frames.
    private func watchMouse() {
        guard demo == nil, wakers.isEmpty else { return }
        let wake: (NSEvent) -> Void = { [weak self] event in self?.wake(event) }
        wakers = [
            NSEvent.addGlobalMonitorForEvents(matching: Self.wakeEvents, handler: wake),
            NSEvent.addLocalMonitorForEvents(matching: Self.wakeEvents) { wake($0); return $0 },
        ].compactMap { $0 }
    }

    private func setRate() {
        driver?.link?.preferredFrameRateRange = resting
            ? CAFrameRateRange(minimum: 8, maximum: Self.restRate, preferred: Self.restRate)
            : smoothMotion
                ? CAFrameRateRange(minimum: 30, maximum: Self.smoothRate, preferred: Self.smoothRate)
                : CAFrameRateRange(minimum: 24, maximum: Self.economyRate, preferred: Self.economyRate)
    }

    private func wake(_ event: NSEvent) {
        guard resting, running else { return }
        // A mouse pushed on against the screen's edge sends moves without moving the pointer.
        let moves: Set<NSEvent.EventType> = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if moves.contains(event.type), NSEvent.mouseLocation == last?.pointer { return }
        rest(false)
        step()
    }

    @objc private func tick(_ link: CADisplayLink) {
        step()
    }

    /// One frame: read the mouse, move the car, draw.
    private func step() {
        guard running, let car, let paint, let suspension else { return }
        let now = CACurrentMediaTime()
        // After a stall, the car does not leap.
        let dt = min(now - lastTime, 0.1)
        lastTime = now
        frames += 1
        // macOS can bring the arrow back when another app comes to the front.
        if demo == nil, frames % Self.hideInterval == 0 { SystemPointer.hide() }
        if frames % Self.slowInterval == 0 { checkSlowThings() }

        var m = sampler.sample()
        if let demo { script(demo, dt: dt, into: &m) }
        let sampled = CACurrentMediaTime()
        let bodyLength = Double(car.body.bounds.max.y - car.body.bounds.min.y)
        let pointsPerMeter = size / bodyLength

        let pose = follower.step(dt: dt, m)
        var motion = suspension.step(
            dt: dt, pose: pose, metersPerPoint: 1 / pointsPerMeter, reduceMotion: reduceMotion)
        let reaction = reactor.step(dt: dt, m, pose: pose, reduceMotion: reduceMotion)
        if let onSound { reaction.sounds.forEach(onSound) }

        // The suspension counts wheel turns from speed alone, so a car backing up needs its sign.
        let turned = motion.wheelSpin - lastRawSpin
        lastRawSpin = motion.wheelSpin
        spin += OverlayLogic.signedTurn(
            turned, from: last?.pose.position ?? pose.position, to: pose.position, heading: pose.heading)
        motion.wheelSpin = spin

        let scene = FrameScene(
            car: car, paint: paint, pose: pose, motion: motion, reaction: reaction,
            pointsPerMeter: pointsPerMeter)
        renderer.update(scene, dt: dt)
        let frame = OverlayLogic.Frame(pose: pose, motion: motion, reaction: reaction, pointer: m.p)
        let still = !renderer.hasSmoke && last.map { OverlayLogic.settled(from: $0, to: frame) } ?? false
        last = frame
        let logicDone = CACurrentMediaTime()

        drive(from: m.screen)
        if OverlayLogic.draws(still: still, wasResting: resting, stale: stale) {
            let beam = renderer.beamBounds(scene)
            for surface in surfaces {
                surface.show(
                    scene, beam: beam, pointer: surface === driver ? m.p : nil,
                    reach: size * Self.reachLengths, room: size * Self.roomLengths)
            }
            stale = false
        }
        rest(still)

        let end = CACurrentMediaTime()
        if slowFrames.note(end - now) {
            func ms(_ seconds: Double) -> String { String(format: "%.1f", seconds * 1000) }
            fputs(
                "overlay: \(SlowFrameWatch.run) frames in a row took over "
                    + "\(ms(SlowFrameWatch.limit)) ms; the last took \(ms(end - now)) ms "
                    + "(mouse \(ms(sampled - now)), car \(ms(logicDone - sampled)), "
                    + "drawing \(ms(end - logicDone)))\n", stderr)
        }
    }

    private func checkSlowThings() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        renderer.reduceMotion = reduceMotion
        // The wallpaper cannot be looked at without a permission, so the outline goes by the mode.
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let tone = dark ? OutlineTone.light : .dark
        if renderer.outline != tone {
            renderer.outline = tone
            stale = true
        }
    }

    /// Replaces what the mouse did with the demo's script.
    private func script(_ demo: Demo, dt: Double, into m: inout MouseSample) {
        let before = demoTime
        demoTime += dt
        func crossed(every period: Double, at offset: Double) -> Bool {
            ((demoTime - offset) / period).rounded(.down) > ((before - offset) / period).rounded(.down)
        }
        if demo == .tour {
            tour(before: before, into: &m)
            return
        }
        // Recordings frame the main screen, wherever the real pointer is.
        let main = NSScreen.screens.first?.frame ?? m.screen
        m.screen = main
        let center = CGPoint(x: main.midX, y: main.midY)
        let t = demo == .drive ? demoTime : 0
        m = MouseSample(
            p: CGPoint(x: center.x + 320 * cos(0.9 * t), y: center.y + 200 * sin(1.7 * t)),
            // Every 8 s: a left click, a right click, then a two-second drag.
            left: demo == .drive && (4..<6).contains(demoTime.truncatingRemainder(dividingBy: 8)),
            leftDowns: demo == .drive && (crossed(every: 8, at: 1) || crossed(every: 8, at: 4)) ? 1 : 0,
            rightDowns: demo == .drive && crossed(every: 8, at: 2.5) ? 1 : 0,
            screen: m.screen)
    }

    /// The showcase loop, centred on the main screen. Times in seconds within the 24 s loop:
    /// 0.2 rev, 3–8 drive, 8 headlights, 10 amber, 12–14 hazards drag, 15–16.5 wheelspin,
    /// 17.5 horn, 19–20.3 shake and spin out, then drive on.
    private func tour(before: Double, into m: inout MouseSample) {
        let period = 24.0
        // A 3 s lead-in parked at the start, so a recording can begin before the loop does.
        let lead = 3.0
        if before < lead, demoTime >= lead {
            fputs(String(format: "tour start %.3f\n", Date().timeIntervalSince1970), stderr)
        }
        let now = max(demoTime - lead, 0).truncatingRemainder(dividingBy: period)
        let then = before < lead ? -1 : (before - lead).truncatingRemainder(dividingBy: period)
        func at(_ s: Double) -> Bool { then < s && now >= s || (then >= 0 && now < then && s <= now) }
        let screen = NSScreen.screens.first?.frame ?? m.screen
        let c = tourCenter ?? CGPoint(x: screen.midX, y: screen.midY)
        let r = tourRadius
        func loop(_ t: Double) -> CGPoint {
            CGPoint(x: c.x + r * cos(0.8 * t), y: c.y + r * 0.48 * sin(1.6 * t))
        }
        var p: CGPoint
        switch now {
        case ..<3: p = loop(0)
        case ..<15: p = loop(now - 3)
        case ..<19: p = loop(12)
        case ..<20.3:
            let base = loop(12)
            p = CGPoint(x: base.x + max(r * 0.35, 60) * sin(2 * .pi * 4 * (now - 19)), y: base.y)
        default: p = loop(12 + (now - 20.3))
        }
        m = MouseSample(
            p: p,
            left: (12..<14).contains(now),
            leftDowns: at(8) || at(12) ? 1 : 0,
            rightDowns: at(10) ? 1 : 0,
            // Double middle clicks: the soft top folds away, then comes back up.
            otherDowns: at(21) || at(21.25) || at(23) || at(23.25) ? 1 : 0,
            scroll: (15..<16.5).contains(now) ? 2 : 0,
            volumeChanged: at(17.5),
            appLaunching: at(0.2),
            screen: screen)
    }
}
