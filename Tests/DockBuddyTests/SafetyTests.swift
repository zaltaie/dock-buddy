import Foundation
import Testing
@testable import DockBuddy

/// What must never happen to a Dock: an icon lost, a question mark put in it, or an Apply
/// planned against a Dock that couldn't be read. Like the plan tests, these run over a made-up
/// Dock (`Store.sample()`) and check what Apply *would* write.
@MainActor
struct SafetyTests {
    private func appKeys(_ tiles: [[String: Any]]) -> [String] { tiles.compactMap(DockTile.appKey(of:)) }
    private func paths(_ tiles: [[String: Any]]) -> [String] { tiles.compactMap { DockTile.url(of: $0)?.path } }
    private func dockApps(_ store: Store) -> [URL] {
        store.base.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
    }

    /// Pretends Apply ran: the Dock now looks like the plan.
    private func simulateApply(_ store: Store) {
        store.normalizeNames()
        let plan = store.plan()
        store.base = plan.dock
        store.meta = plan.meta
        store.home = plan.home
        var applied = store.folders
        for i in applied.indices { applied[i].savedName = applied[i].name }
        store.saved = applied
        store.folders = applied
        store.gone = []
    }

    private func temporaryFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "DockBuddyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// An app bundle with nothing in it but its identifier.
    private func makeApp(_ name: String, identifier: String, in dir: URL) throws -> URL {
        let app = dir.appending(path: "\(name).app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleName": name, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        return app
    }

    /// Xcode and Xcode-beta share an identifier. A folder takes the copy it holds; the other
    /// stays in the Dock, and deleting the folder brings the first one back beside it.
    @Test func twoCopiesOfOneAppAreTwoIcons() throws {
        let dir = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let identifier = "test.dockbuddy.twin-\(UUID().uuidString)"
        let stable = try makeApp("Twin", identifier: identifier, in: dir)
        let beta = try makeApp("Twin-beta", identifier: identifier, in: dir)
        try #require(AppKey.of(stable) == AppKey.of(beta))
        let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
        let store = Store(dock: DockState(apps: [stable, beta, notes].map(DockTile.appTile), others: []))

        let id = store.newFolder(apps: [beta], name: "Safety Twins")
        let hidden = store.plan().dock.apps
        #expect(paths(hidden) == [stable.path, notes.path], "only the copy in the folder leaves")

        simulateApply(store)
        #expect(paths(store.plan().dock.apps) == [stable.path, notes.path], "and the other isn't taken later")
        store.delete(id)
        #expect(Set(paths(store.plan().dock.apps)) == [stable.path, beta.path, notes.path], "no icon lost")
    }

    @Test func anAppUninstalledWhileHiddenDoesNotComeBack() throws {
        let store = Store.sample()
        let apps = dockApps(store)
        let id = store.newFolder(apps: [apps[0], apps[1]], name: "Safety Gone")
        simulateApply(store)
        store.isInstalled = { $0.path != apps[0].path }
        store.delete(id)
        let back = appKeys(store.plan().dock.apps)
        #expect(!back.contains(AppKey.of(apps[0])), "no question mark in the Dock")
        #expect(back.contains(AppKey.of(apps[1])))
    }

    /// Deleting a folder in Finder is deleting it: its tile leaves the Dock and its apps come back.
    @Test func aFolderDeletedInFinderGivesItsAppsBack() throws {
        let store = Store.sample()
        let original = store.base
        let apps = dockApps(store)
        store.newFolder(apps: [apps[2], apps[7]], name: "Safety Finder")
        simulateApply(store)
        #expect(!store.hasChanges)

        // What a load finds afterwards: no folder on disk, its Dock tile and its memory still there.
        store.saved = []
        store.folders = []
        store.gone = ["Safety Finder"]
        #expect(store.hasChanges, "it waits for Apply")
        let plan = store.plan()
        #expect(appKeys(plan.dock.apps) == appKeys(original.apps), "same apps, same order")
        #expect(paths(plan.dock.others) == paths(original.others), "and no dead folder in the Dock")
        #expect(plan.meta.isEmpty)
    }

    @Test func aFolderNameNeverMakesAPackage() {
        #expect(FolderDisk.safe("Games.app") == "Games app")
        #expect(FolderDisk.safe("Old.bundle") == "Old bundle")
        #expect(FolderDisk.safe("Version 2.0") == "Version 2.0")
        #expect(FolderDisk.safe("Work") == "Work")
    }

    @Test func anUnreadableDockIsNotAnEmptyOne() throws {
        #expect(DockPrefs.state(of: nil) == nil)
        #expect(DockPrefs.state(of: Data()) == nil)
        #expect(DockPrefs.state(of: Data("not a plist".utf8)) == nil)
        let empty = try PropertyListSerialization.data(fromPropertyList: ["tilesize": 48], format: .xml, options: 0)
        #expect(DockPrefs.state(of: empty) == DockState())
    }

    @Test func aNewFolderNeverFilledIsNotAChange() {
        let store = Store.sample()
        store.newFolder(name: "Safety Empty")
        #expect(store.hasChanges)
        store.dropUnfilledFolders(keeping: nil)   // what quitting does first
        #expect(store.folders.isEmpty && !store.hasChanges)
        #expect(store.selection == nil)
    }

    /// An app dragged out of a Dock folder, or out of ~/Dock Folders in Finder, is its opener.
    @Test func aDraggedOpenerCountsAsItsApp() throws {
        let dir = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
        let opener = dir.appending(path: AppOpener.fileName("Notes"))
        try AppOpener.write(notes, to: opener)

        let store = Store.sample()
        let id = store.newFolder(apps: [URL(fileURLWithPath: "/System/Applications/Maps.app")], name: "Safety Drop")
        #expect(store.add([opener], to: id))
        #expect(store.folders.first?.apps.map(\.key).contains(AppKey.of(notes)) == true)
        #expect(store.takeOut([opener]))
        #expect(store.folders.first?.apps.map(\.key).contains(AppKey.of(notes)) == false)
    }

    /// Restore Previous Dock never leaves an app with nowhere to open it from.
    @Test func restoringKeepsEveryAppInReach() throws {
        let root = URL(fileURLWithPath: "/tmp/DockBuddyTests/Dock Folders", isDirectory: true)
        func app(_ name: String) -> URL { URL(fileURLWithPath: "/System/Applications/\(name).app") }
        func tiles(_ names: [String]) -> [[String: Any]] { names.map { DockTile.appTile(app($0)) } }
        func names(_ state: DockState) -> [String] {
            state.apps.compactMap(DockTile.url(of:)).map { $0.deletingPathExtension().lastPathComponent }
        }
        let work = DockTile.folderTile(root.appending(path: "Work", directoryHint: .isDirectory), label: "Work")
        let downloads = DockTile.folderTile(URL(fileURLWithPath: "/Users/Shared/Downloads", isDirectory: true), label: "Downloads")
        let hiding = DockState(apps: tiles(["Maps"]), others: [downloads, work])   // Work hides Notes and Mail
        let apps = [AppItem(url: app("Notes"), label: "Notes"), AppItem(url: app("Mail"), label: "Mail")]

        // The folder was deleted since: its tile would be a question mark, and its apps stay out.
        let deleted = Store.restored(hiding, over: DockState(apps: tiles(["Notes", "Maps", "Mail"]), others: [downloads]),
                                     folders: [], meta: [:], root: root)
        #expect(names(deleted) == ["Notes", "Maps", "Mail"])
        #expect(paths(deleted.others) == ["/Users/Shared/Downloads"])

        // The folder is still there: the old Dock comes back whole, its apps hidden in it again.
        let kept = Store.restored(hiding, over: DockState(apps: tiles(["Notes", "Maps", "Mail", "Music"]), others: [downloads]),
                                  folders: [("Work", apps)], meta: ["Work": FolderMeta()], root: root)
        #expect(names(kept) == ["Maps", "Music"], "an app added since stays too")
        #expect(kept.others.count == 2)

        // A folder that isn't hiding its apps doesn't take them out of the Dock.
        let showing = Store.restored(hiding, over: DockState(apps: tiles(["Notes", "Maps", "Mail"]), others: [downloads, work]),
                                     folders: [("Work", apps)], meta: ["Work": FolderMeta(hideApps: false)], root: root)
        #expect(names(showing) == ["Notes", "Maps", "Mail"])
    }

    /// After a restore, what a folder remembers matches the Dock that came back.
    @Test func aRestoredDockIsRememberedAsItIs() throws {
        func app(_ name: String) -> URL { URL(fileURLWithPath: "/System/Applications/\(name).app") }
        func dock(_ names: [String]) -> DockState { DockState(apps: names.map { DockTile.appTile(app($0)) }, others: []) }
        let apps = ["Notes", "Mail", "Chess"].map { AppItem(url: app($0), label: $0) }   // Chess was never in the Dock
        let work = DockFolder(id: UUID(), name: "Work", savedName: "Work", apps: apps)

        // The Dock that's back doesn't show two apps it showed a moment ago: the folder hides them now.
        let hiding = Store.remembered(["Work": FolderMeta(hideApps: false)], folders: [work],
                                      before: dock(["Notes", "Maps", "Mail"]), after: dock(["Maps"]))
        #expect(hiding["Work"]?.removed.map(\.key) == [AppKey.of(app("Notes")), AppKey.of(app("Mail"))])
        #expect(hiding["Work"]?.hideApps == true)

        // The Dock that's back shows them again: nothing is hidden any more.
        let showing = Store.remembered(hiding, folders: [work], before: dock(["Maps"]), after: dock(["Notes", "Maps", "Mail"]))
        #expect(showing["Work"]?.removed.isEmpty == true)
        #expect(showing["Work"]?.hideApps == false)
    }

    /// The welcome drafts its picks a moment after a click. One that lands after Not Now is dropped.
    @Test func aPickAfterTheWelcomeEndsIsIgnored() throws {
        let store = Store.sample()
        store.onboarding = true
        let picks = store.tidy(.byKind)
        try #require(!picks.isEmpty)
        store.discardDrafts()
        store.onboarding = false
        store.draft(picks, look: .glass)
        #expect(store.folders.isEmpty && !store.hasChanges)
    }
}
