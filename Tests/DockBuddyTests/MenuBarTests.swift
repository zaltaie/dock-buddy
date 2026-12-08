import AppKit
import Testing
@testable import DockBuddy

/// The menu bar launcher. Like the plan tests, these run over a made-up Dock
/// (`Store.sample()`) and check what Apply *would* write.
@MainActor
struct MenuBarTests {
    private func appKeys(_ tiles: [[String: Any]]) -> [String] { tiles.compactMap(DockTile.appKey(of:)) }
    private func paths(_ tiles: [[String: Any]]) -> [String] { tiles.compactMap { DockTile.url(of: $0)?.path } }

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
    }

    private func dockApps(_ store: Store, atLeast count: Int) throws -> [URL] {
        let taken = Set(store.folders.flatMap(\.apps).map(\.key))
        let apps = store.base.apps.compactMap(DockTile.url(of:))
            .filter { $0.pathExtension == "app" && !taken.contains(AppKey.of($0)) }
        try #require(apps.count >= count)
        return apps
    }

    @Test func aMenuBarOnlyFolderKeepsItsAppsOutOfTheDock() throws {
        let store = Store.sample()
        let original = store.base
        let apps = try dockApps(store, atLeast: 2)
        let id = store.newFolder(apps: [apps[0], apps[1]], name: "Menu Test")
        let i = try #require(store.folders.firstIndex { $0.id == id })
        store.folders[i].inDock = false   // menu bar only

        let plan = store.plan()
        #expect(!paths(plan.dock.others).contains(FolderDisk.url("Menu Test").path), "no tile in the Dock")
        #expect(!appKeys(plan.dock.apps).contains(AppKey.of(apps[0])))
        #expect(plan.meta["Menu Test"]?.removed.count == 2)
        #expect(plan.meta["Menu Test"]?.inMenuBar == true)

        // Out of the menu bar too: nowhere to open it from, so its apps come back.
        simulateApply(store)
        store.folders[i].inMenuBar = false
        #expect(appKeys(store.plan().dock.apps) == appKeys(original.apps))
        #expect(paths(store.plan().dock.others) == paths(original.others))
    }

    @Test func menuBarChangesLeaveTheDockAlone() throws {
        let store = Store.sample()
        let apps = try dockApps(store, atLeast: 1)
        let id = store.newFolder(apps: [apps[0]], name: "Menu Test")
        #expect(store.changesDock(store.plan()), "a new folder in the Dock changes it")
        simulateApply(store)
        #expect(!store.changesDock(store.plan()), "nothing to do")

        let i = try #require(store.folders.firstIndex { $0.id == id })
        store.folders[i].inMenuBar = false
        #expect(store.hasChanges)
        #expect(!store.changesDock(store.plan()), "the folder is still in the Dock: no restart for this")

        store.folders[i].look = LookPreset.all[4].look
        #expect(store.changesDock(store.plan()), "its icon in the Dock changed")
    }

    @Test func everyFolderInOrOutOfTheMenuBarAtOnce() throws {
        let store = Store.sample()
        store.newFolder(name: "Menu A")
        store.newFolder(name: "Menu B")
        store.showAllInMenuBar(false)
        #expect(store.folders.allSatisfy { !$0.inMenuBar })
        store.showAllInMenuBar(true)
        #expect(store.folders.allSatisfy { $0.inMenuBar })
        // The launcher shows what's applied, not the draft.
        #expect(!store.menuBarFolders.contains { $0.name == "Menu A" })
    }

    @Test func foldersFromBeforeTheMenuBarStillRead() throws {
        let old = #"{"look":{"kind":"glass","dots":[],"grain":0},"style":"frosted","hideApps":true,"removed":[]}"#
        let meta = try JSONDecoder().decode(FolderMeta.self, from: Data(old.utf8))
        #expect(meta.inMenuBar == nil)   // unknown, so loading can tell it's an older folder

        var now = meta
        now.inMenuBar = false
        let back = try JSONDecoder().decode(FolderMeta.self, from: JSONEncoder().encode(now))
        #expect(back.inMenuBar == false)
    }

    /// A build of 2026-12-06 saved a symbol with the look. Tiles show their apps again, as
    /// iOS folders do, and a folder saved with one still reads.
    @Test func aFolderSavedWithASymbolStillReads() throws {
        let old = #"{"look":{"kind":"color","dots":[{"hue":0.6,"vivid":0.8}],"grain":0.35,"glyph":"star.fill"},"style":"frosted","hideApps":true,"removed":[],"inMenuBar":true}"#
        let meta = try JSONDecoder().decode(FolderMeta.self, from: Data(old.utf8))
        #expect(meta.look == TileLook(kind: .color, dots: [.init(hue: 0.6, vivid: 0.8)], grain: 0.35))
        #expect(meta.inMenuBar == true)
    }

    @Test func oneLookForEveryFolder() throws {
        let store = Store.sample()
        store.newFolder(name: "Menu A")
        store.newFolder(name: "Menu B")
        store.useLookForAll(LookPreset.all[5].look)
        #expect(store.folders.allSatisfy { $0.look == LookPreset.all[5].look })
        #expect(LookPreset.named(store.folders[0].look) == LookPreset.all[5].name)
    }

    /// An open folder is a sheet of its own look, so its names take the colour that shows on it.
    @Test func namesOnAnOpenFolderShowOnItsLook() {
        #expect(TileLook(kind: .paper).textScheme(.dark) == .light, "paper is pale in dark mode too")
        #expect(TileLook(kind: .graphite).textScheme(.light) == .dark)
        #expect(TileLook.glass.textScheme(.dark) == .dark)
        let pale = TileLook(kind: .color, dots: [.init(hue: 0.16, vivid: 0.3)])
        let deep = TileLook(kind: .color, dots: [.init(hue: 0.7, vivid: 1)])
        #expect(pale.textScheme(.dark) == .light, "pale yellow takes dark names")
        #expect(deep.textScheme(.light) == .dark, "deep violet takes light names")
        for preset in LookPreset.all where preset.look.kind == .color {
            // Every colour preset is light enough for dark names at its deepest corner.
            #expect(preset.look.textScheme(.dark) == .light, "\(preset.name)")
            #expect((preset.look.dots.map(\.luminance).min() ?? 0) > 0.15, "\(preset.name)")
        }
    }

    @Test func anOpenFolderIsThreeAcrossAtEverySize() {
        #expect(Launcher.perPage == 9)
        for size in LauncherSize.allCases {
            #expect(size.cell >= size.icon + 24, "room for a name under the icon")
            #expect(size.width == 3 * size.cell + 56)
        }
    }

    @Test func launcherSearchPutsNamesThatStartWithItFirst() {
        func app(_ name: String) -> AppItem { AppItem(url: URL(fileURLWithPath: "/Applications/\(name).app"), label: name) }
        let folders = [
            DockFolder(id: UUID(), name: "Work", apps: [app("Reminders"), app("Mail"), app("Notes")]),
            DockFolder(id: UUID(), name: "Play", apps: [app("Music")]),
        ]
        #expect(Launcher.matches("m", in: folders).map(\.app.label) == ["Mail", "Music", "Reminders"])
        #expect(Launcher.matches("NOT", in: folders).map(\.app.label) == ["Notes"])
        #expect(Launcher.matches("  ", in: folders).isEmpty)
        #expect(Launcher.matches("xyz", in: folders).isEmpty)
        #expect(Launcher.matches("mu", in: folders).first?.folder == "Play")
    }

    // MARK: Speed

    /// A folder's icon is only written again when it would look different.
    @Test func aFolderIconIsOnlyRedrawnWhenItChanges() throws {
        func app(_ name: String) -> URL { URL(fileURLWithPath: "/System/Applications/\(name).app") }
        let store = Store.sample()
        let id = store.newFolder(apps: ["Notes", "Mail", "Maps", "Music", "Photos", "Books", "Calendar", "Contacts", "FaceTime"].map(app), name: "Menu Test")
        let i = try #require(store.folders.firstIndex { $0.id == id })
        #expect(store.iconChanged(store.folders[i]), "a new folder has no icon yet")
        simulateApply(store)
        #expect(!store.iconChanged(store.folders[i]))

        store.folders[i].name = "Renamed"
        store.folders[i].inMenuBar = false
        #expect(!store.iconChanged(store.folders[i]), "a name or a place isn't in the picture")
        store.add([app("Reminders")], to: id)   // sorts tenth: the tile shows the first nine
        #expect(!store.iconChanged(store.folders[i]))
        store.add([app("Freeform")], to: id)    // sorts among the nine
        #expect(store.iconChanged(store.folders[i]))
        simulateApply(store)
        store.folders[i].look = LookPreset.all[4].look
        #expect(store.iconChanged(store.folders[i]))
    }

    /// Icons are drawn off the main thread: a view gets an empty image, then the real one.
    @Test func anIconArrivesAfterItIsAskedFor() async throws {
        let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
        let first = IconCache.shared.icon(notes, pixels: 40)
        #expect(first.size.width < 40, "nothing drawn on the main thread")
        var image = first
        for _ in 0..<200 where image.size.width < 40 {
            try await Task.sleep(for: .milliseconds(10))
            image = IconCache.shared.icon(notes, pixels: 40)
        }
        #expect(image.size == NSSize(width: 40, height: 40))
        #expect(IconCache.shared.iconNow(notes, pixels: 40) === image, "drawn once, then kept")
    }

    /// A folder's icon on disk is drawn with its apps in it, never with icons still on their way.
    @Test func aFolderIconHasItsAppsInIt() throws {
        let empty = try #require(FolderIcon.image(apps: [], look: .glass)?.tiffRepresentation)
        let one = try #require(FolderIcon.image(apps: [URL(fileURLWithPath: "/System/Applications/Stocks.app")], look: .glass)?.tiffRepresentation)
        #expect(one != empty)
    }

    @Test func dockStatesCompareByWhatIsInThem() {
        let store = Store.sample()
        #expect(store.plan().dock == store.base)
        store.newFolder(name: "Menu Test")
        #expect(store.plan().dock != store.base)
    }

    // The sidebar follows the Dock's order and the disk follows the alphabet. Reading that as
    // a change reloaded the app every two seconds and threw away Undo.
    @Test func foldersInAnotherOrderAreNotAChange() {
        let notes = AppItem(url: URL(fileURLWithPath: "/System/Applications/Notes.app"), label: "Notes")
        let maps = AppItem(url: URL(fileURLWithPath: "/System/Applications/Maps.app"), label: "Maps")
        let work = DockFolder(id: UUID(), name: "Work", savedName: "Work", apps: [notes])
        let play = DockFolder(id: UUID(), name: "Play", savedName: "Play", apps: [maps])
        #expect(Store.matches([("Play", [maps]), ("Work", [notes])], [work, play]))
        #expect(!Store.matches([("Play", [maps, notes]), ("Work", [notes])], [work, play]))
        #expect(!Store.matches([("Play", [maps])], [work, play]))
    }

    // After every restart the Dock gives each tile a new GUID and adds bookmarks and dates.
    // Reading that as a change reloaded the app and threw away Undo two seconds after Apply,
    // and redrew every icon in the preview.
    @Test func aRestartedDockIsTheSameDock() {
        let store = Store.sample()
        let before = store.base
        var after = before
        after.apps = before.apps.enumerated().map { i, tile in
            var tile = tile
            tile["GUID"] = 900_000 + i
            var data = tile["tile-data"] as? [String: Any] ?? [:]
            data["book"] = Data([1, 2, 3])
            data["file-mod-date"] = 1234 + i
            tile["tile-data"] = data
            return tile
        }
        #expect(after != before)
        #expect(after.layout == before.layout)
        #expect(after.apps.enumerated().map { DockTile(raw: $1, index: $0).id }
                == before.apps.enumerated().map { DockTile(raw: $1, index: $0).id })

        var moved = before
        moved.apps.swapAt(0, 1)
        #expect(moved.layout != before.layout)
        var renamed = before
        renamed.others = [DockTile.folderTile(URL(fileURLWithPath: "/tmp/Other"), label: "Other")]
        #expect(renamed.layout != before.layout)
    }

    // Closing the window halfway through the welcome leaves nothing to apply later.
    @Test func aWelcomeClosedHalfwayLeavesNoPicks() throws {
        let store = Store.sample()
        store.onboarding = true
        let offered = store.suggestions.filter { $0.into == nil }
        try #require(!offered.isEmpty)
        store.draft(offered, look: .glass)
        #expect(store.hasChanges)
        store.onboarding = false   // the window closed
        #expect(!store.hasChanges)
        #expect(store.folders == store.saved)
    }

    // The Mac App Store edition's helper runs outside the sandbox, so it stays three fixed
    // commands with nothing passed in from the app but the settings themselves.
    @Test func theHelperOnlyDoesThreeThings() {
        let commands = DockHelper.script.split(separator: "\n").filter { $0.contains("exec ") }
        #expect(commands.map { $0.split(separator: ")")[0].trimmingCharacters(in: .whitespaces) } == ["read", "write", "restart"])
        #expect(commands.allSatisfy { $0.contains("/usr/bin/defaults ") || $0.contains("/usr/bin/killall Dock") })
        #expect(!DockHelper.script.contains("$2") && !DockHelper.script.contains("eval"))
        // Restart may delete one file first: the Dock's icon cache, which otherwise keeps old looks.
        let deletes = DockHelper.script.split(separator: "\n").filter { $0.contains("rm ") }
        #expect(deletes.allSatisfy { $0.contains("/bin/rm -f \"$(/usr/bin/getconf DARWIN_USER_CACHE_DIR)com.apple.dock.iconcache\"; exec") })
        #expect(!DockHelper.sandboxed && DockHelper.installed)   // outside the sandbox the app runs it itself
    }

    /// The 2-second check reads the Dock only when a file date moved, so the dates must follow
    /// every change: the Dock rewriting its settings, and an app added to a folder. Made-up files.
    @Test func theCheckSeesEveryChange() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appending(path: "dockbuddy-changes-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let dock = base.appending(path: "com.apple.dock.plist"), root = base.appending(path: "Dock Folders")
        let folder = root.appending(path: "Work")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: dock)
        func touch(_ url: URL, _ seconds: Double) throws {   // a clear step, whatever the disk's clock grain
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000 + seconds)], ofItemAtPath: url.path)
        }
        try touch(dock, 0); try touch(root, 0); try touch(folder, 0)

        let first = try #require(DockPrefs.changes(dock: dock, folders: root))
        #expect(DockPrefs.changes(dock: dock, folders: root) == first, "nothing changed, so nothing is read")
        try touch(dock, 10)
        let afterDock = DockPrefs.changes(dock: dock, folders: root)
        #expect(afterDock != first)
        try Data().write(to: folder.appending(path: "Notes"))   // an app added to a folder
        #expect(DockPrefs.changes(dock: dock, folders: root) != afterDock)
        #expect(DockPrefs.changes(dock: nil, folders: root) == nil, "in the sandbox every check reads")
    }
}
