import MetalKit
import UIKit
import WebKit

/// Full-screen Metal view, one drawable pixel per output pixel.
final class MetalViewController: UIViewController {
    private let renderer: FrameRenderer?
    private var metalView: MTKView?

    init(app: AppState, input: @escaping (CGSize) -> RenderInput?) {
        renderer = MetalCore.shared.map { FrameRenderer(core: $0, app: app, measures: true, input: input) }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let core = MetalCore.shared, let renderer else { return }
        let metalView = MTKView(frame: view.bounds, device: core.device)
        metalView.colorPixelFormat = MetalCore.pixelFormat
        metalView.clearColor = MTLClearColorMake(0, 0, 0, 1)
        metalView.autoResizeDrawable = false
        metalView.delegate = renderer
        view.addSubview(metalView)
        self.metalView = metalView
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let metalView, let screen = view.window?.windowScene?.screen else { return }
        metalView.frame = view.bounds
        let scale = screen.nativeScale
        metalView.contentScaleFactor = scale
        metalView.drawableSize = CGSize(width: (view.bounds.width * scale).rounded(),
                                        height: (view.bounds.height * scale).rounded())
    }
}

/// Shows a browser tab on the glasses, with a pointer driven from the iPhone.
final class WebTheaterViewController: UIViewController {
    private let webView: WKWebView
    private let pointer = UIView(frame: CGRect(x: 0, y: 0, width: 22, height: 22))
    private var position = CGPoint(x: 0.5, y: 0.5)
    private var hideTask: Task<Void, Never>?

    init(webView: WKWebView) {
        self.webView = webView
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        webView.removeFromSuperview()
        view.addSubview(webView)
        pointer.backgroundColor = UIColor.white.withAlphaComponent(0.85)
        pointer.layer.cornerRadius = 11
        pointer.layer.borderWidth = 3
        pointer.layer.borderColor = UIColor.systemPurple.cgColor
        pointer.isHidden = true
        view.addSubview(pointer)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if webView.superview === view { webView.frame = view.bounds }
        place()
    }

    func showCursor(at normalized: CGPoint) {
        position = normalized
        place()
        pointer.isHidden = false
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.pointer.isHidden = true }
        }
    }

    func releaseWebView() {
        if webView.superview === view { webView.removeFromSuperview() }
    }

    private func place() {
        pointer.center = CGPoint(x: position.x * view.bounds.width, y: position.y * view.bounds.height)
    }
}
