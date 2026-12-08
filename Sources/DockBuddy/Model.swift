import Foundation

/// An app inside a folder: the real app, plus the name shown under it in the folder.
struct AppItem: Identifiable, Hashable {
    var url: URL
    var label: String
    var id: String { key }
    var key: String { AppKey.of(url) }
}

/// One identity per app, so /Applications/Safari.app and the Dock's Safari match.
enum AppKey {
    private static var cache: [String: String] = [:]
    private static let lock = NSLock()   // the app picker reads apps off the main thread

    /// Kept by the path as given, so asking again is a lookup, not a trip to the disk.
    static func of(_ url: URL) -> String {
        let path = url.path
        if let key = lock.withLock({ cache[path] }) { return key }
        let key = Bundle(url: url)?.bundleIdentifier?.lowercased() ?? url.resolvingSymlinksInPath().path
        lock.withLock { cache[path] = key }
        return key
    }
}

/// How a folder's tile looks, after Arc's theme editor: a few named presets, or your own
/// colours picked on a pad (one or two dots make a gradient) with a little grain.
struct TileLook: Codable, Hashable {
    enum Kind: String, Codable { case glass, paper, graphite, color }
    /// A point on the colour pad: `hue` across, `vivid` from soft (0) to strong (1).
    struct Dot: Codable, Hashable { var hue: Double; var vivid: Double }

    var kind: Kind = .glass
    var dots: [Dot] = []
    var grain: Double = 0

    static let glass = TileLook()
    static let maxDots = 2

    /// A look saved by Dock Folders, which only had three tiles.
    init(legacy style: String?) {
        switch style {
        case "light": kind = .paper
        case "dark": kind = .graphite
        default: kind = .glass
        }
    }

    init(kind: Kind = .glass, dots: [Dot] = [], grain: Double = 0) {
        self.kind = kind; self.dots = dots; self.grain = grain
    }

    /// What Dock Folders understands, so it can still read the settings this app writes.
    var legacyStyle: String {
        switch kind {
        case .paper: "light"
        case .graphite: "dark"
        case .glass, .color: "frosted"
        }
    }
}

struct LookPreset: Identifiable {
    let name: String
    let look: TileLook
    var id: String { name }

    static let all: [LookPreset] = [
        LookPreset(name: "Glass", look: .glass),
        LookPreset(name: "Paper", look: TileLook(kind: .paper)),
        LookPreset(name: "Graphite", look: TileLook(kind: .graphite)),
        LookPreset(name: "Sunrise", look: TileLook(kind: .color, dots: [.init(hue: 0.09, vivid: 0.7), .init(hue: 0.96, vivid: 0.75)], grain: 0.35)),
        LookPreset(name: "Ocean", look: TileLook(kind: .color, dots: [.init(hue: 0.53, vivid: 0.55), .init(hue: 0.62, vivid: 0.85)], grain: 0.35)),
        LookPreset(name: "Mint", look: TileLook(kind: .color, dots: [.init(hue: 0.38, vivid: 0.45), .init(hue: 0.47, vivid: 0.7)], grain: 0.35)),
        LookPreset(name: "Grape", look: TileLook(kind: .color, dots: [.init(hue: 0.74, vivid: 0.5), .init(hue: 0.84, vivid: 0.8)], grain: 0.35)),
        LookPreset(name: "Lemon", look: TileLook(kind: .color, dots: [.init(hue: 0.16, vivid: 0.6), .init(hue: 0.1, vivid: 0.8)], grain: 0.35)),
    ]

    static func named(_ look: TileLook) -> String? { all.first { $0.look == look }?.name }

    /// A new colour look, for the dice.
    static func random() -> TileLook {
        let hue = Double.random(in: 0..<1)
        var dots = [TileLook.Dot(hue: hue, vivid: .random(in: 0.4...0.9))]
        if Bool.random() {
            dots.append(.init(hue: (hue + .random(in: 0.05...0.18)).truncatingRemainder(dividingBy: 1), vivid: .random(in: 0.5...0.95)))
        }
        return TileLook(kind: .color, dots: dots, grain: [0, 0.2, 0.35, 0.6].randomElement() ?? 0.35)
    }
}

/// The Dock's "View content as" values (tile-data `showas`).
enum OpenAs: Int, CaseIterable, Identifiable {
    case grid = 2, fan = 1, list = 3
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .grid: "Grid"
        case .fan: "Fan"
        case .list: "List"
        }
    }
}

struct DockFolder: Identifiable, Hashable {
    let id: UUID
    var name: String
    /// The folder's name on disk; nil until it's applied for the first time.
    var savedName: String?
    var apps: [AppItem] = []
    var inDock = true
    /// Shown in Dock Buddy's menu bar launcher. A folder can live in the Dock, the menu bar, or both.
    var inMenuBar = true
    var asStack = false
    var openAs: OpenAs = .grid
    var look: TileLook = .glass
    var hideApps = true

    /// Apps only leave the Dock while the folder is somewhere you can open it.
    var hidesApps: Bool { hideApps && (inDock || inMenuBar) }

    /// The Dock sorts folder contents by name, so everything here does too.
    var sortedApps: [AppItem] {
        apps.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    /// The apps in the order the folder shows them.
    var appURLs: [URL] { sortedApps.map(\.url) }

    /// The name to show while the field is empty: what Apply will call it.
    var displayName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? DockFolder.untitled : name
    }
    static let untitled = "New Folder"

    var summary: String {
        let count = apps.isEmpty ? "No apps yet" : appCount(apps.count)
        if inDock { return count }
        return count + (inMenuBar ? " · Menu bar only" : " · Not shown")
    }
}

/// "1 app", "3 apps".
func appCount(_ count: Int) -> String { count == 1 ? "1 app" : "\(count) apps" }

/// A Dock icon this app took out of the Dock, kept so it can go back where it was:
/// right after the icon that was to its left, or at its old index if that one is gone.
struct RemovedTile: Codable, Hashable {
    var key: String
    var index: Int
    var tile: Data
    var after: String? = nil
}

/// The order your Dock's apps belong in, including the ones folders are hiding.
/// A hidden app goes back to its place in it. It follows you when you rearrange the Dock.
enum HomeOrder {
    /// The Dock as it is now, with each app it's missing slotted back right after the app
    /// that was to its left.
    static func merge(_ dock: [String], into home: [String]) -> [String] {
        var result = dock
        var present = Set(dock)
        for (i, id) in home.enumerated() where !present.contains(id) {
            let at = i == 0 ? 0 : result.firstIndex(of: home[i - 1]).map { $0 + 1 } ?? result.count
            result.insert(id, at: at)
            present.insert(id)
        }
        return result
    }

    /// Hidden apps from before the home order existed: after their old left neighbour, else last.
    static func adding(_ hidden: [RemovedTile], to home: [String]) -> [String] {
        var result = home
        for item in hidden.sorted(by: { $0.index < $1.index }) where !result.contains(item.key) {
            let at = item.after.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? result.count
            result.insert(item.key, at: at)
        }
        return result
    }
}

/// What the Dock itself can't store for a folder.
struct FolderMeta: Codable {
    var look: TileLook = .glass
    var hideApps = true
    var removed: [RemovedTile] = []
    /// Nil for a folder saved before the menu bar launcher existed.
    var inMenuBar: Bool? = nil

    init(look: TileLook = .glass, hideApps: Bool = true, removed: [RemovedTile] = [], inMenuBar: Bool? = nil) {
        self.look = look; self.hideApps = hideApps; self.removed = removed; self.inMenuBar = inMenuBar
    }

    // `style` is what Dock Folders wrote; it's still written, so both apps read the same file.
    private enum CodingKeys: String, CodingKey { case look, style, hideApps, removed, inMenuBar }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        look = try c.decodeIfPresent(TileLook.self, forKey: .look)
            ?? TileLook(legacy: try c.decodeIfPresent(String.self, forKey: .style))
        hideApps = try c.decodeIfPresent(Bool.self, forKey: .hideApps) ?? true
        removed = try c.decodeIfPresent([RemovedTile].self, forKey: .removed) ?? []
        inMenuBar = try c.decodeIfPresent(Bool.self, forKey: .inMenuBar)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(look, forKey: .look)
        try c.encode(look.legacyStyle, forKey: .style)
        try c.encode(hideApps, forKey: .hideApps)
        try c.encode(removed, forKey: .removed)
        try c.encodeIfPresent(inMenuBar, forKey: .inMenuBar)
    }
}

/// The three ways the welcome offers to tidy your Dock, each made only from apps in it.
enum Tidy: String, CaseIterable, Identifiable, Sendable {
    case byKind, fewer, favorites
    var id: String { rawValue }

    /// How many of your most-used apps Keep Favorites leaves in the Dock.
    static let favoriteCount = 6

    /// Fewer Folders: three broad folders. Each name is one a folder of its kind already
    /// answers to (`AppGroup.aliases`), so later suggestions still find it. Browsers stay out.
    static let families: [(name: String, groups: Set<AppGroup>)] = [
        ("Work", [.productivity, .social, .developer, .finance, .education]),
        ("Media", [.entertainment, .creativity, .reading, .games, .lifestyle, .health, .travel]),
        ("Utilities", [.utilities]),
    ]

    var title: String {
        switch self {
        case .byKind: "By Kind"
        case .fewer: "Fewer Folders"
        case .favorites: "Keep Favorites"
        }
    }

    var detail: String {
        switch self {
        case .byKind: "A folder for each kind of app."
        case .fewer: "Three big folders: Work, Media and Utilities."
        case .favorites: "Your \(Self.favoriteCount) most-used apps stay out. The rest go into folders."
        }
    }

    /// Buddy's line once you've picked it.
    var bubble: String {
        switch self {
        case .byKind: "I sorted your apps by kind."
        case .fewer: "Three big folders, coming up."
        case .favorites: "Your favorites stay out."
        }
    }
}

/// Apps of one kind, offered as a folder: the ones in your Dock, plus apps you use often
/// that aren't in the Dock yet.
struct Suggestion: Identifiable, Hashable {
    var name: String
    /// Every app the folder gets: the ones from your Dock first, then the ones you use.
    var apps: [URL]
    /// Set when you already have a folder of this kind: the apps go into it.
    var into: UUID?
    /// The kind of app, which is also what Hide Suggestion remembers.
    var group: String
    /// How many of `apps` are in your Dock; the rest are apps you use that aren't.
    var inDock: Int
    var id: String { group }
    /// What clicking it does.
    var action: String { into == nil ? "Make Folder" : "Add to \(name)" }
    /// The line under its name: "3 apps in your Dock", "2 in your Dock, 3 you use",
    /// or "1 more app" for a folder you have.
    var detail: String {
        if into != nil { return apps.count == 1 ? "1 more app" : "\(apps.count) more apps" }
        let used = apps.count - inDock
        if used == 0 { return appCount(inDock) + " in your Dock" }
        if inDock == 0 { return appCount(used) + " you use" }
        return "\(inDock) in your Dock, \(used) you use"
    }
}
