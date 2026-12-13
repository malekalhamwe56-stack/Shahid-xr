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
                    screenSettings
                }
                librarySection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Cinema")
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
        .alert("The video could not be opened", isPresented: $library.importFailed) {
            Button("OK", role: .cancel) {}
        }
        .alert("This video is copy-protected and cannot be processed", isPresented: $player.protectedContent) {
            Button("OK", role: .cancel) {}
        }
    }

    private var nowPlaying: some View {
        Section {
            VideoPreview(app: app)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .listRowInsets(EdgeInsets())
            Text(verbatim: app.player.current?.name ?? "").font(.headline).lineLimit(2)
            transport
            CompareBar(enhance: app.enhance)
            Button("Close video", role: .destructive) { app.closeVideo() }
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
                    .accessibilityLabel(Text("Back 10 seconds"))
                Button { app.player.togglePlay() } label: {
                    Image(systemName: app.player.isPlaying ? "pause.fill" : "play.fill")
                }
                .accessibilityLabel(Text("Play or pause"))
                Button { app.player.skip(by: 10) } label: { Image(systemName: "goforward.10") }
                    .accessibilityLabel(Text("Forward 10 seconds"))
            }
            .font(.title)
            .buttonStyle(.borderless)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var screenSettings: some View {
        @Bindable var player = app.player
        return Section("Glasses screen") {
            LabeledSlider(title: "Screen size", value: $player.setup.size, range: 0.3...1, neutral: 1)
            LabeledSlider(title: "Horizontal position", value: $player.setup.horizontal, range: -1...1, neutral: 0)
            LabeledSlider(title: "Vertical position", value: $player.setup.vertical, range: -1...1, neutral: 0)
            Picker("Aspect ratio", selection: $player.setup.aspect) {
                Text("Original").tag(AspectChoice.source)
                Text(verbatim: "16:9").tag(AspectChoice.r16x9)
                Text(verbatim: "21:9").tag(AspectChoice.r21x9)
                Text(verbatim: "32:9").tag(AspectChoice.r32x9)
            }
            Toggle("Crop to fill", isOn: $player.setup.fill)
                .disabled(app.player.setup.aspect == .source)
            Picker("3D video", selection: $player.setup.layout) {
                Text("2D").tag(SourceLayout.flat)
                Text("Side by side").tag(SourceLayout.sideBySide)
                Text("Top and bottom").tag(SourceLayout.topBottom)
            }
            if !app.display.isConnected {
                Text("These settings show on the glasses.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var librarySection: some View {
        Section("Your videos") {
            Button("Import from Files", systemImage: "folder") { importingFile = true }
            PhotosPicker(selection: $picked, matching: .videos) {
                Label("Import from Photos", systemImage: "photo")
            }
            if app.library.importing { ProgressView() }
            if app.library.videos.isEmpty {
                Text("No videos yet. Imported videos stay on this iPhone.")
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
                    Button("Delete", role: .destructive) {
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
