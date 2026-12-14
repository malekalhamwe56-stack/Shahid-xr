import MetalKit
import SwiftUI

/// The current video on the iPhone, through the same pipeline as the glasses.
struct VideoPreview: UIViewRepresentable {
    let app: AppState

    final class Coordinator {
        var renderer: OutputRenderer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MetalCore.shared?.device)
        view.colorPixelFormat = MetalCore.pixelFormat
        view.clearColor = MTLClearColorMake(0, 0, 0, 1)
        if let hub = RenderHub.shared {
            let renderer = OutputRenderer(hub: hub, app: app, isExternal: false, source: .video)
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}
