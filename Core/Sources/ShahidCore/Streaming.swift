import Foundation

public struct StreamingService: Sendable, Equatable, Identifiable {
    public enum Playback: Sendable, Equatable {
        /// Plays in the in-app browser.
        case browser
        /// The service steers iPhone users to its own app; browser playback is not guaranteed.
        case officialApp
    }

    public let id: String
    public let name: String
    public let web: URL
    public let appScheme: URL
    public let playback: Playback

    public static let all: [StreamingService] = [
        StreamingService(id: "youtube", name: "YouTube",
                         web: URL(string: "https://www.youtube.com/")!,
                         appScheme: URL(string: "youtube://")!, playback: .browser),
        StreamingService(id: "netflix", name: "Netflix",
                         web: URL(string: "https://www.netflix.com/")!,
                         appScheme: URL(string: "nflx://")!, playback: .officialApp),
        StreamingService(id: "disney", name: "Disney+",
                         web: URL(string: "https://www.disneyplus.com/")!,
                         appScheme: URL(string: "disneyplus://")!, playback: .officialApp),
        StreamingService(id: "prime", name: "Prime Video",
                         web: URL(string: "https://www.primevideo.com/")!,
                         appScheme: URL(string: "aiv://")!, playback: .officialApp)
    ]
}
