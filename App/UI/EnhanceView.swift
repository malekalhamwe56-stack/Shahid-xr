import ShahidCore
import SwiftUI
import UniformTypeIdentifiers

struct EnhanceView: View {
    let app: AppState
    @State private var namingPreset = false
    @State private var presetName = ""
    @State private var importingLUT = false

    var body: some View {
        @Bindable var enhance = app.enhance
        NavigationStack {
            VStack(spacing: 0) {
                if app.player.current != nil {
                    VideoPreview(app: app).aspectRatio(16.0 / 9.0, contentMode: .fit)
                }
                List {
                    Section {
                        PresetStrip(enhance: app.enhance)
                        CompareBar(enhance: app.enhance)
                        Button(tr("Save as preset", "حفظ كإعداد"), systemImage: "square.and.arrow.down") {
                            presetName = ""
                            namingPreset = true
                        }
                        Text(verbatim: tr(
                            "Applies to your videos and to pages such as YouTube shown on the glasses from the browser. Protected services such as Netflix cannot be changed.",
                            "يُطبّق على فيديوهاتك وعلى صفحات مثل يوتيوب المعروضة على النظارة من المتصفح. الخدمات المحمية مثل نتفليكس لا يمكن تعديلها."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        NavigationLink(tr("Light and colour", "الإضاءة واللون")) { LightView(app: app) }
                        NavigationLink(tr("Colour wheels and curves", "عجلات الألوان والمنحنيات")) {
                            GradingView(app: app)
                        }
                        NavigationLink(tr("Colour by hue", "الألوان كل على حدة")) { HueView(app: app) }
                        NavigationLink(tr("Film look", "الطابع السينمائي")) { FilmView(app: app) }
                        NavigationLink(tr("Detail and restoration", "التفاصيل والترميم")) { DetailView(app: app) }
                        NavigationLink(tr("Lens and calibration", "العدسة والمعايرة")) { CalibrationView(app: app) }
                    }
                    Section(tr("Colour table (.cube)", "جدول ألوان (.cube)")) {
                        Picker(tr("Table", "الجدول"), selection: $enhance.settings.lutName) {
                            Text(verbatim: tr("None", "بدون")).tag("")
                            ForEach(app.enhance.lutNames, id: \.self) { Text(verbatim: $0).tag($0) }
                        }
                        if !enhance.settings.lutName.isEmpty {
                            LabeledSlider(tr("Strength", "الشدة"), value: $enhance.settings.lutStrength, range: 0...1,
                                          neutral: 1)
                        }
                        Button(tr("Import a table", "استيراد جدول"), systemImage: "cube") { importingLUT = true }
                    }
                    Section {
                        Button(tr("Reset picture", "إعادة ضبط الصورة"), role: .destructive) { app.enhance.reset() }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(Theme.background)
            .navigationTitle(tr("Enhance", "التحسين"))
            .navigationBarTitleDisplayMode(.inline)
            .alert(tr("Save as preset", "حفظ كإعداد"), isPresented: $namingPreset) {
                TextField(tr("Name", "الاسم"), text: $presetName)
                Button(tr("Save", "حفظ")) { app.enhance.savePreset(named: presetName) }
                Button(tr("Cancel", "إلغاء"), role: .cancel) {}
            }
            .alert(tr("That file is not a 3D colour table", "الملف ليس جدول ألوان ثلاثي الأبعاد"),
                   isPresented: $enhance.lutFailed) {
                Button(tr("OK", "حسناً"), role: .cancel) {}
            }
            .fileImporter(isPresented: $importingLUT, allowedContentTypes: [.data, .plainText]) { result in
                if case .success(let url) = result { app.enhance.importLUT(url) }
            }
        }
    }
}

struct LightView: View {
    let app: AppState

    var body: some View {
        @Bindable var e = app.enhance
        List {
            Section(tr("Light", "الإضاءة")) {
                LabeledSlider(tr("Exposure", "التعريض"), value: $e.settings.exposure, range: -1...1)
                LabeledSlider(tr("Brightness", "السطوع"), value: $e.settings.brightness, range: -1...1)
                LabeledSlider(tr("Contrast", "التباين"), value: $e.settings.contrast, range: -0.5...0.5)
                LabeledSlider(tr("Highlights", "الإضاءات"), value: $e.settings.highlights, range: -1...1)
                LabeledSlider(tr("Shadows", "الظلال"), value: $e.settings.shadows, range: -1...1)
                LabeledSlider(tr("Whites", "الأبيض"), value: $e.settings.whites, range: -1...1)
                LabeledSlider(tr("Blacks", "الأسود"), value: $e.settings.blacks, range: -1...1)
                LabeledSlider(tr("Gamma", "جاما"), value: $e.settings.gamma, range: 0.6...1.6, neutral: 1)
                LabeledSlider(tr("Black level (OLED)", "مستوى الأسود (OLED)"), value: $e.settings.blackLevel,
                              range: -1...1)
            }
            Section(tr("Colour", "اللون")) {
                LabeledSlider(tr("Saturation", "التشبع"), value: $e.settings.saturation, range: -1...1)
                LabeledSlider(tr("Vibrance", "الحيوية"), value: $e.settings.vibrance, range: -1...1)
                LabeledSlider(tr("Temperature", "الحرارة"), value: $e.settings.temperature, range: -1...1)
                LabeledSlider(tr("Tint", "الصبغة"), value: $e.settings.tint, range: -1...1)
                LabeledSlider(tr("Hue", "تدوير الألوان"), value: $e.settings.hue, range: -1...1)
                LabeledSlider(tr("Blue light reduction", "تقليل الضوء الأزرق"), value: $e.settings.blueReduction,
                              range: 0...1)
            }
        }
        .preview(app)
        .navigationTitle(tr("Light and colour", "الإضاءة واللون"))
    }
}

struct GradingView: View {
    let app: AppState
    @State private var channel = 0

    var body: some View {
        @Bindable var e = app.enhance
        List {
            Section(tr("Colour wheels", "عجلات الألوان")) {
                HStack(spacing: 12) {
                    ColorWheel(title: tr("Shadows", "الظلال"), value: $e.settings.lift)
                    ColorWheel(title: tr("Middle", "الوسط"), value: $e.settings.mid)
                    ColorWheel(title: tr("Highlights", "الإضاءات"), value: $e.settings.gain)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            Section(tr("Curves", "المنحنيات")) {
                Picker(tr("Channel", "القناة"), selection: $channel) {
                    Text(verbatim: tr("All", "الكل")).tag(0)
                    Text(verbatim: tr("Red", "أحمر")).tag(1)
                    Text(verbatim: tr("Green", "أخضر")).tag(2)
                    Text(verbatim: tr("Blue", "أزرق")).tag(3)
                }
                .pickerStyle(.segmented)
                let curve = binding
                CurveGraph(curve: curve.wrappedValue, color: [Color.white, .red, .green, .blue][channel])
                    .frame(height: 160)
                    .environment(\.layoutDirection, .leftToRight)
                LabeledSlider(tr("Dark tones", "الدرجات الداكنة"), value: curve.low, range: -0.2...0.2)
                LabeledSlider(tr("Middle tones", "الدرجات الوسطى"), value: curve.mid, range: -0.25...0.25)
                LabeledSlider(tr("Light tones", "الدرجات الفاتحة"), value: curve.high, range: -0.2...0.2)
            }
        }
        .preview(app)
        .navigationTitle(tr("Wheels and curves", "العجلات والمنحنيات"))
    }

    private var binding: Binding<Curve> {
        @Bindable var e = app.enhance
        return switch channel {
        case 1: $e.settings.red
        case 2: $e.settings.green
        case 3: $e.settings.blue
        default: $e.settings.master
        }
    }
}

struct HueView: View {
    let app: AppState
    @State private var band = 0

    var body: some View {
        @Bindable var e = app.enhance
        List {
            Section {
                HStack {
                    ForEach(0..<8, id: \.self) { index in
                        Button {
                            band = index
                        } label: {
                            Circle()
                                .fill(Color(hue: Double(HueBand.centres[index]) / 360, saturation: 0.85,
                                            brightness: 0.95))
                                .overlay(Circle().stroke(.white, lineWidth: band == index ? 3 : 0))
                                .frame(maxWidth: .infinity)
                                .aspectRatio(1, contentMode: .fit)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr(HueBand.english[index], HueBand.arabic[index]))
                    }
                }
                Text(verbatim: tr(HueBand.english[band], HueBand.arabic[band])).font(.headline)
                LabeledSlider(tr("Hue", "الدرجة"), value: $e.settings.bands[band].hue, range: -1...1)
                LabeledSlider(tr("Saturation", "التشبع"), value: $e.settings.bands[band].saturation, range: -1...1)
                LabeledSlider(tr("Lightness", "الإضاءة"), value: $e.settings.bands[band].luminance, range: -1...1)
            }
        }
        .preview(app)
        .navigationTitle(tr("Colour by hue", "الألوان كل على حدة"))
    }
}

struct FilmView: View {
    let app: AppState

    var body: some View {
        @Bindable var e = app.enhance
        List {
            Section(tr("Film stocks and styles", "أفلام خام وأساليب")) {
                ForEach(ColorPreset.builtIn.filter { $0.group == .film || $0.group == .style }) { preset in
                    Button(preset.localizedName) { app.enhance.apply(preset) }
                }
            }
            Section(tr("Fine control", "تحكم دقيق")) {
                LabeledSlider(tr("Grain", "الحبيبات"), value: $e.settings.grain, range: 0...1)
                LabeledSlider(tr("Grain size", "حجم الحبيبات"), value: $e.settings.grainSize, range: 0...1,
                              neutral: 0.3)
                LabeledSlider(tr("Vignette", "تعتيم الأطراف"), value: $e.settings.vignette, range: 0...1)
                LabeledSlider(tr("Faded blacks", "أسود باهت"), value: $e.settings.fade, range: 0...1)
                LabeledSlider(tr("Soft highlights", "إضاءات ناعمة"), value: $e.settings.rolloff, range: 0...1)
            }
        }
        .preview(app)
        .navigationTitle(tr("Film look", "الطابع السينمائي"))
    }
}

struct DetailView: View {
    let app: AppState

    var body: some View {
        @Bindable var e = app.enhance
        List {
            Section(tr("Sharpness and contrast", "الحدة والتباين")) {
                LabeledSlider(tr("Sharpness", "الحدة"), value: $e.settings.sharpen, range: 0...1)
                LabeledSlider(tr("Fine texture", "التفاصيل الدقيقة"), value: $e.settings.texture, range: 0...1)
                LabeledSlider(tr("Faces", "الوجوه"), value: $e.settings.faceDetail, range: 0...1)
                LabeledSlider(tr("Local contrast", "التباين الموضعي"), value: $e.settings.localContrast, range: 0...1)
                LabeledSlider(tr("Open shadows", "فتح الظلال"), value: $e.settings.localShadows, range: 0...1)
                LabeledSlider(tr("Protect highlights", "حماية الإضاءات"), value: $e.settings.highlightProtection,
                              range: 0...1, neutral: 0.5)
            }
            Section(tr("Restoration", "الترميم")) {
                LabeledSlider(tr("Noise", "التشويش"), value: $e.settings.denoise, range: 0...1)
                LabeledSlider(tr("Colour noise", "تشويش الألوان"), value: $e.settings.chromaDenoise, range: 0...1)
                LabeledSlider(tr("Compression blocks", "مربعات الضغط"), value: $e.settings.deblock, range: 0...1)
                LabeledSlider(tr("Colour banding", "تدرّج متقطع"), value: $e.settings.deband, range: 0...1)
                LabeledSlider(tr("Film scratches", "خدوش الفيلم"), value: $e.settings.scratchRemoval, range: 0...1)
                Text(verbatim: tr("For noise that changes from frame to frame, turn on the AI cleaner in Cinema.",
                                  "للتشويش المتغير بين الإطارات فعّل الإزالة الذكية من شاشة السينما."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .preview(app)
        .navigationTitle(tr("Detail and restoration", "التفاصيل والترميم"))
    }
}

extension View {
    /// Keeps the video in sight while adjusting it.
    @MainActor
    func preview(_ app: AppState) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            if app.player.current != nil {
                VStack(spacing: 4) {
                    VideoPreview(app: app).aspectRatio(16.0 / 9.0, contentMode: .fit).frame(maxHeight: 220)
                    CompareStrip(enhance: app.enhance)
                }
                .background(Theme.background)
            }
        }
    }
}

private struct CompareStrip: View {
    let enhance: EnhanceModel

    var body: some View {
        @Bindable var enhance = enhance
        Picker(tr("Compare", "مقارنة"), selection: $enhance.compare) {
            Text(verbatim: tr("Enhanced", "محسّنة")).tag(CompareMode.enhanced)
            Text(verbatim: tr("Original", "الأصلية")).tag(CompareMode.original)
            Text(verbatim: tr("Split", "مقسومة")).tag(CompareMode.split)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }
}

/// Drag inside the circle: direction picks the colour, distance its strength.
struct ColorWheel: View {
    let title: String
    @Binding var value: RGB

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { space in
                let radius = min(space.size.width, space.size.height) / 2
                let point = position
                ZStack {
                    Circle().fill(AngularGradient(colors: (0...12).map {
                        Color(hue: Double($0) / 12, saturation: 0.9, brightness: 0.9)
                    }, center: .center, startAngle: .zero, endAngle: .degrees(-360)))
                    Circle().fill(RadialGradient(colors: [.gray, .gray.opacity(0)], center: .center,
                                                 startRadius: 0, endRadius: radius))
                    Circle()
                        .stroke(.white, lineWidth: 3)
                        .frame(width: 16, height: 16)
                        .offset(x: point.x * radius * 0.85, y: -point.y * radius * 0.85)
                }
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let x = (drag.location.x - space.size.width / 2) / radius
                    let y = -(drag.location.y - space.size.height / 2) / radius
                    set(x: Float(x), y: Float(y))
                })
            }
            .aspectRatio(1, contentMode: .fit)
            Text(verbatim: title).font(.caption)
            Button(tr("Reset", "تصفير")) { value = RGB() }
                .font(.caption2)
                .buttonStyle(.borderless)
                .disabled(value == RGB())
        }
    }

    /// Red at 0 degrees, green at 120, blue at 240.
    private func set(x: Float, y: Float) {
        let distance = min((x * x + y * y).squareRoot(), 1)
        let angle = atan2(y, x)
        let third = 2 * Float.pi / 3
        value = RGB(cos(angle) * distance, cos(angle - third) * distance, cos(angle + third) * distance)
    }

    private var position: CGPoint {
        let x = (2 * value.r - value.g - value.b) / 3
        let y = (value.g - value.b) / Float(3).squareRoot()
        return CGPoint(x: CGFloat(x), y: CGFloat(y))
    }
}

private struct CurveGraph: View {
    let curve: Curve
    let color: Color

    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for i in 1..<4 {
                let x = size.width * CGFloat(i) / 4, y = size.height * CGFloat(i) / 4
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.gray.opacity(0.3)))
            var line = Path()
            for i in 0...64 {
                let x = Float(i) / 64
                let point = CGPoint(x: CGFloat(x) * size.width, y: CGFloat(1 - curve.value(x)) * size.height)
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            context.stroke(line, with: .color(color), lineWidth: 2.5)
        }
    }
}

struct PresetStrip: View {
    let enhance: EnhanceModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(ColorPreset.builtIn.filter { $0.group == .cinema } + enhance.customPresets) { preset in
                    Button {
                        enhance.apply(preset)
                    } label: {
                        Text(verbatim: preset.localizedName)
                    }
                    .buttonStyle(.bordered)
                    .tint(preset.applied(over: enhance.settings) == enhance.settings ? Theme.accent : .gray)
                    .contextMenu {
                        if enhance.customPresets.contains(preset) {
                            Button(tr("Delete", "حذف"), role: .destructive) { enhance.deletePreset(preset) }
                        }
                    }
                }
            }
        }
    }
}

struct CompareBar: View {
    let enhance: EnhanceModel

    var body: some View {
        @Bindable var enhance = enhance
        VStack(spacing: 8) {
            Picker(tr("Compare", "مقارنة"), selection: $enhance.compare) {
                Text(verbatim: tr("Enhanced", "محسّنة")).tag(CompareMode.enhanced)
                Text(verbatim: tr("Original", "الأصلية")).tag(CompareMode.original)
                Text(verbatim: tr("Split", "مقسومة")).tag(CompareMode.split)
            }
            .pickerStyle(.segmented)
            Text(verbatim: enhance.holdingOriginal ? tr("Showing original", "تعرض الأصلية")
                 : tr("Hold here to see the original", "اضغط مطوّلاً لرؤية الأصلية"))
                .font(.footnote)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.gray.opacity(enhance.holdingOriginal ? 0.5 : 0.2),
                            in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 3600, maximumDistance: 60) {
                } onPressingChanged: { pressing in
                    enhance.holdingOriginal = pressing
                }
        }
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var neutral: Float = 0

    init(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, neutral: Float = 0) {
        self.title = title
        _value = value
        self.range = range
        self.neutral = neutral
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(verbatim: title)
                Spacer()
                Text(verbatim: String(format: "%.2f", value)).monospacedDigit().foregroundStyle(.secondary)
                Button {
                    value = neutral
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(value == neutral)
                .accessibilityLabel(tr("Reset", "تصفير"))
            }
            .font(.subheadline)
            Slider(value: $value, in: range)
        }
    }
}
