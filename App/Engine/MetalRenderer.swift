import CoreVideo
import MetalKit
import QuartzCore
import ShahidCore
import UIKit

/// Device, queue and pipeline shared by every output.
@MainActor
final class MetalCore {
    static let shared: MetalCore? = MetalCore()
    static let pixelFormat: MTLPixelFormat = .bgra8Unorm

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let pipeline: any MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary()
        else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "video_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "video_fragment")
        descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }
}

/// What the renderer draws in one frame.
struct RenderInput {
    var texture: any MTLTexture
    var rotation: UInt32
    var setup: ScreenSetup

    /// Size after rotation.
    var orientedSize: (width: Float, height: Float) {
        let turned = rotation == 1 || rotation == 3
        return (Float(turned ? texture.height : texture.width),
                Float(turned ? texture.width : texture.height))
    }
}

/// Draws the current source through the colour shader into an MTKView.
@MainActor
final class FrameRenderer: NSObject, MTKViewDelegate {
    private let core: MetalCore
    private let app: AppState
    private let measures: Bool
    private let input: (CGSize) -> RenderInput?

    init(core: MetalCore, app: AppState, measures: Bool, input: @escaping (CGSize) -> RenderInput?) {
        self.core = core
        self.app = app
        self.measures = measures
        self.input = input
        super.init()
    }

    #if DEBUG
    /// Read by the simulator smoke test.
    static var videoFramesDrawn = 0
    #endif

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    /// Draws no faster than the video needs (there is no motion interpolation) and slows down when hot.
    private func matchFrameRate(of view: MTKView) {
        let screen = view.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
        let useful = app.player.frameRate > 61 ? screen : min(screen, 60)
        let target = PerformanceGovernor.maximumFrameRate(display: useful, level: app.performance.level)
        if view.preferredFramesPerSecond != target { view.preferredFramesPerSecond = target }
        if measures { app.stats.expect(framesPerSecond: target) }
    }

    func draw(in view: MTKView) {
        // iOS does not allow GPU work from the background.
        guard UIApplication.shared.applicationState != .background,
              view.drawableSize.width > 0, view.drawableSize.height > 0,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = core.queue.makeCommandBuffer()
        else { return }

        matchFrameRate(of: view)
        let encodeStart = CACurrentMediaTime()
        pass.colorAttachments[0].loadAction = .clear
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        #if DEBUG
        var drewVideo = false
        #endif
        if let frame = input(view.drawableSize) {
            #if DEBUG
            drewVideo = true
            #endif
            encoder.setRenderPipelineState(core.pipeline)
            encoder.setFragmentTexture(frame.texture, index: 0)
            let size = frame.orientedSize
            var settings = app.enhance.effectiveSettings(level: app.performance.level)
            // RGB alignment is measured in glasses pixels, so the phone preview skips it.
            if !measures {
                settings.redX = 0
                settings.redY = 0
                settings.blueX = 0
                settings.blueY = 0
            }
            let placements = ScreenLayout.placements(
                videoWidth: size.width, videoHeight: size.height,
                drawableWidth: Float(view.drawableSize.width),
                drawableHeight: Float(view.drawableSize.height),
                setup: frame.setup)
            for placement in placements {
                var uniforms = VideoUniforms(settings: settings, placement: placement,
                                             compare: app.enhance.activeCompare, rotation: frame.rotation)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VideoUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        encoder.endEncoding()
        #if DEBUG
        if drewVideo { Self.videoFramesDrawn += 1 }
        #endif

        if measures {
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
}
