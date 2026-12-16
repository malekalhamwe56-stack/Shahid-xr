import CoreVideo
import MetalKit
import QuartzCore
import ShahidCore
import UIKit

/// Processes each new frame once, however many views show it.
@MainActor
final class RenderHub {
    static let shared: RenderHub? = MetalCore.shared.map { RenderHub(core: $0) }

    private struct Key: Equatable {
        var serial: Int
        var settings: ColorSettings
        var compare: CompareMode
        var rotation: UInt32
        var revision: Int
    }

    let core: MetalCore
    private let processor: PictureProcessor
    private var cache: CVMetalTextureCache?
    private var key: Key?
    private(set) var shift = SIMD2<Float>()

    #if DEBUG
    /// Read by the simulator smoke test.
    static var videoFramesDrawn = 0
    #endif

    private init(core: MetalCore) {
        self.core = core
        processor = PictureProcessor(core: core)
    }

    /// Processes the current video frame if it, or a setting, changed.
    func videoFrame(_ buffer: any MTLCommandBuffer, app: AppState) -> PictureProcessor.Output? {
        let plan = app.performance.plan
        app.player.frames.setEnhancement(app.intelligence.enhancement(plan))
        guard let frame = app.player.frames.frame(playing: app.player.isPlaying) else { return nil }

        var settings = app.intelligence.adjusted(app.enhance.settings)
        settings = PerformanceGovernor.limit(settings, to: plan)
        let rotation = app.player.frames.rotationOverride ?? app.player.rotation
        let new = Key(serial: frame.serial, settings: settings, compare: app.enhance.activeCompare,
                      rotation: rotation, revision: app.intelligence.revision)
        shift = Self.upright(frame.shift, rotation: rotation)

        if new != key || processor.output == nil {
            key = new
            var request = PictureProcessor.Request()
            request.settings = settings
            request.compare = new.compare
            request.rotation = rotation
            request.faces = app.intelligence.faces
            request.seed = Float(frame.serial % 997) / 997
            request.lut = app.enhance.lut
            processor.encode(buffer, source: frame.texture, request)
            #if DEBUG
            Self.videoFramesDrawn += 1
            #endif
        }
        analyze(buffer, source: frame.texture, rotation: rotation, app: app, plan: plan)
        return processor.output
    }

    private func analyze(_ buffer: any MTLCommandBuffer, source: any MTLTexture, rotation: UInt32,
                         app: AppState, plan: EffectPlan) {
        guard let pixels = app.intelligence.buffer(plan: plan) else { return }
        if cache == nil { cache = core.makeTextureCache() }
        guard let cache, let target = BufferTexture(pixels, cache: cache) else {
            app.intelligence.cancelled()
            return
        }
        processor.encodeCopy(buffer, source: source, rotation: rotation, into: target.texture)
        let done = Transfer(target)
        buffer.addCompletedHandler { @Sendable _ in
            let pixels = Transfer(done.value.buffer)
            Task { @MainActor in AppState.shared.intelligence.analyze(pixels.value) }
        }
    }

    private static func upright(_ shift: SIMD2<Float>, rotation: UInt32) -> SIMD2<Float> {
        switch rotation {
        case 1: SIMD2(-shift.y, shift.x)
        case 2: SIMD2(-shift.x, -shift.y)
        case 3: SIMD2(shift.y, -shift.x)
        default: shift
        }
    }

    /// A still picture such as a test pattern, with only the display corrections applied.
    func stillFrame(_ buffer: any MTLCommandBuffer, texture: any MTLTexture, app: AppState,
                    processor still: PictureProcessor) -> PictureProcessor.Output? {
        var request = PictureProcessor.Request()
        let user = app.enhance.settings
        request.settings.redX = user.redX
        request.settings.redY = user.redY
        request.settings.blueX = user.blueX
        request.settings.blueY = user.blueY
        request.settings.redScale = user.redScale
        request.settings.blueScale = user.blueScale
        request.settings.distortion = user.distortion
        request.settings.blackLevel = user.blackLevel
        request.settings.gamma = user.gamma
        request.maximumPixels = texture.width * texture.height
        return still.encode(buffer, source: texture, request)
    }
}

/// Where a view's picture comes from.
enum RenderSource {
    case video
    case still(any MTLTexture)
    /// Still picture generated for the view's own size.
    case pattern(TestPattern)
}

/// Draws one output, on the glasses or in a preview on the phone.
@MainActor
final class OutputRenderer: NSObject, MTKViewDelegate {
    private let hub: RenderHub
    private let app: AppState
    private let stage: StageRenderer
    private let isExternal: Bool
    private let source: RenderSource
    private var still: PictureProcessor?
    private var pattern: (size: CGSize, texture: any MTLTexture)?
    private let start = CACurrentMediaTime()

    init(hub: RenderHub, app: AppState, isExternal: Bool, source: RenderSource) {
        self.hub = hub
        self.app = app
        stage = StageRenderer(core: hub.core)
        self.isExternal = isExternal
        self.source = source
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func matchFrameRate(of view: MTKView) {
        let screen = view.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
        var useful = 60
        // Above 60 only when there is something new that often.
        if app.player.frameRate > 61 || (app.intelligence.settings.smooth && app.player.frameRate > 31)
            || app.player.stageMode != .screen {
            useful = screen
        }
        let target = min(useful, screen, app.performance.plan.maximumFrameRate)
        if view.preferredFramesPerSecond != target { view.preferredFramesPerSecond = target }
        if isExternal { app.stats.expect(framesPerSecond: target) }
    }

    func draw(in view: MTKView) {
        // iOS does not allow GPU work from the background.
        guard UIApplication.shared.applicationState != .background,
              view.drawableSize.width > 0, view.drawableSize.height > 0,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = hub.core.queue.makeCommandBuffer()
        else { return }

        matchFrameRate(of: view)
        let encodeStart = CACurrentMediaTime()
        let width = Float(view.drawableSize.width), height = Float(view.drawableSize.height)

        var frame: PictureProcessor.Output?
        var scene = StageScene()
        switch source {
        case .video:
            frame = hub.videoFrame(buffer, app: app)
            scene = videoScene()
        case .still(let texture):
            frame = processStill(buffer, texture)
        case .pattern(let kind):
            if pattern?.size != view.drawableSize,
               let texture = PatternRenderer.texture(for: kind, width: Int(width), height: Int(height),
                                                     core: hub.core) {
                pattern = (view.drawableSize, texture)
            }
            if let pattern { frame = processStill(buffer, pattern.texture) }
        }
        scene.overlays = app.overlays.current(app: app, width: width, height: height, external: isExternal)

        pass.colorAttachments[0].loadAction = .clear
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        stage.encode(encoder, frame: frame, scene: scene, width: width, height: height)
        encoder.endEncoding()

        if isExternal {
            let stats = app.stats
            #if !targetEnvironment(simulator)
            drawable.addPresentedHandler { @Sendable presented in
                stats.recordPresent(time: presented.presentedTime, encodeStart: encodeStart)
            }
            #endif
            buffer.addCompletedHandler { @Sendable finished in
                stats.recordGPU(seconds: finished.gpuEndTime - finished.gpuStartTime,
                                error: finished.error?.localizedDescription)
            }
        }
        buffer.present(drawable)
        buffer.commit()
    }

    private func processStill(_ buffer: any MTLCommandBuffer, _ texture: any MTLTexture) -> PictureProcessor.Output? {
        if still == nil { still = PictureProcessor(core: hub.core) }
        guard let still else { return nil }
        return hub.stillFrame(buffer, texture: texture, app: app, processor: still)
    }

    private func videoScene() -> StageScene {
        var scene = StageScene()
        scene.shift = hub.shift
        scene.margin = app.intelligence.settings.stabilize ? Enhancement.stabilizerMargin : 0
        scene.setup = app.player.setup
        scene.time = Float(CACurrentMediaTime() - start)
        if app.intelligence.settings.depth3D {
            scene.depth = app.intelligence.depth
            scene.depthStrength = app.intelligence.settings.depthStrength
            scene.anaglyph = app.intelligence.anaglyphPreview
        }
        // The phone preview shows the flat picture; rooms and 360 belong to the glasses
        // unless none are connected.
        if isExternal || !app.display.isConnected {
            scene.mode = app.player.stageMode
            scene.view = app.headLook.angles
            scene.environment = app.spatial.environment
            scene.room = app.spatial.room
            scene.backdrop = app.spatial.backdrop
            scene.ambient = app.spatial.ambientGlow
        }
        if scene.mode == .room {
            // The room takes the average colour of the film.
            let stats = app.intelligence.report.stats
            scene.glow = SIMD4(stats.meanRed, stats.meanGreen, stats.meanBlue, app.spatial.roomLight)
        }
        return scene
    }
}
