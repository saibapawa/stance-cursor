import CoreGraphics
import Foundation
import Metal
import QuartzCore
import StanceCore
import StanceRender

/// `--selftest`: drives every car with a scripted pointer through the real follower, suspension,
/// reactor and renderer, all off screen. It never reads, hides or moves the real pointer and opens
/// no window.
@MainActor
enum SelfTest {
    private nonisolated static let rate = 60
    private static let seconds = 20
    private static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    /// Pixels per point, as on a Retina display.
    private static let scale = 2.0
    /// The frame limit, as set by `STANCE_SELFTEST_FRAME_MS` for a shared virtual machine such
    /// as a CI runner, or nil on a real Mac.
    private static let sharedMachineLimit: Double? = {
        let raw = ProcessInfo.processInfo.environment["STANCE_SELFTEST_FRAME_MS"] ?? ""
        guard let ms = Double(raw), ms.isFinite, ms >= 4 else { return nil }
        return ms / 1000
    }()
    /// On a real Mac the slowest frame must take under 4 ms. A shared machine stalls now and
    /// then for reasons of its own, so there the 99th-percentile frame is held to its own limit.
    private static let frameLimit = sharedMachineLimit ?? 0.004
    /// The first frames of a car build its triangles and wake the GPU, so they are not timed.
    private static let warmUp = 10
    private static let beamLimit = 4.0
    /// How long after a click its light is looked at, while it is still bright.
    private static let beamWatch = 0.2
    /// Left and right clicks, by frame.
    private static let leftClicks = [1.0, 4.0, 17.5].map(frame)
    private static let rightClicks = [2.0, 5.0].map(frame)
    /// When the left button is held while the pointer moves.
    private static let drags = [(6.0, 7.0), (8.0, 10.3), (11.0, 14.7)].map { frame($0.0)..<frame($0.1) }

    private nonisolated static func frame(_ t: Double) -> Int { Int((t * Double(rate)).rounded()) }

    /// What the mouse does at frame `i`: a looping drive with clicks, drags, a scroll, a shake, an
    /// app launch, a volume change, and at the end a rest and a key press.
    private static func pointer(_ i: Int) -> MouseSample {
        let t = Double(min(i, frame(18.8))) / Double(rate)
        var p = CGPoint(x: screen.midX + 320 * cos(0.9 * t), y: screen.midY + 200 * sin(1.7 * t))
        if (frame(15.6)..<frame(16.8)).contains(i) { p.x += 60 * sin(2 * .pi * 6 * t) }
        let drag = drags.first { $0.contains(i) }
        return MouseSample(
            p: p, left: drag != nil,
            leftDowns: leftClicks.contains(i) || drag?.lowerBound == i ? 1 : 0,
            rightDowns: rightClicks.contains(i) ? 1 : 0,
            scroll: (frame(14.9)..<frame(15.2)).contains(i) ? 3 : 0,
            volumeChanged: i == frame(19), appLaunching: i == frame(18.2), typed: i == frame(19.5),
            screen: screen)
    }

    /// Runs the checks, printing one line for each per car. `folder` holds the cars to test; by
    /// default they are the app's own, or the repository's when run outside the app.
    static func run(cars folder: URL?) -> Bool {
        let files = FileManager.default
        // App data goes to STANCE_DIR or a throwaway folder, never to Application Support.
        let given = ProcessInfo.processInfo.environment["STANCE_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        let data = given.map { URL(fileURLWithPath: $0) }
            ?? files.temporaryDirectory.appendingPathComponent("stance-selftest-\(UUID().uuidString)")
        try? files.createDirectory(at: data.appendingPathComponent("Cars"), withIntermediateDirectories: true)
        defer { if given == nil { try? files.removeItem(at: data) } }

        let bundled = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.resourceURL?.appendingPathComponent("Cars")
            : URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Cars")
        let catalog = CarCatalog(
            roots: [folder ?? bundled, data.appendingPathComponent("Cars")].compactMap { $0 })
        let size = Settings.load(from: data.appendingPathComponent("settings.json")).size.points

        var checks = 0
        var failures = 0
        func report(_ ok: Bool, _ car: String, _ check: String, _ detail: String) {
            checks += 1
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL") \(car) \(check) \(detail)")
        }
        for broken in catalog.errors {
            report(false, broken.folder.lastPathComponent, "load", broken.message)
        }
        if catalog.cars.isEmpty { report(false, "-", "load", "no cars found") }
        if let device = MTLCreateSystemDefaultDevice() {
            for car in catalog.cars {
                test(car, device: device, size: size, report: report)
            }
        } else {
            report(false, "-", "render", "this Mac has no Metal")
        }
        print("self-test: \(catalog.cars.count) car(s), \(checks) check(s), \(failures) failed")
        return failures == 0
    }

    private static func test(
        _ car: Car, device: MTLDevice, size: Double, report: (Bool, String, String, String) -> Void
    ) {
        let id = car.spec.id
        // The second renderer looks at the light, so that the timed one keeps its textures.
        guard let renderer = Renderer(device: device), let probe = Renderer(device: device) else {
            report(false, id, "render", "the renderer could not be made")
            return
        }
        let dt = 1.0 / Double(rate)
        let follower = Follower(lengthPoints: size)
        let suspension = Suspension(spec: car.spec)
        let reactor = Reactor()
        let pointsPerMeter = size / Double(car.body.bounds.max.y - car.body.bounds.min.y)

        var lastPose: CarPose?
        var lastRawSpin = 0.0
        var spin = 0.0
        var covered = CGRect.null

        var badFrame: Int?
        var times: [Double] = []
        var undrawn = 0
        var click: (at: CGPoint, frame: Int)?
        var clicks = 0
        var seen = 0
        var worstMiss = 0.0
        var lit = false
        /// Blinks counted during each drag, and outside them all.
        var blinks = [Int](repeating: 0, count: drags.count)
        var strayBlinks = 0

        for i in 0..<frame(Double(seconds)) {
            let m = pointer(i)
            let pose = follower.step(dt: dt, m)
            var motion = suspension.step(
                dt: dt, pose: pose, metersPerPoint: 1 / pointsPerMeter, reduceMotion: false)
            let reaction = reactor.step(dt: dt, m, pose: pose, reduceMotion: false)
            // As the overlay does: a car backing up turns its wheels backwards.
            let turned = motion.wheelSpin - lastRawSpin
            lastRawSpin = motion.wheelSpin
            spin += OverlayLogic.signedTurn(
                turned, from: lastPose?.position ?? pose.position, to: pose.position, heading: pose.heading)
            motion.wheelSpin = spin
            lastPose = pose

            let numbers = [
                pose.position.x, pose.position.y, pose.heading, pose.speed, pose.accel, pose.turnRate,
                pose.scale, pose.opacity, motion.pitch, motion.roll, motion.heave, motion.steer,
                motion.wheelSpin, reaction.headlight, reaction.amber, reaction.popupOpen,
                reaction.effectTime,
            ]
            if badFrame == nil, !numbers.allSatisfy(\.isFinite) { badFrame = i }

            if reaction.hazardLit, !lit {
                if let drag = drags.firstIndex(where: { $0.contains(i) }) {
                    blinks[drag] += 1
                } else {
                    strayBlinks += 1
                }
            }
            lit = reaction.hazardLit

            let scene = FrameScene(
                car: car, paint: car.spec.paints[0], pose: pose, motion: motion, reaction: reaction,
                pointsPerMeter: pointsPerMeter)
            // One frame of the overlay's drawing, with its view layout, timed to the GPU's finish.
            let start = CACurrentMediaTime()
            renderer.update(scene, dt: dt)
            let plan = OverlayLogic.place(
                car: pose.position, pointer: m.p, beam: renderer.beamBounds(scene), isDot: true,
                covered: covered, screen: screen, reach: size * Overlay.reachLengths,
                room: size * Overlay.roomLengths, scale: scale)
            covered = plan.car
            for (rect, layers, dot) in [
                (plan.beam, SceneLayers.beam, nil), (plan.car, plan.carLayers, plan.dot),
            ] where !rect.isNull {
                let drawn = renderer.render(
                    scene, size: rect.size, scale: scale, center: CGPoint(x: rect.midX, y: rect.midY),
                    layers: layers, dot: dot)
                if drawn == nil { undrawn += 1 }
            }
            if i >= warmUp { times.append(CACurrentMediaTime() - start) }

            if m.leftDowns + m.rightDowns > 0 {
                clicks += 1
                click = (m.p, i)
            }
            if let click, Double(i - click.frame) * dt <= beamWatch {
                // A light that never shows counts as a miss.
                if let miss = miss(of: click.at, scene: scene, renderer: probe) {
                    worstMiss = max(worstMiss, miss)
                    if i == click.frame { seen += 1 }
                } else {
                    worstMiss = .infinity
                }
            }
        }

        report(
            badFrame == nil, id, "finite",
            badFrame.map { "not a finite number at frame \($0)" }
                ?? "pose, motion and reaction over \(frame(Double(seconds))) frames")

        report(
            seen == clicks && worstMiss <= beamLimit, id, "beam",
            "\(seen) of \(clicks) clicks lit, farthest bright spot "
                + String(format: "%.2f pt (limit %.0f)", worstMiss, beamLimit))

        times.sort()
        func ms(_ seconds: Double) -> String { String(format: "%.2f", seconds * 1000) }
        let judged = sharedMachineLimit == nil
            ? times.last ?? 0
            : times.isEmpty ? 0 : times[min(times.count - 1, times.count * 99 / 100)]
        let worst = times.last ?? 0
        report(
            undrawn == 0 && judged < frameLimit, id, "render",
            "worst \(ms(worst)) ms, "
                + (sharedMachineLimit == nil ? "" : "99th percentile \(ms(judged)) ms, ")
                + "median \(ms(times[times.count / 2])) ms over \(times.count) frames "
                + "after \(warmUp) warm-up frames (limit \(ms(frameLimit)))"
                + (undrawn == 0 ? "" : ", \(undrawn) not drawn"))

        // One blink as the drag starts, then one for each full period the button stays held.
        let expected = drags.map {
            Int((Double($0.count) * dt / (2 * ReactionTiming.hazardHalfPeriod)).rounded(.up))
        }
        report(
            blinks == expected && strayBlinks == 0, id, "hazards",
            "blinks \(blinks) for drags of \(drags.map { String(format: "%.1f s", Double($0.count) * dt) }), "
                + "expected \(expected), \(strayBlinks) outside a drag")
    }

    /// How far, in points, the brightest of the light on the ground is from `target`; nil when
    /// there is no light near it.
    private static func miss(of target: CGPoint, scene: FrameScene, renderer: Renderer) -> Double? {
        let side = 64.0
        let width = Int(side * scale)
        guard let texture = renderer.render(
            scene, size: CGSize(width: side, height: side), scale: scale, center: target, layers: .beam)
        else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * width * 4)
        texture.getBytes(
            &bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, width), mipmapLevel: 0)
        // Blue, green, red, alpha, premultiplied.
        let light = stride(from: 0, to: bytes.count, by: 4).map {
            0.1 * Double(bytes[$0]) + 0.6 * Double(bytes[$0 + 1]) + 0.3 * Double(bytes[$0 + 2])
        }
        guard let peak = light.max(), peak > 0 else { return nil }
        var farthest = 0.0
        for (index, value) in light.enumerated() where value > 0.97 * peak {
            let x = (Double(index % width) + 0.5) / scale - side / 2
            let y = side / 2 - (Double(index / width) + 0.5) / scale
            farthest = max(farthest, hypot(x, y))
        }
        return farthest
    }
}
