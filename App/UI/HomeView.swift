import ShahidCore
import SwiftUI

struct HomeView: View {
    let app: AppState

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
                Label(tr("Glasses connected", "النظارة متصلة"), systemImage: "eyeglasses")
                    .font(.headline)
                    .foregroundStyle(Theme.cyan)
                Text(verbatim: info.headline).monospacedDigit()
                Text(verbatim: contentText).foregroundStyle(.secondary)
            } else {
                Label(tr("No external display", "لا توجد شاشة خارجية"), systemImage: "cable.connector.slash")
                    .font(.headline)
                Text(verbatim: tr("Connect the glasses with USB-C.", "وصّل النظارة بمنفذ USB-C."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var contentText: String {
        switch app.display.content {
        case .mirror: tr("Mirroring the iPhone", "تعرض نسخة من شاشة الآيفون")
        case .video: tr("Showing your video", "تعرض الفيديو")
        case .web: tr("Showing a web page", "تعرض صفحة ويب")
        case .pattern: tr("Showing a test pattern", "تعرض نمط اختبار")
        case .workspace: tr("Showing a workspace", "تعرض مساحة عمل")
        }
    }

    private func continueWatching(_ video: VideoItem) -> some View {
        Button {
            app.play(video)
            app.tab = .cinema
        } label: {
            Card {
                Label(tr("Continue watching", "متابعة المشاهدة"), systemImage: "play.circle.fill").font(.headline)
                Text(verbatim: video.name).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .buttonStyle(.plain)
    }

    private var services: some View {
        Card {
            Text(verbatim: tr("Streaming", "البث")).font(.headline)
            HStack {
                ForEach(StreamingService.all) { service in
                    Button {
                        if service.playback == .browser {
                            app.browser.open(service.web)
                            app.tab = .streaming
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
            Text(verbatim: tr("Picture preset", "إعداد الصورة")).font(.headline)
            PresetStrip(enhance: app.enhance)
        }
    }

    private var performance: some View {
        Card {
            Label(tr("Performance", "الأداء"), systemImage: "gauge.with.dots.needle.50percent").font(.headline)
            Text(verbatim: stateText)
                .foregroundStyle(app.performance.state < .efficiency ? Color.secondary : Color.orange)
        }
    }

    private var stateText: String {
        switch app.performance.state {
        case .performance, .balanced: tr("Full quality", "الجودة الكاملة")
        case .efficiency: tr("Reduced: saving power or memory", "مخفّضة: توفير للطاقة أو الذاكرة")
        case .thermalProtection: tr("Reduced: the phone is hot", "مخفّضة: الهاتف ساخن")
        case .emergency: tr("Minimal: the phone is very hot", "الحد الأدنى: الهاتف ساخن جداً")
        }
    }
}
