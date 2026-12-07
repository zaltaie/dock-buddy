# Decisions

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
