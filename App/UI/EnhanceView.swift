import ShahidCore
import SwiftUI

struct EnhanceView: View {
    let app: AppState
    @State private var namingPreset = false
    @State private var presetName = ""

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
                        Button("Save as preset", systemImage: "square.and.arrow.down") {
                            presetName = ""
                            namingPreset = true
                        }
                        Text("Applies to your imported videos. iOS does not let apps change the picture of streaming services.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Section("Light") {
                        LabeledSlider(title: "Exposure", value: $enhance.settings.exposure, range: -1...1)
                        LabeledSlider(title: "Brightness", value: $enhance.settings.brightness, range: -1...1)
                        LabeledSlider(title: "Contrast", value: $enhance.settings.contrast, range: -0.5...0.5)
                        LabeledSlider(title: "Highlights", value: $enhance.settings.highlights, range: -1...1)
                        LabeledSlider(title: "Shadows", value: $enhance.settings.shadows, range: -1...1)
                        LabeledSlider(title: "Whites", value: $enhance.settings.whites, range: -1...1)
                        LabeledSlider(title: "Blacks", value: $enhance.settings.blacks, range: -1...1)
                        LabeledSlider(title: "Gamma", value: $enhance.settings.gamma, range: 0.6...1.6, neutral: 1)
                    }
                    Section("Color") {
                        LabeledSlider(title: "Saturation", value: $enhance.settings.saturation, range: -1...1)
                        LabeledSlider(title: "Vibrance", value: $enhance.settings.vibrance, range: -1...1)
                        LabeledSlider(title: "Temperature", value: $enhance.settings.temperature, range: -1...1)
                        LabeledSlider(title: "Tint", value: $enhance.settings.tint, range: -1...1)
                        LabeledSlider(title: "Hue", value: $enhance.settings.hue, range: -1...1)
                    }
                    Section("Detail") {
                        LabeledSlider(title: "Sharpness", value: $enhance.settings.sharpen, range: 0...1)
                        LabeledSlider(title: "Noise reduction", value: $enhance.settings.denoise, range: 0...1)
                    }
                    alignment
                    Section {
                        Button("Reset picture") { app.enhance.reset() }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(Theme.background)
            .navigationTitle("Enhance")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Save as preset", isPresented: $namingPreset) {
                TextField("Name", text: $presetName)
                Button("Save") { app.enhance.savePreset(named: presetName) }
                Button("Cancel", role: .cancel) {}
            }
        }
        .onDisappear {
            if case .pattern = app.display.content {
                app.display.show(app.player.current == nil ? .mirror : .video)
            }
        }
    }

    private var alignment: some View {
        @Bindable var enhance = app.enhance
        return Section("Color fringe alignment (pixels)") {
            Menu("Show test pattern on glasses", systemImage: "squareshape.split.3x3") {
                ForEach(TestPattern.allCases) { pattern in
                    Button {
                        app.player.pause()
                        app.display.show(.pattern(pattern))
                    } label: {
                        Text(LocalizedStringKey(pattern.rawValue))
                    }
                }
                Button("Stop pattern") { app.display.show(app.player.current == nil ? .mirror : .video) }
            }
            .disabled(!app.display.isConnected)
            LabeledSlider(title: "Red horizontal", value: $enhance.settings.redX, range: -4...4)
            LabeledSlider(title: "Red vertical", value: $enhance.settings.redY, range: -4...4)
            LabeledSlider(title: "Blue horizontal", value: $enhance.settings.blueX, range: -4...4)
            LabeledSlider(title: "Blue vertical", value: $enhance.settings.blueY, range: -4...4)
        }
    }
}

struct PresetStrip: View {
    let enhance: EnhanceModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(ColorPreset.builtIn + enhance.customPresets) { preset in
                    Button {
                        enhance.apply(preset)
                    } label: {
                        Text(verbatim: preset.localizedName)
                    }
                    .buttonStyle(.bordered)
                    .tint(preset.applied(over: enhance.settings) == enhance.settings ? Theme.accent : .gray)
                    .contextMenu {
                        if enhance.customPresets.contains(preset) {
                            Button("Delete", role: .destructive) { enhance.deletePreset(preset) }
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
            Picker("Compare", selection: $enhance.compare) {
                Text("Enhanced").tag(CompareMode.enhanced)
                Text("Original").tag(CompareMode.original)
                Text("Split").tag(CompareMode.split)
            }
            .pickerStyle(.segmented)
            Text(enhance.holdingOriginal ? LocalizedStringKey("Showing original") : LocalizedStringKey("Hold here to see the original"))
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
    let title: LocalizedStringKey
    @Binding var value: Float
    let range: ClosedRange<Float>
    var neutral: Float = 0

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: String(format: "%.2f", value)).monospacedDigit().foregroundStyle(.secondary)
                Button {
                    value = neutral
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(value == neutral)
                .accessibilityLabel(Text("Reset"))
            }
            .font(.subheadline)
            Slider(value: $value, in: range)
        }
    }
}
