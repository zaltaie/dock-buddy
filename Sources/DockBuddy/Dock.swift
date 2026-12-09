import AppKit
import UniformTypeIdentifiers

/// One item in the Dock, parsed from the Dock's preferences.
struct DockTile: Identifiable {
    enum Kind { case app, folder, file, spacer }

    var id: String
    let kind: Kind
    let url: URL?
    let label: String

    init(raw: [String: Any], index: Int) {
        let type = raw["tile-type"] as? String ?? ""
        let data = raw["tile-data"] as? [String: Any] ?? [:]
        url = Self.url(of: raw)
        if type.contains("spacer") { kind = .spacer }
        else if type == "directory-tile" { kind = .folder }
        else if url?.pathExtension == "app" { kind = .app }
        else { kind = .file }
        label = data["file-label"] as? String ?? url?.deletingPathExtension().lastPathComponent ?? ""
        // The app or file first: the Dock hands out new GUIDs every time it restarts, and the
        // preview would redraw every icon after each Apply. A spacer has nothing but its GUID,
        // so it goes by its place.
        id = Self.stableIdentity(of: raw) ?? (kind == .spacer ? "spacer-\(index)" : nil)
            ?? (raw["GUID"] as? Int).map(String.init) ?? "tile-\(index)"
    }

    static func url(of raw: [String: Any]) -> URL? {
        let data = raw["tile-data"] as? [String: Any]
        guard let file = data?["file-data"] as? [String: Any], let string = file["_CFURLString"] as? String else { return nil }
        return (file["_CFURLStringType"] as? Int) == 15 ? URL(string: string) : URL(fileURLWithPath: string)
    }

    static func appKey(of raw: [String: Any]) -> String? {
        guard let url = url(of: raw), url.pathExtension == "app" else { return nil }
        return AppKey.of(url)
    }

    /// Stable across Dock restarts: the app's identity, else the file's URL.
    static func identity(of raw: [String: Any]) -> String? {
        stableIdentity(of: raw) ?? (raw["GUID"] as? Int).map(String.init)
    }

    /// Nil for spacers, whose only identity changes every time the Dock restarts.
    static func stableIdentity(of raw: [String: Any]) -> String? {
        appKey(of: raw) ?? url(of: raw)?.absoluteString
    }

    static func folderTile(_ dir: URL, label: String) -> [String: Any] {
        ["tile-type": "directory-tile",
         "tile-data": ["file-data": ["_CFURLString": dir.absoluteString, "_CFURLStringType": 15],
                       "file-label": label, "file-type": 2, "arrangement": 1, "preferreditemsize": -1]]
    }

    static func appTile(_ app: URL) -> [String: Any] {
        ["tile-type": "file-tile",
         "tile-data": ["file-data": ["_CFURLString": app.absoluteString, "_CFURLStringType": 15],
                       "file-label": AppInfo.name(app), "file-type": 41]]
    }

    static func encode(_ tile: [String: Any]) -> Data {
        (try? PropertyListSerialization.data(fromPropertyList: tile, format: .binary, options: 0)) ?? Data()
    }

    static func decode(_ data: Data) -> [String: Any]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}

struct DockState: Equatable {
    var apps: [[String: Any]] = []
    var others: [[String: Any]] = []

    static func == (a: DockState, b: DockState) -> Bool {
        (a.apps as NSArray).isEqual(to: b.apps) && (a.others as NSArray).isEqual(to: b.others)
    }

    /// What the Dock shows, tile by tile: each tile's kind, what it opens, its name and how a
    /// folder opens. Leaves out what the Dock writes for itself (GUIDs, bookmarks, dates), which
    /// changes on every restart without anything in the Dock changing.
    var layout: [String] {
        func describe(_ raw: [String: Any]) -> String {
            let data = raw["tile-data"] as? [String: Any] ?? [:]
            let fields: [Any?] = [raw["tile-type"], DockTile.stableIdentity(of: raw), data["file-label"],
                                  data["displayas"], data["showas"], data["arrangement"]]
            return fields.map { $0.map { "\($0)" } ?? "" }.joined(separator: "|")
        }
        return apps.map(describe) + ["|"] + others.map(describe)
    }
}

/// Test mode, in debug builds only. With DOCKBUDDY_SANDBOX=<folder> in the environment, the
/// Dock's settings, the folders and the backups all live in that folder, and the real Dock
/// is never touched. The app you ship has no such switch (App Review 2.5.19: nothing hidden).
enum TestMode {
    #if DEBUG
    static let dir: URL? = ProcessInfo.processInfo.environment["DOCKBUDDY_SANDBOX"]
        .map { URL(fileURLWithPath: $0, isDirectory: true) }
    #else
    static let dir: URL? = nil
    #endif
    static var dockFile: URL? { dir?.appending(path: "com.apple.dock.plist") }
}

/// Reads and writes the Dock's preferences, the same ones `defaults` edits. Everything goes
/// through the helper's three commands (`DockHelper`), in both editions.
enum DockPrefs {
    /// Nil when the Dock couldn't be read, which is not the same as a Dock with nothing in it.
    static func read() -> DockState? { state(of: DockHelper.run("read")) }

    /// The Dock's tiles, from what the helper's `read` printed (`defaults export`). Nil when
    /// that isn't the Dock's settings at all: the helper didn't run, or printed nothing.
    static func state(of data: Data?) -> DockState? {
        guard let data, !data.isEmpty,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return DockState(apps: plist["persistent-apps"] as? [[String: Any]] ?? [],
                         others: plist["persistent-others"] as? [[String: Any]] ?? [])
    }

    /// The Dock's settings file, which the Dock rewrites whenever it changes. Out of reach in
    /// the App Sandbox, where only the helper can see it.
    private static let file: URL? = DockHelper.sandboxed ? nil
        : TestMode.dockFile ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Preferences/com.apple.dock.plist")

    /// When the Dock's settings and the folders last changed: a few file dates, read in
    /// microseconds. The 2-second check compares these before it starts the helper. Nil in the
    /// sandbox, where the Dock's file can't be seen, so there every check reads the Dock.
    static func changes(dock file: URL? = file, folders root: URL = FolderDisk.root) -> [Date]? {
        let fm = FileManager.default
        // Asked of the file system each time: a URL keeps the values it was given, so the same
        // URL asked twice could miss a change.
        func modified(_ url: URL) -> Date? { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date }
        guard let file, let dock = modified(file) else { return nil }
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return [dock, modified(root) ?? .distantPast] + folders.compactMap(modified).sorted()
    }

    /// The helper takes the Dock's settings whole, so this starts from all of them as they are now:
    /// `current`, as the helper just read them, or a new read. False when the Dock's settings
    /// couldn't be read or written: the Dock is as it was.
    static func write(_ state: DockState, over current: Data? = nil) -> Bool {
        let given = current.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        guard var all = given ?? DockHelper.dock() else { return false }
        all["persistent-apps"] = state.apps
        all["persistent-others"] = state.others
        guard let data = try? PropertyListSerialization.data(fromPropertyList: all, format: .xml, options: 0) else { return false }
        return DockHelper.run("write", input: data) != nil
    }

    /// Restarts the Dock. The helper first deletes the Dock's own icon cache: the Dock keeps a
    /// folder's picture there across restarts, even after the folder's icon and modified date
    /// change, so without this a folder kept its old look until you logged out.
    static func restartDock() { DockHelper.run("restart") }

    static var backups: URL {
        FolderDisk.home.appending(path: "Library/Application Support/Dock Folders/Backups", directoryHint: .isDirectory)
    }

    /// Saves the whole Dock (`data`, as the helper read it) before every change. Keeps the newest 30.
    static func backup(_ data: Data) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: backups, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: ".")
        let file = backups.appending(path: "Dock \(stamp).plist")
        guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }   // whole, or not at all
        for old in allBackups().dropFirst(30) { try? fm.removeItem(at: old) }
        return file
    }

    /// Newest first.
    static func allBackups() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "plist" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// The Dock's icons as a backup has them. Nil when the backup can't be read.
    static func saved(in backup: URL) -> DockState? { state(of: try? Data(contentsOf: backup)) }
}

/// Folders live in ~/Dock Folders, one real folder each, holding a shortcut for each app (`AppOpener`).
/// The app was renamed Dock Buddy; this folder and the backups keep the old name, so Dock tiles and backups made before still work.
enum FolderDisk {
    /// Your home folder; the app's own container in the Mac App Store edition; the test folder in test mode.
    static let home = (DockHelper.sandboxed ? nil : TestMode.dir) ?? FileManager.default.homeDirectoryForCurrentUser
    static let root = home.appending(path: "Dock Folders", directoryHint: .isDirectory)
    static func url(_ name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory) }
    private static var metaURL: URL { root.appending(path: ".dockfolders.json") }
    private static var orderURL: URL { root.appending(path: ".dockorder.json") }

    static func readOrder() -> [String] { read(orderURL) ?? [] }
    static func writeOrder(_ order: [String]) { try? write(order, to: orderURL) }
    static func readMeta() -> [String: FolderMeta] { read(metaURL) ?? [:] }
    /// Throws when it can't be saved: Apply stops there, before it hides an app it couldn't remember.
    static func writeMeta(_ meta: [String: FolderMeta]) throws { try write(meta, to: metaURL) }

    private static func read<T: Decodable>(_ file: URL) -> T? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func write(_ value: some Encodable, to file: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }

    struct Entry {
        /// An app kept in the folder itself, a shortcut (`AppOpener`), or one that's outdated and
        /// is swapped for a shortcut on the next sync: a symlink or alias (from before shortcuts), a
        /// Dock Buddy opener from 1.2 or before, or a shortcut to where its app used to be.
        enum Kind { case app, outdated, opener }
        var url: URL; var target: URL; var kind: Kind; var label: String
    }

    static func scan() -> [(name: String, apps: [AppItem])] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        return items
            .filter { item in
                let values = try? item.resourceValues(forKeys: keys)
                return values?.isDirectory == true && values?.isSymbolicLink != true && values?.isPackage != true
            }
            .map(\.lastPathComponent)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { name in
                var seen = Set<String>()
                let apps = entries(in: url(name))
                    .map { AppItem(url: $0.target, label: $0.label) }
                    .filter { seen.insert($0.key).inserted }
                return (name, apps)
            }
    }

    static func entries(in dir: URL) -> [Entry] {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isAliasFileKey, .isRegularFileKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        return items.compactMap { item in
            let values = try? item.resourceValues(forKeys: keys)
            var target = item, kind = Entry.Kind.app
            var label = item.lastPathComponent
            if values?.isSymbolicLink == true {
                target = item.resolvingSymlinksInPath(); kind = .outdated
            } else if values?.isAliasFile == true, let resolved = try? URL(resolvingAliasFileAt: item, options: [.withoutUI, .withoutMounting]) {
                target = resolved; kind = .outdated
            } else if values?.isRegularFile == true, let shortcut = AppOpener.resolve(item) {
                target = shortcut.app; kind = shortcut.current ? .opener : .outdated; label = AppOpener.label(item)
            }
            guard target.pathExtension == "app" else { return nil }
            if label.hasSuffix(".app") { label.removeLast(4) }
            return Entry(url: item, target: target, kind: kind, label: label)
        }
    }

    /// Makes the folder on disk match: renames it, adds and removes shortcuts, and swaps outdated
    /// ones (links, old openers, shortcuts to a moved app) for new. Returns the shortcuts it
    /// wrote, which need icons.
    /// `base` is the Dock Folders folder; tests pass a temporary one.
    @discardableResult
    static func sync(_ folder: DockFolder, in base: URL = root) throws -> [Entry] {
        let fm = FileManager.default
        func at(_ name: String) -> URL { base.appending(path: name, directoryHint: .isDirectory) }
        let dir = at(folder.name)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        if let old = folder.savedName, old != folder.name, fm.fileExists(atPath: at(old).path) {
            if old.lowercased() == folder.name.lowercased() {   // case-only rename
                let temp = at(old + " " + UUID().uuidString)
                try fm.moveItem(at: at(old), to: temp)
                try fm.moveItem(at: temp, to: dir)
            } else {
                try fm.moveItem(at: at(old), to: dir)
            }
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let wanted = Dictionary(folder.apps.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var done = Set<String>()
        for entry in entries(in: dir) {
            let key = AppKey.of(entry.target)
            if entry.kind != .outdated, let app = wanted[key], !done.contains(key), app.label == entry.label || entry.kind == .app {
                done.insert(key)
                continue
            }
            if entry.kind != .app { try fm.removeItem(at: entry.url) }   // never deletes a real app
        }
        var made: [Entry] = []
        for app in folder.apps where !done.contains(app.key) {
            let name = numbered(safe(app.label, fallback: AppInfo.name(app.url))) { exists(dir.appending(path: AppOpener.fileName($0))) }
            let file = dir.appending(path: AppOpener.fileName(name))
            try AppOpener.write(app.url, to: file)
            made.append(Entry(url: file, target: app.url, kind: .opener, label: name))
            done.insert(app.key)
        }
        return made
    }

    /// Every opener in the folder named `name`.
    static func openers(in name: String) -> [Entry] {
        entries(in: url(name)).filter { $0.kind == .opener }
    }

    /// True when the folder holds outdated shortcuts (`Entry.Kind.outdated`).
    static func hasOutdated(_ name: String) -> Bool {
        entries(in: url(name)).contains { $0.kind == .outdated }
    }

    /// Writes the folder's icon, then moves the folder's modified date on, so Finder and other
    /// apps see the new icon. The Dock also needs its icon cache cleared (`DockPrefs.restartDock`).
    static func setIcon(_ image: NSImage?, name: String) {
        IconWriter.set(image, on: url(name))
    }

    /// Finder keeps a folder's own icon in a file named "Icon" plus a carriage return.
    static func hasIcon(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: url(name).appending(path: "Icon\r").path)
    }

    static func trash(_ name: String) throws {
        guard exists(url(name)) else { return }
        try FileManager.default.trashItem(at: url(name), resultingItemURL: nil)
    }

    /// `base`, or "base 2", "base 3" and so on: the first that isn't taken.
    static func numbered(_ base: String, taken: (String) -> Bool) -> String {
        var name = base, n = 2
        while taken(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    static func safe(_ name: String, fallback: String = DockFolder.untitled) -> String {
        var clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        while clean.hasPrefix(".") { clean.removeFirst() }
        while clean.utf8.count > 200 { clean.removeLast() }   // the disk allows 255 bytes; numbering adds a few
        clean = clean.trimmingCharacters(in: .whitespaces)
        // A name that ends like an app's ("Games.app") would make the folder a package: one file
        // in Finder, and no longer a folder here. The dot becomes a space.
        while case let ending = (clean as NSString).pathExtension, !ending.isEmpty,
              UTType(filenameExtension: ending, conformingTo: .directory)?.conforms(to: .package) == true {
            clean = ((clean as NSString).deletingPathExtension + " " + ending).trimmingCharacters(in: .whitespaces)
        }
        return clean.isEmpty ? fallback : clean
    }

    /// True for anything at the path, including a link whose app is gone.
    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
}

enum AppInfo {
    static func name(_ url: URL) -> String {
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        return name
    }

    static func installed() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let roots = ["/Applications", "/System/Applications", "\(home)/Applications"]
        var found: [URL] = [], seen = Set<String>()
        func walk(_ dir: URL, depth: Int) {
            let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for item in items {
                if item.pathExtension == "app" {
                    if seen.insert(AppKey.of(item)).inserted { found.append(item) }
                } else if depth > 0, (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    walk(item, depth: depth - 1)
                }
            }
        }
        for root in roots { walk(URL(fileURLWithPath: root), depth: 1) }
        return found
    }
}
