import ShahidCore
import SwiftUI

enum MoreScreen: String, Hashable, CaseIterable {
    case assistant, translator, cinemaStudio, gaming, workspace, memories, queue, together, controls, benchmarks,
         settings

    var title: String {
        switch self {
        case .assistant: tr("Assistant", "المساعد")
        case .translator: tr("Live translator", "المترجم الفوري")
        case .cinemaStudio: tr("Virtual cinema", "السينما الافتراضية")
        case .gaming: tr("Gaming arena", "ساحة الألعاب")
        case .workspace: tr("Multi-screen workspace", "مساحة الشاشات المتعددة")
        case .memories: tr("Memories", "الذاكرة البصرية")
        case .queue: tr("Processing queue", "طابور المعالجة")
        case .together: tr("Watch together", "المشاهدة الجماعية")
        case .controls: tr("Controls and gestures", "التحكم والإيماءات")
        case .benchmarks: tr("Performance test", "اختبار الأداء")
        case .settings: tr("Settings", "الإعدادات")
        }
    }

    var icon: String {
        switch self {
        case .assistant: "sparkles"
        case .translator: "character.bubble"
        case .cinemaStudio: "theatermasks"
        case .gaming: "gamecontroller"
        case .workspace: "rectangle.split.3x1"
        case .memories: "photo.stack"
        case .queue: "cpu"
        case .together: "shareplay"
        case .controls: "hand.raised"
        case .benchmarks: "speedometer"
        case .settings: "gearshape"
        }
    }
}

struct MoreView: View {
    let app: AppState
    @State private var path = MoreView.initialPath

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(MoreScreen.allCases, id: \.self) { screen in
                        NavigationLink(value: screen) {
                            VStack(spacing: 10) {
                                Image(systemName: screen.icon).font(.system(size: 30)).foregroundStyle(Theme.cyan)
                                Text(verbatim: screen.title)
                                    .font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 96)
                            .padding(8)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(tr("More", "المزيد"))
            .navigationDestination(for: MoreScreen.self) { screen in
                destination(screen)
            }
        }
    }

    @ViewBuilder
    private func destination(_ screen: MoreScreen) -> some View {
        switch screen {
        case .assistant: AssistantView(app: app)
        case .translator: TranslatorView()
        case .cinemaStudio: XRStudioView(app: app)
        case .gaming: GamingView(app: app)
        case .workspace: WorkspaceView(app: app)
        case .memories: MemoryView(app: app)
        case .queue: QueueView(app: app)
        case .together: WatchTogetherView(app: app)
        case .controls: ControlsView(app: app)
        case .benchmarks: BenchmarkView(app: app)
        case .settings: SettingsView(app: app)
        }
    }

    private static var initialPath: [MoreScreen] {
        #if DEBUG
        // Used by the simulator smoke test: -screen assistant
        if let screen = UserDefaults.standard.string(forKey: "screen").flatMap(MoreScreen.init(rawValue:)) {
            return [screen]
        }
        #endif
        return []
    }
}
