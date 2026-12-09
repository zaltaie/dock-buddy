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
    /// The ticked apps by app key, each with the URL it was first ticked under. A Suggested row
    /// takes its URL from the Dock and the All Apps row for the same app from the Applications
    /// folders; where they differ (Safari), a tick kept by URL was lost while you searched.
    @State private var chosen: [String: URL] = [:]
    /// The row the arrow keys are on. Space ticks it, as in any Mac list of checkboxes.
    @State private var highlighted: URL?
    @FocusState private var searching: Bool

    struct Row: Identifiable, Sendable {
        let url: URL
        let name: String
        let key: String
        var id: URL { url }
    }

    /// Chosen apps that leave another folder to come here.
    private var moving: Int {
        chosen.keys.filter { elsewhere[$0] != nil && !existing.contains($0) }.count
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
            get: { added || chosen[row.key] != nil },
            set: { on in chosen[row.key] = on ? row.url : nil })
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

    /// Ticks or unticks the highlighted row, so the list works without a pointer: Tab to the
    /// list, the arrow keys to an app, then Space.
    private func tickHighlighted(among rows: [Row]) -> KeyPress.Result {
        guard let row = rows.first(where: { $0.url == highlighted }), !existing.contains(row.key) else { return .ignored }
        chosen[row.key] = chosen[row.key] == nil ? row.url : nil
        return .handled
    }

    var body: some View {
        let offered = suggestedRows   // once a pass: each row reads its app's name from the disk
        let offeredKeys = Set(offered.map(\.key))
        let rest = shown.filter { !offeredKeys.contains($0.key) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Apps")
                .font(.headline)
            TextField("Search", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
            List(selection: $highlighted) {
                if !offered.isEmpty {
                    Section("Suggested") {
                        ForEach(offered) { row(for: $0) }
                    }
                    Section("All Apps") {
                        ForEach(rest) { row(for: $0) }
                    }
                } else {
                    ForEach(rest) { row(for: $0) }
                }
            }
            .listStyle(.bordered)
            .onKeyPress(.space) { tickHighlighted(among: offered + rest) }
            .overlay { if apps.isEmpty && offered.isEmpty { ProgressView() } }
            HStack {
                Text(chosen.isEmpty ? " " : moving == 0 ? "\(chosen.count) selected" : "\(chosen.count) selected, \(moving) from other folders")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    // Everything ticked, including Suggested apps hidden while you search and
                    // ones picked before the full list loaded.
                    onAdd(chosen.values.sorted { $0.path < $1.path })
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
