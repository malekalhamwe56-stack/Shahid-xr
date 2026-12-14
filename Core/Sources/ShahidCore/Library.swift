import Foundation

public struct Memory: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var created: Date
    public var title: String
    public var note: String
    public var tags: [String]
    public var collection: String
    /// Video name and time, when saved from a film.
    public var video: String
    public var time: Double
    /// Image file name inside the memory folder.
    public var image: String

    public init(id: UUID = UUID(), created: Date = Date(), title: String, note: String = "", tags: [String] = [],
                collection: String = "", video: String = "", time: Double = 0, image: String = "") {
        self.id = id
        self.created = created
        self.title = title
        self.note = note
        self.tags = tags
        self.collection = collection
        self.video = video
        self.time = time
        self.image = image
    }

    public var searchText: String {
        ([title, note, collection, video] + tags).joined(separator: " ")
    }
}

public enum MemorySearch {
    /// Ranks by word matches. "today" and "yesterday" (or اليوم / أمس) filter by date.
    public static func search(_ query: String, in memories: [Memory], now: Date = Date(),
                              calendar: Calendar = .current) -> [Memory] {
        var text = TextMatching.normalise(query)
        var day: Date?
        for (words, offset) in [(["yesterday", "امس", "البارحه"], -1), (["today", "اليوم"], 0)] {
            for word in words where text.contains(word) {
                day = calendar.date(byAdding: .day, value: offset, to: now)
                text = text.replacingOccurrences(of: word, with: " ")
            }
        }
        let filler = ["find", "show", "me", "my", "the", "a", "i", "saved", "about", "scene", "note",
                      "ابحث", "اعرض", "اريد", "عن", "التي", "الذي", "حفظتها", "حفظته", "عندي", "لي"]
        let words = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { !filler.contains($0) }
        let candidates = day.map { wanted in
            memories.filter { calendar.isDate($0.created, inSameDayAs: wanted) }
        } ?? memories
        if words.isEmpty { return candidates.sorted { $0.created > $1.created } }
        let query = words.joined(separator: " ")
        var scored: [(memory: Memory, score: Double)] = []
        for memory in candidates {
            let score = Double(TextMatching.score(query: query, in: memory.searchText))
            if score > 0 { scored.append((memory, score)) }
        }
        scored.sort { first, second in
            if first.score != second.score { return first.score > second.score }
            return first.memory.created > second.memory.created
        }
        return scored.map(\.memory)
    }
}

public struct Job: Codable, Sendable, Equatable, Identifiable {
    public enum State: String, Codable, Sendable {
        case waiting, running, done, failed, cancelled
    }

    public struct Options: Codable, Sendable, Equatable {
        public var upscale = false
        public var interpolate = false
        public var denoise = false
        public var stabilize = false
        public var picture = true

        public init(upscale: Bool = false, interpolate: Bool = false, denoise: Bool = false,
                    stabilize: Bool = false, picture: Bool = true) {
            self.upscale = upscale
            self.interpolate = interpolate
            self.denoise = denoise
            self.stabilize = stabilize
            self.picture = picture
        }
    }

    public var id: UUID
    public var video: String
    public var options: Options
    public var settings: ColorSettings
    public var priority: Int
    public var created: Date
    public var state: State = .waiting
    public var progress: Double = 0
    public var attempts = 0
    public var message = ""
    public var output = ""

    public init(video: String, options: Options, settings: ColorSettings, priority: Int = 0, created: Date = Date()) {
        id = UUID()
        self.video = video
        self.options = options
        self.settings = settings
        self.priority = priority
        self.created = created
    }
}

/// Order, retries and pausing for the on-phone processing queue.
public struct JobQueue: Codable, Sendable, Equatable {
    public var jobs: [Job] = []
    public static let maximumAttempts = 2

    public init() {}

    /// After an app restart, interrupted work goes back in line.
    public mutating func recover() {
        for i in jobs.indices where jobs[i].state == .running {
            jobs[i].state = .waiting
            jobs[i].progress = 0
        }
    }

    public func next(thermal: PerformanceGovernor.Thermal) -> Job? {
        guard thermal != .serious, thermal != .critical, !jobs.contains(where: { $0.state == .running }) else {
            return nil
        }
        return jobs.filter { $0.state == .waiting }
            .sorted { $0.priority != $1.priority ? $0.priority > $1.priority : $0.created < $1.created }
            .first
    }

    public mutating func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[i])
    }

    public mutating func fail(_ id: UUID, message: String) {
        update(id) { job in
            job.attempts += 1
            job.message = message
            job.progress = 0
            job.state = job.attempts < JobQueue.maximumAttempts ? .waiting : .failed
        }
    }

    /// Seconds left, from how fast the job has gone so far.
    public static func remaining(progress: Double, elapsed: Double) -> Double? {
        guard progress > 0.02, progress < 1 else { return nil }
        return elapsed * (1 - progress) / progress
    }
}

/// Where each panel of a multi-screen workspace goes, as fractions of the display.
public enum PanelLayout: String, Codable, Sendable, CaseIterable {
    case single, sideBySide, mainAndSide, columns, grid

    public var capacity: Int {
        switch self {
        case .single: 1
        case .sideBySide: 2
        case .mainAndSide, .columns: 3
        case .grid: 4
        }
    }

    public func rects(count: Int) -> [PixelRect] {
        let n = min(max(count, 0), capacity)
        let all: [PixelRect]
        switch self {
        case .single: all = [PixelRect(x: 0, y: 0, width: 1, height: 1)]
        case .sideBySide:
            all = [PixelRect(x: 0, y: 0, width: 0.5, height: 1), PixelRect(x: 0.5, y: 0, width: 0.5, height: 1)]
        case .mainAndSide:
            all = [PixelRect(x: 0, y: 0, width: 0.66, height: 1), PixelRect(x: 0.66, y: 0, width: 0.34, height: 0.5),
                   PixelRect(x: 0.66, y: 0.5, width: 0.34, height: 0.5)]
        case .columns:
            all = (0..<3).map { PixelRect(x: Float($0) / 3, y: 0, width: 1.0 / 3, height: 1) }
        case .grid:
            all = (0..<4).map { PixelRect(x: Float($0 % 2) / 2, y: Float($0 / 2) / 2, width: 0.5, height: 0.5) }
        }
        return Array(all.prefix(n))
    }
}

/// Content of one workspace panel.
public enum PanelContent: Codable, Sendable, Equatable {
    case web(String)
    case document(String)
    case notes
    case video
}

public struct SpatialWorkspace: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var layout: PanelLayout
    public var panels: [PanelContent]

    public init(id: UUID = UUID(), name: String, layout: PanelLayout, panels: [PanelContent]) {
        self.id = id
        self.name = name
        self.layout = layout
        self.panels = panels
    }

    public static func templates(arabic: Bool) -> [SpatialWorkspace] {
        [
            SpatialWorkspace(name: arabic ? "إنتاجية" : "Productivity", layout: .mainAndSide,
                             panels: [.web("https://www.google.com"), .notes, .web("https://calendar.google.com")]),
            SpatialWorkspace(name: arabic ? "ترفيه" : "Entertainment", layout: .mainAndSide,
                             panels: [.video, .web("https://www.youtube.com"), .web("https://www.imdb.com")]),
            SpatialWorkspace(name: arabic ? "ألعاب" : "Gaming", layout: .mainAndSide,
                             panels: [.web("https://www.xbox.com/play"), .web("https://play.geforcenow.com"), .notes]),
            SpatialWorkspace(name: arabic ? "بحث" : "Research", layout: .columns,
                             panels: [.web("https://www.google.com"), .web("https://www.wikipedia.org"), .notes]),
            SpatialWorkspace(name: arabic ? "تعدد المهام" : "Multitasking", layout: .grid,
                             panels: [.web("https://www.google.com"), .web("https://www.youtube.com"),
                                      .web("https://web.whatsapp.com"), .notes])
        ]
    }
}

/// The on-screen status overlay.
public struct HUDSettings: Codable, Sendable, Equatable {
    public enum Corner: String, Codable, Sendable, CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    public var enabled = false
    public var corner = Corner.topRight
    public var opacity: Float = 0.8
    public var theme = 0
    public var showClock = true
    public var showBattery = true
    public var showNetwork = true
    public var showDisplay = false
    public var showPerformance = true
    public var showProcessing = false

    public init() {}

    public static let themes: [RGB] = [RGB(1, 1, 1), RGB(0.55, 0.45, 1), RGB(0.35, 0.85, 0.95), RGB(0.4, 1, 0.5)]

    public func origin(size: (Float, Float), drawable: (Float, Float), margin: Float) -> (Float, Float) {
        let left = margin, top = margin
        let right = drawable.0 - size.0 - margin, bottom = drawable.1 - size.1 - margin
        switch corner {
        case .topLeft: return (left, top)
        case .topRight: return (right, top)
        case .bottomLeft: return (left, bottom)
        case .bottomRight: return (right, bottom)
        }
    }
}
