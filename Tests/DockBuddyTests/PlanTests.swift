import AppKit
import Testing
@testable import DockBuddy

extension Store {
    /// A store over a made-up Dock: twelve apps every Mac has, a spacer among them, and the
    /// Downloads folder. The tests never read your own Dock or ~/Dock Folders, so they pass
    /// on any Mac and keep passing after you tidy yours.
    @MainActor static func sample() -> Store {
        let names = ["Notes", "Messages", "Calendar", "Maps", "FaceTime", "Reminders",
                     "Music", "Mail", "Photos", "Books", "Contacts", "Freeform"]
        var apps = names.map { DockTile.appTile(URL(fileURLWithPath: "/System/Applications/\($0).app")) }
        apps.insert(["tile-type": "spacer-tile", "tile-data": [String: Any](), "GUID": 4242], at: 6)
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads", directoryHint: .isDirectory)
        return Store(dock: DockState(apps: apps, others: [DockTile.folderTile(downloads, label: "Downloads")]))
    }
}

/// These check what Apply *would* write to a made-up Dock (`Store.sample()`).
/// Nothing here reads or writes your real Dock.
@MainActor
struct PlanTests {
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

    @Test func noEditsMeansNoChange() {
        let store = Store.sample()
        let plan = store.plan()
        #expect((plan.dock.apps as NSArray).isEqual(to: store.base.apps))
        #expect((plan.dock.others as NSArray).isEqual(to: store.base.others))
    }

    @Test func newFolderHidesItsAppsAndDeletingPutsThemBack() throws {
        let store = Store.sample()
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 4)
        let picks = [inDock[1], inDock[inDock.count - 2]]   // two apps far apart

        let id = store.newFolder(apps: picks, name: "Plan Test")
        let plan = store.plan()
        #expect(plan.dock.apps.count == original.apps.count - 2)
        #expect(!appKeys(plan.dock.apps).contains(AppKey.of(picks[0])))
        #expect(paths(plan.dock.others).last == FolderDisk.url("Plan Test").path)   // new folders go last

        simulateApply(store)
        store.delete(id)
        let back = store.plan()
        #expect(appKeys(back.dock.apps) == appKeys(original.apps))   // same apps, same order
        #expect(paths(back.dock.others) == paths(original.others))
    }

    @Test func turningHideOffRestoresApps() throws {
        let store = Store.sample()
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 3)
        let id = store.newFolder(apps: [inDock[2]], name: "Plan Test")
        simulateApply(store)
        let i = try #require(store.folders.firstIndex { $0.id == id })
        store.folders[i].hideApps = false
        #expect(appKeys(store.plan().dock.apps) == appKeys(original.apps))
    }

    @Test func removingAnAppFromAFolderPutsItBack() throws {
        let store = Store.sample()
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 3)
        let id = store.newFolder(apps: [inDock[0], inDock[2]], name: "Plan Test")
        simulateApply(store)
        let i = try #require(store.folders.firstIndex { $0.id == id })
        store.remove(store.folders[i].apps[0], from: id)
        let keys = appKeys(store.plan().dock.apps)
        #expect(keys.first == AppKey.of(inDock[0]))
        #expect(!keys.contains(AppKey.of(inDock[2])))
    }

    @Test func movingAnAppBetweenFoldersKeepsItHidden() throws {
        let store = Store.sample()
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 4)
        let a = store.newFolder(apps: [inDock[1]], name: "Plan A")
        let b = store.newFolder(apps: [inDock[3]], name: "Plan B")
        simulateApply(store)

        store.add([inDock[1]], to: b)   // an app lives in one folder
        #expect(!store.folders.contains { $0.id == a }, "a folder goes with its last app")
        #expect(!appKeys(store.plan().dock.apps).contains(AppKey.of(inDock[1])))

        simulateApply(store)
        store.delete(a)
        store.delete(b)
        #expect(appKeys(store.plan().dock.apps) == appKeys(original.apps))
    }

    @Test func neighboursComeBackInOrder() throws {
        let store = Store.sample()
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 4)
        let id = store.newFolder(apps: [inDock[1], inDock[2], inDock[3]], name: "Plan Test")
        simulateApply(store)
        store.delete(id)
        #expect(appKeys(store.plan().dock.apps) == appKeys(original.apps))
    }

    @Test func anAppYouPutBackInTheDockStaysPut() throws {
        let store = Store.sample()
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 2)
        store.newFolder(apps: [inDock[1]], name: "Plan Test")
        simulateApply(store)
        store.base = DockState(apps: original.apps, others: store.base.others)   // dragged back by hand
        #expect(appKeys(store.plan().dock.apps) == appKeys(original.apps))
    }

    @Test func renamingKeepsThePlaceInTheDock() throws {
        let store = Store.sample()
        store.newFolder(name: "Plan A")
        store.newFolder(name: "Plan B")
        simulateApply(store)
        let folder = try #require(store.folders.first { $0.inDock })
        let before = try #require(paths(store.base.others).firstIndex(of: FolderDisk.url(folder.name).path))
        let i = try #require(store.folders.firstIndex { $0.id == folder.id })
        store.folders[i].name = "Renamed Test"
        let after = paths(store.plan().dock.others)
        #expect(after.firstIndex(of: FolderDisk.url("Renamed Test").path) == before)
        #expect(!after.contains(FolderDisk.url(folder.name).path))
    }

    @Test func droppingAnAppOnAnotherMakesAFolder() {
        let store = Store.sample()
        let count = store.folders.count
        let made = store.drop([URL(fileURLWithPath: "/System/Applications/Notes.app")],
                              onApp: URL(fileURLWithPath: "/System/Applications/Reminders.app"))
        #expect(made)
        #expect(store.folders.count == count + 1)
        #expect(store.folders.last?.apps.count == 2)
        #expect(store.drop([URL(fileURLWithPath: "/System/Applications/Notes.app")],
                           onApp: URL(fileURLWithPath: "/System/Applications/Notes.app")) == false)
    }

    /// Writes only in a temporary folder, never in ~/Dock Folders.
    @Test func syncAddsRenamesAndRemovesOpeners() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "DockBuddyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let name = "Sync Test"
        let dir = base.appending(path: name, directoryHint: .isDirectory)
        let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
        let maps = URL(fileURLWithPath: "/System/Applications/Maps.app")
        var folder = DockFolder(id: UUID(), name: name, apps: [
            AppItem(url: notes, label: "Notes"), AppItem(url: maps, label: "Maps")])

        let made = try FolderDisk.sync(folder, in: base)
        #expect(Set(made.map(\.label)) == ["Notes", "Maps"])
        #expect(Set(FolderDisk.entries(in: dir).map(\.label)) == ["Notes", "Maps"])
        #expect(FolderDisk.entries(in: dir).allSatisfy { $0.kind == .opener })

        folder.savedName = name
        folder.apps[0].label = "Jot"
        folder.apps.remove(at: 1)
        try FolderDisk.sync(folder, in: base)
        let entries = FolderDisk.entries(in: dir)
        #expect(entries.map(\.label) == ["Jot"])
        #expect(entries.first.map { AppKey.of($0.target) } == AppKey.of(notes))
        #expect(FileManager.default.fileExists(atPath: notes.path))   // the real app is untouched

        folder.name = "sync test"   // only the case changes
        try FolderDisk.sync(folder, in: base)
        #expect(try FileManager.default.contentsOfDirectory(atPath: base.path) == ["sync test"])
    }

    /// A folder's apps are shortcuts macOS opens itself, without Dock Buddy, and not links:
    /// macOS draws an arrow on every link in a Dock folder.
    @Test func shortcutsOpenTheirAppsWithoutDockBuddy() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "DockBuddyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
        let file = dir.appending(path: AppOpener.fileName("Notes"))
        try AppOpener.write(notes, to: file)
        #expect(FileManager.default.displayName(atPath: file.path) == "Notes")   // the extension is hidden
        #expect(AppOpener.app(of: file) == notes)
        // What macOS opens when it's clicked: the app itself.
        #expect(NSWorkspace.shared.urlForApplication(toOpen: file)?.standardizedFileURL.path == notes.path)
        let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isAliasFileKey])
        #expect(values.isSymbolicLink == false && values.isAliasFile == false)

        let dotted = dir.appending(path: AppOpener.fileName("Notes 2.0"))
        try AppOpener.write(notes, to: dotted)
        #expect(FolderDisk.entries(in: dir).map(\.label).sorted() == ["Notes", "Notes 2.0"])
        #expect(FolderDisk.entries(in: dir).allSatisfy { $0.kind == .opener })

        // Any other file isn't a shortcut, and a shortcut only ever stands for an app.
        let other = dir.appending(path: "Other")
        try Data(#"{"app":"/System/Applications/Notes.app"}"#.utf8).write(to: other)
        #expect(AppOpener.app(of: other) == nil)
        let notAnApp = dir.appending(path: "Etc.fileloc")
        try Data(#"<?xml version="1.0"?><plist version="1.0"><dict><key>URL</key><string>file:///etc/</string></dict></plist>"#.utf8).write(to: notAnApp)
        #expect(AppOpener.app(of: notAnApp) == nil)
    }

    /// Dock Buddy 1.2's openers opened through Dock Buddy. A sync swaps them for shortcuts.
    @Test func syncSwapsOldOpenersForShortcuts() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "DockBuddyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let name = "Old Openers"
        let dir = base.appending(path: name, directoryHint: .isDirectory)
        let maps = URL(fileURLWithPath: "/System/Applications/Maps.app")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = dir.appending(path: "Maps")
        try Data(#"{"app":"/System/Applications/Maps.app","id":"com.apple.Maps"}"#.utf8).write(to: old)
        try FileManager.default.setAttributes([.hfsTypeCode: NSNumber(value: AppOpener.oldTypeCode)], ofItemAtPath: old.path)
        #expect(AppOpener.isOld(old))
        #expect(FolderDisk.entries(in: dir).map(\.kind) == [.outdated])

        let folder = DockFolder(id: UUID(), name: name, savedName: name, apps: [AppItem(url: maps, label: "Maps")])
        let made = try FolderDisk.sync(folder, in: base)
        #expect(made.map(\.label) == ["Maps"])
        #expect(FolderDisk.entries(in: dir).map(\.kind) == [.opener])
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(try FolderDisk.sync(folder, in: base).isEmpty, "nothing left to swap")
    }

    /// Folders written before shortcuts hold links. A sync swaps them, and never touches the app.
    @Test func syncSwapsLinksForOpeners() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "DockBuddyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let name = "Old Folder"
        let dir = base.appending(path: name, directoryHint: .isDirectory)
        let maps = URL(fileURLWithPath: "/System/Applications/Maps.app")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: dir.appending(path: "Maps"), withDestinationURL: maps)
        #expect(FolderDisk.entries(in: dir).map(\.kind) == [.outdated])

        let folder = DockFolder(id: UUID(), name: name, savedName: name, apps: [AppItem(url: maps, label: "Maps")])
        let made = try FolderDisk.sync(folder, in: base)
        #expect(made.map(\.label) == ["Maps"])
        let entries = FolderDisk.entries(in: dir)
        #expect(entries.map(\.kind) == [.opener])
        #expect(entries.first.map { AppKey.of($0.target) } == AppKey.of(maps))
        #expect(FileManager.default.fileExists(atPath: maps.path))
        #expect(try FolderDisk.sync(folder, in: base).isEmpty, "nothing left to swap")
    }

    @Test func iconRendersAt512() throws {
        let image = try #require(FolderIcon.image(apps: [URL(fileURLWithPath: "/System/Applications/Notes.app")], look: .glass))
        #expect(image.size == NSSize(width: 512, height: 512), "the size setIcon writes")
    }

    @Test func reorderingFoldersReordersTheirTilesOnly() throws {
        let store = Store.sample()
        let inDock = store.base.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 2)
        store.newFolder(apps: [inDock[0]], name: "Plan A")
        store.newFolder(apps: [inDock[1]], name: "Plan B")
        simulateApply(store)
        let before = paths(store.base.others)
        let a = try #require(store.folders.firstIndex { $0.name == "Plan A" })
        let b = try #require(store.folders.firstIndex { $0.name == "Plan B" })
        store.move(from: IndexSet(integer: b), to: a)   // B before A

        let after = paths(store.plan().dock.others)
        let pathA = FolderDisk.url("Plan A").path, pathB = FolderDisk.url("Plan B").path
        #expect(try #require(after.firstIndex(of: pathB)) < (try #require(after.firstIndex(of: pathA))))
        #expect(Set(after) == Set(before))
        // Tiles that aren't these two folders keep their places.
        for (i, path) in before.enumerated() where path != pathA && path != pathB {
            #expect(after[i] == path)
        }
    }

    @Test func suggestionsGroupDockAppsByKind() {
        let store = Store.sample()
        let dockKeys = Set(store.base.apps.compactMap(DockTile.appKey(of:)))
        for suggestion in store.suggestions {
            #expect(suggestion.apps.count > 1 || suggestion.into != nil)
            #expect(Set(suggestion.apps.map(AppGroups.group(of:))).map { $0?.name } == [suggestion.group])
            #expect(suggestion.apps.allSatisfy { dockKeys.contains(AppKey.of($0)) })
        }
        guard let first = store.suggestions.first else { return }
        store.accept(first)
        #expect(store.folders.contains { Set($0.apps.map(\.key)) == Set(first.apps.map(AppKey.of)) })
        #expect(!store.suggestions.contains { $0.name == first.name })
    }

    @Test func undoAndRedoAnEdit() throws {
        let store = Store.sample()
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo
        let before = store.folders

        undo.beginUndoGrouping()
        let id = store.newFolder(name: "Plan Test")
        undo.endUndoGrouping()
        #expect(undo.undoActionName == "New Folder")

        undo.undo()
        #expect(store.folders == before)
        undo.redo()
        #expect(store.folders.contains { $0.id == id })
    }

    @Test func settingsFromDockFoldersStillRead() throws {
        let old = #"{"style":"dark","hideApps":false,"removed":[]}"#
        let meta = try JSONDecoder().decode(FolderMeta.self, from: Data(old.utf8))
        #expect(meta.look.kind == .graphite)
        #expect(meta.hideApps == false)

        // Written back with both keys, so Dock Folders can still read it.
        var colored = meta
        colored.look = LookPreset.all.first { $0.name == "Ocean" }!.look
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(colored)) as? [String: Any])
        #expect(json["style"] as? String == "frosted")
        #expect(try JSONDecoder().decode(FolderMeta.self, from: JSONEncoder().encode(colored)).look == colored.look)
    }

    // MARK: Trying to break it

    /// Random edits, applied now and then. After every edit: no app is lost or doubled,
    /// no Dock tile is doubled, and the preview never shows two tiles with one identity.
    /// At the end, deleting the new folders gives back the Dock exactly as it was.
    @Test(arguments: 1...24) func randomEditsNeverLoseAnApp(seed: Int) throws {
        let store = Store.sample()
        var rng = Grain.SplitMix(seed: UInt64(seed))
        let original = store.base
        let originalKeys = appKeys(original.apps)
        let inFolders = Set(store.folders.flatMap(\.apps).map(\.key))
        let pool = original.apps.compactMap(DockTile.url(of:))
            .filter { $0.pathExtension == "app" && !inFolders.contains(AppKey.of($0)) }
        try #require(pool.count >= 4)
        let names = ["Work", "work", "A/B", ".hidden", "", "   ", "Émoji 🎉", String(repeating: "Long", count: 80),
                     "Plan:Test", "New Folder", "Utilities"]
        var mine: [UUID] = []

        for _ in 0..<80 {
            let myFolders = store.folders.filter { mine.contains($0.id) }
            switch Int.random(in: 0..<10, using: &rng) {
            case 0, 1:
                let apps = Array(pool.shuffled(using: &rng).prefix(Int.random(in: 0...3, using: &rng)))
                mine.append(store.newFolder(apps: apps, name: names.randomElement(using: &rng)))
            case 2:
                if let f = myFolders.randomElement(using: &rng), let app = pool.randomElement(using: &rng) { store.add([app], to: f.id) }
            case 3:
                if let f = myFolders.randomElement(using: &rng), let app = f.apps.randomElement(using: &rng) { store.remove(app, from: f.id) }
            case 4:
                if let f = myFolders.randomElement(using: &rng) { store.delete(f.id); mine.removeAll { $0 == f.id } }
            case 5:
                if let f = myFolders.randomElement(using: &rng), let b = store.binding(for: f.id) { b.wrappedValue.hideApps.toggle() }
            case 6:
                if let f = myFolders.randomElement(using: &rng), let b = store.binding(for: f.id) { b.wrappedValue.inDock.toggle() }
            case 7:
                if let f = myFolders.randomElement(using: &rng), let b = store.binding(for: f.id) {
                    b.wrappedValue.name = names.randomElement(using: &rng)!
                }
            case 8:
                if let f = myFolders.randomElement(using: &rng), let from = store.folders.firstIndex(where: { $0.id == f.id }) {
                    store.move(from: IndexSet(integer: from), to: Int.random(in: 0...store.folders.count, using: &rng))
                }
            default:
                simulateApply(store)
                let others = paths(store.base.others)
                #expect(Set(others).count == others.count, "a folder tile appears twice")
            }

            // Names are made unique before anything is written; check the plan Apply would write.
            let typed = store.folders
            store.normalizeNames()
            let plan = store.plan()
            store.folders = typed
            let dockKeys = appKeys(plan.dock.apps)
            let hidden = Set(plan.meta.values.flatMap(\.removed).map(\.key))
            #expect(Set(dockKeys).count == dockKeys.count, "an app appears twice in the Dock")
            #expect(Set(originalKeys).isSubset(of: Set(dockKeys).union(hidden)), "an app went missing")
            #expect(Set(dockKeys).isDisjoint(with: hidden), "an app is both hidden and in the Dock")
            let ids = store.preview.apps.map(\.id) + store.preview.others.map(\.id)
            #expect(Set(ids).count == ids.count, "the preview has two tiles with one identity")
        }

        for id in mine { store.delete(id) }
        simulateApply(store)
        #expect(appKeys(store.base.apps) == originalKeys)
        #expect(paths(store.base.others) == paths(original.others))
    }

    @Test func oddNamesBecomeSafeUniqueFolderNames() {
        let store = Store.sample()
        for name in ["", "   ", "A/B", ".hidden", "Plan:Test", String(repeating: "Long", count: 80), "Work", "work"] {
            store.newFolder(name: name)
        }
        if let id = store.folders.last?.id, let b = store.binding(for: id) { b.wrappedValue.name = "" }
        store.normalizeNames()
        let names = store.folders.map(\.name)
        #expect(Set(names.map { $0.lowercased() }).count == names.count, "two folders share a name")
        for name in names {
            #expect(!name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains(":"))
            #expect(name.utf8.count <= 240, "too long for the disk")
        }
    }

    /// Undo still works after the change was applied (automatic Apply does that a second later).
    @Test func undoAfterApplyPutsTheDockBack() throws {
        let store = Store.sample()
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo
        let original = store.base
        let inDock = original.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 3)

        undo.beginUndoGrouping()
        store.newFolder(apps: [inDock[1], inDock[2]], name: "Plan Test")
        undo.endUndoGrouping()
        simulateApply(store)
        undo.undo()

        let plan = store.plan()
        #expect(appKeys(plan.dock.apps) == appKeys(original.apps))
        #expect(paths(plan.dock.others) == paths(original.others))
        simulateApply(store)
        undo.redo()
        let again = paths(store.plan().dock.others)
        #expect(again.filter { $0 == FolderDisk.url("Plan Test").path }.count == 1, "one tile, not two")
    }

    /// You rearrange your Dock while a folder hides an app: the app comes back among
    /// the apps it sat with, and your new order stays.
    @Test func hiddenAppsFollowYourOwnRearranging() throws {
        let store = Store.sample()
        let inDock = store.base.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
        try #require(inDock.count >= 5)
        let id = store.newFolder(apps: [inDock[2]], name: "Plan Test")
        simulateApply(store)
        store.base.apps.swapAt(0, 1)   // you swap the first two apps in the Dock yourself
        let rearranged = appKeys(store.base.apps)
        store.delete(id)
        let keys = appKeys(store.plan().dock.apps)
        #expect(keys.filter { $0 != AppKey.of(inDock[2]) } == rearranged)
        #expect(keys.firstIndex(of: AppKey.of(inDock[2])) == keys.firstIndex(of: AppKey.of(inDock[1])).map { $0 + 1 })
    }

    /// Onboarding's picks change as you tick them, but a folder you made yourself in the Dock
    /// below stays, no app lands in two folders, and Not Now leaves everything as it was.
    @Test func onboardingKeepsWhatYouMadeYourself() throws {
        let store = Store.sample()
        store.onboarding = true
        let offered = store.suggestions.filter { $0.into == nil }
        try #require(offered.count >= 2 && offered[0].apps.count >= 2)
        let mine = store.newFolder(apps: [offered[0].apps[0]], name: "Plan Test")
        store.draft(offered, look: .glass)
        store.draft(Array(offered.dropFirst()), look: LookPreset.all[3].look)
        store.draft(offered, look: LookPreset.all[4].look)

        #expect(store.folders.contains { $0.id == mine && $0.apps.count == 1 })
        let keys = store.folders.flatMap(\.apps).map(\.key)
        #expect(keys.count == Set(keys).count, "no app in two folders")
        let drafted = store.folders.filter { $0.id != mine && $0.savedName == nil }
        #expect(drafted.count == offered.count)
        #expect(drafted.allSatisfy { $0.look == LookPreset.all[4].look })
        store.discardDrafts()
        #expect(store.folders == store.saved)
    }
}

/// Hiding a suggestion, taking an app out of a folder, and getting both back.
@MainActor
struct SuggestionTests {
    @Test func hiddenSuggestionStaysHiddenUntilShownAgain() throws {
        let store = Store.sample()
        let first = try #require(store.suggestions.first)
        store.hide(first)
        #expect(!store.suggestions.contains { $0.name == first.name })
        #expect(store.folders.isEmpty, "hiding makes no folder")
        store.showHiddenSuggestions()
        #expect(store.suggestions.contains { $0.name == first.name })
    }

    @Test func removedAppIsNotOfferedBack() throws {
        let store = Store.sample()
        let first = try #require(store.suggestions.first { $0.apps.count >= 3 })
        store.accept(first)
        let folder = try #require(store.folders.first)
        let app = try #require(folder.apps.first)
        store.remove(app, from: folder.id)
        // Without this, the app would come straight back as "Add to <folder>: 1 more app".
        #expect(!store.suggestions.flatMap(\.apps).map(AppKey.of).contains(app.key))
        store.add([app.url], to: folder.id)
        #expect(!store.leftOut.contains(app.key), "adding it yourself forgets the removal")
    }

    @Test func oneAppIsOfferedToAFolderYouHave() throws {
        let store = Store.sample()
        let first = try #require(store.suggestions.first { $0.apps.count >= 2 })
        let id = store.newFolder(apps: Array(first.apps.dropFirst()), name: first.name)
        let offer = try #require(store.suggestions.first { $0.name == first.name })
        #expect(offer.into == id && offer.apps.count == 1)
        #expect(offer.detail == "1 more app")
    }

    @Test func undoBringsAHiddenSuggestionBack() throws {
        let store = Store.sample()
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo
        let first = try #require(store.suggestions.first)
        undo.beginUndoGrouping()
        store.hide(first)
        undo.endUndoGrouping()
        #expect(undo.undoActionName == "Hide Suggestion")
        undo.undo()
        #expect(store.suggestions.contains { $0.name == first.name })
    }

    @Test func emptyNameShowsWhatApplyWrites() {
        var folder = DockFolder(id: UUID(), name: "  ")
        #expect(folder.displayName == DockFolder.untitled)
        #expect(FolderDisk.safe(folder.name) == DockFolder.untitled)
        folder.name = "Games"
        #expect(folder.displayName == "Games")
    }
}

/// Which kind an app is, and suggestions that reach past the Dock.
@MainActor
struct GroupingTests {
    private func app(_ name: String, in dir: String = "/System/Applications") -> URL {
        URL(fileURLWithPath: "\(dir)/\(name).app")
    }

    @Test func knownAppsBeatBroadStoreCategories() {
        // Safari and Mail both say Productivity in their Info.plist.
        #expect(AppGroups.classify(bundleID: "com.apple.Safari", name: "Safari", category: "public.app-category.productivity") == .web)
        #expect(AppGroups.classify(bundleID: "com.apple.mail", name: "Mail", category: "public.app-category.productivity") == .social)
        #expect(AppGroups.classify(bundleID: "com.apple.Terminal", name: "Terminal", category: "public.app-category.utilities") == .developer)
        #expect(AppGroups.classify(bundleID: "com.jetbrains.pycharm", name: "PyCharm", category: nil) == .developer)
        #expect(AppGroups.classify(bundleID: "com.adobe.Photoshop", name: "Adobe Photoshop", category: nil) == .creativity)
    }

    @Test func storeCategoryAndNameFillTheGaps() {
        #expect(AppGroups.classify(bundleID: "x.y", name: "Solitaire", category: "public.app-category.card-games") == .games)
        #expect(AppGroups.classify(bundleID: "x.y", name: "Whatever", category: "public.app-category.photography") == .creativity)
        // A broad category is refined by a clear word in the name.
        #expect(AppGroups.classify(bundleID: "x.y", name: "Fast VPN", category: "public.app-category.productivity") == .utilities)
        #expect(AppGroups.classify(bundleID: "x.y", name: "Nebula Browser", category: nil) == .web)
        #expect(AppGroups.classify(bundleID: "x.y", name: "Mailchimp Thing", category: nil) == nil, "whole words only")
        #expect(AppGroups.classify(bundleID: "x.y", name: "Plain", category: "public.app-category.productivity") == .productivity)
    }

    @Test func folderNamesMatchTheirKind() {
        #expect(AppGroup.developer.matches(folderName: "developer tools"))
        #expect(AppGroup.developer.matches(folderName: "Code"))
        #expect(AppGroup.social.matches(folderName: "Social Networking"), "the name earlier versions gave")
        #expect(!AppGroup.social.matches(folderName: "Work"))
    }

    @Test func appsYouUseFillAGroupFromTheDock() throws {
        let dock = DockState(apps: [DockTile.appTile(app("Messages")), DockTile.appTile(app("Notes"))], others: [])
        let now = Date.now
        let catalog = AppCatalog(entries: [
            .init(url: app("FaceTime"), key: "com.apple.facetime", group: .social, lastUsed: now, uses: 9),
            .init(url: app("Mail"), key: "com.apple.mail", group: .social, lastUsed: now.addingTimeInterval(-100 * 86_400), uses: 99),
            .init(url: app("Messages"), key: AppKey.of(app("Messages")), group: .social, lastUsed: now, uses: 50),
        ], scanned: now)
        let store = Store(dock: dock, catalog: catalog)
        let social = try #require(store.suggestions.first { $0.group == "Social" })
        // Messages from the Dock, FaceTime because you use it; Mail not opened for months.
        #expect(social.apps.map(AppKey.of) == [AppKey.of(app("Messages")), "com.apple.facetime"])
        #expect(social.inDock == 1)
        #expect(social.detail == "1 in your Dock, 1 you use")
        // Notes alone, with nothing like it, isn't a folder.
        #expect(!store.suggestions.contains { $0.group == "Productivity" })
    }

    @Test func aFolderIsFoundByWhatItHolds() throws {
        let dock = DockState(apps: ["Messages", "FaceTime", "Mail"].map { DockTile.appTile(app($0)) }, others: [])
        let store = Store(dock: dock)
        let id = store.newFolder(apps: [app("Messages"), app("FaceTime")], name: "Friends")
        let offer = try #require(store.suggestions.first { $0.group == "Social" })
        #expect(offer.into == id && offer.name == "Friends")
        #expect(offer.apps.map(AppKey.of) == [AppKey.of(app("Mail"))])
        store.hide(offer)
        #expect(store.suggestions.isEmpty)
    }
}

/// Adding, moving and taking apps out, and folders that empty.
@MainActor
struct EditingTests {
    private func dockApps(_ store: Store) -> [URL] {
        store.base.apps.compactMap(DockTile.url(of:)).filter { $0.pathExtension == "app" }
    }

    @Test func aFolderGoesWhenItsLastAppDoes() throws {
        let store = Store.sample()
        let undo = UndoManager()
        undo.groupsByEvent = false
        store.undoManager = undo
        let apps = dockApps(store)
        undo.beginUndoGrouping()
        let id = store.newFolder(apps: [apps[0]], name: "Plan Test")
        undo.endUndoGrouping()
        let app = try #require(store.folders.first?.apps.first)
        undo.beginUndoGrouping()
        store.remove(app, from: id)
        undo.endUndoGrouping()
        #expect(store.folders.isEmpty)
        #expect(store.selection == nil)
        // Its app comes back to the Dock, and Undo brings the folder back.
        #expect(store.plan().dock.apps.compactMap(DockTile.appKey(of:)).contains(app.key))
        undo.undo()
        #expect(store.folders.first?.id == id && store.folders.first?.apps.count == 1)
    }

    @Test func movingTheLastAppOutRemovesTheFolder() throws {
        let store = Store.sample()
        let apps = dockApps(store)
        let a = store.newFolder(apps: [apps[0]], name: "Plan A")
        let b = store.newFolder(apps: [apps[1]], name: "Plan B")
        let app = try #require(store.folders.first { $0.id == a }?.apps.first)
        store.move(app, to: b)
        #expect(store.folders.map(\.id) == [b])
        #expect(store.folders[0].apps.count == 2)
    }

    @Test func anAppMovesIntoANewFolderOfItsOwn() throws {
        let store = Store.sample()
        let apps = dockApps(store)
        let a = store.newFolder(apps: [apps[0], apps[1]], name: "Plan A")
        let app = try #require(store.folders.first?.apps.first)
        let made = store.moveToNewFolder(app)
        #expect(made != a && store.selection == made)
        #expect(store.folders.first { $0.id == made }?.apps.map(\.key) == [app.key])
        #expect(store.folders.first { $0.id == a }?.apps.count == 1)
    }

    @Test func draggingAnAppOntoTheDockTakesItOut() throws {
        let store = Store.sample()
        let apps = dockApps(store)
        store.newFolder(apps: [apps[0], apps[1]], name: "Plan A")
        #expect(store.takeOut([apps[0]]))
        #expect(store.folders.first?.apps.map(\.key) == [AppKey.of(apps[1])])
        #expect(store.leftOut.contains(AppKey.of(apps[0])), "not offered straight back")
        #expect(!store.takeOut([apps[5]]), "an app in no folder")
    }

    @Test func aNewFolderLeftEmptyGoesWhenYouMoveOn() {
        let store = Store.sample()
        let empty = store.newFolder(name: "Plan Empty")
        store.dropUnfilledFolders(keeping: empty)
        #expect(store.folders.count == 1, "still waiting while selected")
        let filled = store.newFolder(apps: [dockApps(store)[0]], name: "Plan Full")
        store.dropUnfilledFolders(keeping: filled)
        #expect(store.folders.map(\.id) == [filled])
    }

    @Test func addAppsSuggestsTheFoldersKind() throws {
        let tile = { (name: String) in DockTile.appTile(URL(fileURLWithPath: "/System/Applications/\(name).app")) }
        let store = Store(dock: DockState(apps: ["Messages", "FaceTime", "Notes"].map(tile), others: []))
        let id = store.newFolder(apps: [URL(fileURLWithPath: "/System/Applications/Messages.app")], name: "Social")
        let offered = store.suggestedApps(for: id).map(AppKey.of)
        #expect(offered == [AppKey.of(URL(fileURLWithPath: "/System/Applications/FaceTime.app"))])
    }
}

/// The welcome's two ways to tidy, on the made-up Dock: 12 apps and a space.
@MainActor
struct TidyTests {
    private func app(_ name: String) -> URL { URL(fileURLWithPath: "/System/Applications/\(name).app") }
    private func names(_ picks: [Suggestion]) -> [String: Set<String>] {
        Dictionary(uniqueKeysWithValues: picks.map { ($0.name, Set($0.apps.map(AppInfo.name))) })
    }

    @Test func everyWayUsesOnlyAppsInYourDock() {
        let store = Store.sample()
        let dock = Set(store.base.apps.compactMap(DockTile.appKey(of:)))
        #expect(store.dockIconCount == 12, "the space isn't an icon")
        for way in Tidy.allCases {
            let picks = store.tidy(way)
            let keys = picks.flatMap(\.apps).map(AppKey.of)
            #expect(!picks.isEmpty, "\(way.rawValue) makes a folder")
            #expect(keys.allSatisfy(dock.contains), "\(way.rawValue) only uses Dock apps")
            #expect(keys.count == Set(keys).count, "\(way.rawValue) puts no app in two folders")
            #expect(picks.allSatisfy { $0.apps.count >= 2 && $0.into == nil })
        }
    }

    @Test func byKindMakesAFolderForEachKind() {
        let store = Store.sample()
        let picks = store.tidy(.byKind)
        #expect(names(picks) == ["Productivity": ["Notes", "Calendar", "Reminders", "Freeform"],
                                 "Social": ["Messages", "FaceTime", "Mail", "Contacts"]])
        #expect(store.dockIconCount(after: picks) == 6)   // 12 − 8 apps + 2 folders
    }

    @Test func keepFavoritesLeavesYourMostUsedApps() {
        // With no use counts, your Dock's first six stay.
        let plain = Store.sample()
        #expect(names(plain.tidy(.favorites)) == ["Social": ["Mail", "Contacts"]])

        let used = ["Mail": 90, "Contacts": 80, "Freeform": 70, "Music": 60, "Photos": 50, "Books": 40]
        let entries = used.map { name, uses in
            AppCatalog.Entry(url: app(name), key: AppKey.of(app(name)), group: AppGroups.group(of: app(name)) ?? .utilities,
                             lastUsed: .now, uses: uses)
        }
        let store = Store(dock: Store.sample().base, catalog: AppCatalog(entries: entries, scanned: .now))
        let picks = store.tidy(.favorites)
        #expect(names(picks) == ["Productivity": ["Notes", "Calendar", "Reminders"], "Social": ["Messages", "FaceTime"]])
        #expect(!picks.flatMap(\.apps).map(AppInfo.name).contains { used[$0] != nil }, "favorites stay out")

        // Get Started clicked before the scan of every app is back: each Dock app is asked itself.
        let early = Store.sample()
        early.useCount = { used[AppInfo.name($0)] ?? 0 }
        #expect(names(early.tidy(.favorites)) == names(picks))
    }

    @Test func aFolderYouHaveTakesItsKind() {
        let store = Store.sample()
        let social = store.newFolder(apps: [app("Messages")], name: "Social")
        let picks = store.tidy(.byKind)
        let into = picks.first { $0.into == social }
        #expect(into.map { Set($0.apps.map(AppInfo.name)) } == ["FaceTime", "Mail", "Contacts"])
        #expect(!picks.flatMap(\.apps).contains(app("Messages")), "an app already in a folder isn't offered")
        #expect(store.dockIconCount(after: picks) == store.dockIconCount - 3 - 4 + 1)
    }
}
