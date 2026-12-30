import CoreGraphics
import Metal
import MetalKit
import StanceCore
import simd

/// Draws a car as a small flat-shaded toy with an outline, glowing lamps, light on the ground
/// and smoke. One renderer serves any number of views.
@MainActor
public final class Renderer {
    private static let colorFormat = MTLPixelFormat.bgra8Unorm
    private static let depthFormat = MTLPixelFormat.depth32Float
    private static let sampleCount = 4
    /// 4 KB of sprites, the most `setVertexBytes` takes.
    private static let spriteLimit = 4096 / MemoryLayout<Sprite>.stride

    /// Set from the system appearance: a light line in dark mode.
    public var outline = OutlineTone.dark
    /// Stops the shakes the renderer adds for the rev and rumble effects.
    public var reduceMotion = false

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let bodyPipeline, outlinePipeline, spritePipeline, beamPipeline: MTLRenderPipelineState
    private let depthOn, depthOff: MTLDepthStencilState

    /// The car whose triangles are on the GPU.
    private var loaded: (parts: UnsafeRawPointer?, popups: UnsafeRawPointer?, spec: CarSpec, car: Car)?
    private var mesh: CarMesh?
    private var vertexBuffer: MTLBuffer?
    private var paint: (hex: CarSpec.Paint, paint: SIMD3<Float>, accent: SIMD3<Float>)?

    private var particles = ParticlePool()
    /// Particles owed, as emission is a rate and frames are short.
    private var owed = 0.0
    private var uniforms = Uniforms()
    /// Filled afresh for every draw.
    private var sprites = [Sprite](
        repeating: Sprite(at: .zero, radius: 0, color: .zero, alpha: 0, cover: 0), count: spriteLimit)
    private var offscreen: (width: Int, height: Int, color: MTLTexture, resolved: MTLTexture, depth: MTLTexture)?

    var particleCount: Int { particles.live.count }
    /// True while any smoke is still in the air.
    public var hasSmoke: Bool { !particles.live.isEmpty }

    public init?(device: MTLDevice) {
        // A failure here is a mistake in the shaders or their settings, so say what it was.
        func report<T>(_ make: () throws -> T) -> T? {
            do {
                return try make()
            } catch {
                fputs("renderer: \(error)\n", stderr)
                return nil
            }
        }
        guard let queue = device.makeCommandQueue(),
              let library = report({ try device.makeLibrary(source: shaderSource, options: nil) })
        else { return nil }
        self.device = device
        self.queue = queue

        let layout = MTLVertexDescriptor()
        for (index, offset) in [
            MemoryLayout<Vertex>.offset(of: \.position)!, MemoryLayout<Vertex>.offset(of: \.normal)!,
            MemoryLayout<Vertex>.offset(of: \.smooth)!,
        ].enumerated() {
            layout.attributes[index].format = .float4
            layout.attributes[index].offset = offset
            layout.attributes[index].bufferIndex = 0
        }
        layout.layouts[0].stride = MemoryLayout<Vertex>.stride

        func pipeline(_ vertex: String, _ fragment: String, solid: Bool) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = Self.sampleCount
            descriptor.depthAttachmentPixelFormat = Self.depthFormat
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = Self.colorFormat
            if solid {
                descriptor.vertexDescriptor = layout
            } else {
                // Premultiplied "over".
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.sourceAlphaBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return report { try device.makeRenderPipelineState(descriptor: descriptor) }
        }
        func depth(_ on: Bool) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = on ? .less : .always
            descriptor.isDepthWriteEnabled = on
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        guard let body = pipeline("body_vertex", "body_fragment", solid: true),
              let outline = pipeline("outline_vertex", "body_fragment", solid: true),
              let sprite = pipeline("sprite_vertex", "sprite_fragment", solid: false),
              let beam = pipeline("beam_vertex", "beam_fragment", solid: false),
              let depthOn = depth(true), let depthOff = depth(false)
        else { return nil }
        (bodyPipeline, outlinePipeline, spritePipeline, beamPipeline) = (body, outline, sprite, beam)
        (self.depthOn, self.depthOff) = (depthOn, depthOff)
    }

    /// Sets a view up to be drawn into by `draw`. The view only draws when its `draw()` is called.
    public func prepare(_ view: MTKView) {
        view.device = device
        view.colorPixelFormat = Self.colorFormat
        view.depthStencilPixelFormat = Self.depthFormat
        view.sampleCount = Self.sampleCount
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.layer?.isOpaque = false
    }

    /// Moves the smoke on by `dt` seconds and adds what the scene's effect gives off.
    /// Call once per frame, before drawing.
    public func update(_ s: FrameScene, dt: Double) {
        particles.step(dt: dt)
        guard dt > 0, !s.reaction.sleeping, s.reaction.effect != .none else {
            owed = 0
            return
        }
        let mesh = load(s.car)
        let rig = Rig(s, origin: .zero, reduceMotion: reduceMotion, into: &uniforms)
        let size = Double(rig.length)
        // Smoke drifts back from the car and up the screen.
        let back = SIMD2(-cos(s.pose.heading), -sin(s.pose.heading))

        let tires = s.reaction.effect == .wheelspin || s.reaction.effect == .spinOut
        owed += dt * (tires ? 44 : s.reaction.effect == .rev ? 18 : 7)
        while owed >= 1 {
            owed -= 1
            let source = tires
                ? rig.base.point(mesh.rearContacts[particles.live.count % 2])
                : rig.body.point(mesh.exhaust)
            let drift = SIMD2(particles.jitter(), particles.jitter())
            particles.emit(Particle(
                position: SIMD2(Double(source.x), Double(source.y)) + drift * size * 0.03,
                velocity: (back * (tires ? 0.5 : 0.9) + SIMD2(0, 0.35) + drift * 0.3) * size,
                life: (tires ? 0.75 : 0.5) * (1 + 0.25 * particles.jitter()),
                radius: tires ? (size * 0.07, size * 0.24) : (size * 0.04, size * 0.13),
                shade: tires ? 0.8 : 0.55, alpha: tires ? 0.55 : 0.45))
        }
    }

    /// The box, in screen points, that the light on the ground falls in; nil when no flash is lit.
    public func beamBounds(_ s: FrameScene) -> CGRect? {
        let mesh = load(s.car)
        let rig = Rig(s, origin: s.pose.position, reduceMotion: reduceMotion, into: &uniforms)
        return Beam(s, mesh: mesh, rig: rig, uniforms: uniforms, origin: s.pose.position)?
            .bounds.offsetBy(dx: s.pose.position.x, dy: s.pose.position.y)
    }

    /// Draws into `view`, whose middle shows the screen point `center` (the car's own position
    /// if nil). `dot` is the screen point to mark with the pointer's dot, if any.
    public func draw(
        _ s: FrameScene, in view: MTKView, center: CGPoint? = nil, layers: SceneLayers = .all,
        dot: CGPoint? = nil
    ) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        let scale = view.window?.backingScaleFactor ?? 1
        encode(s, with: encoder, size: view.bounds.size, scale: scale,
               center: center ?? s.pose.position, layers: layers, dot: dot)
        encoder.endEncoding()

        if (view.layer as? CAMetalLayer)?.presentsWithTransaction == true {
            // Shown together with this frame's layer moves.
            commands.commit()
            commands.waitUntilScheduled()
            drawable.present()
        } else {
            commands.present(drawable)
            commands.commit()
        }
    }

    /// Draws the scene off screen, `size` points around `center` (the car's own position if nil),
    /// and waits for the GPU. Nil if the GPU could not draw it. The texture is reused by the next
    /// call.
    @discardableResult
    public func render(
        _ s: FrameScene, size: CGSize, scale: CGFloat, center: CGPoint? = nil, layers: SceneLayers = .all,
        dot: CGPoint? = nil
    ) -> MTLTexture? {
        let width = max(Int((size.width * scale).rounded()), 1)
        let height = max(Int((size.height * scale).rounded()), 1)
        let target = textures(width: width, height: height)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target.color
        pass.colorAttachments[0].resolveTexture = target.resolved
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = target.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1

        guard let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else { return nil }
        encode(
            s, with: encoder, size: size, scale: scale, center: center ?? s.pose.position,
            layers: layers, dot: dot)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed ? target.resolved : nil
    }

    /// A picture of the scene, `size` points around `center` (the car's own position if nil).
    public func image(
        _ s: FrameScene, size: CGSize, scale: CGFloat, center: CGPoint? = nil, layers: SceneLayers = .all,
        dot: CGPoint? = nil
    ) -> CGImage {
        let width = max(Int((size.width * scale).rounded()), 1)
        let height = max(Int((size.height * scale).rounded()), 1)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        render(s, size: size, scale: scale, center: center, layers: layers, dot: dot)?.getBytes(
            &pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)

        let bitmap = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bitmap)!
        return context.makeImage()!
    }

    private func encode(
        _ s: FrameScene, with encoder: MTLRenderCommandEncoder, size: CGSize, scale: CGFloat,
        center: CGPoint, layers: SceneLayers, dot: CGPoint?
    ) {
        let mesh = load(s.car)
        let rig = Rig(s, origin: center, reduceMotion: reduceMotion, into: &uniforms)
        // The typing fade is applied to every pixel of the car, which is the same as fading the
        // whole picture, as the car's pixels do not overlap.
        let half = SIMD4(Float(size.width / 2), Float(size.height / 2), Float(s.pose.opacity), 0)

        if layers.contains(.beam),
           let beam = Beam(s, mesh: mesh, rig: rig, uniforms: uniforms, origin: center) {
            encoder.setRenderPipelineState(beamPipeline)
            encoder.setDepthStencilState(depthOff)
            for (color, brightness) in [(lightWhite, s.reaction.headlight), (lightAmber, s.reaction.amber)]
            where brightness > 0 {
                var light = beam.uniforms(color: color, brightness: brightness, viewSize: size)
                encoder.setVertexBytes(&light, length: MemoryLayout<BeamUniforms>.stride, index: 0)
                encoder.setFragmentBytes(&light, length: MemoryLayout<BeamUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        guard layers.contains(.car), let vertexBuffer else { return }

        setPalette(s)
        let tone: Float = outline == .dark ? 0.07 : 0.95
        // A line one pixel wide is too faint on a sharp display, so it is never under 0.7 pt.
        uniforms.outline = SIMD4(tone, tone, tone, Float(max(1 / scale, 0.7)))
        uniforms.light = SIMD4(simd_normalize(SIMD3<Float>(-0.35, 0.55, 0.75)), 0)
        uniforms.view = half
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setDepthStencilState(depthOn)
        encoder.setFrontFacing(.counterClockwise)

        encoder.setRenderPipelineState(outlinePipeline)
        encoder.setCullMode(.front)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.vertices.count)
        encoder.setRenderPipelineState(bodyPipeline)
        encoder.setCullMode(.back)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.vertices.count)

        // Smoke first, so the lamps shine through it.
        let live = particles.live
        let slots = uniforms
        let count = sprites.withUnsafeMutableBufferPointer { sprites in
            var count = 0
            for particle in live where count < sprites.count {
                let spent = particle.spent
                let fade = Float((1 - spent) * (1 - spent))
                sprites[count] = Sprite(
                    at: SIMD2(Float(particle.position.x - center.x), Float(particle.position.y - center.y)),
                    radius: Float(particle.radius.start + (particle.radius.end - particle.radius.start) * spent),
                    color: SIMD3(repeating: particle.shade), alpha: particle.alpha * fade, cover: 1)
                count += 1
            }
            count += glows(
                s, mesh: mesh, rig: rig, uniforms: slots,
                into: UnsafeMutableBufferPointer(rebasing: sprites[count...]))
            // The dot goes on top of everything.
            if let dot, count < sprites.count {
                sprites[count] = .dot(at: SIMD2(Float(dot.x - center.x), Float(dot.y - center.y)))
                count += 1
            }
            return count
        }
        guard count > 0 else { return }
        var view = half
        encoder.setRenderPipelineState(spritePipeline)
        encoder.setDepthStencilState(depthOff)
        encoder.setCullMode(.none)
        encoder.setVertexBytes(sprites, length: count * MemoryLayout<Sprite>.stride, index: 0)
        encoder.setVertexBytes(&view, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
    }

    /// Puts the car's triangles on the GPU, unless they are already there.
    private func load(_ car: Car) -> CarMesh {
        // A car's arrays keep their storage for as long as `loaded` holds the car, so the same
        // addresses mean the same body.
        let parts = car.body.parts.withUnsafeBytes { $0.baseAddress }
        let popups = car.body.popups.withUnsafeBytes { $0.baseAddress }
        if let loaded, let mesh, loaded.parts == parts, loaded.popups == popups, loaded.spec == car.spec,
            loaded.car.body.softTop == car.body.softTop
        {
            return mesh
        }
        let mesh = CarMesh(car)
        vertexBuffer = mesh.vertices.withUnsafeBytes {
            device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
        }
        loaded = (parts, popups, car.spec, car)
        self.mesh = mesh
        particles.removeAll()
        return mesh
    }

    private func setPalette(_ s: FrameScene) {
        if paint?.hex != s.paint {
            paint = (s.paint, rgb(s.paint.paint), rgb(s.paint.accent))
        }
        let awake = !s.reaction.sleeping
        func mix(_ off: SIMD3<Float>, _ on: SIMD3<Float>, _ level: Float) -> SIMD3<Float> {
            off + (on - off) * level
        }
        uniforms.set(.paint, paint!.paint)
        uniforms.set(.accent, paint!.accent)
        uniforms.set(.glass, [0.10, 0.14, 0.19])
        uniforms.set(.trim, [0.12, 0.12, 0.13])
        uniforms.set(.tire, [0.10, 0.10, 0.11])
        uniforms.set(.rim, s.car.spec.rimStyle == .steelie ? [0.56, 0.58, 0.61] : [0.84, 0.86, 0.89])
        uniforms.set(.rimGap, [0.17, 0.17, 0.19])

        // The lamps idle at a low glow and go dark when the car sleeps.
        let head = Float(max(awake ? 0.35 : 0, s.reaction.headlight))
        uniforms.set(.lightHead, mix([0.60, 0.60, 0.57], lightWhite, head), glow: head)
        let tail: Float = awake ? 0.45 : 0
        uniforms.set(.lightTail, mix([0.36, 0.05, 0.05], [1, 0.17, 0.11], tail), glow: tail)
        let amber = Float(max(s.reaction.amber, s.reaction.hazardLit ? 1 : 0))
        uniforms.set(.lightAmber, mix([0.60, 0.33, 0.06], lightAmber, amber), glow: amber)
    }

    private func textures(width: Int, height: Int) -> (color: MTLTexture, resolved: MTLTexture, depth: MTLTexture) {
        if let offscreen, offscreen.width == width, offscreen.height == height {
            return (offscreen.color, offscreen.resolved, offscreen.depth)
        }
        func texture(_ format: MTLPixelFormat, samples: Int) -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
                descriptor.storageMode = .private
            }
            return device.makeTexture(descriptor: descriptor)!
        }
        let made = (
            texture(Self.colorFormat, samples: Self.sampleCount), texture(Self.colorFormat, samples: 1),
            texture(Self.depthFormat, samples: Self.sampleCount))
        offscreen = (width, height, made.0, made.1, made.2)
        return made
    }
}

/// Six hex digits as a color. `CarSpec` has already checked them.
private func rgb(_ hex: String) -> SIMD3<Float> {
    let value = UInt32(hex, radix: 16) ?? 0
    return SIMD3(Float(value >> 16 & 0xFF), Float(value >> 8 & 0xFF), Float(value & 0xFF)) / 255
}
