# Developing Dock Buddy

How the app works inside, how to build it, and what keeps it fast. To use the app, see the [README](../README.md) and the [guide](GUIDE.md).

## How it works

Each folder is a real folder in `~/Dock Folders/<name>` holding a shortcut for each app (`AppOpener`): a file location (`<name>.fileloc`, the extension hidden), macOS's own kind of shortcut, wearing the app's icon. Clicking it in the Dock has macOS open the app directly; Dock Buddy isn't involved. Symlinks and aliases would too, but macOS draws an arrow on every one in a Dock folder. The apps never move, so updates keep working. Apply:
1. syncs those files and renders the iOS-style icon (`FolderTileView` → `NSWorkspace.setIcon`). The icon is only written when it would look different: a new folder, another look, other apps among the first nine, or a switch between light and dark,
2. backs up the Dock to `~/Library/Application Support/Dock Folders/Backups/` (newest 30 kept),
3. writes `persistent-apps` / `persistent-others` in `com.apple.dock` and restarts the Dock. A change that only touches the menu bar (or a folder that isn't in the Dock) skips this step and the backup: the Dock is left alone.

Icons an app hides are remembered in `~/Dock Folders/.dockfolders.json`, and `~/Dock Folders/.dockorder.json` keeps the order of all your apps (hidden ones too, following your own rearranging), so a returning app goes back after the nearest app to its left. With no edits, Apply's plan is your Dock exactly; only what you changed moves.

Safety rules Apply follows, each covered by a test in `Tests/DockBuddyTests`:

- A Dock that can't be read is never written, and isn't treated as an empty one.
- What a folder hides is remembered on disk before anything is hidden, and the Dock is backed up before it changes. If either can't be done, nothing changes.
- An app leaves the Dock only when a folder you can open holds it. Two copies of one app (Xcode and Xcode-beta share an identifier) are two icons.
- A folder deleted or renamed in Finder is noticed on the next read: its apps come back to the Dock, and a rename keeps what the folder was hiding.

## Build

```sh
./build.sh            # build/Dock Buddy.app (compiles the icon with actool)
./build.sh --install  # and copy to /Applications
./build.sh --testflight  # archive the store edition with Xcode, sign it and upload it to TestFlight
./build.sh --dmg      # build/Dock-Buddy.dmg (Apple silicon) and Dock-Buddy-Intel.dmg: the edition people download, signed and notarized
./build.sh --release  # publish it as a GitHub release, with the signed feed every copy checks for updates
swift test            # plan tests on a made-up Dock, incl. a random-edit test; your Dock is never read or written
```

Releasing a new version, step by step: [RELEASING.md](RELEASING.md). Launch checklist: [LAUNCH.md](LAUNCH.md).

The downloaded edition (Xcode target `DockBuddyDirect`) updates itself with [Sparkle](https://sparkle-project.org): once a day it reads `appcast.xml` from the latest release, and installs only updates signed with the key in `Resources/Updates.plist`. Settings → General → Updates turns it off. The Mac App Store edition and plain `./build.sh` copies have no updater.

### Mac App Store edition

```sh
./build.sh --store    # build/store/Dock Buddy.app, signed with the App Sandbox
```

The same code, sandboxed. In the sandbox an app can't read or write the Dock's settings or restart the Dock, so this edition asks you once to install a helper: a short script saved to `~/Library/Application Scripts/<bundle id>/`, which macOS lets a sandboxed app run outside the sandbox (`NSUserUnixTask`). With it every feature works as above. Without it the app still makes folders and opens them from the menu bar, and you can drag a folder to the Dock yourself. Folders and backups live in the app's container. Signing, upload and review notes: [APP_STORE.md](APP_STORE.md).

Test mode runs a debug build against a copy of your Dock, so nothing real changes:

```sh
DOCKBUDDY_SANDBOX=/tmp/db-test DOCKBUDDY_APPEARANCE=dark swift run DockBuddy
```

The Dock settings, folders and backups all go in that folder, the Dock is never restarted, and settings (including whether onboarding is done) live in their own `local.dockbuddy.test` domain. `DOCKBUDDY_APPEARANCE` (`light` or `dark`) works only in test mode. Test mode is compiled out of release builds (`./build.sh`), so the app that ships has no hidden switch (App Review guideline 2.5.19).

## Speed and memory

- App icons are drawn off the main thread and kept (`IconCache`). A view shows an empty square and fills in when its icon arrives; the menu bar folders' icons are drawn at launch.
- Every installed app's kind and last use (Spotlight) are read off the main thread at launch, at most every 10 minutes after (about 55 ms for 90 apps); each app's Info.plist is read once. Suggestions then take about 0.3 ms.
- The app checks for changes every 2 seconds only while it's the front app; with another app in front nothing runs. Each check compares a few file dates (about 0.01 ms) and reads the Dock and `~/Dock Folders`, off the main thread, only when one moved. It reloads only when the Dock or the folders really changed.
- The pointer moves only Buddy's eyes: the welcome pages under it aren't redrawn (`Gaze`, `WatchingBuddy`).
- Apply writes a folder's icon only when it would look different, and backs up the Dock only when the Dock changes. One Dock read serves both the plan and the backup.
- Icons on disk are as large as they're ever shown: a folder's icon is 512 px (the size `NSWorkspace.setIcon` makes), each app in a folder 256 px. About 90 KB an app, not 260 KB.
- The binary is stripped and built for size (`-Osize`, dead code stripped): about 3 MB for Apple silicon and Intel together. Each download holds one of them (about 1.7 MB) and a thinned Sparkle: 4.3 MB installed.
- It runs on macOS 13 and later. APIs from later macOS go through `Compat.swift`, never inline.

Icon: `Resources/AppIcon.icon`, an Icon Composer document (SVG layers: tucked apps, body, eyes). Open it in Icon Composer to edit; macOS 26 renders its Liquid Glass, dark, clear and tinted looks.

Files: `Store.swift` (state, the Apply plan, suggestions), `AppGroups.swift` (each app's kind, and the catalog of installed apps), `Dock.swift` (Dock prefs, folders on disk), `FolderTile.swift` (the icon), `ContentView.swift`, `DockBand.swift`, `AppPicker.swift`, `Onboarding.swift`, `LookPicker.swift` (looks and the color pad), `Launcher.swift` (the menu bar panel and its icon), `Helper.swift` (the Mac App Store edition's helper and its setup card), `Buddy.swift` (the character), `Feedback.swift` (settings keys, sounds and taps), `Updates.swift` (the downloaded edition's updater). Copy rules: [WORDS.md](WORDS.md), lint with `.copy-lint.json`; design lint with `.design-lint.json`.
