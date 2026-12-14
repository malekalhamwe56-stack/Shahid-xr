import SwiftUI

enum AppTab: Hashable {
    case home, streaming, cinema, enhance, settings
}

struct RootView: View {
    let app: AppState
    @State private var tab = RootView.initialTab

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(app: app, tab: $tab)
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
            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                SettingsView(app: app)
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        #if DEBUG
        .task { runLaunchArguments() }
        #endif
    }

    private static var initialTab: AppTab {
        #if DEBUG
        // Used by the simulator smoke test: -startTab cinema
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "streaming": return .streaming
        case "cinema": return .cinema
        case "enhance": return .enhance
        case "settings": return .settings
        default: return .home
        }
        #else
        return .home
        #endif
    }

    #if DEBUG
    private func runLaunchArguments() {
        let defaults = UserDefaults.standard
        if let text = defaults.string(forKey: "openURL"), let url = URL(string: text) {
            app.browser.open(url)
        }
        if defaults.bool(forKey: "autoplay"), let video = app.library.videos.first {
            app.play(video)
            Task {
                try? await Task.sleep(for: .seconds(8))
                let report = "frames=\(FrameRenderer.videoFramesDrawn) position=\(Int(app.player.position))"
                try? report.write(to: URL.documentsDirectory.appending(path: "smoke.txt"),
                                  atomically: true, encoding: .utf8)
            }
        }
    }
    #endif
}
