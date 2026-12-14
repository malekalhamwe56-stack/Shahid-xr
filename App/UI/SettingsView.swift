import ShahidCore
import SwiftUI
import UIKit

struct SettingsView: View {
    let app: AppState
    @State private var confirmClear = false
    @State private var copied = false

    var body: some View {
        @Bindable var ai = app.intelligence
        List {
            Section(tr("Performance", "الأداء")) {
                Picker(tr("Processing profile", "نمط المعالجة"), selection: $ai.settings.profile) {
                    ForEach(ProcessingProfile.allCases, id: \.self) { profile in
                        Text(verbatim: profile.localizedName).tag(profile)
                    }
                }
                LabeledContent(tr("Right now", "الحالة الآن"), value: stateName)
                Text(verbatim: tr("The app lowers heavy processing by itself when the phone is hot or saving power.",
                                  "يخفف التطبيق المعالجة الثقيلة تلقائياً عند سخونة الهاتف أو توفير الطاقة."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(tr("Language", "اللغة")) {
                Button(tr("Change language", "تغيير اللغة"), systemImage: "globe") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url, options: [:], completionHandler: nil)
                    }
                }
            }
            Section(tr("Glasses", "النظارة")) {
                if let info = app.display.info {
                    Text(verbatim: info.report).font(.caption.monospaced())
                } else {
                    Text(verbatim: tr("No external display", "لا توجد شاشة خارجية")).foregroundStyle(.secondary)
                }
                Button(copied ? tr("Copied", "تم النسخ") : tr("Copy diagnostics report", "انسخ تقرير التشخيص"),
                       systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = app.diagnostics()
                    copied = true
                }
            }
            Section(tr("Privacy", "الخصوصية")) {
                Text(verbatim: tr(
                    "Videos, history, notes and settings stay on this iPhone. All processing runs on the phone and this app has no server. Film information is looked up on Wikipedia only when you ask.",
                    "تبقى الفيديوهات والسجل والملاحظات والإعدادات على هذا الآيفون. كل المعالجة على الهاتف ولا يوجد خادم للتطبيق. تُجلب معلومات الفيلم من ويكيبيديا عند طلبك فقط."))
                    .font(.footnote)
                Button(tr("Clear browsing history", "امسح سجل التصفح")) { app.browser.clearHistory() }
                Button(tr("Sign out of all sites", "الخروج من كل المواقع"), role: .destructive) {
                    confirmClear = true
                }
            }
            Section {
                NavigationLink(tr("Feature status", "حالة الميزات")) { FeatureStatusView() }
                LabeledContent(tr("Version", "الإصدار"), value: version)
            }
        }
        .navigationTitle(tr("Settings", "الإعدادات"))
        .confirmationDialog(tr("Delete all cookies and website data?", "حذف كل ملفات تعريف الارتباط وبيانات المواقع؟"),
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button(tr("Delete", "حذف"), role: .destructive) {
                Task { await app.browser.clearWebsiteData() }
            }
            Button(tr("Cancel", "إلغاء"), role: .cancel) {}
        }
    }

    private var stateName: String {
        switch app.performance.state {
        case .performance: tr("Full power", "طاقة كاملة")
        case .balanced: tr("Balanced", "متوازن")
        case .efficiency: tr("Saving energy", "توفير الطاقة")
        case .thermalProtection: tr("Cooling down", "حماية من الحرارة")
        case .emergency: tr("Very hot", "حرارة شديدة")
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

struct BenchmarkView: View {
    let app: AppState
    @State private var results: [Benchmark.Result] = []
    @State private var running = false

    var body: some View {
        List {
            Section {
                Button(running ? tr("Testing…", "جارٍ الاختبار…") : tr("Run the test", "ابدأ الاختبار"),
                       systemImage: "speedometer") { start() }
                    .disabled(running)
                Text(verbatim: tr(
                    "Times each processing stage on this phone with a generated picture. Close the video first.",
                    "يقيس زمن كل مرحلة معالجة على هذا الهاتف بصورة مولدة. أغلق الفيديو أولاً."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !results.isEmpty {
                Section(tr("Results", "النتائج")) {
                    ForEach(results) { result in
                        LabeledContent(result.name, value: result.value)
                    }
                    ShareLink(item: results.map { "\($0.name): \($0.value)" }.joined(separator: "\n"))
                }
            }
        }
        .navigationTitle(tr("Performance test", "اختبار الأداء"))
    }

    private func start() {
        running = true
        app.player.pause()
        Task {
            results = await Task.detached(priority: .userInitiated) { Benchmark.run() }.value
            running = false
        }
    }
}

struct FeatureStatusView: View {
    var body: some View {
        List {
            Section {
                Text(verbatim: tr("Built and partial features have not all been tested on the glasses yet.",
                                  "لم تُختبر كل الميزات المبنية أو الجزئية على النظارة بعد."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(Feature.all) { feature in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: "\(feature.id). \(AppState.isArabic ? feature.arabic : feature.english)")
                        Spacer()
                        Text(verbatim: label(feature.status))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(color(feature.status))
                    }
                    let note = AppState.isArabic ? feature.noteArabic : feature.noteEnglish
                    if !note.isEmpty {
                        Text(verbatim: note).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(tr("Feature status", "حالة الميزات"))
    }

    private func label(_ status: Feature.Status) -> String {
        switch status {
        case .built: tr("Built", "مبنية")
        case .partial: tr("Partial", "جزئية")
        case .blocked: tr("Blocked by iOS", "يمنعها iOS")
        case .notStarted: tr("Not started", "لم تبدأ")
        }
    }

    private func color(_ status: Feature.Status) -> Color {
        switch status {
        case .built: .green
        case .partial: .yellow
        case .blocked: .red
        case .notStarted: .gray
        }
    }
}
