import AVFoundation
import Foundation
import GroupActivities
import Observation
import ShahidCore

/// Watching the same film together over SharePlay. Each person needs their own copy of the file;
/// only play, pause, position and chat messages travel between phones.
struct WatchTogether: GroupActivity {
    let videoName: String

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = videoName
        metadata.type = .watchTogether
        return metadata
    }
}

private struct ChatMessage: Codable, Sendable {
    var name: String
    var text: String
}

/// Tells the other players which file is playing, so they match it by name.
private final class CoordinatorDelegate: NSObject, AVPlayerPlaybackCoordinatorDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var name = "video"

    /// Every participant gets this from the shared activity, so their items match.
    func use(_ name: String) {
        lock.withLock { self.name = name }
    }

    func playbackCoordinator(_ coordinator: AVPlayerPlaybackCoordinator,
                             identifierFor playerItem: AVPlayerItem) -> String {
        lock.withLock { name }
    }
}

@MainActor
@Observable
final class SocialModel {
    struct Line: Identifiable {
        let id = UUID()
        var name: String
        var text: String
    }

    private(set) var participants = 0
    private(set) var chat: [Line] = []
    private(set) var message: String?
    var name = AppState.isArabic ? "أنا" : "Me"

    @ObservationIgnored private var session: GroupSession<WatchTogether>?
    @ObservationIgnored private var messenger: GroupSessionMessenger?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private let delegate = CoordinatorDelegate()

    var active: Bool { session != nil }

    /// Listens for invitations for as long as the app runs.
    func start() {
        Task {
            for await session in WatchTogether.sessions() { join(session) }
        }
    }

    func share() {
        guard let video = AppState.shared.player.current else {
            message = AppState.isArabic ? "افتح فيديو أولاً" : "Open a video first"
            return
        }
        message = nil
        Task {
            let activity = WatchTogether(videoName: video.name)
            do {
                if try await !activity.activate() {
                    message = AppState.isArabic ? "ابدأ مكالمة FaceTime ثم أعد المحاولة"
                        : "Start a FaceTime call, then try again"
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func join(_ new: GroupSession<WatchTogether>) {
        leave()
        session = new
        let messenger = GroupSessionMessenger(session: new)
        self.messenger = messenger
        let app = AppState.shared
        if app.player.current == nil {
            if let video = app.library.videos.first(where: { $0.name == new.activity.videoName }) {
                app.play(video)
            } else {
                message = AppState.isArabic ? "استورد الملف نفسه لتشاهد معهم: \(new.activity.videoName)"
                    : "Import the same file to watch along: \(new.activity.videoName)"
            }
        }
        delegate.use(new.activity.videoName)
        app.player.player.playbackCoordinator.delegate = delegate
        app.player.player.playbackCoordinator.coordinateWithSession(new)
        tasks.append(Task {
            for await (received, _) in messenger.messages(of: ChatMessage.self) {
                append(received.name, received.text)
            }
        })
        tasks.append(Task {
            for await people in new.$activeParticipants.values { participants = people.count }
        })
        tasks.append(Task {
            for await state in new.$state.values {
                if case .invalidated = state { leave() }
            }
        })
        new.join()
    }

    func send(_ text: String) {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !trimmed.isEmpty, let messenger else { return }
        append(name, trimmed)
        let outgoing = ChatMessage(name: name, text: trimmed)
        Task { try? await messenger.send(outgoing) }
    }

    func leave() {
        session?.leave()
        session = nil
        messenger = nil
        tasks.forEach { $0.cancel() }
        tasks = []
        participants = 0
        chat = []
    }

    private func append(_ name: String, _ text: String) {
        chat.append(Line(name: name, text: text))
        if chat.count > 100 { chat.removeFirst() }
        AppState.shared.control.show("\(name): \(text)")
    }
}
