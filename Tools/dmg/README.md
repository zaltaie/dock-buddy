# The DMG window

What people see when they open `Dock-Buddy.dmg` or `Dock-Buddy-Intel.dmg`: one orange window, Dock Buddy on the left, Applications on the right, an arrow between them and "Drag Dock Buddy to Applications" above. `./build.sh --dmg` makes it; to pack any build by hand:

```sh
Tools/dmg/make-dmg.sh "build/Dock Buddy.app" build/Dock-Buddy-test.dmg
```

- `background.swift` draws the art at 1x and 2x (660 x 400 pt). `make-dmg.sh` renders it on every build and joins both sizes into one TIFF (`tiffutil -cathidpicheck`), so no picture is checked in.
- `settings.py` is the window for [dmgbuild](https://github.com/dmgbuild/dmgbuild): size, 128 pt icons, 13 pt names, where each icon sits, no toolbar or sidebar, the app's icon on the disk. `make-dmg.sh` installs dmgbuild (pinned) into `build/dmgtools` the first time.
- `make-dmg.sh` checks that the app inside the DMG still passes `codesign --verify --deep --strict`.

## Changing the art

- Icon positions live in both `settings.py` (`icon_locations`) and `background.swift` (`app`, `applications`): change them together.
- Finder writes the icons' names itself and a DMG can't choose their color. On this Mac (macOS 27, dark mode, 2026-12-07) they came out black; other versions may use white in dark mode. The band under the icons (y 262 to 306) is one burnt orange, #C8500A, at 4.6:1 against both. Keep it, and keep the glow out of it.
- The window is 432 pt tall for 400 pt of art: Finder's title bar takes 32. Someone with the path bar on for every window gets it here too (Finder ignores the DMG's setting), covering the bottom 28 pt, so nothing goes there.
- The white title needs 3:1 on what's behind it (3.3:1 now); the arrow 3:1 (3.5:1 or more).
- Look at it in a real Finder window, in light and dark mode, before releasing: `open build/Dock-Buddy-test.dmg`.
