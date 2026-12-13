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
    @ObservationIgnored let stats = FrameStats()

    nonisolated static var isArabic: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true }

    func play(_ item: VideoItem) {
        browser.leaveTheater()
        let profile = library.profile(for: item)
        if let profile {
            enhance.settings = profile.settings
        }
        Task {
            await player.open(item, profile: profile)
            if player.current != nil, display.isConnected {
                display.show(.video)
            }
        }
    }

    func closeVideo() {
        saveVideoProfile()
        player.close()
        if display.content == .video { display.show(.mirror) }
    }

    func saveVideoProfile() {
        guard let item = player.current else { return }
        library.store(VideoProfile(position: player.position, settings: enhance.settings, setup: player.setup),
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
        Level: \(performance.level), thermal: \(performance.thermal)
        """
    }
}

@MainActor
@Observable
final class EnhanceModel {
    var settings: ColorSettings {
        didSet { store.save(settings) }
    }
    var compare: CompareMode = .enhanced
    var holdingOriginal = false
    private(set) var customPresets: [ColorPreset] {
        didSet { presetStore.save(customPresets) }
    }

    @ObservationIgnored private let store = JSONStore<ColorSettings>(directory: Storage.directory, name: "picture")
    @ObservationIgnored private let presetStore = JSONStore<[ColorPreset]>(directory: Storage.directory, name: "presets")

    init() {
        settings = JSONStore<ColorSettings>(directory: Storage.directory, name: "picture").load() ?? .neutral
        customPresets = JSONStore<[ColorPreset]>(directory: Storage.directory, name: "presets").load() ?? []
    }

    var activeCompare: CompareMode { holdingOriginal ? .original : compare }

    func effectiveSettings(level: PerformanceGovernor.Level) -> ColorSettings {
        PerformanceGovernor.limit(settings, to: level)
    }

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
                                         settings: settings))
    }

    func deletePreset(_ preset: ColorPreset) {
        customPresets.removeAll { $0.id == preset.id }
    }
}

enum Storage {
    static let directory = URL.applicationSupportDirectory.appending(path: "ShahidXR", directoryHint: .isDirectory)
}

@MainActor
@Observable
final class PerformanceModel {
    private(set) var level: PerformanceGovernor.Level = .full
    private(set) var thermal: PerformanceGovernor.Thermal = .nominal
    @ObservationIgnored private var memoryPressure = false

    init() {
        let names: [Notification.Name] = [
            ProcessInfo.thermalStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange
        ]
        for name in names {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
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
        level = PerformanceGovernor.level(thermal: thermal,
                                          lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                          memoryPressure: memoryPressure)
    }
}
