import SwiftUI

enum AppTab: Hashable {
    case home, streaming, cinema, enhance, settings
}

struct RootView: View {
    let app: AppState
    @State private var tab: AppTab = .home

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
    }
}
