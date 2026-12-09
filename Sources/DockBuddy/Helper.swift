import AppKit
import SwiftUI

/// How the Mac App Store edition reaches the Dock.
///
/// An app from the Mac App Store runs in the App Sandbox. In there it can't read the Dock's
/// settings, write them or restart the Dock, and macOS has no API for editing the Dock.
/// What macOS does offer is `NSUserUnixTask`: a sandboxed app may run a script that the person
/// put in ~/Library/Application Scripts/<app> themselves, and that script runs outside the
/// sandbox. So the person installs the short script below once, in a save panel, and Dock Buddy
/// asks it for the three things it can't do itself. Without it the app still makes folders and
/// opens them from the menu bar.
///
/// Outside the sandbox (a copy built with plain `./build.sh`) the app runs the same script itself,
/// so both editions read and write the Dock the same way.
enum DockHelper {
    /// True in the Mac App Store edition: any copy signed with the App Sandbox entitlement.
    static let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    static let fileName = "Dock Buddy Helper.sh"

    /// The whole helper. It's shown to the person as a plain file they can open and read.
    static let script: String = {
        #if DEBUG
        // Test mode: a file stands in for the Dock, starting as a copy of it.
        if let file = TestMode.dockFile?.path {
            return """
            #!/bin/sh
            case "$1" in
              read)    [ -f '\(file)' ] || /usr/bin/defaults export com.apple.dock '\(file)'; exec /bin/cat '\(file)' ;;
              write)   exec /bin/cat > '\(file)' ;;
            esac

            """
        }
        #endif
        // copy-lint: ignore all - a shell script the person can read, not words on screen
        return """
        #!/bin/sh
        # Dock Buddy's helper. You installed it so Dock Buddy can show and update your Dock.
        # It does these three things and nothing else. To remove it, move this file to the Trash.
        case "$1" in
          read)    exec /usr/bin/defaults export com.apple.dock - ;;
          write)   exec /usr/bin/defaults import com.apple.dock - ;;
          restart) /bin/rm -f "$(/usr/bin/getconf DARWIN_USER_CACHE_DIR)com.apple.dock.iconcache"; exec /usr/bin/killall Dock ;;
        esac

        """
    }()

    /// ~/Library/Application Scripts/<app>: the one folder macOS runs a sandboxed app's scripts
    /// from. The app can read it; only the person can put a file in it.
    static let folder = try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
    static var file: URL? { folder?.appending(path: fileName) }

    /// Whether the Dock can be reached. Always outside the sandbox. Inside, only the script this
    /// copy shipped is ever run: one that's missing, from an older version or edited counts as not installed.
    private(set) static var installed = check()

    @discardableResult
    static func recheck() -> Bool {
        installed = check()
        return installed
    }

    private static func check() -> Bool {
        guard sandboxed else { return true }
        guard let file, let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return text == script && FileManager.default.isExecutableFile(atPath: file.path)
    }

    enum Install { case done, cancelled, wrongPlace, failed }

    /// Asks the person to save the helper where macOS will run it from. The save panel opens
    /// in the right folder with the name filled in, so it's one click on Install.
    @MainActor static func install() -> Install {
        guard let folder, let file else { return .failed }
        let panel = NSSavePanel()
        panel.directoryURL = folder
        panel.nameFieldStringValue = fileName
        panel.canCreateDirectories = false
        panel.message = "Install the helper here so Dock Buddy can show and update your Dock."
        panel.prompt = "Install"
        guard panel.runModal() == .OK, let chosen = panel.url else { return .cancelled }
        guard chosen.standardizedFileURL.path == file.standardizedFileURL.path else { return .wrongPlace }
        do {
            try Data(script.utf8).write(to: chosen)   // not atomic: only this one file was granted
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: chosen.path)
        } catch {
            return .failed
        }
        return recheck() ? .done : .failed
    }

    @MainActor static func showInFinder() {
        if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    // MARK: Asking the helper

    /// Every setting of the Dock, as `defaults export` gives them. Nil without the helper.
    static func dock() -> [String: Any]? {
        guard let data = run("read"), !data.isEmpty else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    /// Runs the helper and waits for it: in the sandbox the file you installed, outside it the same
    /// script through /bin/sh. Returns what it printed, or nil if it couldn't run. About 30 ms.
    @discardableResult
    static func run(_ verb: String, input: Data? = nil) -> Data? {
        guard installed else { return nil }
        signal(SIGPIPE, SIG_IGN)   // a helper that quits early must not take the app with it
        let output = Pipe(), feed = Pipe()
        let done = DispatchSemaphore(value: 0)
        var failed = false
        if sandboxed {
            guard let file, let task = try? NSUserUnixTask(url: file) else { return nil }
            task.standardOutput = output.fileHandleForWriting
            task.standardInput = feed.fileHandleForReading
            task.execute(withArguments: [verb]) { error in
                failed = error != nil
                done.signal()
            }
        } else {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", script, "sh", verb]
            process.standardOutput = output.fileHandleForWriting
            process.standardInput = feed.fileHandleForReading
            process.terminationHandler = { failed = $0.terminationStatus != 0; done.signal() }
            guard (try? process.run()) != nil else { return nil }
        }
        // Our copies of the helper's ends; it has its own.
        try? output.fileHandleForWriting.close()
        try? feed.fileHandleForReading.close()
        // Off this thread: a Dock with many tiles is more than a pipe holds at once.
        DispatchQueue.global(qos: .userInitiated).async {
            if let input { try? feed.fileHandleForWriting.write(contentsOf: input) }
            try? feed.fileHandleForWriting.close()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        done.wait()
        return failed ? nil : data
    }
}

/// Where the Dock preview goes in the Mac App Store edition until the helper is installed:
/// one thing to do, and the folders you have, ready to drag to the Dock by hand.
struct DockSetup: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let folders = store.saved.filter { $0.savedName != nil }.prefix(6)
        HStack(spacing: 16) {
            if !folders.isEmpty {
                HStack(spacing: 8) {
                    ForEach(folders) { folder in
                        FolderFace(folder: folder, size: 48)
                            .draggable(FolderDisk.url(folder.name))
                            .help("Drag to your Dock")
                            .accessibilityLabel(folder.name)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Connect to Your Dock")
                    .font(.headline)
                Text(folders.isEmpty
                     ? "Install a small helper to see and update your Dock from here."
                     : "Install a small helper to update your Dock from here, or drag a folder to your Dock.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Install Helper…") { store.installHelper() }
                .prominentButton()
                .controlSize(.large)
                .accessibilityIdentifier("install-helper")
        }
        .padding(16)
        .frame(maxWidth: 720)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))   // design-lint: ignore raw-radius - the Dock's stand-in, rounded as the Dock is
        .accessibilityIdentifier("dock-setup")
    }
}

/// Settings > General > Dock, in the Mac App Store edition only: whether the helper is installed, and
/// the way to it, so it's as easy to remove as it was to install.
struct HelperSettings: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Section {
            LabeledContent("Helper") {
                if store.helperInstalled {
                    Button("Show in Finder") { DockHelper.showInFinder() }
                        .accessibilityIdentifier("settings-helper-show")
                } else {
                    Button("Install Helper…") { store.installHelper() }
                        .accessibilityIdentifier("settings-helper-install")
                }
            }
        } header: {
            Text("Dock")
        } footer: {
            Text(store.helperInstalled
                 ? "The helper is a short script that reads your Dock’s settings, writes them and restarts the Dock. To remove it, move it to the Trash."  // copy-lint: ignore length - says all the helper does and how to remove it, once
                 : "Dock Buddy uses a small helper to show and update your Dock. Without it, your folders open from the menu bar.")
                .foregroundStyle(.secondary)
        }
    }
}
