import Observation
import ShahidCore
import UIKit

/// Shared services. Views and both displays read the same objects, so a change shows on the next frame.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    let enhance = EnhanceModel()
    let performance = PerformanceModel()
    let library = LibraryModel()
    let player = PlayerModel()
    let browser = BrowserModel()
    let display = DisplayModel()
    let intelligence = IntelligenceModel()
    let audio = AudioModel()
    let subtitles = SubtitleModel()
    let spatial = SpatialModel()
    let headLook = HeadLookModel()
    let hud = HUDModel()
    let overlays = OverlayModel()
    let queue = QueueModel()
    let memories = MemoryModel()
    let control = ControlModel()
    let social = SocialModel()
    let workspaces = WorkspaceModel()
    let assistant = AssistantModel()
    /// The tab on the phone, so voice commands and controllers can change it.
    var tab = AppTab.home
    @ObservationIgnored let stats = FrameStats()

    nonisolated static var isArabic: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true }

    func play(_ item: VideoItem) {
        browser.leaveTheater()
        let profile = library.profile(for: item)
        if let profile {
            enhance.settings = profile.settings
        }
        intelligence.videoChanged()
        Task {
            await player.open(item, profile: profile)
            if player.current != nil {
                subtitles.load(for: item)
                if display.isConnected { display.show(.video) }
            }
        }
    }

    func closeVideo() {
        saveVideoProfile()
        player.close()
        subtitles.unload()
        if display.content == .video { display.show(.mirror) }
    }

    func saveVideoProfile() {
        guard let item = player.current else { return }
        library.store(VideoProfile(position: player.position, settings: enhance.settings, setup: player.setup,
                                   mode: player.stageMode),
                      for: item)
    }

    func didEnterBackground() {
        saveVideoProfile()
        browser.save()
    }

    func diagnostics() -> String {
        var system = utsname()
        uname(&system)
        let hardware = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return """
        Shahid XR diagnostics
        Device: \(hardware), iOS \(UIDevice.current.systemVersion)

        DISPLAY
        \(display.info?.report ?? "No external display scene")

        TIMING
        \(stats.snapshot().summary)

        PERFORMANCE
        State: \(performance.state), thermal: \(performance.thermal)

        AI
        \(player.frames.report)
        Depth model bundled: \(intelligence.depthAvailable)
        """
    }
}

@MainActor
@Observable
final class EnhanceModel {
    var settings: ColorSettings {
        didSet {
            store.save(settings)
            if settings.lutName != oldValue.lutName { loadLUT() }
            // Pages shown directly on the glasses get the settings as a filter.
            if case .web = AppState.shared.display.content { AppState.shared.browser.pushLook() }
        }
    }
    var compare: CompareMode = .enhanced
    var holdingOriginal = false
    private(set) var customPresets: [ColorPreset] {
        didSet { presetStore.save(customPresets) }
    }
    private(set) var lutNames: [String] = []
    var lutFailed = false

    @ObservationIgnored private(set) var lut: CubeLUT?
    @ObservationIgnored private let store = JSONStore<ColorSettings>(directory: Storage.directory, name: "picture")
    @ObservationIgnored private let presetStore = JSONStore<[ColorPreset]>(directory: Storage.directory, name: "presets")
    @ObservationIgnored private let lutFolder = Storage.folder("luts")

    init() {
        settings = JSONStore<ColorSettings>(directory: Storage.directory, name: "picture").load() ?? .neutral
        customPresets = JSONStore<[ColorPreset]>(directory: Storage.directory, name: "presets").load() ?? []
        refreshLUTs()
        loadLUT()
    }

    var activeCompare: CompareMode { holdingOriginal ? .original : compare }

    func apply(_ preset: ColorPreset) {
        settings = preset.applied(over: settings)
    }

    func reset() {
        apply(ColorPreset.builtIn[0])
    }

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        customPresets.append(ColorPreset(id: UUID().uuidString, english: trimmed, arabic: trimmed,
                                         group: .custom, settings: settings))
    }

    func deletePreset(_ preset: ColorPreset) {
        customPresets.removeAll { $0.id == preset.id }
    }

    func adjust(_ parameter: AssistantCommand.Parameter, by amount: Float) {
        func clamp(_ v: Float, _ low: Float = -1) -> Float { min(max(v, low), 1) }
        switch parameter {
        case .sharpness: settings.sharpen = clamp(settings.sharpen + amount, 0)
        case .saturation: settings.saturation = clamp(settings.saturation + amount)
        case .brightness: settings.brightness = clamp(settings.brightness + amount)
        case .contrast: settings.contrast = clamp(settings.contrast + amount / 2)
        case .temperature: settings.temperature = clamp(settings.temperature + amount)
        case .noise: settings.denoise = clamp(settings.denoise - amount, 0)
        }
    }

    /// Copies a `.cube` table into the app and applies it.
    func importLUT(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8), CubeLUT(cube: text) != nil else {
            lutFailed = true
            return
        }
        let name = url.deletingPathExtension().lastPathComponent
        try? text.write(to: lutFolder.appending(path: name + ".cube"), atomically: true, encoding: .utf8)
        refreshLUTs()
        settings.lutName = name
        loadLUT()
    }

    private func refreshLUTs() {
        let files = (try? FileManager.default.contentsOfDirectory(at: lutFolder, includingPropertiesForKeys: nil)) ?? []
        lutNames = files.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    private func loadLUT() {
        guard !settings.lutName.isEmpty,
              let text = try? String(contentsOf: lutFolder.appending(path: settings.lutName + ".cube"),
                                     encoding: .utf8)
        else {
            lut = nil
            return
        }
        lut = CubeLUT(cube: text)
    }
}

enum Storage {
    static let directory = URL.applicationSupportDirectory.appending(path: "ShahidXR", directoryHint: .isDirectory)

    static func folder(_ name: String) -> URL {
        let url = directory.appending(path: name, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

@MainActor
@Observable
final class PerformanceModel {
    private(set) var state: PerformanceGovernor.State = .performance
    private(set) var thermal: PerformanceGovernor.Thermal = .nominal
    @ObservationIgnored private var memoryPressure = false

    var plan: EffectPlan {
        PerformanceGovernor.plan(profile: AppState.shared.intelligence.settings.profile, state: state)
    }

    init() {
        let names: [Notification.Name] = [
            ProcessInfo.thermalStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange
        ]
        for name in names {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                    // A cooler phone may let a waiting job start.
                    AppState.shared.queue.pump()
                }
            }
        }
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.memoryWarning() }
        }
        refresh()
    }

    private func memoryWarning() {
        memoryPressure = true
        AppState.shared.player.frames.flushCache()
        AppState.shared.browser.discardBackgroundTabs()
        refresh()
        Task {
            try? await Task.sleep(for: .seconds(60))
            memoryPressure = false
            refresh()
        }
    }

    private func refresh() {
        thermal = switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
        state = PerformanceGovernor.state(thermal: thermal,
                                          lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                          memoryPressure: memoryPressure)
    }
}
