# Mac App Store

How to get Dock Buddy's store edition into App Store Connect, and what to tell App Review. Why it's built this way: `DECISIONS.md`, 2026-12-07.

## TestFlight in one command

The app record is **Dock Buddy** (App Store Connect app 6844244443, bundle ID `com.zaltaie.dockbuddy`, SKU `dockbuddy-mac`, team Z2C5J3TLV7). TestFlight group **Internal** gets every build on its own.

```sh
./build.sh --testflight
```

That generates `DockBuddy.xcodeproj` from `project.yml` (XcodeGen), archives the sandboxed app (universal), and has Xcode sign it with the team's Apple Distribution and Mac Installer Distribution certificates and a Mac App Store profile (it makes any that are missing, using the account in Xcode → Settings → Accounts), then uploads the .pkg. Before each upload raise `CURRENT_PROJECT_VERSION` in `Resources/Version.xcconfig` (the version lives only there; `./build.sh` reads it too).

After processing (about 10 minutes) the build appears in App Store Connect → TestFlight. Internal testers install it with the TestFlight app on their Mac.

`ITSAppUsesNonExemptEncryption` is NO and `NSHumanReadableCopyright` is set in `Resources/Info.plist`. The privacy policy is online at https://dock-buddy.pages.dev/privacy (App Store Connect needs its address, 5.1.1(i)); keep it in step with `Documentation/PRIVACY.md`. The same policy is in the app, under Help → Privacy Policy.

App Privacy in App Store Connect: answer **No, we do not collect data from this app**. The bundle carries a privacy manifest (`Resources/PrivacyInfo.xcprivacy`) that says the same.

### Without Xcode (by hand)

`./build.sh --store` with `BUNDLE_ID`, `TEAM_ID`, `SIGN_APP`, `SIGN_INSTALLER` and `PROFILE` set (see the top of `build.sh`) makes `build/store/Dock Buddy.pkg`, which Transporter can upload.

## Try it on this Mac first

`./build.sh --store` with no environment makes an ad-hoc signed sandboxed app in `build/store/`. It runs on this Mac only. It keeps its own folders (in its container), separate from the folders of the copy in `/Applications`. Installing its helper lets it update your real Dock.

The first thing to check on a real Dock: after Apply, a folder shows in the Dock with its icon and opens. Its files are in `~/Library/Containers/<bundle id>/Data/Dock Folders`.

## The store listing (en-US, set December 7, 2026)

Set in App Store Connect; this is the copy to edit from. Limits: name and subtitle 30 characters, keywords 100 bytes, promotional text 170. No prices or "free" in any of them (2.3.7), and no Apple product names except "iPhone" used descriptively in the description.

- **Name:** Dock Buddy: Folders for Dock ("Folders for your Dock" is 33 characters; it stays as the first screenshot's headline)
- **Subtitle:** Your apps, neatly organized
- **Keywords:** organize,tidy,organizer,launcher,menu bar,group,declutter,clean,icons,stacks,minimal,manager,space (words already in the name and subtitle are left out: Apple indexes them together)
- **Promotional text** (changes without review): Tuck your apps into folders, right in your Dock or the menu bar. Drop one app on another to start a folder, and undo anything, even after your Dock updates.
- **Categories:** Utilities, then Productivity. **Age rating:** 4+ (every answer None). **Content rights:** no third-party content. **App Privacy:** Data Not Collected (published).
- **Support URL:** https://dock-buddy.pages.dev/support. **Privacy Policy URL:** https://dock-buddy.pages.dev/privacy. No marketing URL: the website offers the free download. (The site is `website/`; see `website/README.md`.)
- **Price (set):** free until February 7, 2027, then $4.99 (US base; Apple sets the rest, e.g. CA$6.99, £4.99, €5.99, ¥800). Available in 174 countries and any new ones; not China mainland, which needs an ICP filing number.

The description, in full:

```text
Dock Buddy puts your apps into folders, like the ones on iPhone, right in your Dock. Your Dock gets shorter, and every app is still a click away.

Your apps never move. Each folder holds links to them, so app updates keep working, and deleting a folder puts its apps back in the Dock.

Start with your own Dock
Dock Buddy looks at your Dock and sorts it into folders by kind: Web, Social, Productivity, Creativity, Developer Tools and more. You see the result before anything changes. Click a folder to leave it out, then Apply. Not Now changes nothing.

Make folders the way you already know
Drop one app on another in the Dock preview and you have a folder, named for what's in it. Drop more apps on it to add them, or drag one out to take it out. Add Apps lists the apps that fit the folder first.

Open apps from the menu bar
Click Dock Buddy in the menu bar to see your folders four across. Click one and it opens like a folder on iPhone, or type a few letters and press Return. A folder can live in the Dock, the menu bar, or both.

Give each folder a look
Glass, Paper, Graphite, Sunrise, Ocean, Mint, Grape or Lemon. Or mix your own colors and add a little grain. In the Dock, show a folder as a Folder or a Stack, and open it as a Grid, Fan or List.

See every change before your Dock does
A live copy of your Dock sits at the bottom of the window, on a plain light or dark background. Your edits show there first, and your Dock catches up a moment later. If you'd rather decide when, turn off Apply changes automatically and click Apply when you're ready.

Undo anything
Edit → Undo takes back any change, even after your Dock has updated. File → Restore Previous Dock puts the whole Dock back the way it was.

Nothing leaves your Mac
There's no account, no analytics and no ads, and this edition never connects to the internet. Your folders and settings stay on your Mac.

Good to know
To show and change your Dock, Dock Buddy asks you once to install a small helper. It's a short script you save yourself, you can read every line, and moving it to the Trash turns it off. Without it, your folders and the menu bar still work.

Requires macOS 26 or later. Runs on Apple silicon and Intel.
```

## Notes for App Review

App Store Connect still holds an older draft of these (its steps are in the wrong order). It saves new notes only together with the review contact's name, email and phone, so paste this when you fill those in:

```text
Dock Buddy groups apps into folders and opens them from the Dock or the menu bar.

To review the main flow:
1. Open Dock Buddy and click Continue on the welcome.
2. Connect to Your Dock asks you to install a helper: click Install Helper… and save the file in the standard save panel. It goes to the app's own Application Scripts folder, and the app runs it with NSUserUnixTask.
3. The next step shows this Mac's Dock sorted into folders by kind (click one to leave it out). Click Apply. The Dock restarts with the folders. File > Restore Previous Dock puts the Dock back as it was.

About the helper: it's a short shell script the person installs with that click. It has three fixed commands and takes nothing else from the app: "defaults export com.apple.dock -", "defaults import com.apple.dock -" and "killall Dock" (after deleting the Dock's own icon cache, com.apple.dock.iconcache in the user cache folder, so a folder's new icon shows). Settings > General > Dock > Show in Finder shows the file, and moving it to the Trash turns the feature off. Nothing is installed without that click and nothing is downloaded.

Without the helper (choose Not Now), the app still works: folders open from the Dock Buddy icon in the menu bar.

Dock Buddy adds a folder to the Dock only when the person applies the folders they chose, or turns on Show in Dock for a folder. Open at login is a switch in Settings, off by default. The app makes no network connections and collects no data.
```

## If App Review refuses the helper

Guidelines they may cite: 2.4.5(i) (appropriate APIs for data stored by other apps) and 2.5.2 (self-contained). Reply once with the notes above: the script is installed by the person, is fully readable, and uses Apple's own mechanism for this. If they hold, ship without it: the app already works as a menu bar launcher with folders you drag to the Dock. To remove the helper from the build, make `DockHelper.install()` unavailable and take out the Install Helper buttons (`Helper.swift`, `Onboarding.swift`).
