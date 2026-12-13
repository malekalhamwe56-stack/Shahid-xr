import ShahidCore
import SwiftUI

/// Service shortcuts, favorites, recent pages and workspaces.
struct StartPage: View {
    let app: AppState

    private var browser: BrowserModel { app.browser }

    var body: some View {
        List {
            Section("Services") {
                ForEach(StreamingService.all) { service in
                    row(service)
                }
            }
            Section {
                Text("Netflix, Disney+ and Prime Video protect their video. Their own apps are the reliable way to watch; the glasses mirror the iPhone. Playback in this browser is not guaranteed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !browser.workspaces.isEmpty {
                Section("Workspaces") {
                    ForEach(browser.workspaces) { workspace in
                        Button {
                            browser.openWorkspace(workspace)
                        } label: {
                            Label {
                                Text(verbatim: workspace.name)
                            } icon: {
                                Image(systemName: "rectangle.3.group")
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { browser.deleteWorkspace(workspace) }
                        }
                    }
                }
            }
            if !browser.bookmarks.items.isEmpty {
                Section("Favorites") {
                    ForEach(browser.bookmarks.items) { page in
                        PageRow(page: page) { browser.open(page.url) }
                    }
                }
            }
            if !browser.history.entries.isEmpty {
                Section("Recently visited") {
                    ForEach(browser.history.entries.prefix(5)) { page in
                        PageRow(page: page) { browser.open(page.url) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func row(_ service: StreamingService) -> some View {
        HStack {
            Text(verbatim: service.name).font(.headline)
            Spacer()
            Button("App") { browser.openApp(service) }
                .buttonStyle(.bordered)
            Button("Browser") {
                browser.open(service.web, desktopMode: service.playback == .officialApp)
            }
            .buttonStyle(.bordered)
        }
    }
}

struct PageRow: View {
    let page: PageRecord
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading) {
                Text(verbatim: page.title.isEmpty ? page.url.absoluteString : page.title).lineLimit(1)
                Text(verbatim: page.url.host ?? "").font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}

struct TabListView: View {
    let app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(app.browser.session.tabs) { tab in
                    Button {
                        app.browser.select(tab.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                if tab.title.isEmpty {
                                    Text("New tab")
                                } else {
                                    Text(verbatim: tab.title).lineLimit(1)
                                }
                                Text(verbatim: tab.url?.host ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if tab.id == app.browser.session.selectedID {
                                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button("Close", role: .destructive) { app.browser.close(tab.id) }
                    }
                }
            }
            .navigationTitle("Tabs")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New tab", systemImage: "plus") {
                        app.browser.newTab()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct SavedPagesView: View {
    let app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Favorites") {
                    ForEach(app.browser.bookmarks.items) { page in
                        PageRow(page: page) {
                            app.browser.open(page.url)
                            dismiss()
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { app.browser.removeBookmark(page.url) }
                        }
                    }
                }
                Section("History") {
                    ForEach(app.browser.history.entries) { page in
                        PageRow(page: page) {
                            app.browser.open(page.url)
                            dismiss()
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { app.browser.removeHistory(page.url) }
                        }
                    }
                }
            }
            .navigationTitle("Favorites and history")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
