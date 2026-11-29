# Marketing Site Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A static, bilingual marketing site for Kelpie with a legal notice and a theme switch, published on GitHub Pages at `https://thorsten.github.io/Kelpie/`.

**Architecture:** Four handwritten HTML pages in `site/` share one stylesheet and one small script. A checker written in Python (standard library only) is the test: it verifies links, language markup, the theme switch's markup and color contrast, and it runs before every deployment. A GitHub Actions workflow uploads `site/` to Pages.

**Tech Stack:** HTML, CSS custom properties, plain JavaScript (no framework), Python 3 standard library for the checker, GitHub Actions (`upload-pages-artifact`, `deploy-pages`).

**Spec:** `docs/superpowers/specs/2026-11-29-marketing-site-design.md`

## Global Constraints

- No build step, no dependencies, no web fonts, nothing loaded from another server.
- The only JavaScript is `site/theme.js`.
- Every link between pages and to assets is relative. Absolute URLs are allowed only for `canonical`, `hreflang`, `og:url` and `og:image`, and they start with `https://thorsten.github.io/Kelpie/`.
- Every user-visible text exists in English and German. English is the start page, German lives under `de/`.
- All colors are custom properties in `style.css`; no rule outside the three property blocks names a color.
- Contrast of text against its background is at least 4.5:1 in both modes.
- The theme choice is stored in `localStorage` under `kelpie-theme` with the value `light` or `dark`. Nothing else is stored.
- Texts claim nothing that `README.md` does not say.
- No Swift code changes. Code, comments and documentation are English.
- Commits carry no `Co-Authored-By` line and no tool attribution (`AGENTS.md`). This environment has no git identity; commit with
  `git -c user.name="Thorsten Rinne" -c user.email="thorsten@phpmyfaq.de" commit …`.
- Work happens on the branch `marketing-site`.

## Review Focus

1. The site is served under the path `/Kelpie/`, not at the root: every page, image, stylesheet and script must still load. Pinned by the checker (Task 1: a link that starts with `/` is an error).
2. JavaScript is switched off: there must be no dead button and the page must follow the system. Pinned by the checker (the button carries `hidden` in the HTML) and by the browser check in Task 5.
3. `localStorage` is blocked or throws (private mode): the switch must still change the open page and must not raise an error. Pinned by the browser check in Task 5.
4. The two dark blocks in `style.css` drift apart, so the page looks different when dark is chosen than when the system is dark. Pinned by the checker (both blocks must hold the same values).
5. Long German words on a phone (320 px wide): no horizontal scrolling. Pinned by the browser check in Task 5.

## File Structure

| Path | Responsibility |
|---|---|
| `Scripts/check-site.py` | the test: checks the site, exits 1 with one line per fault |
| `site/style.css` | all layout and all colors, for all four pages |
| `site/theme.js` | applies the stored theme, drives the switch |
| `site/index.html` | start page, English |
| `site/de/index.html` | start page, German |
| `site/legal.html` | legal notice and privacy, English |
| `site/de/impressum.html` | Impressum and Datenschutz, German |
| `site/images/` | `ipad.png`, `mac.png`, `icon.png`, `favicon.png` |
| `site/.nojekyll` | empty; keeps Pages from running Jekyll if the source is ever a branch |
| `.github/workflows/pages.yml` | checks and publishes `site/` |
| `.github/workflows/ci.yml` | gets one step that runs the checker on pull requests |
| `README.md`, `AGENTS.md` | name the site, the checker and the workflow |

---

### Task 1: The checker and the assets

**Files:**
- Create: `Scripts/check-site.py`
- Create: `site/.nojekyll`, `site/images/ipad.png`, `site/images/mac.png`, `site/images/icon.png`, `site/images/favicon.png`

**Interfaces:**
- Produces: `python3 Scripts/check-site.py site` prints one line per fault and exits 1, or prints `site ok` and exits 0. Later tasks run it as their test.
- Produces: the names the checker expects from later tasks: the four pages, `style.css`, `theme.js`; a `<button id="theme-toggle" type="button" hidden data-to-light="…" data-to-dark="…">`; the custom properties `--bg`, `--surface`, `--text`, `--muted`, `--off`, `--idle`, `--busy`, `--blocked`, `--on-state`.

- [ ] **Step 1: Write the checker**

<!-- file: Scripts/check-site.py -->
```python
#!/usr/bin/env python3
"""Checks the static site before it is published.

Usage: python3 Scripts/check-site.py site

Prints one line per fault and exits 1, or prints "site ok" and exits 0.
Uses the standard library only.
"""

import re
import sys
from html.parser import HTMLParser
from pathlib import Path

# The address the site is published at. Absolute URLs below it are checked like
# local files; every other absolute URL may only be the target of a link.
BASE = "https://thorsten.github.io/Kelpie/"

# Page and the language it is written in.
PAGES = {
    "index.html": "en",
    "legal.html": "en",
    "de/index.html": "de",
    "de/impressum.html": "de",
}

# English page and its German counterpart.
PAIRS = [("index.html", "de/index.html"), ("legal.html", "de/impressum.html")]

FILES = [
    "style.css",
    "theme.js",
    ".nojekyll",
    "images/ipad.png",
    "images/mac.png",
    "images/icon.png",
    "images/favicon.png",
]

# Text color and the background it stands on.
CONTRAST_PAIRS = [
    ("--text", "--bg"),
    ("--text", "--surface"),
    ("--muted", "--bg"),
    ("--muted", "--surface"),
    ("--on-state", "--off"),
    ("--on-state", "--idle"),
    ("--on-state", "--busy"),
    ("--on-state", "--blocked"),
]

MIN_CONTRAST = 4.5

COLOR_LITERAL = re.compile(r"#[0-9a-fA-F]{3,8}\b|\brgba?\(|\bhsla?\(")
PROPERTY_LINE = re.compile(r"^\s*--[\w-]+\s*:")
SCHEME = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")


class Page(HTMLParser):
    """Collects the tags, the ids and the title of one page."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.tags = []  # (tag, attributes, inside <head>)
        self.ids = set()
        self.title = ""
        self._in_head = False
        self._in_title = False

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        if tag == "head":
            self._in_head = True
        if tag == "title":
            self._in_title = True
        if attributes.get("id"):
            self.ids.add(attributes["id"])
        self.tags.append((tag, attributes, self._in_head))

    def handle_endtag(self, tag):
        if tag == "head":
            self._in_head = False
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.title += data


def parse(path):
    page = Page()
    page.feed(path.read_text(encoding="utf-8"))
    return page


def canonical(rel):
    """The public address of a page: index.html is the directory itself."""
    if rel.endswith("index.html"):
        rel = rel[: -len("index.html")]
    return BASE + rel


def resolve(site, rel, url):
    """Returns (kind, path, fragment); kind is "local", "external" or "absolute"."""
    url, _, fragment = url.partition("#")
    url = url.partition("?")[0]
    if url == "":
        return "local", site / rel, fragment  # a fragment on the page itself
    if url.startswith(BASE):
        path = site / url[len(BASE):]
    elif SCHEME.match(url) or url.startswith("//"):
        return "external", None, fragment
    elif url.startswith("/"):
        return "absolute", None, fragment
    else:
        path = (site / rel).parent / url
    path = path.resolve()
    if path.is_dir():
        path = path / "index.html"
    return "local", path, fragment


def check_page(site, rel, lang, pages, errors):
    def fault(message):
        errors.append(f"{rel}: {message}")

    page = pages[rel]
    tags = page.tags

    html = [a for tag, a, _ in tags if tag == "html"]
    if not html or html[0].get("lang") != lang:
        fault(f'<html> needs lang="{lang}"')
    if not page.title.strip():
        fault("no <title>")

    metas = [a for tag, a, _ in tags if tag == "meta"]
    named = {a.get("name"): a.get("content", "") for a in metas if a.get("name")}
    if not named.get("description", "").strip():
        fault("no meta description")
    if "width=device-width" not in named.get("viewport", ""):
        fault("no meta viewport")

    links = [a for tag, a, _ in tags if tag == "link"]
    canonicals = [a.get("href") for a in links if a.get("rel") == "canonical"]
    if canonicals != [canonical(rel)]:
        fault(f"canonical must be {canonical(rel)}")
    english, german = next(pair for pair in PAIRS if rel in pair)
    wanted = {
        "en": canonical(english),
        "de": canonical(german),
        "x-default": canonical(english),
    }
    found = {a.get("hreflang"): a.get("href") for a in links if a.get("rel") == "alternate"}
    if found != wanted:
        fault(f"hreflang links must be {wanted}")

    # Everything the page points to.
    for tag, attributes, _ in tags:
        targets = [attributes[name] for name in ("href", "src") if attributes.get(name) is not None]
        if tag == "meta" and attributes.get("property") in ("og:image", "og:url"):
            targets.append(attributes.get("content", ""))
        for url in targets:
            kind, path, fragment = resolve(site, rel, url)
            if kind == "absolute":
                fault(f'"{url}" starts with "/"; the site is served under /Kelpie/, use a relative path')
            elif kind == "external":
                is_link = tag == "a" and (url.startswith("https://") or url.startswith("mailto:"))
                if not is_link:
                    fault(f'<{tag}> points to "{url}"; only links may leave the site')
            elif not path.is_file():
                fault(f'"{url}" does not exist')
            elif fragment and path.suffix == ".html":
                target = path.relative_to(site).as_posix()
                target_page = pages.get(target) or parse(path)
                if fragment not in target_page.ids:
                    fault(f'"{url}": no element with id "{fragment}"')

    # The one script: theme.js in <head>, loaded before the first paint.
    scripts = [(a, in_head) for tag, a, in_head in tags if tag == "script"]
    if len(scripts) != 1:
        fault("exactly one <script> is allowed: theme.js")
    for attributes, in_head in scripts:
        src = attributes.get("src", "")
        if not src:
            fault("inline <script> is not allowed")
            continue
        _, path, _ = resolve(site, rel, src)
        if path != site / "theme.js":
            fault(f'<script src="{src}"> must be theme.js')
        if not in_head or "defer" in attributes or "async" in attributes:
            fault("theme.js must be in <head> without defer or async")

    stylesheets = [a.get("href", "") for a in links if a.get("rel") == "stylesheet"]
    if [resolve(site, rel, href)[1] for href in stylesheets] != [site / "style.css"]:
        fault("exactly one stylesheet is allowed: style.css")

    # The theme switch: hidden until the script shows it.
    toggles = [a for tag, a, _ in tags if a.get("id") == "theme-toggle"]
    buttons = [a for tag, a, _ in tags if tag == "button" and a.get("id") == "theme-toggle"]
    if len(toggles) != 1 or len(buttons) != 1:
        fault('exactly one <button id="theme-toggle"> is needed')
    for attributes in buttons:
        if "hidden" not in attributes:
            fault("the theme switch must carry the attribute hidden")
        if attributes.get("type") != "button":
            fault('the theme switch needs type="button"')
        for name in ("data-to-light", "data-to-dark"):
            if not (attributes.get(name) or "").strip():
                fault(f"the theme switch needs {name}")

    for tag, attributes, _ in tags:
        if tag == "img":
            src = attributes.get("src", "")
            if "alt" not in attributes:
                fault(f'<img src="{src}"> has no alt')
            for name in ("width", "height"):
                if not (attributes.get(name) or "").isdigit():
                    fault(f'<img src="{src}"> needs {name}')
        if "style" in attributes:
            fault(f"<{tag}> has a style attribute; styles belong in style.css")

    return named


def luminance(color):
    color = color.strip().lstrip("#")
    if len(color) == 3:
        color = "".join(c * 2 for c in color)
    channels = []
    for i in (0, 2, 4):
        c = int(color[i:i + 2], 16) / 255
        channels.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def properties(css, selector):
    """The custom properties of the first block with this selector, or None."""
    match = re.search(re.escape(selector) + r"\s*\{([^}]*)\}", css)
    if not match:
        return None
    return dict(re.findall(r"(--[\w-]+)\s*:\s*([^;]+);", match.group(1)))


def check_css(site, errors):
    """Returns (light, dark): the custom properties of each mode."""
    def fault(message):
        errors.append(f"style.css: {message}")

    css = (site / "style.css").read_text(encoding="utf-8")
    for number, line in enumerate(css.splitlines(), start=1):
        if COLOR_LITERAL.search(line) and not PROPERTY_LINE.match(line):
            fault(f"line {number}: a color outside the custom properties")

    light = properties(css, ":root")
    system_dark = properties(css, ':root:not([data-theme="light"])')
    chosen_dark = properties(css, ':root[data-theme="dark"]')
    if light is None or system_dark is None or chosen_dark is None:
        fault('needs the blocks :root, :root:not([data-theme="light"]) and :root[data-theme="dark"]')
        return None, None
    if "prefers-color-scheme: dark" not in css:
        fault("needs @media (prefers-color-scheme: dark)")
    if system_dark != chosen_dark:
        fault("the two dark blocks differ; they must hold the same values")

    modes = {"light": light, "dark": {**light, **chosen_dark}}
    for mode, values in modes.items():
        for text, background in CONTRAST_PAIRS:
            if text not in values or background not in values:
                fault(f"{mode}: {text} or {background} is not defined")
                continue
            ratio = contrast(values[text], values[background])
            if ratio < MIN_CONTRAST:
                fault(f"{mode}: {text} on {background} has contrast {ratio:.2f}, needs {MIN_CONTRAST}")

    if "[hidden]" not in css:
        fault("needs a [hidden] rule, or the hidden theme switch shows")
    if "animation" in css and "prefers-reduced-motion" not in css:
        fault("has an animation but no prefers-reduced-motion rule")
    return modes["light"], modes["dark"]


def check_theme_colors(rel, page, light, dark, errors):
    """The two theme-color metas must be the page backgrounds of the two modes."""
    found = {
        a.get("media"): a.get("content")
        for tag, a, _ in page.tags
        if tag == "meta" and a.get("name") == "theme-color"
    }
    wanted = {
        "(prefers-color-scheme: light)": light["--bg"].strip(),
        "(prefers-color-scheme: dark)": dark["--bg"].strip(),
    }
    if found != wanted:
        errors.append(f"{rel}: theme-color metas must be {wanted}")


def main(argv):
    if len(argv) != 2:
        print("usage: check-site.py <site directory>", file=sys.stderr)
        return 2
    site = Path(argv[1]).resolve()
    errors = []

    for name in list(PAGES) + FILES:
        if not (site / name).is_file():
            errors.append(f"missing: {name}")

    pages = {rel: parse(site / rel) for rel in PAGES if (site / rel).is_file()}
    for rel in pages:
        check_page(site, rel, PAGES[rel], pages, errors)

    if (site / "style.css").is_file():
        light, dark = check_css(site, errors)
        if light is not None and "--bg" in light and "--bg" in dark:
            for rel, page in pages.items():
                check_theme_colors(rel, page, light, dark, errors)

    if (site / "theme.js").is_file():
        script = (site / "theme.js").read_text(encoding="utf-8")
        if '"kelpie-theme"' not in script:
            errors.append('theme.js: must store the choice under "kelpie-theme"')

    for line in errors:
        print(line)
    if errors:
        print(f"{len(errors)} fault(s)")
        return 1
    print("site ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
```

- [ ] **Step 2: Run it to see it fail**

Run: `python3 Scripts/check-site.py site`
Expected: exit code 1 and eleven lines `missing: …` (four pages, seven files), then `11 fault(s)`.

- [ ] **Step 3: Add the assets**

```bash
mkdir -p site/images site/de
: > site/.nojekyll
cp docs/images/ipad.png site/images/ipad.png
cp docs/images/mac.png site/images/mac.png
cp KelpieMac/Assets.xcassets/AppIcon.appiconset/icon_256x256.png site/images/icon.png
cp "KelpieMac/Assets.xcassets/AppIcon.appiconset/icon_32x32@2x.png" site/images/favicon.png
```

- [ ] **Step 4: Run it again**

Run: `python3 Scripts/check-site.py site`
Expected: exit code 1 with six lines `missing: …` (the four pages, `style.css`, `theme.js`), then `6 fault(s)`.

- [ ] **Step 5: Commit**

```bash
git add Scripts/check-site.py site
git commit -m "Add a checker for the marketing site, and the site's images"
```

---

### Task 2: Stylesheet, theme switch and the English start page

**Files:**
- Create: `site/style.css`, `site/theme.js`, `site/index.html`

**Interfaces:**
- Consumes: the checker of Task 1.
- Produces: the class names the other pages use: `wrap`, `top`, `brand`, `tools`, `hero`, `lead`, `actions`, `button`, `primary`, `fine`, `shot`, `states`, `tile` (with `off`, `idle`, `busy`, `blocked`), `state`, `features`, `split`, `steps`, `note`, `plain`, `prose`, `foot`.
- Produces: `theme.js` reads `data-to-light` and `data-to-dark` from `#theme-toggle` and sets `data-theme="light|dark"` on `<html>`.

- [ ] **Step 1: Write the stylesheet**

<!-- file: site/style.css -->
```css
/* Kelpie's site: one stylesheet for all four pages.
   Every color is a custom property in the three blocks below. The two dark blocks
   must hold the same values (Scripts/check-site.py checks it): the first applies when
   the system is dark and nothing was chosen, the second when dark was chosen. */

:root {
  color-scheme: light;
  --bg: #f7f7f4;
  --surface: #ffffff;
  --text: #171717;
  --muted: #595959;
  --border: #dadad5;
  --shadow: rgba(0, 0, 0, 0.14);
  --off: #4d4d4d;
  --idle: #1f7a3d;
  --busy: #a36100;
  --blocked: #b82924;
  --on-state: #ffffff;
}

@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    color-scheme: dark;
    --bg: #121212;
    --surface: #1c1c1c;
    --text: #f2f2f2;
    --muted: #a6a6a6;
    --border: #333333;
    --shadow: rgba(0, 0, 0, 0.5);
    --off: #383838;
  }
}

:root[data-theme="dark"] {
  color-scheme: dark;
  --bg: #121212;
  --surface: #1c1c1c;
  --text: #f2f2f2;
  --muted: #a6a6a6;
  --border: #333333;
  --shadow: rgba(0, 0, 0, 0.5);
  --off: #383838;
}

*,
*::before,
*::after {
  box-sizing: border-box;
}

/* An element with display set would otherwise ignore the attribute hidden. */
[hidden] {
  display: none !important;
}

html {
  -webkit-text-size-adjust: 100%;
}

body {
  margin: 0;
  background: var(--bg);
  color: var(--text);
  font: 1.0625rem/1.55 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto,
    "Helvetica Neue", Arial, sans-serif;
  overflow-wrap: break-word;
}

.wrap {
  max-width: 68rem;
  margin: 0 auto;
  padding: 0 1.25rem;
}

a {
  color: inherit;
  text-underline-offset: 0.18em;
}

a:focus-visible,
button:focus-visible {
  outline: 2px solid var(--text);
  outline-offset: 3px;
}

img {
  max-width: 100%;
  height: auto;
}

code {
  font: 0.92em ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: 0.35rem;
  padding: 0.05em 0.35em;
}

/* Header */

.top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
  padding: 1rem 0;
}

.brand {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  font-size: 1.2rem;
  font-weight: 700;
  letter-spacing: -0.01em;
  text-decoration: none;
}

.brand img {
  width: 2.5rem;
  height: 2.5rem;
}

.tools {
  display: flex;
  align-items: center;
  gap: 1.1rem;
  font-size: 0.95rem;
}

#theme-toggle {
  display: grid;
  place-items: center;
  width: 2.25rem;
  height: 2.25rem;
  padding: 0;
  border: 1px solid var(--border);
  border-radius: 50%;
  background: var(--surface);
  color: var(--text);
  cursor: pointer;
}

/* Hero */

.hero {
  padding: 3.5rem 0 4rem;
}

h1 {
  margin: 0 0 1.25rem;
  max-width: 14ch;
  font-size: clamp(2.4rem, 7vw, 4.75rem);
  font-weight: 800;
  line-height: 1.02;
  letter-spacing: -0.035em;
  hyphens: auto;
}

.lead {
  margin: 0 0 2rem;
  max-width: 38rem;
  color: var(--muted);
  font-size: clamp(1.1rem, 2vw, 1.35rem);
}

.actions {
  display: flex;
  flex-wrap: wrap;
  gap: 0.75rem;
}

.button {
  display: inline-block;
  padding: 0.8rem 1.35rem;
  border: 1px solid var(--text);
  border-radius: 999px;
  font-weight: 600;
  text-decoration: none;
}

.button.primary {
  background: var(--text);
  color: var(--bg);
}

.fine {
  margin: 1rem 0 0;
  color: var(--muted);
  font-size: 0.9rem;
}

.shot {
  margin: 3rem 0 0;
}

.shot img {
  display: block;
  width: 100%;
  border: 1px solid var(--border);
  border-radius: 1.25rem;
  box-shadow: 0 1.5rem 3rem var(--shadow);
}

figcaption {
  margin-top: 0.9rem;
  color: var(--muted);
  font-size: 0.9rem;
}

/* Sections */

main > section {
  padding: 4rem 0;
  border-top: 1px solid var(--border);
}

h2 {
  margin: 0 0 2rem;
  max-width: 22ch;
  font-size: clamp(1.6rem, 3.5vw, 2.4rem);
  line-height: 1.1;
  letter-spacing: -0.02em;
  hyphens: auto;
}

h3 {
  margin: 0 0 0.4rem;
  font-size: 1.15rem;
}

section p {
  margin: 0;
  max-width: 40rem;
  color: var(--muted);
}

/* The four states, drawn like the buttons on the iPad */

.states {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 1rem;
  margin: 0;
  padding: 0;
  list-style: none;
}

.tile {
  position: relative;
  display: flex;
  flex-direction: column;
  min-height: 13rem;
  padding: 1.25rem;
  border-radius: 1.4rem;
  color: var(--on-state);
}

.tile strong {
  font-size: 1.35rem;
}

.tile p {
  margin: 0.5rem 0 0;
  color: inherit;
  font-size: 0.95rem;
}

.tile .state {
  margin-top: auto;
  padding-top: 1rem;
  font-weight: 600;
}

.tile.off {
  background: var(--off);
}

.tile.idle {
  background: var(--idle);
}

.tile.busy {
  background: var(--busy);
}

.tile.blocked {
  background: var(--blocked);
}

/* A space that needs you pulses: a ring around the button fades in and out. */
.tile.blocked::after {
  content: "";
  position: absolute;
  inset: -0.4rem;
  border: 0.2rem solid var(--blocked);
  border-radius: 1.8rem;
  animation: pulse 1.2s ease-in-out infinite alternate;
}

@keyframes pulse {
  from {
    opacity: 0;
  }
  to {
    opacity: 1;
  }
}

@media (prefers-reduced-motion: reduce) {
  .tile.blocked::after {
    animation: none;
  }
}

.features {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 2rem 3rem;
}

.split {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 3rem;
  align-items: center;
}

.split h2 {
  margin-bottom: 1rem;
}

.split img {
  display: block;
  width: 100%;
}

.steps {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 2rem;
  margin: 0;
  padding: 0;
  list-style: none;
  counter-reset: step;
  color: var(--muted);
}

.steps li::before {
  counter-increment: step;
  content: counter(step);
  display: block;
  margin-bottom: 0.25rem;
  color: var(--text);
  font-size: 2.5rem;
  font-weight: 800;
  letter-spacing: -0.03em;
}

.note {
  margin-top: 2.5rem;
  max-width: 46rem;
  padding: 1.25rem 1.5rem;
  border: 1px solid var(--border);
  border-radius: 1rem;
  background: var(--surface);
}

.note p {
  max-width: none;
}

.plain {
  margin: 0;
  padding-left: 1.2rem;
  max-width: 40rem;
  color: var(--muted);
}

.plain li + li {
  margin-top: 0.4rem;
}

/* Legal pages */

.prose {
  max-width: 42rem;
  padding: 2.5rem 0 4rem;
}

.prose h1 {
  max-width: none;
  font-size: clamp(2rem, 5vw, 2.75rem);
}

.prose h2 {
  margin: 2.5rem 0 0.75rem;
  max-width: none;
  font-size: 1.35rem;
  letter-spacing: -0.01em;
}

.prose p,
.prose address {
  margin: 0 0 1rem;
  font-style: normal;
}

/* Footer */

.foot {
  display: flex;
  flex-wrap: wrap;
  gap: 0.5rem 1.5rem;
  padding: 2rem 0 3rem;
  border-top: 1px solid var(--border);
  color: var(--muted);
  font-size: 0.9rem;
}

@media (max-width: 56rem) {
  .states {
    grid-template-columns: repeat(2, 1fr);
  }

  .split,
  .steps {
    grid-template-columns: 1fr;
  }
}

@media (max-width: 34rem) {
  .states,
  .features {
    grid-template-columns: 1fr;
  }

  .tile {
    min-height: 0;
  }

  .hero {
    padding-top: 2rem;
  }

  main > section {
    padding: 3rem 0;
  }
}
```

- [ ] **Step 2: Write the theme switch**

<!-- file: site/theme.js -->
```js
// The theme switch. Loaded in <head> without defer, so the stored choice is applied
// before the first paint. Without a choice the page follows the system.
(function () {
  "use strict";

  var KEY = "kelpie-theme";
  var root = document.documentElement;
  var system = window.matchMedia("(prefers-color-scheme: dark)");

  // localStorage can be missing or blocked (private mode); the switch then still
  // works for the page that is open.
  function load() {
    try {
      return window.localStorage.getItem(KEY);
    } catch (error) {
      return null;
    }
  }

  function save(mode) {
    try {
      window.localStorage.setItem(KEY, mode);
    } catch (error) {
      // Nothing to do: the choice lasts as long as this page.
    }
  }

  function chosen() {
    var mode = root.getAttribute("data-theme");
    return mode === "light" || mode === "dark" ? mode : null;
  }

  function current() {
    return chosen() || (system.matches ? "dark" : "light");
  }

  var stored = load();
  if (stored === "light" || stored === "dark") {
    root.setAttribute("data-theme", stored);
  }

  document.addEventListener("DOMContentLoaded", function () {
    var button = document.getElementById("theme-toggle");
    if (!button) {
      return;
    }

    // The label says what a press does. The browser's own bar follows a choice:
    // both theme-color metas get the background of the chosen mode.
    function paint() {
      var label = current() === "dark" ? button.dataset.toLight : button.dataset.toDark;
      button.setAttribute("aria-label", label);
      button.title = label;
      if (chosen()) {
        var background = window.getComputedStyle(root).getPropertyValue("--bg").trim();
        var metas = document.querySelectorAll('meta[name="theme-color"]');
        for (var i = 0; i < metas.length; i++) {
          metas[i].setAttribute("content", background);
        }
      }
    }

    button.addEventListener("click", function () {
      var mode = current() === "dark" ? "light" : "dark";
      root.setAttribute("data-theme", mode);
      save(mode);
      paint();
    });

    system.addEventListener("change", paint);
    button.hidden = false;
    paint();
  });
})();
```

- [ ] **Step 3: Write the English start page**

<!-- file: site/index.html -->
```html
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kelpie – start and stop Herdr spaces from an iPad</title>
<meta name="description" content="Kelpie turns an iPad into a control deck for the Herdr spaces of your Mac: one button per space, colored by state, connected over a USB cable.">
<link rel="canonical" href="https://thorsten.github.io/Kelpie/">
<link rel="alternate" hreflang="en" href="https://thorsten.github.io/Kelpie/">
<link rel="alternate" hreflang="de" href="https://thorsten.github.io/Kelpie/de/">
<link rel="alternate" hreflang="x-default" href="https://thorsten.github.io/Kelpie/">
<meta property="og:type" content="website">
<meta property="og:title" content="Kelpie – start and stop Herdr spaces from an iPad">
<meta property="og:description" content="One button per space, colored by state, connected over a USB cable.">
<meta property="og:url" content="https://thorsten.github.io/Kelpie/">
<meta property="og:image" content="https://thorsten.github.io/Kelpie/images/ipad.png">
<meta name="theme-color" content="#f7f7f4" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#121212" media="(prefers-color-scheme: dark)">
<link rel="icon" type="image/png" href="images/favicon.png">
<link rel="apple-touch-icon" href="images/icon.png">
<link rel="stylesheet" href="style.css">
<script src="theme.js"></script>
</head>
<body>
<div class="wrap">

<header class="top">
  <a class="brand" href="./"><img src="images/icon.png" alt="" width="256" height="256">Kelpie</a>
  <nav class="tools" aria-label="Site">
    <a href="de/" lang="de" hreflang="de">Deutsch</a>
    <a href="https://github.com/thorsten/Kelpie">GitHub</a>
    <button id="theme-toggle" type="button" hidden data-to-light="Switch to light mode" data-to-dark="Switch to dark mode">
      <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 3a9 9 0 0 1 0 18z" fill="currentColor"/></svg>
    </button>
  </nav>
</header>

<main>

<div class="hero">
  <h1>Your agents, one button each.</h1>
  <p class="lead">Kelpie turns an iPad into a control deck for the Herdr spaces of your Mac. One button per space, the color is the state, and a USB cable is the only connection.</p>
  <div class="actions">
    <a class="button primary" href="https://github.com/thorsten/Kelpie/releases/latest">Download the Mac app</a>
    <a class="button" href="https://github.com/thorsten/Kelpie">Source code on GitHub</a>
  </div>
  <p class="fine">Free and open source. macOS 14 and iPadOS 17 or later.</p>
  <figure class="shot">
    <img src="images/ipad.png" alt="The iPad app: twelve buttons, one per space, in red, orange, green and gray" width="1200" height="790">
    <figcaption>The iPad app with example spaces. What needs you comes first.</figcaption>
  </figure>
</div>

<section id="colors">
  <h2>The color is the state</h2>
  <ul class="states">
    <li class="tile off"><strong>Gray</strong><p>No agent runs in this space. A tap starts one.</p><span class="state">off</span></li>
    <li class="tile idle"><strong>Green</strong><p>The agent is idle. A tap stops it.</p><span class="state">ready</span></li>
    <li class="tile busy"><strong>Orange</strong><p>The agent is working, and says in a few words on what.</p><span class="state">working</span></li>
    <li class="tile blocked"><strong>Red</strong><p>The agent waits for you: a permission, a question.</p><span class="state">blocked</span></li>
  </ul>
</section>

<section id="features">
  <h2>What it does</h2>
  <div class="features">
    <div>
      <h3>A tap starts, a tap stops</h3>
      <p>A tap starts the agent in the space's first free shell tab, or shuts it down cleanly with <code>/exit</code>. An orange or red button asks first, because the agent is interrupted before it is stopped.</p>
    </div>
    <div>
      <h3>See what is going on</h3>
      <p>Under the name the agent says in a few words what it is doing. A bar shows its progress if it reports one, and next to the state stands for how long the space has been in it.</p>
    </div>
    <div>
      <h3>Find a space by its shape</h3>
      <p>Give each space a symbol of your choice. The color keeps meaning the state and nothing else.</p>
    </div>
    <div>
      <h3>Know when you are needed</h3>
      <p>When a space starts to need you, the Mac shows a notification and the button on the iPad pulses.</p>
    </div>
  </div>
</section>

<section id="mac">
  <div class="split">
    <div>
      <h2>Works without an iPad, too</h2>
      <p>The Mac app sits in the menu bar and lists every space with its state. A click toggles a space.</p>
    </div>
    <img src="images/mac.png" alt="The Mac app's menu: every space with a colored dot and its state" width="1126" height="1202">
  </div>
</section>

<section id="usb">
  <h2>Over the cable, and only over the cable</h2>
  <p>The connection runs over the USB cable only (usbmux). Nothing listens on the network.</p>
</section>

<section id="start">
  <h2>Get started</h2>
  <ol class="steps">
    <li>Start Kelpie on the Mac. It lives in the menu bar and looks for <code>hc</code> in the <code>PATH</code> of your login shell.</li>
    <li>Start Kelpie on the iPad and plug it into the Mac. Within a few seconds the iPad shows one button per space.</li>
    <li>Tap a gray button to start the agent, a green one to stop it.</li>
  </ol>
  <div class="note">
    <p><strong>The iPad app is one you build yourself.</strong> There is no download for it: an iPad app outside the App Store runs only on devices registered with the developer account that signed it. You build and install it with your own Apple developer account; <a href="https://github.com/thorsten/Kelpie#build">the README shows how</a>.</p>
  </div>
</section>

<section id="requirements">
  <h2>What you need</h2>
  <ul class="plain">
    <li>macOS 14 or later with the Herdr app and its command line tool <code>hc</code></li>
    <li>iPadOS 17 or later</li>
    <li>To build the iPad app: Xcode with Swift 6, and XcodeGen</li>
  </ul>
</section>

</main>

<footer class="foot">
  <span>Kelpie is open source under the MIT license.</span>
  <a href="https://github.com/thorsten/Kelpie">GitHub</a>
  <a href="legal.html">Legal notice and privacy</a>
</footer>

</div>
</body>
</html>
```

- [ ] **Step 4: Run the checker**

Run: `python3 Scripts/check-site.py site`
Expected: exit code 1. The only faults are the three missing pages and the three links of `index.html` that point to them:

```
missing: legal.html
missing: de/index.html
missing: de/impressum.html
index.html: "https://thorsten.github.io/Kelpie/de/" does not exist
index.html: "de/" does not exist
index.html: "legal.html" does not exist
6 fault(s)
```

No line may name `style.css`, a contrast, the theme switch or a `theme-color`.

- [ ] **Step 5: Commit**

```bash
git add site/style.css site/theme.js site/index.html
git commit -m "Add the English start page with light and dark mode"
```

---

### Task 3: The German start page

**Files:**
- Create: `site/de/index.html`

**Interfaces:**
- Consumes: `../style.css`, `../theme.js`, `../images/…` and the class names of Task 2.

- [ ] **Step 1: Write the page**

<!-- file: site/de/index.html -->
```html
<!doctype html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kelpie – Herdr-Spaces vom iPad aus starten und stoppen</title>
<meta name="description" content="Kelpie macht ein iPad zum Schaltpult für die Herdr-Spaces deines Macs: ein Knopf pro Space, die Farbe zeigt den Zustand, verbunden über ein USB-Kabel.">
<link rel="canonical" href="https://thorsten.github.io/Kelpie/de/">
<link rel="alternate" hreflang="en" href="https://thorsten.github.io/Kelpie/">
<link rel="alternate" hreflang="de" href="https://thorsten.github.io/Kelpie/de/">
<link rel="alternate" hreflang="x-default" href="https://thorsten.github.io/Kelpie/">
<meta property="og:type" content="website">
<meta property="og:title" content="Kelpie – Herdr-Spaces vom iPad aus starten und stoppen">
<meta property="og:description" content="Ein Knopf pro Space, die Farbe zeigt den Zustand, verbunden über ein USB-Kabel.">
<meta property="og:url" content="https://thorsten.github.io/Kelpie/de/">
<meta property="og:image" content="https://thorsten.github.io/Kelpie/images/ipad.png">
<meta name="theme-color" content="#f7f7f4" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#121212" media="(prefers-color-scheme: dark)">
<link rel="icon" type="image/png" href="../images/favicon.png">
<link rel="apple-touch-icon" href="../images/icon.png">
<link rel="stylesheet" href="../style.css">
<script src="../theme.js"></script>
</head>
<body>
<div class="wrap">

<header class="top">
  <a class="brand" href="./"><img src="../images/icon.png" alt="" width="256" height="256">Kelpie</a>
  <nav class="tools" aria-label="Seite">
    <a href="../" lang="en" hreflang="en">English</a>
    <a href="https://github.com/thorsten/Kelpie">GitHub</a>
    <button id="theme-toggle" type="button" hidden data-to-light="Zum hellen Modus wechseln" data-to-dark="Zum dunklen Modus wechseln">
      <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 3a9 9 0 0 1 0 18z" fill="currentColor"/></svg>
    </button>
  </nav>
</header>

<main>

<div class="hero">
  <h1>Ein Knopf für jeden Agenten.</h1>
  <p class="lead">Kelpie macht ein iPad zum Schaltpult für die Herdr-Spaces deines Macs. Ein Knopf pro Space, die Farbe ist der Zustand, und ein USB-Kabel ist die einzige Verbindung.</p>
  <div class="actions">
    <a class="button primary" href="https://github.com/thorsten/Kelpie/releases/latest">Mac-App laden</a>
    <a class="button" href="https://github.com/thorsten/Kelpie">Quelltext auf GitHub</a>
  </div>
  <p class="fine">Kostenlos und quelloffen. macOS 14 und iPadOS 17 oder neuer.</p>
  <figure class="shot">
    <img src="../images/ipad.png" alt="Die iPad-App: zwölf Knöpfe, einer pro Space, in Rot, Orange, Grün und Grau" width="1200" height="790">
    <figcaption>Die iPad-App mit Beispiel-Spaces, hier in der englischen Fassung. Was dich braucht, steht vorn.</figcaption>
  </figure>
</div>

<section id="farben">
  <h2>Die Farbe ist der Zustand</h2>
  <ul class="states">
    <li class="tile off"><strong>Grau</strong><p>In diesem Space läuft kein Agent. Ein Tipp startet einen.</p><span class="state">aus</span></li>
    <li class="tile idle"><strong>Grün</strong><p>Der Agent hat nichts zu tun. Ein Tipp beendet ihn.</p><span class="state">bereit</span></li>
    <li class="tile busy"><strong>Orange</strong><p>Der Agent arbeitet und sagt in wenigen Worten, woran.</p><span class="state">arbeitet</span></li>
    <li class="tile blocked"><strong>Rot</strong><p>Der Agent wartet auf dich: eine Erlaubnis, eine Frage.</p><span class="state">blockiert</span></li>
  </ul>
</section>

<section id="funktionen">
  <h2>Was Kelpie kann</h2>
  <div class="features">
    <div>
      <h3>Ein Tipp startet, ein Tipp beendet</h3>
      <p>Ein Tipp startet den Agenten im ersten freien Shell-Tab des Space oder beendet ihn sauber mit <code>/exit</code>. Ein oranger oder roter Knopf fragt vorher nach, weil der Agent unterbrochen wird, bevor er beendet wird.</p>
    </div>
    <div>
      <h3>Sehen, was gerade passiert</h3>
      <p>Unter dem Namen sagt der Agent in wenigen Worten, was er tut. Ein Balken zeigt den Fortschritt, wenn der Agent einen meldet, und neben dem Zustand steht, wie lange der Space schon darin ist.</p>
    </div>
    <div>
      <h3>Einen Space an seiner Form erkennen</h3>
      <p>Gib jedem Space ein Symbol deiner Wahl. Die Farbe bedeutet weiterhin den Zustand und nichts anderes.</p>
    </div>
    <div>
      <h3>Wissen, wann du gebraucht wirst</h3>
      <p>Sobald ein Space dich braucht, zeigt der Mac eine Mitteilung, und der Knopf auf dem iPad pulsiert.</p>
    </div>
  </div>
</section>

<section id="mac">
  <div class="split">
    <div>
      <h2>Geht auch ohne iPad</h2>
      <p>Die Mac-App sitzt in der Menüleiste und listet jeden Space mit seinem Zustand. Ein Klick schaltet einen Space um.</p>
    </div>
    <img src="../images/mac.png" alt="Das Menü der Mac-App: jeder Space mit einem farbigen Punkt und seinem Zustand" width="1126" height="1202">
  </div>
</section>

<section id="usb">
  <h2>Über das Kabel, und nur über das Kabel</h2>
  <p>Die Verbindung läuft ausschließlich über das USB-Kabel (usbmux). Im Netzwerk lauscht nichts.</p>
</section>

<section id="start">
  <h2>So fängst du an</h2>
  <ol class="steps">
    <li>Starte Kelpie auf dem Mac. Die App sitzt in der Menüleiste und sucht <code>hc</code> im <code>PATH</code> deiner Login-Shell.</li>
    <li>Starte Kelpie auf dem iPad und schließe es an den Mac an. Nach wenigen Sekunden zeigt das iPad einen Knopf pro Space.</li>
    <li>Tippe auf einen grauen Knopf, um den Agenten zu starten, auf einen grünen, um ihn zu beenden.</li>
  </ol>
  <div class="note">
    <p><strong>Die iPad-App baust du selbst.</strong> Einen Download gibt es dafür nicht: Eine iPad-App außerhalb des App Store läuft nur auf Geräten, die im Entwicklerkonto registriert sind, mit dem sie signiert wurde. Du baust und installierst sie mit deinem eigenen Apple-Entwicklerkonto; <a href="https://github.com/thorsten/Kelpie#build">das README zeigt, wie</a> (auf Englisch).</p>
  </div>
</section>

<section id="voraussetzungen">
  <h2>Was du brauchst</h2>
  <ul class="plain">
    <li>macOS 14 oder neuer mit der Herdr-App und ihrem Kommandozeilenwerkzeug <code>hc</code></li>
    <li>iPadOS 17 oder neuer</li>
    <li>Zum Bauen der iPad-App: Xcode mit Swift 6 und XcodeGen</li>
  </ul>
</section>

</main>

<footer class="foot">
  <span>Kelpie ist quelloffen unter der MIT-Lizenz.</span>
  <a href="https://github.com/thorsten/Kelpie">GitHub</a>
  <a href="impressum.html">Impressum und Datenschutz</a>
</footer>

</div>
</body>
</html>
```

- [ ] **Step 2: Run the checker**

Run: `python3 Scripts/check-site.py site`
Expected: exit code 1 with exactly four faults, all about the two legal pages:

```
missing: legal.html
missing: de/impressum.html
index.html: "legal.html" does not exist
de/index.html: "impressum.html" does not exist
4 fault(s)
```

- [ ] **Step 3: Commit**

```bash
git add site/de/index.html
git commit -m "Add the German start page"
```

---

### Task 4: Legal notice and privacy, in both languages

**Files:**
- Create: `site/legal.html`, `site/de/impressum.html`

**Interfaces:**
- Consumes: the stylesheet's class `prose` and the header and footer markup of Tasks 2 and 3.

- [ ] **Step 1: Write the German page**

<!-- file: site/de/impressum.html -->
```html
<!doctype html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Impressum und Datenschutz – Kelpie</title>
<meta name="description" content="Impressum und Datenschutzhinweise der Website von Kelpie.">
<link rel="canonical" href="https://thorsten.github.io/Kelpie/de/impressum.html">
<link rel="alternate" hreflang="en" href="https://thorsten.github.io/Kelpie/legal.html">
<link rel="alternate" hreflang="de" href="https://thorsten.github.io/Kelpie/de/impressum.html">
<link rel="alternate" hreflang="x-default" href="https://thorsten.github.io/Kelpie/legal.html">
<meta name="theme-color" content="#f7f7f4" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#121212" media="(prefers-color-scheme: dark)">
<link rel="icon" type="image/png" href="../images/favicon.png">
<link rel="apple-touch-icon" href="../images/icon.png">
<link rel="stylesheet" href="../style.css">
<script src="../theme.js"></script>
</head>
<body>
<div class="wrap">

<header class="top">
  <a class="brand" href="./"><img src="../images/icon.png" alt="" width="256" height="256">Kelpie</a>
  <nav class="tools" aria-label="Seite">
    <a href="../legal.html" lang="en" hreflang="en">English</a>
    <a href="https://github.com/thorsten/Kelpie">GitHub</a>
    <button id="theme-toggle" type="button" hidden data-to-light="Zum hellen Modus wechseln" data-to-dark="Zum dunklen Modus wechseln">
      <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 3a9 9 0 0 1 0 18z" fill="currentColor"/></svg>
    </button>
  </nav>
</header>

<main class="prose">
  <h1>Impressum</h1>

  <h2>Angaben gemäß § 5 DDG</h2>
  <address>
    Thorsten Rinne<br>
    Hermann-Hesse-Straße 16<br>
    86830 Schwabmünchen<br>
    Deutschland
  </address>

  <h2>Kontakt</h2>
  <p>E-Mail: <a href="mailto:thorsten@rinne.info">thorsten@rinne.info</a></p>

  <h2 id="datenschutz">Datenschutz</h2>
  <p>Verantwortlich für diese Website ist die oben genannte Person.</p>
  <p>Diese Website setzt keine Cookies, lädt nichts von fremden Servern und wertet Besuche nicht aus.</p>

  <h2>Hosting</h2>
  <p>Die Website liegt bei GitHub Pages, einem Dienst der GitHub, Inc., 88 Colin P. Kelly Jr. Street, San Francisco, CA 94107, USA. Beim Aufruf einer Seite verarbeitet GitHub technisch notwendige Daten, darunter die IP-Adresse, in Server-Protokollen. Auf diese Protokolle habe ich keinen Zugriff. Rechtsgrundlage ist Art. 6 Abs. 1 Buchstabe f DSGVO: das berechtigte Interesse, die Website zuverlässig bereitzustellen. Näheres steht in der <a href="https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement">Datenschutzerklärung von GitHub</a>.</p>

  <h2>Lokaler Speicher</h2>
  <p>Der Schalter für das helle und das dunkle Erscheinungsbild merkt sich Ihre Wahl im lokalen Speicher Ihres Browsers, im Eintrag <code>kelpie-theme</code>. Der Eintrag bleibt auf Ihrem Gerät und wird nicht übertragen. Sie entfernen ihn, indem Sie in Ihrem Browser die Websitedaten dieser Seite löschen. Ohne Betätigung des Schalters wird nichts gespeichert.</p>

  <h2>Ihre Rechte</h2>
  <p>Sie haben nach der DSGVO das Recht auf Auskunft, Berichtigung, Löschung, Einschränkung der Verarbeitung und Widerspruch sowie das Recht, sich bei einer Datenschutz-Aufsichtsbehörde zu beschweren. Schreiben Sie dazu an die oben genannte E-Mail-Adresse.</p>

  <h2>Links</h2>
  <p>Diese Website verweist auf GitHub. Für die Inhalte dort ist der jeweilige Betreiber verantwortlich.</p>
</main>

<footer class="foot">
  <span>Kelpie ist quelloffen unter der MIT-Lizenz.</span>
  <a href="https://github.com/thorsten/Kelpie">GitHub</a>
  <a href="./">Startseite</a>
</footer>

</div>
</body>
</html>
```

- [ ] **Step 2: Write the English page**

<!-- file: site/legal.html -->
```html
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Legal notice and privacy – Kelpie</title>
<meta name="description" content="Legal notice and privacy information for Kelpie's website.">
<link rel="canonical" href="https://thorsten.github.io/Kelpie/legal.html">
<link rel="alternate" hreflang="en" href="https://thorsten.github.io/Kelpie/legal.html">
<link rel="alternate" hreflang="de" href="https://thorsten.github.io/Kelpie/de/impressum.html">
<link rel="alternate" hreflang="x-default" href="https://thorsten.github.io/Kelpie/legal.html">
<meta name="theme-color" content="#f7f7f4" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#121212" media="(prefers-color-scheme: dark)">
<link rel="icon" type="image/png" href="images/favicon.png">
<link rel="apple-touch-icon" href="images/icon.png">
<link rel="stylesheet" href="style.css">
<script src="theme.js"></script>
</head>
<body>
<div class="wrap">

<header class="top">
  <a class="brand" href="./"><img src="images/icon.png" alt="" width="256" height="256">Kelpie</a>
  <nav class="tools" aria-label="Site">
    <a href="de/impressum.html" lang="de" hreflang="de">Deutsch</a>
    <a href="https://github.com/thorsten/Kelpie">GitHub</a>
    <button id="theme-toggle" type="button" hidden data-to-light="Switch to light mode" data-to-dark="Switch to dark mode">
      <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 3a9 9 0 0 1 0 18z" fill="currentColor"/></svg>
    </button>
  </nav>
</header>

<main class="prose">
  <h1>Legal notice</h1>

  <h2>Information according to § 5 DDG (German Digital Services Act)</h2>
  <address>
    Thorsten Rinne<br>
    Hermann-Hesse-Straße 16<br>
    86830 Schwabmünchen<br>
    Germany
  </address>

  <h2>Contact</h2>
  <p>E-mail: <a href="mailto:thorsten@rinne.info">thorsten@rinne.info</a></p>

  <h2 id="privacy">Privacy</h2>
  <p>The person named above is responsible for this website.</p>
  <p>This website sets no cookies, loads nothing from other servers and does not analyze visits.</p>

  <h2>Hosting</h2>
  <p>The website is hosted on GitHub Pages, a service of GitHub, Inc., 88 Colin P. Kelly Jr. Street, San Francisco, CA 94107, USA. When a page is requested, GitHub processes technically necessary data, among them the IP address, in server logs. I have no access to these logs. The legal basis is Art. 6 (1) (f) GDPR: the legitimate interest in providing the website reliably. Details are in <a href="https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement">GitHub's privacy statement</a>.</p>

  <h2>Local storage</h2>
  <p>The switch between the light and the dark appearance keeps your choice in your browser's local storage, in the entry <code>kelpie-theme</code>. The entry stays on your device and is not transmitted. You remove it by deleting this site's data in your browser. Nothing is stored unless you use the switch.</p>

  <h2>Your rights</h2>
  <p>Under the GDPR you have the right of access, rectification, erasure, restriction of processing and objection, and the right to lodge a complaint with a data protection supervisory authority. Write to the e-mail address above.</p>

  <h2>Links</h2>
  <p>This website links to GitHub. The operator of that site is responsible for its content.</p>

  <p>The German version of this page is the authoritative one.</p>
</main>

<footer class="foot">
  <span>Kelpie is open source under the MIT license.</span>
  <a href="https://github.com/thorsten/Kelpie">GitHub</a>
  <a href="./">Start page</a>
</footer>

</div>
</body>
</html>
```

- [ ] **Step 3: Run the checker**

Run: `python3 Scripts/check-site.py site`
Expected: `site ok`, exit code 0.

- [ ] **Step 4: Prove the checker still catches a fault**

```bash
cp site/index.html /tmp/index.html.bak
sed -i.tmp 's|href="legal.html"|href="/legal.html"|' site/index.html && rm site/index.html.tmp
python3 Scripts/check-site.py site; echo "exit $?"
cp /tmp/index.html.bak site/index.html
python3 Scripts/check-site.py site
```

Expected: first run prints `index.html: "/legal.html" starts with "/"; the site is served under /Kelpie/, use a relative path`, `1 fault(s)` and `exit 1`; the second run prints `site ok`. `git status --short site` shows no change to `index.html`.

- [ ] **Step 5: Commit**

```bash
git add site/legal.html site/de/impressum.html
git commit -m "Add the legal notice and privacy pages in German and English"
```

---

### Task 5: Deployment, documentation and the check in a browser

**Files:**
- Create: `.github/workflows/pages.yml`
- Modify: `.github/workflows/ci.yml` (one step after the checkout)
- Modify: `README.md` (a link under the first paragraph; two rows in the table "Layout")
- Modify: `AGENTS.md` (section "Build and test")

**Interfaces:**
- Consumes: `python3 Scripts/check-site.py site` and the folder `site/`.

- [ ] **Step 1: Write the workflow**

The actions are pinned to a commit, as in `ci.yml`.

<!-- file: .github/workflows/pages.yml -->
```yaml
name: Pages

# Publishes the marketing site in site/ on GitHub Pages. The repository's Pages
# source has to be "GitHub Actions" (Settings, Pages).
on:
  push:
    branches: [main]
    paths:
      - "site/**"
      - "Scripts/check-site.py"
      - ".github/workflows/pages.yml"
  workflow_dispatch:

permissions:
  contents: read

# One deployment at a time; a running one is finished, not cancelled.
concurrency:
  group: pages
  cancel-in-progress: false

jobs:
  deploy:
    name: Check and publish the site
    runs-on: ubuntu-latest
    timeout-minutes: 10
    permissions:
      contents: read
      pages: write
      id-token: write
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1

      - name: Check the site
        run: python3 Scripts/check-site.py site

      - name: Upload the site
        uses: actions/upload-pages-artifact@fc324d3547104276b827a68afc52ff2a11cc49c9 # v5.0.0
        with:
          path: site

      - name: Publish
        id: deployment
        uses: actions/deploy-pages@368f82528645a54fb793d4d04e342629a3f51346 # v5.0.1
```

- [ ] **Step 2: Run the checker in CI as well**

In `.github/workflows/ci.yml`, directly after the step `- uses: actions/checkout@…`, add:

```yaml

      # The marketing site in site/ is static; this checks its links, its markup and
      # the contrast of its colors. It is published by pages.yml.
      - name: Check the site
        run: python3 Scripts/check-site.py site
```

- [ ] **Step 3: Document it**

In `README.md`, after the first paragraph ("Two native apps … over a USB cable."), add a paragraph:

```markdown
Website: <https://thorsten.github.io/Kelpie/>
```

In the table "Layout" of `README.md`, after the row for `Scripts/release-mac.sh`, add:

```markdown
| `Scripts/check-site.py` | checks the website before it is published |
| `site/` | the website (static HTML, published on GitHub Pages) |
```

In `AGENTS.md`, in the code block of "Build and test", add as the last line:

```bash
python3 Scripts/check-site.py site     # after changing site/
```

and after the paragraph that starts "GitHub Actions runs the same on every push", add:

```markdown
The website in `site/` is handwritten HTML in English (`site/`) and German (`site/de/`),
with one stylesheet and one script; change both languages together. A push to `main`
that touches `site/` publishes it on GitHub Pages (`.github/workflows/pages.yml`).
```

- [ ] **Step 4: Run the checker and validate the workflow files**

Run: `python3 Scripts/check-site.py site`
Expected: `site ok`.

Run: `python3 -c "import yaml,sys; [yaml.safe_load(open(f)) for f in sys.argv[1:]]; print('yaml ok')" .github/workflows/pages.yml .github/workflows/ci.yml`
Expected: `yaml ok`. If the module `yaml` is not installed, read both files and check the indentation by eye instead; do not install anything.

- [ ] **Step 5: Check the site in a browser**

Serve the site under the same path as on GitHub Pages, so a link that only works at the root shows up:

```bash
mkdir -p /tmp/kelpie-pages && ln -sfn "$PWD/site" /tmp/kelpie-pages/Kelpie
python3 -m http.server 8765 --directory /tmp/kelpie-pages
```

Open `http://localhost:8765/Kelpie/` and check, with screenshots:

1. All four pages at 1280 px and at 320 px width, each in light and in dark mode. At 320 px `document.documentElement.scrollWidth` must not exceed `clientWidth` (no horizontal scrolling), on the German pages too.
2. No request leaves `localhost`, and no request fails (network list), and the console shows no error.
3. The switch: a press changes the mode; the choice survives a reload and a change to the other language and to the legal page; `localStorage.getItem("kelpie-theme")` is `light` or `dark`.
4. With `localStorage` blocked — run `Object.defineProperty(window, "localStorage", { get() { throw new Error("blocked") } })` in an init script before the page loads — the switch still changes the open page and the console shows no error.
5. With JavaScript switched off the button is absent and the page follows the system mode.
6. With the system set to reduced motion the ring around the red tile does not animate.

Fix what fails, rerun the checker, and repeat the failed check.

- [ ] **Step 6: Commit**

```bash
git add .github/workflows/pages.yml .github/workflows/ci.yml README.md AGENTS.md
git commit -m "Publish the marketing site on GitHub Pages"
```

---

## After the last task

One step is the repository owner's and is done once on github.com: Settings, Pages, "Build and deployment", Source: **GitHub Actions**. Until then the workflow's publish step fails. After the branch is merged to `main`, the site is at `https://thorsten.github.io/Kelpie/`.
