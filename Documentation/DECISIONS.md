# Decisions

## 2026-12-09: Intel Macs back to Ventura, and a download for each kind of Mac

The owner: "implement intel mac support since my macbook is older, i want it to be set up performance matches and speed, and lightwight", then "i got m4 mac mini with silicon, so i want two downloads and set ups". Their MacBook is Intel on macOS 13 Ventura.

- **macOS 13 or later**, down from 26. Everything newer goes through one file, `Sources/DockBuddy/Compat.swift`, which takes the newer API when it's there, so macOS 26 looks and works as before. Before 26: frosted materials for Liquid Glass, and a flat tint for the Dock preview's glass (nothing behind it to blur). Before 14 or 15: arrow keys in the menu bar search, Space in Add Apps, the Suggestions header's hide button and paged swiping in an open folder are left out; each has another way.
- **ObservableObject, not @Observable** (macOS 14). Redraws stay narrow by hand: the welcome writes the pointer to `Gaze` without watching it; only `WatchingBuddy` does. An `AppIcon` redraws only while its icon is on its way, or when the look changes.
- **Two downloads**, each with only its Mac's code: `Dock-Buddy.dmg` for Apple silicon (the name every link already uses) and `Dock-Buddy-Intel.dmg`. About 4.3 MB installed each, down from 7.1 MB for both in one. Sparkle is thinned too (project.yml). The website's Download button stays Apple silicon; `/download/intel` is the Intel one.
- **One update feed for both.** Its Apple silicon item comes first with `hardwareRequirements arm64`; Sparkle skips it on Intel and, between items of one version, takes the first. So copies from before the split go to the right one, and the feed URL in the app doesn't change.
- **The Mac App Store edition stays one app for both** (the store has no per-chip listing).

## 2026-12-07: No arrows on apps in a Dock folder

The owner: "can you improve icon when in folder remove tiny icon top right saying itll open, so it looks more seamless and clean".

The small curved arrow was macOS's link badge: each folder held symlinks to its apps, and macOS draws the badge on every symlink and Finder alias. A custom icon on an alias didn't remove it (tested). Only a plain file with its own icon shows clean. Options: keep the links (the arrow stays; folders work without Dock Buddy), or Dock Buddy's own files. The owner picked **open through Dock Buddy**.

- **Each app in a folder is an opener** (`AppOpener`): a small file wearing the app's icon, with the app's path and bundle ID inside as JSON. Clicking it in the Dock opens it with Dock Buddy, which opens the app. An app that moved is found again by its bundle ID.
- **No extension**, so the Dock shows the plain name even with "Show all filename extensions" on. The type code `DBap` marks the file as Dock Buddy's (`com.zaltaie.dockbuddy.app-opener` in Info.plist; Finder calls it "Dock Buddy App Link"). A name with a dot gets a hidden `.dockbuddyapp` extension too, or macOS would read what follows the dot as the type.
- **Icons**: the app's icon at 512 px in the current light or dark look, written off the main thread (about 0.1 s each). Redrawn when the Mac switches between light and dark while Dock Buddy is running. They don't follow the Tinted or Clear icon styles.
- **Links from before are swapped for openers** when Dock Buddy starts. A real app kept in a folder is never touched.
- **Started only to open an app, Dock Buddy shows no window.** SwiftUI shows the main window before the open arrives, so it's closed before it's drawn. Dock Buddy then stays in the menu bar if a folder is there, and quits otherwise. Measured with Calculator in test mode: 1.35 s opened directly, 1.43 s through a running Dock Buddy, 1.73 s when Dock Buddy also had to start (debug build).
- **Costs, accepted:** folders stop opening apps if Dock Buddy is deleted (the uninstall steps delete the folders first); dragging an app out of a Dock folder gives you the opener, not the app.
- Tests: `openersStandForTheirApps`, `syncSwapsLinksForOpeners`, `syncAddsRenamesAndRemovesOpeners`.

## 2026-12-07: The website moves to Cloudflare Pages

The owner: "create a Cloudflare-hosted website that uses my GitHub for source and deployment … a dock that starts messy and full, then gets organized as the user scrolls … use real mac icons from my computer … make it better and simpler, focus on making it as simple to understand". Asked which site is the official one, the owner chose Cloudflare.

- **https://dock-buddy.pages.dev**, source in `website/public`, published by GitHub Actions (`.github/workflows/website.yml`) on every push to `main` that touches `website/`; pull requests get a preview address. No build step: plain HTML, CSS and one script. How to change it: `website/README.md`.
- **One page, five parts:** a scroll story (a full Dock of 24 apps sorts itself into Social, Productivity, Entertainment and Utilities while a big counter falls from 24 to 7, then Productivity opens), How it works in three steps with the real window, Safe to try (undo, apps stay put, no data), eight questions, and one orange Download band. Privacy and Support are their own pages because App Store Connect needs their addresses.
- **Real icons, Apple's apps only**, rendered from macOS 26 in light and dark (`website/tools/icons.sh`), so the page matches the viewer's mode and no other company's logo is published. Books and Phone are left out: their icon files draw badly in light mode.
- **Short links in `_redirects`**: `/download` (the DMG on the latest GitHub release, the same URL the README uses), `/issues`, `/github`, and `/app-store` ready to switch on. Change a target there and every button follows.
- **The GitHub Pages addresses forward** (`docs/` holds three forwarding pages and `og.png`), so old links, the earlier App Store Connect URLs and link previews keep working. App Store Connect's Support and Privacy Policy URLs now point at the new site; the Marketing URL stays empty, as decided with the store listing.
- **Keeps the privacy promise:** no cookies, analytics or trackers, nothing loaded from other hosts (the Archivo font is self-hosted), a strict Content Security Policy in `_headers`. The privacy policy says the site is hosted by Cloudflare.
- **A classic Pages project**, created with `wrangler pages project create --force`, so it keeps the `pages.dev` address; current Wrangler would otherwise make a Worker.

## 2026-12-07: The downloaded edition updates itself

The owner: "implement and set it up, so its easy to set up, create all steps, what else have i missed for a public launch".

- **Sparkle 2.10.1, in its own target.** `DockBuddyDirect` (project.yml) is the downloaded edition: no App Sandbox, Sparkle linked, `DIRECT` set. `DockBuddy` stays the Mac App Store edition with no updater, because App Review 2.4.5(vii) says store apps "must use the Mac App Store to distribute updates". Plain `swift build` / `./build.sh` copies have none either.
- **The feed is a release asset**, not a website: `releases/latest/download/appcast.xml`, one item, written and signed by `./build.sh --release`, which also creates the release. One command publishes the DMG and tells every copy about it.
- **Checks once a day by default**, with no first-run question (one less thing to set up). Settings → Updates turns it off, and the privacy policy says what the check sends: nothing about you; GitHub sees the IP address and the app's version.
- **The update key** is EdDSA, made on this Mac, in the login keychain under `dock-buddy`. Backing it up is step one in `RELEASING.md`.
- **A website on GitHub Pages** (`docs/`): the download page, the privacy policy and support, for sharing and for App Store Connect's privacy and support URLs. No analytics, no fonts or scripts from elsewhere, so the site keeps the app's privacy promise.

## 2026-12-07: A public download

The owner: "set it up to be public and viewable, easy download link and instructions".

- **Public on GitHub** (github.com/zaltaie/dock-buddy). The README opens with one Download link that always points at the latest release's `Dock-Buddy.dmg`, a screenshot that follows the reader's light or dark mode, and four install steps, then how to undo and uninstall.
- **The download is the full edition**: no App Sandbox and no helper, signed with Developer ID and notarized by Apple, so it opens without a warning (`./build.sh --dmg`). The Mac App Store edition stays for TestFlight and the store. Both use `com.zaltaie.dockbuddy`.
- **Screenshots use a demo Dock** of Apple's own apps in test mode, so no one's own Dock is published.
- **No license file yet**: all rights reserved until the owner picks one.

## 2026-12-07: A plain background behind the Dock preview, and TestFlight

The owner: "remove the gradient from below, just display it as is, with dark or light background, set it so easy to customize … build it and set it up so its built within my apple connect so i can test it out".

- **No wallpaper, no fade.** The Dock preview sits on a plain, opaque surface with a hairline on top, so it reads as the Dock "as is". The desktop-picture code (dynamic wallpaper frames, the sun position) is gone, and with it a 50 ms decode on every return to the app.
- **Automatic, Light or Dark** (`DockBackground`): Automatic follows the window; Light and Dark hold whatever the system look is, and the Dock's glass, the Live pill and the hover names follow the band, not the window. Three ways to change it, none more than two clicks: the round button at the Dock's trailing edge, right-clicking the band, and Settings → Dock Preview.
- **Dragging the menu bar icon away does one thing**: every folder leaves the menu bar, applied at once. With Apply changes automatically off, your other edits keep waiting for Apply instead of being applied with it. If the window was closed too, it comes back, so the app is never running with no way to reach it.
- **Fixes from a review the same day:** Undo no longer clears two seconds after Apply (the restarted Dock gives its tiles new GUIDs; changes are now compared by what the Dock shows), and the preview no longer redraws every icon then. A welcome closed halfway leaves no picks to apply later. File menu commands are off during the welcome and while the main window is closed. Restore Previous Dock turns off hiding for apps the old Dock shows again. Add Apps keeps ticked Suggested apps while you search. The menu bar search scrolls with ↑ and ↓. Show in Dock on a folder's menu waits for the helper.
- **TestFlight from one command.** `./build.sh --testflight` archives with Xcode (`project.yml`, XcodeGen) and uploads. Bundle ID `com.zaltaie.dockbuddy`; the plain `./build.sh` keeps `local.dockbuddy`, so the copy already installed keeps its settings. The version lives in `Resources/Version.xcconfig` only.

## 2026-12-07: Easier adding, moving and removing; empty folders go

The owner: "improve the adding updating removing, if folder is empty remove, make it so easy and convenient to modify".

- **A folder goes with its last app**, as on iOS: taken out, dragged out, or moved to another folder. Its hidden apps come back to the Dock; Edit → Undo brings the folder back. Folders that were never filled are the exception: a New Folder stays while it's selected (it's waiting for apps) and goes when you select something else, without an Undo step. Empty folders made outside the app are left alone.
- **Move to Folder** on an app's menu: any other folder, or a New Folder of its own named by its kind.
- **Drag out to take out**: an app dropped on the Dock preview (not on an app or folder, which keep their own drops) leaves its folder and isn't suggested straight back.
- **Add Apps from anywhere**: ⇧⌘A in the File menu and Add Apps… on a folder's menu, besides the + cell. The list opens with up to 8 Suggested apps of the folder's kind (Dock first, then most used), shown before the full list has loaded and hidden while searching.

## 2026-12-07: Smarter suggestions, from every app you have

The owner: "improve recommendation and folder discover by grouping app and setting up folders, based on all applications and current dock … smart and quick".

- **Groups, not App Store categories.** 14 broad kinds after the iOS App Library (`AppGroup`). The App Store category alone put Safari, Mail, Calendar and Excel all in Productivity and left about 1 app in 5 with none. Now: known bundle IDs first (Apple's apps and common ones), then families (`com.jetbrains.`, `com.adobe.`), then the App Store category, with whole words in the name refining the catch-all Productivity and Utilities. Unknown apps stay ungrouped, as before.
- **Past the Dock.** A group starts from the Dock and fills up to nine apps (one folder page) with apps opened in the last 30 days that aren't in the Dock, most used first (Spotlight's last-used date and use count). A group with nothing from the Dock needs three such apps. Menu bar helpers, URL handlers, installers and Dock Buddy itself are left out.
- **Folders you already have are found by name or contents.** Aliases ("Code", "Work", the old App Store names like "Social Networking"), or more than half the folder's apps of one kind. So a renamed folder still gets offered its kind's new apps.
- **Hide Suggestion remembers the kind**, so it still holds when the suggestion would go to a folder with another name. Hides saved under the old category names that match a group name still apply.
- **Quick.** The catalog scan runs off the main thread (135 ms cold, 55 ms warm on this Mac, 89 apps); each app's group is cached. `suggestions` stays a computed property: 0.27 ms on the real Dock and catalog, so no cache.

## 2026-12-06: Icon C "Buddy" and the name Dock Buddy

Options canvas: https://claude.ai/artifact/B463WxoLofZyVTdMPCZwgC

Icon (all four drawn as real Icon Composer icons, rendered in Default, Dark, Clear and Tinted):
- A. Glass folder: the iOS folder, frosted, four apps. Too close to Apple's Apps icon.
- B. Drop: an app dropping into the folder's empty spot. The spot is lost below 32 px.
- **C. Buddy (picked):** a chunky folder with two eyes, three apps tucked in behind it, on orange. Clear at 16 px; orange body in dark mode.
- D. Dock pop: a folder raised over a Dock shelf. Two shapes compete.

The owner: "i like c as buddy".

Name: **Dock Buddy** (picked) over Pouch, Berth, Foldaway and keeping Dock Folders. Checked against the Mac App Store and the web; ruled out as taken: Tuck, Cubby, Dockling, Cove, Stow, Corral, Caddy, DockState, FolderDock, Docket, DockPops, DockFoldy, Dockish.

Kept on purpose: `~/Dock Folders` and `~/Library/Application Support/Dock Folders/Backups` keep the old name, so existing Dock tiles and backups keep working.

## 2026-12-06: Looks after Arc, Buddy, sounds and Undo

- **Looks, not styles.** A row of named swatches (Glass, Paper, Graphite, then five colors), Your Colors on a pad (hue across, strong to soft down, up to two dots for a gradient), a Surprise Me dice and a grain slider. After Arc's theme picker: one row, not a settings page. Folders saved with the old `style` still read; both keys are written.
- **Buddy** (the icon's character) stars in the welcome and the done step: eyes follow the pointer, blinks, hops when clicked, happy eyes when your Dock updates. Still under Reduce Motion.
- **Sounds and taps for three moments only**: a pop when a folder is made, a chime when the Dock updates, an alignment tap while a dragged app is over a target. Settings → Play sounds.
- **Undo for every edit** (Edit → Undo), including after the change was applied: Undo puts the Dock back too.

## 2026-12-06: Onboarding in three steps, then automatic Apply

The owner: "create and build app onboarding … make it simple and improved, easy to follow to set up, auto apply, and minimize all required set ups".

- Three steps: Meet Dock Buddy → Your Dock, Tidied (your own Dock grouped by kind; click a folder to leave it out; pick a look; the Dock band below shows the result) → Your Dock Is Ready. No permissions, no settings, three clicks.
- With nothing to group, the middle step asks for a first folder by dragging in the Dock below.
- **Not Now changes nothing**: drafts are dropped. A folder you make yourself in the Dock band during onboarding is kept when you tick and untick picks.
- **Apply changes automatically is on by default.** The Dock updates 1.2 s after the last change; while you type a folder name it waits for a 3 s pause or for you to leave the field (a Mac text field keeps focus when you click elsewhere, so focus alone can't be the signal). An empty new folder waits until it has an app. Quitting applies what's waiting. Off: Apply and Revert come back and quitting asks.
- Help → Show Welcome runs it again (off while you have changes waiting).

## 2026-12-06: Hidden apps come back to their place

A random-edit test (thousands of edits over 300 seeds) found apps coming back in the wrong order after several folders were deleted. Fix: `~/Dock Folders/.dockorder.json` remembers the order of your apps, including the ones folders hide, and follows your own rearranging. A returning app goes after the nearest app to its left that's still in the Dock.

## 2026-12-06: Folders in the menu bar, and a look for new folders

The owner: "better designed easier and customizable, keepy ucrrent exisiting core features … create more cusotmization in mac … no need fock dock, maybe top bar option". Read as: keep the core, add ways to make it yours, and let folders live in the menu bar instead of the Dock.

- **A folder doesn't need the Dock.** Each folder has Show in Dock and Show in menu bar (both on for new and existing folders). The menu bar icon opens a panel: folders, then apps, plus search (type, Return). It shows what's applied, not the draft.
- **No global switch.** The menu bar icon is there while any folder is in the menu bar. Settings → Show folders in the menu bar turns them all on or off; dragging the icon out of the menu bar turns them all off. One source of truth, so a folder can't hide its apps somewhere you can't reach.
- **Hide follows reach.** A folder hides its apps' Dock icons while it's in the Dock or the menu bar. In neither, the apps come back. A folder saved before this that wasn't in the Dock was hiding nothing, and still isn't.
- **Closing the window no longer quits** while a folder is in the menu bar: the app stays there and leaves the Dock. With nothing in the menu bar it quits as before.
- **A menu bar change doesn't restart the Dock** or make a backup. Only a tile that moves or a Dock folder that looks different does.
- ~~**Symbol** on the tile in place of the small apps.~~ Removed the same day: see the next entry.
- **New Folders → Look** in Settings: the look every new folder starts with (onboarding's pick becomes it). Use for All Folders recolors the ones you have.
- Left out on purpose: tile shapes, a global hotkey, and tweaks to the Dock's own settings (size, auto-hide delay). System Settings covers most of those, and none came up.
- Found while testing: SwiftUI writes `isInserted` back on every update of a `MenuBarExtra`. A setter that edits observed state there loops until the app hangs, so the setter only acts on a real removal, after the update.

## 2026-12-06: Folders stay iOS folders

The owner, after seeing the build above: "Keep design to be like iOS folders".

- **A tile always shows its apps**, 2×2 up to four and 3×3 after, as an iOS folder does. The Symbol option (one big shape in place of the small apps) is gone; don't bring it back. A folder saved with one still reads, and shows its apps.
- **The menu bar panel opens a folder the way iOS does**: the name large above a rounded sheet, apps three across and three down, nine to a page, page dots under them. Swipe sideways or click a dot to turn the page. The sheet is the folder's own look (a paler sheet of a colour look, so names stay readable), which ties the open folder to its tile.
- **Folders sit four across** in the panel, like apps on a Home Screen. App size (Small, Medium, Large) changes the icons and the panel's width, never the three columns.
- Long names end in an ellipsis, as on iOS, not a cut in the middle.
- Left and right arrow keys don't turn pages: the menu bar takes them to move to the next menu bar item, which closes the panel.
- The looks (Glass, Paper, Graphite, colours, grain) stay: they colour the tile, they don't change its shape or what's on it.

## 2026-12-06: Ready for production

The owner: "review app reduce code redundancy, improve speed and performance … This is going to production … I will be launching this to Mac Apple App Store."

- **The app reloaded itself every 2 seconds** while it was the front app. `refresh` compared the folders on disk (alphabetical) with the sidebar (Dock order) as lists, so any Mac whose folders weren't alphabetical in the Dock looked changed forever. Each reload redrew every view (about 2% CPU idle) and cleared Undo two seconds after an Apply. It now compares sets (`Store.matches`), with a test.
- **Icons and the wallpaper are drawn off the main thread** (`IconCache`, `Wallpaper.load`). Before: 15 to 22 ms per app icon and 50 ms per wallpaper decode on the main thread, the wallpaper again on every activation.
- **Apply does less.** `NSWorkspace.setIcon` took about 250 ms per folder on every Apply; now a folder's icon is written only when it would look different. `defaults export` runs only when the Dock changes.
- **Tests use a made-up Dock** (`Store.sample()`), not the owner's. They used to fail when the real Dock was rearranged.
- **Test mode is debug only** (`TestMode`, `#if DEBUG`). Guideline 2.5.19 bars hidden or dormant features in a shipped app.
- Not cached on purpose: `plan()` (1.1 ms), suggestions (0.24 ms) and the folder scan (0.23 ms). Measured; a cache would add state for nothing.

### The Mac App Store and the Dock (open)

Guideline 2.4.5(i): Mac App Store apps "must be appropriately sandboxed" and "should also only use the appropriate macOS APIs for modifying user data stored by other apps". A sandboxed probe on this Mac (2026-12-06) showed that inside the sandbox the app can't read `com.apple.dock` settings, can't read or write `~/Dock Folders`, and can't restart the Dock. It can read `/Applications` and open apps. macOS has no API for editing the Dock.

So the app as built (it rewrites the Dock) can't ship on the Mac App Store unchanged. The choices, for the owner to pick:

1. **Outside the store, signed with Developer ID and notarized.** Everything stays as it is. Needs a Developer ID Application certificate.
2. **A sandboxed Mac App Store edition.** The menu bar launcher and the folders stay (kept in a folder you grant once); you drag a folder into the Dock yourself. No live Dock, no hiding apps' Dock icons, no Restore Previous Dock.
3. **Mac App Store with temporary-exception entitlements** for the Dock's settings and for quitting the Dock. Apple's own engineers say App Review rarely approves these.

## 2026-12-07: Onboarding in two steps

The owner: "simplify the onboarding and make it as simple … improve copy to be similar to Apple, follow Apple guidelines". Replaces the three-step onboarding above.

- **Two steps, two clicks:** Welcome to Dock Buddy (Continue) → Choose Your Folders (Apply, or Not Now). Apply closes onboarding; the chime and the Dock updating are the confirmation, so the done step is gone.
- **No look picker in onboarding.** Folders start in the New Folders look from Settings (Glass unless changed). One less choice on first launch.
- **No step dots** for two steps.
- One footer, the way back: "To undo, choose File > Restore Previous Dock."

## 2026-12-07: Suggestions you can hide, and one way to add, remove and delete

The owner: "improve suggestions hiding removing adding, functionality, improve adding removing or deleting, fix any bugs, make it consistent".

- **Hide Suggestion** (right-click, in the sidebar and on the welcome). Hidden by name until **Show Hidden Suggestions** (File menu, Settings → Suggestions). Undo takes a hide back.
- **An app you remove from a folder isn't suggested again**, or it would come straight back as "1 more app". Adding it to any folder yourself forgets that.
- **One app is a suggestion** when you already have a folder of its kind ("Add to Games · 1 more app"). Two or more are still needed for a new folder.
- **The Suggestions header folds** the section away, and stays folded.
- **One folder menu** (Show in Dock, Show in menu bar, Delete Folder) on a sidebar row and on the folder in the Dock below. Delete Folder is also in the File menu, without a shortcut: ⌘⌫ would take it from the name field.
- **Add Apps says "In Games"** beside an app in another folder, and counts how many move.
- Fixed: a folder with an empty name showed "Untitled" in the sidebar, nothing in the Dock preview, and was written as "Folder". All three now say New Folder. Making a suggestion into an existing folder was named "New Folder" in Edit → Undo; it's "Add Apps". "1 more apps" is "1 more app". Add to Folder no longer offers the folder an app is already in. A suggestion that adds to a folder shows that folder's look and apps.

## 2026-12-07: A Mac App Store edition with a helper

The owner, shown the three routes: "i wanna build it for the mac app store, can you find ways around it". Read as: ship in the store, keep every feature that can be kept.

- **One codebase, two editions.** `./build.sh` is the app as before. `./build.sh --store` signs the same code with the App Sandbox. The code asks `DockHelper.sandboxed` at run time; nothing is compiled differently.
- **The helper.** In the sandbox the app can't read the Dock's settings, write them or restart the Dock. macOS lets a sandboxed app run a script the person installed themselves in `~/Library/Application Scripts/<bundle id>/` (`NSUserUnixTask`), outside the sandbox. The helper is three fixed commands: `defaults export com.apple.dock -`, `defaults import com.apple.dock -`, `killall Dock` (which first deletes the Dock's icon cache: the Dock otherwise kept a folder's old look across restarts, found 2026-12-07). The person installs it in a save panel that opens in the right folder (one click on Install). Tested in a real sandbox on 2026-12-07: install, live Dock, Apply, backup and restart all work through it.
- **Only the script this copy shipped is run.** A helper that's missing, older or edited counts as not installed, and the app asks again.
- **Without the helper the app still works**: folders, looks and the menu bar launcher. The Dock preview is replaced by a card (Connect to Your Dock) with your folders on it, which you can drag to the Dock yourself. Show in Dock is off until the helper is there. What's remembered about the real Dock (the apps each folder hid) is kept.
- **Folders live in the app's container** (`~/Library/Containers/<bundle id>/Data/Dock Folders`), so no folder permission is asked for. A plain system tool run by launchd could read that folder; the Dock itself showing one from there is not yet tried on a real Dock.
- **The wallpaper behind the preview** is the plain gradient in this edition unless the picture is one of Apple's: the sandbox can't read a picture in your own folders.
- **Through the helper a Dock read takes a new process**, so the 2-second check runs off the main thread. Idle CPU at the front: 0.02 s in 12 s.
- **Risk, said plainly:** App Review may still refuse the helper under 2.4.5(i) ("only use the appropriate macOS APIs for modifying user data stored by other apps") or 2.5.2. The mechanism is Apple's own and other store apps use it, but its purpose here is to edit the Dock. If it's refused, the edition without the helper is what ships, and the next thing to build is a read-only live Dock from a file the person grants.

Same day, after "no mention of other Apple devices … improve copy and add personality":
- **No device comparisons** in the app's words ("like on iPhone" is gone). The app describes itself on its own terms.
- **Buddy speaks, once per step, in a speech bubble** beside its head: "Hi, I’m Buddy!", "I sorted your apps by kind." (or "Nothing to sort yet."), and "All tidy!" after Apply, when it hops and the app opens a moment later. Titles, instructions and the undo line stay in the app's plain voice; Buddy never explains safety or settings.
- Welcome line: "Tuck your apps into folders and give your Dock room to breathe."


## 2026-12-07: Collects no data, one way to the Dock

The owner: "review all guidelines and make sure all is avoided … Make and collect no data. Simplify code and make it lean".

- **No data.** No account, analytics, ads or network code (checked: nothing imports a network or location framework). The bundle carries `PrivacyInfo.xcprivacy` (no tracking, nothing collected, UserDefaults reason CA92.1 for the app's own settings). Help → Privacy Policy shows the policy in the app (5.1.1(i)); `Documentation/PRIVACY.md` is the page for App Store Connect.
- **One way to the Dock.** Both editions read and write the Dock through the helper's three commands. Outside the sandbox the app runs the same script itself through /bin/sh; inside, the copy you installed. CFPreferences, the separate `defaults` calls and three-way test branches are gone (Dock.swift 371 → 312 lines). Test mode is the same script reading a file.
- **Every test switch is compiled out of release builds**, the appearance switch too (2.5.19). Checked with `strings` on the store binary.

## 2026-12-07: Onboarding with three ways to tidy, and a bigger Dock

The owner: "can you imporve the onboarding even further … make it easy to understand the value … add more screens, explain the text", then "focus on the suggested folders be from their dock, and suggest 3 options", and "remove the "live indication and make it larger so the dock is the focus at the bottom, simplify and make and add more animation and interaction levels". Options canvas: https://claude.ai/artifact/WR1iV8CnHWkupqEq85pLLE. The owner picked **B. 3 ways to tidy** for the welcome and **Everywhere** for the Dock band. Replaces "Onboarding in two steps" above.

- **Five pages, with dots:** Welcome to Dock Buddy (what you get: a tidier Dock, the menu bar, easy to undo) → Choose How to Tidy → Choose Your Folders → Pick a Look → Your Dock Is Ready. The Mac App Store edition still asks for the helper after the welcome. Back on every page after the welcome; Not Now on each until Apply.
- **Three ways to tidy, from the apps in your Dock only** (`Tidy`, `Store.tidy`): By Kind (a folder for each kind), Fewer Folders (Work, Media, Utilities), Keep Favorites (your 6 most-used apps stay out, the rest go by kind). An app already in a folder isn't moved, and a folder you already have of that kind takes its apps. Each card shows a small Dock and its count ("9 icons, down from 30"); clicking one shows it in the big Dock below. A way that would make no folder isn't offered; with none, the page asks you to make your first folder in the Dock below.
- **The look picker is back,** after the folders, and **Apply sits on it**, so the Dock restarts once: "Your Dock restarts once to show your folders." The button reads "Applying…" while the folders are written (about 2 s for six).
- **The done page is back:** the count rolls from your old Dock to your new one, then three tips (open a folder, use the menu bar, make another). The undo line moved here; the welcome only promises it.
- **No Live pill.** The Dock band is bigger (icons up to 80 pt) and centred, in onboarding and in the main window. Unapplied edits show as an orange dot on the toolbar's Apply (seen when Apply changes automatically is off) and on the folder's row. Replaces the Live pill in "A plain background behind the Dock preview" above.
- **Motion:** pages slide the way you go (a fade under Reduce Motion), Buddy hops once on each page and watches the pointer, rows and tips arrive one after another, cards lift on hover, counts roll.

## 2026-12-07: The welcome, clearer in light mode, with the Dock only where it helps

The owner: "imporve sizing typoraphy and explanation, similplify and imporve the layout, imporve contrast and icon design on white mode looks unclear, imporve and set up animation", then "in the onboarding can you only show the dock when needed and imporve design and animation and accesility and clarifty". Builds on the entry above; the five pages stay.

- **Your Dock shows only on the pages that change it** (Choose How to Tidy, Choose Your Folders, Pick a Look). It rises as it is, then folds into folders the first way, while Buddy glances down at it: the change you're choosing, shown. The welcome and done pages have the room to themselves (`Store.onboardingShowsDock`).
- **One layout for every page:** Buddy stays at the top (larger when it greets and cheers) while the pages slide under it, and the buttons stay in one row at the bottom: Back, the dots, Not Now and the page's one main button, which keeps its place and changes its words.
- **Light mode reads:** the page is a soft grey (#F5F5F7) so white Buddy, its bubble and the cards stand out; grey words are #5C5C61 (6.1:1; macOS's own secondary grey is 4.0:1 on white); marks that aren't words reach 3:1. Increase Contrast gets darker words and firmer edges (`Theme.swift`).
- **Icons:** the three promises (folders, menu bar, undo) are solid tiles in Buddy's blue, pink and yellow, the same on the welcome and the done page. The Glass look is a little deeper in light mode (fill 9–17% black, rim 12%), so a folder's edge reads on a white Dock; this changes the icons written for the real Dock too.
- **Ways to tidy are rows,** with a radio, the name, a small Dock twice as large as before, and the count lined up on the right. "Your Dock has 30 icons" is said once, in the subtitle. Fixed: Keep Favorites' small Dock was drawn from the Dock after the first preview and showed too few apps.
- **Done page:** the third tip is "Undo any time" (File > Restore Previous Dock), matching the welcome's promise; "Make another" and the separate undo line are gone.
- **Type and motion in one place** (`Theme.swift`): titles 32 pt bold, subtitles 17 pt, rows 15 and 13 pt; every animation under half a second and a fade under Reduce Motion.
- **Accessibility:** VoiceOver moves to each page's title, each title is a heading, rows and cards read their name, what they do and whether they're chosen.

## 2026-12-07: Lower CPU, smaller icons on disk, a smaller app

The owner: "can you imporve perofrmance, file size and simplify, i want it the cpu usage to be low and storage and file size to be small, make it efficient". Measured on the owner's archived Dock (23 apps, 4 folders, 35 apps in them), debug build.

- **Nothing runs in the background.** The 2-second check ran its timer all day, even in the menu bar with another app in front. It now starts when Dock Buddy comes to the front and stops when it leaves.
- **The check looks before it reads.** Each tick used to start the helper (8 ms, 5.5 ms of it in `defaults`) and scan every opener in `~/Dock Folders` on the main thread (2.4 ms). Now it compares the modified dates of the Dock's settings file and the folders (0.011 ms) and reads only when one moved, off the main thread. Coming back to the app always reads. In the App Sandbox the Dock's file can't be seen, so the store edition still reads on every tick, off the main thread. Both editions still read and write the Dock only through the helper; the date is only a signal (`DockPrefs.changes`).
- **Icons on disk, about a third of the size.** `NSWorkspace.setIcon` makes a 512 px icon whatever it's given. A folder's icon is drawn at 512 px (the 1024-point grid at half scale, so the grain is unchanged; checked side by side): 1.3 MB → 0.6 MB and 293 → 123 ms for a grainy look. Each app's opener icon is 256 px, sharp at the largest size a Dock folder shows: 264 KB → 89 KB and 96 → 25 ms. Four folders of 35 apps took 12 MB; by the same ratios, about 4.3 MB now. Existing icons shrink the next time they're drawn (a light/dark switch redraws them all).
- **Apply reads the Dock once.** The read it plans against is also the backup (one less helper run per Apply), and a Dock that couldn't be read is never written.
- **Lookups without the disk.** An app's identity and kind were cached by resolved path, so every lookup still resolved symlinks on disk first. They're cached by the path as given: 4× faster, and `plan()` (1.6 → 0.9 ms) and `suggestions` (0.45 → 0.18 ms) with them. Still not cached themselves; the earlier call stands.
- **The pointer only moves Buddy's eyes.** `Gaze` is an observable class written by `tracksPointer` and read only by `WatchingBuddy`, so the welcome's cards and the empty state's suggestions aren't rebuilt on every mouse move.
- **One appearance observer** (the app delegate's) instead of two, and the icon cache lets go of the other look's icons after a switch. No 512 px icons are kept in memory any more.
- **A smaller app.** `./build.sh` strips the binary (8.8 MB → 3.0 MB universal) and builds with `-Osize`; the Xcode targets use `-Osize` in Release and dead-code stripping (3.22 → 2.98 MB). Not trimmed: the 1 MB `Assets.car`, which is two 1024 px fallback pictures that `actool` makes from the Icon Composer icon.

## 2026-12-07: A designed install window, Settings in panes, one press for everything you click

The owner: "continue improving app design, spacing margins, visualization and interaction, set it up, create custom dmg download screen as well improve and updated". Builds on the welcome entries above; nothing they decided is undone.

- **The DMG opens to a designed window** (`Tools/dmg`, called by `./build.sh --dmg`): one orange from the icon, "Drag Dock Buddy to Applications" at the top, the app and Applications at 128 pt with a soft light behind each, three of Buddy's tucked cards and a white arrow between them, and "Then open it from Applications." near the bottom. The disk wears the app's icon. Drawn by `background.swift` at 1x and 2x into one TIFF; laid out by dmgbuild 1.6.5 (pinned, in a venv under `build/`), so Finder isn't scripted and no permission prompt appears.
- **Finder draws the icons' names itself and we can't color them**, so they sit on a band of deep orange (#C8500A) that holds 4.6:1 for black names and 4.6:1 for white. Checked in a real Finder window in dark mode: the names are black there too.
- **The window's height counts Finder's 32 pt title bar** (660 × 432 for 400 pt of art). Finder ignores the DMG's "no path bar" when someone keeps the path bar on for every window; it then covers the bottom 28 pt, so the art keeps that strip empty.
- **Settings in three panes**: General (Apply changes automatically, Play sounds, Dock Preview, and the helper or Updates, by edition), Folders (New Folders, Suggestions) and Menu Bar. Apple's Settings guidance: a settings window with groups uses a toolbar of panes, its title follows the pane, and it takes each pane's height. The single page had grown to 850 pt. Paths in the README, the website and the privacy policy now name the pane (Settings → General → Updates).
- **One press for everything you click** (`PressStyle`, `.buttonStyle(.press)`): the ways to tidy, folder and look cards, swatches, the folder's big tile, Add Apps, the delete badge, suggestions and folders in the Dock preview sink 4% and darken while held, as a Dock icon does (only darken under Reduce Motion). Hover stays each one's own. They were plain buttons with no press feedback.
- **The welcome's titles hold still**: the three pages over your Dock take the height of the tallest, top-aligned, so going from Choose How to Tidy to Choose Your Folders to Pick a Look, Buddy and the title stay put while the page slides. The Dock preview's "editing" dot no longer shows under a folder during the welcome, which edits none.
- **Done page tips** sit 240 pt wide, so each line stays on one line ("Click it in your Dock, then an app.").
- **README and website**: new screenshots of the bigger Dock preview (the old ones showed the Live pill), the install window under step 2, and step 4 describes the five-page welcome.

## 2026-12-08: Ready to share: safer Apply and Restore, 1.1, a README that sells, videos

The owner: "Get this production-ready. Test it thoroughly and identify and fix any bugs or issues. Then, create a setup video and publish the project on GitHub. Simplify the GitHub page and make it more marketing-focused rather than packed with informational content … Optimized, Clean, Low on RAM usage, Easy to use, Easy to customize." Four reviews (data safety, the welcome, the main window, the app's life cycle), then fixes, then test mode end to end.

- **Apply writes nothing it can't take back.** A Dock that can't be read is not an empty Dock (`DockPrefs.read()` returns nil): Apply stops with a message. If the copy of your Dock can't be kept first, nothing changes. Folder records are written before the Dock and rolled back if the Dock write fails. Deleted folders go to the Trash only after the Dock is written.
- **Restore Previous Dock restores icons only** (`Store.restored`, `Store.remembered`). It used to write the whole old settings file back. Now it puts the old tiles back over today's settings, drops tiles for folders that no longer exist, keeps every app shown now unless a folder that still opens holds it, and then records what each folder hides so a later Apply doesn't undo it.
- **Finder is allowed to edit `~/Dock Folders`.** A folder deleted there gives its apps back to the Dock and its tile goes (`Store.gone`, applied by itself). A folder renamed there keeps its look and its hidden apps (`formerName`).
- **Two copies of one app are two icons** while both are installed (a beta next to the release). An app uninstalled while hidden in a folder doesn't come back as a question mark.
- **A folder's name never makes a package**: "Games.app" is saved as "Games app" (`FolderDisk.safe`, asked of `UTType`), or Finder would show the folder as a broken app.
- **The welcome can't apply nothing, takes one step per click, and stays finished.** Picks are drafted before Continue or Apply acts; a page ignores input for its first half second and ignores key repeats; `onboarded` is written when Apply succeeds, not when the window closes.
- **VoiceOver can use the welcome.** The tidy rows and folder cards replace the button's own accessibility element, which dropped its press. They get it back with `.accessibilityAction(.default)`. Found by driving the app through accessibility, with no pointer.
- **Keep Favorites asks for use counts itself** when the scan of every app isn't back yet (`Store.useCount`). A quick click on Get Started used to keep the Dock's first six apps and call them the most used.
- **Memory:** the menu bar panel draws icons at 128 px (`iconPixels`), and the 256 px ones are dropped when the last window closes. Measured in a debug build with 30 apps: about 100 MB with the window open, nearly all of it SwiftUI's and AppKit's own; the icon cache went from 28 MB to 17 MB. No leak found (`heap`). Not pursued: closing the SwiftUI scene to give the rest back, which would cost a slower reopen.
- **The updater starts two seconds after launch, and not at all when Dock Buddy was only started to open an app** from a folder. It used to start a check on every such launch.
- **`./build.sh --release` refuses a build number that isn't higher** than the one in the live update feed.
- **The README is a product page**: what it is, Download, a moving picture, six benefits, three setup steps, how to make it yours, uninstall, and where the source is. Everything else moved to `GUIDE.md` (every feature) and `DEVELOPING.md` (how it works, build, tests, release).
- **Videos are the real app, recorded in test mode** on a second, virtual display, driven through accessibility with a drawn pointer, so the owner's Dock, pointer and keyboard are never touched. Orange cards in Archivo, ink type, captions, no sound. The menu bar panel is a still from the same test copy.
- **Version 1.1 (2).**
- Tests: `SafetyTests` (10), `keepFavoritesLeavesYourMostUsedApps` (the early case). 71 in all.
- **Still open:** the license (the owner's choice; `LAUNCH.md` → License). Known and left: the miniature Dock in a tidy row runs past its edge beyond about 40 icons; a few animations ignore Reduce Motion; app cells in a folder can't take keyboard focus; the helper has no timeout.

## 2026-12-08: A four-page welcome that keeps your favorites, a white page, GPL-3.0

The owner: "make the background more white, and lightmode, imporve onboarding to be simpler so users unerstand and have customizaibility. no one wants all folders, make the font consistnt, make it similar to apple". Asked three questions, the owner chose: favorites stay; white for the videos and the welcome; GPL-3.0.

- **Four pages, not five:** Welcome to Dock Buddy → Choose Your Folders → Pick a Look → Your Dock Is Ready. Choose How to Tidy is gone, and with it the rows, the miniature Docks and Fewer Folders (`Tidy` is now `favorites` and `byKind`). This replaces "three ways to tidy" from 2026-12-07.
- **Nobody gets a Dock of only folders unless they ask.** The folders page opens with your 6 most-used apps left in the Dock and the rest sorted by kind, every folder ticked. Click a folder to leave it out. One switch, "Keep most-used apps in the Dock", sorts the favorites too. A folder you left out stays out when you flip the switch (`Onboarding.choose`). The switch shows only when it would change something.
- **The welcome page is white in light mode** (`Color.welcomePage`, #FFFFFF; it was #F5F5F7). A Mac in dark mode still gets the dark page. The main window keeps its tint from the folder's look.
- **One weight of type:** the big count is bold, as the titles are (it was heavy), and its digits sit at their natural widths so "15" doesn't read as "1 5".
- **The switch is in sentence case,** as a settings row is; buttons stay in title case (`WORDS.md`).
- **Videos:** a near-white backdrop (#F5F5F7), light windows and Inter for the captions (SF is licensed for Apple platforms' interfaces, not marketing). Orange stays as the accent. The install window and the menu bar panel are pictures on rounded cards (`Tools/video/stills.py`): the first without Finder's dark frame, the second with every menu bar icon but Buddy's painted out, since they were the owner's. The poster reads 30 → 15, the count with favorites kept.
- **License: GPL-3.0** (`LICENSE`). Anyone may read, change and share Dock Buddy, and changed versions stay open. The owner holds the copyright and may still ship a Mac App Store edition. Code from other people comes in under the GPL only, which Apple's store terms don't fit, so a contribution needs its author's permission before it goes into the store edition.
- **Version 1.2 (3).**
- Checked in the test copy, through accessibility, light and dark: 30 icons to 15 with the switch on, 9 with it off; a folder left out stays out; Apply; Done opens the main window.
- **Known and left:** the README's screenshots and the App Store set show the main window, which didn't change; a few animations ignore Reduce Motion; app cells in a folder can't take keyboard focus; the helper has no timeout.

## 2026-12-08: A GitHub page like IINA's

The owner: "simplify github descipiton etc and naming to be more clearand simplle, follow inna and other opensource software for inspriation". IINA, Ice, Maccy, Rectangle and Stats were read for the pattern.

- **Description:** "Folders for your Dock." (the owner, the same day: "Even simper, folders for your dock"; it replaced "iPhone-style folders for your Mac's Dock.") One line, as theirs are ("The modern video player for macOS."). Topics: what the app is and does, not what it is built with (Sparkle is gone from them).
- **README, as short as it goes:** the icon, the name and "Folders for your Dock." centred, then Download · Website · Guide and the loop. Four short features, one line to install, one command to build, the license. Everything else is in the guide and `DEVELOPING.md`.
- **Pictures in one folder with plain names:** `Documentation/media/` holds `icon.png`, `demo.gif`, `install.png`, `window-light.png`, `window-dark.png`.
- **CONTRIBUTING.md:** how to report and send a change, and that a pull request may also ship in the Mac App Store edition (the GPL alone doesn't fit the store's terms).
- **Left as is:** the app's name, the repo's name (`dock-buddy`, matching it) and the release names ("Dock Buddy 1.2"), already plain. `docs/` stays beside `Documentation/` because GitHub Pages serves the old site's forwarding pages from it.

## 2026-12-09: Build Your Own, apps that open without Dock Buddy, a quicker Apply

The owner: "set it up so the onboarding has a build your own option instead of just suggestions of it being all dock, i dont think anyone wants that, can you also improve speed and performance, and when apps are opened through the folder i dont want it to open dockbuddy i want it to be a shortcut and improved, and faster open".

- **Suggested or Build Your Own**, a segmented control on Choose Your Folders. Suggested is the page as it was (and stays first). Build Your Own starts with one empty folder: click apps from your Dock to put them in it (a tick), click again to take one out, click New Folder for another, type a name under each tile (empty means New Folder, New Folder 2…). An app in another of your folders fades and moves when clicked. The apps sit in a tray two rows high that scrolls, so the folders and the Dock below stay in view; Buddy says the count ("25 icons, down from 30!") instead of the line under the cards, which had no room. Each mode keeps its own picks when you switch. With nothing to suggest but apps in the Dock, the page starts on Build Your Own; with no apps at all, it still asks for a folder made in the Dock below.
- **Apps in a folder are macOS shortcuts**, not Dock Buddy openers. Each is a file location (`Name.fileloc`, extension hidden) with the app's icon: macOS opens the app itself, with no Dock Buddy launch, window or Dock icon. Measured before: 1.73 s to open Calculator when Dock Buddy had to start. No arrow: macOS draws it only on symlinks and aliases (checked by rendering both). An extensionless file of type `ilfi` was tried first so the name would stay plain with "Show all filename extensions" on, but LaunchServices refuses to open it (-10400). Known cost: with that Finder setting on, the Dock shows "Safari.fileloc". A quarantined shortcut (as the App Sandbox writes them) still opens.
- **Old openers are swapped for shortcuts** when Dock Buddy starts (`Entry.Kind.outdated`), as links were before; a click on one before that still opens through Dock Buddy. A shortcut whose app moved is rewritten the same way, since macOS can't follow it by bundle ID. Info.plist keeps the `DBap` type for those old files. This replaces "open through Dock Buddy" from 2026-12-07; folders now keep working if Dock Buddy is deleted.
- **Apply doesn't hold up the window for icons.** Folder icons are drawn on the main thread (about 1 ms each) and written, with the Dock restart that shows them, on one background queue (`IconWriter.queue`), which the next Apply and quitting wait for. Setting an icon took 65 ms (Glass) to 116 ms (grainy) a folder on the main thread, after each automatic Apply. Icons are now written without QuickDraw resources: about 30% quicker, the same image.
- **Smaller fixes:** Apply writes the Dock over the read it planned against instead of starting the helper again; icons landing in one turn of the main thread redraw waiting views once, not once each; the menu bar search asks for the 128 px icons drawn at launch, so results don't pop in.
- Tests: `shortcutsOpenTheirAppsWithoutDockBuddy` (macOS resolves the shortcut to the app), `syncSwapsOldOpenersForShortcuts`. Checked in a test copy through accessibility, light and dark: two folders built and applied, folder and shortcut icons on disk.
- **Version 1.3 (4).**
- **Not done:** moving the rest of Apply off the main thread (about 35 ms of helper runs), and the Keep Favorites fallback that asks Spotlight on the main thread when the app scan isn't back yet (rare, 16–52 ms).

Same day, after "improve left hand side, use more macOS 27 and Liquid Glass design, make it slightly larger, let users remove and hide suggestions if not needed and remember that":

- **A larger sidebar**: `sidebarRowSize` large, folder tiles 36 → 40 pt, a little more padding, and the column 260 pt wide by default (220–320).
- **Hide one suggestion** with the ✕ that shows on its row under the pointer, a trailing swipe, or right-click, as before. Hidden ones were already remembered.
- **Hide them all**: the eye on the Suggestions header (`sectionActions`) turns suggestions off, in the sidebar and on the empty page with no folders, and Tidy Up Dock with them. Remembered (`showSuggestions`). View → Show Suggestions and Settings → Folders → Show suggestions turn them back on.
- **The sidebar stays the system's.** On this Mac (macOS 27.0, SDK 27.2) a `NavigationSplitView` sidebar draws full height, not as an inset floating panel. It stayed that way with the Dock preview removed and with `backgroundExtensionEffect` on the folder page's tint (tried in a test copy, not kept). No custom glass was painted on it: Apple's guidance is that the system draws navigation glass and content doesn't get its own.
