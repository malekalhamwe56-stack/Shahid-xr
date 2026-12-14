import AVFoundation
import Observation
import ShahidCore
import UIKit

/// Voice and text commands, and free questions answered on the phone.
@MainActor
@Observable
final class AssistantModel {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        var fromUser: Bool
        var text: String
    }

    private(set) var messages: [Message] = []
    private(set) var thinking = false
    var speakReplies = false
    var pending: AssistantCommand?
    var voiceFailed: String?
    var voiceLanguage = AppState.isArabic ? "ar-SA" : "en-US"
    let speech = LiveSpeech()

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()

    func send(_ text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        messages.append(Message(fromUser: true, text: input))
        let arabic = Translator.detect([input]) == "ar"
        if let command = CommandParser.parse(input) {
            if command.needsConfirmation {
                pending = command
                reply(arabic ? "هذه العملية ثقيلة. أكّدها من الزر." : "This takes a while. Confirm with the button.")
            } else {
                reply(run(command, arabic: arabic))
            }
            return
        }
        thinking = true
        Task {
            defer { thinking = false }
            do {
                let answer = try await LocalModel.reply(
                    to: input,
                    instructions: "You are the assistant inside a video and XR app. Answer briefly and honestly. "
                        + "You cannot browse the web or see the screen. Say so when you do not know.")
                reply(answer)
            } catch {
                reply(arabic
                    ? "لا أستطيع الإجابة عن هذا على جهازك الآن. تأكد من تفعيل Apple Intelligence وتنزيل الترجمة، أو جرّب أمراً مثل «افتح يوتيوب»."
                    : "I can't answer that on this device right now. Check that Apple Intelligence is on, or try a command like “open YouTube”.")
            }
        }
    }

    func confirm() {
        guard let command = pending else { return }
        pending = nil
        reply(run(command, arabic: AppState.isArabic))
    }

    func toggleVoice() {
        if speech.listening {
            speech.stop()
            return
        }
        voiceFailed = nil
        Task { [self] in
            do {
                try await speech.start(language: voiceLanguage) { [weak self] sentence in
                    self?.speech.stop()
                    self?.send(sentence)
                }
            } catch {
                speech.stop()
                voiceFailed = AppState.isArabic ? "تعذّر تشغيل الميكروفون أو التعرّف على الصوت"
                    : "The microphone or speech recognition could not start"
            }
        }
    }

    private func reply(_ text: String) {
        messages.append(Message(fromUser: false, text: text))
        if messages.count > 60 { messages.removeFirst(messages.count - 60) }
        guard speakReplies else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Translator.detect([text]) == "ar" ? "ar-SA" : "en-US")
        synthesizer.speak(utterance)
    }

    /// Carries out a command and says what happened.
    func run(_ command: AssistantCommand, arabic: Bool) -> String {
        let app = AppState.shared
        let done = arabic ? "تم." : "Done."
        let noVideo = arabic ? "لا يوجد فيديو مفتوح." : "No video is open."
        switch command {
        case .openService(let id):
            guard let service = StreamingService.all.first(where: { $0.id == id }) else { return done }
            app.tab = .streaming
            if service.playback == .browser {
                app.browser.open(service.web)
            } else {
                app.browser.openApp(service)
            }
            return arabic ? "فتحت \(service.name)." : "Opening \(service.name)."
        case .openAddress(let text):
            guard let url = AddressInput.url(from: text) else { return done }
            app.tab = .streaming
            app.browser.open(url)
        case .openTab(let name):
            app.tab = AppTab(name: name)
        case .startCinema:
            app.player.stageMode = .room
            app.tab = .cinema
            if app.player.current == nil, let last = app.library.lastPlayed ?? app.library.videos.first {
                app.play(last)
            } else if app.player.current != nil {
                app.display.show(.video)
            }
            return arabic ? "وضع السينما جاهز." : "Cinema mode is ready."
        case .enhanceAuto:
            app.intelligence.settings.autoColor = true
            return arabic ? "شغّلت التحسين التلقائي." : "Automatic enhancement is on."
        case .preset(let id):
            guard let preset = ColorPreset.find(id) else { return done }
            app.enhance.apply(preset)
            return arabic ? "طبّقت \(preset.arabic)." : "Applied \(preset.english)."
        case .adjust(let parameter, let amount):
            app.enhance.adjust(parameter, by: amount)
        case .screen(let change):
            app.player.setup.size = min(max(app.player.setup.size + change, 0.3), 1)
        case .playPause:
            guard app.player.current != nil else { return noVideo }
            app.player.togglePlay()
        case .play:
            guard app.player.current != nil else {
                guard let last = app.library.lastPlayed else { return noVideo }
                app.play(last)
                return done
            }
            app.player.play()
        case .pause:
            app.player.pause()
        case .skip(let seconds):
            guard app.player.current != nil else { return noVideo }
            app.player.skip(by: seconds)
        case .gamingMode:
            app.intelligence.gaming = true
            app.intelligence.settings.profile = .lowLatency
            app.hud.settings.enabled = true
            if let preset = ColorPreset.find("gaming") { app.enhance.apply(preset) }
            return arabic ? "وضع الألعاب مفعّل." : "Gaming mode is on."
        case .restoreWorkspace:
            guard app.workspaces.restoreLast() else {
                return arabic ? "لا توجد مساحة عمل محفوظة بعد." : "There is no saved workspace yet."
            }
        case .upscale:
            guard let video = app.player.current ?? app.library.lastPlayed else { return noVideo }
            app.queue.add(video, options: .init(upscale: true))
            return arabic ? "أضفت الفيديو إلى طابور المعالجة على الهاتف (لا يوجد سحابة)."
                : "Added to the on-phone processing queue (there is no cloud)."
        case .subtitles(let on):
            app.subtitles.display = on ? .original : .off
        case .translate(let code):
            guard app.player.current != nil else { return noVideo }
            app.subtitles.target = code
            if app.subtitles.cues.isEmpty {
                return arabic ? "استخرج الترجمة أولاً من شاشة السينما." : "Create subtitles first in Cinema."
            }
            app.subtitles.translate()
        case .recenter:
            app.headLook.recenter()
        case .environment(let id):
            app.spatial.select(id)
            app.player.stageMode = .room
        }
        return done
    }
}
