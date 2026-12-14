import ShahidCore
import SwiftUI

struct GamingView: View {
    let app: AppState

    private let services: [(name: String, url: String)] = [
        ("GeForce NOW", "https://play.geforcenow.com"),
        ("Xbox Cloud Gaming", "https://www.xbox.com/play"),
        ("Amazon Luna", "https://luna.amazon.com")
    ]

    var body: some View {
        @Bindable var ai = app.intelligence
        @Bindable var hud = app.hud
        List {
            Section {
                Toggle(tr("Gaming mode", "وضع الألعاب"), isOn: Binding(
                    get: { app.intelligence.gaming },
                    set: { on in
                        if on {
                            _ = app.assistant.run(.gamingMode, arabic: AppState.isArabic)
                        } else {
                            app.intelligence.gaming = false
                            app.intelligence.settings.profile = .balanced
                        }
                    }))
                Text(verbatim: tr(
                    "Lowest delay, brighter shadows and the status overlay. It affects videos and pages shown by this app, not other apps.",
                    "أقل تأخير وظلال أوضح وشريط الحالة. يؤثر على ما يعرضه هذا التطبيق، لا على التطبيقات الأخرى."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(tr("Cloud gaming", "الألعاب السحابية")) {
                ForEach(services, id: \.name) { service in
                    Button(service.name, systemImage: "cloud") {
                        if let url = URL(string: service.url) {
                            app.browser.open(url, desktopMode: false)
                            app.tab = .streaming
                        }
                    }
                }
                Text(verbatim: tr("Pair a controller in iOS Settings, then show the tab on the glasses. Some services only work in Safari.",
                                  "اقرن يد التحكم من إعدادات iOS ثم اعرض التبويب على النظارة. بعض الخدمات تعمل في سفاري فقط."))
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledContent(tr("Controller", "يد التحكم"),
                               value: app.control.controllerName ?? tr("Not connected", "غير متصلة"))
            }
            Section(tr("Status overlay", "شريط الحالة")) {
                Toggle(tr("Show on the glasses", "أظهره على النظارة"), isOn: $hud.settings.enabled)
                Picker(tr("Corner", "الزاوية"), selection: $hud.settings.corner) {
                    Text(verbatim: tr("Top left", "أعلى اليسار")).tag(HUDSettings.Corner.topLeft)
                    Text(verbatim: tr("Top right", "أعلى اليمين")).tag(HUDSettings.Corner.topRight)
                    Text(verbatim: tr("Bottom left", "أسفل اليسار")).tag(HUDSettings.Corner.bottomLeft)
                    Text(verbatim: tr("Bottom right", "أسفل اليمين")).tag(HUDSettings.Corner.bottomRight)
                }
                Picker(tr("Colour", "اللون"), selection: $hud.settings.theme) {
                    Text(verbatim: tr("White", "أبيض")).tag(0)
                    Text(verbatim: tr("Violet", "بنفسجي")).tag(1)
                    Text(verbatim: tr("Cyan", "سماوي")).tag(2)
                    Text(verbatim: tr("Green", "أخضر")).tag(3)
                }
                LabeledSlider(tr("Opacity", "الشفافية"), value: $hud.settings.opacity, range: 0.2...1, neutral: 0.8)
                Toggle(tr("Clock", "الساعة"), isOn: $hud.settings.showClock)
                Toggle(tr("Battery", "البطارية"), isOn: $hud.settings.showBattery)
                Toggle(tr("Network", "الشبكة"), isOn: $hud.settings.showNetwork)
                Toggle(tr("Frame rate and heat", "الإطارات والحرارة"), isOn: $hud.settings.showPerformance)
                Toggle(tr("Display", "الشاشة"), isOn: $hud.settings.showDisplay)
                Toggle(tr("Active processing", "المعالجة الفعالة"), isOn: $hud.settings.showProcessing)
            }
            Section(tr("Advice", "نصائح")) {
                ForEach(advice, id: \.self) { Text(verbatim: $0).font(.footnote) }
            }
        }
        .navigationTitle(tr("Gaming arena", "ساحة الألعاب"))
    }

    /// Recommendations from what iOS actually reports.
    private var advice: [String] {
        var lines: [String] = []
        if let info = app.display.info {
            if info.maximumFPS < 120 {
                lines.append(tr("The glasses report \(info.maximumFPS) Hz. Set 120 Hz in their menu if available.",
                                "تعلن النظارة \(info.maximumFPS) هرتز. اختر 120 هرتز من قائمتها إن توفر."))
            }
        } else {
            lines.append(tr("Connect the glasses to read their display modes.", "وصّل النظارة لقراءة أوضاع العرض."))
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            lines.append(tr("Turn off Low Power Mode for full frame rate.", "أوقف وضع توفير الطاقة لمعدل إطارات كامل."))
        }
        if app.performance.thermal >= .serious {
            lines.append(tr("The phone is hot. Remove its case or lower the processing.",
                            "الهاتف ساخن. أزل الغطاء أو خفّف المعالجة."))
        }
        let stats = app.stats.snapshot()
        if stats.presented > 100 {
            lines.append(tr("Picture delay added by the app: \(String(format: "%.0f", stats.latencyAverageMs)) ms.",
                            "التأخير الذي يضيفه التطبيق: \(String(format: "%.0f", stats.latencyAverageMs)) ملّي ثانية."))
        }
        lines.append(tr("For controller games, mirroring the game directly has the least delay.",
                        "لألعاب يد التحكم، عرض اللعبة مباشرة بالمرآة أقل تأخيراً."))
        return lines
    }
}

extension PerformanceGovernor.Thermal: @retroactive Comparable {
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
