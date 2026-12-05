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

# Page and the language it is written in. The site is English only.
PAGES = {
    "index.html": "en",
    "legal.html": "en",
}

FILES = [
    "style.css",
    "theme.js",
    ".nojekyll",
    "images/ipad.png",
    "images/iphone.png",
    "images/widget.png",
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
    ("--text", "--band"),
    ("--muted", "--band"),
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

    # What a shared link shows: every page says what it is and where it lives.
    shared = {a.get("property"): a.get("content", "") for a in metas if a.get("property")}
    for name in ("og:type", "og:title", "og:description"):
        if not shared.get(name, "").strip():
            fault(f"no meta {name}")
    if shared.get("og:url") != canonical(rel):
        fault(f"og:url must be {canonical(rel)}")

    links = [a for tag, a, _ in tags if tag == "link"]
    canonicals = [a.get("href") for a in links if a.get("rel") == "canonical"]
    if canonicals != [canonical(rel)]:
        fault(f"canonical must be {canonical(rel)}")
    if any(a.get("rel") == "alternate" for a in links):
        fault("hreflang links are not allowed; there is no other language version")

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
            elif site not in path.parents:
                fault(f'"{url}" points outside the site; it would not be published')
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

    # The stylesheet may load only what lies next to it: no font, no image and no
    # other stylesheet from another server or from the root of the host.
    loaded = re.findall(r"url\(\s*['\"]?([^'\")\s]+)", css)
    loaded += re.findall(r"@import\s+['\"]([^'\"]+)", css)
    for target in loaded:
        if SCHEME.match(target) or target.startswith("/"):
            fault(f'loads "{target}"; only relative paths inside the site are allowed')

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

    # A page the checker does not know would be published unchecked.
    for path in sorted(site.rglob("*.html")):
        rel = path.relative_to(site).as_posix()
        if rel not in PAGES:
            errors.append(f"{rel}: not a known page; add it to PAGES or remove it")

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
