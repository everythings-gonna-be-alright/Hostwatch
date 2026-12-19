#!/usr/bin/env python3
"""Draws docs/pipeline/*.svg: how an event travels from the kernel to a decision.

Diagrams as code: change the words here when the pipeline changes, run `python3 scripts/draw-pipeline.py`, commit
what it writes. Light and dark come from the viewer's setting (prefers-color-scheme inside each SVG). One example
runs through every page: a setup script downloads a program to /tmp and starts it, and the program calls home.
"""
from __future__ import annotations

import html
import pathlib

OUT = pathlib.Path(__file__).resolve().parent.parent / "docs" / "pipeline"

# The site's type: Inter to read, Instrument Sans for titles, IBM Plex Mono for labels, numbers and code. A viewer
# without them gets the system faces, which have the same proportions.
SANS = "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', 'Noto Sans', Helvetica, Arial, sans-serif"
DISPLAY = "'Instrument Sans', Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif"
MONO = "'IBM Plex Mono', ui-monospace, SFMono-Regular, 'SF Mono', Menlo, Consolas, monospace"

# The site's tokens (docs/index.html, the docs stylesheet): no colour, the text colour is the one accent, lines are
# the ink at a low strength. Light first, as GitHub shows a README, then the site's own dark.
THEME = {
    "light": dict(page="#ffffff", surface="#ffffff", band="#f7f8fa", foot="#fafbfc", ink="#0e1014", body="#2a2e35",
                  muted="#555b66", dim="#7a808a", line="#e4e5e7", strong="#cfd1d4", code_bg="#f1f2f4", lane="#fbfbfc",
                  soft=".16"),
    "dark": dict(page="#08090a", surface="#111215", band="#16171b", foot="#0d0e10", ink="#f7f8f8", body="#d3d6da",
                 muted="#9da2ab", dim="#858a93", line="#222326", strong="#34363a", code_bg="#1a1b1f", lane="#0b0c0d",
                 soft=".22"),
}
# Icons are the one colourful thing: each phase has its own hue, so a card says which phase it belongs to at a glance.
# Light, then dark (lighter, to read on the site's graphite).
ICON_COLOURS = {
    "capture": ("#2f6fed", "#6ea2ff"), "intake": ("#0e93ad", "#4fd1e6"), "pattern": ("#7a5af5", "#a996ff"),
    "signal": ("#d4870a", "#f5b443"), "story": ("#e0484e", "#ff7a7f"), "act": ("#1f9d6b", "#4cd59a"),
    "plain": ("#6b7280", "#9da2ab"),
}
# Status has meaning, so it keeps a small dot of colour (the app's status colours): nothing else on a page does.
STATUS = {"New": "#8a8f98", "Safe": "#30a46c", "Suspicious": "#e5890a", "Blocked": "#e5484d"}
WIDTH = 1320
HEADER = 150        # the header: the phase as the site labels a section, title, subtitle, and the map of the six phases
SHIFT = 46          # the page's content moves down by this to clear it

PHASE_ICONS = {"capture": "chip", "intake": "tray", "pattern": "fingerprint", "signal": "radar", "story": "timeline",
               "act": "shield"}
STEPS = [("capture", "Capture"), ("intake", "Intake"), ("pattern", "Pattern"),
         ("signal", "Signals"), ("story", "Story"), ("act", "Act")]

# Glyphs on a 24-unit grid, drawn as lines in the phase colour with nothing behind them. Our own shapes.
ICONS = {
    "chip": '<rect x="6" y="6" width="12" height="12" rx="2.5" class="soft"/><path d="M9 2.5v3.5M15 2.5v3.5M9 18v3.5M15 18v3.5'
            'M2.5 9H6M2.5 15H6M18 9h3.5M18 15h3.5"/>',
    "tray": '<path d="M3 13.5L6 5h12l3 8.5V18a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" class="soft"/><path d="M3 13.5h5l1.5 2.5h5l1.5-2.5h5"/>',
    "fingerprint": '<path d="M12 11.5c0 3.5-.7 6.3-2.4 8.8"/><path d="M8.5 19.5c1.2-2 1.7-4.6 1.7-7.5a1.8 1.8 0 0 1 3.6 0'
                   'c0 3.2-.5 6-1.6 8.5"/><path d="M5.6 16.5c.6-1.3.8-2.8.8-4.5a5.6 5.6 0 0 1 11.2 0c0 2.2-.2 4.2-.7 6"/>'
                   '<path d="M4 9a8.6 8.6 0 0 1 16 0"/>',
    "radar": '<circle cx="12" cy="12" r="2.4" class="soft"/><path d="M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4'
             'M4.9 19.1a10 10 0 0 1 0-14.2M19.1 4.9a10 10 0 0 1 0 14.2"/>',
    "timeline": '<path d="M4 18l5-6 4 3 7-9"/><circle cx="4" cy="18" r="1.8" class="soft"/><circle cx="9" cy="12" r="1.8" class="soft"/>'
                '<circle cx="13" cy="15" r="1.8" class="soft"/><circle cx="20" cy="6" r="1.8" class="soft"/>',
    "shield": '<path d="M12 2.8l7.5 3v5.4c0 4.7-3.2 8.5-7.5 10-4.3-1.5-7.5-5.3-7.5-10V5.8z" class="soft"/><path d="M8.6 12l2.4 2.4 4.6-4.6"/>',
    "eye": '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z" class="soft"/><circle cx="12" cy="12" r="3"/>',
    "wave": '<path d="M2.5 12h3.5l2.2-6 3.8 12 3-9 2 3h4.5"/>',
    "bars": '<rect x="4" y="12" width="3.4" height="8" rx="1" class="soft"/><rect x="10.3" y="5" width="3.4" height="15" rx="1" class="soft"/>'
            '<rect x="16.6" y="9" width="3.4" height="11" rx="1" class="soft"/>',
    "list": '<path d="M9.5 6.5H20M9.5 12H20M9.5 17.5H20"/><circle cx="5" cy="6.5" r="1.4" class="soft"/><circle cx="5" cy="12" r="1.4" class="soft"/>'
            '<circle cx="5" cy="17.5" r="1.4" class="soft"/>',
    "braces": '<path d="M8.5 4C6.5 4 6 5 6 6.8v2.4C6 10.6 5 12 3.5 12 5 12 6 13.4 6 14.8v2.4C6 19 6.5 20 8.5 20M15.5 4c2 0 2.5 1 2.5 2.8v2.4'
              'c0 1.4 1 2.8 2.5 2.8-1.5 0-2.5 1.4-2.5 2.8v2.4c0 1.8-.5 2.8-2.5 2.8"/>',
    "funnel": '<path d="M3.5 4.5h17L14 12.5v6l-4 2v-8z" class="soft"/>',
    "mask": '<rect x="2.5" y="7" width="19" height="10" rx="3" class="soft"/><path d="M7 10.3v3.4M5.5 11.1l3 1.8M8.5 11.1l-3 1.8'
            'M12 10.3v3.4M10.5 11.1l3 1.8M13.5 11.1l-3 1.8M17 10.3v3.4M15.5 11.1l3 1.8M18.5 11.1l-3 1.8"/>',
    "doc": '<path d="M6 3h8l4.5 4.5V21H6z" class="soft"/><path d="M14 3v4.5h4.5M9 12.5h6.5M9 16.5h6.5"/>',
    "plug": '<path d="M9 2.5V7M15 2.5V7"/><path d="M6 7h12v3.5a6 6 0 0 1-12 0z" class="soft"/><path d="M12 16.5v5"/>',
    "monitor": '<rect x="2.5" y="4" width="19" height="12.5" rx="2" class="soft"/><path d="M8 20.5h8M12 16.5v4"/>',
    "clock": '<circle cx="12" cy="12" r="9" class="soft"/><path d="M12 7v5.2l3.6 2.2"/>',
    "dots": '<circle cx="5.5" cy="12" r="1.9" class="soft"/><circle cx="12" cy="12" r="1.9" class="soft"/><circle cx="18.5" cy="12" r="1.9" class="soft"/>',
    "play": '<path d="M7.5 4.8v14.4a1 1 0 0 0 1.5.9l11-7.2a1 1 0 0 0 0-1.8L9 3.9a1 1 0 0 0-1.5.9z" class="soft"/>',
    "globe": '<circle cx="12" cy="12" r="9" class="soft"/><path d="M3 12h18M12 3c2.5 2.5 3.8 5.5 3.8 9S14.5 18.5 12 21c-2.5-2.5-3.8-5.5-3.8-9S9.5 5.5 12 3z"/>',
    "file": '<path d="M3.5 6.5a2 2 0 0 1 2-2h4l2 2.5h7a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z" class="soft"/>',
    "ruler": '<rect x="2.6" y="8.6" width="18.8" height="6.8" rx="1.5" transform="rotate(-45 12 12)" class="soft"/>'
             '<path d="M8.5 13.1l1.6 1.6M11.3 10.3l1.6 1.6M14.1 7.5l1.6 1.6"/>',
    "gauge": '<path d="M3.5 17a8.5 8.5 0 1 1 17 0" class="soft"/><path d="M12 17l4.2-5.2"/><circle cx="12" cy="17" r="1.5"/>',
    "repeat": '<path d="M17 2.5l3 3-3 3"/><path d="M4 11.5V9a3.5 3.5 0 0 1 3.5-3.5H20M7 21.5l-3-3 3-3"/><path d="M20 12.5V15a3.5 3.5 0 0 1-3.5 3.5H4"/>',
    "spark": '<path d="M12 2.5l2.2 6.3L20.5 11l-6.3 2.2L12 19.5l-2.2-6.3L3.5 11l6.3-2.2z" class="soft"/>',
    "person": '<circle cx="12" cy="8" r="4" class="soft"/><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7"/>',
    "rules": '<rect x="4.5" y="3" width="15" height="18" rx="2" class="soft"/><path d="M8.5 8h7M8.5 12h7M8.5 16h4"/>',
    "ai": '<path d="M10 3l1.7 5.1L17 10l-5.3 1.9L10 17l-1.7-5.1L3 10l5.3-1.9z" class="soft"/><path d="M18 14.5l.9 2.4 2.4.9-2.4.9L18 21l-.9-2.4'
          '-2.4-.9 2.4-.9z"/>',
    "seal": '<circle cx="12" cy="9.5" r="6.5" class="soft"/><path d="M8.3 15l-1.3 6.5 5-2.5 5 2.5-1.3-6.5"/><path d="M9.3 9.6l1.9 1.9 3.5-3.5"/>',
    "gear": '<circle cx="12" cy="12" r="3.2"/><path d="M12 2.5v2.8M12 18.7v2.8M2.5 12h2.8M18.7 12h2.8M5.3 5.3l2 2M16.7 16.7l2 2M5.3 18.7l2-2'
            'M16.7 7.3l2-2"/><circle cx="12" cy="12" r="6.3" class="soft"/>',
    "alert": '<path d="M10.3 4.3a2 2 0 0 1 3.4 0l7.7 13.4A2 2 0 0 1 19.7 20.7H4.3a2 2 0 0 1-1.7-3z" class="soft"/><path d="M12 9.5v4.5"/>'
             '<circle cx="12" cy="17" r=".7"/>',
    "link": '<path d="M10 14a4.2 4.2 0 0 0 6 0l3-3a4.2 4.2 0 0 0-6-6l-1 1"/><path d="M14 10a4.2 4.2 0 0 0-6 0l-3 3a4.2 4.2 0 0 0 6 6l1-1"/>',
    "flame": '<path d="M12 21.5c-3.9 0-6.7-2.7-6.7-6.3 0-3.6 2.8-5.6 3.9-9 .5 2 1.5 3.1 2.8 3.7.4-3.3 2-5.5 3.6-6.9.3 3.7 3.1 6.4 3.1 11'
             ' 0 4.6-2.9 7.5-6.7 7.5z" class="soft"/>',
    "bolt": '<path d="M13.5 2.5L4.5 13.5H12l-1.5 8 9-11H12z" class="soft"/>',
    "pause": '<circle cx="12" cy="12" r="9" class="soft"/><path d="M10 8.5v7M14 8.5v7"/>',
    "lock": '<rect x="4.5" y="10.5" width="15" height="10.5" rx="2.2" class="soft"/><path d="M8 10.5V7.5a4 4 0 0 1 8 0v3"/>',
    "wall": '<rect x="3" y="4" width="18" height="16" rx="2" class="soft"/><path d="M3 9.3h18M3 14.7h18M9 4v5.3M15 4v5.3M12 9.3v5.4M7.5 14.7V20M16.5 14.7V20"/>',
    "bell": '<path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15z" class="soft"/><path d="M10 20.8a2.2 2.2 0 0 0 4 0"/>',
    "book": '<path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H20v15H6.5A2.5 2.5 0 0 0 4 20.5z" class="soft"/><path d="M4 20.5A2.5 2.5 0 0 1 6.5 18H20v3H6.5"/>',
    "hand": '<path d="M8 11.5V5.5a1.5 1.5 0 0 1 3 0V10M11 9.5V4a1.5 1.5 0 0 1 3 0v6M14 9.5V5.5a1.5 1.5 0 0 1 3 0V14c0 4.2-2.5 7.5-6.5 7.5'
            '-2.6 0-4.2-1-5.6-3.1L3.4 15a1.5 1.5 0 0 1 2.4-1.8L8 15.5" class="soft"/>',
    "check": '<circle cx="12" cy="12" r="9" class="soft"/><path d="M8 12.3l2.8 2.8 5.4-5.6"/>',
    "question": '<path d="M4 4.5h16v11.5H9.5L4 20.5z" class="soft"/><path d="M10 9a2 2 0 1 1 2.9 1.8c-.6.3-.9.7-.9 1.3"/><circle cx="12" cy="14" r=".6"/>',
    "split": '<path d="M3.5 12h5.5l4-5.5h7.5M9 12l4 5.5h7.5"/><path d="M18 4l2.5 2.5L18 9M18 15l2.5 2.5L18 20"/>',
    "route": '<circle cx="5" cy="6" r="2.2" class="soft"/><circle cx="19" cy="18" r="2.2" class="soft"/><path d="M7.2 6H15a3 3 0 0 1 0 6H9a3 3 0 0 0 0 6h7.8"/>',
}


def esc(s: str) -> str:
    return html.escape(s, quote=True)


def text_width(s: str, size: float, mono: bool = False) -> float:
    """A careful guess: wide enough for SF Pro, Segoe UI and Helvetica alike."""
    if mono:
        return len(s) * size * 0.62
    w = 0.0
    for c in s:
        if c in "il.,:;|'!·()[]/ ":
            w += 0.32
        elif c in "mwMW@%":
            w += 0.86
        elif c.isupper() or c.isdigit():
            w += 0.66
        else:
            w += 0.56
    return w * size


def wrap(s: str, width: float, size: float, mono: bool = False) -> list[str]:
    lines, cur = [], ""
    for word in s.split(" "):
        trial = (cur + " " + word).strip()
        if cur and text_width(trial, size, mono) > width:
            lines.append(cur)
            cur = word
        else:
            cur = trial
    if cur:
        lines.append(cur)
    return lines


def rounded(points, r=12) -> str:
    """A polyline with its corners rounded: elbows read as one smooth line."""
    if len(points) < 3:
        return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in points)
    out = [f"M{points[0][0]:.1f},{points[0][1]:.1f}"]
    for (ax, ay), (bx, by), (cx, cy) in zip(points, points[1:], points[2:]):
        k = min(r, max(abs(bx - ax), abs(by - ay)) / 2, max(abs(cx - bx), abs(cy - by)) / 2)
        sx = bx - k * ((bx > ax) - (bx < ax))
        sy = by - k * ((by > ay) - (by < ay))
        ex = bx + k * ((cx > bx) - (cx < bx))
        ey = by + k * ((cy > by) - (cy < by))
        out.append(f"L{sx:.1f},{sy:.1f} Q{bx:.1f},{by:.1f} {ex:.1f},{ey:.1f}")
    out.append(f"L{points[-1][0]:.1f},{points[-1][1]:.1f}")
    return " ".join(out)


class Diagram:
    def __init__(self, name: str, title: str, subtitle: str, phase: str, step: int | None = None):
        self.name, self.title, self.subtitle, self.phase, self.step = name, title, subtitle, phase, step
        self.w = WIDTH
        self.label = None                               # the header's label, when not one of the six phases
        self.body: list[str] = []
        self.bottom = 0.0

    # MARK: primitives

    def add(self, s: str):
        self.body.append(s)

    def note_bottom(self, y: float):
        self.bottom = max(self.bottom, y)

    def text(self, x, y, s, size=13, cls="ink", weight=400, mono=False, anchor="start", display=False, track=None):
        fam = MONO if mono else DISPLAY if display else SANS
        ls = f' letter-spacing="{track}"' if track else ""
        self.add(f'<text x="{x:.1f}" y="{y:.1f}" class="{cls}" font-family="{fam}" font-size="{size}" '
                 f'font-weight="{weight}" text-anchor="{anchor}"{ls}>{esc(s)}</text>')

    def icon(self, x, y, name, phase, size=40):
        """A duotone line glyph in the phase's colour: a crisp outline over a soft fill of its main shape. No tile."""
        scale = (size * 0.86) / 24
        off = size * 0.07
        stroke = min(2, max(1.5, size * 0.045))
        self.add(f'<g transform="translate({x + off:.1f} {y + off:.1f}) scale({scale:.3f})" class="glyph {phase}-glyph" '
                 f'stroke-width="{stroke / scale:.2f}">{ICONS[name]}</g>')

    def number(self, x, y, n):
        """A step number as the site writes it: mono, quiet, two digits."""
        self.text(x, y, f"{n:02d}", 12, "dim", 500, True, anchor="end")

    def card(self, x, y, w, phase, title, lines=(), code=None, icon=None, h=None, size=13.5, tag=None, n=None):
        """A card: icon tile and title, plain lines (• for a list), and where it lives in the code at the foot."""
        x, y = round(x) + 0.5, round(y) + 0.5          # a 1-pixel border on whole pixels stays sharp
        pad = 18
        inner = w - 2 * pad
        head = 40 if icon else 0
        right = 34 if (n is not None or tag) else 0
        title_lines = wrap(title, inner - (head + 14 if icon else 0) - right - (40 if tag else 0), 16)
        body: list[tuple[str, bool, int]] = []          # text, monospaced, 0 plain / 1 bullet / 2 bullet's next line
        for line in lines:
            mono = line.startswith("`") and line.endswith("`")
            raw = line.strip("`") if mono else line
            bullet = raw.startswith("• ")
            fs = size - (1.5 if mono else 0)
            for i, piece in enumerate(wrap(raw[2:] if bullet else raw, inner - (15 if bullet else 0), fs, mono)):
                body.append((piece, mono, (1 if i == 0 else 2) if bullet else 0))
        code_lines = wrap(code, inner - 18, 11, True) if code else []
        r = 14
        hh = 14 + max(head, 21 * len(title_lines)) + 14         # header: icon, title, step number
        fh = 9 + 15 * len(code_lines) + 6 if code_lines else 0   # footer: where it lives in the code
        lh = size + 7.5
        need = hh + 12 + lh * len(body) + (2 if body else 0) + (fh if fh else 10)
        h = max(h or 0, need)
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h:.0f}" rx="{r}" class="card"/>')
        self.add(f'<path d="M{x},{y + hh} V{y + r} A{r},{r} 0 0 1 {x + r},{y} H{x + w - r} A{r},{r} 0 0 1 {x + w},{y + r} '
                 f'V{y + hh} Z" class="band"/>')
        self.add(f'<path d="M{x},{y + hh} H{x + w}" class="rule" stroke-width="1"/>')
        if fh:
            fy = y + h - fh
            self.add(f'<path d="M{x},{fy:.1f} H{x + w} V{y + h - r:.1f} A{r},{r} 0 0 1 {x + w - r},{y + h:.1f} H{x + r} '
                     f'A{r},{r} 0 0 1 {x},{y + h - r:.1f} Z" class="foot"/>')
            self.add(f'<path d="M{x},{fy:.1f} H{x + w}" class="rule" stroke-width="1"/>')
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h:.0f}" rx="{r}" class="frame"/>')
        tx = x + pad
        if icon:
            self.icon(x + pad - 2, y + 19, icon, phase, size=30)
            tx += 30 + 10
        ty = y + 14 + (head / 2 + 6 if icon and len(title_lines) == 1 else 16)
        for t in title_lines:
            self.text(tx, ty, t, 16, "ink", 600, display=True, track="-.2")
            ty += 21
        if n is not None:
            self.number(x + w - pad, y + 14 + 24.5, n)
        elif tag:
            self.text(x + w - pad, y + 14 + 24.5, tag.lower(), 11, "dim", 500, True, anchor="end")
        cy = y + hh + 12 + size
        for piece, mono, mark in body:
            if mark == 1:
                self.add(f'<circle cx="{x + pad + 3.5}" cy="{cy - size * 0.33:.1f}" r="2.2" class="dimfill"/>')
            if mono:
                tw = text_width(piece, size - 1.5, True)
                self.add(f'<rect x="{x + pad - 4:.1f}" y="{cy - size + 0.5:.1f}" width="{tw + 8:.1f}" height="{size + 6:.1f}" rx="5" class="codebg"/>')
            self.text(x + pad + (15 if mark else 0), cy, piece, size - (1.5 if mono else 0), "ink" if mono else "body", 400, mono)
            cy += lh
        if fh:
            ry = y + h - fh
            self.add(f'<path d="M{x + pad + 3},{ry + 11.5:.1f} l-3,3.5 3,3.5 M{x + pad + 10},{ry + 11.5:.1f} l3,3.5 -3,3.5" '
                     f'class="codeicon" fill="none" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/>')
            cy = ry + 19
            for c in code_lines:
                self.text(x + pad + 18, cy, c, 11, "code", 500, True)
                cy += 15
        self.note_bottom(y + h)
        return (x, y, w, h)

    def pill(self, x, y, label, phase=None, mono=False, size=12, dot=None):
        """A quiet chip with a hairline edge, as the site's pills. A dot of colour only where colour means a status."""
        w = text_width(label, size, mono) + 24 + (12 if dot else 0)
        self.add(f'<rect x="{x + 0.5}" y="{y + 0.5}" width="{w:.0f}" height="25" rx="10" class="chip"/>')
        tx = x + 12
        if dot:
            self.add(f'<circle cx="{x + 15}" cy="{y + 13}" r="3.5" fill="{dot}"/>')
            tx += 12
        self.text(tx, y + 17.5, label, size, "ink", 500, mono)
        return w

    def arrow(self, points, label=None, label_at=None):
        self.add(f'<path d="{rounded(points)}" class="line" fill="none" stroke-width="1.5" stroke-linecap="round" '
                 f'stroke-linejoin="round" marker-end="url(#arrow)"/>')
        if label:
            (ax, ay), (bx, by) = points[0], points[1]
            lx, ly = label_at or ((ax + bx) / 2, (ay + by) / 2)
            w = text_width(label, 11, True) + 16
            self.add(f'<rect x="{lx - w / 2:.1f}" y="{ly - 10.5:.1f}" width="{w:.1f}" height="21" rx="10.5" class="chip"/>')
            self.text(lx, ly + 4, label, 11, "muted", 500, True, anchor="middle")

    def line(self, points):
        self.add(f'<path d="{rounded(points)}" class="line" fill="none" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>')

    def lane(self, x, y, w, h, label, phase="plain", icon=None, hint=None):
        self.add(f'<rect x="{x + 0.5}" y="{y + 0.5}" width="{w}" height="{h}" rx="14" class="lane"/>')
        tx = x + 22
        if icon:
            self.icon(x + 19, y + 15, icon, phase, size=20)
            tx += 30
        self.text(tx, y + 30, label, 12.5, "ink", 500, True)
        if hint:
            self.text(tx + text_width(label, 12.5, True) + 12, y + 30, hint, 12.5, "dim", 400, True)

    def heading(self, x, y, label, phase=None, upper=True):
        """A label above a group, as the site's section labels: mono, quiet, a short line after it."""
        self.text(x, y, label, 12.5, "muted", 500, True)
        lx = x + text_width(label, 12.5, True) + 10
        self.add(f'<path d="M{lx:.1f},{y - 4.5} h32" class="strongline" stroke-width="1"/>')

    def example(self, x, y, w, rows, result=None, phase="plain"):
        """Follow one event: what the running example looks like at this phase."""
        x, y = round(x) + 0.5, round(y) + 0.5
        rh, top = 34, 50
        h = top + rh * len(rows) + (46 if result else 6) + 10
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="14" class="example"/>')
        self.icon(x + 18, y + 16, "route", phase, size=20)
        self.text(x + 46, y + 31, "Follow one event", 12.5, "ink", 500, True)
        self.text(x + 46 + text_width("Follow one event", 12.5, True) + 12, y + 31,
                  "A setup script downloads a program to /tmp, runs it, and the program calls home.", 13, "muted")
        cy = y + top
        code_w = max(text_width(c, 12, True) for c, _ in rows) + 24
        code_w = min(code_w, w * 0.56)
        for code, what in rows:
            self.add(f'<rect x="{x + 18}" y="{cy}" width="{code_w:.0f}" height="26" rx="6" class="codebg"/>')
            self.text(x + 30, cy + 17.5, code, 12, "ink", 500, True)
            ax = x + 18 + code_w + 12
            self.add(f'<path d="M{ax:.1f},{cy + 13} h18" class="line" stroke-width="1.5" fill="none" marker-end="url(#arrow)"/>')
            self.text(ax + 30, cy + 17.5, what, 13, "muted")
            cy += rh
        if result:
            cy += 4
            rw = text_width(result, 13) + 44
            self.add(f'<rect x="{x + 18}" y="{cy}" width="{rw:.0f}" height="32" rx="10" class="inkfill"/>')
            self.add(f'<path d="M{x + 32},{cy + 16.5} l3.2,3.2 6.2,-6.4" class="onink-stroke" stroke-width="1.8" fill="none" stroke-linecap="round" stroke-linejoin="round"/>')
            self.text(x + 50, cy + 21, result, 13, "onink", 500)
        self.note_bottom(y + h)
        return (x, y, w, h)

    def map(self):
        """Where this page sits: the six phases on a line, this page's drawn in the text colour and named."""
        slot, size = 64, 24
        x0 = self.w - 40 - slot * len(STEPS)
        cy = 34 + size / 2
        for i in range(len(STEPS) - 1):                 # between the glyphs only: a faded one must not show a line through it
            sx = x0 + slot * (i + .5) + size / 2 + 6
            self.add(f'<path d="M{sx:.1f},{cy} H{sx + slot - size - 12:.1f}" class="strongline" stroke-width="1"/>')
        for i, (p, name) in enumerate(STEPS, 1):
            lit = self.step is None or i == self.step or (self.step == 45 and i in (4, 5))
            cx = x0 + slot * (i - .5)
            if not lit:
                self.add('<g opacity=".32">')
            self.icon(cx - size / 2, 34, PHASE_ICONS[p], p, size=size)
            if not lit:
                self.add('</g>')
            here = lit and self.step is not None
            self.text(cx, 78, name, 11, "ink" if here else "dim", 500, True, anchor="middle")

    # MARK: output

    def svg(self) -> str:
        height = int(self.bottom + 40 + SHIFT)

        def css(t, mode):
            return (f".page{{fill:{t['page']}}} .card{{fill:{t['surface']}}} .band{{fill:{t['band']}}} "
                    f".foot{{fill:{t['foot']}}} .frame{{fill:none;stroke:{t['strong']};stroke-width:1}}\n"
                    f".ink{{fill:{t['ink']}}} .body{{fill:{t['body']}}} .muted{{fill:{t['muted']}}} "
                    f".dim{{fill:{t['dim']}}} .dimfill{{fill:{t['dim']}}} .code{{fill:{t['dim']}}} "
                    f".codeicon{{stroke:{t['dim']}}}\n"
                    f".inkfill{{fill:{t['ink']}}} .onink{{fill:{t['page']}}} .onink-stroke{{stroke:{t['page']}}} "
                    f".chip{{fill:{t['surface']};stroke:{t['strong']};stroke-width:1}} .codebg{{fill:{t['code_bg']}}}\n"
                    f".example{{fill:none;stroke:{t['strong']};stroke-width:1;stroke-dasharray:4 4}} "
                    f".lane{{fill:{t['lane']};stroke:{t['line']};stroke-width:1}}\n"
                    f".line{{stroke:{t['dim']}}} .arrowhead{{fill:{t['dim']}}} .rule{{stroke:{t['line']}}} "
                    f".strongline{{stroke:{t['strong']}}} .weight{{fill:{t['code_bg']}}}\n"
                    f".glyph{{fill:none;stroke-linecap:round;stroke-linejoin:round}}\n"
                    + " ".join(f".{p}-glyph{{stroke:{c[mode]}}} .{p}-glyph .soft{{fill:{c[mode]};fill-opacity:{t['soft']}}}"
                               for p, c in ICON_COLOURS.items()))
        head = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{height}" viewBox="0 0 {self.w} {height}" role="img" aria-labelledby="t d" shape-rendering="geometricPrecision" text-rendering="optimizeLegibility">
<title id="t">{esc(self.title)}</title>
<desc id="d">{esc(self.subtitle)}</desc>
<style>
{css(THEME["light"], 0)}
@media (prefers-color-scheme: dark) {{
{css(THEME["dark"], 1)}
}}
</style>
<defs>
<marker id="arrow" viewBox="0 0 12 12" refX="10" refY="6" markerWidth="8" markerHeight="8" orient="auto-start-reverse" markerUnits="userSpaceOnUse">
<path d="M2,2 L10.5,6 L2,10" fill="none" class="line" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></marker>
</defs>
<rect width="{self.w}" height="{height}" rx="18" class="page"/>
<path d="M40,{HEADER + .5} H{self.w - 40}" class="rule" stroke-width="1"/>
"""
        if self.label:
            num, label = "", self.label
        elif self.step is None:
            num, label = "", "Hostwatch  ·  Event pipeline"
        elif self.step == 45:
            num, label = "4.0 – 5.0", "Signals and stories"
        else:
            num, label = f"{self.step}.0", STEPS[self.step - 1][1]
        body, self.body = self.body, []
        if not self.label:                               # the plain version has no phases to place itself among
            self.map()
        lx = 40
        if num:
            self.text(lx, 50, num, 13, "ink", 500, True)
            lx += text_width(num, 13, True) + 10
        self.text(lx, 50, label, 13, "muted", 500, True)
        lx += text_width(label, 13, True) + 10
        self.add(f'<path d="M{lx:.1f},{45.5} h40" class="strongline" stroke-width="1"/>')
        self.text(40, 92, self.title, 34, "ink", 500, display=True, track="-1")
        lines = wrap(self.subtitle, self.w - 80, 15.5)
        assert len(lines) == 1, f"{self.name}: subtitle longer than one line"
        self.text(40, 122, lines[0], 15.5, "muted")
        header, self.body = self.body, body
        titles = []
        body = [f'<g transform="translate(0 {SHIFT})">'] + self.body + ['</g>']
        return head + "\n".join(header + titles) + "\n" + "\n".join(body) + "\n</svg>\n"


# MARK: - For everyone

def plain() -> Diagram:
    """The same flow without code: what a person meets in the app. Shown on the Features page."""
    d = Diagram("00-how-hostwatch-decides", "How Hostwatch decides",
                "Everything is recorded and learned. Only what is new or adds up to something reaches you.", "capture")
    d.label = "Hostwatch  ·  In plain words"
    d.lane(24, 134, 1272, 370, "What happens", icon="repeat", hint="to every launch, file and connection")
    steps = [
        ("capture", "It happens", "eye", ["A program starts, opens a file or connects."], "bash → /tmp/x/payload"),
        ("pattern", "A pattern", "fingerprint", ["Who did what. Seen before, it only counts."], "launch, high risk"),
        ("pattern", "Who decides", "check", ["You, your rules, the learning day or AI. You come first."], "New: waits for you"),
        ("story", "A story", "timeline", ["Signs from one program and its children add up."], "score 8: Dangerous"),
        ("act", "It acts", "shield", ["Asks, blocks or warns, and keeps it all."], "payload frozen"),
    ]
    x, w, gap = 48, 206, 48
    boxes = []
    for i, (p, t, ic, lines, _) in enumerate(steps):                 # no step numbers: the arrows say the order
        boxes.append(d.card(x + i * (w + gap), 180, w, p, t, lines, None, icon=ic, h=158))
    for a, b in zip(boxes, boxes[1:]):
        d.arrow([(a[0] + a[2] + 3, a[1] + 38), (b[0] - 3, b[1] + 38)])
    d.add(f'<path d="M48,370.5 H1272" class="rule" stroke-width="1"/>')
    d.icon(48, 388, "route", "plain", size=20)
    d.text(76, 403, "Follow one event", 12.5, "ink", 500, True)
    d.text(76 + text_width("Follow one event", 12.5, True) + 12, 403,
           "A setup script downloads a program to /tmp, runs it, and the program calls home.", 13, "muted")
    for (*_, ex), b in zip(steps, boxes):
        d.add(f'<rect x="{b[0]}" y="424.5" width="{w}" height="54" rx="10" class="chip"/>')
        d.text(b[0] + w / 2, 455, ex, 12, "ink", 500, True, anchor="middle")
    for a, b in zip(boxes, boxes[1:]):
        d.arrow([(a[0] + a[2] + 3, 451), (b[0] - 3, 451)])

    d.lane(24, 528, 1272, 226, "What reaches you", "act", icon="bell", hint="the rest stays quiet")
    reach = [
        ("pattern", "Needs You", "person", ["A new pattern no rule or AI could settle waits for your decision."], "Patterns tab"),
        ("story", "Stories", "alert", ["Signs that add up, with a sound and the whole chain to read."], "Stories tab"),
        ("act", "A question", "question", ["In Ask, a launch, file or connection waits until you answer."], "Protection"),
    ]
    x, w, gap = 48, 376, 48
    for i, (p, t, ic, lines, where) in enumerate(reach):
        d.card(x + i * (w + gap), 572, w, p, t, lines, icon=ic, h=142, tag=where)
    return d


# MARK: - Overview

def overview() -> Diagram:
    d = Diagram("01-overview", "How an event becomes a decision",
                "Read left to right. Every event takes the top lane. Something held waits in the bottom lane first.", "capture")
    d.lane(24, 134, 1272, 370, "After it happens", icon="repeat", hint="every event, in this order")
    steps = [
        ("capture", "Capture", "chip", ["The collector reads the kernel: launches, files, connections."],
         "bash → /tmp/x/payload"),
        ("intake", "Intake", "tray", ["Each line is filtered and given a signature."], "launch, high risk"),
        ("pattern", "Pattern", "fingerprint", ["Who did what, decided once."], "New: waits for you"),
        ("signal", "Signals", "radar", ["New domain, beaconing, raw IP, threat lists."], "unsigned, new domain"),
        ("story", "Story", "timeline", ["Signs from one process tree, linked and scored."], "score 8: Dangerous"),
        ("act", "Act", "shield", ["Hold, block, notify, show, keep."], "payload frozen"),
    ]
    x, w, gap = 48, 186, 22
    boxes = []
    for i, (p, t, ic, lines, _) in enumerate(steps):
        boxes.append(d.card(x + i * (w + gap), 180, w, p, t, lines, None, icon=ic, h=158, n=i + 1))
    for a, b in zip(boxes, boxes[1:]):
        d.arrow([(a[0] + a[2] + 3, a[1] + 38), (b[0] - 3, b[1] + 38)])
    d.add(f'<path d="M48,370.5 H1272" class="rule" stroke-width="1"/>')
    d.icon(48, 388, "route", "plain", size=20)
    d.text(76, 403, "Follow one event", 12.5, "ink", 500, True)
    d.text(76 + text_width("Follow one event", 12.5, True) + 12, 403,
           "A setup script downloads a program to /tmp, runs it, and the program calls home.", 13, "muted")
    for (p, *_, ex), b in zip(steps, boxes):
        bx = b[0]
        d.add(f'<rect x="{bx}" y="424.5" width="{w}" height="54" rx="10" class="chip"/>')
        for i, l in enumerate(wrap(ex, w - 24, 12, True)):
            d.text(bx + w / 2, 446 + 17 * i + (9 if len(wrap(ex, w - 24, 12, True)) == 1 else 0), l, 12, "ink", 500, True, anchor="middle")
    for a, b in zip(boxes, boxes[1:]):
        d.arrow([(a[0] + a[2] + 3, 451), (b[0] - 3, 451)])

    d.lane(24, 528, 1272, 250, "Before it happens", "capture", icon="pause", hint="only what is held")
    hold = [
        ("capture", "macOS asks", "hand", ["A launch or file open in a protected place waits. So does a connection in the relay."], "AgentGuard, FirewallRelay"),
        ("capture", "Collector settles", "check", ["Your allows and blocks, a place's own programs, a reused answer."], "HoldConfig"),
        ("intake", "App decides", "question", ["Your rules and your projects' own tools answer at once. Otherwise you get a question."], "guard_ask, fw_ask, ProjectTools"),
        ("act", "Allow or deny", "split", ["Before macOS's deadline, or paused while you answer. App away: Strict blocks, Ask lets it go."], "HoldAway, guard_defer"),
    ]
    x, w, gap = 48, 270, 48
    hb = []
    for i, (p, t, ic, lines, code) in enumerate(hold):
        hb.append(d.card(x + i * (w + gap), 572, w, p, t, lines, code, icon=ic, h=166, n=i + 1))
    for (a, b), lab in zip(zip(hb, hb[1:]), ["held", "not settled", "answer"]):
        d.arrow([(a[0] + a[2] + 3, a[1] + 38), (b[0] - 3, b[1] + 38)], lab, label_at=((a[0] + a[2] + b[0]) / 2, a[1] + 72))
    return d


# MARK: - 1. Capture

def capture() -> Diagram:
    d = Diagram("02-capture", "Capture: the collector",
                "A root process reads the kernel, drops what you said not to watch, masks secrets, and sends one line per event.",
                "capture", step=1)
    d.heading(48, 150, "Kernel sources", "capture")
    src = [
        ("Endpoint Security", "eye", ["Launches, exits and file opens, with the command line, and an interpreter's folder."], "ESSource.swift"),
        ("Packet tap", "wave", ["DNS answers: the name behind every address."], "AgentNet.swift"),
        ("Connection stats", "bars", ["Every TCP and UDP flow with its process."], "NetStats.swift"),
        ("libproc", "list", ["The socket list and the busiest processes."], "AgentSystem.swift"),
    ]
    y = 166
    sb = []
    for t, ic, lines, code in src:
        b = d.card(48, y, 300, "capture", t, lines, code, icon=ic, h=128)
        sb.append(b)
        y += b[3] + 24

    d.heading(428, 150, "In the collector · runs as root", "capture")
    mid = [
        ("One event", "braces", ["Every source in one shape: kind, process, parent, target."], "AgentEvent"),
        ("Not watched", "funnel", ["Your lines drop it here. Sensitive places never hide."], "Agent.isExcluded"),
        ("Secrets masked", "mask", ["Tokens, keys and passwords replaced before anything leaves."], "Secrets.mask"),
        ("A JSON line", "doc", ["One compact line per event."], "JValue.write"),
    ]
    y = 166
    mb = []
    for i, (t, ic, lines, code) in enumerate(mid):
        b = d.card(428, y, 380, "capture", t, lines, code, icon=ic, h=128, n=i + 1)
        mb.append(b)
        y += b[3] + 24
    bus = 388
    for b in sb:
        d.line([(b[0] + b[2] + 3, b[1] + 38), (bus, b[1] + 38)])
    d.line([(bus, sb[-1][1] + 38), (bus, sb[0][1] + 38)])
    d.arrow([(bus, sb[0][1] + 38), (mb[0][0] - 3, mb[0][1] + 38)])
    for a, b in zip(mb, mb[1:]):
        d.arrow([(a[0] + 38, a[1] + a[3] + 2), (b[0] + 38, b[1] - 3)])

    d.heading(888, 150, "To the app", "capture")
    sock = d.card(888, 166, 384, "capture", "Unix socket", ["Only Hostwatch's own signed code may connect."],
                  "CollectorSocket.swift", icon="plug", h=132, n=5)
    last = mb[-1]
    d.arrow([(last[0] + last[2] + 3, last[1] + 38), (848, last[1] + 38), (848, sock[1] + 38), (sock[0] - 3, sock[1] + 38)])
    live = d.card(888, 330, 182, "intake", "Live", ["Window, patterns, stories."], "HUDModel", icon="monitor", h=150)
    hist = d.card(1090, 330, 182, "act", "History", ["Its own connection: never misses a line."], "HistoryRecorder", icon="clock", h=150)
    d.arrow([(live[0] + 91, sock[1] + sock[3] + 2), (live[0] + 91, live[1] - 3)])
    d.arrow([(hist[0] + 91, sock[1] + sock[3] + 2), (hist[0] + 91, hist[1] - 3)])
    d.card(888, hist[1] + hist[3] + 22, 384, "plain", "Also on the socket", ["• Held launches and file opens", "• Held connections",
                                                           "• Busiest processes, network map, health"],
           "guard_ask, fw_ask, top, netmap", icon="dots", h=184)

    d.example(48, d.bottom + 28, 1224, [
        ("exec  bash → /private/tmp/x/payload", "Endpoint Security sees the launch"),
        ("dns   cdn.payload.example → 203.0.113.7", "the packet tap learns the name"),
        ("net   payload → 203.0.113.7:443", "connection stats see the flow"),
    ], "Three masked JSON lines go to the app", "capture")
    return d


# MARK: - 2. Intake

def intake() -> Diagram:
    d = Diagram("03-intake", "Intake: from a line to a signature",
                "Questions go to their owners at once, even while the list is paused. Events go in batches, each "
                "parsed, filtered and given its signature.", "intake", step=2)
    steps = [
        ("A line arrives", "tray", ["Buffered until its newline.", "Events in batches, 4 a second."], "receive"),
        ("Parse", "braces", ["Into an ActivityEvent."], "ActivityEvent.parse"),
        ("Filter", "funnel", ["Not watched, and an app's muted connections unless a threat list knows them."], "rules.excludes"),
        ("Signature", "fingerprint", ["Its pattern, and a first risk opinion."], "SignatureBuilder"),
    ]
    x, prev, cards = 48, None, []
    for i, (t, ic, lines, code) in enumerate(steps):
        b = d.card(x, 150, 285, "intake", t, lines, code, icon=ic, h=150, n=i + 1)
        if prev:
            d.arrow([(prev[0] + prev[2] + 3, 188), (b[0] - 3, 188)], "event" if i == 1 else None,
                    label_at=((prev[0] + prev[2] + b[0]) / 2, 134))
        prev = b
        cards.append(b)
        x += 285 + 28

    d.arrow([(110, cards[0][1] + cards[0][3] + 2), (110, 352)], "control", label_at=(110, 326))
    d.heading(48, 372, "Not events: routed by their first key", "intake")
    ctl = [("fw_ask", "Firewall question"), ("guard_*", "Protection, packages"), ("top", "Busiest processes"),
           ("netmap", "Network map"), ("sensor", "Collector health"), ("restarting", "Planned restart")]
    y = 388
    for key, what in ctl:
        w = d.pill(48, y, key, "plain", mono=True)
        d.text(48 + w + 10, y + 17.5, what, 13, "muted")
        y += 34

    sig = cards[-1]
    d.arrow([(sig[0] + 60, sig[1] + sig[3] + 2), (sig[0] + 60, 336), (352 + 235, 336), (352 + 235, 352)])
    d.heading(352, 372, "Three kinds of signature", "pattern")
    kinds = [
        ("Launch", "play", "parent → program", "Microsoft Excel → /usr/bin/osascript"),
        ("Connection", "globe", "process → protocol, place, port", "Slack → TCP internet:443"),
        ("File", "file", "process → mode, folder or file", "rg → r ~/Documents/work/src/*"),
    ]
    y = 388
    for k, ic, shape, ex in kinds:
        b = d.card(352, y, 470, "pattern", k, [shape, "`" + ex + "`"], None, icon=ic, h=120)
        y += b[3] + 16
    d.heading(852, 372, "What shapes it", "pattern")
    names = d.card(852, 388, 420, "pattern", "What a pattern names", [
        "• A shell or interpreter: the script, folder or destination",
        "• A tool: who is behind it, node via Cursor",
        "• An AI agent's shell: one pattern, unless it hides its code",
        "• Never a whole area such as ~/* or /tmp/*",
        "• A label ending in ] is a sensitive place",
    ], "isLolbin, withWho, AgentCommand, isTooWide", icon="ruler", h=226)
    d.card(852, names[1] + names[3] + 16, 420, "pattern", "First risk opinion", [
        "• routine: macOS starting its own programs, a shim handing on",
        "• high: run from Downloads or temp, an app starting a shell",
        "• A swapped binary raises it",
    ], "PatternRisk, withSigning", icon="gauge", h=176)

    d.example(48, d.bottom + 28, 1224, [
        ("exec | bash | /tmp/*/payload", "a launch pattern: bash started a program in /tmp"),
        ("risk: high", "it runs from a temp folder"),
        ("net | payload | TCP internet:443", "a connection pattern for the same program"),
    ], "Two events, each with its signature and risk", "intake")
    return d


# MARK: - 3. Patterns

def patterns() -> Diagram:
    d = Diagram("04-patterns", "Pattern: decided once",
                "The first event of a pattern creates it, later ones only count. Who decided is kept, and a weaker "
                "source never overrides a stronger one.", "pattern", step=3)
    ev = d.card(48, 150, 260, "intake", "Event", ["With its signature and risk."], "SignatureStore.observe", icon="fingerprint", h=150)
    known = d.card(370, 150, 400, "pattern", "Seen before", [
        "• Counted",
        "• Risk only rises. A rise reopens an automatic Safe.",
    ], None, icon="repeat", h=150, tag="MOST EVENTS")
    d.arrow([(ev[0] + ev[2] + 3, 188), (known[0] - 3, 188)], "known")
    new = d.card(370, 330, 400, "pattern", "First time", [
        "• Routine: Safe at once",
        "• Otherwise New, for a look",
        "• Keeps its earlier decision, or yours from your other tools",
        "• A learned rule that covers it decides now",
    ], "ADR 0019", icon="spark", h=200)
    d.arrow([(140, ev[1] + ev[3] + 2), (140, 368), (new[0] - 3, 368)], "new", label_at=(140, 336))

    d.heading(842, 140, "Who decides · strongest first", "pattern")
    ladder = [
        ("You", "person", "A mark, an answer, AI verdicts or a list you approved.", "you"),
        ("Your rules", "rules", "By program, place or signer.", "rule"),
        ("AI", "ai", "Claude, Codex, Gemini, an API or on-device. Its third allow in a row decides. Shells only for project reads.", "claude, on-device"),
        ("Baseline", "seal", "What a signed app normally does.", "baseline"),
        ("Automatic", "gear", "macOS doing macOS's own work.", "auto"),
    ]
    y = 156
    mids = []
    for i, (who, ic, what, src) in enumerate(ladder):
        b = d.card(842, y, 430, "pattern", who, [what], f"source: {src}", icon=ic, h=116, n=i + 1)
        mids.append(b[1] + 38)
        y += b[3] + 14
    d.line([(820, mids[0]), (820, mids[-1])])
    for m in mids:
        d.arrow([(820, m), (839, m)])
    d.arrow([(new[0] + new[2] + 3, 368), (820, 368)], "New", label_at=(795, 368))

    d.heading(48, 568, "Status a pattern can have", "pattern")
    x = 48
    for label, colour in STATUS.items():
        x += d.pill(x, 582, label, dot=colour) + 10
    d.card(48, 626, 722, "story", "Guard rails", [
        "• Shells, interpreters and tools that run any code are never trusted broadly",
        "• A swapped or quarantined binary reopens its Safe patterns",
        "• A fired story reopens every pattern it used",
        "• Nothing lowers risk by itself",
    ], "aiSafeRefusal, raise, regroup", icon="alert", h=212)

    d.example(48, d.bottom + 28, 1224, [
        ("exec | bash | /tmp/*/payload", "first time, high risk: New"),
        ("no rule, no AI answer covers it", "it waits in Needs You for your mark"),
    ], "New, and on the list of what needs you", "pattern")
    return d


# MARK: - 4 and 5. Signals and stories

def stories() -> Diagram:
    d = Diagram("05-stories", "Signals and stories",
                "Each event is checked for signs. Signs from one process tree become a story, fired when two events "
                "agree or a malware list is sure.", "story", step=45)
    d.heading(48, 150, "Signals on each event", "signal")
    sig = [
        ("Connections", "globe", ["• New domain", "• Beaconing", "• Raw IP", "• On a threat list"], "DomainRegistry, ThreatIntel"),
        ("Launches", "play", ["• Untrusted program's hash vs malware lists", "• Its coding-agent session"], "checkLaunch, AgentSessions"),
    ]
    y = 166
    sb = []
    for t, ic, lines, code in sig:
        b = d.card(48, y, 330, "signal", t, lines, code, icon=ic)
        sb.append(b)
        y += b[3] + 14

    d.heading(430, 150, "Linked", "story")
    link = d.card(430, 166, 360, "story", "Into a story", [
        "Same process tree, close in time:",
        "• same process · 2 min",
        "• its launch or lineage · 10 min",
        "• a script it wrote · 3 min",
        "• same new destination · 30 min",
        "• a login item · 30 days",
    ], "StoryEngine.ingest", icon="link", n=1)
    for b in sb:
        d.arrow([(b[0] + b[2] + 3, b[1] + 38), (404, b[1] + 38), (404, link[1] + 38), (link[0] - 3, link[1] + 38)])

    wy = link[1] + link[3] + 30
    d.heading(430, wy, "Stage weights", "story")
    weights = [
        ("1", "Download, System tool, Outbound connection"),
        ("2", "Ran a downloaded file, New domain, Raw IP"),
        ("3", "Quarantine removed, App started a shell, Credential access, Unsigned download ran, Beaconing, On a blocklist"),
        ("4", "Autostart write, Port scan, Large upload"),
        ("5–6", "Binary replaced, Install script contained"),
        ("8", "Known malware, Malicious package"),
    ]
    y = wy + 16
    for wgt, names in weights:
        lines = wrap(names, 290, 12.5)
        hh = 14 + 18 * len(lines)
        d.add(f'<rect x="430.5" y="{y + 0.5}" width="360" height="{hh}" rx="10" class="chip"/>')
        d.add(f'<rect x="438.5" y="{y + 6.5}" width="34" height="{hh - 12}" rx="6" class="weight"/>')
        d.text(455.5, y + 21, wgt, 12.5, "ink", 500, True, anchor="middle")
        for i, l in enumerate(lines):
            d.text(486, y + 21 + 18 * i, l, 12.5, "muted")
        y += hh + 6
    d.note_bottom(y)

    d.heading(850, 150, "Judged", "story")
    verdict = d.card(850, 166, 422, "story", "Does it fire?", [
        "• Two signs from two events, or a malware tracker alone",
        "• From an app: score 5+ with a strong sign",
        "• From your terminal or agent: score 6+ with a strong sign",
        "• A credential read, then a new domain: score 5+",
    ], "StoryEngine.verdict", icon="flame", n=2)
    d.arrow([(link[0] + link[2] + 3, link[1] + 38), (verdict[0] - 3, verdict[1] + 38)], "score")
    sev = d.card(850, verdict[1] + verdict[3] + 26, 422, "story", "How bad", [
        "• Dangerous: known malware, score 8+, or autostart with a connection",
        "• Suspicious: everything else that fired",
    ], None, icon="gauge", n=3)
    d.arrow([(verdict[0] + 38, verdict[1] + verdict[3] + 2), (sev[0] + 38, sev[1] - 3)])
    d.card(850, sev[1] + sev[3] + 26, 422, "plain", "Raised straight away", [
        "Network map, malicious packages, contained install scripts, a list that fails to update.",
    ], "StoryEngine.raise", icon="bolt")

    d.example(48, d.bottom + 28, 1224, [
        ("Download +1", "curl wrote payload to /tmp"),
        ("Ran a downloaded file +2", "bash started it"),
        ("Unsigned download ran +3", "a strong sign"),
        ("New domain +2", "payload reached cdn.payload.example"),
    ], "Two events agree, score 8: a Dangerous story", "story")
    return d


# MARK: - 6. Act and record

def act() -> Diagram:
    d = Diagram("06-act", "Act and record",
                "Once an event is judged, it is acted on where it matters, and every event is shown and kept.",
                "act", step=6)
    src = d.card(48, 156, 260, "story", "Judged event", ["Its pattern's status and story stages."], "stages, status", icon="timeline", h=150)
    d.heading(380, 140, "Acted on", "act")
    acts = [
        ("Hold", "pause", ["Freezes your process on a strong sign until you allow or kill it. Safe is never held."], "Hold.consider"),
        ("Agent limits", "funnel", ["A project's limits on its coding agents, before every other rule."], "AgentLimitGuard"),
        ("Protection", "lock", ["Launches and protected files. Ask and Strict stop them in macOS. Ask may settle a launch by its kind."], "ProtectionMonitor, LaunchKinds"),
        ("Firewall", "wall", ["Connections. Ask and Strict stop them in the relay."], "FirewallMonitor"),
        ("Story fired", "flame", ["Its patterns reopen, it notifies with a sound and shows in Stories."], "stories.onFired"),
    ]
    y = 156
    ab = []
    for t, ic, lines, code in acts:
        b = d.card(380, y, 420, "act", t, lines, code, icon=ic, h=116)
        ab.append(b)
        y += b[3] + 14
    trunk = 344
    d.line([(src[0] + src[2] + 3, src[1] + 38), (trunk, src[1] + 38)])
    d.line([(trunk, src[1] + 38), (trunk, ab[-1][1] + 38)])
    for b in ab:
        d.arrow([(trunk, b[1] + 38), (b[0] - 3, b[1] + 38)])

    d.heading(860, 140, "Shown and kept · every event", "act")
    shown = [
        ("act", "On screen", "monitor", ["Events, HUD, Needs You. Redrawn in batches."], "flushUI"),
        ("act", "Notifications", "bell", ["Only what needs you."], "CriticalAlerts"),
        ("act", "History", "clock", ["Every line, compressed as written, sealed. Time Travel reads it."], "HistoryRecorder, Vault"),
        ("pattern", "Decision log", "book", ["Every decision you made, with its time."], "DecisionLog"),
        ("plain", "AI, when you ask", "ai", ["Ask AI and MCP see masked data only."], "AskAI, MCPServer"),
    ]
    y = 156
    for p, t, ic, lines, code in shown:
        b = d.card(860, y, 412, p, t, lines, code, icon=ic, h=104)
        y += b[3] + 16
    d.arrow([(178, src[1] - 3), (178, 126), (834, 126), (834, 194), (857, 194)])

    d.example(48, d.bottom + 28, 1224, [
        ("payload  SIGSTOP", "frozen: you choose Allow or Kill"),
        ("payload → cdn.payload.example", "in Ask, the firewall asks first"),
        ("Dangerous story", "in Stories, with a sound, its patterns reopened"),
        ("all three lines", "kept in history for Time Travel"),
    ], "Stopped before it could do more", "act")
    return d


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for make in (plain, overview, capture, intake, patterns, stories, act):
        d = make()
        (OUT / f"{d.name}.svg").write_text(d.svg())
        print(f"wrote docs/pipeline/{d.name}.svg")


if __name__ == "__main__":
    main()
