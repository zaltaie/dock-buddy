<img src="Documentation/AppIcon.png" width="96" alt="Dock Buddy icon">

# Dock Buddy

**iPhone-style folders for your Mac's Dock.** One click sorts your apps into folders, and your Dock gets its room back.

### [Download for Mac](https://github.com/zaltaie/dock-buddy/releases/latest/download/Dock-Buddy.dmg)

Free and open source. macOS 26 or later, Apple silicon and Intel. Notarized by Apple. Collects no data.

![A Dock of 30 apps becomes 15 icons: Dock Buddy sorts the apps into folders by kind and leaves the most-used out, then you pick a look and click Apply](Documentation/media/demo.gif)

## What you get

- **A tidy Dock in one click.** Dock Buddy sorts the apps already in your Dock into folders by kind and leaves your most-used apps out. Leave out any folder you like, pick a look, click Apply.
- **Folders that open like an iPhone's.** Click one in the Dock and its apps open in a grid. The apps never move, so their updates keep working.
- **Your folders in the menu bar.** Click Buddy from any app, or type a few letters and press Return.
- **A look for every folder.** Glass, Paper, Graphite, five colors, or your own from a color pad.
- **Nothing you can't undo.** Edit → Undo takes back any change. File → Restore Previous Dock puts your Dock back as it was.
- **Private.** No account, no analytics, no ads. Your folders and settings stay on your Mac.

## Set up in a minute

1. [Download Dock Buddy](https://github.com/zaltaie/dock-buddy/releases/latest/download/Dock-Buddy.dmg) and open **Dock-Buddy.dmg**.
2. Drag **Dock Buddy** onto **Applications**.

   <img src="Documentation/DMG-window.png" width="480" alt="The Dock Buddy disk's window: drag Dock Buddy to Applications">

3. Open Dock Buddy, choose your folders, and click **Apply**.

Prefer to watch? [The setup video](https://github.com/zaltaie/dock-buddy/releases/download/v1.2/Dock-Buddy-Setup.mp4) is 47 seconds.

## Make it yours

- **Make a folder:** drag one app onto another in the Dock at the bottom of the window.
- **Add or remove apps:** drag them in from Finder, or drag one back onto the Dock to take it out.
- **Change a look:** click a folder's big icon.
- **Choose where a folder lives:** the Dock, the menu bar, or both.

Every feature, with shortcuts: [the guide](Documentation/GUIDE.md).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Screenshot-dark.png">
  <img src="Documentation/Screenshot-light.png" alt="Dock Buddy's window: a Work folder with its apps, and a big preview of the Dock with seven folders">
</picture>

## Uninstall

Delete each folder in Dock Buddy and its apps go back to your Dock. Then quit Dock Buddy and move it to the Trash.

## Open source

Dock Buddy is free software under the [GPL-3.0](LICENSE). It is written in Swift and SwiftUI, and all of it is here:

```sh
git clone https://github.com/zaltaie/dock-buddy.git
cd dock-buddy
./build.sh --install
```

How it works, the tests and the release steps are in [Documentation/DEVELOPING.md](Documentation/DEVELOPING.md). Found a bug or have an idea? [Open an issue](https://github.com/zaltaie/dock-buddy/issues).

[Website](https://dock-buddy.pages.dev) · [Support](https://dock-buddy.pages.dev/support) · [Privacy](https://dock-buddy.pages.dev/privacy)
