#!/usr/bin/env python3
"""Generate docs/api.html from every package's pkg.generated.mbti and /// comments.

The output is deterministic: fixed package order, fixed mbti order, no
timestamps, UTF-8 with LF line endings. The Docs workflow re-runs this script
and fails when docs/api.html changes.
"""

from __future__ import annotations

import html
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
OUT = ROOT / "docs" / "api.html"

# alias, directory relative to src ("" is the root package), module path, blurb
PACKAGES = [
    (
        "moonmind",
        "",
        "moonbitstack/moonmind",
        "Convenience entry points that forward to the behavior tree, state machine and utility packages.",
    ),
    (
        "spec",
        "spec",
        "moonbitstack/moonmind/spec",
        "The open Brain contract, Status, Blackboard values and accessors shared by every faculty.",
    ),
    (
        "bt",
        "bt",
        "moonbitstack/moonmind/bt",
        "Arena-backed behavior trees with XML loading, an action registry and the BtBrain adapter.",
    ),
    (
        "hfsm",
        "hfsm",
        "moonbitstack/moonmind/hfsm",
        "Hierarchical state machines with parent bubbling, guarded transitions and dispatch history.",
    ),
    (
        "utility",
        "utility",
        "moonbitstack/moonmind/utility",
        "Utility scoring curves, considerations, compensated inertia selection and async decision slot.",
    ),
    (
        "goap",
        "goap",
        "moonbitstack/moonmind/goap",
        "Canonical A* goal-oriented action planner (GOAP) and auto-replanning GoapBrain.",
    ),
    (
        "htn",
        "htn",
        "moonbitstack/moonmind/htn",
        "Hierarchical task network (HTN) planner with backtracking sandbox decomposition.",
    ),
    (
        "tactic",
        "tactic",
        "moonbitstack/moonmind/tactic",
        "2D spatial tactical influence maps with momentum decay propagation and layer blending.",
    ),
    (
        "mcts",
        "mcts",
        "moonbitstack/moonmind/mcts",
        "Open GameState contract, iterative-deepening Alpha-Beta pruning, and UCT MCTS.",
    ),
    (
        "laws",
        "laws",
        "moonbitstack/moonmind/laws",
        "Five executable invariants carrying proof specs for the formal proof checker.",
    ),
]

FAVICON = (
    "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'%3E"
    "%3Ccircle cx='32' cy='32' r='31' fill='%23161412'/%3E"
    "%3Cpath d='M34.6 7.54A24.6 24.6 0 0 1 54.48 41.98M51.88 46.48A24.6 24.6 0 0 1 12.12 46.48M9.52 41.98A24.6 24.6 0 0 1 29.4 7.54' fill='none' stroke='%23f1e8d4' stroke-width='4.8'/%3E"
    "%3Cpath d='M43.87 25.79A13.4 13.4 0 1 1 38.21 20.13' fill='none' stroke='%23f1e8d4' stroke-width='3.6'/%3E"
    "%3Cpath d='M37.6 26.4L43.2 20.8' fill='none' stroke='%23f1e8d4' stroke-width='3.4' stroke-linecap='round'/%3E"
    "%3Ccircle cx='46.8' cy='17.2' r='4.4' fill='%23f1e8d4'/%3E"
    "%3Ccircle cx='32' cy='32' r='5.8' fill='%23ff4a17'/%3E%3C/svg%3E"
)

GITHUB_ICON = (
    '<svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">'
    '<path d="M12 .5A11.5 11.5 0 0 0 .5 12a11.5 11.5 0 0 0 7.86 10.92c.58.1.79-.25.79-.56v-2c-3.2.7-3.88-1.37-3.88-1.37'
    '-.53-1.33-1.28-1.69-1.28-1.69-1.05-.71.08-.7.08-.7 1.16.08 1.77 1.19 1.77 1.19 1.03 1.77 2.7 1.26 3.36.96.1-.75.4-1.26.73-1.55'
    "-2.55-.29-5.24-1.28-5.24-5.68 0-1.26.45-2.28 1.19-3.09-.12-.29-.52-1.46.11-3.04 0 0 .97-.31 3.17 1.18a11 11 0 0 1 5.77 0c2.2-1.49 3.17-1.18 3.17-1.18"
    ".63 1.58.23 2.75.11 3.04.74.81 1.19 1.83 1.19 3.09 0 4.41-2.7 5.38-5.26 5.67.41.36.78 1.06.78 2.14v3.17c0 .31.21.67.8.56A11.5 11.5 0 0 0 23.5 12 11.5 11.5 0 0 0 12 .5Z\"/></svg>"
)

BRAND_MARK = (
    '<svg class="brand-mark" viewBox="0 0 64 64" aria-hidden="true">'
    '<path d="M34.6 7.54A24.6 24.6 0 0 1 54.48 41.98M51.88 46.48A24.6 24.6 0 0 1 12.12 46.48M9.52 41.98A24.6 24.6 0 0 1 29.4 7.54" fill="none" stroke="currentColor" stroke-width="4.8"/>'
    '<path d="M43.87 25.79A13.4 13.4 0 1 1 38.21 20.13" fill="none" stroke="currentColor" stroke-width="3.6"/>'
    '<path d="M37.6 26.4L43.2 20.8" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round"/>'
    '<circle cx="46.8" cy="17.2" r="4.4" fill="currentColor"/>'
    '<circle cx="32" cy="32" r="5.8" fill="var(--spot)"/></svg>'
)

TICKER = """<div class="ticker" aria-hidden="true">
  <div class="track">
    <span>Decide every frame</span><span>16 ms budget</span><span>Behavior trees · HFSM · Utility AI</span><span>One open Brain trait</span><span>4 targets · 0 network deps</span>
    <span>Decide every frame</span><span>16 ms budget</span><span>Behavior trees · HFSM · Utility AI</span><span>One open Brain trait</span><span>4 targets · 0 network deps</span>
  </div>
</div>"""

NAV = [
    ("index.html", "nav_home", "Home"),
    ("guide.html", "nav_guide", "Guide"),
    ("api.html", "nav_api", "API"),
    ("playground.html", "nav_playground", "Playground"),
]


def header() -> str:
    tabs = []
    for href, key, label in NAV:
        current = ' aria-current="page"' if href == "api.html" else ""
        tabs.append(f'      <a href="{href}"{current} data-i18n="{key}">{label}</a>')
    tabs.append(
        f'      <a class="gh" href="https://github.com/moonbitstack/moonmind" aria-label="GitHub repository" data-i18n-aria="nav_github">{GITHUB_ICON}</a>'
    )
    return f"""<header class="mast">
  <div class="sheet mast-in">
    <a class="brand" href="index.html" aria-label="moonmind home">
      {BRAND_MARK}
      <span class="word">moon<i>mind</i></span>
    </a>
    <nav class="nav" aria-label="Primary">
{chr(10).join(tabs)}
    </nav>
    <div class="tools">
      <details class="toolbox">
        <summary class="chip" aria-label="Display settings">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.6M12 18.9v2.6M2.5 12h2.6M18.9 12h2.6M5.3 5.3l1.8 1.8M16.9 16.9l1.8 1.8M18.7 5.3l-1.8 1.8M7.1 16.9l-1.8 1.8"/></svg>
          <span class="lbl" data-i18n="tools">Display</span>
        </summary>
        <div class="tool-panel">
          <label><span data-i18n="theme_label">Sheet mode</span>
            <select id="theme-select" aria-label="Sheet mode">
              <option value="system" data-i18n="theme_system">Follow system</option>
              <option value="light" data-i18n="theme_light">Paper (light)</option>
              <option value="dark" data-i18n="theme_dark">Ink (dark)</option>
              <option value="scheduled" data-i18n="theme_scheduled">Scheduled 07:00–19:00</option>
            </select>
          </label>
          <label><span data-i18n="tz_label">IANA time zone</span>
            <input id="tz-input" type="text" list="tz-list" autocomplete="off" spellcheck="false" data-i18n-placeholder="tz_placeholder" placeholder="e.g. Asia/Shanghai">
          </label>
          <datalist id="tz-list">
            <option value="UTC"></option>
            <option value="Asia/Shanghai"></option>
            <option value="Asia/Tokyo"></option>
            <option value="Asia/Singapore"></option>
            <option value="Europe/London"></option>
            <option value="Europe/Berlin"></option>
            <option value="America/New_York"></option>
            <option value="America/Los_Angeles"></option>
            <option value="Australia/Sydney"></option>
          </datalist>
          <p class="note" data-i18n="theme_note">First visit follows the system. A manual choice lasts the session; scheduled uses paper 07:00–19:00 in your zone and ink at night.</p>
          <p class="note" id="theme-state"></p>
        </div>
      </details>
      <button class="chip" id="lang-toggle" type="button" aria-label="Switch interface language">ZH</button>
    </div>
  </div>
</header>"""


FOOTER = """<footer class="site-foot">
  <div class="sheet">
    <div class="foot">
      <div class="big">Decide first.<br><i>Explain later.</i></div>
      <div class="foot-side">
        <p>A per-frame low-latency decision core in MoonBit: the tree, the ladder and the score, all behind an open Brain contract with zero network dependencies.</p>
        <div class="foot-links">
          <a href="index.html">Home</a><a href="guide.html">Guide</a><a href="api.html">API</a><a href="playground.html">Playground</a>
          <a href="https://github.com/moonbitstack/moonmind">GitHub</a>
          <a href="https://mooncakes.io/docs/moonbitstack/moonmind">mooncakes</a>
        </div>
      </div>
    </div>
    <div class="colophon"><span>moonbitstack/moonmind · per-frame decision core · Apache-2.0</span><span><a href="https://github.com/moonbitstack/moonmind">github.com/moonbitstack/moonmind</a></span></div>
  </div>
</footer>"""


def page(body: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>moonmind — API reference</title>
<meta name="description" content="Complete generated API reference for moonmind: the Brain contract, behavior trees, hierarchical state machines, utility scoring and proof laws.">
<meta name="color-scheme" content="light dark">
<link rel="icon" type="image/svg+xml" href="{FAVICON}">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Anton&amp;family=Space+Grotesk:wght@400;500;600;700&amp;family=Space+Mono:wght@400;700&amp;display=swap" rel="stylesheet">
<link rel="stylesheet" href="assets/base.css">
<link rel="stylesheet" href="assets/home.css">
<link rel="stylesheet" href="assets/pages.css">
<link rel="stylesheet" href="assets/responsive.css">
</head>
<body data-page="api">
<a class="skip-link" href="#main" data-i18n="skip_link">Skip to content</a>

{TICKER}

{header()}

<main id="main" class="sheet">
{body}
</main>

{FOOTER}

<script type="module" src="assets/site.js"></script>
</body>
</html>
"""


# ------------------------------------------------------------------ docs


def doc_files(alias: str, directory: str) -> list[pathlib.Path]:
    base = SRC if directory == "" else SRC / directory
    files = [
        p
        for p in sorted(base.glob("*.mbt"))
        if not p.name.endswith(("_test.mbt", "_wbtest.mbt"))
    ]
    return files


def clean_doc(lines: list[str]) -> str:
    return " ".join(line.strip() for line in lines if line.strip()).strip()


def collect_docs(alias: str, directory: str) -> dict[str, str]:
    docs: dict[str, str] = {}
    for path in doc_files(alias, directory):
        pending: list[str] = []
        context: str | None = None
        context_key = ""
        depth = 0
        for raw in path.read_text(encoding="utf-8").splitlines():
            stripped = raw.strip()
            if stripped.startswith("///"):
                content = stripped[3:]
                if content.startswith("|"):
                    content = content[1:]
                pending.append(content.strip())
                continue
            if not stripped:
                continue
            if stripped.startswith("#"):
                continue
            if context is not None:
                indent = len(raw) - len(raw.lstrip(" "))
                if stripped.startswith("}"):
                    depth -= 1
                    if depth <= 0:
                        context = None
                        context_key = ""
                    pending = []
                    continue
                if context == "enum" and indent == 2:
                    m = re.match(r"([A-Z][A-Za-z0-9_]*)", stripped)
                    if m:
                        key = f"{context_key}::{m.group(1)}"
                        text = clean_doc(pending)
                        if text:
                            docs[key] = text
                        pending = []
                        continue
                if context == "trait" and indent == 2:
                    m = re.match(r"fn\s+([A-Za-z_][A-Za-z0-9_]*)", stripped)
                    if m:
                        key = f"{context_key}::{m.group(1)}"
                        text = clean_doc(pending)
                        if text:
                            docs[key] = text
                        pending = []
                        continue
                if context == "struct" and indent == 2:
                    pending = []
                    continue
                pending = []
                continue

            m = re.match(r"pub\s+fn\s+([A-Za-z_][A-Za-z0-9_:]*)", stripped)
            if m:
                text = clean_doc(pending)
                if text:
                    docs[m.group(1)] = text
                pending = []
                continue
            m = re.match(r"pub\s+let\s+([A-Za-z_][A-Za-z0-9_]*)", stripped)
            if m:
                text = clean_doc(pending)
                if text:
                    docs[m.group(1)] = text
                pending = []
                continue
            m = re.match(
                r"pub(?:\([a-z]+\))?\s+(enum|struct|suberror|trait)\s+([A-Za-z_][A-Za-z0-9_]*)",
                stripped,
            )
            if m:
                kind, name = m.group(1), m.group(2)
                text = clean_doc(pending)
                if text:
                    docs[name] = text
                pending = []
                if "{" in stripped:
                    context = "trait" if kind == "trait" else ("struct" if kind == "struct" else "enum")
                    context_key = name
                    depth = 1
                continue
            m = re.match(r"pub\s+impl\s+(.*)", stripped)
            if m:
                sig = m.group(1).strip()
                if " with " in sig:
                    sig = sig.split(" with ", 1)[0].strip()
                text = clean_doc(pending)
                if text:
                    docs["impl:" + sig] = text
                pending = []
                continue
            pending = []
    return docs


# ------------------------------------------------------------------ mbti


def parse_mbti(alias: str) -> list[dict]:
    path = SRC / ("pkg.generated.mbti" if alias == "moonmind" else f"{alias}/pkg.generated.mbti")
    if not path.exists():
        raise SystemExit(f"gen_api: missing interface file {path.relative_to(ROOT)}")
    lines = path.read_text(encoding="utf-8").splitlines()
    items: list[dict] = []
    i = 0
    while i < len(lines):
        raw = lines[i]
        line = raw.strip()
        if not line or line.startswith("//") or line.startswith("package ") or line.startswith("import ") or line in ("{", "}"):
            i += 1
            continue
        m = re.match(r"pub\s+fn\s+([A-Za-z_][A-Za-z0-9_:]*)", line)
        if m:
            items.append({"kind": "fn", "name": m.group(1), "sig": line})
            i += 1
            continue
        m = re.match(r"pub\s+let\s+([A-Za-z_][A-Za-z0-9_]*)", line)
        if m:
            items.append({"kind": "value", "name": m.group(1), "sig": line})
            i += 1
            continue
        m = re.match(r"pub\s+impl\s+(.*)", line)
        if m:
            sig = m.group(1).strip()
            if " with " in sig:
                sig = sig.split(" with ", 1)[0].strip()
            items.append({"kind": "impl", "name": sig, "sig": line, "doc_key": "impl:" + sig})
            depth = line.count("{") - line.count("}")
            i += 1
            while i < len(lines) and depth > 0:
                depth += lines[i].count("{") - lines[i].count("}")
                i += 1
            continue
        m = re.match(
            r"pub(?:\([a-z]+\))?\s+(enum|struct|suberror|trait)\s+([A-Za-z_][A-Za-z0-9_]*)",
            line,
        )
        if m:
            kind, name = m.group(1), m.group(2)
            header = line.split("{", 1)[0].strip()
            item: dict = {
                "kind": "trait" if kind == "trait" else "type",
                "decl": kind,
                "name": name,
                "sig": header,
                "children": [],
            }
            body: list[str] = []
            if "{" in line:
                depth = line.count("{") - line.count("}")
                i += 1
                while i < len(lines) and depth > 0:
                    body.append(lines[i])
                    depth += lines[i].count("{") - lines[i].count("}")
                    i += 1
            else:
                i += 1
            if kind in ("enum", "suberror"):
                for b in body:
                    mm = re.match(r"\s+([A-Z][A-Za-z0-9_]*)\b", b)
                    if mm:
                        item["children"].append({"kind": "variant", "name": mm.group(1), "sig": b.strip()})
            elif kind == "trait":
                for b in body:
                    mm = re.match(r"\s+(fn\s+[A-Za-z_][A-Za-z0-9_]*\(.*)", b)
                    if mm:
                        mname = re.match(r"fn\s+([A-Za-z_][A-Za-z0-9_]*)", mm.group(1)).group(1)
                        item["children"].append({"kind": "trait_method", "name": mname, "sig": b.strip()})
            items.append(item)
            continue
        i += 1
    return items


def format_doc(text: str) -> str:
    escaped = html.escape(text, quote=False)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    return escaped


KIND_LABEL = {
    "fn": "fn",
    "value": "value",
    "type": "type",
    "trait": "trait",
    "impl": "impl",
    "variant": "variant",
    "trait_method": "method",
}


def item_html(alias: str, item: dict, docs: dict[str, str]) -> str:
    key = item.get("doc_key", item["name"])
    full_key = f"{alias}:{key}"
    doc = docs.get(key)
    if not doc:
        raise SystemExit(f"gen_api: no /// documentation for {full_key}")
    kind = item["kind"]
    if kind == "trait_method":
        kind_cls = "k-method"
    elif kind == "variant":
        kind_cls = "k-variant"
    elif kind in ("type",):
        kind_cls = "k-type"
    elif kind == "trait":
        kind_cls = "k-trait"
    else:
        kind_cls = "k-fn"
    label = KIND_LABEL.get(kind, kind)
    if kind == "type":
        label = item.get("decl", "type")
    out = []
    out.append(f'      <article class="api-item" data-api-key="{html.escape(full_key)}">')
    out.append('        <div class="api-sig">')
    out.append(f'          <span class="api-kind {kind_cls}">{html.escape(label)}</span>')
    out.append(f'          <span class="api-name">{html.escape(item["name"])}</span>')
    out.append(f'          <code>{html.escape(item["sig"])}</code>')
    out.append("        </div>")
    out.append(f'        <div class="api-desc"><p>{format_doc(doc)}</p></div>')
    for child in item.get("children", []):
        ckey = f"{item['name']}::{child['name']}"
        cdoc = docs.get(ckey)
        if not cdoc:
            raise SystemExit(f"gen_api: no /// documentation for {alias}:{ckey}")
        if child["kind"] == "variant":
            out.append(
                f'        <ul class="api-variants"><li data-api-key="{html.escape(alias + ":" + ckey)}"><code>{html.escape(child["sig"])}</code><span>{format_doc(cdoc)}</span></li></ul>'
            )
        else:
            out.append(f'        <div class="api-sub" data-api-key="{html.escape(alias + ":" + ckey)}">')
            out.append('          <div class="api-sig">')
            out.append(f'            <span class="api-kind k-method">{label}</span>')
            out.append(f'            <span class="api-name">{html.escape(child["name"])}</span>')
            out.append(f'            <code>{html.escape(child["sig"])}</code>')
            out.append("          </div>")
            out.append(f'          <div class="api-desc"><p>{format_doc(cdoc)}</p></div>')
            out.append("        </div>")
    out.append("      </article>")
    return "\n".join(out)


def build() -> tuple[str, int]:
    sections = []
    rail = []
    total = 0
    for alias, directory, module, blurb in PACKAGES:
        docs = collect_docs(alias, directory)
        items = parse_mbti(alias)
        parts = []
        for item in items:
            parts.append(item_html(alias, item, docs))
            total += 1 + len(item.get("children", []))
        count = sum(1 + len(it.get("children", [])) for it in items)
        sections.append(
            f"""    <section class="api-pkg" id="pkg-{alias}">
      <div class="api-pkg-head">
        <h2>{alias}</h2>
        <span class="path">{module}</span>
        <span class="alias">{count} entr{"y" if count == 1 else "ies"}</span>
      </div>
      <p class="api-pkg-blurb">{html.escape(blurb)}</p>
{chr(10).join(parts)}
    </section>"""
        )
        rail.append(f'      <a href="#pkg-{alias}"><b>{alias}</b><span>{count}</span></a>')

    body = f"""  <section class="page-hero">
    <div class="kicker"><b>Index 04</b> <span class="dot"></span> API reference <span class="k-right">moonbitstack / moonmind</span></div>
    <h1>Every public <em>name</em>,<br>indexed.</h1>
    <p class="lede">Generated from each package's compiler-exported <b>.mbti</b> interface and source doc comments. The page lists <b>{total} public entries</b> across six packages; signatures are copied from the interface, so the index cannot drift from the shipped API.</p>
    <div class="meta-row"><span>Generated by scripts/gen_api.py</span><span>Deterministic output</span><span class="hot">{total} entries · 6 packages</span></div>
  </section>

  <div class="api-layout">
    <nav class="api-rail" aria-label="Packages">
      <h2>Packages</h2>
{chr(10).join(rail)}
      <p class="rail-note">Entries follow the interface file order. Variants and trait methods are listed under their types. The Docs workflow regenerates this page and fails when the diff is non-empty.</p>
    </nav>
    <div class="api-main">
{chr(10).join(sections)}
    </div>
  </div>"""
    return page(body), total


def main() -> int:
    content, total = build()
    OUT.write_text(content, encoding="utf-8", newline="\n")
    print(f"gen_api OK: docs/api.html, {total} entries across {len(PACKAGES)} packages")
    return 0


if __name__ == "__main__":
    sys.exit(main())
