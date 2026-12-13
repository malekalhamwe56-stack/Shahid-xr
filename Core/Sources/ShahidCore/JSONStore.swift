import Foundation

/// Small atomic JSON persistence.
public struct JSONStore<Value: Codable & Sendable>: Sendable {
    public let file: URL

    public init(directory: URL, name: String) {
        file = directory.appendingPathComponent(name + ".json")
    }

    public func load() -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    @discardableResult
    public func save(_ value: Value) -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
