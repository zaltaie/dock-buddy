#!/usr/bin/env python3
"""Seeds a test-mode folder for Dock Buddy's App Store captures.

    python3 seed.py messy <dir>   a crowded Dock of Apple's own apps, no folders (the welcome)
    python3 seed.py tidy <dir>    the same apps tucked into folders, each with its own look

Then run the debug build against it, so the real Dock is never touched:
    DOCKBUDDY_SANDBOX=<dir> DOCKBUDDY_APPEARANCE=dark .build/debug/DockBuddy

Only Apple's apps appear (no other company's icons in store art, 5.2.1): every other app on
this Mac goes in the test settings' leftOutApps, so suggestions never offer it.
"""
import json
import os
import plistlib
import subprocess
import sys
import urllib.parse

DOMAIN = "local.dockbuddy.test"   # the debug build's settings in test mode (Prefs.store)

APPS = {
    "Apps": "/System/Applications/Apps.app",
    "Safari": "/Applications/Safari.app",
    "Messages": "/System/Applications/Messages.app",
    "Mail": "/System/Applications/Mail.app",
    "Maps": "/System/Applications/Maps.app",
    "Photos": "/System/Applications/Photos.app",
    "FaceTime": "/System/Applications/FaceTime.app",
    "Phone": "/System/Applications/Phone.app",
    "Calendar": "/System/Applications/Calendar.app",
    "Contacts": "/System/Applications/Contacts.app",
    "Reminders": "/System/Applications/Reminders.app",
    "Notes": "/System/Applications/Notes.app",
    "Freeform": "/System/Applications/Freeform.app",
    "Journal": "/System/Applications/Journal.app",
    "TV": "/System/Applications/TV.app",
    "Music": "/System/Applications/Music.app",
    "Podcasts": "/System/Applications/Podcasts.app",
    "News": "/System/Applications/News.app",
    "Books": "/System/Applications/Books.app",
    "Stocks": "/System/Applications/Stocks.app",
    "App Store": "/System/Applications/App Store.app",
    "Weather": "/System/Applications/Weather.app",
    "Calculator": "/System/Applications/Calculator.app",
    "Clock": "/System/Applications/Clock.app",
    "Shortcuts": "/System/Applications/Shortcuts.app",
    "TextEdit": "/System/Applications/TextEdit.app",
    "Preview": "/System/Applications/Preview.app",
    "Image Playground": "/System/Applications/Image Playground.app",
    "Photo Booth": "/System/Applications/Photo Booth.app",
    "Voice Memos": "/System/Applications/VoiceMemos.app",
    "Xcode": "/Applications/Xcode.app",
    "TestFlight": "/Applications/TestFlight.app",
    "SF Symbols": "/Applications/SF Symbols.app",
    "System Settings": "/System/Applications/System Settings.app",
}

MESSY = ["Apps", "Safari", "Messages", "Mail", "Maps", "Photos", "FaceTime", "Calendar", "Contacts",
         "Reminders", "Notes", "Freeform", "TV", "Music", "Podcasts", "News", "App Store", "Books",
         "Weather", "Calculator", "Xcode", "Preview", "Image Playground", "Journal", "Shortcuts",
         "TextEdit", "Clock", "Photo Booth", "Voice Memos", "System Settings"]

KEPT = ["Apps", "Safari", "Maps", "App Store", "System Settings"]   # left in the tidy Dock


def dots(*pairs):
    return [{"hue": h, "vivid": v} for h, v in pairs]


# Folder name (short ones people use; each still matches its kind, AppGroup.aliases), apps, look (as Model.swift's TileLook and LookPreset encode them).
FOLDERS = [
    ("Social", ["Messages", "Mail", "FaceTime", "Phone", "Contacts"],
     {"kind": "color", "dots": dots((0.53, 0.55), (0.62, 0.85)), "grain": 0.35}),            # Ocean
    ("Work", ["Calendar", "Reminders", "Notes", "Freeform", "Journal"],
     {"kind": "color", "dots": dots((0.09, 0.7), (0.96, 0.75)), "grain": 0.35}),             # Sunrise
    ("Media", ["Music", "TV", "Podcasts", "Photo Booth"],
     {"kind": "color", "dots": dots((0.74, 0.5), (0.84, 0.8)), "grain": 0.35}),              # Grape
    ("Creative", ["Photos", "Preview", "Image Playground"],
     {"kind": "color", "dots": dots((0.38, 0.45), (0.47, 0.7)), "grain": 0.35}),             # Mint
    ("Reading", ["News", "Books", "Stocks"],
     {"kind": "color", "dots": dots((0.16, 0.6), (0.1, 0.8)), "grain": 0.35}),               # Lemon
    ("Utilities", ["Weather", "Calculator", "Clock", "Shortcuts", "TextEdit", "Voice Memos"],
     {"kind": "graphite", "dots": [], "grain": 0}),                                          # Graphite
    ("Code", ["Xcode", "TestFlight", "SF Symbols"],
     {"kind": "glass", "dots": [], "grain": 0}),                                             # Glass
]

LEGACY = {"paper": "light", "graphite": "dark"}


def url(path, directory=True):
    return "file://" + urllib.parse.quote(os.path.realpath(path)) + ("/" if directory else "")


def app_tile(name):
    return {"tile-type": "file-tile",
            "tile-data": {"file-data": {"_CFURLString": url(APPS[name]), "_CFURLStringType": 15},
                          "file-label": name, "file-type": 41}}


def folder_tile(path, name):
    return {"tile-type": "directory-tile",
            "tile-data": {"file-data": {"_CFURLString": url(path), "_CFURLStringType": 15},
                          "file-label": name, "file-type": 2, "displayas": 1, "showas": 2,
                          "arrangement": 1, "preferreditemsize": -1}}


def bundle_id(app):
    try:
        with open(os.path.join(app, "Contents/Info.plist"), "rb") as f:
            return plistlib.load(f).get("CFBundleIdentifier")
    except Exception:
        return None


def other_companies_apps():
    """Every app the catalog would see that isn't Apple's (AppInfo.installed's folders)."""
    roots = ["/Applications", "/System/Applications", os.path.expanduser("~/Applications")]
    keys = set()

    def walk(folder, depth):
        try:
            items = os.listdir(folder)
        except OSError:
            return
        for item in items:
            path = os.path.join(folder, item)
            if item.endswith(".app"):
                bid = bundle_id(path)
                if bid and not bid.lower().startswith("com.apple."):
                    keys.add(bid.lower())
            elif depth > 0 and os.path.isdir(path) and not item.startswith("."):
                walk(path, depth - 1)

    for root in roots:
        walk(root, 1)
    return sorted(keys)


def defaults(*args):
    subprocess.run(["defaults", *args], check=False, stderr=subprocess.DEVNULL)


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("messy", "tidy"):
        sys.exit(__doc__)
    state, root = sys.argv[1], os.path.abspath(sys.argv[2])
    subprocess.run(["rm", "-rf", root], check=True)
    os.makedirs(root)
    for name, path in APPS.items():
        if not os.path.exists(path):
            sys.exit(f"Missing {name}: {path}")

    others = []
    if state == "messy":
        apps = [app_tile(n) for n in MESSY]
    else:
        apps = [app_tile(n) for n in KEPT]
        home = os.path.join(root, "Dock Folders")
        meta = {}
        for name, members, look in FOLDERS:
            folder = os.path.join(home, name)
            os.makedirs(folder)
            for app in members:
                os.symlink(APPS[app], os.path.join(folder, app + ".app"))
            others.append(folder_tile(folder, name))
            meta[name] = {"look": look, "style": LEGACY.get(look["kind"], "frosted"),
                          "hideApps": True, "removed": [], "inMenuBar": True}
        with open(os.path.join(home, ".dockfolders.json"), "w") as f:
            json.dump(meta, f)
        with open(os.path.join(home, ".dockorder.json"), "w") as f:
            json.dump([bundle_id(APPS[n]).lower() for n in MESSY], f)

    with open(os.path.join(root, "com.apple.dock.plist"), "wb") as f:
        plistlib.dump({"persistent-apps": apps, "persistent-others": others, "tilesize": 64}, f)

    # Fresh test settings: the welcome for the messy Dock, straight to the window for the tidy one.
    defaults("delete", DOMAIN)
    defaults("write", DOMAIN, "onboarded", "-bool", "false" if state == "messy" else "true")
    defaults("write", DOMAIN, "autoApply", "-bool", "true")
    defaults("write", DOMAIN, "playSounds", "-bool", "false")
    defaults("write", DOMAIN, "launcherSize", "large")
    defaults("write", DOMAIN, "suggestionsExpanded", "-bool", "false")
    defaults("write", DOMAIN, "leftOutApps", "-array", *other_companies_apps())
    print(f"Seeded a {state} Dock in {root}")


if __name__ == "__main__":
    main()
