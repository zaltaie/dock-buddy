import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager
    /// Written the moment the welcome's Apply succeeds, so quitting on its last page doesn't bring it back.
    @AppStorage(Prefs.onboarded, store: Prefs.store) private var welcomed = false
    /// False while the welcome is up: its last page stays until Done.
    private var onboarded: Bool { welcomed && !store.onboarding }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The toast on screen: an Apply or Restore the window saw happen. `store.moment` can also
    /// be one made from the menu while the window was closed, which isn't celebrated late.
    @State private var toast: Moment?

    var body: some View {
        Group {
            if onboarded { main } else {
                Onboarding {
                    withAnimation(.brisk) {
                        welcomed = true
                        store.onboarding = false
                    }
                }
            }
        }
        // The Dock preview sits along the window's bottom edge on its own opaque surface, with
        // its own top hairline (it can be dark in a light window), so no scroll edge effect is needed.
        // The welcome shows it only on the pages that change your Dock; there it rises into view.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if onboarded || store.onboardingShowsDock {
                DockBand()
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar {
            if onboarded {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Folder", systemImage: "folder.badge.plus") {
                        withAnimation(.brisk) { _ = store.newFolder() }
                    }
                    .help("New Folder")
                    .accessibilityIdentifier("new-folder")
                }
            }
            // Revert and Apply only exist while there's something to apply that isn't about to apply itself.
            if onboarded && store.hasChanges && !store.applySoon {
                if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Revert") { withAnimation(.brisk) { store.revert() } }
                        .accessibilityIdentifier("revert")
                    // The orange dot says edits are waiting, as the dot on each edited folder does.
                    Button { store.apply() } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color.pending).frame(width: 7, height: 7)
                            Text("Apply")
                        }
                    }
                    .prominentButton()
                    .help("Update your Dock with your changes")
                    .accessibilityLabel("Apply")
                    .accessibilityIdentifier("apply")
                }
            }
        }
        .alert("Couldn’t Update the Dock", isPresented: Binding(present: $store.errorMessage)) {
            Button("OK") {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .onChanged(of: store.moment) { toast = store.moment }
        .task(id: toast) {
            guard toast != nil else { return }
            Feedback.applied.play()
            try? await Task.sleep(for: .seconds(2.8))
            // A second Apply ends this wait early. The toast is the new one's now, and it clears it.
            guard !Task.isCancelled else { return }
            withAnimation(.brisk) {
                toast = nil
                store.moment = nil
            }
        }
        .animation(.brisk, value: toast)
        .onAppear {
            store.reopenWindow = { openWindow(id: "main") }
            store.undoManager = undoManager
            store.windowOpen = true
            DispatchQueue.main.async(execute: focusSidebar)
        }
        .onDisappear {
            store.windowOpen = false
            store.addingApps = false
            // A New Folder you never filled would be written to the Dock as an empty folder.
            store.dropUnfilledFolders(keeping: nil)
        }
        .onChanged(of: undoManager) { store.undoManager = undoManager }
    }

    private var main: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
        } detail: {
            if let folder = store.binding(for: store.selection) {
                FolderEditor(folder: folder)
                    .id(store.selection)
            } else if store.folders.isEmpty {
                Welcome()
            } else {
                EmptyState("No Folder Selected", systemImage: "square.grid.2x2")
            }
        }
        .onChanged(of: store.selection) { withAnimation(.brisk) { store.dropUnfilledFolders(keeping: store.selection) } }
        .overlay(alignment: .bottom) {
            if let toast {
                MomentToast(moment: toast)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

/// After Apply or Restore: Buddy, happy, and one line. It goes away by itself.
struct MomentToast: View {
    let moment: Moment

    var body: some View {
        HStack(spacing: 12) {
            Buddy(size: 40, mood: .happy)
            Text(moment.kind == .applied ? "Your Dock is updated."
                 : moment.kind == .updated ? "Your folders are updated." : "Your Dock is back how it was.")
                .font(.headline)
        }
        .padding(.leading, 12)
        .padding(.trailing, 20)
        .padding(.vertical, 8)
        .glassSurface(in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("moment")
    }
}

/// No folders yet: Buddy watches the pointer, and your apps, grouped by kind, are one click away.
struct Welcome: View {
    @EnvironmentObject private var store: Store
    @State private var gaze = Gaze()
    @AppStorage(Prefs.showSuggestions, store: Prefs.store) private var showSuggestions = true

    var body: some View {
        let suggestions = showSuggestions ? store.suggestions : []
        VStack(spacing: 20) {
            WatchingBuddy(gaze: gaze, space: "welcome", size: 140)
            VStack(spacing: 6) {
                Text("No Folders Yet")
                    .font(.title2.weight(.semibold))
                Text("Drop one app on another in the Dock below, or click New Folder.")
                    .foregroundStyle(.secondary)
            }
            if !suggestions.isEmpty {
                VStack(spacing: 12) {
                    Text("Or start with your apps, grouped by kind:")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(suggestions.prefix(4)) { suggestion in
                            SuggestionCard(suggestion: suggestion)
                        }
                    }
                    if suggestions.count > 1 {
                        Button("Make All \(suggestions.count)", systemImage: "wand.and.sparkles") {
                            withAnimation(.brisk) { store.tidyUp() }
                            Feedback.made.play()
                        }
                        .glassButton()
                        .accessibilityIdentifier("tidy-up")
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .tracksPointer(gaze, in: "welcome")   // only Buddy redraws as the pointer moves, not the suggestions
    }
}

/// A suggested folder, drawn as it would look; click to make it.
struct SuggestionCard: View {
    let suggestion: Suggestion
    @EnvironmentObject private var store: Store
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(.brisk) { store.accept(suggestion) }
            Feedback.made.play()
        } label: {
            VStack(spacing: 6) {
                FolderTileView(apps: store.previewApps(for: suggestion), look: store.look(for: suggestion), size: 72)
                    .scaleEffect(hovering ? 1.06 : 1)
                Text(suggestion.name)
                    .lineLimit(1)
                Text(appCount(suggestion.apps.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 112)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)   // a folder you can click, like the Dock's: grows on hover, sinks while pressed
        .onHover { over in withAnimation(.brisk(duration: 0.15)) { hovering = over } }
        .help(suggestion.action)
        .contextMenu { SuggestionMenu(suggestion: suggestion) }
        .accessibilityIdentifier("suggestion-\(suggestion.name)")
    }
}

/// AppKit gives a new window's keyboard to its first text field, which would select the
/// folder's name. Give it to the sidebar instead, so the arrow keys move between folders.
@MainActor private func focusSidebar() {
    for window in NSApp.windows {
        guard let list = window.contentView?.firstSubview(of: NSOutlineView.self) else { continue }
        window.makeFirstResponder(list)
    }
}

extension NSView {
    func firstSubview<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let match = view as? T ?? view.firstSubview(of: type) { return match }
        }
        return nil
    }
}

extension Binding where Value == Bool {
    /// True while `item` holds a value; dismissing clears it.
    init<T>(present item: Binding<T?>) {
        self.init(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

// MARK: Sidebar

struct Sidebar: View {
    @EnvironmentObject private var store: Store
    /// Click Suggestions to fold it away; it stays folded.
    @AppStorage(Prefs.suggestionsShown, store: Prefs.store) private var suggestionsShown = true
    /// Off: no suggestions anywhere until you turn them back on (View menu, Settings → Folders).
    @AppStorage(Prefs.showSuggestions, store: Prefs.store) private var showSuggestions = true

    var body: some View {
        let suggestions = showSuggestions ? store.suggestions : []
        List(selection: $store.selection) {
            if !store.folders.isEmpty {
                Section("Folders") {
                    ForEach(store.folders) { folder in
                        FolderRow(folder: folder)
                            .tag(folder.id)
                            .dropDestination(for: URL.self) { urls, _ in
                                withAnimation(.brisk) { store.add(urls, to: folder.id) }
                            } isTargeted: { _ in }
                            .contextMenu { FolderMenu(id: folder.id) }
                    }
                    .onMove { from, to in withAnimation(.brisk) { store.move(from: from, to: to) } }
                }
            }
            if !suggestions.isEmpty {
                if #available(macOS 15, *) {
                    Section("Suggestions", isExpanded: $suggestionsShown) {
                        ForEach(suggestions) { SuggestionRow(suggestion: $0) }
                    }
                    .sectionActions {
                        // Not wanted at all: the section goes, and stays gone.
                        Button("Hide Suggestions", systemImage: "eye.slash") {
                            withAnimation(.brisk) { showSuggestions = false }
                        }
                        .labelStyle(.iconOnly)
                        .help("Hide Suggestions. Show them again from the View menu.")
                        .accessibilityIdentifier("hide-suggestions")
                    }
                } else {
                    // Before macOS 15 a sidebar section folds away from its own header; hiding
                    // them all is in the View menu and Settings.
                    Section("Suggestions") {
                        ForEach(suggestions) { SuggestionRow(suggestion: $0) }
                    }
                }
            }
        }
        // Larger rows, as Mail and Finder offer: folders are pictures, and read better bigger.
        .environment(\.sidebarRowSize, .large)
        .onDeleteCommand { withAnimation(.brisk) { store.delete(store.selection) } }
    }
}

/// A folder's menu, the same in the sidebar and the Dock below: where it shows, and Delete.
struct FolderMenu: View {
    let id: UUID
    @EnvironmentObject private var store: Store

    var body: some View {
        if let folder = store.binding(for: id) {
            // Add Apps opens in the folder's page, which the welcome doesn't have.
            if !store.onboarding && store.windowOpen {
                Button("Add Apps…") {
                    store.selection = id
                    store.addingApps = true
                }
                Divider()
            }
            Toggle("Show in Dock", isOn: folder.inDock)
                .disabled(!store.reachesDock)   // Mac App Store edition, before its helper
            Toggle("Show in menu bar", isOn: folder.inMenuBar)  // copy-lint: ignore caps - the folder's own switch, worded as in its settings
            Divider()
            Button("Delete Folder", role: .destructive) {
                withAnimation(.brisk) { store.delete(id) }
            }
        }
    }
}

/// A suggestion's menu, the same on the welcome and in the sidebar.
struct SuggestionMenu: View {
    let suggestion: Suggestion
    @EnvironmentObject private var store: Store

    var body: some View {
        Button(suggestion.action) {
            withAnimation(.brisk) { store.accept(suggestion) }
            Feedback.made.play()
        }
        Divider()
        Button("Hide Suggestion") { withAnimation(.brisk) { store.hide(suggestion) } }
    }
}

struct FolderRow: View {
    let folder: DockFolder
    @EnvironmentObject private var store: Store

    var body: some View {
        HStack(spacing: 12) {
            FolderTileView(apps: folder.appURLs, look: folder.look, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.displayName)
                    .lineLimit(1)
                Text(folder.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if store.isEdited(folder) {
                Circle()
                    .fill(Color.pending)
                    .frame(width: 6, height: 6)
                    .help("Not applied yet")
                    .accessibilityLabel("Not applied yet")
            }
        }
        .padding(.vertical, 4)
    }
}

/// A suggestion: make it with the plus, or hide it with the cross that shows under the pointer
/// (a swipe or right-click does the same). A hidden one isn't offered again.
struct SuggestionRow: View {
    let suggestion: Suggestion
    @EnvironmentObject private var store: Store
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            FolderTileView(apps: store.previewApps(for: suggestion), look: store.look(for: suggestion), size: 40)
                .opacity(0.7)
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.name)
                    .lineLimit(1)
                Text(suggestion.detail)   // "2 in your Dock, 3 you use" wraps in a narrow sidebar rather than cut off
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if hovering {
                Button(action: hide) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Hide Suggestion")
                .accessibilityLabel("Hide \(suggestion.name)")
                .transition(.opacity)
            }
            Button {
                withAnimation(.brisk) { store.accept(suggestion) }
                Feedback.made.play()
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.borderless)
            .help(suggestion.action)
            .accessibilityLabel(suggestion.into == nil ? "Make \(suggestion.name) Folder" : suggestion.action)
            .accessibilityIdentifier("suggest-\(suggestion.name)")
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { over in withAnimation(.brisk(duration: 0.15)) { hovering = over } }
        .swipeActions(edge: .trailing) {
            Button("Hide", systemImage: "eye.slash", action: hide)
        }
        .contextMenu { SuggestionMenu(suggestion: suggestion) }
    }

    private func hide() {
        withAnimation(.brisk) { store.hide(suggestion) }
    }
}

// MARK: Folder editor

struct FolderEditor: View {
    @Binding var folder: DockFolder
    @EnvironmentObject private var store: Store
    @State private var dropTargeted = false
    @State private var renaming: AppItem?
    @State private var newLabel = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack(spacing: 20) {
                    LookTile(folder: $folder)
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Folder Name", text: $folder.name)
                            .labelsHidden()
                            .accessibilityIdentifier("folder-name")
                            .textFieldStyle(.plain)
                            .font(.title.weight(.semibold))
                            .focused($nameFocused)
                        Text(folder.summary)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 120), spacing: 12)], spacing: 12) {
                    ForEach(folder.sortedApps) { app in
                        AppCell(app: app, folderID: folder.id) {
                            withAnimation(.brisk) { store.remove(app, from: folder.id) }
                        } onRename: {
                            newLabel = app.label
                            renaming = app
                        }
                    }
                    AddCell { store.addingApps = true }
                        .accessibilityIdentifier("add-apps")
                }
                .padding(.vertical, 8)
                .overlay {
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    withAnimation(.brisk) { store.add(urls, to: folder.id) }
                } isTargeted: { dropTargeted = $0 }
            } header: {
                Text("Apps")
            } footer: {
                Text("Drag apps in from Finder or the Dock below, or out onto the Dock. A folder goes when its last app does.")
                    .foregroundStyle(.secondary)
            }

            Section("Look") {
                Picker("Display as", selection: $folder.asStack) {
                    Text("Folder").tag(false)
                    Text("Stack").tag(true)
                }
                .pickerStyle(.segmented)
                HStack {
                    Text("Tile")
                    Spacer()
                    LookRow(look: $folder.look, apps: folder.appURLs)
                }
                .disabled(folder.asStack)
            }

            Section {
                Toggle("Show in Dock", isOn: $folder.inDock)
                    .disabled(!store.reachesDock)   // Mac App Store edition, before its helper
                    .accessibilityIdentifier("show-in-dock")
                Toggle("Show in menu bar", isOn: $folder.inMenuBar)  // copy-lint: ignore caps - macOS settings rows use sentence case, as System Settings does
                    .accessibilityIdentifier("show-in-menu-bar")
                Picker("View content as", selection: $folder.openAs) {  // copy-lint: ignore caps - the Dock's own menu wording
                    ForEach(OpenAs.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!folder.inDock)   // how the Dock opens it; the menu bar has its own way
                Toggle("Hide the apps’ own Dock icons", isOn: $folder.hideApps)  // copy-lint: ignore caps - macOS settings rows use sentence case, as System Settings does
                    .disabled(!folder.inDock && !folder.inMenuBar)
                    .accessibilityIdentifier("hide-apps")
            } header: {
                Text("Dock and Menu Bar")
            } footer: {
                Text("Hidden apps come back when you turn this off or delete the folder.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Delete Folder", role: .destructive) {
                    withAnimation(.brisk) { store.delete(folder.id) }
                }
                .accessibilityIdentifier("delete-folder")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background {
            // A color look washes the top of the page, as Arc tints a space.
            ZStack(alignment: .top) {
                Color.pane
                if let wash = folder.look.wash, !folder.asStack {
                    LinearGradient(colors: [wash, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 320)
                }
            }
            .ignoresSafeArea()
            .animation(.brisk, value: folder.look)
        }
        .onChanged(of: nameFocused) { store.typingName = nameFocused }
        .onDisappear { store.typingName = false }
        .task {
            // A brand-new folder opens ready to name.
            if folder.savedName == nil && folder.apps.isEmpty { nameFocused = true }
        }
        .sheet(isPresented: $store.addingApps) {
            AppPicker(existing: Set(folder.apps.map(\.key)),
                      suggested: store.suggestedApps(for: folder.id),
                      elsewhere: Dictionary(store.folders.filter { $0.id != folder.id }
                          .flatMap { other in other.apps.map { ($0.key, other.displayName) } },
                          uniquingKeysWith: { a, _ in a })) { urls in
                withAnimation(.brisk) { _ = store.add(urls, to: folder.id) }
            }
        }
        .alert("Rename App", isPresented: Binding(present: $renaming)) {
            TextField("Name", text: $newLabel)
            Button("Rename") {
                if let app = renaming { store.rename(app, to: newLabel, in: folder.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Changes the name shown in this folder only.")
        }
    }
}

/// The folder's big tile: click it to change its look.
struct LookTile: View {
    @Binding var folder: DockFolder
    @State private var editing = false
    @State private var hovering = false

    var body: some View {
        Button { editing = true } label: {
            FolderTileView(apps: folder.appURLs, look: folder.look, size: 112)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "paintpalette.fill")
                        .font(.title3)
                        .padding(6)
                        .glassSurface(in: Circle(), interactive: true)
                        .opacity(hovering || editing ? 1 : 0)
                        .scaleEffect(hovering || editing ? 1 : 0.6)
                }
                .scaleEffect(hovering ? 1.04 : 1)
                .rotationEffect(.degrees(hovering ? -2 : 0))
        }
        .buttonStyle(.press)   // the folder icon itself: tilts and shows a palette on hover, sinks while pressed
        .onHover { over in withAnimation(.brisk(duration: 0.2)) { hovering = over } }
        .disabled(folder.asStack)
        .help("Change Look")
        .accessibilityLabel("Change Look")
        .accessibilityIdentifier("look-tile")
        .popover(isPresented: $editing, arrowEdge: .trailing) {
            LookEditor(look: $folder.look, apps: folder.appURLs)
        }
    }
}

struct AppCell: View {
    let app: AppItem
    let folderID: UUID
    var onRemove: () -> Void
    var onRename: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            AppIcon(url: app.url)
                .frame(width: 56, height: 56)
                .overlay(alignment: .topLeading) {
                    if hovering {
                        Button(action: onRemove) {
                            Image(systemName: "minus.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .gray)
                        }
                        .buttonStyle(.press)   // an iOS-style delete badge; it appears on hover
                        .accessibilityLabel("Remove \(app.label)")
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            Text(app.label)
                .font(.callout)
                .lineLimit(1)   // long names end in an ellipsis, as in the menu bar panel
                .help(app.label)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { over in withAnimation(.brisk(duration: 0.15)) { hovering = over } }
        .draggable(app.url)
        // One element for VoiceOver: the app's name, said once, with Rename and Remove from Folder
        // as its actions. The badge above only exists under the pointer, and the name's tooltip
        // would be read after the name as a hint.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.label)
        .accessibilityAddTraits(.isImage)
        .accessibilityAction(named: "Rename", onRename)
        .accessibilityAction(named: "Remove from Folder", onRemove)
        // After the element, so VoiceOver can open the menu on it.
        .contextMenu {
            Button("Rename…", action: onRename)
            MoveMenu(app: app, from: folderID)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            Divider()
            Button("Remove from Folder", role: .destructive, action: onRemove)
        }
    }
}

/// Move an app to another folder, or into a new one of its own.
struct MoveMenu: View {
    let app: AppItem
    let from: UUID
    @EnvironmentObject private var store: Store

    var body: some View {
        Menu("Move to Folder") {
            ForEach(store.folders.filter { $0.id != from }) { folder in
                Button(folder.displayName) { withAnimation(.brisk) { store.move(app, to: folder.id) } }
            }
            if store.folders.count > 1 { Divider() }
            Button("New Folder") {
                withAnimation(.brisk) { _ = store.moveToNewFolder(app) }
                Feedback.made.play()
            }
        }
    }
}

struct AddCell: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(width: 45, height: 45)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 56, height: 56)
                Text("Add Apps")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)   // a grid cell shaped like the app icons beside it
    }
}
