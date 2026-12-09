import AppKit
import ServiceManagement
import SwiftUI

@main
struct DockBuddyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(Prefs.menuBarIcon, store: Prefs.store) private var menuBarIcon = MenuBarIcon.buddy
    @AppStorage(Prefs.showSuggestions, store: Prefs.store) private var showSuggestions = true
    /// Watched here so the menus and the menu bar item follow it.
    @ObservedObject private var store = AppDelegate.store

    var body: some Scene {
        Window("Dock Buddy", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 860, minHeight: 600)
        }
        .defaultSize(width: 1180, height: 760)   // room for a Dock preview with big icons
        .commands {
            #if DIRECT
            CommandGroup(after: .appInfo) { CheckForUpdatesButton() }
            #endif
            // Folder commands work on the main window: its sidebar, its Add Apps sheet and its
            // Undo. While the welcome is up, its two buttons are the only way forward, and while
            // Add Apps is open, the folder it adds to stays as it is.
            let editing = store.windowOpen && !store.onboarding && !store.addingApps
            CommandGroup(replacing: .newItem) {
                Button("New Folder") { withAnimation(.brisk) { _ = store.newFolder() } }
                    .keyboardShortcut("n")
                    .disabled(!editing)
                Button("Tidy Up Dock") {
                    withAnimation(.brisk) { store.tidyUp() }
                    Feedback.made.play()
                }
                .disabled(!editing || !showSuggestions || store.suggestions.isEmpty)
                Button("Show Hidden Suggestions") { withAnimation(.brisk) { store.showHiddenSuggestions() } }
                    .disabled(store.onboarding || !store.hasHiddenSuggestions)
                Button("Add Apps…") { store.addingApps = true }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(!editing || store.selection == nil)
                Divider()
                Button("Delete Folder") { withAnimation(.brisk) { store.delete(store.selection) } }
                    .disabled(!editing || store.selection == nil)
            }
            // Beside Show Sidebar: suggestions are part of what the sidebar shows.
            CommandGroup(after: .sidebar) {
                Toggle("Show Suggestions", isOn: $showSuggestions)
            }
            CommandGroup(after: .newItem) {
                Divider()
                Button("Apply to Dock") { store.apply() }
                    .keyboardShortcut("s")
                    .disabled(store.onboarding || !store.hasChanges)
                Button("Revert Changes") { withAnimation(.brisk) { store.revert() } }
                    .disabled(store.onboarding || !store.hasChanges || store.addingApps)
                Divider()
                Button("Restore Previous Dock") {
                    if confirmRestore(losingEdits: store.hasChanges) { store.restorePrevious() }
                }
                    // Without the helper the Dock can't be written, so there's nothing it could do.
                    .disabled(store.onboarding || !store.canRestore || !store.reachesDock || store.addingApps)
            }
            CommandGroup(replacing: .help) {
                Button("Show Welcome") { Prefs.store.set(false, forKey: Prefs.onboarded) }
                    .disabled(store.hasChanges)   // onboarding starts from your Dock as it is
                Button("Privacy Policy") { showPrivacyPolicy() }   // App Review 5.1.1(i): in the app, easy to find
            }
        }

        Settings {
            SettingsView()
                .environmentObject(store)
        }

        // In the menu bar while a folder is shown there. Dragging the icon out of the
        // menu bar takes every folder out of it.
        MenuBarExtra(isInserted: Binding(
            get: { !store.menuBarFolders.isEmpty },
            set: { shown in
                // SwiftUI also writes this back whenever it updates the item, so only act when
                // the icon was really taken away, and never in the middle of its update.
                guard !shown, !store.menuBarFolders.isEmpty else { return }
                DispatchQueue.main.async {
                    guard !store.menuBarFolders.isEmpty else { return }
                    store.takeAllOutOfMenuBar()
                    delegate.showWindowIfUnreachable()
                }
            })
        ) {
            Launcher()
                .environmentObject(store)
                .environment(\.iconPixels, 128)
        } label: {
            menuBarIcon.image
                .accessibilityLabel("Dock Buddy")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Settings, in three panes as a Mac settings window has them: General, Folders, Menu Bar.
/// The window takes each pane's height and its title follows the pane.
struct SettingsView: View {
    var body: some View {
        if #available(macOS 15, *) {
            TabView {
                Tab("General", systemImage: "gearshape") { GeneralSettings() }
                Tab("Folders", systemImage: "folder") { FolderSettings() }
                Tab("Menu Bar", systemImage: "menubar.rectangle") { MenuBarSettings() }
            }
        } else {
            TabView {
                GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
                FolderSettings().tabItem { Label("Folders", systemImage: "folder") }
                MenuBarSettings().tabItem { Label("Menu Bar", systemImage: "menubar.rectangle") }
            }
        }
    }
}

/// How changes reach your Dock, sounds, the Dock preview, and (by edition) the helper or updates.
private struct GeneralSettings: View {
    @EnvironmentObject private var store: Store
    @AppStorage(Prefs.autoApply, store: Prefs.store) private var autoApply = true
    @AppStorage(Prefs.sounds, store: Prefs.store) private var playSounds = true
    @AppStorage(Prefs.dockBackground, store: Prefs.store) private var dockBackground = DockBackground.automatic

    var body: some View {
        Form {
            Section {
                Toggle("Apply changes automatically", isOn: $autoApply) // copy-lint: ignore caps - macOS checkbox labels use sentence case, as in System Settings
                    .accessibilityIdentifier("settings-auto-apply")
            } footer: {
                Text(autoApply
                     ? "Your Dock updates a moment after each change."
                     : "Changes wait until you click Apply.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Play sounds", isOn: $playSounds) // copy-lint: ignore caps - macOS checkbox labels use sentence case, as in System Settings
                    .accessibilityIdentifier("settings-sounds")
            } footer: {
                Text("A pop when you make a folder, a chime when your Dock updates.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Background", selection: $dockBackground) {
                    ForEach(DockBackground.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings-dock-background")
            } header: {
                Text("Dock Preview")
            } footer: {
                Text("Automatic follows light and dark mode.")
                    .foregroundStyle(.secondary)
            }

            if DockHelper.sandboxed { HelperSettings() }

            #if DIRECT
            UpdateSettings()
            #endif
        }
        .settingsPane()
        .onChanged(of: autoApply) { store.scheduleApply() }   // turning it on applies what's waiting
    }
}

/// The look new folders start with, and the suggestions you've hidden.
private struct FolderSettings: View {
    @EnvironmentObject private var store: Store
    @State private var newLook = Prefs.newFolderLook
    @AppStorage(Prefs.showSuggestions, store: Prefs.store) private var showSuggestions = true

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Look")
                    Spacer()
                    LookRow(look: $newLook, apps: sampleApps)
                }
                Button("Use for All Folders") {
                    withAnimation(.brisk) { store.useLookForAll(newLook) }
                }
                .disabled(store.folders.isEmpty || store.folders.allSatisfy { $0.look == newLook })
                .accessibilityIdentifier("settings-look-all")
            } header: {
                Text("New Folders")
            } footer: {
                Text("Every folder you make starts with this look.")
                    .foregroundStyle(.secondary)
            }

            Section {
                // copy-lint: ignore caps - a switch row, in sentence case as System Settings writes them
                Toggle("Show suggestions", isOn: $showSuggestions)
                    .accessibilityIdentifier("settings-suggestions")
                Button("Show Hidden Suggestions") {
                    withAnimation(.brisk) { store.showHiddenSuggestions() }
                }
                .disabled(!showSuggestions || !store.hasHiddenSuggestions)
                .accessibilityIdentifier("settings-show-suggestions")
            } header: {
                Text("Suggestions")
            } footer: {
                Text("Suggestions you hide, and apps you remove from a folder, aren’t offered again.")
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPane()
        .onChanged(of: newLook) { Prefs.newFolderLook = newLook }
    }

    /// Something to show in the look's swatches: your first folder's apps, or a few everyone has.
    private var sampleApps: [URL] {
        store.folders.first { !$0.apps.isEmpty }?.appURLs
            ?? ["Notes", "Calendar", "Music", "Maps"].map { URL(fileURLWithPath: "/System/Applications/\($0).app") }
    }
}

/// Your folders in the menu bar: all in or out, the icon, the size of the apps, and login.
private struct MenuBarSettings: View {
    @EnvironmentObject private var store: Store
    @AppStorage(Prefs.menuBarIcon, store: Prefs.store) private var menuBarIcon = MenuBarIcon.buddy
    @AppStorage(Prefs.launcherSize, store: Prefs.store) private var launcherSize = LauncherSize.medium
    @State private var openAtLogin = LoginItem.isOn
    @State private var loginProblem: String?

    var body: some View {
        Form {
            Section {
                Toggle("Show folders in the menu bar", isOn: Binding(  // copy-lint: ignore caps - macOS settings rows use sentence case, as System Settings does
                    get: { store.folders.contains(where: \.inMenuBar) },
                    set: { on in withAnimation(.brisk) { store.showAllInMenuBar(on) } }))
                    .disabled(store.folders.isEmpty)
                    .accessibilityIdentifier("settings-menu-bar")
                Picker("Icon", selection: $menuBarIcon) {
                    ForEach(MenuBarIcon.allCases) { icon in
                        icon.image
                            .accessibilityLabel(icon.title)
                            .help(icon.title)
                            .tag(icon)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings-menu-bar-icon")
                Picker("App size", selection: $launcherSize) {  // copy-lint: ignore caps - macOS settings rows use sentence case, as System Settings does
                    ForEach(LauncherSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings-launcher-size")
                if LoginItem.isAvailable {
                    Toggle("Open at login", isOn: $openAtLogin)  // copy-lint: ignore caps - macOS settings rows use sentence case, as System Settings does
                        .accessibilityIdentifier("settings-login")
                }
            } footer: {
                Text(loginProblem ?? "Each folder has its own Show in menu bar switch. Dock Buddy stays in the menu bar after you close its window.")  // copy-lint: ignore length - two facts the menu bar changes, said once here
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPane()
        .onChanged(of: openAtLogin) {
            guard openAtLogin != LoginItem.isOn else { return }
            loginProblem = LoginItem.set(openAtLogin)
            openAtLogin = LoginItem.isOn
        }
    }
}

private extension View {
    /// One width for every pane, and each pane's own height, so the window fits it.
    func settingsPane() -> some View {
        formStyle(.grouped)
            .frame(width: 480)
            .fixedSize()
    }
}

/// Dock Buddy as a login item, so the menu bar launcher is there after a restart.
@MainActor
enum LoginItem {
    /// Only the installed app can open at login; a test run can't.
    static var isAvailable: Bool { TestMode.dir == nil && Bundle.main.bundleIdentifier != nil }
    static var isOn: Bool { isAvailable && SMAppService.mainApp.status == .enabled }

    /// Turns it on or off. Returns what to tell you if macOS said no.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return SMAppService.mainApp.status == .requiresApproval
                ? "Allow Dock Buddy in System Settings > General > Login Items." : nil
        } catch {
            return "Couldn’t change the login item. \(error.localizedDescription)"
        }
    }
}

/// Restoring replaces the whole Dock and can't be undone, so it asks first.
@MainActor private func confirmRestore(losingEdits: Bool) -> Bool {
    let alert = NSAlert()
    alert.messageText = "Restore the previous Dock?"
    alert.informativeText = "Your Dock goes back to how it was before its last update."
        + (losingEdits ? " Changes you haven’t applied are lost." : "")
    alert.addButton(withTitle: "Restore")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
}

/// The whole privacy policy. Kept in the app as well as at the App Store link (5.1.1(i)); the
/// same text is in Documentation/PRIVACY.md.
@MainActor private func showPrivacyPolicy() {
    let alert = NSAlert()
    alert.messageText = "Dock Buddy Collects No Data"
    #if DIRECT   // the downloaded edition checks GitHub for updates (Settings → General → Updates)
    alert.informativeText = "No account, no analytics and no ads. Your folders and settings stay on this Mac and are never shared. It goes online only to check for updates, which you can turn off in Settings."  // copy-lint: ignore length - the privacy policy, in full (5.1.1(i))
    #else
    alert.informativeText = "No account, no analytics, no ads, and no internet connection. Your folders and settings stay on this Mac and are never shared."
    #endif
    alert.addButton(withTitle: "Done")
    alert.runModal()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The app's one store, made before the first window. The app's menus watch it too.
    static let store = Store(canAutoApply: true)
    var store: Store { Self.store }
    /// Set when macOS started Dock Buddy to open an app from a Dock folder: no window then.
    private var startedToOpenApps = false
    private var launched = false
    /// Apps from Dock folders that are still opening. Dock Buddy doesn't quit under them.
    private var opening = 0
    private var appearance: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DIRECT
        // Not when Dock Buddy was only started to open an app from a Dock folder: it quits a
        // moment later, and a check cut short would still count as today's.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !self.startedToOpenApps else { return }
            Updates.start()
        }
        #endif
        store.afterLoad = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.quitIfUnreachable() } }
        }
        #if DEBUG   // test mode can pin light or dark; not in the app you ship (2.5.19)
        if TestMode.dir != nil, let look = ProcessInfo.processInfo.environment["DOCKBUDDY_APPEARANCE"] {
            NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua)
        }
        #endif
        // The menu bar's icons are drawn before its first click.
        IconCache.shared.warm(store.menuBarFolders.flatMap(\.appURLs), pixels: 128)
        // Icons follow light and dark: the app's own, and the apps' icons in your Dock folders.
        store.updateOpeners()
        appearance = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in
                IconCache.shared.appearanceChanged()
                self?.store.updateOpeners()
            }
        }
        // With folders in the menu bar, Dock Buddy keeps running there after its window closes,
        // without an icon of its own in the Dock. Opening a window brings the icon back.
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if !self.hasAppWindow { IconCache.shared.trim(above: 128) }   // only the window draws them large
                    self.leaveDockIfWindowless()
                }
            }
        }
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, let window, self.isAppWindow(window) else { return }
                self.returnToDock()
            }
        }
        // Opened at login: straight to the menu bar, no window.
        if Self.openedAtLogin, !store.menuBarFolders.isEmpty {
            DispatchQueue.main.async { self.closeWindows() }
        }
        launched = true
        if startedToOpenApps {
            DispatchQueue.main.async {
                self.closeWindows()   // in case SwiftUI showed it again
                self.leaveDockIfWindowless()
                self.finishOpening()
            }
        }
    }

    private func closeWindows() {
        for window in NSApp.windows where isAppWindow(window) { window.close() }
    }

    /// Without a folder in the menu bar there's nothing left to click, so closing the window quits,
    /// once any app it's opening is open.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        store.menuBarFolders.isEmpty && opening == 0 && !startedToOpenApps
    }

    /// An old opener clicked in a Dock folder (`AppOpener`, 1.2 and before; shortcuts open
    /// without Dock Buddy, and old openers are swapped for them at launch): open it. When that's what started Dock
    /// Buddy, its window closes before it's drawn: SwiftUI has shown it by now.
    func application(_ application: NSApplication, open urls: [URL]) {
        for file in urls where AppOpener.isOld(file) {
            opening += 1
            AppOpener.open(file) { [weak self] in
                guard let self else { return }
                self.opening -= 1
                self.finishOpening()
            }
        }
        if !launched, opening > 0 {
            startedToOpenApps = true
            closeWindows()
        }
    }

    /// Started only to open an app, Dock Buddy quits once it's open, unless it lives in the menu
    /// bar or you've opened its window since.
    private func finishOpening() {
        guard launched, startedToOpenApps, opening == 0 else { return }
        startedToOpenApps = false
        if store.menuBarFolders.isEmpty, !hasAppWindow {
            NSApp.terminate(nil)
            return
        }
        #if DIRECT
        Updates.start()   // staying after all, in the menu bar or with a window
        #endif
    }

    /// Opening the app again while it lives in the menu bar brings its window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        returnToDock()
        return true
    }

    /// The app's own windows (the main one and Settings), not the launcher's panel or an alert.
    private func isAppWindow(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && !(window is NSPanel) && window.sheetParent == nil
    }

    /// One of the app's own windows is open, or minimized in the Dock.
    private var hasAppWindow: Bool {
        NSApp.windows.contains { ($0.isVisible || $0.isMiniaturized) && isAppWindow($0) }
    }

    /// With its last folder out of the menu bar while no window is open, Dock Buddy would keep
    /// running with no icon anywhere and no way to reach it. It quits instead, as it does when
    /// its last window closes.
    private func quitIfUnreachable() {
        guard launched, NSApp.activationPolicy() == .accessory, store.menuBarFolders.isEmpty,
              opening == 0, !startedToOpenApps, !hasAppWindow else { return }
        NSApp.terminate(nil)
    }

    /// With its menu bar icon gone and no window open, Dock Buddy would keep running with no
    /// way to reach it. Bring its window back instead.
    func showWindowIfUnreachable() {
        guard store.menuBarFolders.isEmpty, !hasAppWindow else { return }
        reopenWindow()
    }

    private func leaveDockIfWindowless() {
        guard !store.menuBarFolders.isEmpty, NSApp.activationPolicy() == .regular, !hasAppWindow else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    private func returnToDock() {
        guard NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activateNow()
    }

    /// True when macOS started the app as a login item.
    private static var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Edits you haven't applied are never dropped without asking.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.dropUnfilledFolders(keeping: nil)   // a new folder never filled isn't a change to apply
        guard store.hasChanges, !store.onboarding else { return .terminateNow }   // onboarding's picks aren't yours yet
        if store.autoApply {   // they were about to apply anyway
            store.apply(quietly: true)
            if store.errorMessage == nil { return .terminateNow }
            reopenWindow()
            return .terminateCancel
        }
        returnToDock()   // the question needs to come to the front
        let alert = NSAlert()
        alert.messageText = "Apply your changes to the Dock?"
        alert.informativeText = "If you quit without applying, your changes are lost."
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Don’t Apply")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            store.apply()
            if store.errorMessage == nil { return .terminateNow }
        case .alertSecondButtonReturn:
            return .terminateNow
        default:
            break
        }
        reopenWindow()   // the window may already be closed; bring it back
        return .terminateCancel
    }

    /// Icons for apps added a moment ago are still being drawn off the main thread. Wait for
    /// them, or those apps would sit in their Dock folder with blank icons.
    func applicationWillTerminate(_ notification: Notification) {
        AppOpener.finishIcons()
    }

    private func reopenWindow() {
        returnToDock()
        store.reopenWindow?()
    }
}
