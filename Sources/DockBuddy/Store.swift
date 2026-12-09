import AppKit
import Observation
import SwiftUI

/// The app's state: the real Dock, your folders as saved, and the draft you're editing.
/// Nothing touches the Dock until `apply()`.
@MainActor @Observable
final class Store {
    var folders: [DockFolder] = []
    var selection: DockFolder.ID?
    var errorMessage: String?
    var saved: [DockFolder] = []
    var base = DockState()
    var meta: [String: FolderMeta] = [:]
    var home: [String] = []
    /// The Mac App Store edition reaches the Dock through a helper you install (`DockHelper`).
    var helperInstalled = DockHelper.installed
    /// False only in the Mac App Store edition before the helper is installed: folders still
    /// work and open from the menu bar, but the Dock can't be shown or updated.
    var reachesDock: Bool { helperInstalled }
    @ObservationIgnored private var readingDock = false
    /// Counts reloads. A timed read of the Dock that started before one is out of date when it lands.
    @ObservationIgnored private var generation = 0
    /// A short celebration after the Dock changes.
    var moment: Moment?
    /// Suggestions you hid, by name in lower case. They stay hidden until you show them again.
    var hiddenSuggestions: Set<String> = [] {
        didSet { if canAutoApply { Prefs.store.set(hiddenSuggestions.sorted(), forKey: Prefs.hiddenSuggestions) } }
    }
    /// Apps you took out of a folder: no suggestion offers them again, so taking one out
    /// doesn't bring it straight back as "1 more app". Adding it to a folder clears it.
    var leftOut: Set<String> = [] {
        didSet { if canAutoApply { Prefs.store.set(leftOut.sorted(), forKey: Prefs.leftOutApps) } }
    }
    /// Every installed app, with its kind and when you last used it, for suggestions that
    /// look past your Dock. Read off the main thread at launch and again every 10 minutes
    /// you come back; empty in tests, so theirs come from the made-up Dock alone.
    var catalog = AppCatalog()
    @ObservationIgnored private var scanningApps = false
    /// True while an automatic Apply is waiting for you to finish.
    var applySoon = false
    /// Whether the welcome shows the Dock preview: only on its pages that change your Dock.
    var onboardingShowsDock = false
    /// Onboarding makes its own folders and applies them itself.
    var onboarding = false {
        didSet {
            guard oldValue, !onboarding else { return }
            drafts = []
            onboardingShowsDock = false
            // Apply and Not Now both leave nothing waiting. Anything left is picks from a welcome
            // closed halfway, which were never yours to apply.
            if hasChanges {
                folders = saved
                keepSelection()
            }
            addingApps = false
            // The welcome's picks were never edits of yours, so Undo has none of them to take back.
            undoManager?.removeAllActions()
            lastEdit = nil
        }
    }
    /// What onboarding's current picks added: a folder it made, or apps it put in one of yours.
    @ObservationIgnored private var drafts: [(id: UUID, apps: Set<String>, made: Bool)] = []
    var autoApply: Bool { canAutoApply && Prefs.store.object(forKey: Prefs.autoApply) as? Bool ?? true }
    /// Only the app's own store may write the Dock by itself; tests and previews never do.
    @ObservationIgnored let canAutoApply: Bool
    @ObservationIgnored private var pendingApply: Task<Void, Never>?
    /// Set while a folder's name has focus: the Dock waits for a pause in your typing, so it
    /// isn't written half-typed, and updates as soon as you leave the field. (Clicking around
    /// on a Mac doesn't take focus from a text field, so it can't wait for that alone.)
    @ObservationIgnored var typingName = false {
        didSet { if !typingName { scheduleApply() } }
    }
    @ObservationIgnored var reopenWindow: (() -> Void)?
    /// The window's, so Edit > Undo takes back edits that aren't applied yet.
    @ObservationIgnored var undoManager: UndoManager?
    @ObservationIgnored private var lastEdit: (action: String, at: Date)?
    /// Checks for changes made in the Dock or in Finder every 2 seconds, only while Dock Buddy
    /// is the front app. With another app in front it doesn't run, so it never wakes the Mac.
    @ObservationIgnored private var timer: Timer?
    /// When the Dock and the folders last changed, as of the last read (`DockPrefs.changes`).
    @ObservationIgnored private var lastChanges: [Date]?

    /// Folders deleted outside the app, in Finder, that your Dock still shows or that were hiding
    /// apps. They wait for Apply like a folder deleted here: its tile goes, its apps come back.
    var gone: [String] = []
    /// Whether an app is still on this Mac: one uninstalled while a folder hid it doesn't come
    /// back to the Dock as a question mark. The tests' made-up Docks say yes to every app.
    @ObservationIgnored var isInstalled: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    /// How often you've opened an app, asked of Spotlight for that one app (`tidy`). A seam: the
    /// tests answer for themselves.
    @ObservationIgnored var useCount: (URL) -> Int = { AppCatalog.uses(of: $0) }
    /// Called after every load, so the app can tell when it has nothing left to show (`AppDelegate`).
    @ObservationIgnored var afterLoad: (() -> Void)?
    /// True while Apply runs: the load at its end doesn't start another.
    @ObservationIgnored private var applying = false

    var hasChanges: Bool { folders != saved || !gone.isEmpty }
    var canRestore: Bool { !DockPrefs.allBackups().isEmpty }
    func isEdited(_ folder: DockFolder) -> Bool { applied(folder.id) != folder }

    /// The folder as it was last applied; nil for one that's new.
    private func applied(_ id: UUID) -> DockFolder? { saved.first { $0.id == id } }
    private func index(of id: UUID?) -> Int? { folders.firstIndex { $0.id == id } }
    /// The sidebar always has a folder selected while there is one.
    private func keepSelection() {
        if index(of: selection) == nil { selection = folders.first?.id }
    }

    init(canAutoApply: Bool = false) {
        self.canAutoApply = canAutoApply
        if canAutoApply {
            hiddenSuggestions = Set(Prefs.store.stringArray(forKey: Prefs.hiddenSuggestions) ?? [])
            leftOut = Set(Prefs.store.stringArray(forKey: Prefs.leftOutApps) ?? [])
        }
        load()
        guard canAutoApply else { return }   // a test's store reads once and is left alone
        scanApps()
        // Live while you're here: catch up whenever you come back, then follow changes made in
        // the Dock or in Finder until you leave.
        let center = NotificationCenter.default
        _ = center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cameBack() }
        }
        _ = center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.timer?.invalidate()
                self?.timer = nil
            }
        }
    }

    private func cameBack() {
        scanApps()
        followHelper()
        refresh(always: true)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 0.5   // lets macOS line this up with its other wake-ups
    }

    /// A store over a Dock you hand it, with no folders, that reads nothing from disk.
    /// The tests use it, so they run the same on any Mac, whatever your own Dock holds.
    init(dock: DockState, catalog: AppCatalog = AppCatalog()) {
        canAutoApply = false
        isInstalled = { _ in true }
        useCount = { _ in 0 }
        base = dock
        self.catalog = catalog
        home = dock.apps.compactMap(DockTile.stableIdentity(of:))
    }

    /// Reads every installed app off the main thread, at most every 10 minutes. Suggestions
    /// update when it's done; until then they come from your Dock alone.
    private func scanApps() {
        guard !scanningApps, Date.now.timeIntervalSince(catalog.scanned) > 600 else { return }
        scanningApps = true
        Task { [weak self] in
            let scanned = await Task.detached(priority: .utility) { AppCatalog.scan() }.value
            self?.scanningApps = false
            self?.catalog = scanned
        }
    }

    // MARK: Loading

    /// Reads the Dock and your folders, or takes them as a check just read them off the main
    /// thread. `keepingUndo` after your own Apply: Undo still takes it back. Changes made
    /// outside the app clear it.
    func load(keepingUndo: Bool = false, dock: DockState? = nil, disk: [(name: String, apps: [AppItem])]? = nil) {
        generation += 1
        // A Dock that couldn't be read isn't an empty one: keep showing the last one that was.
        base = dock ?? DockPrefs.read() ?? (reachesDock ? base : DockState())
        meta = FolderDisk.readMeta()
        defer {   // after adopting folders made elsewhere, so their apps have places too
            home = HomeOrder.adding(meta.values.flatMap(\.removed),
                                    to: HomeOrder.merge(base.apps.compactMap(DockTile.stableIdentity(of:)), into: FolderDisk.readOrder()))
        }
        let dockKeys = Set(base.apps.compactMap(DockTile.appKey(of:)))
        // The same folder keeps the same identity after it's written, so the page you're on
        // stays put and Undo still knows it.
        let ids = Dictionary(folders.map { ($0.name, $0.id) } + saved.compactMap { f in f.savedName.map { ($0, f.id) } },
                             uniquingKeysWith: { a, _ in a })
        let disk = disk ?? FolderDisk.scan()
        func dockTile(of name: String) -> [String: Any]? {
            base.others.first { DockTile.url(of: $0)?.path == FolderDisk.url(name).path }
        }
        // What's remembered of folders that are no longer on disk.
        var orphans = Set(meta.keys).subtracting(disk.map(\.name))
        var renamed = Set<String>()
        saved = disk.map { name, apps in
            var tile = dockTile(of: name)
            // Renamed in Finder: the same folder, still hiding the same apps. Until the Dock
            // catches up, its tile goes by the old name.
            if meta[name] == nil, let old = Self.formerName(of: apps, among: orphans, in: meta) {
                meta[name] = meta.removeValue(forKey: old)
                orphans.remove(old)
                renamed.insert(old)
                tile = tile ?? dockTile(of: old)
            }
            let data = tile?["tile-data"] as? [String: Any] ?? [:]
            var m = meta[name] ?? Self.adopt(apps, inDock: tile != nil, dockKeys: dockKeys,
                                              lastApp: base.apps.last.flatMap(DockTile.identity(of:)))
            // From before the menu bar launcher: a folder that wasn't in the Dock was hiding nothing.
            // Keep it that way now that it shows in the menu bar.
            if m.inMenuBar == nil && tile == nil { m.hideApps = false }
            meta[name] = m
            return DockFolder(
                id: ids[name] ?? UUID(), name: name, savedName: name, apps: apps,
                inDock: tile != nil,
                inMenuBar: m.inMenuBar ?? true,
                asStack: data["displayas"] as? Int == 0,
                openAs: OpenAs(rawValue: data["showas"] as? Int ?? 2) ?? .grid,
                look: m.look, hideApps: m.hideApps)
        }
        // The sidebar follows the Dock's order; folders not in the Dock come last.
        let order = base.others.compactMap { DockTile.url(of: $0)?.path }
        func place(_ folder: DockFolder) -> Int { order.firstIndex(of: FolderDisk.url(folder.name).path) ?? order.count }
        saved.sort { place($0) < place($1) }
        folders = saved
        keepSelection()
        if !keepingUndo { undoManager?.removeAllActions() }   // the Dock changed under the old edits
        lastEdit = nil
        // Deleted in Finder, but still in the Dock or still hiding apps. Only with the Dock in
        // reach, where Apply can put that right.
        gone = !reachesDock ? [] : orphans.union(renamed).filter { name in
            guard !FolderDisk.exists(FolderDisk.url(name)) else { return false }
            return meta[name]?.removed.isEmpty == false || dockTile(of: name) != nil
        }.sorted()
        if !gone.isEmpty && !applying { scheduleApply() }
        afterLoad?()
    }

    /// The name a folder had before it was renamed outside the app: one that's no longer on disk
    /// and was hiding only apps this folder holds.
    private static func formerName(of apps: [AppItem], among orphans: Set<String>, in meta: [String: FolderMeta]) -> String? {
        let keys = Set(apps.map(\.key))
        return orphans.sorted().first { name in
            guard let hidden = meta[name]?.removed, !hidden.isEmpty else { return false }
            return hidden.allSatisfy { keys.contains($0.key) }
        }
    }

    /// A folder made outside this app: if its apps aren't in the Dock, count them as hidden,
    /// so deleting the folder puts them back.
    private static func adopt(_ apps: [AppItem], inDock: Bool, dockKeys: Set<String>, lastApp: String?) -> FolderMeta {
        let hidden = inDock && !apps.isEmpty && apps.allSatisfy { !dockKeys.contains($0.key) }
        guard hidden else { return FolderMeta(hideApps: !inDock) }
        // Their old places are unknown: they come back in a row at the end of the apps.
        var after = lastApp
        let removed = apps.enumerated().map { i, app in
            defer { after = app.key }
            return RemovedTile(key: app.key, index: 10_000 + i, tile: DockTile.encode(DockTile.appTile(app.url)), after: after)
        }
        return FolderMeta(hideApps: true, removed: removed)
    }

    /// Catches up with the Dock and the folders on disk. A read starts the helper (about 8 ms)
    /// and opens every app in your folders, so it's off the main thread, and the timer only
    /// reads when a file date says something changed (`always` on coming back to the app).
    private func refresh(always: Bool = false) {
        guard reachesDock, !readingDock else { return }
        let changes = DockPrefs.changes()
        guard always || changes == nil || changes != lastChanges else { return }
        lastChanges = changes
        readingDock = true
        let started = generation
        Task { [weak self] in
            let (dock, disk) = await Task.detached(priority: .utility) { (DockPrefs.read(), FolderDisk.scan()) }.value
            guard let self else { return }
            self.readingDock = false
            // An Apply landed while this was reading: it's the Dock from before it.
            guard started == self.generation else { return }
            // Unreadable this time: nothing changes, and the next check reads again.
            guard let dock else { self.lastChanges = nil; return }
            self.refresh(to: dock, disk: disk)
        }
    }

    private func refresh(to now: DockState, disk: [(name: String, apps: [AppItem])]) {
        // What the Dock shows, not the fields it adds itself: after every restart it gives each
        // tile a new GUID, which isn't a change made elsewhere and mustn't clear Undo.
        let moved = now.layout != base.layout
        if hasChanges {
            if now != base { base = now }   // keep your edits, show them over the Dock as it is
        } else if moved || !Self.matches(disk, saved) {
            load(dock: now, disk: disk)
        } else if now != base {
            base = now
        }
    }

    /// Whether the folders on disk are the ones shown. Order doesn't count: the sidebar
    /// follows the Dock's order and the disk follows the alphabet.
    static func matches(_ disk: [(name: String, apps: [AppItem])], _ shown: [DockFolder]) -> Bool {
        Set(disk.map { signature($0.name, $0.apps) }) == Set(shown.map { signature($0.savedName ?? "", $0.apps) })
    }

    private static func signature(_ name: String, _ apps: [AppItem]) -> String {
        name + "|" + apps.map { "\($0.key)=\($0.label)" }.sorted().joined(separator: ",")
    }

    // MARK: The plan: what the Dock will look like after Apply

    struct Plan { var dock: DockState; var meta: [String: FolderMeta]; var home: [String] }

    /// With no edits the plan is the Dock exactly as it is. Only what you changed moves.
    func plan() -> Plan {
        var apps = base.apps, others = base.others
        var newMeta: [String: FolderMeta] = [:]

        func hides(_ folder: DockFolder) -> Bool { folder.hidesApps }
        func appIndex(_ key: String) -> Int? { apps.firstIndex { DockTile.appKey(of: $0) == key } }
        func folderIndex(_ name: String?) -> Int? {
            guard let name else { return nil }
            return others.firstIndex { DockTile.url(of: $0)?.path == FolderDisk.url(name).path }
        }
        func position(_ identity: String) -> Int? { apps.firstIndex { DockTile.identity(of: $0) == identity } }
        // Your Dock as it is now, with every hidden app in its place.
        let home = HomeOrder.merge(apps.compactMap(DockTile.stableIdentity(of:)), into: self.home)
        let homeIndex = Dictionary(home.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })

        /// Every app coming back, from every folder, in one go: each goes right after the
        /// nearest app to its left in the home order that's in the Dock.
        func restore(_ list: [RemovedTile]) {
            var keys = Set<String>()
            let pending = list
                .filter { !shows($0) && keys.insert($0.key).inserted }
                .sorted { (homeIndex[$0.key] ?? Int.max, $0.index) < (homeIndex[$1.key] ?? Int.max, $1.index) }
            for item in pending {
                guard !shows(item), let tile = DockTile.decode(item.tile) else { continue }
                // Uninstalled while it was hidden: it would come back as a question mark.
                if let app = DockTile.url(of: tile), !isInstalled(app) { continue }
                apps.insert(tile, at: place(item))
            }
        }
        /// Whether the Dock already shows the app a hidden icon stands for. Two copies of one
        /// app are two icons (Xcode and Xcode-beta share an identifier): one being in the Dock
        /// doesn't stand in for the other, while both are still on this Mac.
        func shows(_ item: RemovedTile) -> Bool {
            let copies = apps.filter { DockTile.appKey(of: $0) == item.key }
            guard !copies.isEmpty else { return false }
            guard let hidden = DockTile.decode(item.tile).flatMap(DockTile.url(of:)) else { return true }
            return copies.contains { copy in
                guard let shown = DockTile.url(of: copy), Self.realPath(shown) != Self.realPath(hidden) else { return true }
                return !(isInstalled(shown) && isInstalled(hidden))
            }
        }
        func place(_ item: RemovedTile) -> Int {
            guard let h = homeIndex[item.key] else {
                return item.after.flatMap(position).map { $0 + 1 } ?? min(item.index, apps.count)
            }
            for j in stride(from: h - 1, through: 0, by: -1) {
                if let p = position(home[j]) { return p + 1 }
            }
            return 0
        }
        var comingBack: [RemovedTile] = []

        // Deleted folders leave the Dock and give their apps back.
        for old in saved where !folders.contains(where: { $0.id == old.id }) {
            if let i = folderIndex(old.savedName) { others.remove(at: i) }
            comingBack += meta[old.savedName ?? ""]?.removed ?? []
        }
        // So do folders deleted in Finder.
        for name in gone {
            if let i = folderIndex(name) { others.remove(at: i) }
            comingBack += meta[name]?.removed ?? []
        }

        // Pass 1: each folder's Dock tile, and apps going back to the Dock.
        for folder in folders {
            var m = folder.savedName.flatMap { meta[$0] } ?? FolderMeta()
            m.look = folder.look
            m.hideApps = folder.hideApps
            m.inMenuBar = folder.inMenuBar

            let existing = folderIndex(folder.savedName)
            if folder.inDock {
                var tile = existing.map { others[$0] } ?? [:]
                if existing == nil || folder.savedName != folder.name {
                    tile = DockTile.folderTile(FolderDisk.url(folder.name), label: folder.name)
                }
                var data = tile["tile-data"] as? [String: Any] ?? [:]
                data["displayas"] = folder.asStack ? 0 : 1
                data["showas"] = folder.openAs.rawValue
                data["arrangement"] = 1
                tile["tile-data"] = data
                if let existing { others[existing] = tile } else { others.append(tile) }   // new ones go last, as in the sidebar
            } else if let existing {
                others.remove(at: existing)
            }

            let kept = hides(folder) ? Set(folder.apps.map(\.key)) : []
            comingBack += m.removed.filter { !kept.contains($0.key) }
            m.removed.removeAll { !kept.contains($0.key) }
            newMeta[folder.name] = m
        }
        restore(comingBack)

        // Folder tiles take the sidebar's order, in the places folder tiles already hold.
        let order = folders.filter(\.inDock).map { FolderDisk.url($0.name).path }
        let slots = others.indices.filter { order.contains(DockTile.url(of: others[$0])?.path ?? "") }
        let tiles = slots.map { others[$0] }.sorted {
            (order.firstIndex(of: DockTile.url(of: $0)?.path ?? "") ?? 0) < (order.firstIndex(of: DockTile.url(of: $1)?.path ?? "") ?? 0)
        }
        for (slot, tile) in zip(slots, tiles) { others[slot] = tile }

        // Pass 2: apps a folder newly hides leave the Dock. After every restore,
        // so an app moving between folders ends up hidden, not back in the Dock.
        for folder in folders where hides(folder) {
            let alreadyHidden = applied(folder.id).map { hides($0) ? Set($0.apps.map(\.key)) : [] } ?? []
            // One icon for each app. When the Dock has two copies of it, the one the folder
            // holds leaves and the other stays: only one can be remembered, and brought back.
            var leaving: [Int] = []
            for app in folder.apps where !alreadyHidden.contains(app.key) {
                let copies = apps.indices.filter { DockTile.appKey(of: apps[$0]) == app.key }
                guard copies.count > 1 else { leaving += copies; continue }
                let path = Self.realPath(app.url)
                leaving.append(copies.first { DockTile.url(of: apps[$0]).map(Self.realPath) == path } ?? copies[0])
            }
            for i in leaving.sorted(by: >) {   // from the right, so the places to the left still count
                guard let key = DockTile.appKey(of: apps[i]) else { continue }
                newMeta[folder.name, default: FolderMeta()].removed.removeAll { $0.key == key }
                newMeta[folder.name, default: FolderMeta()].removed.append(RemovedTile(
                    key: key, index: i, tile: DockTile.encode(apps[i]),
                    after: i > 0 ? DockTile.identity(of: apps[i - 1]) : nil))
                apps.remove(at: i)
            }
        }
        // Keep the places of apps in the Dock or hidden in a folder; forget apps you took out yourself.
        let hidden = Set(newMeta.values.flatMap(\.removed).map(\.key))
        let present = Set(apps.compactMap(DockTile.stableIdentity(of:)))
        let newHome = HomeOrder.merge(apps.compactMap(DockTile.stableIdentity(of:)), into: home)
            .filter { present.contains($0) || hidden.contains($0) }
        return Plan(dock: DockState(apps: apps, others: others), meta: newMeta, home: newHome)
    }

    /// Where an app really is, so two ways of writing one path compare equal.
    private static func realPath(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

    var preview: (apps: [DockTile], others: [DockTile]) {
        let dock = plan().dock
        // Two folders can share a name while you type one; their tiles still need their own identities.
        var seen = Set<String>()
        func tile(_ raw: [String: Any], _ index: Int) -> DockTile {
            var tile = DockTile(raw: raw, index: index)
            if !seen.insert(tile.id).inserted { tile.id += "#\(index)" }
            return tile
        }
        return (dock.apps.enumerated().map { tile($1, $0) },
                dock.others.enumerated().map { tile($1, 1000 + $0) })
    }

    func folder(atPath path: String?) -> DockFolder? {
        folders.first { FolderDisk.url($0.name).path == path }
    }

    // MARK: Editing
    // Every edit goes through `record`, so it can be undone.

    @discardableResult
    func newFolder(apps urls: [URL] = [], name: String? = nil) -> UUID {
        var id = UUID()
        record("New Folder") { id = makeFolder(apps: urls, name: name) }
        return id
    }

    /// An app lives in one folder, as on iOS: adding it here takes it out of any other,
    /// keeping the name you gave it.
    @discardableResult
    func add(_ urls: [URL], to id: UUID) -> Bool {
        var added = false
        record("Add Apps") { added = insert(urls, to: id) }
        return added
    }

    /// Dropping one app on another makes a folder of both, named by kind as iOS does.
    @discardableResult
    func drop(_ urls: [URL], onApp target: URL) -> Bool {
        let dropped = Self.apps(urls).filter { $0.pathExtension == "app" && AppKey.of($0) != AppKey.of(target) }
        guard !dropped.isEmpty else { return false }
        record("New Folder") {
            makeFolder(apps: [target] + dropped, name: AppGroups.folderName(target) ?? dropped.compactMap(AppGroups.folderName).first)
        }
        return true
    }

    func remove(_ app: AppItem, from id: UUID) {
        record("Remove from Folder") {
            guard let i = index(of: id) else { return }
            folders[i].apps.removeAll { $0.key == app.key }
            leftOut.insert(app.key)
        }
    }

    /// Moves an app to another folder, keeping its name.
    func move(_ app: AppItem, to id: UUID) {
        record("Move to Folder") { _ = insert([app.url], to: id) }
    }

    /// Moves an app into a new folder of its own, named by its kind.
    @discardableResult
    func moveToNewFolder(_ app: AppItem) -> UUID {
        var id = UUID()
        record("New Folder") { id = makeFolder(apps: [app.url], name: AppGroups.folderName(app.url)) }
        return id
    }

    /// Takes apps out of whatever folder holds them: dragged out onto the Dock, they go back
    /// to it. Returns false when none of them was in a folder.
    @discardableResult
    func takeOut(_ urls: [URL]) -> Bool {
        let keys = Set(Self.apps(urls).map(AppKey.of))
        guard folders.contains(where: { $0.apps.contains { keys.contains($0.key) } }) else { return false }
        record("Remove from Folder") {
            for i in folders.indices { folders[i].apps.removeAll { keys.contains($0.key) } }
            leftOut.formUnion(keys)
        }
        return true
    }

    /// Apps worth offering when you add apps to a folder: ones of its kind that aren't in a
    /// folder yet, from your Dock first, then the ones you use most.
    func suggestedApps(for id: UUID) -> [URL] {
        guard let group = folderGroups()[id] else { return [] }
        let filed = Set(folders.flatMap(\.apps).map(\.key))
        var seen = Set<String>()
        let dock = base.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        let used = catalog.entries.sorted { ($0.uses, $0.lastUsed ?? .distantPast) > ($1.uses, $1.lastUsed ?? .distantPast) }.map(\.url)
        return (dock + used).filter { url in
            let key = AppKey.of(url)
            return !filed.contains(key) && AppGroups.group(of: url) == group && seen.insert(key).inserted
        }
    }

    /// Set to open Add Apps for the selected folder, from the menu or a folder's menu.
    var addingApps = false
    /// The main window is open. Add Apps, Delete Folder and Undo all live in it.
    var windowOpen = false

    /// The folder an app is in, if any.
    func folder(holding key: String) -> DockFolder? {
        folders.first { $0.apps.contains { $0.key == key } }
    }

    func rename(_ app: AppItem, to label: String, in id: UUID) {
        guard !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        record("Rename App") {
            guard let i = index(of: id),
                  let j = folders[i].apps.firstIndex(where: { $0.key == app.key }) else { return }
            folders[i].apps[j].label = FolderDisk.safe(label, fallback: AppInfo.name(app.url))
        }
    }

    func delete(_ id: UUID?) {
        record("Delete Folder") {
            folders.removeAll { $0.id == id }
            keepSelection()
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        record("Move Folder") { folders.move(fromOffsets: source, toOffset: destination) }
    }

    /// The folders the menu bar launcher shows: the ones applied, not the draft.
    var menuBarFolders: [DockFolder] { saved.filter(\.inMenuBar) }

    /// Every folder into the menu bar, or out of it.
    func showAllInMenuBar(_ on: Bool) { changeAll("Show in Menu Bar") { $0.inMenuBar = on } }

    /// The menu bar icon was dragged away: every folder leaves the menu bar right away. Only that
    /// is applied. With Apply changes automatically off, your other edits keep waiting for Apply.
    func takeAllOutOfMenuBar() {
        guard saved.contains(where: \.inMenuBar) else { return }
        guard !autoApply else {
            showAllInMenuBar(false)
            apply(quietly: true)
            return
        }
        let waiting = folders, selected = selection
        folders = saved.map { var folder = $0; folder.inMenuBar = false; return folder }
        apply(quietly: true)
        folders = waiting.map { var folder = $0; folder.inMenuBar = false; return folder }
        selection = folders.contains { $0.id == selected } ? selected : folders.first?.id
    }

    /// One look for every folder.
    func useLookForAll(_ look: TileLook) { changeAll("Change Look") { $0.look = look } }

    /// One edit to every folder. With nothing to change it touches nothing: SwiftUI asks for
    /// this on every menu bar update, and a write there would redraw it forever.
    private func changeAll(_ action: String, _ change: (inout DockFolder) -> Void) {
        var changed = folders
        for i in changed.indices { change(&changed[i]) }
        guard changed != folders else { return }
        record(action) { folders = changed }
    }

    func revert() {
        record("Revert") {
            folders = saved
            keepSelection()
        }
    }

    func binding(for id: UUID?) -> Binding<DockFolder>? {
        guard let id, let current = folders.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.folders.first { $0.id == id } ?? current },
            set: { value in
                guard let i = self.index(of: id) else { return }
                self.record(Self.action(from: self.folders[i], to: value)) { self.folders[i] = value }
            })
    }

    /// The Edit menu's name for a change made in the folder's settings.
    private static func action(from old: DockFolder, to new: DockFolder) -> String {
        if old.name != new.name { return "Rename Folder" }
        if old.look != new.look { return "Change Look" }
        if old.inDock != new.inDock { return "Show in Dock" }
        if old.inMenuBar != new.inMenuBar { return "Show in Menu Bar" }
        if old.hideApps != new.hideApps { return "Hide Apps" }
        return "Change Folder"
    }

    // MARK: Suggestions

    /// Apps not in a folder yet, grouped by kind (`AppGroups`). A group starts from the apps
    /// in your Dock, then fills up to one page (nine apps) with apps you've opened in the last
    /// month that aren't in the Dock, most used first. Two apps make a suggestion, or one
    /// when you already have a folder of that kind: by name ("Developer Tools", "Code"), or by
    /// what's in it, so a folder you named "Work" still gets your new mail app. A group with
    /// nothing from your Dock needs three apps you use. Hidden kinds, and apps you took out
    /// of a folder, aren't offered.
    var suggestions: [Suggestion] {
        let taken = Set(folders.flatMap(\.apps).map(\.key)).union(leftOut)
        let dockURLs = base.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        let dockKeys = Set(dockURLs.map(AppKey.of))

        var fromDock: [AppGroup: [URL]] = [:], firstSeen: [AppGroup: Int] = [:], seen = Set<String>()
        for (i, url) in dockURLs.enumerated() {
            let key = AppKey.of(url)
            guard !taken.contains(key), seen.insert(key).inserted, let group = AppGroups.group(of: url) else { continue }
            fromDock[group, default: []].append(url)
            if firstSeen[group] == nil { firstSeen[group] = i }
        }
        var used: [AppGroup: [URL]] = [:]
        for entry in catalog.recent() where !dockKeys.contains(entry.key) && !taken.contains(entry.key)
            && seen.insert(entry.key).inserted {
            used[entry.group, default: []].append(entry.url)
        }

        let homes = folderGroups()
        let offers: [(Suggestion, score: Int, order: Int)] = AppGroup.allCases.compactMap { group in
            guard !hiddenSuggestions.contains(group.name.lowercased()) else { return nil }
            let existing = folders.first { homes[$0.id] == group }
            let dock = fromDock[group] ?? []
            let room = max(0, 9 - (existing?.apps.count ?? 0) - dock.count)
            let extra = Array((used[group] ?? []).prefix(room))
            let offered = existing != nil ? dock.count + extra.count >= 1
                : dock.count + extra.count >= 2 && (!dock.isEmpty || extra.count >= 3)
            guard offered else { return nil }
            let suggestion = Suggestion(name: existing?.displayName ?? group.name, apps: dock + extra,
                                        into: existing?.id, group: group.name, inDock: dock.count)
            return (suggestion, dock.count * 3 + extra.count, firstSeen[group] ?? Int.max)
        }
        return offers.sorted { ($0.score, -$0.order) > ($1.score, -$1.order) }.map(\.0)
    }

    /// The kind of app each folder holds: the kind its name says, or failing that, the kind
    /// most of its apps are (more than half). A folder named for a kind isn't claimed by another.
    private func folderGroups() -> [UUID: AppGroup] {
        var homes: [UUID: AppGroup] = [:]
        for folder in folders {
            if let named = AppGroup.allCases.first(where: { $0.matches(folderName: folder.name) }) {
                homes[folder.id] = named
                continue
            }
            let kinds = folder.apps.compactMap { AppGroups.group(of: $0.url) }
            let counts = Dictionary(kinds.map { ($0, 1) }, uniquingKeysWith: +)
            if let (top, n) = counts.max(by: { $0.value < $1.value }), folder.apps.count >= 2, n * 2 > folder.apps.count {
                homes[folder.id] = top
            }
        }
        return homes
    }

    func accept(_ suggestion: Suggestion) {
        record(suggestion.into == nil ? "New Folder" : "Add Apps") { take(suggestion) }
    }

    /// The look a suggestion's tile shows: the folder it adds to, or the one new folders get.
    func look(for suggestion: Suggestion) -> TileLook {
        suggestion.into.flatMap { id in folders.first { $0.id == id }?.look } ?? Prefs.newFolderLook
    }

    /// The apps a suggestion's tile shows: the folder as it would be after you click it.
    func previewApps(for suggestion: Suggestion) -> [URL] {
        (suggestion.into.flatMap { id in folders.first { $0.id == id }?.appURLs } ?? []) + suggestion.apps
    }

    /// Hides a suggestion until you show hidden suggestions again (Edit > Undo brings it back too).
    func hide(_ suggestion: Suggestion) {
        record("Hide Suggestion") { hiddenSuggestions.insert(suggestion.group.lowercased()) }
    }

    var hasHiddenSuggestions: Bool { !hiddenSuggestions.isEmpty || !leftOut.isEmpty }

    /// Offers everything again: hidden suggestions, and apps you took out of folders.
    func showHiddenSuggestions() {
        record("Show Hidden Suggestions") {
            hiddenSuggestions = []
            leftOut = []
        }
    }

    /// Every suggestion at once.
    func tidyUp() {
        let all = suggestions
        record("Tidy Up Dock") { all.forEach(take) }
    }

    private func take(_ suggestion: Suggestion) {
        if let id = suggestion.into {
            insert(suggestion.apps, to: id)
            selection = id
        } else {
            makeFolder(apps: suggestion.apps, name: suggestion.name)
        }
    }

    // MARK: Onboarding

    /// Onboarding's picks: your saved folders plus these, in one look. Not undoable:
    /// the whole step is one choice, applied or dropped together.
    /// Each call takes back only what the last one added, so a folder you make yourself in
    /// the Dock below stays, and an app you've already put somewhere stays there.
    func draft(_ picks: [Suggestion], look: TileLook) {
        guard onboarding else { return }   // a pick that lands after Not Now isn't one
        for d in drafts {
            if d.made { folders.removeAll { $0.id == d.id } }
            else if let i = index(of: d.id) { folders[i].apps.removeAll { d.apps.contains($0.key) } }
        }
        drafts = []
        for pick in picks {
            let filed = Set(folders.flatMap(\.apps).map(\.key))
            let free = pick.apps.filter { !filed.contains(AppKey.of($0)) }
            guard !free.isEmpty else { continue }
            if let into = pick.into, index(of: into) != nil {
                insert(free, to: into)
                drafts.append((into, Set(free.map(AppKey.of)), false))
            } else {
                let id = makeFolder(apps: free, name: pick.name)
                folders[folders.count - 1].look = look
                drafts.append((id, Set(free.map(AppKey.of)), true))
            }
        }
        selection = drafts.first?.id ?? folders.first?.id
    }

    /// Apps in your Dock that aren't in a folder yet, in Dock order. Onboarding builds its
    /// folders from these alone, so what it shows is your own Dock, tidied.
    var looseDockApps: [URL] {
        let filed = Set(folders.flatMap(\.apps).map(\.key))
        var seen = Set<String>()
        return base.apps.compactMap(DockTile.url(of:)).filter {
            $0.pathExtension == "app" && !filed.contains(AppKey.of($0)) && seen.insert(AppKey.of($0)).inserted
        }
    }

    /// Icons on the apps side of your Dock now, Finder aside (spaces don't count).
    var dockIconCount: Int {
        base.apps.filter { !(($0["tile-type"] as? String) ?? "").contains("spacer") }.count
    }

    /// Icons on the apps side once these picks are applied: their apps leave, and each new
    /// folder adds one. A folder you made yourself in the Dock below counts the same way, and
    /// an app you've already put somewhere isn't counted twice.
    func dockIconCount(after picks: [Suggestion]) -> Int {
        let inDock = Set(base.apps.compactMap(DockTile.appKey(of:)))
        let drafted = Set(drafts.filter(\.made).map(\.id))
        let yours = folders.filter { !drafted.contains($0.id) }
        let made = yours.filter { $0.savedName == nil }
        // Where apps are before the welcome's own picks: `draft` leaves those apps where they are.
        let filed = Set(yours.flatMap(\.apps).map(\.key)).subtracting(drafts.filter { !$0.made }.flatMap(\.apps))
        var leaving = Set(made.flatMap(\.apps).map(\.key)), added = made.count
        for pick in picks {
            let free = pick.apps.map(AppKey.of).filter { !filed.contains($0) }
            guard !free.isEmpty else { continue }
            leaving.formUnion(free)
            if pick.into == nil { added += 1 }
        }
        return dockIconCount - leaving.intersection(inDock).count + added
    }

    /// One way to tidy your Dock: folders made only from apps already in it. Two apps make a
    /// folder, or one when it goes into a folder you already have of that kind.
    func tidy(_ way: Tidy) -> [Suggestion] {
        let loose = looseDockApps
        let homes = folderGroups()
        func existing(_ group: AppGroup) -> DockFolder? { folders.first { homes[$0.id] == group } }
        func offer(_ name: String, _ apps: [URL], into folder: DockFolder?, group: String) -> Suggestion? {
            guard apps.count >= (folder == nil ? 2 : 1) else { return nil }
            return Suggestion(name: folder?.displayName ?? name, apps: apps, into: folder?.id, group: group, inDock: apps.count)
        }
        func byKind(_ apps: [URL]) -> [Suggestion] {
            var kinds: [AppGroup: [URL]] = [:], order: [AppGroup] = []
            for url in apps {
                guard let group = AppGroups.group(of: url) else { continue }
                if kinds[group] == nil { order.append(group) }
                kinds[group, default: []].append(url)
            }
            return order.compactMap { offer($0.name, kinds[$0] ?? [], into: existing($0), group: $0.name) }
        }

        let picks: [Suggestion]
        switch way {
        case .byKind:
            picks = byKind(loose)
        case .favorites:
            // The apps you open most stay in the Dock (Spotlight's use count; your Dock's
            // order when there's none), and the rest go into folders by kind.
            // The scan of every app runs off the main thread, and a quick click on Get Started
            // beats it. Until it's back, the Dock's own apps are asked one by one (a few dozen
            // at most), so "most-used" never quietly means "first in your Dock".
            let known = Dictionary(catalog.entries.map { ($0.key, $0.uses) }, uniquingKeysWith: max)
            let scanned = catalog.scanned != .distantPast
            let uses = loose.map { app in
                known[AppKey.of(app)] ?? (scanned || AppGroups.group(of: app) == nil ? 0 : useCount(app))
            }
            let ranked = loose.indices.sorted { uses[$0] != uses[$1] ? uses[$0] > uses[$1] : $0 < $1 }
            let kept = Set(ranked.prefix(Tidy.favoriteCount).map { AppKey.of(loose[$0]) })
            picks = byKind(loose.filter { !kept.contains(AppKey.of($0)) })
        }
        // Biggest first; equal ones keep their order.
        return picks.enumerated().sorted { ($0.element.apps.count, -$0.offset) > ($1.element.apps.count, -$1.offset) }.map(\.element)
    }

    /// Not Now: leaves your Dock and your folders exactly as they were.
    func discardDrafts() {
        drafts = []
        folders = saved
        keepSelection()
        undoManager?.removeAllActions()
        lastEdit = nil
    }

    // MARK: Edits without undo (the building blocks above)

    @discardableResult
    private func makeFolder(apps urls: [URL], name: String?) -> UUID {
        let folder = DockFolder(id: UUID(), name: uniqueName(name ?? "New Folder"), look: Prefs.newFolderLook)
        folders.append(folder)
        insert(urls, to: folder.id)
        selection = folder.id
        return folder.id
    }

    @discardableResult
    private func insert(_ urls: [URL], to id: UUID) -> Bool {
        guard let i = index(of: id) else { return false }
        let labels = Dictionary(folders.flatMap(\.apps).map { ($0.key, $0.label) }, uniquingKeysWith: { a, _ in a })
        var seen = Set(folders[i].apps.map(\.key))
        let new = Self.apps(urls).filter { $0.pathExtension == "app" && seen.insert(AppKey.of($0)).inserted }
            .map { AppItem(url: $0, label: labels[AppKey.of($0)] ?? AppInfo.name($0)) }
        let keys = Set(new.map(\.key))
        leftOut.subtract(keys)   // you put it somewhere yourself
        for j in folders.indices where j != i { folders[j].apps.removeAll { keys.contains($0.key) } }
        folders[i].apps += new
        return !new.isEmpty
    }

    /// What was dragged in, as apps: an app dragged out of a Dock folder arrives as its opener.
    private static func apps(_ urls: [URL]) -> [URL] {
        urls.map { $0.pathExtension == "app" ? $0 : AppOpener.app(of: $0) ?? $0 }
    }

    // MARK: Undo

    /// Runs an edit so Edit > Undo can take it back. Quick repeats of the same edit,
    /// like typing a name or dragging a colour, undo as one.
    private func record(_ action: String, _ change: () -> Void) {
        let before = folders, selected = selection, skips = Skips(hidden: hiddenSuggestions, leftOut: leftOut)
        change()
        removeEmptied(since: before)
        guard folders != before || skips != Skips(hidden: hiddenSuggestions, leftOut: leftOut) else { return }
        scheduleApply()
        if let last = lastEdit, last.action == action, Date.now.timeIntervalSince(last.at) < 1 {
            lastEdit?.at = .now
            return
        }
        lastEdit = (action, .now)
        registerUndo(action, folders: before, selection: selected, skips: skips)
    }

    /// A folder whose last app just left (taken out, or moved to another folder) goes away,
    /// as on iOS. Its hidden apps come back to the Dock; Undo brings the folder back.
    /// A new folder that never had an app isn't touched: it's waiting for you to fill it.
    private func removeEmptied(since before: [DockFolder]) {
        let hadApps = Set(before.filter { !$0.apps.isEmpty }.map(\.id))
        guard folders.contains(where: { $0.apps.isEmpty && hadApps.contains($0.id) }) else { return }
        folders.removeAll { $0.apps.isEmpty && hadApps.contains($0.id) }
        keepSelection()
    }

    /// New folders you left without adding an app: they'd only be an empty folder in the
    /// Dock, so they go when you select something else. Not an edit, so not in Undo.
    func dropUnfilledFolders(keeping id: UUID?) {
        guard !onboarding, folders.contains(where: { $0.savedName == nil && $0.apps.isEmpty && $0.id != id }) else { return }
        folders.removeAll { $0.savedName == nil && $0.apps.isEmpty && $0.id != id }
        keepSelection()
        scheduleApply()   // other edits were waiting for it to be filled
    }

    /// What suggestions leave out; Undo puts it back with the folders.
    private struct Skips: Equatable { var hidden: Set<String>; var leftOut: Set<String> }

    // MARK: Applying by itself

    /// With Apply Automatically on, your Dock updates a moment after your last change.
    /// It waits while a new folder is still empty, so you never see an empty folder appear.
    func scheduleApply(after delay: Double = 1.2) {
        pendingApply?.cancel()
        let waiting = folders.contains { $0.savedName == nil && $0.apps.isEmpty }
            // Mid-name, Apply would rewrite what you're typing (a blank, a stray space, a name in use).
            || typingName && normalizedNames() != folders.map(\.name)
        guard autoApply, !onboarding, hasChanges, !waiting else {
            applySoon = false
            return
        }
        applySoon = true
        pendingApply = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.typingName == true ? 3 : delay))
            guard !Task.isCancelled, let self else { return }
            self.applySoon = false
            if self.hasChanges && !self.onboarding { self.apply(quietly: true) }
        }
    }

    private func registerUndo(_ action: String, folders old: [DockFolder], selection oldSelection: UUID?, skips oldSkips: Skips) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                let now = store.folders, nowSelection = store.selection
                let nowSkips = Skips(hidden: store.hiddenSuggestions, leftOut: store.leftOut)
                store.hiddenSuggestions = oldSkips.hidden
                store.leftOut = oldSkips.leftOut
                // The folders may have been written since: link them to what's on disk now.
                let back = old.map { folder in
                    var folder = folder
                    folder.savedName = store.applied(folder.id)?.savedName
                    return folder
                }
                withAnimation(.snappy) {
                    store.folders = back
                    store.selection = back.contains { $0.id == oldSelection } ? oldSelection : back.first?.id
                }
                store.lastEdit = nil
                store.registerUndo(action, folders: now, selection: nowSelection, skips: nowSkips)   // becomes Redo
                store.scheduleApply()
            }
        }
        undoManager.setActionName(action)
    }

    // MARK: Apply and restore

    /// Writes your folders and updates the Dock. `quietly` skips the celebration, for
    /// automatic updates; you asked for the others.
    func apply(quietly: Bool = false) {
        pendingApply?.cancel()
        applySoon = false
        guard hasChanges || !quietly else { return }
        // The last Apply's icons may still be going onto disk: this one starts after them.
        IconWriter.queue.sync {}
        errorMessage = nil   // a new try: what went wrong before no longer stands
        normalizeNames()
        // Build on the Dock as it is right now. The same read is the backup, if one is needed.
        let read = DockHelper.run("read")
        let now = DockPrefs.state(of: read)
        // A Dock that couldn't be read is never written: the plan would be made against nothing.
        // Nothing else is written either, and you're told, rather than folders made that the
        // Dock never shows.
        if reachesDock && now == nil {
            errorMessage = "Dock Buddy couldn’t read your Dock’s settings, so nothing changed. Try again."
            return
        }
        base = now ?? DockState()
        let plan = plan()
        let touchesDock = reachesDock && changesDock(plan)
        // Before anything is written, so Restore Previous Dock has the Dock as it was.
        // A change that leaves the Dock alone has nothing to restore, and saves none.
        let backup = touchesDock ? read.flatMap(DockPrefs.backup) : nil
        // No copy to go back to, no change.
        if touchesDock && backup == nil {
            errorMessage = "Dock Buddy couldn’t keep a copy of your Dock first, so nothing changed. Try again."
            return
        }
        applying = true
        defer { applying = false }
        do {
            // Icons are drawn for light or dark. After a switch, all of them are drawn again.
            let dark = Appearance.isDark, redrawAll = Prefs.iconsDark != dark
            // A new icon on a folder the Dock shows only appears once the Dock restarts,
            // even when nothing else about the Dock changed (a switch to dark, say).
            var redrawnInDock = false
            var made: [FolderDisk.Entry] = []
            // Drawn here (about 1 ms each); written to disk after, off the main thread.
            var icons: [(name: String, image: NSImage?)] = []
            for folder in folders {
                made += try FolderDisk.sync(folder)
                if redrawAll || iconChanged(folder) || !FolderDisk.hasIcon(folder.name) {
                    icons.append((folder.name, FolderIcon.image(apps: folder.appURLs, look: folder.look)))
                    if folder.inDock && !folder.asStack { redrawnInDock = true }
                }
            }
            Prefs.iconsDark = dark
            // What each folder hides is remembered before anything is hidden: an app that left
            // the Dock with no record of it couldn't be brought back.
            if reachesDock {
                try FolderDisk.writeMeta(plan.meta)
                FolderDisk.writeOrder(plan.home)
            } else {
                // Without the helper the plan was made against an empty Dock. Keep what's
                // remembered about the real one: the apps each folder hid, and their order.
                var kept = plan.meta
                for folder in folders {
                    if let before = folder.savedName.flatMap({ meta[$0] }) { kept[folder.name]?.removed = before.removed }
                }
                try FolderDisk.writeMeta(kept)
            }
            if touchesDock && !DockPrefs.write(plan.dock, over: read) {
                // The Dock is as it was, so what's remembered goes back to how it was too.
                try? FolderDisk.writeMeta(meta)
                FolderDisk.writeOrder(home)
                throw DockNotWritten()
            }
            // Only now that the Dock no longer shows them do deleted folders go to the Trash.
            var notTrashed: Error?
            for old in saved where index(of: old.id) == nil {
                guard let name = old.savedName else { continue }
                do { try FolderDisk.trash(name) } catch { notTrashed = notTrashed ?? error }
            }
            // Setting a folder's icon takes 50 to 80 ms, so the icons and the Dock restart that
            // shows them go on together, off the main thread: the window doesn't stop for them.
            // The Dock's settings are already written, so what's read next is the new Dock.
            let restart = touchesDock || redrawnInDock
            IconWriter.queue.async {
                for icon in icons { FolderDisk.setIcon(icon.image, name: icon.name) }
                if restart { DockPrefs.restartDock() }
            }
            load(keepingUndo: true)
            updateOpeners(made: made)
            if let notTrashed { errorMessage = notTrashed.localizedDescription }
            else if !quietly { moment = Moment(kind: touchesDock ? .applied : .updated) }
        } catch {
            if let backup { try? FileManager.default.removeItem(at: backup) }   // the Dock didn't change, so there's nothing to go back to
            errorMessage = error.localizedDescription
        }
    }

    /// Gives each app in your folders its icon: new shortcuts (`made`), outdated ones (swapped
    /// for shortcuts here: links, old openers, a moved app's), and every one after a switch between light and
    /// dark. Folders change on disk only; the Dock shows them as they are, with no restart.
    func updateOpeners(made: [FolderDisk.Entry] = []) {
        let dark = Appearance.isDark, redrawAll = Prefs.openersDark != dark
        var icons = made
        for folder in saved {
            guard let name = folder.savedName, FolderDisk.hasOutdated(name) else { continue }
            if let swapped = try? FolderDisk.sync(folder) { icons += swapped }
        }
        if redrawAll { icons = saved.compactMap(\.savedName).flatMap(FolderDisk.openers(in:)) }
        AppOpener.drawIcons(icons.map { ($0.url, $0.target) }, dark: dark)
        Prefs.openersDark = dark
    }

    /// Writing a folder's icon takes a quarter of a second, so it's only done when the icon
    /// would look different: a new folder, a new look, or other apps among the nine it shows.
    func iconChanged(_ folder: DockFolder) -> Bool {
        guard let before = applied(folder.id) else { return true }
        return before.look != folder.look || before.appURLs.prefix(9) != folder.appURLs.prefix(9)
    }

    /// False when an Apply only changes what the menu bar shows: the Dock isn't written or
    /// restarted for that. True when a tile moves, or a folder in the Dock looks different.
    func changesDock(_ plan: Plan) -> Bool {
        if plan.dock != base { return true }
        return folders.contains { folder in
            guard folder.inDock else { return false }
            guard var before = applied(folder.id) else { return true }
            before.inMenuBar = folder.inMenuBar
            return before != folder
        }
    }

    // MARK: The helper (Mac App Store edition)

    /// Asks you to install the helper. True once it's in place and your Dock is showing.
    @discardableResult
    func installHelper() -> Bool {
        switch DockHelper.install() {
        case .done:
            helperInstalled = true
            load()
            Feedback.applied.play()
        case .cancelled:
            break
        case .wrongPlace:
            errorMessage = "The helper only works in the folder the panel opens in. Install it there."
        case .failed:
            errorMessage = "The helper couldn’t be installed. Try again."
        }
        return helperInstalled
    }

    /// The helper is a file you can move to the Trash at any time, so look again whenever you come back.
    private func followHelper() {
        guard DockHelper.sandboxed, DockHelper.recheck() != helperInstalled else { return }
        helperInstalled = DockHelper.installed
        if !hasChanges { load() }
    }

    /// Puts the Dock back as it was before the last Apply. Each use steps one further back.
    func restorePrevious() {
        guard reachesDock, let latest = DockPrefs.allBackups().first else { return }
        // The copy is only used up once the Dock really is back as it was.
        guard let old = DockPrefs.saved(in: latest), let now = DockPrefs.read(),
              DockPrefs.write(Self.restored(old, over: now, folders: FolderDisk.scan(), meta: FolderDisk.readMeta())) else {
            errorMessage = "Dock Buddy couldn’t restore your Dock, so nothing changed. Try again."
            return
        }
        DockPrefs.restartDock()
        try? FileManager.default.removeItem(at: latest)
        load()
        let fixed = Self.remembered(meta, folders: saved, before: now, after: base)
        if fixed.keys.contains(where: { fixed[$0]?.removed != meta[$0]?.removed }) {
            try? FolderDisk.writeMeta(fixed)
            load()
        }
        moment = Moment(kind: .restored)
    }

    /// What each folder remembers, matched to the Dock that's back. An app it shows again is no
    /// longer hidden: the folder's switch says so, and turning it on hides the app again. An
    /// app that was in the Dock and now isn't is hidden by the folder that holds it, so deleting
    /// that folder still brings the app back. An app that was never in the Dock stays out of it.
    static func remembered(_ meta: [String: FolderMeta], folders: [DockFolder],
                           before: DockState, after: DockState) -> [String: FolderMeta] {
        let shown = Set(after.apps.compactMap(DockTile.appKey(of:)))
        var fixed = meta
        for folder in folders {
            guard let name = folder.savedName, var m = fixed[name] else { continue }
            let hidden = m.removed.count
            m.removed.removeAll { shown.contains($0.key) }
            if m.removed.isEmpty && hidden > 0 { m.hideApps = false }
            if folder.inDock || folder.inMenuBar {
                let wanted = Set(folder.apps.map(\.key)).subtracting(shown).subtracting(m.removed.map(\.key))
                for (i, tile) in before.apps.enumerated() {
                    guard let key = DockTile.appKey(of: tile), wanted.contains(key),
                          !m.removed.contains(where: { $0.key == key }) else { continue }
                    m.removed.append(RemovedTile(key: key, index: i, tile: DockTile.encode(tile),
                                                 after: i > 0 ? DockTile.identity(of: before.apps[i - 1]) : nil))
                    m.hideApps = true
                }
            }
            fixed[name] = m
        }
        return fixed
    }

    /// The Dock a backup goes back to: its apps and its folders, not the Dock's other settings
    /// (size, side, hiding), which you may have changed since for reasons of your own.
    /// Two things keep every app in reach. A Dock folder that's no longer on disk is left out,
    /// or it would come back as a question mark. And an app the Dock shows now stays, unless a
    /// folder you can still open is hiding it.
    static func restored(_ old: DockState, over now: DockState, folders: [(name: String, apps: [AppItem])],
                         meta: [String: FolderMeta], root: URL = FolderDisk.root) -> DockState {
        func path(_ name: String) -> String { root.appending(path: name, directoryHint: .isDirectory).path }
        var result = old
        let onDisk = Set(folders.map { path($0.name) })
        result.others.removeAll { tile in
            guard let folder = DockTile.url(of: tile)?.path, folder.hasPrefix(root.path + "/") else { return false }
            return !onDisk.contains(folder)
        }
        let inDock = Set(result.others.compactMap { DockTile.url(of: $0)?.path })
        var held = Set<String>()
        for folder in folders where meta[folder.name]?.hideApps != false
            && (inDock.contains(path(folder.name)) || meta[folder.name]?.inMenuBar != false) {
            held.formUnion(folder.apps.map(\.key))
        }
        var shown = Set(result.apps.compactMap(DockTile.appKey(of:)))
        for (i, tile) in now.apps.enumerated() {
            guard let key = DockTile.appKey(of: tile), !shown.contains(key), !held.contains(key) else { continue }
            // Right after the icon that's to its left now, when the old Dock has that one too.
            let left = now.apps[..<i].reversed().compactMap(DockTile.appKey(of:)).first { shown.contains($0) }
            let place = left.flatMap { left in result.apps.firstIndex { DockTile.appKey(of: $0) == left } }.map { $0 + 1 }
            result.apps.insert(tile, at: place ?? (i == 0 ? 0 : result.apps.count))
            shown.insert(key)
        }
        return result
    }

    // MARK: Names

    private func uniqueName(_ base: String) -> String {
        let taken = Set(folders.map { $0.name.lowercased() })
        return FolderDisk.numbered(base) { taken.contains($0.lowercased()) }
    }

    /// Safe, unique folder names before anything is written.
    func normalizeNames() {
        for (i, name) in normalizedNames().enumerated() where folders[i].name != name { folders[i].name = name }
    }

    /// The names Apply writes, in `folders` order: safe on disk and unique.
    func normalizedNames() -> [String] {
        let savedNames = Set(saved.compactMap { $0.savedName?.lowercased() })
        var names: [String] = []
        for folder in folders {
            names.append(FolderDisk.numbered(FolderDisk.safe(folder.name)) { candidate in
                let lower = candidate.lowercased()
                if names.contains(where: { $0.lowercased() == lower }) { return true }
                if lower == folder.savedName?.lowercased() { return false }
                return savedNames.contains(lower) || FolderDisk.exists(FolderDisk.url(candidate))
            })
        }
        return names
    }
}

/// The helper couldn't write the Dock's settings. Apply stops before the Dock restarts, and
/// your changes stay waiting, so Apply can try again.
struct DockNotWritten: LocalizedError {
    var errorDescription: String? { "Dock Buddy couldn’t write your Dock’s settings. Try again." }
}

struct Moment: Equatable {
    enum Kind { case applied, updated, restored }
    var kind: Kind
    var id = UUID()
}
