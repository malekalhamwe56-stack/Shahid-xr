import ShahidCore
import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceView: View {
    let app: AppState
    @State private var panel = 0
    @State private var address = ""
    @State private var importing = false

    var body: some View {
        @Bindable var workspaces = app.workspaces
        List {
            if let active = app.workspaces.active {
                Section(tr("On the glasses: ", "على النظارة: ") + active.name) {
                    Picker(tr("Panel", "النافذة"), selection: $panel) {
                        ForEach(active.panels.indices, id: \.self) { index in
                            Text(verbatim: "\(index + 1) · \(name(active.panels[index]))").tag(index)
                        }
                    }
                    HStack {
                        TextField(tr("Address for this panel", "عنوان لهذه النافذة"), text: $address)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.webSearch)
                        Button(tr("Go", "اذهب")) {
                            app.workspaces.load(address, panel: panel)
                            address = ""
                        }
                    }
                    HStack {
                        Button(tr("Scroll up", "للأعلى"), systemImage: "arrow.up") {
                            app.workspaces.scroll(panel: panel, by: -1)
                        }
                        Spacer()
                        Button(tr("Scroll down", "للأسفل"), systemImage: "arrow.down") {
                            app.workspaces.scroll(panel: panel, by: 1)
                        }
                    }
                    .buttonStyle(.bordered)
                    Button(tr("Close workspace", "إغلاق المساحة"), role: .destructive) { app.workspaces.close() }
                }
            }
            Section(tr("Start from a template", "ابدأ من قالب")) {
                ForEach(SpatialWorkspace.templates(arabic: AppState.isArabic)) { template in
                    row(template)
                }
            }
            if !app.workspaces.saved.isEmpty {
                Section(tr("Saved", "المحفوظة")) {
                    ForEach(app.workspaces.saved) { workspace in
                        row(workspace)
                            .swipeActions {
                                Button(tr("Delete", "حذف"), role: .destructive) { app.workspaces.delete(workspace) }
                            }
                    }
                }
            }
            Section(tr("Notes panel text", "نص نافذة الملاحظات")) {
                TextEditor(text: $workspaces.notes).frame(minHeight: 100)
            }
            Section(tr("Document panel", "نافذة المستند")) {
                Button(tr("Open a PDF beside a web page", "افتح PDF بجانب صفحة ويب"), systemImage: "doc.richtext") {
                    importing = true
                }
            }
            if !app.display.isConnected {
                Text(verbatim: tr("Connect the glasses to see the panels.", "وصّل النظارة لرؤية النوافذ."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("Workspace", "مساحة العمل"))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result, let name = app.workspaces.importDocument(url) else { return }
            let workspace = SpatialWorkspace(name: url.deletingPathExtension().lastPathComponent, layout: .sideBySide,
                                             panels: [.document(name), .web("https://www.google.com")])
            app.workspaces.save(workspace)
            app.workspaces.open(workspace)
        }
    }

    private func row(_ workspace: SpatialWorkspace) -> some View {
        Button {
            app.workspaces.save(workspace)
            app.workspaces.open(workspace)
            panel = 0
        } label: {
            HStack {
                Image(systemName: "rectangle.split.3x1").foregroundStyle(Theme.cyan)
                Text(verbatim: workspace.name)
                Spacer()
                Text(verbatim: "\(workspace.panels.count)").foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }

    private func name(_ content: PanelContent) -> String {
        switch content {
        case .web(let address): URL(string: address)?.host() ?? address
        case .document(let file): file
        case .notes: tr("Notes", "ملاحظات")
        case .video: tr("Video", "فيديو")
        }
    }
}

struct WatchTogetherView: View {
    let app: AppState
    @State private var draft = ""

    var body: some View {
        @Bindable var social = app.social
        List {
            Section {
                Text(verbatim: tr(
                    "Uses SharePlay over FaceTime. Everyone needs the app and their own copy of the same video; only play, pause, position and messages are shared.",
                    "يعمل عبر SharePlay في FaceTime. يحتاج كل شخص للتطبيق ونسخته من الفيديو نفسه، ولا يُشارك إلا التشغيل والإيقاف والموضع والرسائل."))
                    .font(.footnote).foregroundStyle(.secondary)
                TextField(tr("Your name", "اسمك"), text: $social.name)
                Button(tr("Watch this video together", "شاهدوا هذا الفيديو معاً"), systemImage: "shareplay") {
                    app.social.share()
                }
                .disabled(app.social.active)
                if app.social.active {
                    LabeledContent(tr("People", "المشاهدون"), value: "\(app.social.participants)")
                    Button(tr("Leave", "مغادرة"), role: .destructive) { app.social.leave() }
                }
                if let message = app.social.message { Text(verbatim: message).font(.footnote).foregroundStyle(.orange) }
            }
            if app.social.active {
                Section(tr("Chat", "المحادثة")) {
                    ForEach(app.social.chat) { line in
                        Text(verbatim: "\(line.name): \(line.text)")
                    }
                    HStack {
                        TextField(tr("Message", "رسالة"), text: $draft).onSubmit(send)
                        Button(tr("Send", "إرسال"), action: send).disabled(draft.isEmpty)
                    }
                }
            }
        }
        .navigationTitle(tr("Watch together", "المشاهدة الجماعية"))
    }

    private func send() {
        app.social.send(draft)
        draft = ""
    }
}

struct ControlsView: View {
    let app: AppState

    var body: some View {
        @Bindable var control = app.control
        @Bindable var hud = app.hud
        List {
            Section(tr("Hand gestures", "إيماءات اليد")) {
                Toggle(tr("Watch my hand with the front camera", "تابع يدي بالكاميرا الأمامية"),
                       isOn: $control.gesturesEnabled)
                Text(verbatim: tr(
                    "Hold an open palm: play or pause. Swipe left or right: 10 seconds. Up or down: screen size. Victory sign: save the moment. The phone must see your hand.",
                    "كف مفتوحة ثابتة: تشغيل/إيقاف. سحب يميناً أو يساراً: 10 ثوانٍ. للأعلى أو الأسفل: حجم الشاشة. إشارة النصر: حفظ اللقطة. يجب أن يرى الهاتف يدك."))
                    .font(.footnote).foregroundStyle(.secondary)
                if app.control.cameraDenied {
                    Text(verbatim: tr("Camera access is off in iOS Settings.", "الكاميرا غير مسموحة في إعدادات iOS."))
                        .foregroundStyle(.orange)
                }
            }
            Section(tr("Game controller", "يد التحكم")) {
                LabeledContent(tr("Connected", "المتصلة"),
                               value: app.control.controllerName ?? tr("None", "لا يوجد"))
                Text(verbatim: tr("A play/pause · B recentre · X compare · Y cinema · arrows seek and size · R1 snapshot · right stick look",
                                  "A تشغيل · B توسيط · X مقارنة · Y صالة · الأسهم للتقديم والحجم · R1 لقطة · العصا اليمنى للنظر"))
                    .font(.footnote)
            }
            Section(tr("Keyboard", "لوحة المفاتيح")) {
                Text(verbatim: tr("Space play/pause · arrows seek and size · C compare · V cinema · R recentre · S snapshot",
                                  "مسافة تشغيل · الأسهم للتقديم والحجم · C مقارنة · V صالة · R توسيط · S لقطة"))
                    .font(.footnote)
            }
            Section(tr("Eye comfort", "راحة العين")) {
                Picker(tr("Break reminder", "تذكير بالاستراحة"), selection: $hud.breakMinutes) {
                    Text(verbatim: tr("Off", "بدون")).tag(0)
                    ForEach([20, 30, 45, 60], id: \.self) { minutes in
                        Text(verbatim: tr("\(minutes) min", "\(minutes) دقيقة")).tag(minutes)
                    }
                }
            }
        }
        .navigationTitle(tr("Controls", "التحكم"))
    }
}
