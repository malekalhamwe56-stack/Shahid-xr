import ShahidCore
import SwiftUI

struct MemoryView: View {
    let app: AppState
    @State private var query = ""
    @State private var note = ""

    var body: some View {
        List {
            Section {
                TextField(tr("New note", "ملاحظة جديدة"), text: $note, axis: .vertical)
                Button(tr("Save note", "احفظ الملاحظة"), systemImage: "square.and.pencil") {
                    app.memories.add(Memory(title: String(note.prefix(40)), note: note))
                    note = ""
                }
                .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            let found = app.memories.search(query)
            if found.isEmpty {
                Text(verbatim: query.isEmpty
                     ? tr("Saved moments from videos and your notes appear here.", "تظهر هنا لقطاتك المحفوظة وملاحظاتك.")
                     : tr("Nothing found.", "لا توجد نتائج."))
                    .foregroundStyle(.secondary)
            }
            ForEach(found) { memory in
                NavigationLink {
                    MemoryDetail(app: app, memory: memory)
                } label: {
                    HStack {
                        if let image = app.memories.image(of: memory) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 76, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        VStack(alignment: .leading) {
                            Text(verbatim: memory.title).lineLimit(1)
                            Text(verbatim: memory.created.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions {
                    Button(tr("Delete", "حذف"), role: .destructive) { app.memories.delete(memory) }
                }
            }
        }
        .searchable(text: $query, prompt: tr("Search: words, “yesterday”…", "ابحث: كلمات، «أمس»…"))
        .navigationTitle(tr("Memories", "الذاكرة البصرية"))
    }
}

private struct MemoryDetail: View {
    let app: AppState
    @State var memory: Memory
    @State private var tags = ""

    var body: some View {
        List {
            if let image = app.memories.image(of: memory) {
                Image(uiImage: image).resizable().scaledToFit().listRowInsets(EdgeInsets())
                ShareLink(item: Image(uiImage: image), preview: SharePreview(memory.title, image: Image(uiImage: image))) {
                    Label(tr("Share picture", "شارك الصورة"), systemImage: "square.and.arrow.up")
                }
            }
            TextField(tr("Title", "العنوان"), text: $memory.title)
            TextField(tr("Note", "الملاحظة"), text: $memory.note, axis: .vertical)
            TextField(tr("Tags, separated by commas", "وسوم تفصلها فاصلة"), text: $tags)
            TextField(tr("Collection", "المجموعة"), text: $memory.collection)
            if !memory.video.isEmpty {
                Button(tr("Watch from this moment", "شاهد من هذه اللحظة"), systemImage: "play") {
                    app.memories.open(memory)
                }
            }
        }
        .navigationTitle(memory.title)
        .onAppear { tags = memory.tags.joined(separator: ", ") }
        .onDisappear {
            memory.tags = tags.split(whereSeparator: { ",،".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            app.memories.update(memory)
        }
    }
}

struct QueueView: View {
    let app: AppState
    @State private var options = Job.Options()

    var body: some View {
        List {
            Section(tr("Add the open video", "أضف الفيديو المفتوح")) {
                Toggle(tr("Upscale resolution (best model)", "رفع الدقة (أقوى نموذج)"), isOn: $options.upscale)
                Toggle(tr("Smooth motion", "توليد إطارات"), isOn: $options.interpolate)
                Toggle(tr("Clean noise", "إزالة التشويش"), isOn: $options.denoise)
                Toggle(tr("Stabilise (two passes)", "تثبيت (على مرحلتين)"), isOn: $options.stabilize)
                Toggle(tr("Apply my picture settings", "طبّق إعدادات الصورة"), isOn: $options.picture)
                Button(tr("Add to queue", "أضف إلى الطابور"), systemImage: "plus.circle") {
                    if let video = app.player.current ?? app.library.lastPlayed {
                        app.player.pause()
                        app.queue.add(video, options: options)
                    }
                }
                .disabled(app.player.current == nil && app.library.lastPlayed == nil)
                Text(verbatim: tr(
                    "Everything runs on this iPhone, nothing is uploaded. Keep the app open while it works.",
                    "كل المعالجة على هذا الآيفون ولا يُرفع شيء. أبقِ التطبيق مفتوحاً أثناء العمل."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(tr("Jobs", "المهام")) {
                if app.queue.jobs.isEmpty {
                    Text(verbatim: tr("No jobs yet.", "لا توجد مهام بعد.")).foregroundStyle(.secondary)
                }
                ForEach(app.queue.jobs) { job in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: job.video).lineLimit(1)
                        HStack {
                            Text(verbatim: label(job.state)).font(.caption.weight(.semibold))
                                .foregroundStyle(job.state == .failed ? .orange : Theme.cyan)
                            if job.state == .running, let remaining = app.queue.remaining {
                                Text(verbatim: tr("about \(Int(remaining / 60) + 1) min left",
                                                  "بقي نحو \(Int(remaining / 60) + 1) دقيقة"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if job.state == .running { ProgressView(value: job.progress) }
                        if job.state == .failed { Text(verbatim: job.message).font(.caption2) }
                    }
                    .swipeActions {
                        Button(tr("Remove", "إزالة"), role: .destructive) { app.queue.remove(job) }
                        if job.state == .failed || job.state == .cancelled {
                            Button(tr("Retry", "إعادة")) { app.queue.retry(job) }
                        }
                        if job.state == .waiting {
                            Button(tr("First", "أولاً")) { app.queue.prioritise(job) }
                        }
                        if job.state == .running || job.state == .waiting {
                            Button(tr("Cancel", "إلغاء")) { app.queue.cancel(job) }
                        }
                    }
                }
            }
        }
        .navigationTitle(tr("Processing", "المعالجة"))
        .onAppear { app.queue.pump() }
    }

    private func label(_ state: Job.State) -> String {
        switch state {
        case .waiting: tr("Waiting", "بالانتظار")
        case .running: tr("Working", "قيد العمل")
        case .done: tr("Done, saved in your videos", "تم، ضمن فيديوهاتك")
        case .failed: tr("Failed", "فشل")
        case .cancelled: tr("Cancelled", "أُلغي")
        }
    }
}
