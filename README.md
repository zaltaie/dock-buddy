<p align="center">
  <img src="Documentation/media/icon.png" width="160" alt="Dock Buddy icon">
</p>

<h1 align="center">Dock Buddy</h1>

<p align="center">iPhone-style folders for your Mac's Dock.</p>

<p align="center">
  <a href="https://github.com/zaltaie/dock-buddy/releases/latest/download/Dock-Buddy.dmg"><b>Download</b></a> ·
  <a href="https://dock-buddy.pages.dev">Website</a> ·
  <a href="Documentation/GUIDE.md">Guide</a> ·
  <a href="https://github.com/zaltaie/dock-buddy/releases">Releases</a>
</p>

<p align="center">Free and open source · macOS 26 or later · Apple silicon and Intel</p>

<p align="center">
  <img src="Documentation/media/demo.gif" width="720" alt="A Dock of 30 apps becomes 15 icons: Dock Buddy sorts the apps into folders by kind and leaves the most-used ones out">
</p>

## Features

- Sorts the apps already in your Dock into folders by kind, and leaves your most-used apps where they are
- Folders open in the Dock as a grid, like on iPhone. Your apps never move, so their updates keep working
- The same folders in the menu bar, with search
- A look for each folder: Glass, Paper, Graphite, five colors, or your own
- Edit → Undo takes back any change, and File → Restore Previous Dock puts your old Dock back
- No account, no analytics, no ads. Nothing leaves your Mac

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/media/window-dark.png">
  <img src="Documentation/media/window-light.png" alt="Dock Buddy's window: a folder with its apps, and a preview of the Dock with seven folders">
</picture>

## Install

1. Download [Dock-Buddy.dmg](https://github.com/zaltaie/dock-buddy/releases/latest/download/Dock-Buddy.dmg) and drag Dock Buddy to Applications.
2. Open it, choose your folders and click Apply.

It's notarized by Apple and updates itself. There's a [47-second setup video](https://github.com/zaltaie/dock-buddy/releases/download/v1.2/Dock-Buddy-Setup.mp4) too.

To uninstall, delete each folder in Dock Buddy (its apps go back to your Dock), then move the app to the Trash.

## Build

```sh
git clone https://github.com/zaltaie/dock-buddy.git
cd dock-buddy
./build.sh --install
```

Swift and SwiftUI. The one dependency is [Sparkle](https://sparkle-project.org), for updates. How it works, the tests and releases: [DEVELOPING.md](Documentation/DEVELOPING.md).

## Contributing

Bugs and ideas go in [Issues](https://github.com/zaltaie/dock-buddy/issues). Before a pull request, read [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[GPL-3.0](LICENSE) · [Privacy policy](https://dock-buddy.pages.dev/privacy)
