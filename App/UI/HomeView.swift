import ShahidCore
import SwiftUI

struct HomeView: View {
    let app: AppState
    @Binding var tab: AppTab

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    glasses
                    if let video = app.library.lastPlayed { continueWatching(video) }
                    services
                    presets
                    performance
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(Text(verbatim: "Shahid XR"))
        }
    }

    private var glasses: some View {
        Card {
            if let info = app.display.info {
                Label("Glasses connected", systemImage: "eyeglasses")
                    .font(.headline)
                    .foregroundStyle(Theme.cyan)
                Text(verbatim: info.headline).monospacedDigit()
                Text(contentText).foregroundStyle(.secondary)
            } else {
                Label("No external display", systemImage: "cable.connector.slash")
                    .font(.headline)
                Text("Connect the glasses with USB-C.").foregroundStyle(.secondary)
            }
        }
    }

    private var contentText: LocalizedStringKey {
        switch app.display.content {
        case .mirror: "Mirroring the iPhone"
        case .video: "Showing your video"
        case .web: "Showing a web page"
        case .pattern: "Showing a test pattern"
        }
    }

    private func continueWatching(_ video: VideoItem) -> some View {
        Button {
            app.play(video)
            tab = .cinema
        } label: {
            Card {
                Label("Continue watching", systemImage: "play.circle.fill").font(.headline)
                Text(verbatim: video.name).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .buttonStyle(.plain)
    }

    private var services: some View {
        Card {
            Text("Streaming").font(.headline)
            HStack {
                ForEach(StreamingService.all) { service in
                    Button {
                        if service.playback == .browser {
                            app.browser.open(service.web)
                            tab = .streaming
                        } else {
                            app.browser.openApp(service)
                        }
                    } label: {
                        Text(verbatim: service.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var presets: some View {
        Card {
            Text("Picture preset").font(.headline)
            PresetStrip(enhance: app.enhance)
        }
    }

    private var performance: some View {
        Card {
            Label("Performance", systemImage: "gauge.with.dots.needle.50percent").font(.headline)
            Text(levelText).foregroundStyle(app.performance.level == .full ? Color.secondary : Color.orange)
        }
    }

    private var levelText: LocalizedStringKey {
        switch app.performance.level {
        case .full: "Full quality"
        case .reduced: "Reduced: the phone is warm or saving power"
        case .minimal: "Minimal: the phone is very hot"
        }
    }
}
