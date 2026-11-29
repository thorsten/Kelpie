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
  dependencies. The only JavaScript is the small script of the theme switch.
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
| `site/theme.js` | the theme switch, used by all four pages |
| `site/images/` | `ipad.png`, `mac.png`, the app icon, the favicon |
| `site/.nojekyll` | keeps Pages from running Jekyll |
| `.github/workflows/pages.yml` | deploys `site/` |

The screenshots are copies of `docs/images/ipad.png` and `docs/images/mac.png`; the icon
comes from `KelpieMac/Assets.xcassets/AppIcon.appiconset`. All links between pages are
relative, so the site works under the path `/Kelpie/` and from a local web server alike.

## Start page

Both languages have the same sections in the same order:

1. Header: icon, name, language switch, theme switch, link to the repository.
2. Hero: one sentence of benefit, a button "Download the Mac app" (releases page), a
   button "Source code" (repository), and below them the iPad screenshot.
3. The four colors: gray off, green ready, orange working, red needs you; one sentence
   each. The color values are those of `KelpiePad/DeckView.swift`; orange is a little
   darker than in the app (`#a36100`), because white text on the app's orange reaches a
   contrast of only 4.2:1.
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

A light and a dark mode, with a switch in the header of every page.

- Without a choice the page follows the visitor's system (`prefers-color-scheme`).
- The switch is one button that changes to the other mode. The choice is kept in
  `localStorage` under the key `kelpie-theme` (`light` or `dark`) and applies to all four
  pages. Nothing else is stored, and nothing is sent anywhere.
- The chosen mode is the attribute `data-theme` on `<html>`. `theme.js` is loaded in
  `<head>` without `defer`, so the attribute is set before the first paint and the page
  does not flash in the wrong mode.
- The button is a `<button>` with an `aria-label` in the page's language that names what
  a press does ("Switch to light mode"), and `aria-pressed` is not used, because the
  label already changes. It carries the attribute `hidden` in the HTML and the script
  removes it, so without JavaScript there is no dead button and the page simply follows
  the system.
- If `localStorage` is not available (private mode, blocked), the switch still works for
  the page that is open.
- `color-scheme` is set in the stylesheet together with the colors, so the browser's own
  surfaces (scroll bars, form controls) follow the chosen mode as well.

- Dark: like the apps, background near `#121212`, light text.
- Light: background near white, dark text.

All colors are custom properties in `style.css`: set once for light, overridden for
dark both in `@media (prefers-color-scheme: dark)` for `:root:not([data-theme="light"])`
and for `:root[data-theme="dark"]`. No rule below that names a color directly.
The four state colors are the only accents and keep their hue in both modes; in each mode
text on them and text on the page background reaches a contrast of at least 4.5:1.

The screenshots show the apps' dark interface in both modes. They stand in a frame with
a border, so they do not look like a hole in the light page. `theme-color` is given once
per mode, and the script sets it to the chosen mode.

System font stack, no web fonts. Responsive down to phone width.
`prefers-reduced-motion` switches off the one animation (the pulsing red tile). Each page
has `lang`, a `hreflang` pair to its other-language version, a description and Open Graph
tags.

## Legal notice

`site/de/impressum.html` holds the "Angaben gemäß § 5 DDG" with name, address and
e-mail, and a short "Datenschutz" section: the page itself sets no cookies, loads nothing
from other servers and collects nothing; GitHub as the host processes IP addresses in
its server logs. It also says that the theme switch keeps the chosen mode in the
browser's local storage, that this entry stays on the device, and how to remove it. `site/legal.html` says the same in English. The text is not legal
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
- Check the switch: it changes the mode, the choice survives a reload and a change of
  page and language, and with JavaScript switched off the button is absent and the page
  follows the system.
- Check that every internal link and every image resolves.
- No Swift code changes, so the Xcode builds are not affected.

## Out of scope

A custom domain, a blog, a changelog page, analytics.
