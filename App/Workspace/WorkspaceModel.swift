import MetalKit
import Observation
import PDFKit
import ShahidCore
import UIKit
import WebKit

/// Several panels side by side on the glasses, saved and restored together.
@MainActor
@Observable
final class WorkspaceModel {
    private(set) var saved: [SpatialWorkspace] {
        didSet { store.save(saved) }
    }
    private(set) var active: SpatialWorkspace?
    var notes: String {
        didSet {
            UserDefaults.standard.set(notes, forKey: "workspaceNotes")
            controller?.update(notes: notes)
        }
    }

    @ObservationIgnored private(set) var controller: WorkspaceViewController?
    @ObservationIgnored private let store = JSONStore<[SpatialWorkspace]>(directory: Storage.directory, name: "workspaces-xr")

    init() {
        saved = JSONStore<[SpatialWorkspace]>(directory: Storage.directory, name: "workspaces-xr").load() ?? []
        notes = UserDefaults.standard.string(forKey: "workspaceNotes") ?? ""
    }

    func open(_ workspace: SpatialWorkspace) {
        controller?.tearDown()
        controller = WorkspaceViewController(workspace: workspace)
        active = workspace
        UserDefaults.standard.set(workspace.id.uuidString, forKey: "lastWorkspace")
        AppState.shared.display.show(.workspace(workspace.id))
    }

    func close() {
        controller?.tearDown()
        controller = nil
        active = nil
        if case .workspace = AppState.shared.display.content { AppState.shared.display.show(.mirror) }
    }

    func restoreLast() -> Bool {
        guard let id = UserDefaults.standard.string(forKey: "lastWorkspace").flatMap(UUID.init(uuidString:)),
              let workspace = saved.first(where: { $0.id == id }) else { return false }
        open(workspace)
        return true
    }

    func save(_ workspace: SpatialWorkspace) {
        if let index = saved.firstIndex(where: { $0.id == workspace.id }) {
            saved[index] = workspace
        } else {
            saved.append(workspace)
        }
    }

    func delete(_ workspace: SpatialWorkspace) {
        saved.removeAll { $0.id == workspace.id }
        if active?.id == workspace.id { close() }
    }

    /// Copies a PDF into the app so a panel can show it later.
    func importDocument(_ url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        let destination = Storage.folder("documents").appending(path: name)
        try? FileManager.default.removeItem(at: destination)
        guard (try? FileManager.default.copyItem(at: url, to: destination)) != nil else { return nil }
        return name
    }

    func load(_ address: String, panel: Int) {
        guard var workspace = active, panel < workspace.panels.count,
              let url = AddressInput.url(from: address) else { return }
        workspace.panels[panel] = .web(url.absoluteString)
        active = workspace
        controller?.load(url, panel: panel)
        save(workspace)
    }

    func scroll(panel: Int, by pages: CGFloat) {
        controller?.scroll(panel: panel, by: pages)
    }
}

/// Lays the panels out on the external display.
final class WorkspaceViewController: UIViewController {
    private let workspace: SpatialWorkspace
    private var panels: [UIView] = []
    private var renderers: [OutputRenderer] = []

    init(workspace: SpatialWorkspace) {
        self.workspace = workspace
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        for content in workspace.panels.prefix(workspace.layout.capacity) {
            let panel = makePanel(content)
            panel.layer.cornerRadius = 8
            panel.clipsToBounds = true
            view.addSubview(panel)
            panels.append(panel)
        }
    }

    private func makePanel(_ content: PanelContent) -> UIView {
        switch content {
        case .web(let address):
            let configuration = WKWebViewConfiguration()
            configuration.allowsInlineMediaPlayback = true
            let web = WKWebView(frame: .zero, configuration: configuration)
            web.allowsBackForwardNavigationGestures = false
            if let url = URL(string: address) { web.load(URLRequest(url: url)) }
            return web
        case .document(let name):
            let view = PDFView()
            view.autoScales = true
            view.backgroundColor = .black
            view.document = PDFDocument(url: Storage.folder("documents").appending(path: name))
            return view
        case .notes:
            let text = UITextView()
            text.isEditable = false
            text.backgroundColor = UIColor(white: 0.08, alpha: 1)
            text.textColor = .white
            text.font = .systemFont(ofSize: 24)
            text.text = AppState.shared.workspaces.notes
            return text
        case .video:
            let view = MTKView(frame: .zero, device: MetalCore.shared?.device)
            view.colorPixelFormat = MetalCore.pixelFormat
            view.clearColor = MTLClearColorMake(0, 0, 0, 1)
            if let hub = RenderHub.shared {
                let renderer = OutputRenderer(hub: hub, app: AppState.shared, isExternal: false, source: .video)
                renderers.append(renderer)
                view.delegate = renderer
            }
            return view
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let rects = workspace.layout.rects(count: panels.count)
        for (panel, rect) in zip(panels, rects) {
            panel.frame = CGRect(x: CGFloat(rect.x) * view.bounds.width, y: CGFloat(rect.y) * view.bounds.height,
                                 width: CGFloat(rect.width) * view.bounds.width,
                                 height: CGFloat(rect.height) * view.bounds.height).insetBy(dx: 3, dy: 3)
        }
    }

    func update(notes: String) {
        for case let text as UITextView in panels { text.text = notes }
    }

    func load(_ url: URL, panel: Int) {
        guard panel < panels.count else { return }
        (panels[panel] as? WKWebView)?.load(URLRequest(url: url))
    }

    func scroll(panel: Int, by pages: CGFloat) {
        guard panel < panels.count else { return }
        let view = panels[panel]
        if let pdf = view as? PDFView {
            if pages > 0 { pdf.goToNextPage(nil) } else { pdf.goToPreviousPage(nil) }
            return
        }
        guard let scroller = (view as? WKWebView)?.scrollView ?? (view as? UIScrollView) else { return }
        let limit = max(scroller.contentSize.height - scroller.bounds.height, 0)
        let y = min(max(scroller.contentOffset.y + pages * scroller.bounds.height * 0.8, 0), limit)
        scroller.setContentOffset(CGPoint(x: 0, y: y), animated: true)
    }

    func tearDown() {
        for case let web as WKWebView in panels { web.loadHTMLString("", baseURL: nil) }
        for case let view as MTKView in panels { view.isPaused = true }
        panels.forEach { $0.removeFromSuperview() }
        panels = []
        renderers = []
    }
}
