import CoreGraphics
import Foundation
import ImageIO
import Metal
import StanceCore
import Testing
import UniformTypeIdentifiers

@testable import StanceRender

private let repo = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let snapshots = repo.appendingPathComponent("build/snapshots")

/// The default car length, in points.
private let length = 46.0
private let amberHue = 30.0...45.0

/// An image's pixels, read in points measured from its center, y up.
private struct Bitmap {
    struct Pixel {
        var r, g, b, a: Double

        /// 0...1, as seen over black.
        var brightness: Double { a * (0.3 * r + 0.6 * g + 0.1 * b) }
        /// Degrees, or nil for a gray or transparent pixel.
        var hue: Double? {
            let high = max(r, g, b), low = min(r, g, b)
            guard a > 0.1, high - low > 0.15 else { return nil }
            let d = high - low
            let h = high == r ? (g - b) / d : high == g ? 2 + (b - r) / d : 4 + (r - g) / d
            return (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        }
        var isAmber: Bool { hue.map(amberHue.contains) ?? false }
    }

    let width, height: Int
    let scale: Double
    private var bytes: [UInt8]

    init(_ image: CGImage, scale: Double) {
        width = image.width
        height = image.height
        self.scale = scale
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// Column and row, from the top left.
    func pixel(_ x: Int, _ y: Int) -> Pixel {
        let i = (y * width + x) * 4
        let a = Double(bytes[i + 3]) / 255
        guard a > 0 else { return Pixel(r: 0, g: 0, b: 0, a: 0) }
        return Pixel(
            r: min(Double(bytes[i]) / 255 / a, 1), g: min(Double(bytes[i + 1]) / 255 / a, 1),
            b: min(Double(bytes[i + 2]) / 255 / a, 1), a: a)
    }

    func point(_ x: Int, _ y: Int) -> CGPoint {
        CGPoint(
            x: (Double(x) + 0.5 - Double(width) / 2) / scale,
            y: (Double(height) / 2 - Double(y) - 0.5) / scale)
    }

    subscript(p: CGPoint) -> Pixel {
        let x = Int((p.x * scale + Double(width) / 2).rounded(.down))
        let y = Int((Double(height) / 2 - p.y * scale).rounded(.down))
        return pixel(min(max(x, 0), width - 1), min(max(y, 0), height - 1))
    }

    /// Every pixel with where it is.
    var all: [(at: CGPoint, pixel: Pixel)] {
        (0..<height).flatMap { y in (0..<width).map { x in (point(x, y), pixel(x, y)) } }
    }

    /// The box around the pixels that are at least half opaque, in points.
    var solidBounds: CGRect {
        all.filter { $0.pixel.a > 0.5 }.reduce(CGRect.null) {
            $0.union(CGRect(origin: $1.at, size: .zero))
        }
    }
}

@MainActor
private struct Stage {
    let renderer: Renderer
    let car: Car

    init(popups: Bool = false, rimStyle: String = "fiveSpoke") throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        renderer = try #require(Renderer(device: device))
        let name = "fixture-\(popups ? "popup" : "coupe")-\(rimStyle)"
        car = try FixtureCar.make(in: snapshots.appendingPathComponent(name), popups: popups, rimStyle: rimStyle)
    }

    func scene(heading: Double = 0, reaction: ReactionState = ReactionState()) -> FrameScene {
        let bodyLength = Double(car.body.bounds.max.y - car.body.bounds.min.y)
        return FrameScene(
            car: car, paint: car.spec.paints[0], pose: CarPose(position: .zero, heading: heading),
            motion: BodyMotion(), reaction: reaction, pointsPerMeter: length / bodyLength)
    }

    /// Renders 200 × 140 pt around the car at 2×, and keeps a PNG to look at.
    func shoot(
        _ scene: FrameScene, _ name: String, layers: SceneLayers = .all, scale: Double = 2
    ) throws -> Bitmap {
        let image = renderer.image(
            scene, size: CGSize(width: 200, height: 140), scale: scale, layers: layers)
        let url = snapshots.appendingPathComponent("\(name).png")
        let file = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, nil)
        #expect(CGImageDestinationFinalize(file))
        return Bitmap(image, scale: scale)
    }
}

/// A flash aimed 40 pt ahead of the nose of a car that faces right.
private let target = CGPoint(x: length / 2 + 40, y: 0)

private func flash(headlight: Double = 0, amber: Double = 0) -> ReactionState {
    var reaction = ReactionState()
    reaction.headlight = headlight
    reaction.amber = amber
    reaction.beamTarget = target
    return reaction
}

@MainActor @Suite struct RenderSnapshotTests {
    @Test func rendersSomething() throws {
        let stage = try Stage()
        let image = try stage.shoot(stage.scene(), "car-heading-0")

        let near = image.all.filter { hypot($0.at.x, $0.at.y) < 8 }
        #expect(near.filter { $0.pixel.a > 0.9 }.count > near.count / 2)
    }

    @Test func transparentBackground() throws {
        let stage = try Stage()
        let image = try stage.shoot(stage.scene(reaction: flash(headlight: 1)), "car-headlight")

        for (x, y) in [(0, 0), (image.width - 1, 0), (0, image.height - 1), (image.width - 1, image.height - 1)] {
            #expect(image.pixel(x, y).a == 0)
        }
    }

    @Test func headlightBeamHitsTarget() throws {
        let stage = try Stage()
        let scene = stage.scene(reaction: flash(headlight: 1))
        let beam = try stage.shoot(scene, "beam-headlight", layers: .beam)

        let peak = try #require(beam.all.map(\.pixel.brightness).max())
        #expect(peak > 0.5)
        let brightest = beam.all.filter { $0.pixel.brightness > 0.97 * peak }
        for spot in brightest {
            #expect(hypot(spot.at.x - target.x, spot.at.y - target.y) <= 4)
            // Warm white: no less red than blue.
            #expect(spot.pixel.r >= spot.pixel.b)
        }
        // The whole frame lights the same spot.
        let whole = try stage.shoot(scene, "car-headlight")
        #expect(whole[target].brightness > 0.5)
    }

    @Test func amberIsAmber() throws {
        let stage = try Stage()
        let image = try stage.shoot(stage.scene(reaction: flash(amber: 1)), "car-amber")

        let hue = try #require(image[target].hue)
        #expect(amberHue.contains(hue))
        #expect(image[target].a > 0.5)
    }

    @Test func noBeamWithoutAFlash() throws {
        let stage = try Stage()
        let image = try stage.shoot(stage.scene(), "beam-none", layers: .beam)

        #expect(image.all.allSatisfy { $0.pixel.a == 0 })
        #expect(stage.renderer.beamBounds(stage.scene()) == nil)
    }

    @Test func beamBoundsCoverTheBeam() throws {
        let stage = try Stage()
        let scene = stage.scene(reaction: flash(headlight: 1))
        let bounds = try #require(stage.renderer.beamBounds(scene))
        let beam = try stage.shoot(scene, "beam-headlight", layers: .beam)

        #expect(bounds.contains(target))
        for lit in beam.all where lit.pixel.a > 0.02 {
            #expect(bounds.contains(lit.at), "lit at \(lit.at), outside \(bounds)")
        }
    }

    @Test func hazardsLitShowsFourCorners() throws {
        let stage = try Stage()
        var reaction = ReactionState()
        reaction.hazardsOn = true
        let dark = try stage.shoot(stage.scene(reaction: reaction), "car-hazards-dark")
        reaction.hazardLit = true
        let lit = try stage.shoot(stage.scene(reaction: reaction), "car-hazards-lit")

        // The car faces right, so its corners fall in the four quarters around its middle.
        let middle = CGPoint(x: lit.solidBounds.midX, y: lit.solidBounds.midY)
        for (right, up) in [(true, true), (true, false), (false, true), (false, false)] {
            func amber(_ image: Bitmap) -> Int {
                image.all.filter {
                    ($0.at.x > middle.x) == right && ($0.at.y > middle.y) == up
                        && abs($0.at.x - middle.x) > length / 4 && $0.pixel.isAmber
                }.count
            }
            #expect(amber(lit) >= amber(dark) + 12, "corner right=\(right) up=\(up)")
        }
    }

    @Test func cameraAngleShowsSide() throws {
        let stage = try Stage()
        let side = try stage.shoot(stage.scene(), "car-heading-0").solidBounds

        #expect(side.width > side.height)
        #expect(abs(side.width - length) < 4)
        // From 35° up, the side shows the car's width shortened plus most of its height.
        let size = stage.car.body.bounds.max - stage.car.body.bounds.min
        let tilt = 35 * Double.pi / 180
        let tall = (Double(size.x) * sin(tilt) + Double(size.z) * cos(tilt)) * length / Double(size.y)
        #expect(abs(side.height - tall) < 4)

        // Driving up the screen, its length is shortened the same way.
        let away = try stage.shoot(stage.scene(heading: .pi / 2), "car-heading-90").solidBounds
        #expect(away.height < length * 0.85)
        #expect(away.height > away.width)
    }

    @Test func noseStaysOnThePointerLine() throws {
        let stage = try Stage()
        // The follower puts the pose half a length behind the pointer, so the nose's foot is there.
        for heading in [0, Double.pi / 2, -0.8, -2.35] {
            let image = try stage.shoot(stage.scene(heading: heading), "car-heading-\(Int(heading * 100))")
            let nose = CGPoint(x: cos(heading) * length / 2, y: sin(heading) * length / 2)
            let reach = image.all.filter { $0.pixel.a > 0.5 }
                .map { ($0.at.x * cos(heading) + $0.at.y * sin(heading)) }.max()
            #expect(abs(try #require(reach) - hypot(nose.x, nose.y)) < 7, "heading \(heading)")
        }
    }

    @Test func outlineFollowsTheTone() throws {
        let stage = try Stage()
        func edge(_ tone: OutlineTone) throws -> Double {
            stage.renderer.outline = tone
            let image = try stage.shoot(stage.scene(), "car-outline-\(tone)")
            // The topmost solid pixels of the middle columns are outline.
            let top = image.all.filter { abs($0.at.x) < 6 && $0.pixel.a > 0.9 }.map(\.at.y).max()
            return image[CGPoint(x: 0, y: try #require(top) - 0.1)].brightness
        }
        #expect(try edge(.dark) < 0.25)
        #expect(try edge(.light) > 0.75)
    }

    @Test func popupsRaiseTheLamps() throws {
        let stage = try Stage(popups: true)
        var reaction = ReactionState()
        let shut = try stage.shoot(stage.scene(heading: -0.8, reaction: reaction), "popup-shut")
        reaction.popupOpen = 1
        reaction.headlight = 0.5
        reaction.beamTarget = CGPoint(x: 30, y: -30)
        let open = try stage.shoot(stage.scene(heading: -0.8, reaction: reaction), "popup-open", layers: .car)

        func cream(_ image: Bitmap) -> Int {
            image.all.filter { $0.pixel.a > 0.9 && $0.pixel.brightness > 0.85 && $0.pixel.r >= $0.pixel.b }.count
        }
        #expect(cream(open) > cream(shut) + 8)
    }

    @Test func sleepingTurnsTheLightsOff() throws {
        let stage = try Stage()
        var reaction = ReactionState()
        let awake = try stage.shoot(stage.scene(heading: -2.35, reaction: reaction), "car-awake")
        reaction.sleeping = true
        let asleep = try stage.shoot(stage.scene(heading: -2.35, reaction: reaction), "car-asleep")

        func total(_ image: Bitmap) -> Double { image.all.map(\.pixel.brightness).reduce(0, +) }
        #expect(total(asleep) < total(awake))
    }

    @Test(arguments: ["fiveSpoke", "mesh", "sixSpoke", "steelie", "dish"])
    func everyRimStyleDraws(style: String) throws {
        let stage = try Stage(rimStyle: style)
        // Large, so the wheels can be looked at.
        var scene = stage.scene(heading: -0.5)
        scene.pointsPerMeter *= 3
        let image = stage.renderer.image(scene, size: CGSize(width: 200, height: 140), scale: 2)
        let url = snapshots.appendingPathComponent("rim-\(style).png")
        let file = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, nil)
        #expect(CGImageDestinationFinalize(file))
        #expect(Bitmap(image, scale: 2).solidBounds.width > 100)
    }

    @Test func typingFadeFadesTheCarButNotTheDot() throws {
        let stage = try Stage()
        var scene = stage.scene()
        scene.pose.opacity = 0.25
        let dot = CGPoint(x: 60, y: 30)
        let image = Bitmap(
            stage.renderer.image(scene, size: CGSize(width: 200, height: 140), scale: 2, dot: dot), scale: 2)

        #expect(abs(image[.zero].a - 0.25) < 0.03)
        // White in the middle, a dark rim, nothing beyond.
        #expect(image[dot].a > 0.98)
        #expect(image[dot].brightness > 0.95)
        let rim = image[CGPoint(x: dot.x + 3.9, y: dot.y)]
        #expect(rim.a > 0.9)
        #expect(rim.brightness < 0.2)
        #expect(image[CGPoint(x: dot.x + 6, y: dot.y)].a == 0)
    }

    @Test func smokeIsCappedAndFades() throws {
        let stage = try Stage()
        var reaction = ReactionState()
        reaction.effect = .wheelspin
        for frame in 0..<240 {
            reaction.effectTime = Double(frame) / 60
            stage.renderer.update(stage.scene(reaction: reaction), dt: 1.0 / 60)
        }
        #expect(stage.renderer.particleCount > 8)
        #expect(stage.renderer.particleCount <= 64)
        _ = try stage.shoot(stage.scene(reaction: reaction), "car-wheelspin")

        for _ in 0..<240 { stage.renderer.update(stage.scene(), dt: 1.0 / 60) }
        #expect(stage.renderer.particleCount == 0)
    }
}
