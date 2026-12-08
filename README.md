<img src="Documentation/AppIcon.png" width="96" alt="Dock Buddy icon">

# Dock Buddy

Folders for your Mac's Dock. Tuck your apps into folders and give your Dock room to breathe.

### [⬇ Download Dock Buddy for Mac](https://github.com/zaltaie/dock-buddy/releases/latest/download/Dock-Buddy.dmg)

Free. macOS 26 or later, Apple silicon and Intel. Signed and notarized by Apple. Collects no data.

Website: **[dock-buddy.pages.dev](https://dock-buddy.pages.dev)** · [Support](https://dock-buddy.pages.dev/support) · [Privacy](https://dock-buddy.pages.dev/privacy)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Screenshot-dark.png">
  <img src="Documentation/Screenshot-light.png" alt="Dock Buddy: a Work folder with Calendar, Freeform, Journal, Notes and Reminders, and a big preview of the Dock with seven folders at the bottom of the window">
</picture>

## Install

1. Click **Download Dock Buddy for Mac** above.
2. Open **Dock-Buddy.dmg** from your Downloads and drag **Dock Buddy** onto the **Applications** folder.

   <img src="Documentation/DMG-window.png" width="530" alt="The Dock Buddy disk's window: the app on the left, an arrow, and the Applications folder on the right, on orange, with the words Drag Dock Buddy to Applications">

3. Open Dock Buddy from Applications (or Spotlight: ⌘Space, type "Dock Buddy").
4. Click **Continue** and choose how to tidy: By Kind, Fewer Folders or Keep Favorites. Leave out any folder you don't want, pick a look, then click **Apply**. Your Dock updates.

That's it. Click Buddy in the menu bar to open your folders from anywhere.

**To undo**, choose File → Restore Previous Dock. **To uninstall**, delete each folder in Dock Buddy (its apps go back to your Dock), quit Dock Buddy, and move it from Applications to the Trash.

## Using it

- **Make a folder**: drag one app onto another in the Dock at the bottom of the window, or click New Folder (⌘N).
- **Add apps**: drag them in from Finder or the Dock, or click Add Apps (⇧⌘A). **Take one out**: drag it onto the Dock below, or right-click it → Remove from Folder.
- **Change a folder's look**: click its big icon, or pick a color under Look.
- **Light or dark Dock preview**: click the round button at the right end of the Dock, or right-click the Dock.
- **Changed your mind?** Edit → Undo takes back any change, even after your Dock updated.

## Everything it does

- **A welcome that tidies your own Dock**: meet Buddy, choose one of three ways to tidy the apps already in your Dock (By Kind, Fewer Folders, Keep Favorites) and see each in the Dock below, leave out any folder, pick a look, apply. Not Now changes nothing. Help → Show Welcome runs it again.
- **In the menu bar too**: click Buddy in the menu bar for your folders, four across like an iOS Home Screen. Click one and it opens as an iOS folder does: its name over a rounded sheet in the folder's own look, apps three across, nine to a page (swipe, or click a dot, for the next). Or type a few letters and press Return. Each folder has Show in Dock and Show in menu bar, so a folder can live in either or both; a menu-bar-only folder still hides its apps' Dock icons. With a folder in the menu bar, Dock Buddy keeps running there (without a Dock icon of its own) after you close its window. Settings → Menu Bar: every folder in or out, the icon (Buddy, Grid, Folder), app size, Open at login.
- **Your Dock, big,** at the bottom of the window, drawn from the Dock's own settings on a plain background: Automatic (follows light and dark mode), Light or Dark. Change it with the round button at the Dock's right edge, by right-clicking the band, or in Settings → General → Dock Preview. It previews every edit before you apply it.
- **Drop an app on another** in that Dock to make a folder (named by category, as iOS does). Drop apps on a folder to add them. Right-click an app for New Folder or Add to Folder.
- **Edit a folder**: name, apps (drag from Finder or the Dock, or Add Apps, ⇧⌘A, which lists apps of the folder's kind first; drag one out onto the Dock below to take it out; right-click → Move to Folder for another folder or a new one), short names (right-click → Rename), Folder or Stack, a look (Glass, Paper, Graphite, five colors, Your Colors on a color pad with grain, or Surprise Me), Grid/Fan/List, show in Dock, show in menu bar, hide the apps' own Dock icons. Settings → Folders → New Folders sets the look every new folder starts with, and Use for All Folders gives it to the ones you have. An app lives in one folder, as on iOS: adding it to another moves it. A folder goes when its last app does (Edit → Undo brings it back), and a New Folder you leave without adding an app goes when you select something else.
- **Your Dock updates by itself** a moment after each change (a folder name waits for a pause in your typing). Turn it off in Settings → General → Apply changes automatically: then **Apply** (⌘S) writes it all, **Revert** drops unapplied edits, an orange dot marks each folder that has them, and quitting asks first. **Edit → Undo** takes back any edit, applied or not. **File → Restore Previous Dock** asks, then puts the Dock back as it was before its last update (each use steps one further back).
- **Suggestions**: your apps grouped by kind (Web, Social, Productivity, Creativity, Developer Tools…), in the sidebar (click Suggestions to fold it away); **Tidy Up Dock** makes them all. A group starts from your Dock and fills up to one page with apps you opened in the last month that aren’t in the Dock (“2 in your Dock, 3 you use”). One app is enough when you already have a folder of that kind, found by its name (“Code” counts as Developer Tools) or by what’s in it, so a folder you named “Friends” still gets your new chat app. Right-click a suggestion to Hide Suggestion; an app you remove from a folder isn't offered again either. **Show Hidden Suggestions** (File menu or Settings) brings them all back, and Edit → Undo takes back a hide.
- **Right-click a folder** in the sidebar or the Dock below for Show in Dock, Show in menu bar and Delete Folder. Add Apps says which apps are in another folder (adding them moves them).
- A pop when you make a folder and a chime when your Dock updates (Settings → General → Play sounds).
- The sidebar lists folders in their Dock order. Frosted tiles follow light and dark mode.

## How it works

Each folder is a real folder in `~/Dock Folders/<name>` holding a small file for each app (`AppOpener`). It wears the app's icon, and clicking it in the Dock has Dock Buddy open the app. Links would open the app without Dock Buddy, but macOS draws an arrow on every link in a Dock folder. The apps never move, so updates keep working. Apply:
1. syncs those files and renders the iOS-style icon (`FolderTileView` → `NSWorkspace.setIcon`). The icon is only written when it would look different: a new folder, another look, other apps among the first nine, or a switch between light and dark,
2. backs up the Dock to `~/Library/Application Support/Dock Folders/Backups/` (newest 30 kept),
3. writes `persistent-apps` / `persistent-others` in `com.apple.dock` and restarts the Dock. A change that only touches the menu bar (or a folder that isn't in the Dock) skips this step and the backup: the Dock is left alone.

Icons an app hides are remembered in `~/Dock Folders/.dockfolders.json`, and `~/Dock Folders/.dockorder.json` keeps the order of all your apps (hidden ones too, following your own rearranging), so a returning app goes back after the nearest app to its left. With no edits, Apply's plan is your Dock exactly; only what you changed moves.

## Build

```sh
./build.sh            # build/Dock Buddy.app (compiles the icon with actool)
./build.sh --install  # and copy to /Applications
./build.sh --testflight  # archive the store edition with Xcode, sign it and upload it to TestFlight
./build.sh --dmg      # build/Dock-Buddy.dmg: the edition people download, Developer ID signed and notarized
./build.sh --release  # publish it as a GitHub release, with the signed feed every copy checks for updates
swift test            # plan tests on a made-up Dock, incl. a random-edit test; your Dock is never read or written
```

Releasing a new version, step by step: `Documentation/RELEASING.md`. Launch checklist: `Documentation/LAUNCH.md`.

The downloaded edition (Xcode target `DockBuddyDirect`) updates itself with [Sparkle](https://sparkle-project.org): once a day it reads `appcast.xml` from the latest release, and installs only updates signed with the key in `Resources/Updates.plist`. Settings → General → Updates turns it off. The Mac App Store edition and plain `./build.sh` copies have no updater.

### Mac App Store edition

```sh
./build.sh --store    # build/store/Dock Buddy.app, signed with the App Sandbox
```

The same code, sandboxed. In the sandbox an app can't read or write the Dock's settings or restart the Dock, so this edition asks you once to install a helper: a short script saved to `~/Library/Application Scripts/<bundle id>/`, which macOS lets a sandboxed app run outside the sandbox (`NSUserUnixTask`). With it every feature works as above. Without it the app still makes folders and opens them from the menu bar, and you can drag a folder to the Dock yourself. Folders and backups live in the app's container. Signing, upload and review notes: `Documentation/APP_STORE.md`.

Test mode runs a debug build against a copy of your Dock, so nothing real changes:

```sh
DOCKBUDDY_SANDBOX=/tmp/db-test DOCKBUDDY_APPEARANCE=dark swift run DockBuddy
```

The Dock settings, folders and backups all go in that folder, the Dock is never restarted, and settings (including whether onboarding is done) live in their own `local.dockbuddy.test` domain. `DOCKBUDDY_APPEARANCE` (`light` or `dark`) works only in test mode. Test mode is compiled out of release builds (`./build.sh`), so the app that ships has no hidden switch (App Review guideline 2.5.19).

## Speed

- App icons are drawn off the main thread and kept (`IconCache`). A view shows an empty square and fills in when its icon arrives; the menu bar folders' icons are drawn at launch.
- Every installed app's kind and last use (Spotlight) are read off the main thread at launch, at most every 10 minutes after (about 55 ms for 90 apps); each app's Info.plist is read once. Suggestions then take about 0.3 ms.
- The app checks for changes every 2 seconds only while it's the front app; with another app in front nothing runs. Each check compares a few file dates (about 0.01 ms) and reads the Dock and `~/Dock Folders`, off the main thread, only when one moved. It reloads only when the Dock or the folders really changed.
- The pointer moves only Buddy's eyes: the welcome pages under it aren't redrawn (`Gaze`, `WatchingBuddy`).
- Apply writes a folder's icon only when it would look different, and backs up the Dock only when the Dock changes. One Dock read serves both the plan and the backup.
- Icons on disk are as large as they're ever shown: a folder's icon is 512 px (the size `NSWorkspace.setIcon` makes), each app in a folder 256 px. About 90 KB an app, not 260 KB.
- The binary is stripped and built for size (`-Osize`, dead code stripped): about 3 MB for Apple silicon and Intel together.

Icon: `Resources/AppIcon.icon`, an Icon Composer document (SVG layers: tucked apps, body, eyes). Open it in Icon Composer to edit; macOS 26 renders its Liquid Glass, dark, clear and tinted looks.

Files: `Store.swift` (state, the Apply plan, suggestions), `AppGroups.swift` (each app's kind, and the catalog of installed apps), `Dock.swift` (Dock prefs, folders on disk), `FolderTile.swift` (the icon), `ContentView.swift`, `DockBand.swift`, `AppPicker.swift`, `Onboarding.swift`, `LookPicker.swift` (looks and the color pad), `Launcher.swift` (the menu bar panel and its icon), `Helper.swift` (the Mac App Store edition's helper and its setup card), `Buddy.swift` (the character), `Feedback.swift` (settings keys, sounds and taps), `Updates.swift` (the downloaded edition's updater). Copy rules: `Documentation/WORDS.md`, lint with `.copy-lint.json`; design lint with `.design-lint.json`.
