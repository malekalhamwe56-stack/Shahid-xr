import ShahidCore
import SwiftUI
import UniformTypeIdentifiers

/// Step by step set-up of the picture for one pair of glasses, plus profile files.
struct CalibrationView: View {
    let app: AppState
    @State private var importing = false
    @State private var importFailed = false

    var body: some View {
        @Bindable var e = app.enhance
        List {
            Section(tr("1. Colour fringes", "1. حواف الألوان")) {
                pattern(.alignment)
                LabeledSlider(tr("Red horizontal", "الأحمر أفقياً"), value: $e.settings.redX, range: -4...4)
                LabeledSlider(tr("Red vertical", "الأحمر عمودياً"), value: $e.settings.redY, range: -4...4)
                LabeledSlider(tr("Blue horizontal", "الأزرق أفقياً"), value: $e.settings.blueX, range: -4...4)
                LabeledSlider(tr("Blue vertical", "الأزرق عمودياً"), value: $e.settings.blueY, range: -4...4)
                LabeledSlider(tr("Red edge scale", "تدرّج الأحمر نحو الأطراف"), value: $e.settings.redScale, range: -1...1)
                LabeledSlider(tr("Blue edge scale", "تدرّج الأزرق نحو الأطراف"), value: $e.settings.blueScale,
                              range: -1...1)
            }
            Section(tr("2. Lens distortion", "2. تشوه العدسة")) {
                pattern(.grid)
                LabeledSlider(tr("Distortion", "التشوه"), value: $e.settings.distortion, range: -0.5...0.5)
            }
            Section(tr("3. Black level and gamma", "3. مستوى الأسود وجاما")) {
                pattern(.greys)
                Text(verbatim: tr("Every grey step should be visible, with black fully black.",
                                  "يجب أن تظهر كل درجة رمادية، والأسود أسود تماماً."))
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledSlider(tr("Black level", "مستوى الأسود"), value: $e.settings.blackLevel, range: -1...1)
                LabeledSlider(tr("Gamma", "جاما"), value: $e.settings.gamma, range: 0.6...1.6, neutral: 1)
            }
            Section(tr("4. Detail", "4. التفاصيل")) {
                pattern(.fineLines)
                Button(tr("Stop pattern", "إيقاف النمط")) { stop() }
            }
            Section(tr("Profile file", "ملف الإعدادات")) {
                if let url = profile {
                    ShareLink(item: url) { Label(tr("Export settings", "تصدير الإعدادات"), systemImage: "square.and.arrow.up") }
                }
                Button(tr("Import settings", "استيراد إعدادات"), systemImage: "square.and.arrow.down") { importing = true }
            }
        }
        .navigationTitle(tr("Lens and calibration", "العدسة والمعايرة"))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { load(url) }
        }
        .alert(tr("That file has no settings", "الملف لا يحتوي إعدادات"), isPresented: $importFailed) {
            Button(tr("OK", "حسناً"), role: .cancel) {}
        }
        .onDisappear { stop() }
    }

    private func pattern(_ kind: TestPattern) -> some View {
        Button(tr("Show test pattern on glasses", "اعرض نمط الاختبار على النظارة"), systemImage: "squareshape.split.3x3") {
            app.player.pause()
            app.display.show(.pattern(kind))
        }
        .disabled(!app.display.isConnected)
    }

    private func stop() {
        if case .pattern = app.display.content {
            app.display.show(app.player.current == nil ? .mirror : .video)
        }
    }

    private var profile: URL? {
        let url = FileManager.default.temporaryDirectory.appending(path: "ShahidXR picture.json")
        guard let data = try? JSONEncoder().encode(app.enhance.settings), (try? data.write(to: url)) != nil else {
            return nil
        }
        return url
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(ColorSettings.self, from: data) else {
            importFailed = true
            return
        }
        app.enhance.settings = settings
    }
}
