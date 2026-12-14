import AVFoundation
import Observation
import ShahidCore
import UIKit
import UserNotifications

/// The on-phone processing queue. It stands in for cloud processing: nothing is uploaded.
@MainActor
@Observable
final class QueueModel {
    private(set) var queue = JobQueue() {
        didSet { store.save(queue) }
    }
    private(set) var remaining: Double?

    @ObservationIgnored private let store = JSONStore<JobQueue>(directory: Storage.directory, name: "queue")
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runningID: UUID?
    @ObservationIgnored private var started = Date()

    init() {
        var saved = JSONStore<JobQueue>(directory: Storage.directory, name: "queue").load() ?? JobQueue()
        saved.recover()
        queue = saved
    }

    var jobs: [Job] { queue.jobs }

    func add(_ video: VideoItem, options: Job.Options, priority: Int = 0) {
        let app = AppState.shared
        queue.jobs.append(Job(video: video.id, options: options, settings: app.enhance.settings, priority: priority))
        pump()
    }

    func cancel(_ job: Job) {
        if job.id == runningID { task?.cancel() }
        queue.update(job.id) { $0.state = .cancelled }
    }

    func retry(_ job: Job) {
        queue.update(job.id) {
            $0.state = .waiting
            $0.attempts = 0
            $0.message = ""
            $0.progress = 0
        }
        pump()
    }

    func remove(_ job: Job) {
        cancel(job)
        queue.jobs.removeAll { $0.id == job.id }
    }

    func prioritise(_ job: Job) {
        let top = (queue.jobs.map(\.priority).max() ?? 0) + 1
        queue.update(job.id) { $0.priority = top }
        pump()
    }

    /// Starts the next job if nothing is running. Called again whenever something changes.
    func pump() {
        guard task == nil, let job = queue.next(thermal: AppState.shared.performance.thermal) else { return }
        let app = AppState.shared
        guard let video = app.library.videos.first(where: { $0.id == job.video }) else {
            queue.update(job.id) {
                $0.state = .failed
                $0.message = "file missing"
            }
            return pump()
        }
        var suffix: [String] = []
        if job.options.upscale { suffix.append("upscaled") }
        if job.options.interpolate { suffix.append("smooth") }
        if job.options.denoise { suffix.append("clean") }
        if job.options.stabilize { suffix.append("steady") }
        if suffix.isEmpty { suffix.append("enhanced") }
        let name = "\(video.name) - \(suffix.joined(separator: " ")) \(job.id.uuidString.prefix(4))"
        let output = URL.documentsDirectory.appending(path: name + ".mp4")
        let lut = job.settings.lutName.isEmpty ? nil : app.enhance.lut
        let plan = Exporter.Plan(source: video.url, output: output, options: job.options, settings: job.settings,
                                 lut: lut)
        runningID = job.id
        started = Date()
        remaining = nil
        queue.update(job.id) { $0.state = .running }
        UIApplication.shared.isIdleTimerDisabled = true
        let background = UIApplication.shared.beginBackgroundTask { [weak self] in
            // iOS gives no GPU time in the background; the job returns to the queue.
            Task { @MainActor in self?.interrupt() }
        }
        task = Task {
            do {
                try await Exporter.run(plan) { value in
                    Task { @MainActor in AppState.shared.queue.report(job.id, value) }
                }
                queue.update(job.id) {
                    $0.state = .done
                    $0.progress = 1
                    $0.output = output.lastPathComponent
                }
                app.library.refresh()
                notify(name)
            } catch is CancellationError {
                // Either cancelled by the user, or interrupted and back in the queue.
            } catch {
                queue.fail(job.id, message: String(describing: error))
            }
            UIApplication.shared.endBackgroundTask(background)
            UIApplication.shared.isIdleTimerDisabled = app.player.isPlaying
            task = nil
            runningID = nil
            remaining = nil
            pump()
        }
    }

    private func interrupt() {
        guard let runningID else { return }
        queue.update(runningID) {
            $0.state = .waiting
            $0.progress = 0
        }
        task?.cancel()
    }

    private func report(_ id: UUID, _ value: Double) {
        guard id == runningID, let job = queue.jobs.first(where: { $0.id == id }), job.state == .running,
              value - job.progress > 0.004 || value >= 1 else { return }
        queue.update(id) { $0.progress = value }
        remaining = JobQueue.remaining(progress: value, elapsed: Date().timeIntervalSince(started))
    }

    private func notify(_ name: String) {
        let center = UNUserNotificationCenter.current()
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = AppState.isArabic ? "اكتملت المعالجة" : "Processing finished"
            content.body = name
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content,
                                                        trigger: nil))
        }
    }
}
