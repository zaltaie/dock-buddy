# Dock Buddy website

**Live:** https://dock-buddy.pages.dev (Cloudflare Pages, project `dock-buddy`)

Plain HTML, CSS and one script. No build step and no dependencies: what's in `public/` is what's online.

## Change something

1. Edit a file in `public/`.
2. Push to `main` (or open a pull request).

That's it. GitHub Actions (`.github/workflows/website.yml`) publishes `public/` to Cloudflare within a minute of a push to `main`. A pull request gets its own preview address first; it's on the run's summary page and in the pull request's Deployments.

To look at it on your Mac first:

```sh
cd website/public && python3 -m http.server 8000   # then open http://localhost:8000
```

(The short links in `_redirects`, such as `/download`, only work once it's online.)

## Where things are

| To change | Edit |
|---|---|
| Headline, steps, Safe to try, FAQ, the call to action | `public/index.html`; each section is marked with an `id` (`how`, `safe`, `faq`) |
| Where **Download** goes (every button uses `/download`) | `public/_redirects` |
| Support page and its common questions | `public/support.html` |
| Privacy policy (keep it in step with `Documentation/PRIVACY.md`, and change the date) | `public/privacy.html` |
| Colors, type, spacing | the top of `public/assets/site.css` |
| The scroll story: which apps, which folders, the timing | the top of `public/assets/dock.js` (`NAMES`, `KEEP`, `FOLDERS`, `OPEN`, `MESSY`, `BADGES`, `T`) |
| The app icons in the story (light and dark) | `public/assets/apps/`; render them again from your Mac with `website/tools/icons.sh` |
| The screenshot, icon and link preview picture | `public/assets/` (`screenshot-light.png`, `screenshot-dark.png`, `icon.png`, `og.png`) |
| Security headers and caching | `public/_headers` |

**Add an app to the story:** run `website/tools/icons.sh name=/System/Applications/Name.app`, then add `name` to `NAMES`, `MESSY` and a folder (or `KEEP`) in `dock.js`. Use Apple's own apps, so no other company's logo is on the site.

**Add a question to the FAQ:** copy one `<details>…</details>` block in `index.html` and change its question and answer.

**When Dock Buddy is on the Mac App Store:** in `_redirects`, remove the `#` before `/app-store`, and add a button or link to `/app-store` where you want it.

## App Store Connect

Set in App Store Connect (Dock Buddy, app 6844244443):

- **Privacy Policy URL:** https://dock-buddy.pages.dev/privacy
- **Support URL:** https://dock-buddy.pages.dev/support
- **Marketing URL:** left empty on purpose: the site offers the free download, and the store edition is planned as paid (`Documentation/APP_STORE.md`).

## Setup (done once, December 7, 2026)

- Cloudflare Pages project `dock-buddy`, production branch `main`. Created as a classic Pages project (`wrangler pages project create … --force`) so it keeps the `pages.dev` address; new Wrangler versions would otherwise make a Worker instead.
- GitHub repository secrets, set once (until they're set, the workflow checks the pages and skips the deploy):
  1. Make a token at https://dash.cloudflare.com/profile/api-tokens → Create Token → Custom token, with the permission **Account · Cloudflare Pages · Edit**.
  2. `gh secret set CLOUDFLARE_API_TOKEN -R zaltaie/dock-buddy` and paste it.
  3. `gh secret set CLOUDFLARE_ACCOUNT_ID -R zaltaie/dock-buddy --body 49fa1b7cd58708d8fdc9ddc18961543b`
- The old GitHub Pages addresses (`docs/`) forward here, so links to `zaltaie.github.io/dock-buddy` keep working.
- A custom domain can be added in the Cloudflare dashboard: Workers & Pages → dock-buddy → Custom domains. Then update the addresses in the `<head>` of each page, `robots.txt`, `sitemap.xml` and App Store Connect.

The font is Archivo (SIL Open Font License, `public/assets/fonts/archivo-OFL.txt`), served from this site. The page loads nothing from other hosts and sets no cookies.
