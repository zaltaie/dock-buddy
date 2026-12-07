# Mac App Store screenshots

The five frames in `Documentation/AppStore/` (2880 x 1800, RGB, no alpha), uploaded to the en-US `APP_DESKTOP` set. Every frame is the real app, captured in test mode, so your own Dock is never touched.

1. **Folders for your Dock**: the Dock Preview before (a crowded Dock) and after (folders).
2. **Your apps, sorted by kind**: the welcome's Choose Your Folders page.
3. **Make each folder yours**: Work's Your Colors pad.
4. **Open apps from the menu bar**: the panel, and Work opened in it.
5. **Nothing leaves your Mac**: Help → Privacy Policy, lifted and enlarged over the window.

## Make them again

```sh
swift build                                     # the debug build has test mode
S=/tmp/shots; mkdir -p $S/raw
clang -fobjc-arc -framework Foundation -framework CoreGraphics vdisplay.m -o $S/vdisplay
swiftc windows.swift -o $S/windows; swiftc click.swift -o $S/click
$S/vdisplay 40 &                                # only if the Mac's screen isn't Retina
```

Wrap `.build/debug/DockBuddy` in a throwaway `Dock Buddy.app` (Info.plist with `CFBundleName` Dock Buddy, a bundle ID that isn't the store one, and `AppIcon.icns` + `Assets.car` from a release archive, then `codesign -s -`). Started with `open`, macOS lets it come to the front; a bare executable launched from a shell stays inactive and draws grey traffic lights.

```sh
python3 seed.py messy $S/messy    # crowded Dock, the welcome
open -n "$S/Dock Buddy.app" --env DOCKBUDDY_SANDBOX=$S/messy --env DOCKBUDDY_APPEARANCE=dark
python3 seed.py tidy $S/tidy      # seven folders, each with its own look
open -n "$S/Dock Buddy.app" --env DOCKBUDDY_SANDBOX=$S/tidy --env DOCKBUDDY_APPEARANCE=dark
```

Move the window onto the Retina display (System Events `set position`), click with `$S/click x y` (the menu bar icon, a sidebar row, the rainbow swatch), find window ids with `$S/windows "Dock Buddy"`, and capture with `screencapture -o -x -l <id>` (or `-R` for a window with a popover or alert over it). The capture names `compose.py` expects are listed at its top. Then:

```sh
python3 compose.py $S/raw ../../Documentation/AppStore
```

Only Apple's own apps appear: `seed.py` puts every other app on the Mac in the test settings' left-out list, so suggestions never offer it (5.2.1). No prices or "free" in any frame (2.3.7, 2.3.14).
