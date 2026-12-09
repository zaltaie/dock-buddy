import AppKit
import SwiftUI

/// Your Dock at the bottom of the window, on a plain light or dark surface (`DockBackground`),
/// as large as the window allows: the Dock is the focus, with no label over it. It shows
/// every change as you make it: the folder you're editing wears the Dock's dot and
/// bounces when it changes. It's also a drop target: drop an app on an app to make a folder,
/// on a folder to add it, or anywhere else to take it out of its folder.
struct DockBand: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var windowScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Prefs.dockBackground, store: Prefs.store) private var background = DockBackground.automatic
    @State private var width: CGFloat = 1000
    /// The smallest an icon gets in a very full Dock. Past that the Dock scrolls sideways.
    private let smallest: CGFloat = 12

    var body: some View {
        // Onboarding asks for the helper itself, so the band stays out of the way under it.
        if store.reachesDock || !store.onboarding {
            let scheme = background.scheme ?? windowScheme
            Group {
                if store.reachesDock { live } else { DockSetup() }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .background {
                // Opaque, so what scrolls under it ends at its top edge.
                (scheme == .dark ? Color.dockDark : Color.dockLight)
                    .overlay(alignment: .top) { Divider() }
                    .ignoresSafeArea()
            }
            .environment(\.colorScheme, scheme)
            .contentShape(Rectangle())
            .contextMenu { DockBackgroundPicker() }   // on the band itself; apps and folders keep their own menus
            .animation(.snappy(duration: 0.2), value: scheme)
        }
    }

    @ViewBuilder private var live: some View {
        let preview = store.preview
        let count = CGFloat(preview.apps.count + preview.others.count + 2)   // + Finder and Trash
        // The background button keeps the trailing edge (not during the welcome), so the Dock
        // leaves room for it on both sides and stays in the middle.
        let reserve: CGFloat = store.onboarding ? 0 : 96
        // As big as the window allows, as the real Dock does: each icon plus a tenth for its gap,
        // after the margins, the Dock's own padding and the divider.
        let room = width - 40 - reserve
        let fit = (room - 24 - 14) / (count * 1.1)
        let size = min(80, max(smallest, fit)).rounded(.down)
        let ids = preview.apps.map(\.id) + preview.others.map(\.id)

        let dock = GlassEffectContainer(spacing: 8) {
            HStack(alignment: .bottom, spacing: (size * 0.1).rounded()) {
                DockIcon(url: IconCache.finder, label: "Finder", size: size)
                    .dockHover("Finder", size: size)
                ForEach(preview.apps) { DockItem(tile: $0, size: size) }
                Rectangle()
                    .fill(.separator)
                    .frame(width: 1, height: size * 0.8)
                    .padding(.horizontal, 6)
                    .frame(maxHeight: size, alignment: .center)
                ForEach(preview.others) { DockItem(tile: $0, size: size) }
                DockIcon(image: IconCache.shared.trash, label: "Trash", size: size)
                    .dockHover("Trash", size: size)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 16)   // room for the dot under the folder you're editing
            .glassEffect(.regular, in: .rect(cornerRadius: size * 0.42 + 10))
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.25), value: ids)
            // An app dragged out of a folder onto the Dock (not onto an app or a folder,
            // which take it themselves) leaves the folder and comes back to the Dock.
            .dropDestination(for: URL.self) { urls, _ in
                withAnimation(.snappy) { _ = store.takeOut(urls) }
            }
        }
        Group {
            // More icons than fit at their smallest: the Dock scrolls sideways, so none is cut off.
            if fit < smallest {
                ScrollView(.horizontal) {
                    dock.frame(minWidth: room)   // centred, the moment it does fit
                }
                .scrollClipDisabled()   // an icon's name shows above the Dock
                .frame(maxWidth: room)   // its last icon stops short of the background button
            } else {
                dock
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            if !store.onboarding { DockBackgroundMenu() }
        }
    }
}

/// What's behind the Dock preview: a plain surface that follows light and dark mode, or stays
/// light or dark. Set from the band's own menu, its right-click menu, or Settings.
enum DockBackground: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Nil follows the window.
    var scheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The three backgrounds, as a picker: in a menu its items carry a check.
struct DockBackgroundPicker: View {
    @AppStorage(Prefs.dockBackground, store: Prefs.store) private var background = DockBackground.automatic

    var body: some View {
        Picker("Background", selection: $background) {
            ForEach(DockBackground.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
    }
}

/// A small round button at the Dock's trailing edge that opens the background menu.
struct DockBackgroundMenu: View {
    var body: some View {
        Menu {
            DockBackgroundPicker()
        } label: {
            Image(systemName: "circle.lefthalf.filled")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .fixedSize()
        .help("Background")
        .accessibilityLabel("Dock Preview Background")
        .accessibilityIdentifier("dock-background")
    }
}

/// As in the real Dock: the icon under the pointer rises a little and shows its name.
private struct DockHover: ViewModifier {
    let label: String
    let size: CGFloat
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: hovering && !reduceMotion ? -size * 0.12 : 0)
            .overlay(alignment: .top) {
                if hovering {
                    Text(label)
                        .font(.subheadline)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: .capsule)
                        .offset(y: -size * 0.12 - 28)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .zIndex(hovering ? 1 : 0)
            .onHover { over in withAnimation(.snappy(duration: 0.15)) { hovering = over } }
    }
}

extension View {
    func dockHover(_ label: String, size: CGFloat) -> some View { modifier(DockHover(label: label, size: size)) }
}

struct DockItem: View {
    let tile: DockTile
    let size: CGFloat
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var targeted = false

    var body: some View {
        Group {
            switch tile.kind {
            case .spacer: Color.clear.frame(width: size / 2, height: size)
            case .app: app
            case .folder: folder
            case .file: DockIcon(url: tile.url, label: tile.label, size: size).dockHover(tile.label, size: size)
            }
        }
        // A drop target shrinks or grows to say so. Under Reduce Motion it still does, at once.
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: targeted)
        .onChange(of: targeted) { if targeted { Feedback.lineUp.play() } }
        .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
    }

    @ViewBuilder private var app: some View {
        if let url = tile.url {
            // Hold an app over another and a folder forms around it, as on iPhone.
            DockIcon(url: url, label: tile.label, size: size)
                .scaleEffect(targeted ? 0.78 : 1)
                .background {
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .fill(Color.forming)
                        .frame(width: size * 1.12, height: size * 1.12)
                        .scaleEffect(targeted ? 1 : 0.5)
                        .opacity(targeted ? 1 : 0)
                }
                .dockHover(tile.label, size: size)
                .draggable(url)
                .dropDestination(for: URL.self) { urls, _ in
                    let made = withAnimation(.snappy) { store.drop(urls, onApp: url) }
                    if made { Feedback.made.play() }
                    return made
                } isTargeted: { targeted = $0 }
                .contextMenu {
                    Button("New Folder with “\(tile.label)”") {
                        withAnimation(.snappy) { _ = store.newFolder(apps: [url], name: AppGroups.folderName(url)) }
                    }
                    if !store.folders.isEmpty {
                        Menu("Add to Folder") {
                            let current = store.folder(holding: AppKey.of(url))?.id
                            ForEach(store.folders) { folder in
                                Button(folder.displayName) { withAnimation(.snappy) { _ = store.add([url], to: folder.id) } }
                                    .disabled(folder.id == current)   // already there
                            }
                        }
                    }
                }
        }
    }

    @ViewBuilder private var folder: some View {
        if let folder = store.folder(atPath: tile.url?.path) {
            Button {
                store.selection = folder.id
            } label: {
                FolderFace(folder: folder, size: size)
            }
            .scaleEffect(targeted ? 1.18 : 1)
            .buttonStyle(.press)   // a Dock icon: rises on hover, darkens while pressed, grows as a drop target
            // It hops when you change it, so you see where your change landed.
            .phaseAnimator([0.0, -1.0, 0.0], trigger: reduceMotion ? nil : Landing(folder)) { content, lift in
                content.offset(y: lift * size * 0.25)
            } animation: { _ in .snappy(duration: 0.16) }
            .overlay(alignment: .bottom) {
                // The Dock's own dot, under the folder you're editing. The welcome edits none.
                if store.selection == folder.id && !store.onboarding {
                    Circle().fill(.primary).frame(width: 4, height: 4).offset(y: 7)
                        .transition(.opacity)
                }
            }
            .dockHover(folder.displayName, size: size)
            .accessibilityLabel(folder.displayName)
            .accessibilityAddTraits(store.selection == folder.id ? .isSelected : [])
            .dropDestination(for: URL.self) { urls, _ in
                withAnimation(.snappy) { store.add(urls, to: folder.id) }
            } isTargeted: { targeted = $0 }
            .contextMenu { FolderMenu(id: folder.id) }
        } else {
            DockIcon(url: tile.url, label: tile.label, size: size)
                .dockHover(tile.label, size: size)
        }
    }

    /// What a folder looks like in the Dock; a change here makes it hop. Its name isn't
    /// part of it, so typing a name doesn't.
    private struct Landing: Equatable {
        let look: TileLook, apps: [String], stack: Bool
        init(_ folder: DockFolder) { (look, apps, stack) = (folder.look, folder.apps.map(\.key), folder.asStack) }
    }
}

struct DockIcon: View {
    var url: URL?
    var image: NSImage?   // the Trash, which has no app to ask for its icon
    let label: String
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                AppIcon(url: url)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }
}
