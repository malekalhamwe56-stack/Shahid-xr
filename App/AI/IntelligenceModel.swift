import CoreVideo
import Metal
import Observation
import QuartzCore
import ShahidCore

/// Runs the analysers on one background queue.
private final class AnalysisEngine: @unchecked Sendable {
    struct Result: @unchecked Sendable {
        var report: SceneReport?
        var depth: (any MTLTexture)?
    }

    private let queue = DispatchQueue(label: "com.malekalhamwe.shahidxr.analysis", qos: .userInitiated)
    private let scene = SceneWorker()
    private lazy var depth: DepthWorker? = MetalCore.shared.flatMap { DepthWorker(device: $0.device) }

    func run(_ buffer: CVPixelBuffer, scene wantsScene: Bool, depth wantsDepth: Bool,
             done: @escaping @Sendable (Result) -> Void) {
        let input = Transfer(buffer)
        queue.async { [self] in
            var result = Result()
            if wantsDepth { result.depth = depth?.estimate(input.value) }
            if wantsScene { result.report = scene.analyze(input.value) }
            done(result)
        }
    }
}

struct IntelligenceSettings: Codable, Sendable, Equatable {
    var autoColor = false
    var upscale = false
    var smooth = false
    var denoise = false
    var denoiseStrength: Float = 0.5
    var stabilize = false
    var stabilizeStrength: Float = 0.6
    var depth3D = false
    var depthStrength: Float = 0.5
    var profile = ProcessingProfile.balanced
}

/// The on-device AI features and what they currently see.
@MainActor
@Observable
final class IntelligenceModel {
    var settings: IntelligenceSettings {
        didSet { store.save(settings) }
    }
    var anaglyphPreview = false
    private(set) var report = SceneReport()
    /// Set while the gaming screen is open.
    var gaming = false

    @ObservationIgnored private(set) var depth: (any MTLTexture)?
    @ObservationIgnored private(set) var director = AutoDirector()
    /// Changes when the automatic adjustment or the faces change.
    @ObservationIgnored private(set) var revision = 0

    @ObservationIgnored private let store = JSONStore<IntelligenceSettings>(directory: Storage.directory,
                                                                            name: "intelligence")
    @ObservationIgnored private let engine = AnalysisEngine()
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var lastScene = 0.0
    @ObservationIgnored private var lastDepth = 0.0
    @ObservationIgnored private var wantsScene = false
    @ObservationIgnored private var wantsDepth = false
    @ObservationIgnored private var pool: CVPixelBufferPool?
    @ObservationIgnored private var poolSize = (0, 0)

    let depthAvailable = DepthWorker.isBundled

    init() {
        settings = JSONStore<IntelligenceSettings>(directory: Storage.directory, name: "intelligence").load()
            ?? IntelligenceSettings()
    }

    /// The Neural Engine stages allowed right now.
    func enhancement(_ plan: EffectPlan) -> Enhancement {
        var e = Enhancement()
        e.upscale = settings.upscale && plan.superResolution
        e.smooth = settings.smooth && plan.interpolation
        e.denoise = settings.denoise && plan.temporalDenoise
        e.denoiseStrength = settings.denoiseStrength
        e.stabilize = settings.stabilize
        e.stabilizeStrength = settings.stabilizeStrength
        return e
    }

    /// Automatic adjustments on top of the user's settings.
    func adjusted(_ user: ColorSettings) -> ColorSettings {
        settings.autoColor ? AutoDirector.combine(user, director.current) : user
    }

    var faces: [SIMD4<Float>] { report.faces }

    func videoChanged() {
        director.reset()
        report = SceneReport()
        depth = nil
        revision += 1
    }

    /// A buffer to render the analysis copy into, or nil when nothing is due.
    func buffer(plan: EffectPlan) -> CVPixelBuffer? {
        guard !busy else { return nil }
        let now = CACurrentMediaTime()
        wantsDepth = settings.depth3D && depthAvailable && plan.depthRate > 0
            && now - lastDepth >= 1 / plan.depthRate
        wantsScene = (settings.autoColor || gaming) && plan.analysisRate > 0
            && now - lastScene >= 1 / plan.analysisRate
        guard wantsDepth || wantsScene else { return nil }
        // Depth Anything V2 Small wants exactly this size.
        let size = settings.depth3D && depthAvailable ? (518, 392) : (384, 216)
        if pool == nil || poolSize != size {
            pool = PixelBuffers.pool(width: size.0, height: size.1, format: kCVPixelFormatType_32BGRA)
            poolSize = size
        }
        guard let pool else { return nil }
        let buffer = PixelBuffers.make(from: pool)
        if buffer != nil {
            busy = true
            if wantsDepth { lastDepth = now }
            if wantsScene { lastScene = now }
        }
        return buffer
    }

    func analyze(_ buffer: CVPixelBuffer) {
        engine.run(buffer, scene: wantsScene, depth: wantsDepth) { result in
            Task { @MainActor in AppState.shared.intelligence.finish(result.report, depth: Transfer(result.depth)) }
        }
    }

    func cancelled() { busy = false }

    private func finish(_ report: SceneReport?, depth: Transfer<(any MTLTexture)?>) {
        busy = false
        if let texture = depth.value { self.depth = texture }
        guard let report else { return }
        self.report = report
        director.update(toward: AutoDirector.target(stats: report.stats, tags: report.tags, gaming: gaming))
        revision += 1
    }
}
