import AppKit
import SwiftUI

/// Every installed app, with a search field. Apps already in the folder are ticked and greyed out;
/// an app in another folder says which, since adding it here moves it.
struct AppPicker: View {
    let existing: Set<String>
    /// Apps of this folder's kind that aren't in a folder: listed first, under Suggested.
    var suggested: [URL] = []
    var elsewhere: [String: String] = [:]
    let onAdd: ([URL]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [Row] = []
    @State private var query = ""
    @State private var chosen: Set<URL> = []
    @FocusState private var searching: Bool

    struct Row: Identifiable, Sendable {
        let url: URL
        let name: String
        let key: String
        var id: URL { url }
    }

    /// Chosen apps that leave another folder to come here.
    private var moving: Int {
        apps.filter { chosen.contains($0.url) && elsewhere[$0.key] != nil && !existing.contains($0.key) }.count
    }

    private var shown: [Row] {
        query.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    /// The suggested apps, shown at once (before every app is read) and only while not searching.
    private var suggestedRows: [Row] {
        guard query.isEmpty else { return [] }
        return suggested.prefix(8).map { Row(url: $0, name: AppInfo.name($0), key: AppKey.of($0)) }
    }

    @ViewBuilder private func row(for row: Row) -> some View {
        let added = existing.contains(row.key)
        Toggle(isOn: Binding(
            get: { added || chosen.contains(row.url) },
            set: { on in if on { chosen.insert(row.url) } else { chosen.remove(row.url) } })
        ) {
            HStack(spacing: 8) {
                AppIcon(url: row.url, pixels: 48)
                    .frame(width: 24, height: 24)
                Text(row.name)
                if !added, let other = elsewhere[row.key] {
                    Spacer(minLength: 8)
                    Text("In \(other)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .toggleStyle(.checkbox)
        .disabled(added)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Apps")
                .font(.headline)
            TextField("Search", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
            List {
                if !suggestedRows.isEmpty {
                    Section("Suggested") {
                        ForEach(suggestedRows) { row(for: $0) }
                    }
                    Section("All Apps") {
                        let offered = Set(suggestedRows.map(\.key))
                        ForEach(shown.filter { !offered.contains($0.key) }) { row(for: $0) }
                    }
                } else {
                    ForEach(shown) { row(for: $0) }
                }
            }
            .listStyle(.bordered)
            .overlay { if apps.isEmpty && suggestedRows.isEmpty { ProgressView() } }
            HStack {
                Text(chosen.isEmpty ? " " : moving == 0 ? "\(chosen.count) selected" : "\(chosen.count) selected, \(moving) from other folders")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    // Everything ticked, including Suggested apps hidden while you search and
                    // ones picked before the full list loaded.
                    onAdd(chosen.sorted { $0.path < $1.path })
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440, height: 560)
        .task {
            searching = true
            apps = await Task.detached(priority: .userInitiated) {   // reading every app bundle takes a moment
                AppInfo.installed()
                    .map { Row(url: $0, name: AppInfo.name($0), key: AppKey.of($0)) }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }.value
        }
    }
}
