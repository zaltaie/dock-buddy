import AppKit

/// An app in a Dock folder: a shortcut that wears the app's icon. It's a file location, macOS's
/// own kind of shortcut (`.fileloc`, the extension hidden), so clicking it in the Dock has macOS
/// open the app straight away, with no Dock Buddy in between. Symlinks and aliases would do
/// that too, but macOS draws its curved arrow on every one of them in a Dock folder; a file
/// location with its own icon shows the app's icon alone.
///
/// Inside is a property list: the app's address (`URL`, which macOS reads) and its bundle ID, so
/// an app that moved is found again and its shortcut rewritten (`FolderDisk.entries`).
///
/// Dock Buddy 1.2 and before wrote openers of its own type ('DBap'), which macOS opened with
/// Dock Buddy. They're still read, opened (`open`) and swapped for shortcuts at launch.
enum AppOpener {
    static let fileExtension = "fileloc"
    /// The old openers: 'DBap', or the extension `dockbuddyapp`. Info.plist still declares them.
    static let oldTypeCode: OSType = 0x4442_6170
    static let oldExtension = "dockbuddyapp"

    private struct OldContent: Codable {
        var app: String
        var id: String?
    }

    private static let urlKey = "URL", idKey = "DockBuddyBundleID"

    /// The file for an app named `name`. The extension is hidden, so the Dock shows the name alone.
    static func fileName(_ name: String) -> String { name + "." + fileExtension }

    /// The app's name, from the shortcut's file name.
    static func label(_ file: URL) -> String {
        [fileExtension, oldExtension].contains(file.pathExtension) ? file.deletingPathExtension().lastPathComponent : file.lastPathComponent
    }

    /// Writes a shortcut to `app`. Its icon comes after (`drawIcons`).
    static func write(_ app: URL, to file: URL) throws {
        var plist: [String: String] = [urlKey: URL(fileURLWithPath: app.path, isDirectory: true).absoluteString]
        if let id = Bundle(url: app)?.bundleIdentifier { plist[idKey] = id }
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: file, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.extensionHidden: true], ofItemAtPath: file.path)
    }

    /// A Dock Buddy opener from 1.2 or before, which opens through Dock Buddy.
    static func isOld(_ file: URL) -> Bool {
        let type = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.hfsTypeCode] as? NSNumber
        return type?.uint32Value == oldTypeCode
    }

    /// The app a shortcut (or an old opener) stands for, as written in it. Nil when the file
    /// isn't one, or doesn't name an app.
    static func written(in file: URL) -> (app: URL, id: String?)? {
        if file.pathExtension == fileExtension {
            guard let data = try? Data(contentsOf: file),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let address = (plist[urlKey] as? String).flatMap(URL.init(string:)), address.isFileURL else { return nil }
            let app = URL(fileURLWithPath: address.path)
            return app.pathExtension == "app" ? (app, plist[idKey] as? String) : nil
        }
        guard isOld(file), let data = try? Data(contentsOf: file),
              let content = try? JSONDecoder().decode(OldContent.self, from: data) else { return nil }
        return (URL(fileURLWithPath: content.app), content.id)
    }

    /// The app a shortcut stands for, or nil when the file isn't one. An app that moved is found
    /// again by its bundle ID.
    static func app(of file: URL) -> URL? { resolve(file)?.app }

    /// The app, and whether the file opens it as it is: a shortcut, not an old opener, naming
    /// where the app is now. One that isn't is rewritten by the next sync. An app that's gone
    /// and can't be found counts as current: there's nothing better to write.
    static func resolve(_ file: URL) -> (app: URL, current: Bool)? {
        guard let (app, id) = written(in: file) else { return nil }
        let isShortcut = file.pathExtension == fileExtension
        if FileManager.default.fileExists(atPath: app.path) { return (app, isShortcut) }
        if let id, let moved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return (moved, false) }
        return (app, isShortcut)
    }

    /// Opens the app an old opener stands for: a click on one that Dock Buddy hasn't swapped yet.
    @MainActor static func open(_ file: URL, then done: @escaping @MainActor () -> Void) {
        // Only ever an app: an opener is a file anyone could write, naming any path.
        guard let app = app(of: file), app.pathExtension == "app" else { return done() }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if error != nil { cantOpen(app) }
                    done()
                }
            }
        }
    }

    @MainActor static func cantOpen(_ app: URL) {
        NSApp.activateNow()
        let alert = NSAlert()
        let exists = FileManager.default.fileExists(atPath: app.path)
        alert.messageText = exists ? "\(AppInfo.name(app)) Can’t Be Opened" : "\(AppInfo.name(app)) Isn’t on This Mac"
        alert.informativeText = exists
            ? "Try opening it from Finder."
            : "It may have been moved to the Trash. Remove it from its folder in Dock Buddy."
        alert.addButton(withTitle: "Done")
        alert.runModal()
    }

    /// Draws each opener's icon: its app's icon, light or dark, at 256 px. That's sharp at the
    /// biggest size a Dock folder shows its apps, and a third of the disk of 512 px (about 90 KB
    /// an app, not 260 KB). About 25 ms each, off the main thread, one after another. The Dock
    /// shows each one as it lands.
    static func drawIcons(_ openers: [(file: URL, app: URL)], dark: Bool) {
        guard !openers.isEmpty else { return }
        IconWriter.queue.async {
            for opener in openers where written(in: opener.file) != nil {   // still there, still a shortcut
                let icon = NSWorkspace.shared.icon(forFile: opener.app.path)
                IconWriter.set(IconCache.rasterize(icon, size: NSSize(width: 256, height: 256), dark: dark), on: opener.file)
            }
        }
    }

    /// Waits for the icons still being written. Called as the app quits, so an app added a
    /// moment before isn't left in its folder with a blank icon.
    static func finishIcons() { IconWriter.queue.sync {} }
}

/// Writes custom icons. NSWorkspace.setIcon works from any thread, one thread at a time, and
/// takes 20 to 80 ms an icon, so Apply hands its folder icons to `queue` rather than wait.
enum IconWriter {
    private static let lock = NSLock()
    /// One after another, off the main thread: folder icons and the Dock restart that shows
    /// them (`Store.apply`), then each app's icon in the folders (`AppOpener.drawIcons`).
    static let queue = DispatchQueue(label: "com.zaltaie.dockbuddy.icons", qos: .userInitiated)

    /// Then moves the file's modified date on, so Finder and the Dock see the new icon. Without
    /// the old QuickDraw resources, which nothing reads any more: about 30% quicker, the same icon.
    static func set(_ image: NSImage?, on file: URL) {
        lock.withLock { _ = NSWorkspace.shared.setIcon(image, forFile: file.path, options: .excludeQuickDrawElementsIconCreationOption) }
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
    }
}
