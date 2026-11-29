# Marketing site for Kelpie

Date: 2026-11-29

## Purpose

A public page that tells Herdr users with a Mac and an iPad what Kelpie does and gets
them to the next step: download the Mac app from the releases page, and build the iPad
app themselves. It is hosted on GitHub Pages at `https://thorsten.github.io/Kelpie/` and
carries the legal notice ("Impressum") that German law requires.

## Decisions

- German and English, as two sets of static pages with a language switch. English is the
  start page, German lives under `de/`.
- Handwritten HTML and one stylesheet in a new folder `site/`. No build step, no
  JavaScript, no dependencies.
- Published by a GitHub Actions workflow of its own. `docs/` (specification, findings,
  prototype) is not published.
- The operator is a private person. The legal notice names Thorsten Rinne,
  Hermann-Hesse-Straße 16, 86830 Schwabmünchen, Deutschland, e-mail thorsten@rinne.info.

## Files

| Path | Contents |
|---|---|
| `site/index.html` | start page, English |
| `site/de/index.html` | start page, German |
| `site/legal.html` | legal notice and privacy, English |
| `site/de/impressum.html` | Impressum and Datenschutz, German |
| `site/style.css` | the one stylesheet, used by all four pages |
| `site/images/` | `ipad.png`, `mac.png`, the app icon, the favicon |
| `site/.nojekyll` | keeps Pages from running Jekyll |
| `.github/workflows/pages.yml` | deploys `site/` |

The screenshots are copies of `docs/images/ipad.png` and `docs/images/mac.png`; the icon
comes from `KelpieMac/Assets.xcassets/AppIcon.appiconset`. All links between pages are
relative, so the site works under the path `/Kelpie/` and from a local web server alike.

## Start page

Both languages have the same sections in the same order:

1. Header: icon, name, language switch, link to the repository.
2. Hero: one sentence of benefit, a button "Download the Mac app" (releases page), a
   button "Source code" (repository), and below them the iPad screenshot.
3. The four colors: gray off, green ready, orange working, red needs you; one sentence
   each. The color values are those of `KelpiePad/DeckView.swift`.
4. What it does: a tap starts or stops the agent; progress and time in state; a symbol
   per space; notification on the Mac and a pulsing button when a space needs you; the
   menu bar app that works without an iPad, with the Mac screenshot.
5. USB only: the connection runs over the cable, nothing listens on the network.
6. How to start: the three steps from the README, with the plain statement that there is
   no download for the iPad app and it is built with one's own Apple developer account.
7. Requirements (macOS 14 with Herdr and `hc`, iPadOS 17), MIT license, footer with the
   link to the legal notice.

The texts are taken from `README.md`; nothing is claimed that the README does not say.

## Look

A light and a dark mode. The page follows the setting of the visitor's system
(`prefers-color-scheme`); there is no switch on the page, because that would need
JavaScript and a stored choice. `<meta name="color-scheme" content="light dark">` makes
the browser's own surfaces (scroll bars, form controls) follow as well.

- Dark: like the apps, background near `#121212`, light text.
- Light: background near white, dark text.

All colors are custom properties in `style.css`, set once for light and overridden in one
`@media (prefers-color-scheme: dark)` block; no rule below that names a color directly.
The four state colors are the only accents and keep their hue in both modes; in each mode
text on them and text on the page background reaches a contrast of at least 4.5:1.

The screenshots show the apps' dark interface in both modes. They stand in a frame with
a border, so they do not look like a hole in the light page. `theme-color` is given once
per mode.

System font stack, no web fonts. Responsive down to phone width.
`prefers-reduced-motion` switches off the one animation (the pulsing red tile). Each page
has `lang`, a `hreflang` pair to its other-language version, a description and Open Graph
tags.

## Legal notice

`site/de/impressum.html` holds the "Angaben gemäß § 5 DDG" with name, address and
e-mail, and a short "Datenschutz" section: the page itself sets no cookies, loads nothing
from other servers and collects nothing; GitHub as the host processes IP addresses in
its server logs. `site/legal.html` says the same in English. The text is not legal
advice and is for the operator to check.

## Deployment

`.github/workflows/pages.yml` runs on a push to `main` that changes `site/**` or the
workflow itself, and on manual dispatch. It uploads `site/` with
`actions/upload-pages-artifact` and publishes with `actions/deploy-pages`, with the
permissions `pages: write` and `id-token: write` and a concurrency group so that two
deployments do not overlap.

One step is manual and done once: in the repository settings under Pages, set the source
to "GitHub Actions".

## Verification

- Serve `site/` locally with `python3 -m http.server` and look at all four pages at
  desktop and phone width, each in light and in dark mode.
- Check that every internal link and every image resolves.
- No Swift code changes, so the Xcode builds are not affected.

## Out of scope

A custom domain, a blog, a changelog page, analytics.
