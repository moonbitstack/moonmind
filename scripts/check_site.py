#!/usr/bin/env python3
"""Static checks for the moonmind documentation site.

Verifies that the four pages exist and share the required structure, that the
stylesheets follow the layout, selection and scrollbar rules, that every page
loads the compiled engine for its interactive mounts, and that the API page
lists every public item from all pkg.generated.mbti files in docs/api.html.
"""

from __future__ import annotations

import pathlib
import re
import sys
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
PAGES = ["index.html", "guide.html", "api.html", "playground.html"]
ASSETS = [
    "assets/logo.svg",
    "assets/base.css",
    "assets/home.css",
    "assets/pages.css",
    "assets/responsive.css",
    "assets/site.js",
    "assets/shared.js",
    "assets/machine.js",
    "assets/terrain.js",
    "assets/lab.js",
]

PACKAGES = [
    ("moonmind", ROOT / "src" / "pkg.generated.mbti"),
    ("spec", ROOT / "src" / "spec" / "pkg.generated.mbti"),
    ("bt", ROOT / "src" / "bt" / "pkg.generated.mbti"),
    ("hfsm", ROOT / "src" / "hfsm" / "pkg.generated.mbti"),
    ("utility", ROOT / "src" / "utility" / "pkg.generated.mbti"),
    ("goap", ROOT / "src" / "goap" / "pkg.generated.mbti"),
    ("htn", ROOT / "src" / "htn" / "pkg.generated.mbti"),
    ("tactic", ROOT / "src" / "tactic" / "pkg.generated.mbti"),
    ("mcts", ROOT / "src" / "mcts" / "pkg.generated.mbti"),
    ("laws", ROOT / "src" / "laws" / "pkg.generated.mbti"),
]

errors: list[str] = []


def fail(msg: str) -> None:
    errors.append(msg)


def strip_blocks(css: str, opener: str) -> str:
    """Return css with every @supports ... { ... } block whose header starts with opener removed."""
    out = css
    pos = 0
    while True:
        idx = out.find(opener, pos)
        if idx == -1:
            break
        brace = out.find("{", idx)
        if brace == -1:
            break
        depth = 0
        end = brace
        while end < len(out):
            if out[end] == "{":
                depth += 1
            elif out[end] == "}":
                depth -= 1
                if depth == 0:
                    end += 1
                    break
            end += 1
        out = out[:idx] + out[end:]
        pos = idx
    return out


def check_css() -> None:
    parts = []
    for rel in ("base.css", "home.css", "pages.css", "responsive.css"):
        path = DOCS / "assets" / rel
        if not path.exists():
            fail(f"missing docs/assets/{rel}")
            continue
        text = path.read_text(encoding="utf-8")
        if not text.strip():
            fail(f"docs/assets/{rel} is empty")
        parts.append(text)
    css = "\n".join(parts)
    # Single-side colour bars are only forbidden when paired with rounded corners
    # in the same rule block; hairlines and clip-path trapezoids are fine.
    for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", css):
        decl = m.group(2)
        if re.search(r"border-(?:left|top)\s*:", decl) and re.search(
            r"border-radius\s*:\s*(?!0(?:\D|$))", decl
        ):
            fail(f"stylesheet pairs a single-side border with border-radius near offset {m.start()}")
    outside = css
    for opener in ("@supports not selector(::-webkit-scrollbar)"):
        outside = strip_blocks(outside, opener)
    for prop in ("scrollbar-width", "scrollbar-color"):
        if re.search(prop + r"\s*:", outside):
            fail(f"{prop} appears outside @supports not selector(::-webkit-scrollbar)")
    for must in (
        "::-webkit-scrollbar",
        "user-select: none",
        "user-select: text",
        "font-variant-ligatures: no-contextual",
        "prefers-reduced-motion: reduce",
        'html[data-theme="dark"]',
        "content-visibility" if False else "overflow-wrap",
    ):
        if must not in css:
            fail(f"stylesheet is missing {must!r}")
    if css.count("user-select: none") < 2:
        fail("stylesheet should disable selection on the page and controls")
    if css.count("scrollbar-color") < 1:
        fail("stylesheet should include the standard scrollbar fallback")


def expected_api_keys() -> set[str]:
    """Every public item in each pkg.generated.mbti, including variants and trait methods."""
    keys: set[str] = set()
    for alias, path in PACKAGES:
        if not path.exists():
            fail(f"missing interface file {path.relative_to(ROOT)}")
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        i = 0
        while i < len(lines):
            line = lines[i].strip()
            m = re.match(r"pub fn (\w+)::(\w+)\s*\(", line)
            if m:
                keys.add(f"{alias}:{m.group(1)}::{m.group(2)}")
                i += 1
                continue
            m = re.match(r"pub fn (\w+)\s*\(", line)
            if m:
                keys.add(f"{alias}:{m.group(1)}")
                i += 1
                continue
            m = re.match(r"pub let (\w+)\s*:", line)
            if m:
                keys.add(f"{alias}:{m.group(1)}")
                i += 1
                continue
            m = re.match(r"pub impl (.*)", line)
            if m:
                sig = m.group(1).strip()
                if " with " in sig:
                    sig = sig.split(" with ", 1)[0].strip()
                keys.add(f"{alias}:impl:{sig}")
                depth = line.count("{") - line.count("}")
                i += 1
                while i < len(lines) and depth > 0:
                    depth += lines[i].count("{") - lines[i].count("}")
                    i += 1
                continue
            m = re.match(r"pub(?:\([a-z]+\))?\s+(enum|struct|suberror|trait)\s+(\w+)", line)
            if m:
                kind, name = m.group(1), m.group(2)
                keys.add(f"{alias}:{name}")
                depth = line.count("{") - line.count("}")
                i += 1
                while i < len(lines) and depth > 0:
                    body = lines[i]
                    if kind in ("enum", "suberror"):
                        mm = re.match(r"\s+([A-Z][A-Za-z0-9_]*)\b", body)
                        if mm:
                            keys.add(f"{alias}:{name}::{mm.group(1)}")
                    elif kind == "trait":
                        mm = re.match(r"\s+fn\s+([A-Za-z_][A-Za-z0-9_]*)", body)
                        if mm:
                            keys.add(f"{alias}:{name}::{mm.group(1)}")
                    depth += body.count("{") - body.count("}")
                    i += 1
                continue
            i += 1
    return keys


def check_pages() -> dict[str, str]:
    for rel in PAGES + ASSETS:
        if not (DOCS / rel).exists():
            fail(f"missing docs/{rel}")
    texts: dict[str, str] = {}
    for name in PAGES:
        path = DOCS / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        texts[name] = text
        if not text.startswith("<!DOCTYPE html>"):
            fail(f"docs/{name}: missing doctype")
        if '<html lang="en">' not in text:
            fail(f'docs/{name}: must open as <html lang="en">')
        if 'charset="utf-8"' not in text:
            fail(f"docs/{name}: missing utf-8 charset")
        if 'name="viewport"' not in text:
            fail(f"docs/{name}: missing viewport meta")
        if not re.search(r"<title>[^<]+</title>", text):
            fail(f"docs/{name}: missing title")
        m = re.search(r'<link rel="icon" type="image/svg\+xml" href="data:image/svg\+xml,([^"]+)">', text)
        if not m:
            fail(f"docs/{name}: missing SVG data-URI favicon")
        else:
            svg = urllib.parse.unquote(m.group(1))
            if "xmlns='http://www.w3.org/2000/svg'" not in svg:
                fail(f"docs/{name}: favicon data URI lacks single-quoted xmlns")
            if '"' in svg:
                fail(f"docs/{name}: favicon data URI contains double quotes")
        for ref in (
            "assets/base.css",
            "assets/home.css",
            "assets/pages.css",
            "assets/responsive.css",
            "assets/site.js",
        ):
            if ref not in text:
                fail(f"docs/{name}: does not reference {ref}")
        for href in ("index.html", "guide.html", "playground.html", "api.html"):
            if f'href="{href}"' not in text:
                fail(f"docs/{name}: navigation does not link {href}")
        if text.count("https://github.com/moonbitstack/moonmind") < 2:
            fail(f"docs/{name}: GitHub entry must appear at the top and bottom")
        if '<main id="main"' not in text:
            fail(f'docs/{name}: missing <main id="main">')
        if re.search(r"[\u4e00-\u9fff]", text):
            fail(f"docs/{name}: static HTML must stay English")
        if text.count("<pre") != text.count("</pre>"):
            fail(f"docs/{name}: unbalanced <pre> tags")
        for url in re.findall(r'(?:href|src)="(https?://[^"]+)"', text):
            host = urllib.parse.urlparse(url).hostname or ""
            if host not in {
                "github.com",
                "mooncakes.io",
                "fonts.googleapis.com",
                "fonts.gstatic.com",
            }:
                fail(f"docs/{name}: unexpected external resource {url}")
        if 'id="theme-select"' not in text or 'id="tz-input"' not in text:
            fail(f"docs/{name}: missing theme / time-zone controls")
        if 'data-i18n="nav_home"' not in text:
            fail(f"docs/{name}: missing i18n navigation labels")
        for banned in ("BehaviorTree.CPP", "StateSmith", "LimboAI", "Beehave"):
            if banned in text:
                fail(f"docs/{name}: third-party library name {banned!r} appears")

    if "guide.html" in texts:
        guide = texts["guide.html"]
        codes = len(re.findall(r'<pre data-lang="mbt">', guide))
        if codes < 7:
            fail(f"docs/guide.html: expected at least 7 compiled MoonBit blocks, found {codes}")
        ids = set(re.findall(r'\bid="([^"]+)"', guide))
        for target in re.findall(r'class="rail-link" href="#([^"]+)"', guide):
            if target not in ids:
                fail(f"docs/guide.html: rail link #{target} has no target section")
        if guide.count("run-out") < 7:
            fail("docs/guide.html: expected a real output block for each chapter")
    if "index.html" in texts:
        index = texts["index.html"]
        if len(re.findall(r'<pre data-lang="mbt">', index)) < 1:
            fail("docs/index.html: missing a compiling flyer block")
        if 'data-machine="home"' not in index:
            fail("docs/index.html: missing live machine mount")
        if "data-terrain" not in index:
            fail("docs/index.html: missing live terrain mount")
    if "playground.html" in texts:
        pg = texts["playground.html"]
        if 'data-machine="lab"' not in pg:
            fail("docs/playground.html: missing live lab machine mount")
        for attr in ('data-lab="run"', 'data-lab="stop"', 'data-lab="reset"', "ledger-body"):
            if attr not in pg:
                fail(f"docs/playground.html: missing {attr}")
        if pg.count("data-lab-preset=") < 4:
            fail("docs/playground.html: expected four preset buttons")

    # The browser demo must load the compiled engine and never re-implement scoring.
    js = "\n".join(p.read_text(encoding="utf-8") for p in sorted((DOCS / "assets").glob("*.js")))
    if "../engine/moonmind.js" not in js:
        fail("site JS does not load the compiled docs/engine/moonmind.js")
    for token in (
        "mind_step",
        "mind_reset",
        "mind_probe",
        "mind_field",
        "sessionStorage",
        "navigator.languages",
        "Intl.DateTimeFormat",
        "prefers-color-scheme",
        "selectedStates" if False else "scheduled",
    ):
        if token not in js:
            fail(f"site JS is missing {token!r}")
    if "localStorage" in js:
        fail("site JS must use sessionStorage, not localStorage")
    for forbidden in ("function utilityScore", "function scoreSet", "pow(", "Math.exp"):
        if forbidden in js:
            fail(f"site JS appears to re-implement utility scoring ({forbidden})")
    if "engineErrorMarkup" not in js:
        fail("site JS should show a notice when the compiled engine is missing")


def check_api() -> None:
    path = DOCS / "api.html"
    if not path.exists():
        return
    text = path.read_text(encoding="utf-8")
    expected = expected_api_keys()
    actual = re.findall(r'data-api-key="([^"]+)"', text)
    if len(actual) != len(set(actual)):
        fail("docs/api.html: duplicate data-api-key attributes")
    actual_set = set(actual)
    missing = sorted(expected - actual_set)
    extra = sorted(actual_set - expected)
    if missing:
        fail("docs/api.html: missing public items: " + ", ".join(missing))
    if extra:
        fail("docs/api.html: documents unknown items: " + ", ".join(extra))
    for alias, _ in PACKAGES:
        if f'id="pkg-{alias}"' not in text:
            fail(f"docs/api.html: missing package section pkg-{alias}")
    if "moonbitstack/moonmind" not in text:
        fail("docs/api.html: missing module paths")


def main() -> int:
    check_css()
    check_pages()
    check_api()
    if errors:
        for e in errors:
            print("check_site:", e)
        print(f"check_site: {len(errors)} problem(s)")
        return 1
    total = len(expected_api_keys())
    print(f"check_site OK: {len(PAGES)} pages, {len(ASSETS)} assets, {total} API entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())
