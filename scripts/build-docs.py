#!/usr/bin/env python3
"""Builds the documentation page of the website from docs/reference.md.

    python3 scripts/build-docs.py        (run from the repo root; writes docs/docs/index.html)

The reference stays the one source: GitHub shows the markdown, the website shows this page, in the main site's
style (fonts, colours, spacing). Only the markdown the reference uses is supported: headings, paragraphs, nested
and numbered lists, tables, fenced code, inline code, bold, italic and links. No dependencies.
"""
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# The tasks the docs home offers under "I want to…", by their heading's id in How do I.
WANTS = ["see-what-a-program-really-does", "see-what-happened-last-night", "see-what-an-ai-coding-agent-did",
         "ask-whether-something-is-dangerous", "stop-being-asked-about-an-app-i-trust",
         "keep-programs-away-from-my-keys-and-passwords", "be-asked-before-a-program-connects-somewhere-new",
         "block-a-website-or-an-address"]
SRC = ROOT / "docs" / "reference.md"                  # the front page: intro and the list of chapters
CHAPTERS = ROOT / "docs" / "reference"               # one Markdown file per chapter (NN-name.md)
OUT_DIR = ROOT / "docs" / "docs"                     # index.html (overview) and one page per chapter
PAGES = {}                                           # "03-features.md" -> "features.html" (filled by main)
SITE = "https://hostwatch.tech/"
REPO = "https://github.com/everythings-gonna-be-alright/Hostwatch"


def slug(text):
    s = re.sub(r"<[^>]+>", "", text)
    s = re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")
    return s or "section"


def inline(text):
    """Escape, then apply inline markdown (code spans first, so their contents stay literal)."""
    codes = []

    def keep(m):
        codes.append("<code>" + html.escape(m.group(1)) + "</code>")
        return f"\x00{len(codes) - 1}\x00"

    text = re.sub(r"`([^`]+)`", keep, text)
    text = html.escape(text, quote=False).replace("\\*", "\x01")   # "\*" is a star, not emphasis

    def link(m):
        label, url = m.group(1), m.group(2)
        page = re.match(r"^(?:reference/)?(\d\d-[a-z0-9-]+\.md)(#.*)?$", url)
        if page and page.group(1) in PAGES:              # another chapter: its page
            url = PAGES[page.group(1)] + (page.group(2) or "")
        elif url.endswith(".md") or ".md#" in url:        # other repo files go to GitHub
            url = f"{REPO}/blob/main/" + re.sub(r"^(\.\./)+", "", url)
        external = url.startswith("http")
        attrs = ' target="_blank" rel="noopener"' if external else ""
        return f'<a href="{html.escape(url)}"{attrs}>{label}</a>'

    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", link, text)
    text = re.sub(r"&lt;(https?://[^\s&]+)&gt;", r'<a href="\1" target="_blank" rel="noopener">\1</a>', text)   # <https://…> autolinks
    text = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"(?<![\w*])\*([^*\n]+)\*(?![\w*])", r"<i>\1</i>", text)
    text = re.sub(r"\x00(\d+)\x00", lambda m: codes[int(m.group(1))], text)
    return text.replace("\x01", "*")


def convert(md, seen=None, prefix=""):
    lines = md.split("\n")
    out, toc = [], []
    i, n = 0, len(lines)
    para = []
    seen = {} if seen is None else seen
    blocks = []                                             # the "::: …" blocks open at this line, innermost last

    def flush():
        if para:
            html = inline(" ".join(x.strip() for x in para))
            # "**How it starts:** as a service…": the label becomes a small heading of its own line.
            lead = re.match(r'<b>([^<]{1,60}?):</b>\s*', html)
            if lead:
                rest = html[lead.end():]
                # It starts a line of its own now: a sentence. Only an all-lowercase first word (not macOS, iPhone).
                if re.match(r'[a-z]+\b', rest): rest = rest[:1].upper() + rest[1:]
                out.append(f'<p class="lead"><b>{lead.group(1)}</b>' + rest + "</p>")
            else:
                out.append("<p>" + html + "</p>")
            para.clear()

    def unique(s):
        seen[s] = seen.get(s, 0) + 1
        return s if seen[s] == 1 else f"{s}-{seen[s]}"

    while i < n:
        line = lines[i]
        # "::: details" … ":::": the rest of a topic, every rule and limit. Open as soon as the topic is, no second click.
        if line.strip() == "::: details":
            flush()
            out.append('<div class="deep">')
            blocks.append("</div><!-- /deep -->")
            i += 1
            continue
        # "::: rules" … ":::", inside the details: the exact rules, folded under one line. What a person does comes
        # first, how Hostwatch decides it is there for whoever wants it, and search and links still open it.
        if line.strip() == "::: rules":
            flush()
            out.append('<details class="rules"><summary><span>Exact rules</span><small>How Hostwatch decides, '
                       'every limit and edge case</small></summary><div class="rules-body">')
            blocks.append("</div></details>")
            i += 1
            continue
        if line.strip() == ":::":
            flush()
            out.append(blocks.pop() if blocks else "</div><!-- /deep -->")
            i += 1
            continue
        if line.startswith("```"):
            flush()
            lang = line[3:].strip()
            j = i + 1
            code = []
            while j < n and not lines[j].startswith("```"):
                code.append(lines[j])
                j += 1
            out.append(f'<pre data-lang="{html.escape(lang)}"><code>' + html.escape("\n".join(code)) + "</code></pre>")
            i = j + 1
            continue
        # GitHub's alerts, so they render the same there: "> [!NOTE]" (Info) and "> [!WARNING]", then "> " lines.
        cm = re.match(r"^>\s*\[!(NOTE|TIP|WARNING|CAUTION|IMPORTANT)\]\s*$", line)
        if cm:
            flush()
            kind = "warning" if cm.group(1) in ("WARNING", "CAUTION", "IMPORTANT") else "info"
            j, body = i + 1, []
            while j < n and lines[j].startswith(">"):
                body.append(lines[j][1:].strip())
                j += 1
            paras = [" ".join(p.split("\n")) for p in "\n".join(body).split("\n\n") if p.strip()]
            inner = "".join(f"<p>{inline(p)}</p>" for p in paras)
            title = "Warning" if kind == "warning" else "Info"
            out.append(f'<aside class="callout {kind}" role="note"><p class="callout-title">{title}</p>{inner}</aside>')
            i = j
            continue
        m = re.match(r"^(#{1,5})\s+(.*)$", line)
        if m:
            flush()
            level, text = len(m.group(1)), m.group(2).strip()
            if level == 1:                                  # the page has its own title
                i += 1
                continue
            sid = unique(slug(text)) if level == 2 else unique(prefix + slug(text))
            out.append(f'<h{level} id="{sid}"><a class="anchor" href="#{sid}" aria-label="Link to this section">#</a>{inline(text)}</h{level}>')
            toc.append((level, sid, re.sub(r"<[^>]+>", "", inline(text))))
            i += 1
            continue
        if line.startswith("|") and i + 1 < n and re.match(r"^\|[\s:|-]+\|\s*$", lines[i + 1]):
            flush()
            head = [c.strip() for c in line.strip().strip("|").split("|")]
            rows = []
            j = i + 2
            while j < n and lines[j].startswith("|"):
                rows.append([c.strip() for c in lines[j].strip().strip("|").split("|")])
                j += 1
            t = ['<div class="table"><table><thead><tr>' + "".join(f"<th>{inline(c)}</th>" for c in head) + "</tr></thead><tbody>"]
            for r in rows:
                t.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>")
            t.append("</tbody></table></div>")
            out.append("".join(t))
            i = j
            continue
        if re.match(r"^\s*([-*]|\d+\.)\s+", line):
            flush()
            j, block = i, []
            while j < n and (re.match(r"^\s*([-*]|\d+\.)\s+", lines[j]) or (lines[j].startswith("  ") and lines[j].strip())):
                block.append(lines[j])
                j += 1
            out.append(render_list(block))
            i = j
            continue
        if not line.strip():
            flush()
            i += 1
            continue
        shot = re.match(r"^!\[([^\]]*)\]\(([^)\s]+)\)\s*$", line)
        if shot:                                            # a picture on a line of its own, its caption under it
            flush()
            out.append(figure(shot.group(1), shot.group(2)))
            i += 1
            continue
        para.append(line)
        i += 1
    flush()
    return "\n".join(out), toc


def diagram(caption, src):
    """A pipeline diagram (docs/pipeline). Its SVG follows the computer's theme, the site follows its own switch, so
    the page gets a dark and a light copy (docs/docs/diagrams) and shows the one that matches the site."""
    svg = (CHAPTERS / src).resolve().read_text()
    media = re.search(r"@media \(prefers-color-scheme: dark\) \{\n(.*?)\n\}\n(?=</style>)", svg, re.S)
    if not media:
        raise SystemExit(f"{src}: no dark theme block, redraw it with scripts/draw-pipeline.py")
    themed = {"dark": svg[:media.start()] + media.group(1) + "\n" + svg[media.end():],
              "light": svg[:media.start()] + svg[media.end():]}
    out = OUT_DIR / "diagrams"
    out.mkdir(exist_ok=True)
    name = Path(src).stem
    width, height = re.search(r'<svg[^>]* width="(\d+)" height="(\d+)"', svg).groups()
    alt = html.escape(caption, quote=True)
    imgs = ""
    for theme, text in themed.items():
        (out / f"{name}-{theme}.svg").write_text(text)
        imgs += (f'<a class="{theme}" href="diagrams/{name}-{theme}.svg" target="_blank" rel="noopener" '
                 f'aria-label="Open the diagram full size"><img src="diagrams/{name}-{theme}.svg" alt="{alt}" '
                 f'loading="lazy" decoding="async" width="{width}" height="{height}"></a>')
    return f'<figure class="diagram">{imgs}<figcaption>{inline(caption)}</figcaption></figure>'


def figure(caption, src):
    """A screenshot: framed, sized from the file so the page doesn't jump, and opened full size on a click."""
    if src.endswith(".svg"):
        return diagram(caption, src)
    path = (CHAPTERS / src).resolve()
    png = path.with_suffix(".png")
    size, full, small = "", src, ""
    if png.exists():                                        # the PNG twin carries the size, and is the full-size view
        data = png.read_bytes()[16:24]
        width = int.from_bytes(data[:4], "big")
        size = f' width="{width}" height="{int.from_bytes(data[4:], "big")}"'
        if width < 1400:                                    # a small window caught at double density: shown at its real size
            size += f' style="max-width: {width // 2}px"'
            small = " small"
        full = src.rsplit(".", 1)[0] + ".png"
    alt = html.escape(caption, quote=True)
    return (f'<figure class="shot{small}"><a href="{html.escape(full)}" target="_blank" rel="noopener" aria-label="Open the picture full size">'
            f'<img src="{html.escape(src)}" alt="{alt}" loading="lazy" decoding="async"{size}></a>'
            f'<figcaption>{inline(caption)}</figcaption></figure>')


def render_list(block):
    """Nested lists by indentation; continuation lines join the item above them."""
    items = []                                              # (indent, ordered, text)
    for raw in block:
        m = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)$", raw)
        if m:
            items.append([len(m.group(1)), m.group(2)[0].isdigit(), m.group(3)])
        elif items:
            items[-1][2] += " " + raw.strip()

    def build(k, indent):
        ordered = items[k][1]
        tag = "ol" if ordered else "ul"
        parts = [f"<{tag}>"]
        while k < len(items) and items[k][0] >= indent:
            if items[k][0] > indent:
                sub, k = build(k, items[k][0])
                parts[-1] = parts[-1][: -len("</li>")] + sub + "</li>"
                continue
            parts.append(f"<li>{inline(items[k][2])}</li>")
            k += 1
        parts.append(f"</{tag}>")
        return "".join(parts), k

    result, k = [], 0
    while k < len(items):
        s, k = build(k, items[k][0])
        result.append(s)
    return "".join(result)


# Line icons for the feature groups (as the app's tab symbols where it has one: checklist, connected dots, globe).
GROUP_ICONS = {
    "learns-what-s-normal": '<path d="M2.5 4.2l1.1 1.1 2-2.2M2.5 9.7l1.1 1.1 2-2.2M7.5 4.5h6M7.5 10h6"/>',
    "connects-the-dots": '<circle cx="3.5" cy="12" r="1.6"/><circle cx="8" cy="4" r="1.6"/><circle cx="12.5" cy="11" r="1.6"/>'
                         '<path d="M4.4 10.6 7.2 5.4M8.9 5.4l2.8 4.2M5.1 11.8l5.8-.7"/>',
    "watches-the-network": '<circle cx="8" cy="8" r="6.2"/><ellipse cx="8" cy="8" rx="2.6" ry="6.2"/><path d="M1.9 6h12.2M1.9 10h12.2"/>',
    "steps-in-when-needed": '<circle cx="8" cy="8" r="6.2"/><path d="M6.4 5.4v5.2M9.6 5.4v5.2"/>',
    "knows-known-threats": '<path d="M5.5 1.8h5l3.7 3.7v5l-3.7 3.7h-5l-3.7-3.7v-5z"/><path d="M8 4.9v3.8"/>'
                           '<circle cx="8" cy="11.2" r=".6" fill="currentColor" stroke="none"/>',
    "ai-when-you-want-it": '<path d="M7 2.3l1.2 3.4 3.4 1.2-3.4 1.2L7 11.5 5.8 8.1 2.4 6.9l3.4-1.2z"/>'
                           '<path d="M12.3 10l.5 1.4 1.4.5-1.4.5-.5 1.4-.5-1.4-1.4-.5 1.4-.5z"/>',
}


SECTION_ICONS = {
    # Getting started
    "what-you-need": '<rect x="3.2" y="2.4" width="9.6" height="12" rx="1.6"/><path d="M6 1.6h4v1.8H6zM5.6 8.4l1.6 1.6 3.2-3.4"/>',
    "install": '<path d="M8 2.2v7.6M5 7l3 3 3-3"/><path d="M2.5 9.5v2.8c0 .8.6 1.4 1.4 1.4h8.2c.8 0 1.4-.6 1.4-1.4V9.5"/>',
    "the-collector-as-a-background-service": '<rect x="4" y="4" width="8" height="8" rx="1.4"/><path d="M6.4 1.8V4M9.6 1.8V4M6.4 12v2.2M9.6 12v2.2M1.8 6.4H4M1.8 9.6H4M12 6.4h2.2M12 9.6h2.2"/>',
    "the-first-day": '<circle cx="8" cy="8" r="6.2"/><path d="M8 4.6V8l2.4 1.6"/>',
    "check-the-download": '<path d="M8 1.8l5 2v4.1c0 3-2.2 5.2-5 6.3-2.8-1.1-5-3.3-5-6.3V3.8z"/><path d="M5.8 8l1.6 1.6 2.9-3.1"/>',
    "where-to-go-next": '<circle cx="8" cy="8" r="6.2"/><path d="M5 8h6M8.6 5.4 11.2 8l-2.6 2.6"/>',
    "if-something-goes-wrong": '<path d="M8 2.2 14.3 13H1.7z"/><path d="M8 6.4v3.2"/><circle cx="8" cy="11.3" r=".6" fill="currentColor" stroke="none"/>',
    "uninstall": '<path d="M3 4.4h10M6.4 4.4V2.8h3.2v1.6M4.4 4.4l.6 8.4c0 .6.5 1 1.1 1h3.8c.6 0 1.1-.4 1.1-1l.6-8.4"/>',
    "after-a-restart": '<path d="M13.2 8a5.2 5.2 0 1 1-1.6-3.8"/><path d="M12 1.8v2.8H9.2"/>',
    # Everyday use
    "controls-at-a-glance": '<path d="M2 4.5h12M2 11.5h12"/><circle cx="5.5" cy="4.5" r="1.6" fill="var(--bg)"/><circle cx="10.5" cy="11.5" r="1.6" fill="var(--bg)"/>',
    "hud": '<rect x="1.8" y="2.8" width="12.4" height="10.4" rx="1.8"/><rect x="8.6" y="4.6" width="3.8" height="4" rx=".8"/>',
    "window-tabs": '<rect x="1.8" y="4.6" width="12.4" height="8.6" rx="1.6"/><path d="M1.8 4.6v-.4c0-.8.6-1.4 1.4-1.4h3.4c.8 0 1.4.6 1.4 1.4v.4"/>',
    "running-now": '<path d="M1.6 8.4h2.6l1.8-4.2 3 8 1.9-4.6h3.5"/>',
    "heavy-processes": '<path d="M8 1.8c.4 2.2 3.6 3.4 3.6 7a3.6 3.6 0 0 1-7.2 0c0-1.5.8-2.5 1.6-3.3.2 1.1.8 1.7 1.4 2C7.2 5.6 7.4 3.6 8 1.8z"/>',
    "resource-use-cpu-memory-network-disk": '<path d="M2.4 13.6h11.2"/><rect x="3.4" y="8" width="2" height="4" rx=".5"/><rect x="7" y="5" width="2" height="7" rx=".5"/><rect x="10.6" y="2.6" width="2" height="9.4" rx=".5"/>',
    "time-travel": '<path d="M2.6 8a5.4 5.4 0 1 0 1.6-3.8"/><path d="M2.4 2.2v2.6H5M8 5v3l2 1.4"/>',
    # Settings
    "settings-general": '<circle cx="8" cy="8" r="2.1"/><path d="M8 1.6v1.9M8 12.5v1.9M14.4 8h-1.9M3.5 8H1.6M12.5 3.5l-1.3 1.3M4.8 11.2l-1.3 1.3M12.5 12.5l-1.3-1.3M4.8 4.8L3.5 3.5"/>',
    "settings-notifications": '<path d="M4 11V7a4 4 0 0 1 8 0v4l1.2 1.4H2.8z"/><path d="M6.6 14h2.8"/>',
    "settings-hud": '<rect x="1.8" y="2.8" width="12.4" height="10.4" rx="1.8"/><rect x="8.6" y="4.6" width="3.8" height="4" rx=".8"/>',
    "settings-holding-and-alerts": '<path d="M5 8.4V3.6a1 1 0 0 1 2 0v4M7 7.2V2.8a1 1 0 0 1 2 0v4.4M9 7.4V3.6a1 1 0 0 1 2 0v5.2c0 3-1.8 5-4.2 5-1.6 0-2.6-.8-3.6-2.4L2 9.2a1 1 0 0 1 1.6-1.2L5 9.6"/>',
    "settings-learning-this-mac": '<path d="M1.6 6.2L8 3.2l6.4 3-6.4 3z"/><path d="M4.4 7.6v3.2c1 .9 2.2 1.4 3.6 1.4s2.6-.5 3.6-1.4V7.6M14.4 6.2v3.6"/>',
    "settings-threat-lists": '<path d="M8 1.8l5.2 2v4c0 3.1-2.2 5.3-5.2 6.4-3-1.1-5.2-3.3-5.2-6.4v-4z"/><path d="M8 5.2v3.4M8 10.6v.2"/>',
    "firewall-settings": '<path d="M8 1.8l5.2 2v4c0 3.1-2.2 5.3-5.2 6.4-3-1.1-5.2-3.3-5.2-6.4v-4z"/>',
    "settings-models": '<rect x="4" y="4" width="8" height="8" rx="1.4"/><path d="M6.4 1.8V4M9.6 1.8V4M6.4 12v2.2M9.6 12v2.2M1.8 6.4H4M1.8 9.6H4M12 6.4h2.2M12 9.6h2.2"/>',
    "settings-assistant-and-voice": '<path d="M2.4 3.6h8.4a1.2 1.2 0 0 1 1.2 1.2v4.4a1.2 1.2 0 0 1-1.2 1.2H6.4L3.6 12.6V10.4H2.4a1.2 1.2 0 0 1-1.2-1.2V4.8a1.2 1.2 0 0 1 1.2-1.2z"/><path d="M13.6 6.4v4.4a1.2 1.2 0 0 1-1.2 1.2h-.4v1.8L10 12"/>',
    "settings-checks-and-suggestions": '<path d="M2.2 4.2l1.2 1.2 2-2.2M2.2 9.4l1.2 1.2 2-2.2M7.4 4.4h6.4M7.4 9.6h6.4"/>',
    "settings-coding-agents": '<rect x="1.8" y="2.8" width="12.4" height="10.4" rx="1.8"/><path d="M4.6 6.4L6.6 8l-2 1.6M8.2 10h3.2"/>',
    "settings-exclusions": '<circle cx="8" cy="8" r="6.2"/><path d="M5.2 8h5.6"/>',
    "settings-history": '<rect x="2" y="2.6" width="12" height="3.4" rx="1"/><path d="M3.2 6v6.2c0 .7.5 1.2 1.2 1.2h7.2c.7 0 1.2-.5 1.2-1.2V6M6.4 8.6h3.2"/>',
    "exclusions": '<path d="M2 8s2.2-4.2 6-4.2S14 8 14 8s-2.2 4.2-6 4.2S2 8 2 8z"/><circle cx="8" cy="8" r="1.8"/><path d="M2.6 13.4l10.8-10.8"/>',
    "activity-history": '<path d="M2.6 8a5.4 5.4 0 1 0 1.6-3.8"/><path d="M2.4 2.2v2.6H5M8 5v3l2 1.4"/>',
    # Advanced and command line
    "command-line-flags": '<rect x="1.8" y="2.8" width="12.4" height="10.4" rx="1.8"/><path d="M4.6 6.4l2 1.8-2 1.8M8.4 10.2h3"/>',
    "how-the-collector-works": '<rect x="4" y="4" width="8" height="8" rx="1.4"/><path d="M6.4 1.8V4M9.6 1.8V4M6.4 12v2.2M9.6 12v2.2M1.8 6.4H4M1.8 9.6H4M12 6.4h2.2M12 9.6h2.2"/>',
    "updates": '<circle cx="8" cy="8" r="6.2"/><path d="M8 4.8v6M5.4 8.4L8 11l2.6-2.6"/>',
    # Privacy, security and limits
    "files-hostwatch-writes": '<path d="M1.8 4.4c0-.8.6-1.4 1.4-1.4h3l1.4 1.6h5.2c.8 0 1.4.6 1.4 1.4v6c0 .8-.6 1.4-1.4 1.4H3.2c-.8 0-1.4-.6-1.4-1.4z"/>',
    "encryption-at-rest": '<circle cx="5.2" cy="10.8" r="2.6"/><path d="M7.1 8.9l5.7-5.7M10.6 5.4l1.8 1.8M9 7l1.4 1.4"/>',
    "where-to-start": '<path d="M3.5 14V2.2M3.5 2.8h8.2l-1.8 2.8 1.8 2.8H3.5"/>',
    "what-hostwatch-is-for": '<circle cx="8" cy="8" r="6.2"/><circle cx="8" cy="8" r="2.4"/>',
    "what-hostwatch-assumes": '<circle cx="8" cy="8" r="6.2"/><path d="M5.2 8.2l2 2 3.6-4"/>',
    "trust-boundaries": '<rect x="2" y="3" width="12" height="10" rx="1.6"/><path d="M8 3v10" stroke-dasharray="1.6 1.6"/>',
    "how-hostwatch-protects-itself": '<path d="M8 1.8l5.2 2v4c0 3.1-2.2 5.3-5.2 6.4-3-1.1-5.2-3.3-5.2-6.4v-4z"/><path d="M5.8 8l1.6 1.6 2.9-3.1"/>',
    "known-weaknesses": '<path d="M8 2.2l6.2 11H1.8z"/><path d="M8 6.4v3.2"/><circle cx="8" cy="11.3" r=".6" fill="currentColor" stroke="none"/>',
    "attack-coverage-mitre-att-ck": '<rect x="2.2" y="2.2" width="4.6" height="4.6" rx="1"/><rect x="9.2" y="2.2" width="4.6" height="4.6" rx="1"/>'
                                    '<rect x="2.2" y="9.2" width="4.6" height="4.6" rx="1"/><rect x="9.2" y="9.2" width="4.6" height="4.6" rx="1"/>',
    "checking-these-claims-yourself": '<circle cx="7" cy="7" r="4.4"/><path d="M10.4 10.4l3.2 3.2"/>',
    "what-hostwatch-sees": '<path d="M1.6 8s2.4-4.4 6.4-4.4S14.4 8 14.4 8s-2.4 4.4-6.4 4.4S1.6 8 1.6 8z"/><circle cx="8" cy="8" r="1.9"/>',
    "how-things-get-decided": '<path d="M2.5 4.2l1.1 1.1 2-2.2M2.5 9.7l1.1 1.1 2-2.2M7.5 4.5h6M7.5 10h6"/>',
    "where-you-see-it": '<rect x="1.8" y="2.8" width="12.4" height="9.4" rx="1.6"/><path d="M5.6 14h4.8M1.8 5.6h12.4"/>',
    "what-protects-you": '<path d="M8 1.8l5.2 2v4c0 3.1-2.2 5.3-5.2 6.4-3-1.1-5.2-3.3-5.2-6.4v-4z"/>',
    "security-notes": '<rect x="3" y="7" width="10" height="7" rx="1.6"/><path d="M5.2 7V5.2a2.8 2.8 0 0 1 5.6 0V7"/>',
    "reset-hostwatch": '<path d="M2.8 8a5.2 5.2 0 1 0 1.6-3.8"/><path d="M4 1.8v2.8h2.8"/>',
    "troubleshooting": '<path d="M10.2 2.2a3.4 3.4 0 0 0-3.9 4.5L2.4 10.6a1.4 1.4 0 0 0 2 2l3.9-3.9a3.4 3.4 0 0 0 4.5-3.9l-2 2-1.8-.3-.3-1.8z"/>',
    "no-warranty": '<path d="M8 1.8l5.2 2v4c0 3.1-2.2 5.3-5.2 6.4-3-1.1-5.2-3.3-5.2-6.4v-4z"/><path d="M8 5.4v3.4"/>'
                   '<circle cx="8" cy="11" r=".55" fill="currentColor" stroke="none"/>',
    "known-limitations": '<path d="M8 2.2l6.2 11H1.8z"/><path d="M8 6.4v3.2"/>' + '<circle cx="8" cy="11.4" r=".55" fill="currentColor" stroke="none"/>',
    # For developers
    "how-an-event-becomes-a-decision": '<circle cx="3.6" cy="3.8" r="1.6"/><circle cx="12.4" cy="12.2" r="1.6"/>'
                                       '<path d="M5.2 3.8h5.3a2.1 2.1 0 0 1 0 4.2h-5a2.1 2.1 0 0 0 0 4.2h5.3"/>',
    "build-run": '<path d="M9.4 2.4l4.2 4.2-1.6 1.6-1.4-1.4-6.4 6.4a1.1 1.1 0 0 1-1.6-1.6l6.4-6.4-1.4-1.4z"/>',
    "test": '<circle cx="8" cy="8" r="6.2"/><path d="M5.4 8.1l1.8 1.8 3.4-3.6"/>',
    "demo-mode-screenshots": '<path d="M2 5.6c0-.8.6-1.4 1.4-1.4h1.8l1.2-1.6h3.2l1.2 1.6h1.8c.8 0 1.4.6 1.4 1.4v6c0 .8-.6 1.4-1.4 1.4H3.4c-.8 0-1.4-.6-1.4-1.4z"/><circle cx="8" cy="8.6" r="2.4"/>',
    "prototype-notes": '<path d="M10.8 2.2l3 3-8 8H2.8v-3z"/><path d="M9.2 3.8l3 3"/>',
    "debug-tools-and-environment-variables": '<path d="M8 1.8l6.2 3.2L8 8.2 1.8 5z"/><path d="M1.8 8l6.2 3.2L14.2 8M1.8 11l6.2 3.2 6.2-3.2"/>',
}
GROUP_ICONS.update(SECTION_ICONS)

# One per chapter, for the docs home's cards.
# The comparison chapters, by id: the title and description people search by, and the tools each one names.
COMPARE = {
    "hostwatch-vs-lulu-little-snitch-and-blockblock": {
        "title": "Hostwatch vs LuLu, Little Snitch, BlockBlock: a free alternative",
        "description": "Hostwatch as a free alternative to Little Snitch, LuLu and BlockBlock: what each one does, a table "
                       "of firewall, files, startup items, price and macOS, and when to pick which.",
        "tools": [("LuLu", "https://objective-see.org/products/lulu.html"),
                  ("Little Snitch", "https://www.obdev.at/products/littlesnitch/index.html"),
                  ("BlockBlock", "https://objective-see.org/products/blockblock.html")]},
    "hostwatch-vs-jamf-protect-crowdstrike-falcon-and-microsoft-defender": {
        "title": "Hostwatch vs Jamf Protect, CrowdStrike Falcon, Microsoft Defender",
        "description": "Hostwatch as a free alternative to Jamf Protect, CrowdStrike Falcon and Microsoft Defender for "
                       "one Mac or a small team: who each is for, a table, price, and when to pick which.",
        "tools": [("Jamf Protect", "https://www.jamf.com/products/jamf-protect/"),
                  ("CrowdStrike Falcon", "https://www.crowdstrike.com/en-us/platform/endpoint-security/falcon-for-macos/"),
                  ("Microsoft Defender for Endpoint", "https://learn.microsoft.com/en-us/defender-endpoint/microsoft-defender-endpoint-mac")]},
    "hostwatch-vs-wazuh-osquery-and-santa": {
        "title": "Hostwatch vs Wazuh, osquery and Santa: a HIDS for one Mac",
        "description": "Hostwatch as an alternative to Wazuh, osquery and Santa on a Mac: host intrusion detection with "
                       "no server to run. What each one does, a table, and when to pick which.",
        "tools": [("Wazuh", "https://wazuh.com/"), ("osquery", "https://github.com/osquery/osquery"),
                  ("Santa", "https://github.com/northpolesec/santa")]},
}
# The guides, by id: pages named after the problem someone searches for, with their title and description.
GUIDES = {
    "how-do-i": {
        "title": "How do I…? Common tasks in Hostwatch, step by step",
        "description": "See what a program did, go back in time, trust an app, hide noise, protect your keys and block "
                       "a website with Hostwatch on a Mac, in a few steps each."},
    "how-to-detect-an-infostealer-on-a-mac": {
        "title": "How to detect an infostealer on a Mac",
        "description": "The signs of an infostealer on macOS, what to check by hand, how Hostwatch watches for one, and "
                       "what to do if you find it."},
    "how-to-see-what-an-npm-package-does-on-your-mac": {
        "title": "How to see what an npm package does on your Mac",
        "description": "Check an npm package's install scripts before you install, let Hostwatch stop known malicious "
                       "packages and contain install scripts, and watch an install run."},
    "how-to-monitor-claude-code-on-a-mac": {
        "title": "How to monitor Claude Code on a Mac",
        "description": "See what Claude Code and other AI coding agents ran on your Mac, session by session, and stop "
                       "the dangerous commands before they run."},
}
# In the menu a guide is named by the task, without "How to … on a Mac": the page's own title keeps the words people
# search for. The page of short answers says that it is one, so it doesn't read as a group holding the others.
MENU_LABELS = {
    "how-do-i": "Quick answers",
    "how-to-detect-an-infostealer-on-a-mac": "Detect an infostealer",
    "how-to-see-what-an-npm-package-does-on-your-mac": "See what an npm package does",
    "how-to-monitor-claude-code-on-a-mac": "Monitor Claude Code",
}

CHAPTER_ICONS = {
    "getting-started": '<circle cx="8" cy="8" r="6.2"/><path d="M6.7 5.6l3.8 2.4-3.8 2.4z"/>',
    "everyday-use": '<rect x="2" y="3" width="12" height="10" rx="2"/><path d="M2 6.2h12M4.4 4.6h.01M6 4.6h.01"/>',
    "features": '<rect x="2.5" y="2.5" width="4.5" height="4.5" rx="1"/><rect x="9" y="2.5" width="4.5" height="4.5" rx="1"/>'
                '<rect x="2.5" y="9" width="4.5" height="4.5" rx="1"/><rect x="9" y="9" width="4.5" height="4.5" rx="1"/>',
    "settings": '<path d="M2.5 5h11M2.5 11h11"/><circle cx="6" cy="5" r="1.7"/><circle cx="10" cy="11" r="1.7"/>',
    "advanced-and-command-line": '<rect x="2" y="3" width="12" height="10" rx="2"/><path d="M5 6.6l2 1.6-2 1.6M8.6 10.4H11"/>',
    "privacy-security-and-limits": '<rect x="3.5" y="7" width="9" height="6.5" rx="1.5"/><path d="M5.5 7V5.2a2.5 2.5 0 0 1 5 0V7"/>',
    "for-developers": '<path d="M6 4.5L2.5 8 6 11.5M10 4.5L13.5 8 10 11.5"/>',
    "glossary": '<path d="M3 2.6h7.4c1 0 1.8.8 1.8 1.8v9H4.8A1.8 1.8 0 0 1 3 11.6z"/><path d="M3 11.6c0-1 .8-1.8 1.8-1.8h7.4M5.8 5.4h3.8"/>',
    "threat-model-and-attack-coverage": '<path d="M8 1.8l5 2v4.1c0 3-2.2 5.2-5 6.3-2.8-1.1-5-3.3-5-6.3V3.8z"/><path d="M6 8l1.5 1.5L10.2 6.6"/>',
    **{sid: '<path d="M4.5 2.5v11M11.5 2.5v11M2.5 5.5h4M9.5 10.5h4"/>' for sid in COMPARE},
    **{sid: '<circle cx="8" cy="8" r="6.2"/><path d="M10.4 5.6 9 9l-3.4 1.4L7 7z"/>' for sid in GUIDES},
}


def chapter_icon(sid):
    shape = CHAPTER_ICONS.get(sid)
    return f'<svg class="gicon" viewBox="0 0 16 16" aria-hidden="true">{shape}</svg>' if shape else ""


def group_icon(sid):
    shape = GROUP_ICONS.get(sid)
    return f'<svg class="gicon" viewBox="0 0 16 16" aria-hidden="true">{shape}</svg>' if shape else ""


def toc_html(toc):
    """Nested contents: chapters (numbered), their sections, and the features under a group."""
    root, stack = [], []
    for level, sid, text in toc:
        if level > 4:
            continue
        node = {"level": level, "id": sid, "text": text, "children": []}
        while stack and stack[-1]["level"] >= level:
            stack.pop()
        (stack[-1]["children"] if stack else root).append(node)
        stack.append(node)
    num = 0

    def render(nodes):
        nonlocal num
        out = "<ol>"
        for n in nodes:
            label = n["text"]
            if n["level"] == 2:
                num += 1
                label = f'<span class="n">{num:02d}</span>{label}'
            out += f'<li><a href="#{n["id"]}">{group_icon(n["id"])}{label}</a>'
            out += render(n["children"]) if n["children"] else ""
            out += "</li>"
        return out + "</ol>"

    return render(root)


# The event-kind icons as the app draws them (SF Symbols play.fill, network, doc.fill in system cyan, green and
# orange, dark appearance). The Markdown keeps its emoji for GitHub; the page shows these instead.
KIND_ICONS = {
    "▶ cyan": ("Process", "#64D2FF",
               '<path d="M5.2 3.1c0-.8.9-1.3 1.6-.9l7.3 4.6c.6.4.6 1.3 0 1.7l-7.3 4.6c-.7.4-1.6-.1-1.6-.9z" fill="currentColor"/>'),
    "🌐 green": ("Connection", "#30D158",
                '<g fill="none" stroke="currentColor" stroke-width="1.3"><circle cx="8" cy="8" r="6.2"/><ellipse cx="8" cy="8" rx="2.7" ry="6.2"/>'
                '<path d="M1.9 6h12.2M1.9 10h12.2"/></g>'),
    "📄 orange": ("File", "#FF9F0A",
                 '<path d="M4.3 1.6h4.9l3.6 3.6v8.4c0 .7-.6 1.3-1.3 1.3H4.3c-.7 0-1.3-.6-1.3-1.3V2.9c0-.7.6-1.3 1.3-1.3z" fill="currentColor"/>'
                 '<path d="M9.2 1.6v2.9c0 .4.3.7.7.7h2.9" fill="none" stroke="#08090a" stroke-width="1"/>'),
}


# A chapter whose heading ids need a prefix so they never take another chapter's anchors. None at the moment.
ID_PREFIX = {}


def heading_icons(html):
    for sid in [*GROUP_ICONS, *("deep-" + k for k in GROUP_ICONS)]:
        html = re.sub(rf'(<h3 id="{sid}"><a class="anchor"[^>]*>#</a>)', lambda m: m.group(1) + group_icon(sid.removeprefix("deep-")), html)
    return html


def kind_icons(html):
    for text, (label, color, shape) in KIND_ICONS.items():
        icon = (f'<span class="kind-icon" style="color:{color}" title="{label}">'
                f'<svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true">{shape}</svg>'
                f'<span class="sr">{label}</span></span>')
        html = html.replace(f"<td>{text}</td>", f"<td>{icon}</td>")
    return html


# The threat model reads as a scorecard: each coverage word is a badge, ranked by strength, technique ids are chips,
# and a bar above the tables counts the techniques by their strongest level.
LEVELS = [("can stop", "Can stop"), ("alerts", "Alerts"), ("partial", "Partial"), ("flags", "Flags"),
          ("recorded", "Recorded"), ("gap", "Gap")]
SCOPE = {"yes": "alerts", "partly": "partial", "no": "gap"}


def level_badge(word):
    key = word.strip().lower()
    label = dict(LEVELS).get(key, word.strip().capitalize())
    return f'<span class="lvl lvl-{key.replace(" ", "-")}">{label}</span>'


def threat_ui(html):
    words = "|".join(k for k, _ in LEVELS)
    cov = re.compile(rf'<td>((?:{words})(?:, (?:{words}))*)</td>', re.I)
    html = cov.sub(lambda m: '<td class="cov">' + "".join(level_badge(w) for w in m.group(1).split(",")) + "</td>", html)
    html = re.sub(r'<td>(Yes|Partly|No)\b[,:]?\s*', lambda m: f'<td class="scope"><span class="lvl lvl-{SCOPE[m.group(1).lower()]}">'
                  f'{m.group(1)}</span> ', html)
    html = re.sub(r'<a href="(https://attack\.mitre\.org/techniques/[^"]+)"([^>]*)>(T\d{4}(?:\.\d{3})?)</a>',
                  r'<a class="tid" href="\1"\2>\3</a>', html)
    for key, label in LEVELS[1:]:
        html = html.replace(f"<li><b>{label}:</b>", f'<li class="lvl-def">{level_badge(key)}')
    html = html.replace('<li><b>Can stop:</b>', f'<li class="lvl-def">{level_badge("can stop")}')
    # Count each technique row once, at its strongest level.
    counts = {k: 0 for k, _ in LEVELS}
    for row in re.findall(r'<tr><td><a class="tid".*?</tr>', html):
        found = re.findall(r'class="lvl lvl-([a-z-]+)"', row)
        for k, _ in LEVELS:
            if k.replace(" ", "-") in found:
                counts[k] += 1
                break
    total = sum(counts.values())
    if total:
        segs = "".join(f'<span class="seg lvl-{k.replace(" ", "-")}" style="flex:{counts[k]}" title="{l}: {counts[k]}"></span>'
                       for k, l in LEVELS if counts[k])
        keys = "".join(f'<li>{level_badge(k)}<b>{counts[k]}</b></li>' for k, l in LEVELS if counts[k])
        bar = (f'<div class="covbar" role="img" aria-label="{total} techniques: ' +
               ", ".join(f"{counts[k]} {l.lower()}" for k, l in LEVELS if counts[k]) +
               f'"><div class="covbar-track">{segs}</div><ul class="covbar-key" aria-hidden="true">{keys}'
               f'<li class="covbar-total">{total} techniques</li></ul></div>')
        html = re.sub(r'(<h4 id="execution-and-getting-in")', bar + r'\1', html, count=1)
    return html


def compare_ui(html):
    """The comparison reads at a glance: the four tools as cards, ticks in the table, and each "Pick … if" pair as
    two cards side by side. The Markdown stays plain lists and a table, so it reads on GitHub and in llms.txt too."""
    def tools(m):
        cards = re.findall(r"<li><b>([^<:]+):</b>\s*(.*?)</li>", m.group(2), re.S)
        return m.group(1) + '<div class="cmp-tools">' + "".join(
            f'<div{" class=ours" if name == "Hostwatch" else ""}><b>{name}</b><span>{text[:1].upper() + text[1:]}</span></div>'
            for name, text in cards) + "</div>"
    html = re.sub(r'(<h3 id="in-one-line(?:-\d+)?">.*?</h3>\s*)<ul>(.*?)</ul>', tools, html, count=1, flags=re.S)
    tick = ('<td class="yes"><svg viewBox="0 0 16 16" aria-hidden="true"><path d="M3.2 8.4l3.2 3.2 6.4-7"/></svg>'
            '<span class="sr">Yes</span></td>')
    html = html.replace('<div class="table">', '<div class="table cmp">').replace("<td>Yes</td>", tick)
    html = html.replace("<td>–</td>", '<td class="no"><span aria-hidden="true">–</span><span class="sr">Not mentioned</span></td>')
    def picks(m):
        cards = re.findall(r"<li><b>(Pick [^<]+)</b>(<ul>.*?</ul>)</li>", m.group(1), re.S)
        return '<div class="picks">' + "".join(
            f'<div{" class=ours" if "Hostwatch" in title else ""}><b>{title}</b>{items}</div>' for title, items in cards) + "</div>"
    return re.sub(r"<ul>((?:<li><b>Pick [^<]+</b><ul>(?:(?!</ul>).)*</ul></li>)+)</ul>", picks, html, flags=re.S)


# Small line icons for the card lists of a guide, by the section they sit under.
GUIDE_ICONS = {
    "the-signs": '<path d="M8 2.2 14.3 13H1.7z"/><path d="M8 6.4v3.2"/><circle cx="8" cy="11.3" r=".6" fill="currentColor" stroke="none"/>',
    "what-to-look-for": '<path d="M1.6 8s2.4-4.4 6.4-4.4S14.4 8 14.4 8s-2.4 4.4-6.4 4.4S1.6 8 1.6 8z"/><circle cx="8" cy="8" r="1.9"/>',
}
RULE_LEVELS = {"Blocked": "can-stop", "You're asked": "alerts"}


def qa_ui(html):
    """The questions at the foot of a page as cards, one per question."""
    def section(m):
        items = re.sub(r'(<h4 id="[^"]+">.*?</h4>(?:\s*<p>.*?</p>)+)', r'<div>\1</div>', m.group(2), flags=re.S)
        return m.group(1) + '<div class="faq">' + items + "</div>"
    return re.sub(r'(<h3 id="questions-and-answers(?:-\d+)?">.*?</h3>)(.*?)(?=<h3 |\Z)', section, html, flags=re.S)


# The docs design system (docs/DOCS-DESIGN.md). A chapter listed here is written to it, and its plain Markdown is
# drawn with the system's components: steps, cards, rows, keys, tables and the way on.
DESIGNED = {"getting-started", "everyday-use", "features", "settings", "advanced-and-command-line",
            "privacy-security-and-limits", "for-developers", "glossary", *GUIDES}
# Chapters whose "####" topics show a heading and one sentence, with the rest under Details.
FOLDED = {"features", "everyday-use", "settings", "privacy-security-and-limits", "how-do-i", "glossary"}


# Words the docs lean on get their meaning on hover, from the glossary chapter. The first use in each section only.
TERM_FORMS = {"story": r"stor(?:y|ies)", "one-off": r"one-offs?"}
# Not in links, code or headings, and not in bold or italics: those are names of things on screen.
TERM_SKIP = {"a", "code", "pre", "kbd", "h1", "h2", "h3", "h4", "h5", "summary", "button", "figcaption", "svg", "th", "b", "i"}


def glossary_terms(chapter):
    """The glossary's "#### Term" rows: (pattern that finds the word, its anchor, its meaning in plain text)."""
    terms = []
    for sid, title, meaning in re.findall(r'<h4 id="([^"]+)">(?:<a class="anchor"[^>]*>#</a>)?(.*?)</h4>\s*<p>(.*?)</p>', chapter["body"], re.S):
        word = html.unescape(re.sub(r"<[^>]+>", "", title)).strip()
        text = html.unescape(re.sub(r"<[^>]+>", "", meaning)).strip()
        form = TERM_FORMS.get(word.lower(), re.escape(word) + ("" if word.endswith("s") else "s?"))
        named = word != word.capitalize()                        # "Needs You", "HUD": a name, matched as written
        terms.append((re.compile(rf"(?<![\w-]){form}(?![\w-])", 0 if named else re.I), sid, text))
    return terms


def link_terms(body, terms, page):
    out, depth, used = [], 0, set()
    for part in re.split(r"(<[^>]+>)", body):
        if part.startswith("<"):
            tag = re.match(r"<(/?)([a-z0-9]+)", part)
            if tag and tag.group(2) == "h3" and not tag.group(1):
                used = set()                                     # a new section: its first use counts again
            if tag and tag.group(2) in TERM_SKIP and not part.endswith("/>"):
                depth += -1 if tag.group(1) else 1
            out.append(part)
            continue
        if depth or not part.strip():
            out.append(part)
            continue
        hits = sorted((m.start(), m.end(), sid, text) for rx, sid, text in terms if sid not in used
                      for m in [rx.search(part)] if m)
        pos = 0
        for start, end, sid, text in hits:
            if start < pos:
                continue                                         # inside the word before it
            used.add(sid)
            out.append(part[pos:start] + f'<a class="term" href="{page}#{sid}" data-def="{html.escape(text, quote=True)}">'
                       + part[start:end] + "</a>")
            pos = end
        out.append(part[pos:])
    return "".join(out)


def lint(md):
    """Sentences over 35 words and paragraphs over 90: what the design system asks a writer to break up."""
    text = re.sub(r"```.*?```", "", md, flags=re.S)
    blocks = [b for b in re.split(r"\n\s*\n|\n(?=\s*(?:[-*]|\d+\.)\s)", text) if b.strip() and not b.lstrip().startswith(("|", "#", "!["))]
    plain = lambda t: re.sub(r"\s+", " ", re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", re.sub(r"[*`>]", "", t))).strip()
    sentences = [s for b in blocks for s in re.split(r"(?<=[.!?])\s+", plain(b)) if len(s.split()) > 35]
    paragraphs = [plain(b) for b in blocks if len(b.split()) > 90]
    return sentences, paragraphs


def top_lists(html):
    """Every list that isn't inside another list: (start, end, "ul" or "ol", [each item's inner HTML])."""
    depth, start, kind, items, item_at = 0, 0, "", [], 0
    for m in re.finditer(r"<(/?)(ul|ol|li)>", html):
        closing, tag = m.group(1), m.group(2)
        if tag == "li":
            if depth == 1 and not closing: item_at = m.end()
            elif depth == 1: items.append(html[item_at:m.start()])
        elif not closing:
            if depth == 0: start, kind, items = m.start(), tag, []
            depth += 1
        else:
            depth -= 1
            if depth == 0: yield start, m.end(), kind, items


def design_ui(html):
    """Draws a chapter written to the design system. What a list becomes follows from how it is written:
    a numbered list is steps (a command after a colon gets its own block to copy), the list that opens a section is
    cards, a list of "Label: text" items is rows, and anything else stays bullets. The Markdown stays plain lists,
    so it reads on GitHub and in llms.txt too."""
    def cap(text):                                           # it starts a line of its own now: a sentence
        return text[:1].upper() + text[1:] if re.match(r"[a-z]+\b", text) else text
    def split(li):                                           # an item's own text, and a list nested in it
        m = re.match(r"^(.*?)(<[uo]l>.*)$", li, re.S)
        return (m.group(1).strip(), m.group(2)) if m else (li, "")

    def step(li):
        text, nested = split(li)
        cmd = re.match(r"^((?:(?!<code>).)+?):\s*<code>([^<]+)</code>(?:\.\s+(.+)|\.?)$", text, re.S)
        if cmd:
            after = f"<p>{cmd.group(3)}</p>" if cmd.group(3) else ""
            return f'<li><p>{cmd.group(1)}</p><pre data-lang="sh"><code>{cmd.group(2)}</code></pre>{after}{nested}</li>'
        named = re.match(r"^<b>([^<]+?)[.:]?</b>\s*(.+)$", text, re.S)
        cmd = named and re.match(r"^<code>([^<]+)</code>(?:\.\s+(.+)|\.?)$", named.group(2), re.S)
        if cmd:                                              # a titled step whose whole text is a command
            after = f"<p>{cmd.group(2)}</p>" if cmd.group(2) else ""
            return f'<li><b>{named.group(1)}</b><pre data-lang="sh"><code>{cmd.group(1)}</code></pre>{after}{nested}</li>'
        if named:
            return f"<li><b>{named.group(1)}</b><p>{named.group(2)}</p>{nested}</li>"
        return f"<li><p>{text}</p>{nested}</li>"

    def card(li, icon):
        named = re.match(r"^<b>(.+?)[.:]?</b>\s*(.*)$", li, re.S)
        rest = f"<span>{cap(named.group(2))}</span>" if named and named.group(2) else ""
        text = f"<b>{named.group(1)}</b>{rest}" if named else f"<span>{li}</span>"
        return f"<div>{icon}<p>{text}</p></div>"
    def cards(items, section):
        shape = GUIDE_ICONS.get(section)
        icon = f'<svg class="gicon" viewBox="0 0 16 16" aria-hidden="true">{shape}</svg>' if shape else ""
        # Three cards: side by side when they are short, one under another when they are sentences. Never two and a gap.
        short = all(len(re.sub(r"<[^>]+>", "", li)) < 110 for li in items)
        shape3 = (" three" if short else " stack") if len(items) == 3 else ""
        return f'<div class="gcards{shape3}">' + "".join(card(li, icon) for li in items) + "</div>"

    def rows(items):
        pairs = [re.match(r"^<b>([^<]+?):</b>\s*(.*)$", li, re.S) for li in items]
        if len(items) < 2 or not all(pairs):
            return None
        status = any(m.group(1) in RULE_LEVELS for m in pairs)   # a list of outcomes: its labels are badges
        def key(name):
            return (f'<span class="lvl lvl-{RULE_LEVELS.get(name, "recorded")}">{name}</span>' if status
                    else f'<b class="k">{name}</b>')
        return f'<div class="grules{"" if status else " terms"}">' + "".join(
            f'<div>{key(m.group(1))}<div>{cap(m.group(2))}</div></div>' for m in pairs) + "</div>"

    out, pos = [], 0
    for start, end, kind, items in top_lists(html):
        opens = re.search(r'<h[34] id="([^"]+)">(?:(?!</h[34]>).)*</h[34]>\s*$', html[max(0, start - 1200):start], re.S)
        if kind == "ol":
            drawn = '<ol class="gsteps">' + "".join(step(li) for li in items) + "</ol>"
        elif opens and len(items) > 1 and not any(split(li)[1] for li in items):
            drawn = cards(items, opens.group(1))
        else:
            drawn = rows(items) or html[start:end]
        out += [html[pos:start], drawn]
        pos = end
    html = "".join(out) + html[pos:]

    def onward(m):                                           # a paragraph that is only links: "More in A, B and C."
        links = re.findall(r"<a [^>]+>.*?</a>", m.group(1))
        words = re.sub(r"<a [^>]+>.*?</a>|\band\b|[,.?]", " ", m.group(1)).split()
        if not links or len(words) > 5 or "<" in " ".join(words):
            return m.group(0)
        return '<p class="onward"><span>More in the docs</span>' + "".join(links) + "</p>"
    html = re.sub(r"<p>((?:(?!</p>).)*)</p>", onward, html, flags=re.S)
    html = html.replace('<div class="table">', '<div class="table dtable">')
    # A path in a table breaks after a slash, never in the middle of a name.
    html = re.sub(r'<div class="table dtable">.*?</div>', lambda t: re.sub(
        r"<code>(.*?)</code>", lambda c: "<code>" + c.group(1).replace("/", "/<wbr>") + "</code>", t.group(0)), html, flags=re.S)
    # Keyboard shortcuts read as keys, wherever the text names one. Not inside code or a tag.
    parts = re.split(r"(<code>.*?</code>|<pre.*?</pre>|<[^>]+>)", html, flags=re.S)
    keys = re.compile(r"\(?([⌃⌥⇧⌘]+(?:Esc|[A-Z0-9\[\],↩]))\)?(?!\w)")
    def key(m):                                              # "(⌘K)" loses its brackets, "(⌘K: …)" keeps them
        whole = m.group(0)
        if whole.startswith("(") != whole.endswith(")"):
            return whole.replace(m.group(1), f"<kbd>{m.group(1)}</kbd>")
        return f"<kbd>{m.group(1)}</kbd>"
    return "".join(part if part.startswith("<") else keys.sub(key, part) for part in parts)


def fold_details(chapter):
    """A folded chapter reads as lists of topics. Each topic is a row with its heading and first sentence, and a click
    anywhere on the row opens the rest. The topics of one section share a frame, so the page scans as a table of
    contents you can read in place."""
    parts = re.split(r'(?=<h[34] id=")', chapter)
    out, run = [parts[0]], []

    def close():
        if run:
            out.append('<div class="topics">' + "".join(run) + "</div>")
            run.clear()
    for part in parts[1:]:
        m = re.match(r'(<h4 id="[^"]+">.*?</h4>)\s*(<p>.*?</p>)?(.*)', part, re.S)
        if not m or m.group(3).lstrip().startswith("</div>"):    # a section heading, or a question card
            close()
            out.append(part)
            continue
        head, lead, rest = m.group(1), m.group(2) or "", m.group(3)
        if rest.strip():                                         # the row is a button: no links inside it
            lead = re.sub(r'<a class="term"[^>]*>(.*?)</a>', r"\1", lead)
        if len(re.sub(r"<[^>]+>", "", lead)) > 300:              # the design system: one or two sentences
            print("warning: a topic opens with a long paragraph:", re.sub(r"<[^>]+>", "", head).lstrip("#"), file=sys.stderr)
        if rest.strip():
            long = len(re.sub(r"<[^>]+>", "", rest)) > 1500      # long enough to scroll: a way back at its foot
            foot = '<p class="topic-close"><button type="button">Close</button></p>' if long else ""
            run.append(f'<details class="topic"><summary>{head}{lead}</summary><div class="topic-body">{rest}{foot}</div></details>')
        else:                                                    # one short paragraph: nothing to open
            run.append(f'<div class="topic">{head}{lead}</div>')
    close()
    return "".join(out)


def list_parts(body):
    """A feature whose details have titled parts ("#####") names them first, each a link to its part, so a long topic
    reads as a short list before the text."""
    def one(m):
        parts = re.findall(r'<h5 id="([^"]+)">(?:<a class="anchor"[^>]*>#</a>)?(.*?)</h5>', m.group(0), re.S)
        if not parts:
            return m.group(0)
        # Parts in the exact rules are named on a row of their own, so the list says what is everyday and what is
        # the fine print.
        cut = m.group(0).find('<details class="rules">')
        rules = set(re.findall(r'<h5 id="([^"]+)">', m.group(0)[cut:])) if cut >= 0 else set()
        def links(ids):
            return "".join(f'<li><a href="#{sid}">{re.sub(r"<[^>]+>", "", title)}</a></li>' for sid, title in parts if sid in ids)
        practice = [sid for sid, _ in parts if sid not in rules]
        html = '<div class="parts">'
        if practice:
            html += f'<p>In this feature</p><ul>{links(practice)}</ul>'
        if rules:
            html += f'<p class="rules-label">Exact rules</p><ul class="rules-parts">{links(rules)}</ul>'
        return html + '</div>' + m.group(0)
    return re.sub(r'<div class="deep">.*?</div><!-- /deep -->', one, body, flags=re.S)


def chapter_section(body, prev, nxt):
    """One chapter page: its section, then the way to the previous and next chapter (page, title)."""
    pager = '<nav class="pager">'
    pager += (f'<a class="prev" href="{prev[0]}"><small>Previous</small>{prev[1]}</a>' if prev else '<span></span>')
    pager += (f'<a class="next" href="{nxt[0]}"><small>Next</small>{nxt[1]}</a>' if nxt else '<span></span>')
    pager += '</nav>'
    cls = "chapter"
    chapter_id = re.match(r'\s*<h2 id="([^"]+)">', body)
    if chapter_id and chapter_id.group(1) in FOLDED:
        body = fold_details(body)
        body = list_parts(body)
        # One switch for the whole page, for reading or searching it top to bottom.
        if '<details class="topic">' in body:
            body = re.sub(r'(?=<h3 id=")', '<p class="foldbar"><button class="foldall" type="button" aria-pressed="false">'
                          'Open all</button></p>', body, count=1)
        cls += " features"
    return f'<section class="{cls}">{body}{pager}</section>'


PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{title}</title>
<meta name="description" content="{description}">
<meta name="robots" content="index, follow, max-image-preview:large">
<link rel="canonical" href="{url}">
<link rel="alternate" type="text/markdown" href="{markdown}" title="This page as Markdown">
<meta name="theme-color" content="#08090a">
<meta name="color-scheme" content="dark light">
<script>try {{ if (localStorage.getItem("hw-docs-theme") === "light") document.documentElement.dataset.theme = "light"; }} catch (e) {{}}</script>
<meta property="og:type" content="website">
<meta property="og:site_name" content="Hostwatch">
<meta property="og:url" content="{url}">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{description}">
<meta property="og:image" content="{site}images/site/og.jpg">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{title}">
<meta name="twitter:description" content="{description}">
<meta name="twitter:image" content="{site}images/site/og.jpg">
<script type="application/ld+json">{jsonld}</script>
<link rel="icon" href="../images/site/mark.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="../images/site/icon.png">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=Instrument+Sans:wght@500;600&family=IBM+Plex+Mono:wght@400;500&display=swap" rel="stylesheet">
<style>
  :root {{
    /* --ink is what lines and tints are drawn with, --paper what the bars are made of: white on black here, the
       other way round in the light theme, so every tint in this sheet follows the theme by itself. */
    --ink: 255 255 255; --paper: 8 9 10;
    --bg: #08090a; --bg-raise: #0b0c0d; --line: rgb(var(--ink) / 0.1); --line-strong: rgb(var(--ink) / 0.17);
    --text: #f7f8f8; --muted: #9da2ab; --dim: #858a93; --body: #d3d6da; --code: #e6e8eb; --nav: #a8adb5;
    /* No colour, as on the landing page. A clickable surface is one step lighter than the page with a clearer edge,
       which turns bright under the pointer. A read-only surface is flat with a quiet edge. Inside an opened topic,
       framed things drop back to the page tone. */
    --surface-base: #111215; --surface-2: #1a1b1f; --surface-line: rgb(var(--ink) / 0.12);
    --surface: linear-gradient(#16171b, #16171b);
    --surface-edge: linear-gradient(rgb(var(--ink) / 0.2), rgb(var(--ink) / 0.2));
    --surface-edge-hot: linear-gradient(rgb(var(--ink) / 0.42), rgb(var(--ink) / 0.42));
    --grain: linear-gradient(transparent, transparent);
    --warn: #ff9f0a; --warn-text: #ffb340; color-scheme: dark;
    --info: 10 132 255; --info-text: 100 175 255;
    --link-icon: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath d='M6.8 9.2a2.6 2.6 0 0 0 3.7 0l2.2-2.2a2.6 2.6 0 0 0-3.7-3.7l-.8.8M9.2 6.8a2.6 2.6 0 0 0-3.7 0L3.3 9a2.6 2.6 0 0 0 3.7 3.7l.8-.8' fill='none' stroke='black' stroke-width='1.4' stroke-linecap='round'/%3E%3C/svg%3E");
    /* Inter for everything you read: open shapes and a tall x-height keep small text sharp. Instrument Sans, the
       site's own face, for headings and the name. */
    --sans: "Inter", -apple-system, BlinkMacSystemFont, "Helvetica Neue", Arial, sans-serif;
    --display: "Instrument Sans", "Inter", -apple-system, BlinkMacSystemFont, "Helvetica Neue", Arial, sans-serif;
    --mono: "IBM Plex Mono", ui-monospace, "SF Mono", Menlo, monospace;
    --r-surface: 14px; --r-control: 10px;
  }}
  :root[data-theme="light"] {{
    --ink: 14 16 20; --paper: 255 255 255;
    --bg: #ffffff; --bg-raise: #f5f6f7; --line: rgb(var(--ink) / 0.11); --line-strong: rgb(var(--ink) / 0.2);
    --text: #0e1014; --muted: #555b66; --dim: #666c77; --body: #2a2e35; --code: #1b1e23; --nav: #464c56;
    --surface-base: #f7f8fa; --surface-2: #eceef2; --surface-line: rgb(var(--ink) / 0.12);
    --surface: linear-gradient(#ffffff, #ffffff);
    --surface-edge: linear-gradient(rgb(var(--ink) / 0.18), rgb(var(--ink) / 0.18));
    --surface-edge-hot: linear-gradient(rgb(var(--ink) / 0.4), rgb(var(--ink) / 0.4));
    --grain: linear-gradient(transparent, transparent);
    --warn: #d9730a; --warn-text: #a85507; color-scheme: light;
    --info: 0 113 227; --info-text: 0 95 200;
  }}
  :root[data-theme="light"] .kind-icon {{ filter: brightness(0.72) saturate(1.3); }}
  * {{ box-sizing: border-box; }}
  html {{ scroll-behavior: smooth; scroll-padding-top: 88px; }}
  h1, h2, h3, .brand {{ font-family: var(--display); }}
  body {{ margin: 0; background: var(--bg); color: var(--text); font: 400 15.5px/1.7 var(--sans); letter-spacing: -0.011em;
         font-feature-settings: "cv05", "cv08", "ss03"; text-rendering: optimizeLegibility;
         -webkit-font-smoothing: antialiased; }}
  a {{ color: var(--text); text-decoration: underline; text-decoration-color: var(--line-strong); text-underline-offset: 3px; }}
  a:hover {{ text-decoration-color: var(--text); }}
  a:focus-visible, input:focus-visible {{ outline: 2px solid var(--text); outline-offset: 3px; border-radius: var(--r-control); }}
  /* The menu scrolls, so it clips whatever sticks out of it. Focus is drawn inside the control there: the search
     field's own edge turns to the text colour, and a menu link's ring sits on its edge. */
  .q:focus-visible {{ outline: 0; border-color: var(--text); box-shadow: inset 0 0 0 1px var(--text); }}
  nav.toc a:focus-visible, nav.toc .fold:focus-visible {{ outline-offset: -2px; }}

  header.top {{ position: sticky; top: 0; z-index: 10; background: rgb(var(--paper) / 0.82); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px);
               border-bottom: 1px solid var(--line); }}
  header.top .in {{ max-width: 1240px; margin: 0 auto; padding: 0 24px; height: 64px; display: flex; align-items: center; gap: 16px; }}
  .brand {{ display: flex; align-items: center; gap: 10px; font-weight: 600; font-size: 17px; letter-spacing: -0.02em; text-decoration: none; }}
  .brand .tile {{ display: grid; place-items: center; width: 34px; height: 34px; border-radius: 9px; background: linear-gradient(180deg, #1d1e20, #0b0c0d); }}
  .brand .tile svg {{ width: 26px; height: 26px; }}
  .brand .soft {{ color: var(--muted); }}
  .crumb {{ font: 500 12px var(--mono); color: var(--dim); }}
  .top .right {{ margin-left: auto; display: flex; gap: 8px; }}
  .btn {{ display: inline-flex; align-items: center; height: 34px; padding: 0 14px; border-radius: var(--r-control); font: 500 14px var(--sans);
          text-decoration: none; border: 1px solid var(--line-strong); color: var(--muted); }}
  .btn:hover {{ color: var(--text); }}
  .themebtn {{ display: grid; place-items: center; width: 34px; height: 34px; padding: 0; border-radius: var(--r-control);
               border: 1px solid var(--line-strong); background: none; color: var(--muted); cursor: pointer; }}
  .themebtn:hover {{ color: var(--text); }}
  .themebtn svg {{ width: 16px; height: 16px; fill: none; stroke: currentColor; stroke-width: 1.3; stroke-linecap: round; stroke-linejoin: round; }}
  .themebtn .moon, :root[data-theme="light"] .themebtn .sun {{ display: none; }}
  :root[data-theme="light"] .themebtn .moon {{ display: block; }}
  .btn.light {{ background: var(--text); color: var(--bg); border-color: var(--text); }}

  .layout {{ max-width: 1240px; margin: 0 auto; padding: 0 24px; display: grid; grid-template-columns: 300px minmax(0, 1fr); gap: 56px; }}
  nav.toc {{ position: sticky; top: 64px; align-self: start; max-height: calc(100vh - 64px); overflow: auto; padding: 28px 8px 40px 0; }}
  .search {{ position: relative; margin-bottom: 18px; }}
  .q {{ width: 100%; height: 40px; padding: 0 36px 0 12px; border-radius: var(--r-control); border: 1px solid var(--line-strong);
       background: var(--bg-raise); color: var(--text); font: 400 14px var(--sans); }}
  .q::placeholder {{ color: var(--dim); }}
  .q::-webkit-search-cancel-button {{ display: none; }}
  .search kbd {{ position: absolute; right: 10px; top: 10px; font: 500 11px/18px var(--mono); color: var(--dim); border: 1px solid var(--line-strong);
                border-radius: 5px; padding: 0 6px; }}
  .results .count {{ font: 500 12px var(--mono); color: var(--dim); padding: 0 8px 8px; }}
  nav.toc .results a {{ display: block; padding: 10px 10px; border-radius: 10px; text-decoration: none; color: var(--muted); }}
  .results a .where {{ display: block; font: 500 11px var(--mono); color: var(--dim); margin-bottom: 2px; }}
  .results a .title {{ display: block; color: var(--text); font-size: 14px; font-weight: 500; }}
  .results a .snip {{ display: block; font-size: 13px; line-height: 1.5; margin-top: 3px; }}
  nav.toc .results a.sel, nav.toc .results a:hover {{ background: rgb(var(--ink) / 0.06); }}
  .results .empty {{ color: var(--muted); font-size: 14px; padding: 8px; }}
  mark {{ background: rgb(var(--ink) / 0.18); color: var(--text); border-radius: 3px; padding: 0 1px; }}
  main mark.hit {{ background: rgb(var(--ink) / 0.22); box-shadow: 0 0 0 2px rgb(var(--ink) / 0.22); }}
  nav.toc ol {{ list-style: none; margin: 0; padding: 0; }}
  nav.toc li.group {{ font: 500 11px var(--mono); letter-spacing: .06em; text-transform: uppercase; color: var(--dim);
                     padding: 20px 8px 6px; }}
  nav.toc li.group:first-child {{ padding-top: 2px; }}
  nav.toc ol ol {{ margin: 2px 0 6px 30px; }}
  nav.toc a {{ display: flex; gap: 10px; padding: 5px 8px; border-radius: 8px; color: var(--muted); text-decoration: none; font-size: 14px; line-height: 1.4; }}
  nav.toc a:hover {{ color: var(--text); background: rgb(var(--ink) / 0.03); }}
  nav.toc a.active {{ color: var(--text); background: rgb(var(--ink) / 0.05); }}
  nav.toc .n {{ font: 500 11px/1.9 var(--mono); color: var(--dim); min-width: 18px; }}

  main {{ padding: 40px 0 120px; min-width: 0; }}
  .hero {{ padding: 24px 0 40px; border-bottom: 1px solid var(--line); margin-bottom: 8px; }}
  .label {{ font: 500 13px var(--mono); color: var(--muted); display: flex; gap: 10px; align-items: center; }}
  .label::after {{ content: ""; flex: 0 0 40px; height: 1px; background: var(--line-strong); }}
  h1 {{ font-weight: 500; font-size: clamp(36px, 5vw, 56px); line-height: 1.04; letter-spacing: -0.035em; margin: 18px 0 14px; }}
  h1 .quiet {{ color: var(--dim); }}
  .hero p {{ color: var(--muted); font-size: 17px; max-width: 640px; margin: 0; }}
  .chapter {{ border-bottom: 1px solid var(--line); padding: 8px 0 32px; }}
  h2, .chapter > h1 {{ font-weight: 500; font-size: 30px; line-height: 1.15; letter-spacing: -0.025em; margin: 40px 0 14px; position: relative; }}
  h3 {{ font-weight: 500; font-size: 20px; letter-spacing: -0.015em; margin: 32px 0 10px; position: relative; }}
  h4 {{ font-weight: 600; font-size: 16px; margin: 24px 0 8px; }}
  /* The link to a heading: a small chain icon in the margin beside its first line, whatever the heading's size. The
     "#" stays in the markup for readers without styles, and is not drawn. */
  .anchor {{ position: absolute; right: 100%; width: 18px; height: 1lh; margin-right: 8px; color: transparent;
             text-decoration: none; opacity: 0; overflow: visible; white-space: nowrap; user-select: none; }}
  .anchor::before {{ content: ""; position: absolute; inset: 0; background: var(--dim);
                     -webkit-mask: var(--link-icon) center / 16px 16px no-repeat; mask: var(--link-icon) center / 16px 16px no-repeat; }}
  .anchor:hover::before {{ background: var(--text); }}
  .anchor:focus-visible {{ opacity: 1; }}
  .chapter > h1:hover .anchor, h2:hover .anchor, h3:hover .anchor {{ opacity: 1; }}
  p, li {{ color: var(--body); max-width: 76ch; }}
  b {{ color: var(--text); font-weight: 600; }}
  i {{ color: var(--text); font-style: normal; }}
  ul, ol {{ padding-left: 22px; }}
  li {{ margin: 6px 0; }}
  li::marker {{ color: var(--dim); }}
  /* Sections stand apart: a rule and air above each, as the Features groups have. */
  .chapter > h3 {{ border-top: 1px solid var(--line); padding-top: 34px; margin-top: 56px; font-size: 22px; }}
  .chapter > h1 + h3, .chapter > h2 + h3 {{ border-top: 0; padding-top: 0; margin-top: 28px; }}
  .chapter > h4 {{ margin-top: 34px; }}
  /* A paragraph that opens with a bold label: the label on its own line, a small heading for what follows. */
  p.lead {{ margin-top: 28px; }}
  /* Info and Warning boxes (GitHub's [!NOTE] and [!WARNING]): a tinted panel with a rule on the left and a
     labelled title, so they stand out from the text without shouting. */
  .callout {{ max-width: 76ch; margin: 22px 0; padding: 14px 18px 14px 46px; border-radius: 12px; position: relative;
              border: 1px solid var(--line); background: rgb(var(--ink) / 0.035); }}
  .callout p {{ margin: 6px 0 0; }}
  .callout p:first-of-type + p {{ margin-top: 0; }}
  .callout .callout-title {{ margin: 0 0 4px; font: 600 12px var(--mono); letter-spacing: .04em; text-transform: uppercase;
                             color: var(--muted); }}
  .callout::before {{ content: "i"; position: absolute; left: 16px; top: 15px; width: 18px; height: 18px; border-radius: 50%;
                      font: 600 12px/18px var(--sans); text-align: center; color: var(--bg); background: var(--muted); }}
  .callout.warning {{ border-color: rgba(255,159,10,0.35); background: rgba(255,159,10,0.07); }}
  .callout.warning .callout-title {{ color: var(--warn-text); }}
  .callout.warning::before {{ content: "!"; background: var(--warn); }}
  p.lead > b:first-child {{ display: block; font-size: 16px; margin-bottom: 6px; letter-spacing: -0.005em; }}
  p {{ line-height: 1.7; }}
  /* Lists stand apart from plain text: a clear round bullet, air between items. */
  main ul {{ list-style: none; padding-left: 0; margin: 16px 0; }}
  main ul > li {{ position: relative; padding-left: 22px; margin: 12px 0; }}
  main ul > li::before {{ content: ""; position: absolute; left: 5px; top: calc(0.85em - 3px); width: 6px; height: 6px;
                          border-radius: 50%; background: var(--muted); }}
  main ul ul {{ margin: 8px 0 4px; }}
  main ul ul > li {{ margin: 6px 0; }}
  main ul ul > li::before {{ background: none; border: 1px solid var(--dim); width: 5px; height: 5px; }}
  main ol {{ padding-left: 26px; margin: 16px 0; }}
  main ol > li {{ margin: 12px 0; padding-left: 4px; }}
  main ol > li::marker {{ font: 500 12px var(--mono); color: var(--muted); }}
  code {{ font: 13px var(--mono); background: rgb(var(--ink) / 0.06); padding: 1px 6px; border-radius: 6px; color: var(--code); }}
  pre {{ background: var(--bg-raise); border: 1px solid var(--line); border-radius: var(--r-control); padding: 16px 18px; overflow: auto; }}
  pre code {{ background: none; padding: 0; font-size: 13px; line-height: 1.6; }}
  .table {{ overflow-x: auto; margin: 16px 0; }}
  table {{ border-collapse: collapse; font-size: 14px; min-width: 60%; }}
  th, td {{ text-align: left; padding: 9px 16px 9px 0; border-bottom: 1px solid var(--line); vertical-align: top; color: var(--body); }}
  th {{ font: 500 12px var(--mono); color: var(--dim); }}
  /* The comparison page: the four tools as cards, a table of ticks with Hostwatch's column lifted, and each
     "Pick … if" pair side by side. One accent only, the text colour, as everywhere on the site. */
  .sr {{ position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }}
  .cmp-tools, .picks {{ display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; margin: 18px 0 8px; }}
  .cmp-tools > div, .picks > div {{ padding: 18px 20px; border: 1px solid var(--line); border-radius: var(--r-surface); }}
  .cmp-tools > .ours, .picks > .ours {{ border-color: var(--line-strong); background: rgb(var(--ink) / 0.03); }}
  .cmp-tools b, .picks b {{ display: block; font-size: 16px; font-weight: 500; color: var(--text); }}
  .cmp-tools span {{ display: block; margin-top: 4px; color: var(--muted); font-size: 14px; line-height: 1.55; }}
  .picks ul {{ margin: 10px 0 0; }}
  .picks ul > li {{ margin: 8px 0; font-size: 14.5px; line-height: 1.5; color: var(--muted); }}
  .picks .ours ul > li {{ color: var(--body); }}
  .table.cmp table {{ width: 100%; table-layout: fixed; }}
  .table.cmp th, .table.cmp td {{ text-align: center; vertical-align: middle; padding: 11px 8px; }}
  .table.cmp th:first-child, .table.cmp td:first-child {{ text-align: left; width: 36%; padding-left: 0; color: var(--text); }}
  .table.cmp th {{ font: 500 14px var(--sans); color: var(--muted); }}
  .table.cmp th:nth-child(2), .table.cmp td:nth-child(2) {{ background: rgb(var(--ink) / 0.04); color: var(--text); }}
  .table.cmp th:nth-child(2) {{ border-radius: 10px 10px 0 0; }}
  .table.cmp td {{ color: var(--muted); }}
  .table.cmp .yes svg {{ width: 16px; height: 16px; fill: none; stroke: var(--text); stroke-width: 1.8; stroke-linecap: round;
                         stroke-linejoin: round; vertical-align: -3px; }}
  .table.cmp .no {{ color: var(--dim); }}
  @media (max-width: 760px) {{
    .cmp-tools, .picks {{ grid-template-columns: 1fr; }}
    /* All four tools on a phone's screen at once: a comparison that scrolls sideways hides what it compares. */
    .table.cmp table {{ min-width: 0; font-size: 12.5px; line-height: 1.35; }}
    .table.cmp th, .table.cmp td {{ padding: 10px 2px; overflow-wrap: normal; }}
    .table.cmp th {{ font-size: 10.5px; letter-spacing: -0.02em; }}
    .table.cmp th:first-child, .table.cmp td:first-child {{ width: 28%; padding-right: 6px; }}
  }}
  /* Guides: steps on a line down the page, commands in their own block, card lists, badge rows, the way on. */
  ol.gsteps {{ list-style: none; counter-reset: gstep; padding: 0; margin: 22px 0 8px; max-width: 76ch; }}
  ol.gsteps > li {{ counter-increment: gstep; position: relative; margin: 0; padding: 2px 0 22px 46px; max-width: none; }}
  ol.gsteps > li::before {{ content: counter(gstep); position: absolute; left: 0; top: 0; width: 28px; height: 28px; border-radius: 50%;
                           border: 1px solid var(--line-strong); background: var(--bg); color: var(--text);
                           font: 500 12px/1 var(--mono); display: grid; place-items: center; padding-top: 1px;
                           font-variant-numeric: tabular-nums; }}
  ol.gsteps > li::after {{ content: ""; position: absolute; left: 14px; top: 34px; bottom: 4px; width: 1px; background: var(--line); }}
  ol.gsteps > li:last-child {{ padding-bottom: 4px; }}
  ol.gsteps > li:last-child::after {{ display: none; }}
  ol.gsteps > li > b {{ display: block; font-size: 16px; font-weight: 500; line-height: 1.5; }}
  ol.gsteps > li > p {{ margin: 0; }}
  ol.gsteps > li > b + p {{ margin-top: 2px; color: var(--muted); }}
  ol.gsteps pre {{ margin: 10px 0 0; padding: 12px 64px 12px 16px; }}
  ol.gsteps > li > b + pre {{ margin-top: 8px; }}
  ol.gsteps pre code {{ white-space: pre-wrap; overflow-wrap: anywhere; }}
  ol.gsteps pre + p {{ margin-top: 10px; color: var(--muted); font-size: 14.5px; }}
  ol.gsteps pre .copy {{ opacity: 1; }}
  .gcards {{ display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; margin: 18px 0 8px; max-width: 76ch; }}
  .gcards > div {{ display: flex; gap: 12px; padding: 16px 18px; border: 1px solid var(--line); border-radius: var(--r-surface); }}
  .gcards.three {{ grid-template-columns: repeat(3, minmax(0, 1fr)); }}
  .gcards.stack {{ grid-template-columns: 1fr; gap: 12px; }}
  .gcards .gicon {{ color: var(--muted); margin-top: 4px; }}
  .gcards p {{ margin: 0; font-size: 14.5px; line-height: 1.55; }}
  .gcards b {{ display: block; font-size: 15.5px; font-weight: 500; margin-bottom: 2px; }}
  .gcards b + span {{ color: var(--muted); }}
  .grules {{ margin: 18px 0 8px; max-width: 76ch; border: 1px solid var(--line); border-radius: var(--r-surface); }}
  .grules > div {{ display: grid; grid-template-columns: 128px minmax(0, 1fr); gap: 8px 14px; align-items: start; padding: 14px 18px; }}
  .grules.terms > div {{ grid-template-columns: 168px minmax(0, 1fr); }}
  .grules > div + div {{ border-top: 1px solid var(--line); }}
  .grules .lvl {{ justify-self: start; margin: 2px 0 0; }}
  .grules .k {{ font-size: 14.5px; font-weight: 500; line-height: 1.6; color: var(--text); }}
  .grules > div > div {{ font-size: 14.5px; line-height: 1.6; color: var(--body); }}
  .grules > div > div > ul {{ margin: 6px 0 0; }}
  .grules > div > div > ul > li {{ margin: 5px 0; }}
  ol.gsteps > li > ul {{ margin: 8px 0 0; }}
  .table.dtable {{ max-width: 76ch; border: 1px solid var(--line); border-radius: var(--r-surface); }}
  .table.dtable table {{ width: 100%; min-width: 0; }}
  .table.dtable th, .table.dtable td {{ padding: 11px 18px; }}
  .table.dtable th {{ background: rgb(var(--ink) / 0.03); color: var(--muted); }}
  .table.dtable th:first-child {{ width: 32%; }}
  .table.dtable td:first-child {{ color: var(--text); white-space: nowrap; }}
  .table.dtable td, .table.dtable td code {{ overflow-wrap: break-word; }}
  .table.dtable tr:last-child td {{ border-bottom: 0; }}
  p.onward {{ display: flex; flex-wrap: wrap; align-items: center; gap: 8px; margin: 26px 0 0; }}
  p.onward span {{ font: 500 12px var(--mono); color: var(--dim); margin-right: 4px; }}
  p.onward a {{ display: inline-flex; align-items: center; gap: 6px; height: 32px; padding: 0 12px; border-radius: var(--r-control);
               border: 1px solid var(--line-strong); color: var(--muted); font-size: 14px; text-decoration: none; }}
  p.onward a::after {{ content: "→"; color: var(--dim); }}
  p.onward a:hover {{ color: var(--text); background: rgb(var(--ink) / 0.03); }}
  main kbd {{ font: 500 12px var(--mono); color: var(--text); background: rgb(var(--ink) / 0.05); border: 1px solid var(--line-strong);
             border-radius: 6px; padding: 1px 6px; white-space: nowrap; }}
  .faq {{ display: grid; gap: 12px; margin: 18px 0 8px; max-width: 76ch; }}
  .faq > div {{ padding: 16px 20px 18px; border: 1px solid var(--line); border-radius: var(--r-surface); }}
  .faq h4 {{ margin: 0 0 6px; font-size: 16px; font-weight: 500; }}
  .faq p {{ margin: 0; color: var(--muted); font-size: 15px; line-height: 1.65; }}
  .faq p + p {{ margin-top: 8px; }}
  @media (max-width: 760px) {{
    .gcards, .gcards.three {{ grid-template-columns: 1fr; }}
    .grules > div, .grules.terms > div {{ grid-template-columns: 1fr; gap: 4px; }}
    .table.dtable {{ margin: 14px 0; padding: 0; }}
    .table.dtable th, .table.dtable td {{ padding: 10px 12px; }}
    .table.dtable td:first-child {{ white-space: normal; }}
    ol.gsteps > li {{ padding-left: 40px; }}
    ol.gsteps pre {{ margin: 10px 0 0; border-radius: var(--r-control); border: 1px solid var(--line); padding: 12px 68px 12px 14px; }}
  }}
  footer {{ border-top: 1px solid var(--line); padding: 32px 24px 48px; color: var(--dim); font-size: 13px; text-align: center; }}
  footer a {{ color: var(--muted); }}
  footer p {{ margin: 0 auto 6px; max-width: none; line-height: 1.9; }}
  footer a {{ white-space: nowrap; }}
  @media (max-width: 760px) {{
    footer .contact .sep {{ display: none; }}
    footer .contact > span {{ display: block; }}
    footer {{ padding-bottom: calc(88px + env(safe-area-inset-bottom)) !important; }}  /* clear of the back-to-top button */
  }}
  /* Features: groups set apart (a line, air, a muted intro), features below them. */
  .gicon {{ width: 16px; height: 16px; flex: none; fill: none; stroke: currentColor; stroke-width: 1.3; stroke-linecap: round;
            stroke-linejoin: round; margin-top: 2px; }}
  .chapter h3 .gicon {{ width: 18px; height: 18px; vertical-align: -3px; margin: 0 10px 0 0; color: var(--muted); }}
  .cards small {{ display: flex !important; align-items: center; justify-content: space-between; }}
  .cards small .gicon {{ width: 20px; height: 20px; color: var(--muted); margin: 0; }}
  .features > h3 .gicon {{ width: 20px; height: 20px; vertical-align: -3px; margin: 0 10px 0 0; color: var(--muted); }}
  nav.toc ol ol ol {{ margin: 2px 0 8px 20px; }}
  nav.toc ol ol ol a {{ font-size: 13px; padding: 6px 10px; }}
  @media (min-width: 901px) {{
    nav.toc a {{ padding: 7px 10px; }}
    nav.toc .contents > ol > li + li {{ margin-top: 4px; }}
    nav.toc .contents > ol > li > ol {{ margin: 4px 0 10px 30px; }}
    nav.toc .contents > ol > li > ol > li + li {{ margin-top: 2px; }}
  }}
  .features > h3 {{ border-top: 1px solid var(--line); padding-top: 32px; margin-top: 48px; font-size: 22px; }}
  .features > h3 + p {{ margin-top: 0; }}
  /* Topics: the rows of a folded chapter. The heading and first sentence are the row, a click anywhere opens it. */
  /* Topics are separate cards with air between them, not one block. */
  .topics {{ margin: 22px 0 8px; max-width: 76ch; display: grid; gap: 10px; }}
  .topics > .topic {{ border-radius: var(--r-surface); overflow: hidden; }}
  .topic > summary {{ border-radius: 13px; }}
  .topic[open] > summary {{ border-radius: 13px 13px 0 0; }}
  .topic-close {{ margin: 18px 0 0; }}
  .topic-close button {{ height: 30px; padding: 0 12px; border-radius: var(--r-control); border: 1px solid var(--line-strong);
                         background: none; color: var(--muted); font: 500 13px var(--sans); cursor: pointer; }}
  .topic-close button:hover {{ color: var(--text); background: rgb(var(--ink) / 0.03); }}
  /* Pictures: the window itself, with the shadow it was captured with, straight on the page. No frame: a window
     already has its own edge. A full-size capture is drawn a little wider than the text so that the window, not
     its shadow, lines up with the column. A small window is shown at its real size, on the text's left edge. */
  figure.shot {{ margin: 24px 0 26px; max-width: 76ch; }}
  figure.shot a {{ display: block; }}
  figure.shot img {{ display: block; width: 100%; height: auto; }}
  @media (min-width: 761px) {{
    figure.shot:not(.small) img {{ width: 108.75%; max-width: none; margin: -3% -4.37% -5.5%; }}
  }}
  figure.shot figcaption {{ margin-top: 10px; font-size: 13.5px; line-height: 1.5; color: var(--muted); }}
  /* A pipeline diagram: the whole column, not the text's width, as its small print needs the room. Two copies, the
     one for the site's theme shown. A click opens it full size. */
  figure.diagram {{ margin: 24px 0 30px; }}
  figure.diagram a {{ display: block; border-radius: var(--r-surface); }}
  figure.diagram img {{ display: block; width: 100%; height: auto; border-radius: var(--r-surface); }}
  figure.diagram a.light, :root[data-theme="light"] figure.diagram a.dark {{ display: none; }}
  :root[data-theme="light"] figure.diagram a.light {{ display: block; }}
  :root[data-theme="light"] figure.diagram img {{ box-shadow: 0 0 0 1px var(--line); }}
  figure.diagram figcaption {{ margin-top: 10px; font-size: 13.5px; line-height: 1.5; color: var(--muted); max-width: 76ch; }}
  /* The diagram viewer: a click opens a diagram in a popup, to zoom and move around in. */
  figure.diagram {{ position: relative; }}
  figure.diagram a {{ cursor: zoom-in; }}
  .vopen {{ position: absolute; top: 12px; right: 12px; display: inline-flex; align-items: center; gap: 6px; height: 30px;
           padding: 0 11px; border-radius: var(--r-control); border: 1px solid var(--line-strong); background: var(--bg);
           color: var(--muted); font: 500 12.5px var(--sans); cursor: pointer; opacity: 0; transition: opacity .15s, color .15s; }}
  figure.diagram:hover .vopen, .vopen:focus-visible {{ opacity: 1; }}
  .vopen:hover {{ color: var(--text); border-color: rgb(var(--ink) / 0.3); }}
  @media (hover: none) {{ .vopen {{ opacity: 1; }} }}
  .vopen svg, .vbtn svg {{ width: 14px; height: 14px; fill: none; stroke: currentColor; stroke-width: 1.4;
                          stroke-linecap: round; stroke-linejoin: round; }}
  /* A popup over the dimmed page, all of it the diagram. The controls float over it and fade while you only look.
     Full screen and a phone give it the whole screen. */
  dialog.viewer {{ position: fixed; inset: 0; margin: auto; width: min(1480px, calc(100vw - 64px));
                  height: calc(100dvh - 64px); max-width: none; max-height: none; padding: 0; overflow: hidden;
                  border: 1px solid var(--line); border-radius: var(--r-surface); background: var(--bg);
                  color: var(--text); box-shadow: 0 24px 80px rgb(0 0 0 / 0.45); }}
  dialog.viewer[open] {{ display: block; animation: vpop .16s ease-out; }}
  dialog.viewer::backdrop {{ background: rgb(0 0 0 / 0.6); backdrop-filter: blur(6px); -webkit-backdrop-filter: blur(6px); }}
  :root[data-theme="light"] dialog.viewer {{ box-shadow: 0 24px 80px rgb(0 0 0 / 0.18); }}
  :root[data-theme="light"] dialog.viewer::backdrop {{ background: rgb(10 12 16 / 0.35); }}
  .vbox {{ position: absolute; inset: 0; background: var(--bg); }}
  @keyframes vpop {{ from {{ opacity: 0; transform: scale(.98); }} }}
  .vstage {{ position: absolute; inset: 0; overflow: hidden; touch-action: none; cursor: grab; outline: none; }}
  .vstage.dragging {{ cursor: grabbing; }}
  .vstage img {{ position: absolute; left: 0; top: 0; max-width: none; user-select: none; -webkit-user-drag: none;
                border-radius: var(--r-surface); }}
  .vctl {{ position: absolute; display: flex; align-items: center; gap: 2px; padding: 3px; border-radius: var(--r-control);
          background: rgb(var(--ink) / 0.06); border: 1px solid var(--line); backdrop-filter: blur(12px);
          -webkit-backdrop-filter: blur(12px); transition: opacity .25s; }}
  .vctl.vmain {{ left: 50%; bottom: 14px; transform: translateX(-50%); }}
  .vctl.vend {{ top: 12px; right: 12px; }}
  dialog.viewer.idle .vctl:not(:focus-within):not(:hover) {{ opacity: 0; }}
  .vbtn {{ display: grid; place-items: center; min-width: 30px; height: 30px; padding: 0 7px; border: 0;
          border-radius: calc(var(--r-control) - 3px); background: transparent; color: var(--muted);
          font: 500 12px var(--mono); cursor: pointer; }}
  .vbtn:hover {{ color: var(--text); background: rgb(var(--ink) / 0.08); }}
  .vbtn:focus-visible, .vopen:focus-visible {{ outline: 2px solid var(--text); outline-offset: 1px; }}
  .vbtn[hidden] {{ display: none; }}
  .vzoom {{ min-width: 52px; }}
  .vcount {{ font: 500 12px var(--mono); color: var(--dim); min-width: 40px; text-align: center; }}
  .vsep {{ width: 1px; height: 16px; background: var(--line); margin: 0 4px; }}
  html.viewing {{ overflow: hidden; }}
  @media (hover: none) {{ dialog.viewer.idle .vctl {{ opacity: 1; }} }}
  @media (prefers-reduced-motion: reduce) {{ dialog.viewer[open] {{ animation: none; }} .vctl {{ transition: none; }} }}
  @media (max-width: 760px) {{
    dialog.viewer {{ width: 100%; height: 100dvh; border: 0; border-radius: 0; }}
    .vzoom, .vsep {{ display: none; }}
  }}
  /* A word the glossary explains: a dotted line under it, its meaning on hover or focus, the glossary on a click. */
  a.term {{ position: relative; color: inherit; text-decoration: underline dotted; text-decoration-color: var(--dim); text-underline-offset: 3px; }}
  a.term:hover, a.term:focus-visible {{ text-decoration-color: var(--text); outline: none; }}
  a.term::after {{ content: attr(data-def); position: absolute; left: 0; bottom: calc(100% + 8px); z-index: 30; width: max-content;
                   max-width: min(320px, 78vw); padding: 10px 12px; border-radius: 10px; background: var(--bg-raise);
                   border: 1px solid var(--line-strong); box-shadow: 0 8px 24px rgb(0 0 0 / 0.28); color: var(--body);
                   font: 400 13px/1.5 var(--sans); letter-spacing: 0; white-space: normal; text-align: left;
                   opacity: 0; visibility: hidden; transition: opacity .12s; pointer-events: none; }}
  a.term:hover::after, a.term:focus-visible::after {{ opacity: 1; visibility: visible; }}
  @media (hover: none) {{ a.term::after {{ display: none; }} }}
  /* On a touch screen there is no hover: a tap shows the meaning in place, a second tap goes to the glossary. */
  .termpop {{ position: absolute; z-index: 40; width: min(320px, calc(100vw - 32px)); box-sizing: border-box; padding: 12px 14px;
             border-radius: 12px; background: var(--bg-raise); border: 1px solid var(--line-strong);
             box-shadow: 0 10px 30px rgb(0 0 0 / 0.32); color: var(--body); font: 400 14px/1.55 var(--sans); }}
  .termpop p {{ margin: 0; max-width: none; }}
  .termpop a {{ display: inline-block; margin-top: 8px; color: var(--text); font-size: 13.5px; }}
  .updated {{ display: block; margin-top: 10px; font: 500 12px var(--mono); color: var(--dim); }}
  @media print {{
    header.top, nav.toc, .onpage, .totop, .foldbar, .pager, .copy, .topic-close, .themebtn, footer {{ display: none !important; }}
    .layout {{ display: block; max-width: none; padding: 0; }}
    main {{ padding: 0; }}
    .topics, .gcards > div, .grules, .table.dtable, pre, .callout, figure.shot {{ break-inside: avoid; }}
  }}

  .topic > summary, div.topic {{ display: block; position: relative; padding: 15px 52px 16px 20px; }}
  .topic > summary {{ cursor: pointer; list-style: none; }}
  .topic > summary::-webkit-details-marker {{ display: none; }}
  .topic > summary::after {{ content: ""; position: absolute; right: 22px; top: 22px; width: 7px; height: 7px;
                            border-right: 1.5px solid var(--muted); border-bottom: 1.5px solid var(--muted);
                            transform: rotate(-45deg); transition: transform .2s; }}
  .topic[open] > summary::after {{ transform: rotate(45deg); }}
  .topic > summary:hover {{ background: rgb(var(--ink) / 0.03); }}
  .topic > summary:focus-visible {{ outline: 2px solid var(--text); outline-offset: -2px; border-radius: var(--r-surface); }}
  .topic[open] {{ background: rgb(var(--ink) / 0.02); }}
  .topic h4 {{ margin: 0; font-size: 16px; font-weight: 500; }}
  .topic h4 + p {{ margin: 3px 0 0; max-width: none; color: var(--muted); font-size: 14.5px; line-height: 1.55; }}
  .topic[open] h4 + p {{ color: var(--body); }}
  /* A closed row never grows into a wall, whatever the chapter says: three lines, the rest on opening. */
  details.topic:not([open]) h4 + p {{ display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 3; overflow: hidden; }}
  .topic .anchor {{ display: none; }}
  .topic-body {{ padding: 2px 20px 20px; }}
  .topic-body > :first-child {{ margin-top: 6px; }}
  .topic-body > :last-child {{ margin-bottom: 0; }}
  .foldbar {{ max-width: 76ch; margin: 18px 0 -30px; display: flex; justify-content: flex-end; }}
  .foldall {{ height: 30px; padding: 0 12px; border-radius: var(--r-control); border: 1px solid var(--line-strong); background: none;
             color: var(--muted); font: 500 13px var(--sans); cursor: pointer; position: relative; z-index: 1; }}
  .foldall:hover {{ color: var(--text); background: rgb(var(--ink) / 0.03); }}
  /* A card whose title is a link is one target: the whole card. */
  .gcards > div:has(b > a) {{ position: relative; transition: border-color .15s, background .15s; }}
  .gcards > div:has(b > a):hover {{ border-color: var(--line-strong); background: rgb(var(--ink) / 0.03); }}
  .gcards b > a {{ text-decoration: none; }}
  .gcards b > a::before {{ content: ""; position: absolute; inset: 0; border-radius: var(--r-surface); }}
  .gcards b > a::after {{ content: " →"; color: var(--dim); }}
  @media (hover: none) {{ .copy {{ opacity: 1; }} }}
  /* Two kinds of surface, so you can tell at a glance what reacts to a click.
     Read only (rows of facts, tables, notes, plain cards, questions): one flat tone and a plain edge, no light.
     Clickable (link cards, docs home cards, topic rows): grain over the lit tone, inside an edge that catches the
     light, and an arrow or chevron. */
  .grules, .table.dtable, .callout:not(.warning), .faq > div, .cmp-tools > div, .picks > div, .covbar,
  .gcards > div:not(:has(b > a)) {{
    background: var(--surface-base); border: 1px solid var(--surface-line); box-shadow: none; }}
  .topics > .topic, .gcards > div:has(b > a), .cards a, .steps a {{
    border: 1px solid transparent; box-shadow: none;
    background: var(--grain) padding-box, var(--surface) padding-box, var(--surface-edge) border-box; }}
  .cmp-tools > .ours, .picks > .ours {{ background: var(--surface-2); border-color: var(--line-strong); }}
  .grules > div + div {{ border-top-color: var(--surface-line); }}
  /* A read-only topic (nothing to open) is a plain card, like any other read-only surface. */
  .topics > div.topic {{ background: var(--surface-base); border-color: var(--surface-line); }}
  .topics > details.topic:hover {{ background: var(--grain) padding-box, var(--surface) padding-box, var(--surface-edge-hot) border-box; }}
  /* Anything you can click: under the pointer its edge lights up, and a soft light of the same colour follows the
     pointer across it. */
  .gcards > div:has(b > a):hover, .cards a:hover, .steps a:hover {{
    background: var(--grain) padding-box, var(--surface) padding-box, var(--surface-edge-hot) border-box; }}
  .gcards > div, .cards a, .steps a, .topic > summary, .wants a {{ position: relative; }}
  .gcards > div:has(b > a)::after, .cards a::after, .steps a::after, .topic > summary::before, .wants a::before {{
    content: ""; position: absolute; inset: 0; border-radius: inherit; pointer-events: none; opacity: 0; transition: opacity .25s;
    background: radial-gradient(240px circle at var(--mx, 50%) var(--my, 0%), rgb(var(--ink) / 0.06), transparent 70%); }}
  .gcards > div:has(b > a):hover::after, .cards a:hover::after, .steps a:hover::after, .topic > summary:hover::before,
  .wants a:hover::before {{ opacity: 1; }}
  .topic > summary:hover {{ background: rgb(var(--ink) / 0.03); }}
  /* An opened topic keeps its frame with a bright edge. What is framed inside it is set in. */
  .topics > details.topic[open] {{ background: var(--grain) padding-box, var(--surface) padding-box, var(--surface-edge-hot) border-box; }}
  .topic[open] > summary {{ background: rgb(var(--ink) / 0.05); }}
  details.topic {{ position: relative; }}
  .topic-body .grules, .topic-body .table.dtable, .topic-body .gcards > div {{
    background: var(--bg); border-color: var(--surface-line); }}
  /* A note is marked the same way: a bar on its left, grey for Info and orange for a Warning. */
  /* Notes are the one place the docs use colour, because the colour means something: blue for Info (no status uses
     blue), orange for a Warning. A tinted panel, an edge of the same colour, the icon and title in it. No side bar. */
  .callout:not(.warning) {{ background: rgb(var(--info) / 0.09); border: 1px solid rgb(var(--info) / 0.3); }}
  .callout:not(.warning) .callout-title {{ color: rgb(var(--info-text)); }}
  .callout:not(.warning)::before {{ background: rgb(var(--info)); color: #fff; }}
  .callout.warning {{ background: rgb(255 159 10 / 0.08); border: 1px solid rgb(255 159 10 / 0.32); }}
  .table.dtable th {{ background: rgb(var(--ink) / 0.05); color: var(--body); }}
  .table.dtable th, .table.dtable td {{ border-bottom-color: var(--surface-line); }}
  .topic h4 + p, .gcards b + span, .faq p {{ color: var(--muted); }}
  @media (max-width: 760px) {{
    .topic > summary, div.topic {{ padding: 14px 44px 15px 16px; }}
    .topic > summary::after {{ right: 18px; }}
    .topic-body {{ padding: 2px 16px 16px; }}
    .topic-body .table {{ margin-left: 0; margin-right: 0; padding: 0; }}
    .topic-body pre {{ margin-left: 0; margin-right: 0; border-radius: var(--r-control); border: 1px solid var(--line); }}
    .foldbar {{ margin: 14px 0 -22px; }}
  }}
  .features > h4 {{ font-size: 17px; font-weight: 500; margin: 30px 0 6px; }}
  .deep {{ margin: 18px 0 0; padding-top: 14px; border-top: 1px solid var(--surface-line); }}
  /* A feature's details in titled parts: their names first, each part set off by a line. */
  .parts {{ margin: 18px 0 0; padding-top: 14px; border-top: 1px solid var(--surface-line); }}
  .parts p {{ margin: 0 0 6px; font: 500 11px var(--mono); letter-spacing: .06em; text-transform: uppercase; color: var(--dim); }}
  .parts ul {{ list-style: none; margin: 0; padding: 0; display: flex; flex-wrap: wrap; gap: 6px; }}
  .parts a {{ display: inline-block; padding: 3px 10px; font-size: 13.5px; color: var(--muted); text-decoration: none;
             border: 1px solid var(--surface-edge); border-radius: var(--r-control); background: var(--surface); }}
  .parts a:hover {{ color: var(--text); border-color: var(--surface-edge-hot); }}
  .deep h5 {{ font-size: 15px; font-weight: 600; margin: 26px 0 8px; padding-top: 18px; border-top: 1px solid var(--surface-line); }}
  .parts p.rules-label {{ margin-top: 12px; }}
  .parts ul.rules-parts a {{ background: none; border: 1px dashed var(--line-strong); color: var(--dim); }}
  .parts ul.rules-parts a:hover {{ color: var(--text); border-color: var(--text); }}
  /* The exact rules: one quiet row at the foot of a feature. Opened, its parts read as the details always did. */
  details.rules {{ margin: 28px 0 0; border: 1px solid var(--surface-line); border-radius: var(--r-control); background: var(--bg); }}
  details.rules > summary {{ display: flex; align-items: baseline; flex-wrap: wrap; gap: 4px 12px; padding: 12px 44px 12px 16px;
                            position: relative; cursor: pointer; list-style: none; border-radius: inherit; }}
  details.rules > summary::-webkit-details-marker {{ display: none; }}
  details.rules > summary::after {{ content: ""; position: absolute; right: 18px; top: 18px; width: 6px; height: 6px;
                                   border-right: 1.5px solid var(--muted); border-bottom: 1.5px solid var(--muted);
                                   transform: rotate(-45deg); transition: transform .2s; }}
  details.rules[open] > summary::after {{ transform: rotate(45deg); }}
  details.rules > summary:hover {{ background: rgb(var(--ink) / 0.03); }}
  details.rules > summary:focus-visible {{ outline: 2px solid var(--text); outline-offset: -2px; }}
  details.rules > summary span {{ font-size: 14.5px; font-weight: 500; color: var(--text); }}
  details.rules > summary small {{ font-size: 13px; color: var(--dim); }}
  details.rules[open] > summary {{ border-bottom: 1px solid var(--surface-line); border-radius: var(--r-control) var(--r-control) 0 0; }}
  .rules-body {{ padding: 0 16px 18px; }}
  .rules-body > h5:first-child {{ border-top: 0; padding-top: 0; }}
  .rules-body > :first-child {{ margin-top: 16px; }}
  nav.toc .contents > ol > li.here > ol {{ display: block; }}
  nav.toc .contents > ol > li.here.folded > ol {{ display: none !important; }}
  nav.toc .contents > ol > li.here {{ position: relative; }}
  nav.toc .fold {{ position: absolute; right: 2px; top: 4px; width: 28px; height: 28px; border: 0; border-radius: 8px; background: none;
                  color: var(--dim); cursor: pointer; display: grid; place-items: center; }}
  nav.toc .fold::before {{ content: "›"; font-size: 15px; transform: rotate(90deg); transition: transform .2s; }}
  nav.toc .folded > .fold::before {{ transform: none; }}
  nav.toc .fold:hover {{ color: var(--text); background: rgb(var(--ink) / 0.05); }}
  nav.toc .contents li li > ol {{ display: none; }}
  nav.toc .contents li li.open > ol {{ display: block; }}
  nav.toc .contents li li:has(> ol) > a::after {{ content: "›"; margin-left: auto; color: var(--dim); transition: transform .2s; }}
  nav.toc .contents li li.open:has(> ol) > a::after {{ transform: rotate(90deg); }}
  nav.toc .contents > ol > li.here > a {{ color: var(--text); }}
  /* The menu stands apart from the page: a line down its right side, a line down every opened list with the
     section being read marked on it, and a current item that reads as chosen. */
  nav.toc a {{ color: var(--nav); }}
  nav.toc a.active {{ color: var(--text); background: rgb(var(--ink) / 0.08); }}
  nav.toc ol ol {{ --gut: 11px; margin-left: 18px; padding-left: var(--gut); border-left: 1px solid var(--line-strong); }}
  nav.toc ol ol ol {{ --gut: 9px; margin: 2px 0 8px 10px; }}
  nav.toc ol ol a {{ position: relative; }}
  nav.toc ol ol a.active::before {{ content: ""; position: absolute; left: calc(-1px - var(--gut)); top: 4px; bottom: 4px; width: 1px;
                                   background: var(--text); }}
  @media (min-width: 901px) {{
    nav.toc {{ height: calc(100vh - 64px); padding-right: 20px; border-right: 1px solid var(--line-strong); }}
    nav.toc .contents > ol > li > ol {{ margin: 4px 0 10px 18px; }}
  }}
  .chapter > h1:first-child, .chapter > h2:first-child {{ font-size: clamp(32px, 4vw, 44px); letter-spacing: -0.03em; margin-top: 8px; }}
  .hero.slim {{ padding: 8px 0 0; border: 0; margin: 0; }}
  .cards {{ display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; margin: 28px 0 8px; }}
  .cards a {{ display: block; padding: 18px 20px; border: 1px solid var(--line); border-radius: var(--r-surface); text-decoration: none; }}
  .cards a:hover {{ border-color: var(--line-strong); background: rgb(var(--ink) / 0.02); }}
  .cards small {{ display: block; font: 500 11px var(--mono); color: var(--dim); }}
  .cards b {{ display: block; font-size: 17px; font-weight: 500; margin: 6px 0 4px; }}
  .cards span {{ display: block; color: var(--muted); font-size: 14px; line-height: 1.55; }}
  @media (max-width: 900px) {{ .cards {{ grid-template-columns: 1fr; }} }}
  /* The docs home: the window beside the headline, then Start here, what it does, and the chapters by shelf. */
  .hero.home {{ display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 0.9fr); gap: 36px; align-items: center; }}
  /* Beside the headline, a drawing of what docs are: a page, and a lens that shows what is underneath it. Inside
     the lens the lines turn into bits that spell "Hostwatch" and drift slowly, still under Reduce Motion. Drawn with
     the page's own colours so it sits in both the dark site and its lines. */
  .hero-preview {{ margin: 0; display: flex; justify-content: center; }}
  .hero-preview svg {{ width: 100%; max-width: 440px; height: auto; overflow: visible; }}
  .docmark .page {{ fill: var(--bg-raise); stroke: var(--line-strong); stroke-width: 1.5; }}
  .docmark .fold {{ fill: none; stroke: var(--line-strong); stroke-width: 1.5; stroke-linejoin: round; }}
  .docmark .title {{ stroke: var(--text); stroke-opacity: .75; stroke-width: 6; stroke-linecap: round; }}
  .docmark .line {{ stroke: var(--text); stroke-opacity: .16; stroke-width: 4; stroke-linecap: round; }}
  .docmark .under {{ fill: var(--bg); }}
  .docmark .bits text {{ font: 500 12.5px var(--mono); fill: var(--text); fill-opacity: .8; letter-spacing: .04em; }}
  .docmark .bits {{ animation: bits-drift 7s linear infinite; }}
  .docmark .ring {{ fill: none; stroke: var(--text); stroke-opacity: .8; stroke-width: 3; }}
  .docmark .inner {{ fill: none; stroke: var(--text); stroke-opacity: .12; stroke-width: 1; }}
  .docmark .glint {{ fill: none; stroke: var(--text); stroke-opacity: .35; stroke-width: 2; stroke-linecap: round; }}
  .docmark .handle {{ stroke: var(--text); stroke-opacity: .8; stroke-width: 12; stroke-linecap: round; }}
  @keyframes bits-drift {{ to {{ transform: translateY(-60px); }} }}
  @media (prefers-reduced-motion: reduce) {{ .docmark .bits {{ animation: none; }} }}
  .shelf {{ font: 500 12px var(--mono); letter-spacing: .06em; text-transform: uppercase; color: var(--muted);
            margin: 44px 0 14px; display: flex; gap: 12px; align-items: center; }}
  .shelf-note {{ margin: -6px 0 16px; font-size: 14px; color: var(--muted); }}
  .shelf-note a {{ color: var(--text); }}
  .shelf-note.more {{ margin: 12px 0 0; }}
  /* I want to…: a task per row, the whole row the link. */
  .wants {{ list-style: none; margin: 0; padding: 0; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }}
  .wants li, .parts li {{ margin: 0; padding-left: 0; }}
  .wants li::before, .parts li::before {{ display: none; }}
  .wants a {{ display: flex; justify-content: space-between; align-items: center; gap: 12px; height: 100%; box-sizing: border-box;
             padding: 12px 16px; border-radius: var(--r-control); text-decoration: none; color: var(--text); font-size: 15px;
             border: 1px solid transparent; background: var(--grain) padding-box, var(--surface) padding-box, var(--surface-edge) border-box; }}
  .wants a:hover {{ background: var(--grain) padding-box, var(--surface) padding-box, var(--surface-edge-hot) border-box; }}
  .wants a::after {{ content: "→"; color: var(--dim); flex: none; }}
  .wants a:focus-visible {{ outline: 2px solid var(--text); outline-offset: 2px; }}
  /* The chapters, compact: the number, the title and one line of what it holds. */
  .cards.compact {{ gap: 8px; margin: 14px 0 8px; }}
  .cards.compact a {{ display: grid; grid-template-columns: 26px minmax(0, 1fr); column-gap: 10px; padding: 12px 16px;
                     border-radius: var(--r-control); }}
  .cards.compact small {{ grid-row: span 2; display: block !important; padding-top: 4px; }}
  .cards.compact small .gicon {{ display: none; }}
  .cards.compact b {{ font-size: 15px; margin: 0 0 2px; }}
  .cards.compact span {{ font-size: 13.5px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }}
  @media (max-width: 760px) {{ .wants {{ grid-template-columns: 1fr; }} }}
  /* Threat model: coverage badges from strongest (filled) to a gap (dashed), the same shades in the bar. */
  .lvl {{ display: inline-block; font: 500 11.5px/18px var(--mono); padding: 1px 9px; border-radius: 999px; white-space: nowrap;
          border: 1px solid var(--line-strong); color: var(--muted); margin: 0 6px 4px 0; }}
  .lvl-can-stop {{ background: var(--text); border-color: var(--text); color: var(--bg); }}
  .lvl-alerts {{ border-color: rgb(var(--ink) / 0.55); color: var(--text); }}
  .lvl-partial {{ background: linear-gradient(90deg, rgb(var(--ink) / 0.14) 50%, transparent 50%); color: var(--body); }}
  .lvl-flags {{ color: var(--body); }}
  .lvl-recorded {{ border-color: var(--line); color: var(--dim); }}
  .lvl-gap {{ border-style: dashed; color: var(--dim); }}
  td.cov {{ white-space: nowrap; padding-top: 8px; }}
  td.scope .lvl {{ margin-bottom: 0; }}
  a.tid {{ font: 500 12.5px var(--mono); white-space: nowrap; color: var(--text); text-decoration: none;
           border-bottom: 1px solid var(--line-strong); }}
  a.tid:hover {{ border-bottom-color: var(--text); }}
  li.lvl-def {{ list-style: none; margin-left: -1.2em; }}
  li.lvl-def .lvl {{ min-width: 88px; text-align: center; margin-right: 10px; }}
  .covbar {{ margin: 26px 0 8px; padding: 18px 20px; border: 1px solid var(--line); border-radius: var(--r-surface); max-width: 76ch; }}
  .covbar-track {{ display: flex; gap: 3px; height: 10px; }}
  .covbar-track .seg {{ border-radius: 3px; border: 0; }}
  .seg.lvl-can-stop {{ background: var(--text); }}
  .seg.lvl-alerts {{ background: rgb(var(--ink) / 0.55); }}
  .seg.lvl-partial {{ background: rgb(var(--ink) / 0.32); }}
  .seg.lvl-flags {{ background: rgb(var(--ink) / 0.20); }}
  .seg.lvl-recorded {{ background: rgb(var(--ink) / 0.11); }}
  .seg.lvl-gap {{ background: transparent; outline: 1px dashed var(--line-strong); outline-offset: -1px; }}
  .covbar-key {{ list-style: none; padding: 0; margin: 14px 0 0; display: flex; flex-wrap: wrap; gap: 6px 18px; }}
  .covbar-key li {{ margin: 0; display: flex; align-items: center; color: var(--text); font-size: 14px; }}
  .covbar-key .lvl {{ margin: 0 8px 0 0; }}
  .covbar-key b {{ font-weight: 500; }}
  .covbar-key .covbar-total {{ margin-left: auto; color: var(--muted); }}
  .shelf::after {{ content: ""; flex: 1; height: 1px; background: var(--line); }}
  .steps {{ list-style: none; counter-reset: step; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr));
            gap: 14px; padding: 0; margin: 0; position: relative; }}
  .steps li {{ margin: 0; padding: 0; counter-increment: step; position: relative; }}
  .steps li + li::before {{ content: ""; position: absolute; left: -14px; top: 38px; width: 14px; height: 1px; background: var(--line-strong); }}
  .steps a {{ display: block; height: 100%; padding: 18px 20px; border: 1px solid var(--line); border-radius: var(--r-surface);
              text-decoration: none; background: rgb(var(--ink) / 0.02); }}
  .steps a:hover {{ border-color: var(--line-strong); background: rgb(var(--ink) / 0.04); }}
  .step-icon {{ display: inline-flex; width: 40px; height: 40px; border-radius: 12px; align-items: center; justify-content: center;
                border: 1px solid var(--line-strong); color: var(--text); margin-bottom: 12px; position: relative; }}
  .step-icon .gicon {{ width: 20px; height: 20px; }}
  .step-icon::after {{ content: counter(step); position: absolute; right: -8px; top: -8px; width: 18px; height: 18px; border-radius: 50%;
                       background: var(--text); color: var(--bg); font: 600 11px/18px var(--mono); text-align: center; }}
  .steps b, .tiles b {{ display: block; font-size: 16px; font-weight: 500; margin-bottom: 4px; color: var(--text); }}
  .steps span:not(.step-icon), .tiles span {{ display: block; color: var(--muted); font-size: 14px; line-height: 1.55; }}
  .tiles {{ display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 14px; }}
  .tiles a {{ display: block; padding: 18px 20px; border: 1px solid var(--line); border-radius: var(--r-surface); text-decoration: none; }}
  .tiles a:hover {{ border-color: var(--line-strong); background: rgb(var(--ink) / 0.02); }}
  .tiles .gicon {{ width: 22px; height: 22px; color: var(--muted); margin-bottom: 10px; display: block; }}
  .intro .cards {{ margin-top: 0; }}
  .about {{ margin-top: 44px; padding-top: 22px; border-top: 1px solid var(--line); }}
  .about p, .about li {{ font-size: 14px; color: var(--muted); }}
  .about h1, .about h2 {{ font: 500 12px var(--mono); letter-spacing: .06em; text-transform: uppercase; color: var(--muted); margin: 0 0 10px; }}
  .about .anchor {{ display: none; }}
  @media (max-width: 900px) {{
    .hero.home {{ grid-template-columns: 1fr; gap: 24px; }}
    .hero-preview svg {{ max-width: 280px; }}
    .steps, .tiles {{ grid-template-columns: 1fr; }}
    .steps li + li::before {{ left: 32px; top: -14px; width: 1px; height: 14px; }}
  }}
  .kind-icon {{ display: inline-flex; align-items: center; vertical-align: -3px; }}
  .sr {{ position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; }}
  .progress {{ position: absolute; left: 0; bottom: -1px; height: 1px; width: 0; background: var(--text); opacity: .7; }}
  .onpage {{ display: none; }}
  .pager {{ display: grid; grid-template-columns: 1fr 1fr; gap: 16px; margin-top: 40px; }}
  .pager a {{ display: block; padding: 14px 16px; border: 1px solid var(--line); border-radius: var(--r-control); text-decoration: none;
             color: var(--text); font-weight: 500; }}
  .pager a:hover {{ border-color: var(--line-strong); background: rgb(var(--ink) / 0.02); }}
  .pager small {{ display: block; font: 500 11px var(--mono); color: var(--dim); margin-bottom: 4px; }}
  .pager .next {{ text-align: right; }}
  pre {{ position: relative; }}
  .copy {{ position: absolute; top: 8px; right: 8px; height: 26px; padding: 0 10px; border-radius: 7px; border: 1px solid var(--line-strong);
          background: var(--bg); color: var(--muted); font: 500 12px var(--sans); cursor: pointer; opacity: 0; transition: opacity .15s; }}
  pre:hover .copy, .copy:focus-visible {{ opacity: 1; }}
  .copy:hover {{ color: var(--text); }}
  .anchor.copied::after {{ content: "Link copied"; position: absolute; left: 0; top: -26px; white-space: nowrap; font: 500 12px var(--sans);
                         color: var(--text); background: var(--bg-raise); border: 1px solid var(--line-strong); border-radius: 7px; padding: 3px 8px; }}
  @media (min-width: 901px) {{
    /* Only the chapter being read is expanded. */
    nav.toc .contents > ol > li > ol {{ display: none; }}
    nav.toc .contents > ol > li.current > ol {{ display: block; }}
    nav.toc .contents > ol > li.current > a {{ color: var(--text); }}
  }}
  @media (min-width: 1280px) {{
    .layout {{ max-width: 1440px; grid-template-columns: 290px minmax(0, 1fr) 210px; gap: 48px; }}
    header.top .in {{ max-width: 1440px; }}
    .onpage {{ display: block; position: sticky; top: 64px; align-self: start; max-height: calc(100vh - 64px); overflow: auto; padding: 40px 0; }}
    .onpage b {{ display: block; font: 500 12px var(--mono); color: var(--dim); margin-bottom: 10px; }}
    .onpage ol {{ list-style: none; margin: 0; padding: 0; border-left: 1px solid var(--line); }}
    .onpage a {{ display: block; padding: 5px 0 5px 14px; margin-left: -1px; border-left: 1px solid transparent; color: var(--muted);
                text-decoration: none; font-size: 13px; line-height: 1.45; }}
    .onpage a.sub {{ padding-left: 26px; font-size: 12.5px; }}
    .onpage a:hover {{ color: var(--text); }}
    .onpage a.active {{ color: var(--text); border-left-color: var(--text); }}
    .onpage-in:has(ol:empty) {{ visibility: hidden; }}
  }}
  /* Anchors land below the sticky header; long paths and commands wrap instead of widening the page. */
  h1[id], h2[id], h3[id], h4[id], h5[id] {{ scroll-margin-top: 84px; }}
  p, li, td {{ overflow-wrap: anywhere; }}
  p code, li code, td code {{ white-space: normal; overflow-wrap: anywhere; }}
  .contents > summary {{ display: none; }}
  .totop {{ display: none; }}
  @media (max-width: 900px) {{
    body {{ font-size: 16px; }}
    header.top .in {{ height: 56px; padding: 0 max(16px, env(safe-area-inset-left)) 0 max(16px, env(safe-area-inset-left)); }}
    .layout {{ grid-template-columns: 1fr; gap: 0; padding: 0 max(16px, env(safe-area-inset-left)); }}
    .crumb, .anchor, .top .btn:not(.light), .search kbd {{ display: none; }}
    /* Search and Contents stay at hand, in one row under the header. The row slides away while you read down the
       page and comes back as soon as you scroll up. Opened, Contents takes the row and the list under it. */
    nav.toc {{ position: sticky; top: 56px; z-index: 5; max-height: calc(100dvh - 56px); overflow: auto; margin: 0 -16px;
               padding: 8px 16px; background: rgb(var(--paper) / 0.92); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px);
               border-bottom: 1px solid var(--line); display: flex; flex-wrap: wrap; gap: 8px;
               transition: transform .22s ease, opacity .22s ease; }}
    nav.toc.tucked {{ transform: translateY(-100%); opacity: 0; pointer-events: none; }}
    .search {{ flex: 1 1 0; min-width: 0; margin: 0; }}
    .results {{ flex: 1 0 100%; }}
    .contents {{ flex: 0 0 auto; }}
    .contents[open] {{ flex: 1 0 100%; }}
    nav.toc:has(.contents[open]) .search {{ display: none; }}
    .q {{ font-size: 16px; height: 40px; padding-right: 12px; }}          /* 16px: iOS doesn't zoom into the field */
    .contents > summary {{ display: flex; align-items: center; justify-content: space-between; gap: 10px; height: 40px; padding: 0 12px;
                           border: 1px solid var(--line-strong); border-radius: var(--r-control); color: var(--muted);
                           font-size: 15px; cursor: pointer; list-style: none; }}
    @media (prefers-reduced-motion: reduce) {{ nav.toc {{ transition: none; }} }}
    .contents > summary::-webkit-details-marker {{ display: none; }}
    .contents > summary::after {{ content: "›"; color: var(--dim); transition: transform .2s; }}
    .contents[open] > summary::after {{ transform: rotate(90deg); }}
    .contents[open] > summary {{ margin-bottom: 8px; }}
    nav.toc a {{ padding: 10px 8px; font-size: 15px; }}                   /* tap targets */
    nav.toc ol ol {{ margin-left: 18px; }}
    main {{ padding: 24px 0 96px; }}
    .hero {{ padding: 12px 0 28px; }}
    h1 {{ font-size: 34px; }}
    .hero p {{ font-size: 16px; }}
    h2, .chapter > h1 {{ font-size: 24px; margin-top: 32px; }}
    h3 {{ font-size: 18px; margin-top: 26px; }}
    h1[id], h2[id], h3[id], h4[id], h5[id] {{ scroll-margin-top: 124px; }}
    pre {{ margin: 14px -16px; border-radius: 0; border-left: 0; border-right: 0; padding: 14px 16px; }}
    pre code {{ font-size: 12px; }}
    .table {{ margin: 14px -16px; padding: 0 16px; -webkit-overflow-scrolling: touch; }}
    table {{ font-size: 13px; min-width: 520px; }}
    th, td {{ padding: 8px 12px 8px 0; }}
    footer {{ padding-bottom: max(48px, calc(24px + env(safe-area-inset-bottom))); }}
    .totop {{ display: grid; place-items: center; position: fixed; right: max(16px, env(safe-area-inset-right));
              bottom: max(16px, env(safe-area-inset-bottom)); width: 44px; height: 44px; border-radius: 22px; z-index: 20;
              background: var(--bg-raise); border: 1px solid var(--line-strong); color: var(--text); text-decoration: none;
              font-size: 18px; backdrop-filter: blur(12px); -webkit-backdrop-filter: blur(12px);
              opacity: 0; pointer-events: none; transition: opacity .2s; }}
    .totop.shown {{ opacity: 1; pointer-events: auto; }}
  }}
  @media (prefers-reduced-motion: reduce) {{ html {{ scroll-behavior: auto; }} }}
</style>
</head>
<body>
<header class="top"><div class="in">
  <a class="brand" href="../"><span class="tile">{mark}</span><span>Host<span class="soft">watch</span></span></a>
  <span class="crumb">/ docs</span>
  <div class="right">
    <button class="themebtn" type="button" aria-label="Switch to the light theme" title="Light or dark">
      <svg class="sun" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="2.9"/><path d="M8 1.6v1.6M8 12.8v1.6M1.6 8h1.6M12.8 8h1.6M3.5 3.5l1.1 1.1M11.4 11.4l1.1 1.1M3.5 12.5l1.1-1.1M11.4 4.6l1.1-1.1"/></svg>
      <svg class="moon" viewBox="0 0 16 16" aria-hidden="true"><path d="M13.2 9.6A5.6 5.6 0 0 1 6.4 2.8a5.6 5.6 0 1 0 6.8 6.8z"/></svg>
    </button>
    <a class="btn" href="{edit_url}" target="_blank" rel="noopener">Edit on GitHub</a>
    <a class="btn light" href="{repo}/releases/latest">Download</a>
  </div>
</div><div class="progress" aria-hidden="true"></div></header>
<div class="layout">
  <nav class="toc" aria-label="Contents">
    <div class="search">
      <input class="q" type="search" placeholder="Search the docs" aria-label="Search the docs" autocomplete="off" spellcheck="false">
      <kbd>/</kbd>
    </div>
    <div class="results" role="listbox" aria-label="Search results" hidden></div>
    <details class="contents" open><summary>Contents</summary>{toc}</details>
  </nav>
  <main>
    {hero}
    {body}
  </main>
  <aside class="onpage" aria-label="On this page"><div class="onpage-in"><b>On this page</b><ol></ol></div></aside>
</div>
<a class="totop" href="#" aria-label="Back to top">↑</a>
<footer><p class="contact"><span>Found a bug or a mistake in the docs? <a href="{repo}/issues/new?labels=bug&amp;body=%2A%2AWhat%20happened%2A%2A%0A%0A%0A%2A%2AWhat%20you%20expected%2A%2A%0A%0A%0A%2A%2ASteps%20to%20reproduce%2A%2A%0A1.%20%0A%0A%2A%2AHostwatch%20and%20macOS%20version%2A%2A%0AHostwatch%3A%20%0AmacOS%3A%20%0A%0A%28Security%20problem%3F%20Please%20email%20it%20instead%20of%20opening%20a%20public%20issue.%29%0A" target="_blank" rel="noopener">Report it on GitHub ↗</a></span><span class="sep" aria-hidden="true"> · </span><span>Questions: <a href="mailto:contact@hostwatch.tech">contact@hostwatch.tech</a></span><span class="sep" aria-hidden="true"> · </span><span>Security reports: <a href="mailto:security@hostwatch.tech">security@hostwatch.tech</a></span></p>
  <p><a href="../">Home</a> · <a href="{repo}" target="_blank" rel="noopener">Source code</a> ·
  <a href="{repo}/blob/main/CHANGELOG.md" target="_blank" rel="noopener">Changelog</a> ·
  <a href="{repo}/blob/main/LICENSE" target="_blank" rel="noopener">Licence</a></p></footer>
<script>
  // Every section of every page (for search), which page each section id is on, and this page.
  const DOCS_INDEX = {index_json};
  const DOCS_IDS = {ids_json};
  const DOCS_PAGE = "{page}";
  // A link to a section on another page (old single-page links like docs/#firewall): go to its page.
  (() => {{
    const id = decodeURIComponent(location.hash.slice(1));
    if (id && !document.getElementById(id) && DOCS_IDS[id] && DOCS_IDS[id] !== DOCS_PAGE)
      location.replace(DOCS_IDS[id] + location.search + "#" + id);
  }})();
  function reveal(id) {{
    const el = id && document.getElementById(id);
    for (let d = el && el.closest("details"); d; d = d.parentElement.closest("details")) d.open = true;
  }}
  addEventListener("hashchange", () => reveal(decodeURIComponent(location.hash.slice(1))));
  if (location.hash) reveal(decodeURIComponent(location.hash.slice(1)));
  const phone = matchMedia("(max-width: 900px)");
  const toc = document.querySelector(".contents");
  if (phone.matches) toc.open = false;
  // Back to top: only once you've scrolled down a screen or so.
  const totop = document.querySelector(".totop");
  addEventListener("scroll", () => totop.classList.toggle("shown", scrollY > 900), {{ passive: true }});
  // On a phone the search row gives the page back while you read down, and returns when you scroll up.
  const tocbar = document.querySelector("nav.toc");
  let lastY = scrollY;
  addEventListener("scroll", () => {{
    const y = scrollY, busy = toc.open || tocbar.contains(document.activeElement);
    if (!phone.matches || busy || y < 160) tocbar.classList.remove("tucked");
    else if (y > lastY + 6) tocbar.classList.add("tucked");
    else if (y < lastY - 6) tocbar.classList.remove("tucked");
    lastY = y;
  }}, {{ passive: true }});
  // The open chapter's sections can be hidden and shown again: a tap anywhere on its row (name or arrow).
  function foldChapter(li) {{
    const folded = li.classList.toggle("folded"), b = li.querySelector(":scope > .fold");
    if (b) {{ b.setAttribute("aria-expanded", String(!folded));
             b.setAttribute("aria-label", folded ? "Show this chapter's sections" : "Hide this chapter's sections"); }}
  }}
  document.querySelectorAll("nav.toc .contents > ol > li.here").forEach(li => {{
    for (const el of li.querySelectorAll(":scope > a, :scope > .fold")) el.addEventListener("click", e => {{
      e.preventDefault(); e.stopPropagation(); foldChapter(li);
    }});
  }});
  document.querySelector("nav.toc").addEventListener("click", e => {{
    if (phone.matches && e.target.closest("a")) toc.open = false;
  }});
  // Search: an index of every section (h2-h4 and the text under it), ranked results with excerpts, keyboard driven.
  const main = document.querySelector("main"), q = document.querySelector(".q");
  const results = document.querySelector(".results"), contents = document.querySelector(".contents");
  const heads = [...main.querySelectorAll("h1[id], h2[id], h3[id], h4[id], h5[id]")];
  const level = h => +h.tagName[1];
  const index = DOCS_INDEX;
  const esc = t => t.replace(/[&<>"]/g, c => ({{"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}})[c]);
  // Case-insensitive highlighting without regular expressions: find each term, wrap it.
  function spans(t, terms) {{
    const low = t.toLowerCase(), out = [];
    for (const w of terms) {{ let k = low.indexOf(w); while (k >= 0) {{ out.push([k, k + w.length]); k = low.indexOf(w, k + w.length); }} }}
    out.sort((a, b) => a[0] - b[0]);
    const merged = [];
    for (const r of out) {{ if (merged.length && r[0] <= merged[merged.length - 1][1]) merged[merged.length - 1][1] = Math.max(merged[merged.length - 1][1], r[1]); else merged.push(r); }}
    return merged;
  }}
  function marked(t, terms, cls) {{
    let html = "", at = 0;
    for (const [a, b] of spans(t, terms)) {{ html += esc(t.slice(at, a)) + "<mark" + (cls ? ' class="' + cls + '"' : "") + ">" + esc(t.slice(a, b)) + "</mark>"; at = b; }}
    return html + esc(t.slice(at));
  }}
  const mark = (t, terms) => marked(t, terms, "");
  let sel = 0, shown = [];

  function search(raw) {{
    const terms = raw.toLowerCase().split(/\s+/).filter(Boolean);
    if (!terms.length) {{ results.hidden = true; contents.hidden = false; return; }}
    shown = index.map(e => {{
      const t = e.title.toLowerCase(), x = e.text.toLowerCase();
      let score = 0;
      for (const w of terms) {{
        const inT = t.includes(w), inX = x.includes(w);
        if (!inT && !inX) return null;
        score += (inT ? 10 : 0) + (t.startsWith(w) ? 5 : 0) + Math.min(x.split(w).length - 1, 8);
      }}
      return {{ e, score }};
    }}).filter(Boolean).sort((a, b) => b.score - a.score).slice(0, 20);
    sel = 0;
    contents.hidden = true; results.hidden = false;
    if (!shown.length) {{ results.innerHTML = '<div class="empty">Nothing matches “' + esc(raw) + '”.</div>'; return; }}
    results.innerHTML = '<div class="count">' + shown.length + (shown.length === 20 ? "+" : "") + " results</div>" + shown.map((r, i) => {{
      const x = r.e.text, lx = x.toLowerCase(), at = Math.max(0, Math.min(...terms.map(w => {{ const k = lx.indexOf(w); return k < 0 ? 1e9 : k; }})));
      const start = at === 1e9 ? 0 : Math.max(0, at - 50), snip = (start ? "…" : "") + x.slice(start, start + 150) + (x.length > start + 150 ? "…" : "");
      return '<a href="' + (r.e.page === DOCS_PAGE ? "" : r.e.page) + '#' + r.e.id + '" data-i="' + i + '" class="' + (i ? "" : "sel") + '" role="option">' +
             (r.e.group ? '<span class="where">' + esc(r.e.group) + '</span>' : "") +
             '<span class="title">' + mark(r.e.title, terms) + '</span><span class="snip">' + mark(snip, terms) + "</span></a>";
    }}).join("");
  }}

  // Jumping to a result highlights the words in that section until the next search.
  function clearHits() {{ main.querySelectorAll("mark.hit").forEach(m => m.replaceWith(document.createTextNode(m.textContent))); main.normalize(); }}
  function highlight(id, terms) {{
    clearHits();
    const h = document.getElementById(id); if (!h || !terms.length) return;
    let n = h.nextElementSibling; const blocks = [h];
    while (n && !(/^H[2-4]$/.test(n.tagName) && level(n) <= level(h))) {{ blocks.push(n); n = n.nextElementSibling; }}
    blocks.forEach(b => {{
      const walk = document.createTreeWalker(b, NodeFilter.SHOW_TEXT), nodes = [];
      while (walk.nextNode()) nodes.push(walk.currentNode);
      nodes.forEach(t => {{
        if (!spans(t.nodeValue, terms).length) return;
        const span = document.createElement("span");
        span.innerHTML = marked(t.nodeValue, terms, "hit");
        t.replaceWith(...span.childNodes);
      }});
    }});
    // A match inside a folded Details: unfold it so you see what you searched for.
    main.querySelectorAll("mark.hit").forEach(m => {{ for (let d = m.closest("details"); d; d = d.parentElement.closest("details")) d.open = true; }});
  }}
  function open(i) {{
    const r = shown[i]; if (!r) return;
    if (r.e.page !== DOCS_PAGE) {{ location.href = r.e.page + "?q=" + encodeURIComponent(q.value) + "#" + r.e.id; return; }}
    reveal(r.e.id);
    const terms = q.value.toLowerCase().split(/\s+/).filter(Boolean);
    location.hash = r.e.id; highlight(r.e.id, terms);
  }}
  // Arrived from a search on another page: highlight the words there.
  (() => {{
    const words = new URLSearchParams(location.search).get("q"), id = decodeURIComponent(location.hash.slice(1));
    if (words && id) {{ reveal(id); highlight(id, words.toLowerCase().split(/\s+/).filter(Boolean)); }}
  }})();
  q.addEventListener("input", () => search(q.value));
  q.addEventListener("keydown", e => {{
    const items = [...results.querySelectorAll("a")];
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {{
      e.preventDefault(); if (!items.length) return;
      sel = (sel + (e.key === "ArrowDown" ? 1 : items.length - 1)) % items.length;
      items.forEach((a, k) => a.classList.toggle("sel", k === sel)); items[sel].scrollIntoView({{ block: "nearest" }});
    }} else if (e.key === "Enter") {{ e.preventDefault(); open(sel); }}
    else if (e.key === "Escape") {{ q.value = ""; search(""); clearHits(); q.blur(); }}
  }});
  results.addEventListener("click", e => {{ const a = e.target.closest("a"); if (!a) return; e.preventDefault(); open(+a.dataset.i); }});
  document.addEventListener("keydown", e => {{
    if ((e.key === "/" && document.activeElement !== q) || (e.key === "k" && (e.metaKey || e.ctrlKey))) {{ e.preventDefault(); q.focus(); q.select(); }}
  }});
  // Highlight the section being read; expand its chapter on the left and list its sections on the right.
  const links = new Map([...document.querySelectorAll('.contents a[href^="#"]')].map(a => [a.getAttribute("href").slice(1), a]));
  const onpage = document.querySelector(".onpage ol");
  let chapterShown = null;
  function showChapter(section) {{
    if (section === chapterShown) return;
    chapterShown = section;
    const h2 = section && section.querySelector("h1[id], h2[id]");
    document.querySelectorAll(".contents li.current").forEach(li => li.classList.remove("current"));
    const top = h2 && links.get(h2.id);
    if (top) top.closest("li").classList.add("current");
    onpage.innerHTML = "";
    if (!section) return;
    section.querySelectorAll("h3[id], h4[id]").forEach(h => {{
      const a = document.createElement("a");
      a.href = "#" + h.id;
      a.textContent = h.textContent.replace(/^#/, "");
      if (h.tagName === "H4") a.className = "sub";
      const li = document.createElement("li"); li.append(a); onpage.append(li);
    }});
  }}
  // The current section is the last heading scrolled past (just below the header): always one, or none at the top.
  let current;                                               // undefined: the first track() always draws
  // A section you picked stays selected while the page glides there (and if it's too near the end to reach the top).
  let picked = null, pickTimer = 0;
  function pick(id) {{
    reveal(id);
    picked = document.getElementById(id);
    landedAt = null;
    clearTimeout(pickTimer);
    pickTimer = setTimeout(release, 1500);                  // in case the browser sends no "scrollend"
    current = null; track();
  }}
  function release() {{
    if (!picked) return;
    const r = picked.getBoundingClientRect();
    const atEnd = innerHeight + scrollY >= document.documentElement.scrollHeight - 4;
    // Still where you asked to be: keep it until you scroll on yourself.
    if (atEnd || (r.top >= 0 && r.top < innerHeight / 2)) {{ landedAt = scrollY; return; }}
    unpick();
  }}
  // Then tracking resumes as soon as you scroll on, by any means (wheel, keys, scrollbar, touch).
  let landedAt = null;
  addEventListener("scroll", () => {{ if (landedAt !== null && Math.abs(scrollY - landedAt) > 40) unpick(); }}, {{ passive: true }});
  function unpick() {{ picked = null; landedAt = null; current = null; track(); }}
  addEventListener("scrollend", () => {{ if (picked) {{ clearTimeout(pickTimer); release(); }} }});
  document.addEventListener("click", e => {{
    const a = e.target.closest('nav.toc a[href^="#"], .onpage a, .pager a');
    if (a && !a.closest(".results")) pick(a.getAttribute("href").slice(1));
  }});
  function track() {{
    let h = picked;
    // Headings inside a folded Details aren't on screen (no box): skip them.
    if (!h) for (const x of heads) {{ if (!x.getClientRects().length) continue; if (x.getBoundingClientRect().top <= 140) h = x; else break; }}
    if (h === current) return;
    current = h;
    links.forEach(a => a.classList.remove("active"));
    let a = h && links.get(h.id);
    for (let i = h ? heads.indexOf(h) - 1 : -1; !a && i >= 0; i--) a = links.get(heads[i].id);   // a feature: its group
    if (a) a.classList.add("active");
    document.querySelectorAll(".contents li.open").forEach(li => li.classList.remove("open"));
    for (let li = a && a.closest("li"); li; li = li.parentElement.closest("li")) li.classList.add("open");
    showChapter(h ? h.closest("section.chapter:not(.intro)") : main.querySelector("section.chapter"));
    onpage.querySelectorAll("a").forEach(x => x.classList.toggle("active", !!h && x.getAttribute("href") === "#" + h.id));
  }}
  let ticking = false;
  addEventListener("scroll", () => {{ if (!ticking) {{ ticking = true; requestAnimationFrame(() => {{ ticking = false; track(); }}); }} }}, {{ passive: true }});
  addEventListener("load", track); track();

  // Reading progress under the header.
  const bar = document.querySelector(".progress");
  const progress = () => {{
    const max = document.documentElement.scrollHeight - innerHeight;
    bar.style.width = (max > 0 ? Math.min(100, scrollY / max * 100) : 0) + "%";
  }};
  addEventListener("scroll", progress, {{ passive: true }}); progress();

  // Light or dark. Dark is the default, as the rest of the site. The choice is kept on this device.
  const themebtn = document.querySelector(".themebtn");
  function themed() {{
    const light = document.documentElement.dataset.theme === "light";
    document.querySelector('meta[name="theme-color"]').content = light ? "#ffffff" : "#08090a";
    themebtn.setAttribute("aria-label", light ? "Switch to the dark theme" : "Switch to the light theme");
  }}
  themebtn.addEventListener("click", () => {{
    const light = document.documentElement.dataset.theme !== "light";
    if (light) document.documentElement.dataset.theme = "light"; else delete document.documentElement.dataset.theme;
    try {{ localStorage.setItem("hw-docs-theme", light ? "light" : "dark"); }} catch (e) {{}}
    themed();
  }});
  themed();
  // The light on a card or a row follows the pointer.
  main.addEventListener("pointermove", e => {{
    const el = e.target.closest(".gcards > div, .cards a, .steps a, .topic > summary, .wants a"); if (!el) return;
    const r = el.getBoundingClientRect();
    el.style.setProperty("--mx", (e.clientX - r.left) + "px");
    el.style.setProperty("--my", (e.clientY - r.top) + "px");
  }}, {{ passive: true }});
  // Close at the foot of a long topic: fold it and bring its heading back into view.
  main.addEventListener("click", e => {{
    const b = e.target.closest(".topic-close button"); if (!b) return;
    const d = b.closest("details.topic");
    d.open = false;
    if (d.getBoundingClientRect().top < 120) d.scrollIntoView({{ block: "center" }});
  }});
  // Diagrams open in a popup: zoom, move around, full screen, and the next one. The link under each still
  // opens the file when this script doesn't run, and a ⌘-click opens it in a new tab as any link.
  const figs = [...main.querySelectorAll("figure.diagram")];
  if (figs.length) {{
    const icon = d => `<svg viewBox="0 0 16 16" aria-hidden="true"><path d="${{d}}"/></svg>`;
    const I = {{ prev: "M10 3.5 5.5 8l4.5 4.5", next: "M6 3.5 10.5 8 6 12.5", out: "M3.5 8h9", in: "M3.5 8h9M8 3.5v9",
                full: "M2.5 6V2.5H6M10 2.5h3.5V6M13.5 10v3.5H10M6 13.5H2.5V10", close: "M4 4l8 8M12 4l-8 8" }};
    const v = document.createElement("dialog");
    v.className = "viewer";
    v.setAttribute("aria-label", "Diagram");
    v.innerHTML = `<div class="vbox"><div class="vstage" tabindex="-1"><img alt="" draggable="false"></div>
      <div class="vctl vmain" title="Drag to move · Pinch or ⌘ scroll to zoom · Double-click to zoom in · ← → the other diagrams">
        <button type="button" class="vbtn" data-act="prev" aria-label="Previous diagram" title="Previous (←)">${{icon(I.prev)}}</button>
        <span class="vcount"></span>
        <button type="button" class="vbtn" data-act="next" aria-label="Next diagram" title="Next (→)">${{icon(I.next)}}</button>
        <span class="vsep"></span>
        <button type="button" class="vbtn" data-act="out" aria-label="Zoom out" title="Zoom out (−)">${{icon(I.out)}}</button>
        <button type="button" class="vbtn vzoom" data-act="fit" aria-label="Fit to the window" title="Fit to the window (0)"></button>
        <button type="button" class="vbtn" data-act="in" aria-label="Zoom in" title="Zoom in (+)">${{icon(I.in)}}</button>
      </div>
      <div class="vctl vend">
        <button type="button" class="vbtn" data-act="full" aria-label="Full screen" title="Full screen (F)">${{icon(I.full)}}</button>
        <button type="button" class="vbtn" data-act="close" aria-label="Close" title="Close (Esc)">${{icon(I.close)}}</button>
      </div></div>`;
    document.body.append(v);
    const stage = v.querySelector(".vstage"), img = stage.querySelector("img"), zoomLabel = v.querySelector(".vzoom");
    let i = 0, s = 1, fit = 1, x = 0, y = 0, W = 1320, H = 800;
    // The picture is drawn at its zoomed size, not scaled up: an SVG stays sharp at every zoom that way.
    function draw() {{
      img.style.width = W * s + "px"; img.style.height = H * s + "px";
      img.style.transform = `translate(${{x}}px, ${{y}}px)`;
      zoomLabel.textContent = Math.round(s * 100) + "%";
    }}
    function clamp() {{
      const r = stage.getBoundingClientRect(), w = W * s, h = H * s;
      x = w <= r.width ? (r.width - w) / 2 : Math.min(0, Math.max(r.width - w, x));
      y = h <= r.height ? (r.height - h) / 2 : Math.min(0, Math.max(r.height - h, y));
    }}
    function fitIn(keep) {{
      const r = stage.getBoundingClientRect(), fitted = Math.abs(s - fit) < 1e-3;
      fit = Math.max(0.05, Math.min((r.width - 64) / W, (r.height - 128) / H));   // clear of the controls
      if (!keep || fitted) s = fit;                          // a resize keeps your zoom, unless the picture was fitted
      clamp(); draw();
    }}
    function zoom(to, cx, cy) {{
      const r = stage.getBoundingClientRect();
      cx ??= r.width / 2; cy ??= r.height / 2;
      const n = Math.min(6, Math.max(fit * 0.75, to));
      x = cx - (cx - x) * n / s; y = cy - (cy - y) * n / s; s = n;
      clamp(); draw();
    }}
    function show(k) {{
      i = (k + figs.length) % figs.length;
      const f = figs[i], light = document.documentElement.dataset.theme === "light";
      const a = f.querySelector(light ? "a.light" : "a.dark"), im = a.querySelector("img");
      W = +im.getAttribute("width"); H = +im.getAttribute("height");
      img.src = a.getAttribute("href"); img.alt = im.alt;
      v.setAttribute("aria-label", f.querySelector("figcaption").textContent);
      v.querySelector(".vcount").textContent = `${{i + 1}} / ${{figs.length}}`;
      fitIn();
    }}
    function open(f) {{
      document.documentElement.classList.add("viewing");
      if (!v.open) v.showModal();
      stage.focus();                                         // the keys work at once, and no button starts out ringed
      show(figs.indexOf(f)); wake();
    }}
    // The controls fade after a moment without a move, and come back with the pointer or a key.
    let idle = 0;
    function wake() {{
      v.classList.remove("idle"); clearTimeout(idle);
      idle = setTimeout(() => v.classList.add("idle"), 1800);
    }}
    for (const t of ["pointermove", "pointerdown", "keydown", "wheel"]) v.addEventListener(t, wake, {{ passive: true }});
    figs.forEach(f => {{
      const b = document.createElement("button");
      b.type = "button"; b.className = "vopen"; b.innerHTML = icon(I.full) + "Full screen";
      b.addEventListener("click", () => open(f));
      f.append(b);
      f.addEventListener("click", e => {{
        if (!e.target.closest("a") || e.metaKey || e.ctrlKey || e.shiftKey || e.button) return;
        e.preventDefault(); open(f);
      }});
    }});
    v.addEventListener("close", () => {{
      document.documentElement.classList.remove("viewing");
      if (document.fullscreenElement) document.exitFullscreen();
    }});
    const full = v.querySelector('[data-act="full"]');
    // A dialog itself may not go full screen (the browser refuses it), so the box inside it does. An iPhone, or a
    // frame that doesn't allow it, has no full screen: the button goes, and the popup is as large as it gets.
    const box = v.querySelector(".vbox");
    if (!document.fullscreenEnabled || !box.requestFullscreen) full.hidden = true;
    // A click on the dimmed page around the popup closes it. Only a press that starts there counts, so a drag
    // that ends outside the popup doesn't.
    let outside = false;
    v.addEventListener("pointerdown", e => {{ outside = e.target === v; }});
    v.addEventListener("click", e => {{
      if (e.target === v && outside && !document.fullscreenElement) {{ v.close(); return; }}
      const b = e.target.closest("button[data-act]"); if (!b) return;
      const a = b.dataset.act;
      if (a === "prev") show(i - 1); else if (a === "next") show(i + 1);
      else if (a === "in") zoom(s * 1.5); else if (a === "out") zoom(s / 1.5);
      else if (a === "fit") fitIn(); else if (a === "close") v.close();
      else if (a === "full") document.fullscreenElement ? document.exitFullscreen() : box.requestFullscreen().catch(() => {{}});
    }});
    addEventListener("fullscreenchange", () => {{ if (v.open) requestAnimationFrame(() => fitIn(true)); }});
    addEventListener("resize", () => {{ if (v.open) fitIn(true); }});
    // A trackpad pinch arrives as a scroll with Control held. A plain scroll moves the picture.
    stage.addEventListener("wheel", e => {{
      e.preventDefault();
      const r = stage.getBoundingClientRect();
      if (e.ctrlKey || e.metaKey) zoom(s * Math.exp(-e.deltaY * 0.01), e.clientX - r.left, e.clientY - r.top);
      else {{ x -= e.deltaX; y -= e.deltaY; clamp(); draw(); }}
    }}, {{ passive: false }});
    stage.addEventListener("dblclick", e => {{
      const r = stage.getBoundingClientRect();
      if (s > fit * 1.05) fitIn(); else zoom(s * 2.5, e.clientX - r.left, e.clientY - r.top);
    }});
    // Drag with one pointer to move, pinch with two fingers to zoom.
    const pts = new Map(); let pinch = 0;
    stage.addEventListener("pointerdown", e => {{
      stage.setPointerCapture(e.pointerId); pts.set(e.pointerId, [e.clientX, e.clientY]); stage.classList.add("dragging");
    }});
    stage.addEventListener("pointermove", e => {{
      if (!pts.has(e.pointerId)) return;
      const [px, py] = pts.get(e.pointerId);
      pts.set(e.pointerId, [e.clientX, e.clientY]);
      if (pts.size === 2) {{
        const [[ax, ay], [bx, by]] = [...pts.values()], d = Math.hypot(ax - bx, ay - by), r = stage.getBoundingClientRect();
        if (pinch) zoom(s * d / pinch, (ax + bx) / 2 - r.left, (ay + by) / 2 - r.top);
        pinch = d;
      }} else if (pts.size === 1) {{ x += e.clientX - px; y += e.clientY - py; clamp(); draw(); }}
    }});
    const up = e => {{ pts.delete(e.pointerId); pinch = 0; if (!pts.size) stage.classList.remove("dragging"); }};
    stage.addEventListener("pointerup", up); stage.addEventListener("pointercancel", up);
    v.addEventListener("keydown", e => {{
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key === "+" || e.key === "=") zoom(s * 1.5);
      else if (e.key === "-") zoom(s / 1.5);
      else if (e.key === "0") fitIn();
      else if (e.key === "ArrowLeft") show(i - 1);
      else if (e.key === "ArrowRight") show(i + 1);
      else if (e.key === "f" || e.key === "F") {{ if (!full.hidden) full.click(); }}
      else if (e.key === "/") {{ }}                            // the search behind stays put while a diagram is open
      else return;
      e.preventDefault(); e.stopPropagation();
    }});
  }}
  // A glossary word on a touch screen: the first tap shows its meaning under it, with the way to the glossary. A tap
  // anywhere else, or scrolling, closes it.
  if (matchMedia("(hover: none)").matches) {{
    let pop = null, owner = null;
    const shut = () => {{ if (pop) pop.remove(); pop = owner = null; }};
    document.addEventListener("click", e => {{
      const t = e.target.closest("a.term");
      if (!t) {{ if (pop && !pop.contains(e.target)) shut(); return; }}
      if (t === owner) return;                               // a second tap follows the link
      e.preventDefault(); shut();
      pop = document.createElement("div"); pop.className = "termpop"; pop.setAttribute("role", "note");
      const p = document.createElement("p"); p.textContent = t.dataset.def;
      const a = document.createElement("a"); a.href = t.href; a.textContent = "In the glossary →";
      pop.append(p, a); document.body.append(pop); owner = t;
      const r = t.getBoundingClientRect(), w = pop.offsetWidth;
      pop.style.left = Math.max(16, Math.min(innerWidth - w - 16, r.left)) + scrollX + "px";
      pop.style.top = r.bottom + scrollY + 8 + "px";
    }});
    addEventListener("scroll", shut, {{ passive: true }});
  }}

  // Printing shows everything: folded topics open first.
  addEventListener("beforeprint", () => document.querySelectorAll("details.topic, details.rules").forEach(d => d.open = true));
  // Open all, close all: every topic of a folded chapter at once.
  const foldall = document.querySelector(".foldall");
  if (foldall) foldall.addEventListener("click", () => {{
    const on = foldall.getAttribute("aria-pressed") !== "true";
    document.querySelectorAll("details.topic, details.rules").forEach(d => d.open = on);
    foldall.setAttribute("aria-pressed", on);
    foldall.textContent = on ? "Close all" : "Open all";
  }});
  // Copy buttons on code, and the # next to a heading copies its link.
  main.querySelectorAll("pre").forEach(pre => {{
    const b = document.createElement("button");
    b.className = "copy"; b.type = "button"; b.textContent = "Copy";
    b.addEventListener("click", async () => {{
      try {{ await navigator.clipboard.writeText(pre.querySelector("code")?.innerText ?? pre.innerText); b.textContent = "Copied"; }}
      catch {{ b.textContent = "Select and ⌘C"; }}
      setTimeout(() => b.textContent = "Copy", 1500);
    }});
    pre.append(b);
  }});
  main.addEventListener("click", async e => {{
    const a = e.target.closest("a.anchor"); if (!a) return;
    e.preventDefault();
    history.replaceState(null, "", a.getAttribute("href"));
    a.closest("h1, h2, h3, h4, h5").scrollIntoView({{ behavior: "smooth" }});
    try {{ await navigator.clipboard.writeText(location.href); a.classList.add("copied"); setTimeout(() => a.classList.remove("copied"), 1400); }} catch {{}}
  }});
</script>
</body>
</html>
"""


def search_entries(html_body, page, chapter):
    """Every h3/h4 of a page with the plain text under it (to the next heading) and its group, for search."""
    out = []
    marks = list(re.finditer(r'<h([2345]) id="([^"]+)">(?:<a class="anchor"[^>]*>#</a>)?(.*?)</h\1>', html_body))
    group3 = group4 = chapter
    for k, m in enumerate(marks):
        level, sid, title = int(m.group(1)), m.group(2), re.sub(r"<[^>]+>", "", m.group(3))
        end = marks[k + 1].start() if k + 1 < len(marks) else len(html_body)
        text = html.unescape(re.sub(r"<[^>]+>", " ", html_body[m.end():end]))
        text = re.sub(r"\s+", " ", text.replace("Details", " ", 1) if "<details" in html_body[m.end():end] else text).strip()
        title = html.unescape(title).strip()
        if level == 3:
            group = chapter
            group3 = title
        elif level == 4:
            group = group3
            group4 = title
        elif level == 5:                                    # a part of a feature's details: found under its feature
            group = group4
        else:
            continue
        out.append({"id": sid, "title": title, "group": group, "text": text, "page": page})
    return out


def menu(chapters, here):
    """Chapters (numbered); the one on this page expanded with its sections (and a group's features)."""
    out = ["<ol>"]
    labelled = set()
    for n, ch in enumerate(chapters, 1):
        current = ch["page"] == here
        # A small label where each group begins: the product's own chapters, then the comparisons, then the guides.
        label = "Compare" if ch["id"] in COMPARE else "Guides" if ch["id"] in GUIDES else "Documentation"
        if label not in labelled:
            labelled.add(label)
            out.append(f'<li class="group" aria-hidden="true">{label}</li>')
        href = f'#{ch["id"]}' if current else ch["page"]
        cls = ' class="here"' if current else ""
        fold = ('<button class="fold" type="button" aria-expanded="true" aria-label="Hide this chapter\'s sections"></button>'
                if current else "")
        out.append(f'<li{cls}><a href="{href}"><span class="n">{n:02d}</span>{MENU_LABELS.get(ch["id"], ch["title"])}</a>{fold}')
        if current:
            inner = toc_html([t for t in ch["toc"] if t[0] > 2])
            out.append(inner)
        out.append("</li>")
    out.append("</ol>")
    return "".join(out)


def last_changed(path):
    """The day a file last changed: today when it has uncommitted edits, else its last commit."""
    import subprocess, datetime
    rel = str(path.relative_to(ROOT))
    dirty = subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain", "--", rel], capture_output=True, text=True).stdout.strip()
    day = "" if dirty else subprocess.run(["git", "-C", str(ROOT), "log", "-1", "--format=%cs", "--", rel],
                                          capture_output=True, text=True).stdout.strip()
    return day or datetime.date.today().isoformat()


AUTHOR = {"@type": "Person", "name": "everythings-gonna-be-alright", "url": "https://github.com/everythings-gonna-be-alright"}
APP = {"@type": "SoftwareApplication", "name": "Hostwatch", "applicationCategory": "SecurityApplication",
       "operatingSystem": "macOS 26 or later", "url": SITE}


def crumbs(*items):
    return {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": n, "name": name, "item": url} for n, (name, url) in enumerate(items, 1)]}


def ld(*nodes):
    return json.dumps({"@context": "https://schema.org", "@graph": list(nodes)}, ensure_ascii=False).replace("</", "<\\/")


def plain(html_text):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", html_text))).strip()


def faq(md):
    """'### Question' followed by its answer: (question, answer as Markdown) pairs."""
    return [(q.strip(), a.strip()) for q, a in re.findall(r"^### (.+?)\n(.*?)(?=^### |\Z)", md, re.S | re.M)]


def page_faq(md):
    """A chapter's own "### Questions and answers": each "#### Question" with its answer, as (question, Markdown)."""
    m = re.search(r"^### Questions and answers\n(.*?)(?=^### |\Z)", md, re.S | re.M)
    return [(q.strip(), a.strip()) for q, a in re.findall(r"^#### (.+?)\n(.*?)(?=^#### |\Z)", m.group(1), re.S | re.M)] if m else []


def write_sitemap(pages):
    rows = "".join(f'  <url><loc>{u}</loc><lastmod>{d}</lastmod><priority>{p}</priority></url>\n' for u, d, p in pages)
    (ROOT / "docs" / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n'
                                              '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + rows + "</urlset>\n")


def write_llms(chapters, blurbs, intro_md, faq_pairs):
    """llms.txt: what Hostwatch is and where everything is, for AI assistants (llmstxt.org).
    llms-full.txt: the whole reference as one Markdown file."""
    md_url = lambda f: f"{SITE}reference/{f}"
    strip_links = lambda t: re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r"\1", t)
    lines = ["# Hostwatch", "",
             "> Hostwatch is a host intrusion detection system (HIDS) for macOS. It watches processes, files and network "
             "connections through Apple's Endpoint Security, learns what is normal on your Mac, flags what isn't and joins "
             "related events into stories, so an attack chain reads as one alert. Free for everyone, at home and at work. "
             "Everything stays on your Mac.", "",
             "- Website: " + SITE,
             "- Download: https://github.com/everythings-gonna-be-alright/Hostwatch/releases/latest",
             "- Source code: " + REPO,
             "- Requirements: macOS 26 or later, Apple silicon and Intel. Signed and notarized by Apple.",
             "- Licence: PolyForm Shield 1.0.0. Free to use, change, fork and share, personally or in a company. "
             "Only a competing server or cloud product needs a licence.",
             "- Contact: contact@hostwatch.tech (security reports: security@hostwatch.tech)", "",
             "## Docs", ""]
    lines += [f"- [{ch['title']}]({SITE}docs/{ch['page']}): {blurbs.get(ch['title'], '')} "
              f"(Markdown: {md_url(ch['file'])})" for ch in chapters]
    lines += ["", "## Questions and answers", ""]
    lines += [f"- **{q}** {strip_links(' '.join(a.split()))}" for q, a in faq_pairs]
    lines += ["", "## Optional", "",
              f"- [Full reference as one file]({SITE}llms-full.txt)",
              f"- [Changelog]({REPO}/blob/main/CHANGELOG.md)",
              f"- [Architecture]({SITE}ARCHITECTURE.md)", ""]
    (ROOT / "docs" / "llms.txt").write_text("\n".join(lines))
    full = [f"# Hostwatch reference\n\nSource: {SITE}docs/ · Markdown: {SITE}reference.md\n", intro_md.split("\n", 1)[1].strip(), ""]
    for ch in chapters:
        full += [f"<!-- {SITE}docs/{ch['page']} -->", (CHAPTERS / ch["file"]).read_text().strip(), ""]
    (ROOT / "docs" / "llms-full.txt").write_text("\n\n".join(full) + "\n")


def main():
    files = sorted(CHAPTERS.glob("[0-9][0-9]-*.md"))
    PAGES.clear()
    for f in files:
        PAGES[f.name] = re.sub(r"^\d\d-", "", f.stem) + ".html"
    mark = (ROOT / "docs" / "images" / "site" / "mark.svg").read_text()
    inner = mark[mark.index("<g transform"):mark.rindex("</g>") + 4] if "<g transform" in mark else ""
    mark_svg = f'<svg viewBox="0 0 24 24" fill="none" aria-hidden="true">{inner}</svg>'

    seen, chapters = {}, []
    for f in files:
        body, toc = convert(f.read_text(), seen, ID_PREFIX.get(f.name, ""))
        body = heading_icons(kind_icons(body))
        title = next(t for lvl, _, t in toc if lvl == 2)
        sid = next(i for lvl, i, _ in toc if lvl == 2)
        if sid == "threat-model-and-attack-coverage":
            body = threat_ui(body)
        if sid in COMPARE:
            body = compare_ui(body)
        if sid not in GUIDES and sid not in COMPARE:              # the product's chapters: every section has an icon
            for _, hid, htitle in toc:
                if _ == 3 and hid.removeprefix("deep-") not in GROUP_ICONS:
                    print(f"warning: no icon for the section \"{htitle}\" ({hid}) in GROUP_ICONS", file=sys.stderr)
        if sid in DESIGNED:
            body = design_ui(body)
        if sid in COMPARE or sid in DESIGNED:
            body = qa_ui(body)
        chapters.append({"file": f.name, "page": PAGES[f.name], "title": title, "id": sid, "toc": toc, "body": body})
    # The menu's order: the product's chapters, the comparisons, then the guides in the order GUIDES lists them.
    place = {sid: k for k, sid in enumerate(GUIDES)}
    chapters.sort(key=lambda ch: (1 if ch["id"] in COMPARE else 2 if ch["id"] in GUIDES else 0, place.get(ch["id"], 0)))
    glossary = next((ch for ch in chapters if ch["id"] == "glossary"), None)
    if glossary:
        terms = glossary_terms(glossary)
        for ch in chapters:
            if ch["id"] in DESIGNED and ch is not glossary:
                ch["body"] = link_terms(ch["body"], terms, glossary["page"])
    walls = 0                                            # chapters with a sentence or paragraph too long to read
    for ch in chapters:
        if ch["id"] in COMPARE:
            continue
        long_sentences, long_paragraphs = lint((CHAPTERS / ch["file"]).read_text())
        walls += bool(long_sentences or long_paragraphs)
        if "--lint" in sys.argv:
            for kind, found in (("sentence", long_sentences), ("paragraph", long_paragraphs)):
                for text in found:
                    print(f'{ch["file"]}: long {kind} ({len(text.split())} words): {text[:110]}…', file=sys.stderr)
        elif long_sentences or long_paragraphs:
            print(f'warning: {ch["file"]}: {len(long_sentences)} sentences over 35 words, {len(long_paragraphs)} paragraphs over 90 '
                  "(list them with --lint)", file=sys.stderr)
    index = [e for ch in chapters for e in search_entries(ch["body"], ch["page"], ch["title"])]
    ids = {i: ch["page"] for ch in chapters for _, i, _ in ch["toc"]}
    common = dict(site=SITE, repo=REPO, mark=mark_svg, index_json=json.dumps(index, ensure_ascii=False).replace("</", "<\\/"),
                  ids_json=json.dumps(ids))
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # The overview: the front page's intro, and a card per chapter.
    front = SRC.read_text()
    intro_md, _, listing = front.partition("## Chapters")
    listing, _, faq_md = listing.partition("## Questions and answers")
    faq_pairs = faq(faq_md)
    faq_html = ""
    if faq_pairs:
        faq_html, _ = convert("## Questions and answers\n\n" + faq_md.strip() + "\n", seen)
    intro_html, _ = convert(intro_md)
    blurbs = dict(re.findall(r"\*\*\[([^\]]+)\]\([^)]+\)\*\*: (.+)", listing))
    sentence = lambda t: (t[:1].upper() + t[1:]) if t else t      # "what you need…" → "What you need…"
    def card(n, ch):
        return (f'<a href="{ch["page"]}"><small>{chapter_icon(ch["id"])}{n:02d}</small><b>{ch["title"]}</b>'
                f'<span>{html.escape(sentence(blurbs.get(ch["title"], "")))}</span></a>')
    numbered = list(enumerate(chapters, 1))
    # Chapters in three shelves: using it, going deeper, building it.
    shelves = [("Using Hostwatch", [c for c in numbered if c[0] <= 4]),
               ("Going deeper", [c for c in numbered if c[1]["id"] in ("advanced-and-command-line", "privacy-security-and-limits",
                                                                      "threat-model-and-attack-coverage", "glossary")]),
               ("Building it", [c for c in numbered if c[1]["id"] == "for-developers"]),
               ("Compare", [c for c in numbered if c[1]["id"] in COMPARE]),
               ("Guides", [c for c in numbered if c[1]["id"] in GUIDES])]
    # The sidebar already lists every chapter, so here they are compact rows: one line each, to scan, not to read.
    cards = "".join(f'<h2 class="shelf">{name}</h2><div class="cards compact">' + "".join(card(n, ch) for n, ch in group) + "</div>"
                    for name, group in shelves if group)
    # I want to…: the tasks people come for, straight to their steps in How do I.
    howto = next((ch for ch in chapters if ch["id"] == "how-do-i"), None)
    wants = ""
    if howto:
        titles = dict((slug(t), t) for t in re.findall(r"^#### (.+)$", (CHAPTERS / howto["file"]).read_text(), re.M))
        picks = [t for t in WANTS if t in titles]
        wants = ('<h2 class="shelf">I want to…</h2><ul class="wants">' + "".join(
            f'<li><a href="{howto["page"]}#{t}">{html.escape(titles[t])}</a></li>' for t in picks) + "</ul>"
            f'<p class="shelf-note more">Everything else, in a few steps each: <a href="{howto["page"]}">How do I…</a></p>')
    first = chapters[0]["page"]
    features = next((ch for ch in chapters if ch["id"] == "features"), None)
    fpage = features["page"] if features else first
    # Start here: the three things a newcomer does, joined by a line.
    steps = [("download", "Install", "Download, move it to Applications, allow Full Disk Access.", f"{first}#install"),
             ("learn", "The learning day", "For its first day, Hostwatch learns what's normal on your Mac.",
              f"{first}#the-first-day"),
             ("shield", "Turn on protection", "Watch shows what it would stop. Ask and Strict stop it.",
              f"{fpage}#launch-and-file-protection-protection")]
    step_icons = {"download": '<path d="M8 2.5v7.5M4.8 7l3.2 3.2L11.2 7M3 13.5h10"/>',
                  "learn": '<path d="M2.5 3.5h4a1.5 1.5 0 0 1 1.5 1.5v8a1.2 1.2 0 0 0-1.2-1.2H2.5zM13.5 3.5h-4A1.5 1.5 0 0 0 8 5v8a1.2 1.2 0 0 1 1.2-1.2h4.3z"/>',
                  "shield": '<path d="M8 1.8l5 2v4.1c0 3-2.2 5.2-5 6.3-2.8-1.1-5-3.3-5-6.3V3.8z"/>'}
    start = ('<h2 class="shelf">Start here</h2>'
             f'<p class="shelf-note">Your first day with Hostwatch. All of it is in <a href="{first}">Getting started</a>.</p>'
             '<ol class="steps">' + "".join(
        f'<li><a href="{href}"><span class="step-icon"><svg class="gicon" viewBox="0 0 16 16" aria-hidden="true">{step_icons[k]}</svg></span>'
        f'<b>{t}</b><span>{d}</span></a></li>' for k, t, d, href in steps) + "</ol>")
    # What it does: the six feature groups, their icons and first sentence, each into Features.
    groups = []
    flines = (CHAPTERS / features["file"]).read_text().split("\n") if features else []
    for k, line in enumerate(flines):
        if line.startswith("### "):
            para = []
            for nxt in flines[k + 1:]:
                if not nxt.strip():
                    if para: break
                    continue
                if nxt.startswith("#"): break
                para.append(nxt.strip())
            groups.append((line[4:].strip(), " ".join(para)))
    tiles = "".join(f'<a href="{fpage}#{slug(t)}">{group_icon(slug(t))}<b>{html.escape(t)}</b>'
                    f'<span>{html.escape(" ".join(d.split()))}</span></a>' for t, d in groups[:6])
    does = f'<h2 class="shelf">What Hostwatch does</h2><div class="tiles">{tiles}</div>' if tiles else ""
    # The docs mark: a page of lines, and a lens over it where the lines become bits ("Hostwatch" in ASCII, three
    # bytes a row). The bits repeat every three rows, so drifting up by three rows (60) loops without a jump.
    bytes_ = ["01001000 01101111 01110011", "01110100 01110111 01100001", "01110100 01100011 01101000"]
    bits = "".join(f'<text x="226" y="{160 + 20 * i}">{bytes_[i % 3]}</text>' for i in range(11))
    lines = "".join(f'<line class="line" x1="140" y1="{y}" x2="{140 + w}" y2="{y}"/>'
                    for y, w in [(118, 160), (140, 140), (162, 168), (184, 120), (214, 160), (236, 150), (258, 96),
                                 (288, 164), (310, 130)])
    docmark = ('<svg class="docmark" viewBox="0 0 480 400" role="img" aria-label="A page of the docs under a magnifying lens">'
               '<path class="page" d="M124 40H300l30 30V326a14 14 0 0 1-14 14H124a14 14 0 0 1-14-14V54a14 14 0 0 1 14-14z"/>'
               '<path class="fold" d="M300 40v22a8 8 0 0 0 8 8h22"/>'
               '<line class="title" x1="140" y1="86" x2="246" y2="86"/>' + lines +
               '<clipPath id="lens"><circle cx="300" cy="234" r="66"/></clipPath>'
               '<g clip-path="url(#lens)"><rect class="under" x="230" y="164" width="140" height="140"/>'
               f'<g class="bits">{bits}</g></g>'
               '<circle class="inner" cx="300" cy="234" r="58"/><circle class="ring" cx="300" cy="234" r="68"/>'
               '<path class="glint" d="M262 214a42 42 0 0 1 24-24"/>'
               '<line class="handle" x1="352" y1="286" x2="398" y2="332"/></svg>')
    hero = ('<div class="hero home"><div class="hero-text"><div class="label"><span>Docs</span></div>'
            '<h1>How Hostwatch works. <span class="quiet">Every feature, setting and rule.</span></h1>'
            "<p>Built from the same reference that lives in the repository, so it's always current. New here? Start with "
            f'<a href="{chapters[0]["page"]}">{chapters[0]["title"]}</a>, then read on in order.</p></div>'
            f'<figure class="hero-preview">{docmark}</figure></div>')
    docs_url = f"{SITE}docs/"
    docs_desc = ("How Hostwatch works: every feature, setting and rule of the intrusion detection app for macOS, "
                 "from installing to stories, the firewall, AI and Time Travel.")
    faq_node = {"@type": "FAQPage", "mainEntity": [
        {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": plain(convert(a)[0])}} for q, a in faq_pairs]}
    nodes = [{"@type": "CollectionPage", "name": "Hostwatch docs", "url": docs_url, "description": docs_desc,
              "inLanguage": "en", "about": APP, "dateModified": last_changed(SRC),
              "hasPart": [{"@type": "TechArticle", "headline": ch["title"], "url": docs_url + ch["page"]} for ch in chapters]},
             crumbs(("Hostwatch", SITE), ("Docs", docs_url))]
    if faq_pairs:
        nodes.append(faq_node)
    faq_block = f'<section class="chapter faq">{faq_html}</section>' if faq_html else ""
    (OUT_DIR / "index.html").write_text(PAGE.format(
        **common, title="Hostwatch docs: every feature, setting and rule", edit_url=f"{REPO}/blob/main/docs/reference.md",
        page="index.html", toc=menu(chapters, None), hero=hero, url=docs_url, description=html.escape(docs_desc),
        markdown=f"{SITE}reference.md", jsonld=ld(*nodes),
        body=f'<section class="chapter intro">{start}{wants}{does}{cards}<div class="about">{intro_html}</div></section>{faq_block}'))
    sitemap = [(SITE, last_changed(ROOT / "docs" / "index.html"), "1.0"), (docs_url, last_changed(SRC), "0.9")]

    # One page per chapter.
    for n, ch in enumerate(chapters):
        prev = (chapters[n - 1]["page"], chapters[n - 1]["title"]) if n > 0 else ("index.html", "Docs overview")
        nxt = (chapters[n + 1]["page"], chapters[n + 1]["title"]) if n + 1 < len(chapters) else None
        url, changed = docs_url + ch["page"], last_changed(CHAPTERS / ch["file"])
        import datetime
        day = datetime.date.fromisoformat(changed)
        updated = f'{day.day} {day.strftime("%B %Y")}'
        hero = (f'<div class="hero slim"><div class="label"><span>Docs · Chapter {n + 1:02d}</span></div>'
                f'<time class="updated" datetime="{changed}">Updated {updated}</time></div>')
        blurb = sentence(blurbs.get(ch["title"], "")).rstrip(".")
        desc = f"{ch['title']} in the Hostwatch docs: {blurb[:1].lower() + blurb[1:]}. Intrusion detection for macOS."
        title = f'{ch["title"]} · Hostwatch docs'
        compared = COMPARE.get(ch["id"])
        named = compared or GUIDES.get(ch["id"])
        if named:         # the words people type, not the docs' pattern ("… · Hostwatch docs") that would hide them
            title, desc = named["title"], named["description"]
        nodes = [{"@type": "TechArticle", "headline": ch["title"], "name": title, "description": desc, "url": url,
                  "inLanguage": "en", "dateModified": changed, "author": AUTHOR, "about": APP,
                  "isPartOf": {"@type": "CollectionPage", "name": "Hostwatch docs", "url": docs_url}},
                 crumbs(("Hostwatch", SITE), ("Docs", docs_url), (ch["title"], url))]
        if compared:      # the tools it is compared with, by name, for search engines
            nodes[0]["mentions"] = [{"@type": "SoftwareApplication", "name": n, "url": u, "operatingSystem": "macOS"}
                                    for n, u in compared["tools"]]
        asked = page_faq((CHAPTERS / ch["file"]).read_text())
        if asked:         # the page's own questions and answers, as data search engines can show
            nodes.append({"@type": "FAQPage", "mainEntity": [
                {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": plain(convert(a)[0])}}
                for q, a in asked]})
        (OUT_DIR / ch["page"]).write_text(PAGE.format(
            **common, title=title, edit_url=f'{REPO}/blob/main/docs/reference/{ch["file"]}',
            page=ch["page"], toc=menu(chapters, ch["page"]), hero=hero, url=url, description=html.escape(desc),
            markdown=f'{SITE}reference/{ch["file"]}', jsonld=ld(*nodes),
            body=re.sub(r"<h2( id=\"[^\"]+\">.*?)</h2>", r"<h1\1</h1>", chapter_section(ch["body"], prev, nxt), count=1, flags=re.S)))
        sitemap.append((url, changed, "0.8"))
    # The blog's pages, written by hand.
    for post in sorted((ROOT / "docs" / "blog").glob("*.html")):
        sitemap.append((SITE + "blog/" + ("" if post.name == "index.html" else post.name), last_changed(post), "0.7"))
    write_sitemap(sitemap)
    write_llms(chapters, blurbs, intro_md, faq_pairs)
    print(f"wrote docs/docs/index.html and {len(chapters)} chapter pages ({len(index)} sections in search)")
    # A wall of text fails the docs check (docs/DOCS-DESIGN.md): the pages are written, the run says no.
    if walls:
        print("error: split the sentences over 35 words and paragraphs over 90 (--lint lists them)", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
