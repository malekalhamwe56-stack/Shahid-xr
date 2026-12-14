import ShahidCore
import SwiftUI

enum AppTab: Hashable {
    case home, streaming, cinema, enhance, more

    init(name: String) {
        switch name {
        case "streaming": self = .streaming
        case "cinema": self = .cinema
        case "enhance": self = .enhance
        case "more", "settings": self = .more
        default: self = .home
        }
    }
}

struct RootView: View {
    let app: AppState

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(app: app)
            }
            Tab("Streaming", systemImage: "globe", value: AppTab.streaming) {
                StreamingView(app: app)
            }
            Tab("Cinema", systemImage: "film.fill", value: AppTab.cinema) {
                CinemaView(app: app)
            }
            Tab("Enhance", systemImage: "slider.horizontal.3", value: AppTab.enhance) {
                EnhanceView(app: app)
            }
            Tab("More", systemImage: "square.grid.2x2.fill", value: AppTab.more) {
                MoreView(app: app)
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        #if DEBUG
        .task { runLaunchArguments() }
        #endif
    }

    #if DEBUG
    /// Used by the simulator smoke test.
    private func runLaunchArguments() {
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "startTab") { app.tab = AppTab(name: name) }
        if let text = defaults.string(forKey: "openURL"), let url = URL(string: text) {
            app.browser.open(url)
        }
        if defaults.bool(forKey: "aiOn") {
            app.intelligence.settings.autoColor = true
            app.intelligence.settings.stabilize = true
            app.intelligence.settings.depth3D = true
            app.intelligence.anaglyphPreview = true
        }
        if let mode = defaults.string(forKey: "stage").flatMap(StageMode.init(rawValue:)) {
            app.spatial.ambientGlow = 0.6
            Task {
                try? await Task.sleep(for: .seconds(2))
                app.player.stageMode = mode
            }
        }
        if defaults.bool(forKey: "autoplay"), let video = app.library.videos.first {
            app.play(video)
            Task {
                try? await Task.sleep(for: .seconds(8))
                let report = "frames=\(RenderHub.videoFramesDrawn) position=\(Int(app.player.position))"
                try? report.write(to: URL.documentsDirectory.appending(path: "smoke.txt"),
                                  atomically: true, encoding: .utf8)
            }
        }
    }
    #endif
}
