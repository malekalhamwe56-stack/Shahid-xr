import ShahidCore
import SwiftUI
import UIKit

struct SettingsView: View {
    let app: AppState
    @State private var confirmClear = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                Section("Language") {
                    Button("Change language", systemImage: "globe") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url, options: [:], completionHandler: nil)
                        }
                    }
                }
                Section("Glasses") {
                    if let info = app.display.info {
                        Text(verbatim: info.report).font(.caption.monospaced())
                    } else {
                        Text("No external display").foregroundStyle(.secondary)
                    }
                    Button(copied ? LocalizedStringKey("Copied") : LocalizedStringKey("Copy diagnostics report"), systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = app.diagnostics()
                        copied = true
                    }
                }
                Section("Privacy") {
                    Text("Your videos, history and settings stay on this iPhone. This version has no cloud service and uploads nothing.")
                        .font(.footnote)
                    Button("Clear browsing history") { app.browser.clearHistory() }
                    Button("Sign out of all sites", role: .destructive) { confirmClear = true }
                }
                Section {
                    NavigationLink("Feature status") { FeatureStatusView() }
                    LabeledContent("Version") {
                        Text(verbatim: version)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .confirmationDialog("Delete all cookies and website data?", isPresented: $confirmClear,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task { await app.browser.clearWebsiteData() }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

struct FeatureStatusView: View {
    var body: some View {
        List {
            Section {
                Text("Built and partial features have not all been tested on the glasses yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(Feature.all) { feature in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: "\(feature.id). \(AppState.isArabic ? feature.arabic : feature.english)")
                        Spacer()
                        Text(label(feature.status))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(color(feature.status))
                    }
                    let note = AppState.isArabic ? feature.noteArabic : feature.noteEnglish
                    if !note.isEmpty {
                        Text(verbatim: note).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Feature status")
    }

    private func label(_ status: Feature.Status) -> LocalizedStringKey {
        switch status {
        case .built: "Built"
        case .partial: "Partial"
        case .blocked: "Blocked by iOS"
        case .notStarted: "Not started"
        }
    }

    private func color(_ status: Feature.Status) -> Color {
        switch status {
        case .built: .green
        case .partial: .yellow
        case .blocked: .red
        case .notStarted: .gray
        }
    }
}
