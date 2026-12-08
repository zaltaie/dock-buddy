import AppKit

/// An app in a Dock folder: a small file of Dock Buddy's that wears the app's icon. Clicking
/// it in the Dock opens it with Dock Buddy, which opens the app. A link would open the app
/// on its own, but macOS draws its curved arrow on every link in a Dock folder.
///
/// The file has no extension, so the Dock and Finder show the app's name alone; its type code
/// tells macOS it's Dock Buddy's (Info.plist declares the type). A name with a dot in it gets a
/// hidden extension as well, or macOS would read what follows the dot as the file's type.
/// Inside is the app's path and bundle ID, as JSON.
enum AppOpener {
    /// 'DBap'. Info.plist maps it, and `fileExtension`, to `com.zaltaie.dockbuddy.app-opener`.
    static let typeCode: OSType = 0x4442_6170
    static let fileExtension = "dockbuddyapp"

    private struct Content: Codable {
        var app: String
        var id: String?
    }

    /// The file for an app named `name`.
    static func fileName(_ name: String) -> String {
        (name as NSString).pathExtension.isEmpty ? name : name + "." + fileExtension
    }

    /// The app's name, from the opener's file name.
    static func label(_ file: URL) -> String {
        file.pathExtension == fileExtension ? file.deletingPathExtension().lastPathComponent : file.lastPathComponent
    }

    /// Writes an opener for `app`. Its icon comes after (`drawIcons`).
    static func write(_ app: URL, to file: URL) throws {
        let content = Content(app: app.path, id: Bundle(url: app)?.bundleIdentifier)
        try JSONEncoder().encode(content).write(to: file, options: .withoutOverwriting)
        var attributes: [FileAttributeKey: Any] = [.hfsTypeCode: NSNumber(value: typeCode)]
        if file.pathExtension == fileExtension { attributes[.extensionHidden] = true }
        try FileManager.default.setAttributes(attributes, ofItemAtPath: file.path)
    }

    static func isOpener(_ file: URL) -> Bool {
        let type = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.hfsTypeCode] as? NSNumber
        return type?.uint32Value == typeCode
    }

    /// The app an opener stands for, or nil when the file isn't one. An app that moved is found
    /// again by its bundle ID.
    static func app(of file: URL) -> URL? {
        guard isOpener(file), let data = try? Data(contentsOf: file),
              let content = try? JSONDecoder().decode(Content.self, from: data) else { return nil }
        let app = URL(fileURLWithPath: content.app)
        if !FileManager.default.fileExists(atPath: app.path), let id = content.id,
           let moved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return moved
        }
        return app
    }

    /// Opens the app an opener stands for, as the Dock would have.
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
        NSApp.activate()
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
        queue.async {
            for opener in openers where isOpener(opener.file) {   // still there, still an opener
                let icon = NSWorkspace.shared.icon(forFile: opener.app.path)
                IconWriter.set(IconCache.rasterize(icon, size: NSSize(width: 256, height: 256), dark: dark), on: opener.file)
            }
        }
    }

    /// Waits for the icons still being drawn. Called as the app quits, so an app added a moment
    /// before isn't left in its folder with a blank icon.
    static func finishIcons() { queue.sync {} }

    private static let queue = DispatchQueue(label: "com.zaltaie.dockbuddy.app-icons", qos: .utility)
}

/// Writes custom icons. NSWorkspace.setIcon works from any thread, one thread at a time.
enum IconWriter {
    private static let lock = NSLock()

    /// Then moves the file's modified date on, so Finder and the Dock see the new icon.
    static func set(_ image: NSImage?, on file: URL) {
        lock.withLock { _ = NSWorkspace.shared.setIcon(image, forFile: file.path, options: []) }
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
    }
}
