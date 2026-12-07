# Mac App Store

How to get Dock Buddy's store edition into App Store Connect, and what to tell App Review. Why it's built this way: `DECISIONS.md`, 2026-12-07.

## TestFlight in one command

The app record is **Dock Buddy** (bundle ID `com.zaltaie.dockbuddy`, SKU `dockbuddy-mac`, team Z2C5J3TLV7).

```sh
./build.sh --testflight
```

That generates `DockBuddy.xcodeproj` from `project.yml` (XcodeGen), archives the sandboxed app (universal), and has Xcode sign it with the team's Apple Distribution and Mac Installer Distribution certificates and a Mac App Store profile (it makes any that are missing, using the account in Xcode → Settings → Accounts), then uploads the .pkg. Before each upload raise `CURRENT_PROJECT_VERSION` in `Resources/Version.xcconfig` (the version lives only there; `./build.sh` reads it too).

After processing (about 10 minutes) the build appears in App Store Connect → TestFlight. Internal testers install it with the TestFlight app on their Mac.

`ITSAppUsesNonExemptEncryption` is NO and `NSHumanReadableCopyright` is set in `Resources/Info.plist`. Before submitting for review, put `Documentation/PRIVACY.md` on a web page: App Store Connect needs its address (5.1.1(i)). The same policy is in the app, under Help → Privacy Policy.

App Privacy in App Store Connect: answer **No, we do not collect data from this app**. The bundle carries a privacy manifest (`Resources/PrivacyInfo.xcprivacy`) that says the same.

### Without Xcode (by hand)

`./build.sh --store` with `BUNDLE_ID`, `TEAM_ID`, `SIGN_APP`, `SIGN_INSTALLER` and `PROFILE` set (see the top of `build.sh`) makes `build/store/Dock Buddy.pkg`, which Transporter can upload.

## Try it on this Mac first

`./build.sh --store` with no environment makes an ad-hoc signed sandboxed app in `build/store/`. It runs on this Mac only. It keeps its own folders (in its container), separate from the folders of the copy in `/Applications`. Installing its helper lets it update your real Dock.

The first thing to check on a real Dock: after Apply, a folder shows in the Dock with its icon and opens. Its files are in `~/Library/Containers/<bundle id>/Data/Dock Folders`.

## Notes for App Review (draft)

> Dock Buddy groups apps into folders, as on iPhone, and opens them from the menu bar or the Dock.
>
> The app is sandboxed. The menu bar launcher and the folders work with no setup.
>
> To show the Dock in its window and to add a folder to the Dock, the app asks the person to install a helper. This is a shell script the person saves to the app's Application Scripts folder in a standard save panel (Welcome → Continue → Install Helper, or Settings → Dock). The app runs it with NSUserUnixTask. The script has three fixed commands and takes nothing else from the app: `defaults export com.apple.dock -`, `defaults import com.apple.dock -` and `killall Dock` (after deleting the Dock's own icon cache, `com.apple.dock.iconcache` in the user cache folder, so a folder's new icon shows). The app shows where the file is (Settings → Dock → Show in Finder), and moving it to the Trash turns the feature off.
>
> Nothing is installed without that click, nothing is downloaded, and the app works without the helper: choose Not Now on the second screen.
>
> The app adds a folder to the Dock only when the person turns on Show in Dock for it, or applies the folders they chose in the welcome. File → Restore Previous Dock puts the Dock back.
>
> Open at login is a switch in Settings, off by default.

## If App Review refuses the helper

Guidelines they may cite: 2.4.5(i) (appropriate APIs for data stored by other apps) and 2.5.2 (self-contained). Reply once with the notes above: the script is installed by the person, is fully readable, and uses Apple's own mechanism for this. If they hold, ship without it: the app already works as a menu bar launcher with folders you drag to the Dock. To remove the helper from the build, make `DockHelper.install()` unavailable and take out the Install Helper buttons (`Helper.swift`, `Onboarding.swift`).
