import CoreImage
import NaturalLanguage
import Observation
import ShahidCore
import UIKit

/// Snapshots and notes the user saved, searchable offline.
@MainActor
@Observable
final class MemoryModel {
    private(set) var items: [Memory] {
        didSet { store.save(items) }
    }

    @ObservationIgnored private let store = JSONStore<[Memory]>(directory: Storage.directory, name: "memories")
    @ObservationIgnored private let folder = Storage.folder("memories")

    init() {
        items = JSONStore<[Memory]>(directory: Storage.directory, name: "memories").load() ?? []
    }

    var collections: [String] { Array(Set(items.map(\.collection).filter { !$0.isEmpty })).sorted() }

    func image(of memory: Memory) -> UIImage? {
        memory.image.isEmpty ? nil : UIImage(contentsOfFile: folder.appending(path: memory.image).path)
    }

    /// Saves the picture now playing with its time.
    @discardableResult
    func snapshot(title: String = "", note: String = "", tags: [String] = [], collection: String = "") -> Bool {
        let app = AppState.shared
        guard let video = app.player.current, let buffer = app.player.frames.pixelBuffer else { return false }
        var image = CIImage(cvPixelBuffer: buffer)
        switch app.player.rotation {
        case 1: image = image.oriented(.right)
        case 2: image = image.oriented(.down)
        case 3: image = image.oriented(.left)
        default: break
        }
        let name = UUID().uuidString + ".jpg"
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CIContext().jpegRepresentation(of: image, colorSpace: space),
              (try? data.write(to: folder.appending(path: name))) != nil
        else { return false }
        items.insert(Memory(title: title.isEmpty ? video.name : title, note: note, tags: tags,
                            collection: collection, video: video.id, time: app.player.position, image: name),
                     at: 0)
        return true
    }

    func add(_ memory: Memory) { items.insert(memory, at: 0) }

    func update(_ memory: Memory) {
        guard let index = items.firstIndex(where: { $0.id == memory.id }) else { return }
        items[index] = memory
    }

    func delete(_ memory: Memory) {
        if !memory.image.isEmpty { try? FileManager.default.removeItem(at: folder.appending(path: memory.image)) }
        items.removeAll { $0.id == memory.id }
    }

    /// Word search first; if nothing matches, search by meaning with the built-in sentence model.
    func search(_ query: String) -> [Memory] {
        let words = MemorySearch.search(query, in: items)
        if !words.isEmpty || query.isEmpty { return words }
        let language = NLLanguageRecognizer.dominantLanguage(for: query) ?? .english
        guard let embedding = NLEmbedding.sentenceEmbedding(for: language) else { return [] }
        return items
            .map { ($0, embedding.distance(between: query, and: $0.searchText)) }
            .filter { $0.1 < 1.1 }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    /// Opens the video a memory came from at that moment.
    func open(_ memory: Memory) {
        let app = AppState.shared
        guard let video = app.library.videos.first(where: { $0.id == memory.video }) else { return }
        app.tab = .cinema
        if app.player.current == video {
            app.player.seek(to: memory.time)
        } else {
            app.play(video)
            Task {
                try? await Task.sleep(for: .seconds(1))
                app.player.seek(to: memory.time)
            }
        }
    }
}
