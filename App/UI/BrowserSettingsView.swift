import ShahidCore
import SwiftUI

/// Picture, AI and cinema settings over the browser, while a page is shown on the glasses.
/// It only covers the lower half, so the video stays on screen and keeps being captured.
struct BrowserSettingsView: View {
    let app: AppState

    var body: some View {
        @Bindable var e = app.enhance
        let cinema = CinemaView(app: app)
        NavigationStack {
            List {
                if case .web = app.display.content {
                    Section {
                        Text(verbatim: tr(
                            "Direct mode: brightness, contrast, colour, hue and warmth reach the page's video. Upscaling, sharpness, AI and the cinema need full processing.",
                            "الوضع المباشر: يصل السطوع والتباين والألوان والتدوير والدفء إلى فيديو الصفحة. رفع الدقة والحدة والذكاء الاصطناعي والصالة تحتاج المعالجة الكاملة."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else if !app.browser.capture.running {
                    Section {
                        Text(verbatim: tr("Press the glasses button to see these settings on the page.",
                                          "اضغط زر النظارة لترى هذه الإعدادات على الصفحة."))
                            .font(.footnote).foregroundStyle(.orange)
                    }
                }
                Section {
                    PresetStrip(enhance: app.enhance)
                    CompareBar(enhance: app.enhance)
                }
                Section(tr("Picture", "الصورة")) {
                    LabeledSlider(tr("Brightness", "السطوع"), value: $e.settings.brightness, range: -1...1)
                    LabeledSlider(tr("Contrast", "التباين"), value: $e.settings.contrast, range: -0.5...0.5)
                    LabeledSlider(tr("Saturation", "التشبع"), value: $e.settings.saturation, range: -1...1)
                    LabeledSlider(tr("Sharpness", "الحدة"), value: $e.settings.sharpen, range: 0...1)
                    LabeledSlider(tr("Black level (OLED)", "مستوى الأسود (OLED)"), value: $e.settings.blackLevel,
                                  range: -1...1)
                    Button(tr("Reset picture", "إعادة ضبط الصورة"), systemImage: "arrow.counterclockwise") {
                        // Keeps the lens calibration of the glasses.
                        let old = app.enhance.settings
                        var fresh = ColorSettings()
                        fresh.redX = old.redX
                        fresh.redY = old.redY
                        fresh.blueX = old.blueX
                        fresh.blueY = old.blueY
                        fresh.redScale = old.redScale
                        fresh.blueScale = old.blueScale
                        fresh.distortion = old.distortion
                        app.enhance.settings = fresh
                    }
                }
                AIControls(app: app)
                cinema.displayMode
                cinema.screenSettings
                Section(tr("All picture settings", "كل إعدادات الصورة")) {
                    NavigationLink(tr("Light and colour", "الإضاءة واللون")) { LightView(app: app) }
                    NavigationLink(tr("Colour wheels and curves", "عجلات الألوان والمنحنيات")) {
                        GradingView(app: app)
                    }
                    NavigationLink(tr("Colour by hue", "الألوان كل على حدة")) { HueView(app: app) }
                    NavigationLink(tr("Film look", "الطابع السينمائي")) { FilmView(app: app) }
                    NavigationLink(tr("Detail and restoration", "التفاصيل والترميم")) { DetailView(app: app) }
                }
                Section {
                    Text(verbatim: tr(
                        "Sound settings and subtitles work on your own videos only: the page plays its own sound.",
                        "إعدادات الصوت والترجمة تعمل على فيديوهاتك فقط، فالصفحة تشغّل صوتها بنفسها."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(tr("Settings on the glasses", "إعدادات النظارة"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.fraction(0.5)])
        .presentationBackgroundInteraction(.enabled)
        .presentationContentInteraction(.scrolls)
    }
}
