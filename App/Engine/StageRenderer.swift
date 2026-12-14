import Metal
import QuartzCore
import ShahidCore

/// What surrounds the picture on an output.
enum StageMode: String, Codable, CaseIterable, Sendable {
    case screen      // flat, head-locked screen
    case room        // virtual cinema
    case sphere360
    case sphere180
}

/// An image laid over the picture: subtitles, the status overlay, reminders.
struct StageOverlay {
    enum Anchor: Equatable {
        /// Centred, this far above the bottom (fraction of the height).
        case bottom(Float)
        case top(Float)
        case corner(HUDSettings.Corner)
    }

    var texture: any MTLTexture
    var anchor: Anchor
    var opacity: Float = 1
}

/// Everything needed to compose one output besides the processed frame.
struct StageScene {
    var mode: StageMode = .screen
    var setup = ScreenSetup()
    var view = ViewAngles()
    var room = RoomSetup()
    var environment: EnvironmentSpec = EnvironmentSpec.builtIn[0]
    var backdrop: (any MTLTexture)?
    var depth: (any MTLTexture)?
    var depthStrength: Float = 0
    /// Show 3D as red/cyan when the output has only one picture.
    var anaglyph = false
    var ambient: Float = 0
    /// Stabiliser shift and crop margin, in fractions of the frame.
    var shift = SIMD2<Float>()
    var margin: Float = 0
    var overlays: [StageOverlay] = []
    var time: Float = 0
    /// Average colour of the film, lights the room.
    var glow = SIMD4<Float>()
}

/// Draws the processed frame into a drawable or pixel buffer. Each user owns its own instance.
final class StageRenderer {
    private let core: MetalCore
    private var roomVertices: (any MTLBuffer)?
    private var roomCount = 0
    private var roomKey: (RoomSetup, Float)?

    init(core: MetalCore) {
        self.core = core
    }

    func encode(_ encoder: any MTLRenderCommandEncoder, frame: PictureProcessor.Output?,
                scene: StageScene, width: Float, height: Float) {
        let stereo = ScreenLayout.isSideBySideOutput(width: width, height: height)
        let eyes = stereo ? 2 : 1
        let eyeWidth = width / Float(eyes)

        if let frame {
            for eye in 0..<eyes {
                let origin = SIMD2<Float>(Float(eye) * eyeWidth, 0)
                let size = SIMD2<Float>(eyeWidth, height)
                switch scene.mode {
                case .screen: flat(encoder, frame, scene, eye: eye, stereo: stereo, origin: origin, size: size)
                case .room: room(encoder, frame, scene, eye: eye, stereo: stereo, origin: origin, size: size)
                case .sphere360: sphere(encoder, frame, scene, eye: eye, coverage: 1, origin: origin, size: size)
                case .sphere180: sphere(encoder, frame, scene, eye: eye, coverage: 0.5, origin: origin, size: size)
                }
            }
        }
        for eye in 0..<eyes {
            for overlay in scene.overlays {
                draw(encoder, overlay, origin: SIMD2(Float(eye) * eyeWidth, 0), size: SIMD2(eyeWidth, height),
                     drawable: SIMD2(width, height))
            }
        }
    }

    /// Part of the processed frame belonging to one eye, after stabiliser crop.
    private func crop(_ scene: StageScene, eye: Int) -> (SIMD2<Float>, SIMD2<Float>) {
        let c = scene.setup.layout.crop(eye: eye)
        let margin = scene.margin
        let origin = SIMD2(c.x + (margin - scene.shift.x) * c.width, c.y + (margin - scene.shift.y) * c.height)
        let size = SIMD2(c.width * (1 - 2 * margin), c.height * (1 - 2 * margin))
        return (origin, size)
    }

    private func flat(_ encoder: any MTLRenderCommandEncoder, _ frame: PictureProcessor.Output, _ scene: StageScene,
                      eye: Int, stereo: Bool, origin: SIMD2<Float>, size: SIMD2<Float>) {
        let placements = ScreenLayout.placements(
            videoWidth: Float(frame.width), videoHeight: Float(frame.height),
            drawableWidth: stereo ? size.x * 2 : size.x, drawableHeight: size.y, setup: scene.setup)
        guard eye < placements.count else { return }
        let placement = placements[eye]
        var u = StageUniforms()
        u.areaOrigin = origin
        u.areaSize = size
        u.destOrigin = SIMD2(placement.destination.x, placement.destination.y)
        u.destSize = SIMD2(placement.destination.width, placement.destination.height)
        let margin = scene.margin
        u.uvOrigin = SIMD2(placement.source.x + (margin - scene.shift.x) * placement.source.width,
                           placement.source.y + (margin - scene.shift.y) * placement.source.height)
        u.uvSize = SIMD2(placement.source.width, placement.source.height) * (1 - 2 * margin)
        u.ambient = scene.ambient
        if scene.depth != nil, scene.depthStrength > 0, stereo || scene.anaglyph {
            // About 2 % of the picture width at full strength.
            let shift = scene.depthStrength * 0.02
            u.disparity = stereo ? (eye == 0 ? shift : -shift) : shift
            u.anaglyph = stereo ? 0 : 1
        }
        encoder.setRenderPipelineState(core.compose)
        encoder.setFragmentTexture(frame.texture, index: 0)
        encoder.setFragmentTexture(frame.blurred, index: 1)
        encoder.setFragmentTexture(scene.depth ?? core.blank, index: 2)
        encoder.setFragmentBytes(&u, length: MemoryLayout<StageUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func room(_ encoder: any MTLRenderCommandEncoder, _ frame: PictureProcessor.Output, _ scene: StageScene,
                      eye: Int, stereo: Bool, origin: SIMD2<Float>, size: SIMD2<Float>) {
        let (uvOrigin, uvSize) = crop(scene, eye: eye)
        var aspect = Float(frame.width) * uvSize.x / max(Float(frame.height) * uvSize.y, 1)
        if scene.setup.layout == .sideBySide, aspect < 1.3 { aspect *= 2 }
        if scene.setup.layout == .topBottom, aspect > 2.6 { aspect /= 2 }
        if let ratio = scene.setup.aspect.ratio { aspect = ratio }

        let tanHalfFov: Float = 0.46   // close to the glasses' own field of view
        let environment = scene.environment
        let basis = scene.view.basis

        var sky = SkyUniforms()
        sky.basis0 = SIMD4(basis.0.x, basis.0.y, basis.0.z, 0)
        sky.basis1 = SIMD4(basis.1.x, basis.1.y, basis.1.z, 0)
        sky.basis2 = SIMD4(basis.2.x, basis.2.y, basis.2.z, 0)
        sky.top = vector(environment.top)
        sky.horizon = vector(environment.horizon)
        sky.ground = vector(environment.ground)
        sky.accent = vector(environment.accent)
        sky.glow = scene.glow
        sky.areaOrigin = origin
        sky.areaSize = size
        sky.tanHalfFov = tanHalfFov
        sky.time = scene.time
        sky.stars = environment.stars
        sky.mountains = environment.mountains
        sky.waves = environment.waves
        sky.grid = environment.grid
        sky.city = environment.city
        sky.backdrop = scene.backdrop == nil ? 0 : 1
        encoder.setRenderPipelineState(core.sky)
        encoder.setFragmentTexture(scene.backdrop ?? core.blank, index: 0)
        encoder.setFragmentBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        var setup = scene.room
        setup.showSeats = setup.showSeats && environment.seats
        if roomKey == nil || roomKey!.0 != setup || abs(roomKey!.1 - aspect) > 0.005 {
            let vertices = RoomMesh.build(setup: setup, aspect: aspect)
            roomCount = vertices.count
            roomVertices = vertices.withUnsafeBytes {
                core.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }
            roomKey = (setup, aspect)
        }
        guard let roomVertices else { return }

        // Each eye looks from its own position, 64 mm apart.
        var eyePosition = RoomMesh.eye
        if stereo { eyePosition += basis.0 * (eye == 0 ? -0.032 : 0.032) }
        let transform = Matrix4.perspective(tanHalfFovY: tanHalfFov, aspect: size.x / size.y, near: 0.1, far: 200)
            * scene.view.viewMatrix(eye: eyePosition)
        var mesh = MeshUniforms()
        mesh.column0 = transform.c0
        mesh.column1 = transform.c1
        mesh.column2 = transform.c2
        mesh.column3 = transform.c3
        mesh.glow = scene.glow
        mesh.uvOrigin = uvOrigin
        mesh.uvSize = uvSize

        encoder.setViewport(MTLViewport(originX: Double(origin.x), originY: Double(origin.y),
                                        width: Double(size.x), height: Double(size.y), znear: 0, zfar: 1))
        encoder.setScissorRect(MTLScissorRect(x: Int(origin.x), y: Int(origin.y),
                                              width: Int(size.x), height: Int(size.y)))
        encoder.setRenderPipelineState(core.mesh)
        encoder.setVertexBuffer(roomVertices, offset: 0, index: 0)
        encoder.setVertexBytes(&mesh, length: MemoryLayout<MeshUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&mesh, length: MemoryLayout<MeshUniforms>.stride, index: 1)
        encoder.setFragmentTexture(frame.texture, index: 0)
        encoder.setFragmentTexture(frame.blurred, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: roomCount)
        resetViewport(encoder, drawable: SIMD2(stereo ? size.x * 2 : size.x, size.y))
    }

    private func sphere(_ encoder: any MTLRenderCommandEncoder, _ frame: PictureProcessor.Output, _ scene: StageScene,
                        eye: Int, coverage: Float, origin: SIMD2<Float>, size: SIMD2<Float>) {
        let basis = scene.view.basis
        let (uvOrigin, uvSize) = crop(scene, eye: eye)
        var u = SphereUniforms()
        u.basis0 = SIMD4(basis.0.x, basis.0.y, basis.0.z, 0)
        u.basis1 = SIMD4(basis.1.x, basis.1.y, basis.1.z, 0)
        u.basis2 = SIMD4(basis.2.x, basis.2.y, basis.2.z, 0)
        u.areaOrigin = origin
        u.areaSize = size
        u.uvOrigin = uvOrigin
        u.uvSize = uvSize
        u.tanHalfFov = 0.75 / max(scene.setup.size, 0.3)   // the size slider zooms
        u.coverage = coverage
        encoder.setRenderPipelineState(core.sphere)
        encoder.setFragmentTexture(frame.texture, index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout<SphereUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func draw(_ encoder: any MTLRenderCommandEncoder, _ overlay: StageOverlay,
                      origin: SIMD2<Float>, size: SIMD2<Float>, drawable: SIMD2<Float>) {
        var width = Float(overlay.texture.width)
        var height = Float(overlay.texture.height)
        let limit = size.x * 0.94
        if width > limit {
            height *= limit / width
            width = limit
        }
        let margin = size.y * 0.035
        var x = origin.x + (size.x - width) / 2
        var y = origin.y
        switch overlay.anchor {
        case .bottom(let fraction): y += size.y - height - size.y * fraction
        case .top(let fraction): y += size.y * fraction
        case .corner(let corner):
            x = origin.x + (corner == .topLeft || corner == .bottomLeft ? margin : size.x - width - margin)
            y += corner == .topLeft || corner == .topRight ? margin : size.y - height - margin
        }
        var u = OverlayUniforms()
        u.rect = SIMD4(x.rounded(), y.rounded(), width, height)
        u.drawable = drawable
        u.opacity = overlay.opacity
        encoder.setRenderPipelineState(core.overlay)
        encoder.setVertexBytes(&u, length: MemoryLayout<OverlayUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout<OverlayUniforms>.stride, index: 0)
        encoder.setFragmentTexture(overlay.texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func resetViewport(_ encoder: any MTLRenderCommandEncoder, drawable: SIMD2<Float>) {
        encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(drawable.x),
                                        height: Double(drawable.y), znear: 0, zfar: 1))
        encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: Int(drawable.x), height: Int(drawable.y)))
    }

    private func vector(_ colour: RGB) -> SIMD4<Float> { SIMD4(colour.r, colour.g, colour.b, 1) }
}
