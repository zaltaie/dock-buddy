import AppKit
import SwiftUI

/// Your folders in the menu bar, laid out as iOS lays them out: tiles in rows of four,
/// and a folder opens to its name over a rounded sheet of its own look, nine apps to a
/// page. Or type a few letters and press Return. A folder shown here doesn't need a place
/// in the Dock.
struct Launcher: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.launcherSize, store: Prefs.store) private var size = LauncherSize.medium
    @State private var open: DockFolder.ID?
    @State private var query = ""
    @State private var picked = 0
    /// The open folder's page, counted from zero. Optional because a scroll position is.
    @State private var page: Int? = 0
    @FocusState private var searching: Bool

    private let maxHeight: CGFloat = 440
    /// Apps on a page of an open folder, three across, as on iOS.
    static let perPage = 9

    var body: some View {
        let folders = store.menuBarFolders
        // One folder opens straight to its apps.
        let current = folders.first { $0.id == open } ?? (folders.count == 1 ? folders.first : nil)
        let matches = Self.matches(query, in: folders)

        VStack(spacing: 0) {
            search(matches)
            Divider()
            if !query.isEmpty {
                results(matches)
                    .transition(.opacity)
            } else if let current {
                opened(current, canGoBack: folders.count > 1)
                    .id(current.id)
                    // A folder grows out of its tile; with Reduce Motion it fades in.
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.86).combined(with: .opacity))
            } else {
                grid(of: folders)
                    .transition(.opacity)
            }
            Divider()
            footer
        }
        .frame(width: size.width)
        .animation(.brisk(duration: 0.25), value: open)
        .onAppear { searching = true }
        .onDisappear { open = nil; query = ""; page = 0 }
        .onChanged(of: query) { picked = 0 }
        .onChanged(of: open) { page = 0 }
        .onExitCommand {
            if !query.isEmpty { query = "" } else if open != nil { open = nil } else { dismiss() }
        }
    }

    // MARK: Search

    private func search(_ matches: [Match]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search Apps", text: $query)
                .textFieldStyle(.plain)
                .focused($searching)
                .onSubmit { if matches.indices.contains(picked) { launch(matches[picked].app) } }
                .onKey(.downArrow) { picked = min(picked + 1, max(0, matches.count - 1)); return true }
                .onKey(.upArrow) { picked = max(picked - 1, 0); return true }
                .accessibilityIdentifier("launcher-search")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    struct Match: Identifiable {
        let app: AppItem
        let folder: String
        var id: String { app.key }
    }

    /// Apps whose name starts with what you typed come first, then names that contain it.
    static func matches(_ query: String, in folders: [DockFolder]) -> [Match] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let all = folders.flatMap { folder in folder.sortedApps.map { Match(app: $0, folder: folder.name) } }
        let starts = all.filter { $0.app.label.range(of: text, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil }
        let contains = all.filter { match in
            !starts.contains { $0.id == match.id }
                && match.app.label.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        return starts + contains
    }

    @ViewBuilder private func results(_ matches: [Match]) -> some View {
        if matches.isEmpty {
            Text("No apps match “\(query)”")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else {
            scrolling(height: CGFloat(matches.count) * 36 + 16) {
                // ↑ and ↓ in the search field move the highlight; the list follows it.
                ScrollViewReader { proxy in
                    VStack(spacing: 0) {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
                            Button { launch(match.app) } label: {
                                HStack(spacing: 8) {
                                    AppIcon(url: match.app.url, pixels: 128)   // the size drawn at launch, so results show at once
                                        .frame(width: 24, height: 24)
                                    Text(match.app.label)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(match.folder)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 36)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CellStyle(selected: index == picked))
                            .id(match.id)
                        }
                    }
                    .padding(8)
                    .onChanged(of: picked) {
                        if matches.indices.contains(picked) { proxy.scrollTo(matches[picked].id) }
                    }
                }
            }
        }
    }

    // MARK: Folders and apps

    private func grid(of folders: [DockFolder]) -> some View {
        scrolling(height: gridHeight(folders.count)) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(folders) { folder in
                    tile(folder.name) { open = folder.id } icon: { FolderFace(folder: folder, size: size.icon) }
                        .accessibilityValue(folder.apps.isEmpty ? "No apps yet" : appCount(folder.apps.count))
                        .dropDestination(for: URL.self) { urls, _ in store.add(urls, to: folder.id) } isTargeted: { _ in }
                        .accessibilityIdentifier("launcher-folder-\(folder.name)")
                }
            }
            .padding(8)
        }
    }

    /// An open folder, as iOS shows one: its name large above a rounded sheet of the folder's
    /// own look, the apps three across and three down, more pages a swipe away.
    private func opened(_ folder: DockFolder, canGoBack: Bool) -> some View {
        let apps = folder.sortedApps
        let pages = stride(from: 0, to: apps.count, by: Self.perPage).map { Array(apps[$0..<min($0 + Self.perPage, apps.count)]) }
        let sheet = RoundedRectangle(cornerRadius: 32, style: .continuous) // design-lint: ignore raw-radius - an open folder's sheet, rounder than a cell as on iOS

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                if canGoBack {
                    Button("Folders", systemImage: "chevron.backward") { open = nil } // design-lint: ignore chevron - the system back symbol on a back button
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .font(.title3.weight(.semibold))
                        .accessibilityIdentifier("launcher-back")
                }
                Text(folder.name)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)

            VStack(spacing: 0) {
                if apps.isEmpty {
                    Text("No apps yet")
                        .foregroundStyle(.secondary)
                        .frame(width: 3 * size.cell, height: 3 * size.row)
                } else {
                    if #available(macOS 14, *) {
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                ForEach(pages.indices, id: \.self) { index in
                                    page(pages[index])
                                        .id(index)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollPosition(id: $page)
                        .scrollIndicators(.never)   // .hidden still shows a bar while a mouse is connected
                        .frame(width: 3 * size.cell, height: 3 * size.row)
                    } else {
                        // Before macOS 14 a scroll view can't stop on pages: one page at a time,
                        // turned with the dots below.
                        let index = min(page ?? 0, pages.count - 1)
                        page(pages[index])
                            .id(index)
                            .transition(.opacity)
                            .frame(width: 3 * size.cell, height: 3 * size.row)
                            .clipped()
                    }
                }
                if pages.count > 1 {
                    dots(pages.count)
                }
            }
            .padding(12)
            .background { LookSurface(look: folder.look, shape: sheet, grain: .tiled, frosted: true) }
            .clipShape(sheet)
            // Names, the pointer's highlight and the page dots take the colour that shows on the sheet.
            .environment(\.colorScheme, folder.look.textScheme(scheme))
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    /// Nine apps, three across.
    private func page(_ apps: [AppItem]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(size.cell), spacing: 0), count: 3), spacing: 0) {
            ForEach(apps) { app in
                tile(app.label) { launch(app) } icon: { AppIcon(url: app.url) }
                    .contextMenu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
                    }
            }
        }
        .frame(width: 3 * size.cell, height: 3 * size.row, alignment: .top)
    }

    /// Which page you're on. Click a dot to go to its page.
    private func dots(_ count: Int) -> some View {
        let current = min(page ?? 0, count - 1)
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                Button { withAnimation(.brisk(duration: 0.3)) { page = index } } label: {
                    Circle()
                        .fill(index == current ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                        .frame(width: 7, height: 7)
                        .frame(width: 16, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain) // design-lint: ignore plain-button - a page dot; the page turning is its feedback
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page")
        .accessibilityValue("\(current + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            let next = current + (direction == .increment ? 1 : -1)
            if (0..<count).contains(next) { page = next }
        }
        .accessibilityIdentifier("launcher-pages")
    }

    /// A folder or an app you click. VoiceOver gets one button that says its name once: left
    /// to itself it read the name, then the name's tooltip, which is the name again.
    private func tile(_ name: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) { cell(name, icon: icon) }
            .buttonStyle(CellStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }

    private func cell(_ label: String, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 4) {
            icon()
                .frame(width: size.icon, height: size.icon)
            Text(label)
                .font(.callout)
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: size.row)
        .contentShape(Rectangle())
        .help(label)
    }

    /// Folders sit four across, as apps do on an iOS Home Screen.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 0), count: 4)
    }

    private func gridHeight(_ count: Int) -> CGFloat {
        CGFloat((count + 3) / 4) * size.row + 16
    }

    /// The panel is as tall as what's in it, and scrolls past `maxHeight`.
    @ViewBuilder private func scrolling(height: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        if height > maxHeight {
            ScrollView { content() }
                .frame(height: maxHeight)
        } else {
            content()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button("Open Dock Buddy") {
                openWindow(id: "main")
                NSApp.activateNow()
                dismiss()
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("launcher-open")
            Spacer()
            Menu("More", systemImage: "ellipsis.circle") {
                SettingsButton()
                Divider()
                Button("Quit Dock Buddy") { NSApp.terminate(nil) }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityIdentifier("launcher-more")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Opens the app and closes the panel. An app that was deleted or moved gets the alert a
    /// click in a Dock folder gets, not a panel that closes and nothing after it.
    private func launch(_ app: AppItem) {
        let url = app.url
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async {   // AppKit calls back on a queue of its own
                MainActor.assumeIsolated { AppOpener.cantOpen(url) }
            }
        }
        dismiss()
    }
}

/// How big the launcher draws apps. An open folder is always three across, so bigger
/// icons make a wider panel.
enum LauncherSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    var icon: CGFloat {
        switch self {
        case .small: 40
        case .medium: 52
        case .large: 64
        }
    }

    /// Icon, name and the space around them.
    var row: CGFloat { icon + 36 }
    /// One app's column in an open folder.
    var cell: CGFloat { icon + 32 }
    /// Three columns, the sheet's padding and the panel's margins.
    var width: CGFloat { 3 * cell + 24 + 32 }
}

/// What sits in the menu bar: Buddy, or a plainer symbol.
enum MenuBarIcon: String, CaseIterable, Identifiable {
    case buddy, grid, folder
    var id: String { rawValue }

    var title: String {
        switch self {
        case .buddy: "Buddy"
        case .grid: "Grid"
        case .folder: "Folder"
        }
    }

    @MainActor var image: Image {
        switch self {
        case .buddy: Image(nsImage: Self.buddyGlyph)
        case .grid: Image(systemName: "square.grid.2x2.fill")
        case .folder: Image(systemName: "folder.fill")
        }
    }

    /// Buddy as a menu bar glyph: the folder with two eyes, apps tucked in behind. A template
    /// image, so the menu bar colours it for light, dark and tinted bars.
    @MainActor static let buddyGlyph: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            // The tucked apps, fainter so they sit behind the body.
            NSColor.black.withAlphaComponent(0.55).setFill()
            for (x, y, side, angle) in [(3.4, 2.6, 5.0, -11.0), (9.6, 2.6, 5.0, 10.0), (6.6, 1.6, 4.8, -2.0)] {
                let tile = NSBezierPath(roundedRect: NSRect(x: -side / 2, y: -side / 2, width: side, height: side), xRadius: 1.4, yRadius: 1.4)
                var move = AffineTransform(translationByX: x + side / 2, byY: y + side / 2)
                move.rotate(byDegrees: angle)
                tile.transform(using: move)
                tile.fill()
            }
            // The body, with the eyes cut out of it.
            let body = NSBezierPath(roundedRect: NSRect(x: 2, y: 6, width: 14, height: 10.4), xRadius: 3.2, yRadius: 3.2)
            for x in [6.1, 10.1] {
                body.append(NSBezierPath(roundedRect: NSRect(x: x, y: 9.3, width: 1.8, height: 3.6), xRadius: 0.9, yRadius: 0.9))
            }
            body.windingRule = .evenOdd
            NSColor.black.setFill()
            body.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
