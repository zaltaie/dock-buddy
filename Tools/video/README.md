# The videos

The setup video (47 s), the cut for Reddit (35 s) and the loop at the top of the README. Every frame of the app is the real app in test mode, recorded on a second, virtual display. It is driven through Accessibility with a drawn pointer, so the takes can run while you keep working: your Dock, your pointer and your keyboard are never touched.

## What's here

| File | What it does |
|---|---|
| `vdisplay16x9.m` | Makes a 1920 × 1080 Retina virtual display and prints its ID. |
| `wall.swift` | Sets that display's wallpaper to a picture: a flat near-white, #F5F5F7, the videos' backdrop. |
| `record.swift` | Records one display to HEVC with ScreenCaptureKit. Prints when the first frame landed. |
| `ui.swift` | Finds and presses controls through Accessibility. |
| `pointer.swift` | Draws an arrow pointer on the virtual display and moves it on command. |
| `stage.m` | A library loaded into the test copy only, so its window draws as the front one while another app has the keyboard. Never part of the app. |
| `lib.sh`, `take_a.sh`, `take_b.sh` | The takes: the welcome from a crowded Dock to Apply, and the main window changing a folder's look. |
| `compose.py` | A JSON timeline in, a 1920 × 1080, 60 fps H.264 video out: cards, captions, cuts. `TIMELINE.txt` lists every option. |
| `stills.py` | The two scenes the takes can't record (the install window, the menu bar panel) as cards on the backdrop. |
| `setup.json`, `reddit.json`, `demo.json` | The three timelines. |

`work/` holds what the takes and renders make, and `fonts/` the type; neither is in git. The type is [Inter](https://github.com/google/fonts/tree/main/ofl/inter) (SIL Open Font License), near to the system's own face, which Apple licenses for interfaces and not for videos: put `Inter[opsz,wght].ttf` at `fonts/inter/Inter-opsz-wght.ttf`. The timelines name the font, its weights and the near-white cards; `compose.py` alone defaults to orange cards in Archivo.

## Make them again

Needs `ffmpeg`, and Python 3 with Pillow and numpy. Screen Recording and Accessibility must be allowed for the terminal you run this from.

```sh
cd Tools/video && mkdir -p work
swift build --package-path ../..                      # the debug build has test mode
clang -fobjc-arc -framework Foundation -framework CoreGraphics vdisplay16x9.m -o work/vdisplay16x9
clang -dynamiclib -fobjc-arc -framework AppKit stage.m -o work/stage.dylib
for t in record ui pointer wall; do swiftc -O $t.swift -o work/$t; done
work/vdisplay16x9 &                                   # prints the display's ID; leave it running
```

Make the test copy the way `Tools/store-screenshots/README.md` describes, in `~/.dockbuddy-video/Dock Buddy.app` (a hidden folder at the top of your home folder: copies on the Desktop or in Documents stall on a permission prompt). Put `work/stage.dylib` beside it and sign both with `codesign -s - --force`. Then:

```sh
export DOCKBUDDY_VIDEO_DISPLAY=<the ID>               # and DOCKBUDDY_VIDEO_LEFT if the display isn't at x = -1920
bash take_a.sh                                        # work/a.mov and a.marks: when each click landed
bash take_b.sh                                        # work/b.mov
python3 stills.py                                     # work/dmg-still.png, work/menubar-still.png
python3 compose.py setup.json  --frames work/frames   # work/setup.mp4
python3 compose.py reddit.json                        # work/reddit.mp4
python3 compose.py demo.json && python3 compose.py demo.json --no-render \
    --gif ../../Documentation/media/demo.gif --gif-width 960 --gif-fps 15
```

The `in` and `out` times in the timelines are seconds into a take. After a new take, read them off `work/a.marks` (each line is a clock time; subtract `first_frame_unix` in `work/a.mov.log`).

Two scenes aren't made by the takes; `stills.py` builds both as cards. The install window is the art from `Documentation/media/install.png`. The menu bar panel is `work/menubar-open.png`, a capture of the virtual display with the panel open: it opens only with a real click on Buddy in the menu bar, so make that capture when nobody else is using the Mac. `stills.py` paints out every menu bar icon but Buddy's, and the capture itself stays out of git.

## Rules the takes keep

- Test mode only (`DOCKBUDDY_SANDBOX`). A release build reads your real Dock; never point these scripts at one.
- Presses go through Accessibility (`ui press`). Nothing posts a key or a click to whatever app is in front.
- Only Apple's own apps appear: `seed.py` hides every other app on the Mac from suggestions.
