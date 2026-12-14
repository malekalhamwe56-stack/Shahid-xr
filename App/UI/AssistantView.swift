import ShahidCore
import SwiftUI

struct AssistantView: View {
    let app: AppState
    @State private var input = ""

    private var suggestions: [String] {
        AppState.isArabic
            ? ["افتح يوتيوب", "ابدأ وضع السينما", "زد الحدة", "وضع الألعاب", "حسّن الجودة"]
            : ["Open YouTube", "Start cinema mode", "Increase sharpness", "Gaming mode", "Enhance video"]
    }

    var body: some View {
        @Bindable var assistant = app.assistant
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        if app.assistant.messages.isEmpty {
                            Text(verbatim: tr(
                                "Ask by voice or text. Commands work offline; open questions need Apple Intelligence.",
                                "اسأل بالصوت أو الكتابة. الأوامر تعمل دون إنترنت، والأسئلة المفتوحة تحتاج Apple Intelligence."))
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        ForEach(app.assistant.messages) { message in
                            Text(verbatim: message.text)
                                .padding(10)
                                .background(message.fromUser ? Theme.accent.opacity(0.35) : Theme.card,
                                            in: RoundedRectangle(cornerRadius: 14))
                                .frame(maxWidth: .infinity, alignment: message.fromUser ? .trailing : .leading)
                                .id(message.id)
                        }
                        if app.assistant.thinking { ProgressView() }
                        if app.assistant.speech.listening {
                            Text(verbatim: app.assistant.speech.partial.isEmpty ? tr("Listening…", "أستمع…")
                                 : app.assistant.speech.partial)
                                .foregroundStyle(Theme.cyan)
                        }
                        if let failure = app.assistant.voiceFailed {
                            Text(verbatim: failure).font(.footnote).foregroundStyle(.orange)
                        }
                        if app.assistant.pending != nil {
                            Button(tr("Confirm", "تأكيد"), systemImage: "checkmark.circle") { app.assistant.confirm() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding()
                }
                .onChange(of: app.assistant.messages.count) {
                    if let last = app.assistant.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(suggestions, id: \.self) { text in
                        Button(text) { app.assistant.send(text) }.buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal)
            }
            HStack {
                Button {
                    app.assistant.toggleVoice()
                } label: {
                    Image(systemName: app.assistant.speech.listening ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.title)
                }
                .accessibilityLabel(tr("Voice", "الصوت"))
                TextField(tr("Type a command or question", "اكتب أمراً أو سؤالاً"), text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(send)
                Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title) }
                    .accessibilityLabel(tr("Send", "إرسال"))
                    .disabled(input.isEmpty)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle(tr("Assistant", "المساعد"))
        .toolbar {
            Menu {
                Toggle(tr("Speak replies", "انطق الردود"), isOn: $assistant.speakReplies)
                Picker(tr("Voice language", "لغة الصوت"), selection: $assistant.voiceLanguage) {
                    Text(verbatim: "العربية").tag("ar-SA")
                    Text(verbatim: "English").tag("en-US")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .onDisappear { app.assistant.speech.stop() }
    }

    private func send() {
        app.assistant.send(input)
        input = ""
    }
}

struct CompanionView: View {
    let app: AppState
    @State private var companion = CompanionModel()

    var body: some View {
        @Bindable var companion = companion
        List {
            Section(tr("Film information", "معلومات الفيلم")) {
                TextField(tr("Film title", "اسم الفيلم"), text: $companion.title)
                    .onSubmit { companion.lookUp() }
                Button(tr("Look up on Wikipedia", "ابحث في ويكيبيديا"), systemImage: "magnifyingglass") {
                    companion.lookUp()
                }
                Toggle(tr("No spoilers", "دون حرق الأحداث"), isOn: $companion.spoilerFree)
                if !companion.summary.isEmpty {
                    if companion.spoilerFree {
                        DisclosureGroup(tr("Show the summary (may reveal the story)", "أظهر الملخص (قد يحرق القصة)")) {
                            Text(verbatim: companion.summary)
                        }
                    } else {
                        Text(verbatim: companion.summary)
                    }
                    if let url = companion.pageURL {
                        Link(tr("Open the article", "افتح المقال"), destination: url)
                    }
                }
            }
            Section(tr("Ask about what you watched", "اسأل عما شاهدت")) {
                Button(tr("Recap so far", "لخّص ما حدث"), systemImage: "text.alignleft") { companion.recap() }
                TextField(tr("Your question", "سؤالك"), text: $companion.question)
                    .onSubmit { companion.ask(companion.question) }
                if companion.busy { ProgressView() }
                if !companion.answer.isEmpty { Text(verbatim: companion.answer) }
                Text(verbatim: tr("Answers use the subtitles up to where you are.",
                                  "تعتمد الإجابات على الترجمة حتى موضع المشاهدة."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("About this film", "عن هذا الفيلم"))
        .onAppear {
            if companion.title.isEmpty { companion.title = app.player.current?.name ?? "" }
        }
    }
}
