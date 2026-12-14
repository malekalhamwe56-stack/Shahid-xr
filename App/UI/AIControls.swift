import ShahidCore
import SwiftUI

/// The on-device AI switches for the current video.
struct AIControls: View {
    let app: AppState

    var body: some View {
        @Bindable var ai = app.intelligence
        let plan = app.performance.plan
        Section(tr("AI on this iPhone", "الذكاء الاصطناعي على الآيفون")) {
            Toggle(tr("Automatic colour and detail", "تحسين تلقائي للون والتفاصيل"), isOn: $ai.settings.autoColor)
            if ai.settings.autoColor || ai.gaming {
                let tags = app.intelligence.report.tags.map { tr($0.english, $0.arabic) }.sorted()
                if !tags.isEmpty {
                    Text(verbatim: tags.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.cyan)
                }
            }
            Toggle(tr("Upscale resolution", "رفع الدقة"), isOn: $ai.settings.upscale)
            Toggle(tr("Smooth motion (new frames)", "حركة أنعم (توليد إطارات)"), isOn: $ai.settings.smooth)
            Toggle(tr("Clean noise over time", "إزالة التشويش الزمني"), isOn: $ai.settings.denoise)
            if ai.settings.denoise {
                LabeledSlider(tr("Strength", "الشدة"), value: $ai.settings.denoiseStrength, range: 0.1...1,
                              neutral: 0.5)
            }
            Toggle(tr("Steady shaky video", "تثبيت الاهتزاز"), isOn: $ai.settings.stabilize)
            if ai.settings.stabilize {
                LabeledSlider(tr("Strength", "الشدة"), value: $ai.settings.stabilizeStrength, range: 0.1...1,
                              neutral: 0.6)
            }
            Toggle(tr("2D to 3D", "تحويل 2D إلى 3D"), isOn: $ai.settings.depth3D)
                .disabled(!app.intelligence.depthAvailable)
            if ai.settings.depth3D {
                LabeledSlider(tr("Depth", "العمق"), value: $ai.settings.depthStrength, range: 0.1...1, neutral: 0.5)
                Toggle(tr("Red/cyan preview", "معاينة بنظارة حمراء وزرقاء"), isOn: $ai.anaglyphPreview)
                Text(verbatim: tr("On the glasses, turn on their 3D (side by side) mode to see depth.",
                                  "على النظارة، فعّل وضع 3D (جنباً إلى جنب) لترى العمق."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Picker(tr("Processing profile", "نمط المعالجة"), selection: $ai.settings.profile) {
                ForEach(ProcessingProfile.allCases, id: \.self) { profile in
                    Text(verbatim: profile.localizedName).tag(profile)
                }
            }
            if (ai.settings.upscale && !plan.superResolution) || (ai.settings.smooth && !plan.interpolation) {
                Text(verbatim: tr("Some stages are paused by the profile or the phone's temperature.",
                                  "بعض المراحل متوقفة بسبب النمط أو حرارة الهاتف."))
                    .font(.footnote).foregroundStyle(.orange)
            }
            if ai.settings.upscale || ai.settings.smooth || ai.settings.denoise || ai.settings.stabilize {
                Text(verbatim: app.player.frames.report)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
    }
}
