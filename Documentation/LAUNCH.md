# Launch checklist

From a private project to a public Mac app. Tick each box in order; the later ones assume the earlier ones are done.

## 1. Ready to share (done December 7, 2026)

- [x] Code public at https://github.com/zaltaie/dock-buddy
- [x] Notarized DMG on GitHub Releases. Share this link: https://github.com/zaltaie/dock-buddy/releases/latest/download/Dock-Buddy.dmg
- [x] Website at https://dock-buddy.pages.dev (Cloudflare Pages, source in `website/`, published by GitHub Actions) with Download, Privacy and Support pages and a link preview image. The old GitHub Pages addresses forward there
- [x] Updates: every downloaded copy checks daily and installs signed updates (`RELEASING.md`)
- [x] Issue forms for bug reports and ideas
- [x] Privacy policy in the app (Help → Privacy Policy), on the website and in `PRIVACY.md`

## 2. Before you announce it (only you can do these)

- [ ] **Back up the update key** to your password manager (`RELEASING.md` → The update key). Lose it and no one gets updates.
- [ ] **Try the download on another Mac**, or in a new user account on this one (System Settings → Users & Groups). Download from the website, open the DMG, drag to Applications, open, Continue, Apply. A first-time user's experience is the launch.
- [ ] **Pick a license** (see "License" below), add it as `LICENSE`, and say so in the README.
- [ ] **Set the repo's social preview**: GitHub → the repo → Settings → Social preview → upload `docs/og.png`. Links to the repo then show the picture.
- [x] **A screen recording** (December 8, 2026): a 35-second cut for Reddit and a setup video on the release page (`Dock-Buddy-Setup.mp4`), with a short loop at the top of the README. Recorded in test mode, so they show Apple's apps, not yours.

## 3. Mac App Store (in progress in another session)

- [ ] Create the app record in App Store Connect, upload with `./build.sh --testflight` (`APP_STORE.md`)
- [x] Privacy Policy URL: https://dock-buddy.pages.dev/privacy
- [x] Support URL: https://dock-buddy.pages.dev/support
- [ ] App Privacy: "Data Not Collected"
- [ ] Price (see the monetization notes you were given), screenshots, review notes from `APP_STORE.md`

## 4. Launch day

Post on one day, in the morning US Pacific time, and stay around to answer for the day.

- [ ] **Show HN** on Hacker News: "Show HN: Dock Buddy – iOS-style folders for the Mac Dock". Open source, private, no account: that crowd likes all three.
- [ ] **Reddit**: r/macapps (the main one for this), then r/MacOS. Lead with the recording.
- [ ] **Product Hunt**: icon, tagline, the recording, 3–5 screenshots; a first comment that says why you made it.
- [ ] **X / Threads / Mastodon / Bluesky**: the recording and the link.
- [ ] Mac sites that cover small apps (MacStories, 9to5Mac, the MacRumors forums): a short note with the recording, the link and one line on what's different.

## 5. After launch

- [ ] Answer every issue in the first week, even with "thanks, looking into it".
- [ ] Ship a 1.0.1 within a week or two with the first fixes (`RELEASING.md`). It also proves updates work end to end.
- [ ] **Homebrew**: once the repo is popular enough for homebrew/cask's notability rule (stars and forks; the bar is higher when you submit your own app), submit a cask so people can `brew install --cask dock-buddy`. Before that, a tap of your own works: a repo named `homebrew-tap` with `Casks/dock-buddy.rb`, installed with `brew install --cask zaltaie/tap/dock-buddy`.
- [ ] Ask for a star in the README and on the website. Inside the app, stay quiet.

## License

With no license, the code is visible but nobody may reuse it. Pick one before announcing:

- **GPL-3.0**: anyone may read, change and share it, but changed versions must stay open under the GPL. That stops a closed copy being sold on the App Store, while you, as the owner, can still sell your own. Used by Ice, AltTab and IINA.
- **MIT**: anyone may do anything with it, including selling a copy. Simplest and most popular, but a paid store edition then competes with free rebuilds. Used by Maccy, Rectangle and Stats.
- **Source available**, such as PolyForm Noncommercial: readable, not open source. Fine for showing your work; Hacker News and r/macapps will notice.
