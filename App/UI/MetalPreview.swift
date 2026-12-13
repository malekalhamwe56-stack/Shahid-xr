import MetalKit
import ShahidCore
import SwiftUI

/// The current video on the iPhone, through the same shader as the glasses.
struct VideoPreview: UIViewRepresentable {
    let app: AppState

    final class Coordinator {
        var renderer: FrameRenderer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MetalCore.shared?.device)
        view.colorPixelFormat = MetalCore.pixelFormat
        view.clearColor = MTLClearColorMake(0, 0, 0, 1)
        view.preferredFramesPerSecond = 60
        if let core = MetalCore.shared {
            let renderer = FrameRenderer(core: core, app: app, measures: false) { _ in
                guard let texture = app.player.frames.texture() else { return nil }
                return RenderInput(texture: texture, rotation: app.player.rotation, setup: ScreenSetup())
            }
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}
