import PhotosUI
import ShahidCore
import SwiftUI
import UniformTypeIdentifiers

struct CinemaView: View {
    let app: AppState
    @State private var importingFile = false
    @State private var picked: PhotosPickerItem?

    var body: some View {
        @Bindable var library = app.library
        @Bindable var player = app.player
        NavigationStack {
            List {
                if app.player.current != nil {
                    nowPlaying
                    displayMode
                    AIControls(app: app)
                    moreForVideo
                    screenSettings
                }
                librarySection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(tr("Cinema", "السينما"))
        }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.movie],
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                for url in urls { await app.library.add(url) }
            }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let movie = try? await item.loadTransferable(type: PickedMovie.self) {
                    let stamp = Date().formatted(.iso8601.year().month().day())
                    await app.library.add(movie.url, preferredName: "Video \(stamp)")
                    try? FileManager.default.removeItem(at: movie.url)
                } else {
                    app.library.importFailed = true
                }
                picked = nil
            }
        }
        .alert(tr("The video could not be opened", "تعذّر فتح الفيديو"), isPresented: $library.importFailed) {
            Button(tr("OK", "حسناً"), role: .cancel) {}
        }
        .alert(tr("This video is copy-protected and cannot be processed", "هذا الفيديو محمي ولا يمكن معالجته"),
               isPresented: $player.protectedContent) {
            Button(tr("OK", "حسناً"), role: .cancel) {}
        }
    }

    private var nowPlaying: some View {
        Section {
            VideoPreview(app: app)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .listRowInsets(EdgeInsets())
                .gesture(DragGesture().onChanged { value in
                    guard app.player.stageMode != .screen else { return }
                    app.headLook.drag(dx: Float(value.velocity.width) * 0.00004,
                                      dy: Float(value.velocity.height) * 0.00003)
                })
            Text(verbatim: app.player.current?.name ?? "").font(.headline).lineLimit(2)
            if app.player.isHDR {
                Label(tr("HDR source, converted to SDR by iOS", "مصدر HDR يحوّله iOS إلى SDR"), systemImage: "sun.max")
                    .font(.footnote)
            }
            transport
            CompareBar(enhance: app.enhance)
            HStack {
                Button(tr("Save moment", "احفظ اللقطة"), systemImage: "camera.viewfinder") {
                    if app.memories.snapshot() { app.control.show("📸") }
                }
                Spacer()
                Button(tr("Close video", "إغلاق الفيديو"), role: .destructive) { app.closeVideo() }
            }
            .buttonStyle(.borderless)
        }
    }

    /// Timelines read left to right in Arabic too.
    private var transport: some View {
        VStack {
            Slider(value: Binding(get: { app.player.position }, set: { app.player.seek(to: $0) }),
                   in: 0...max(app.player.duration, 1))
            HStack {
                Text(verbatim: time(app.player.position))
                Spacer()
                Text(verbatim: time(app.player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            HStack(spacing: 40) {
                Button { app.player.skip(by: -10) } label: { Image(systemName: "gobackward.10") }
                    .accessibilityLabel(tr("Back 10 seconds", "رجوع 10 ثوانٍ"))
                Button { app.player.togglePlay() } label: {
                    Image(systemName: app.player.isPlaying ? "pause.fill" : "play.fill")
                }
                .accessibilityLabel(tr("Play or pause", "تشغيل أو إيقاف"))
                Button { app.player.skip(by: 10) } label: { Image(systemName: "goforward.10") }
                    .accessibilityLabel(tr("Forward 10 seconds", "تقديم 10 ثوانٍ"))
            }
            .font(.title)
            .buttonStyle(.borderless)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var displayMode: some View {
        @Bindable var player = app.player
        @Bindable var headLook = app.headLook
        return Section(tr("Where it plays", "مكان العرض")) {
            Picker(tr("Mode", "الوضع"), selection: $player.stageMode) {
                Text(verbatim: tr("Screen", "شاشة")).tag(StageMode.screen)
                Text(verbatim: tr("Cinema", "صالة")).tag(StageMode.room)
                Text(verbatim: "360°").tag(StageMode.sphere360)
                Text(verbatim: "180°").tag(StageMode.sphere180)
            }
            .pickerStyle(.segmented)
            if app.player.stageMode != .screen {
                Picker(tr("Look around with", "النظر حولك عبر"), selection: $headLook.source) {
                    Text(verbatim: tr("Finger", "الإصبع")).tag(HeadLookModel.Source.drag)
                    Text(verbatim: "AirPods").tag(HeadLookModel.Source.airPods)
                    Text(verbatim: tr("iPhone motion", "حركة الآيفون")).tag(HeadLookModel.Source.phone)
                }
                if app.headLook.unavailable {
                    Text(verbatim: tr("Motion is not available from this source.", "الحركة غير متاحة من هذا المصدر."))
                        .font(.footnote).foregroundStyle(.orange)
                }
                Button(tr("Recenter", "إعادة التوسيط"), systemImage: "scope") { app.headLook.recenter() }
                Text(verbatim: tr("Drag on the picture to look around.", "اسحب على الصورة لتنظر حولك."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if app.player.stageMode == .room {
                NavigationLink(tr("Choose the cinema", "اختر الصالة")) { XRStudioView(app: app) }
            }
        }
    }

    private var moreForVideo: some View {
        Section {
            NavigationLink {
                SubtitleView(app: app)
            } label: {
                Label(tr("Subtitles, translation and dubbing", "الترجمة والدبلجة"), systemImage: "captions.bubble")
            }
            NavigationLink {
                AudioView(app: app)
            } label: {
                Label(tr("Sound", "الصوت"), systemImage: "speaker.wave.3")
            }
            NavigationLink {
                QueueView(app: app)
            } label: {
                Label(tr("Save a processed copy", "احفظ نسخة محسّنة"), systemImage: "square.and.arrow.down.on.square")
            }
            NavigationLink {
                CompanionView(app: app)
            } label: {
                Label(tr("About this film", "عن هذا الفيلم"), systemImage: "info.circle")
            }
        }
    }

    private var screenSettings: some View {
        @Bindable var player = app.player
        return Section(tr("Glasses screen", "شاشة النظارة")) {
            LabeledSlider(tr("Screen size", "حجم الشاشة"), value: $player.setup.size, range: 0.3...1, neutral: 1)
            LabeledSlider(tr("Horizontal position", "الموضع الأفقي"), value: $player.setup.horizontal, range: -1...1)
            LabeledSlider(tr("Vertical position", "الموضع العمودي"), value: $player.setup.vertical, range: -1...1)
            Picker(tr("Aspect ratio", "نسبة الأبعاد"), selection: $player.setup.aspect) {
                Text(verbatim: tr("Original", "الأصلية")).tag(AspectChoice.source)
                Text(verbatim: "16:9").tag(AspectChoice.r16x9)
                Text(verbatim: "21:9").tag(AspectChoice.r21x9)
                Text(verbatim: "32:9").tag(AspectChoice.r32x9)
            }
            Toggle(tr("Crop to fill", "قص للملء"), isOn: $player.setup.fill)
                .disabled(app.player.setup.aspect == .source)
            Picker(tr("3D video", "فيديو ثلاثي الأبعاد"), selection: $player.setup.layout) {
                Text(verbatim: "2D").tag(SourceLayout.flat)
                Text(verbatim: tr("Side by side", "جنباً إلى جنب")).tag(SourceLayout.sideBySide)
                Text(verbatim: tr("Top and bottom", "فوق وتحت")).tag(SourceLayout.topBottom)
            }
            if !app.display.isConnected {
                Text(verbatim: tr("These settings show on the glasses.", "تظهر هذه الإعدادات على النظارة."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var librarySection: some View {
        Section(tr("Your videos", "فيديوهاتك")) {
            Button(tr("Import from Files", "استيراد من الملفات"), systemImage: "folder") { importingFile = true }
            PhotosPicker(selection: $picked, matching: .videos) {
                Label(tr("Import from Photos", "استيراد من الصور"), systemImage: "photo")
            }
            if app.library.importing { ProgressView() }
            if app.library.videos.isEmpty {
                Text(verbatim: tr("No videos yet. Imported videos stay on this iPhone.",
                                  "لا توجد فيديوهات بعد. تبقى الفيديوهات المستوردة على هذا الآيفون."))
                    .foregroundStyle(.secondary)
            }
            ForEach(app.library.videos) { video in
                Button {
                    app.play(video)
                } label: {
                    Label {
                        Text(verbatim: video.name).lineLimit(2)
                    } icon: {
                        Image(systemName: video == app.player.current ? "play.circle.fill" : "film")
                    }
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button(tr("Delete", "حذف"), role: .destructive) {
                        if video == app.player.current { app.closeVideo() }
                        app.library.delete(video)
                    }
                }
            }
        }
    }

    private func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let tail = String(format: "%02d:%02d", total / 60 % 60, total % 60)
        return total >= 3600 ? "\(total / 3600):\(tail)" : tail
    }
}
