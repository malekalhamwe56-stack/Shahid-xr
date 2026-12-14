import CoreTransferable
import Observation
import ShahidCore
import UniformTypeIdentifiers

struct VideoItem: Identifiable, Equatable {
    let url: URL
    var id: String { url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Remembered per video.
struct VideoProfile: Codable, Sendable {
    var position: Double
    var settings: ColorSettings
    var setup: ScreenSetup
    var mode: StageMode?
}

/// Videos the user imported, kept in the app's Documents folder (also visible in the Files app).
@MainActor
@Observable
final class LibraryModel {
    private(set) var videos: [VideoItem] = []
    private(set) var importing = false
    var importFailed = false
    private var profiles: [String: VideoProfile] = [:]
    private var lastPlayedID: String?

    @ObservationIgnored private let folder = URL.documentsDirectory
    @ObservationIgnored private let store = JSONStore<[String: VideoProfile]>(directory: Storage.directory,
                                                                              name: "videos")

    init() {
        profiles = store.load() ?? [:]
        lastPlayedID = UserDefaults.standard.string(forKey: "lastPlayed")
        refresh()
    }

    var lastPlayed: VideoItem? { videos.first { $0.id == lastPlayedID } }

    func refresh() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        videos = files
            .filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .movie) == true }
            .map { VideoItem(url: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Copies a picked file into the library, off the main thread.
    func add(_ source: URL, preferredName: String? = nil) async {
        importing = true
        defer { importing = false }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let base = preferredName ?? source.deletingPathExtension().lastPathComponent
        var destination = folder.appending(path: base + "." + source.pathExtension)
        var number = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appending(path: "\(base) \(number).\(source.pathExtension)")
            number += 1
        }
        let target = destination
        do {
            try await Task.detached { try FileManager.default.copyItem(at: source, to: target) }.value
        } catch {
            importFailed = true
        }
        refresh()
    }

    func delete(_ item: VideoItem) {
        try? FileManager.default.removeItem(at: item.url)
        profiles[item.id] = nil
        store.save(profiles)
        refresh()
    }

    func profile(for item: VideoItem) -> VideoProfile? { profiles[item.id] }

    func store(_ profile: VideoProfile, for item: VideoItem) {
        profiles[item.id] = profile
        store.save(profiles)
    }

    func markPlayed(_ item: VideoItem) {
        lastPlayedID = item.id
        UserDefaults.standard.set(item.id, forKey: "lastPlayed")
    }
}

/// A movie handed over by the Photos picker.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appending(path: UUID().uuidString + "." + received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}
