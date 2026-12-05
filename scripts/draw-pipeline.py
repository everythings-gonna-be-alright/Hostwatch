#!/usr/bin/env python3
"""Draws docs/pipeline/*.svg: how an event travels from the kernel to a decision.

Diagrams as code: change the words here when the pipeline changes, run `python3 scripts/draw-pipeline.py`, commit
what it writes. Light and dark come from the viewer's setting (prefers-color-scheme inside each SVG).
"""
from __future__ import annotations

import html
import pathlib

OUT = pathlib.Path(__file__).resolve().parent.parent / "docs" / "pipeline"

SANS = "-apple-system, BlinkMacSystemFont, 'Segoe UI', 'Noto Sans', Helvetica, Arial, sans-serif"
MONO = "ui-monospace, SFMono-Regular, 'SF Mono', Menlo, Consolas, monospace"

# Phase colours: light, dark.
PHASES = {
    "capture": ("#2563eb", "#60a5fa"),
    "intake": ("#0891b2", "#22d3ee"),
    "pattern": ("#7c3aed", "#a78bfa"),
    "signal": ("#d97706", "#fbbf24"),
    "story": ("#dc2626", "#f87171"),
    "act": ("#059669", "#34d399"),
    "plain": ("#64748b", "#94a3b8"),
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


class Diagram:
    def __init__(self, name: str, width: int, title: str, subtitle: str, phase: str):
        self.name, self.w, self.title, self.subtitle, self.phase = name, width, title, subtitle, phase
        self.body: list[str] = []
        self.bottom = 0.0

    # MARK: primitives

    def add(self, s: str):
        self.body.append(s)

    def note_bottom(self, y: float):
        self.bottom = max(self.bottom, y)

    def text(self, x, y, s, size=13, cls="ink", weight=400, mono=False, anchor="start"):
        fam = MONO if mono else SANS
        self.add(f'<text x="{x:.1f}" y="{y:.1f}" class="{cls}" font-family="{fam}" font-size="{size}" '
                 f'font-weight="{weight}" text-anchor="{anchor}">{esc(s)}</text>')

    def card(self, x, y, w, phase, title, lines=(), code=None, number=None, h=None, size=13, tag=None):
        """A rounded card: a coloured top edge, a title, body lines (wrapped) and the code it lives in."""
        pad = 16
        inner = w - 2 * pad
        title_lines = wrap(title, inner - (30 if number else 0), 15)
        body: list[tuple[str, bool, int]] = []          # text, monospaced, 0 plain / 1 bullet / 2 bullet's next line
        for line in lines:
            mono = line.startswith("`") and line.endswith("`")
            raw = line.strip("`") if mono else line
            bullet = raw.startswith("• ")
            for i, piece in enumerate(wrap(raw[2:] if bullet else raw, inner - (12 if bullet else 0), size - (1 if mono else 0), mono)):
                body.append((piece, mono, (1 if i == 0 else 2) if bullet else 0))
        code_lines = wrap(code, inner, 11.5, True) if code else []
        need = 20 + 20 * len(title_lines) + 6 + (size + 6) * len(body) + (8 + 16 * len(code_lines) if code_lines else 0) + 12
        if tag:
            need += 4
        h = max(h or 0, need)
        self.add(f'<g filter="url(#shadow)"><rect x="{x}" y="{y}" width="{w}" height="{h:.0f}" rx="14" class="card"/></g>')
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h:.0f}" rx="14" class="tint {phase}-tint"/>')
        self.add(f'<path d="M{x + 1.5},{y + 15} A13.5,13.5 0 0 1 {x + 15},{y + 1.5} H{x + w - 15} '
                 f'A13.5,13.5 0 0 1 {x + w - 1.5},{y + 15}" class="{phase}-edge" fill="none" stroke-width="3" '
                 f'stroke-linecap="round"/>')
        cy = y + 30
        tx = x + pad
        if number is not None:
            self.add(f'<circle cx="{x + pad + 11}" cy="{cy - 5}" r="12" class="{phase}-fill"/>')
            self.text(x + pad + 11, cy - 0.5, str(number), 13, "on-accent", 700, anchor="middle")
            tx += 30
        for t in title_lines:
            self.text(tx, cy, t, 15, "ink", 650)
            cy += 20
        if tag:
            self.text(x + w - pad, y + 30, tag, 11, f"{phase}-ink", 600, anchor="end")
        cy += 4
        for piece, mono, mark in body:
            if mark == 1:
                self.text(x + pad, cy, "•", size, f"{phase}-ink", 700)
            self.text(x + pad + (12 if mark else 0), cy, piece, size - (1 if mono else 0), "ink" if mono else "muted", 400, mono)
            cy += size + 6
        if code_lines:
            cy += 6
            for c in code_lines:
                self.text(x + pad, cy, c, 11.5, f"{phase}-ink", 500, True)
                cy += 16
        self.note_bottom(y + h)
        return (x, y, w, h)

    def pill(self, x, y, label, phase, mono=False, size=12):
        w = text_width(label, size, mono) + 22
        self.add(f'<rect x="{x}" y="{y}" width="{w:.0f}" height="24" rx="12" class="tint {phase}-tint {phase}-stroke"/>')
        self.text(x + 11, y + 16.5, label, size, f"{phase}-ink", 600, mono)
        return w

    def arrow(self, points, label=None, dashed=False, label_at=None, cls="line"):
        d = "M" + " L".join(f"{px:.1f},{py:.1f}" for px, py in points)
        dash = ' stroke-dasharray="6 5"' if dashed else ""
        self.add(f'<path d="{d}" class="{cls}" fill="none" stroke-width="1.8"{dash} marker-end="url(#arrow)"/>')
        if label:
            (ax, ay), (bx, by) = points[0], points[1]
            lx, ly = label_at or ((ax + bx) / 2, (ay + by) / 2 - 7)
            w = text_width(label, 11) + 10
            self.add(f'<rect x="{lx - w / 2:.1f}" y="{ly - 12:.1f}" width="{w:.1f}" height="17" rx="5" class="bg"/>')
            self.text(lx, ly + 0.5, label, 11, "muted", 500, anchor="middle")

    def lane(self, x, y, w, h, label, phase="plain"):
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="18" class="lane"/>')
        self.text(x + 18, y + 26, label.upper(), 11.5, f"{phase}-ink", 700)

    # MARK: output

    def svg(self) -> str:
        top = 118
        height = int(self.bottom + 40)
        light = "\n".join(f".{p}-fill{{fill:{l}}} .{p}-ink{{fill:{l}}} .{p}-tint{{fill:{l};fill-opacity:.07}} "
                          f".{p}-stroke{{stroke:{l};stroke-opacity:.45;stroke-width:1.2}} .{p}-edge{{stroke:{l}}}" for p, (l, _) in PHASES.items())
        dark = "\n".join(f".{p}-fill{{fill:{d}}} .{p}-ink{{fill:{d}}} .{p}-tint{{fill:{d};fill-opacity:.10}} "
                         f".{p}-stroke{{stroke:{d}}} .{p}-edge{{stroke:{d}}}" for p, (_, d) in PHASES.items())
        accent_l, accent_d = PHASES[self.phase]
        head = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{height}" viewBox="0 0 {self.w} {height}" role="img" aria-labelledby="t d">
<title id="t">{esc(self.title)}</title>
<desc id="d">{esc(self.subtitle)}</desc>
<style>
.bg{{fill:#ffffff}} .page{{fill:#ffffff}} .card{{fill:#ffffff;stroke:#d0d7de;stroke-width:1}}
.ink{{fill:#1f2328}} .muted{{fill:#59636e}} .on-accent{{fill:#ffffff}}
.line{{stroke:#8c959f}} .arrowhead{{fill:#8c959f}} .lane{{fill:#f6f8fa;stroke:#d8dee4;stroke-dasharray:4 4}}
.rule{{stroke:#d8dee4}}
{light}
@media (prefers-color-scheme: dark) {{
.bg{{fill:#0d1117}} .page{{fill:#0d1117}} .card{{fill:#151b23;stroke:#3d444d}}
.ink{{fill:#e6edf3}} .muted{{fill:#9198a1}} .on-accent{{fill:#0d1117}}
.line{{stroke:#6e7681}} .arrowhead{{fill:#6e7681}} .lane{{fill:#10151c;stroke:#2f363d}}
.rule{{stroke:#2f363d}}
{dark}
}}
</style>
<defs>
<marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
<path d="M0,0 L10,5 L0,10 z" class="arrowhead"/></marker>
<filter id="shadow" x="-5%" y="-5%" width="110%" height="120%">
<feDropShadow dx="0" dy="1.5" stdDeviation="2" flood-color="#000" flood-opacity=".08"/></filter>
<linearGradient id="band" x1="0" x2="1"><stop offset="0" stop-color="{accent_l}"/><stop offset="1" stop-color="{accent_l}" stop-opacity="0"/></linearGradient>
</defs>
<rect width="{self.w}" height="{height}" rx="20" class="page"/>
<rect x="40" y="26" width="56" height="5" rx="2.5" fill="url(#band)"/>
"""
        titles = []
        titles.append(f'<text x="40" y="62" class="ink" font-family="{SANS}" font-size="26" font-weight="700">{esc(self.title)}</text>')
        sy = 88
        for line in wrap(self.subtitle, self.w - 80, 14.5):
            titles.append(f'<text x="40" y="{sy}" class="muted" font-family="{SANS}" font-size="14.5">{esc(line)}</text>')
            sy += 19
        assert sy <= top + 8, f"{self.name}: subtitle too long"
        return head + "\n".join(titles) + "\n" + "\n".join(self.body) + "\n</svg>\n"


# MARK: - 1. Overview

def overview() -> Diagram:
    d = Diagram("01-overview", 1320, "How an event becomes a decision",
                "Six phases, from the kernel to what you see. Every event takes the top lane. A launch, a file open "
                "or a connection that is held waits in the bottom lane before it may happen.", "capture")
    d.lane(24, 132, 1272, 330, "After it happens: every event")
    steps = [
        ("capture", "Capture", ["The root collector reads the kernel: launches, exits, file opens, connections, DNS."], "Collector/Agent*.swift"),
        ("intake", "Intake", ["Lines arrive masked. Not watched is dropped. Each event gets a signature."], "HUDModel.receive"),
        ("pattern", "Pattern", ["Who did what, decided once: New, Safe, Suspicious or Dangerous."], "SignatureStore.observe"),
        ("signal", "Signals", ["New domain, beaconing, raw IP, threat lists, coding-agent session."], "DomainRegistry, ThreatIntel"),
        ("story", "Story", ["Signs linked per process tree, scored, fired as Suspicious or Dangerous."], "StoryEngine.ingest"),
        ("act", "Act", ["Hold, block, ask, notify, show it, keep it in history."], "Hold, Firewall, Protection"),
    ]
    x, w, gap = 48, 186, 22
    boxes = []
    for i, (p, t, lines, code) in enumerate(steps):
        boxes.append(d.card(x + i * (w + gap), 172, w, p, t, lines, code, number=i + 1, h=196))
    for a, b in zip(boxes, boxes[1:]):
        d.arrow([(a[0] + a[2] + 2, a[1] + 100), (b[0] - 2, b[1] + 100)])
    d.pill(48, 402, "JSON lines over a Unix socket", "capture")
    d.pill(300, 402, "kind|process|pattern", "pattern", mono=True)
    d.pill(510, 402, "you > your rules > AI > automatic", "pattern")
    d.pill(790, 402, "two signs from two events", "story")
    d.pill(1010, 402, "history: append-only, sealed", "act")

    d.lane(24, 486, 1272, 212, "Before it happens: holds")
    hold = [
        ("capture", "Kernel asks", ["Endpoint Security holds a launch or a file open in a protected place. The firewall relay holds a connection."], "AgentGuard, FirewallRelay"),
        ("capture", "Collector settles", ["Its own rules, sent by the app: your allows and blocks, a place's own programs, a reused answer."], "HoldConfig"),
        ("intake", "App decides", ["Your rules and patterns answer at once. Otherwise you get a question."], "guard_ask, fw_ask"),
        ("act", "Allow or deny", ["The answer goes back before macOS's deadline. The app away: Strict blocks, Ask lets it go and notes it."], "HoldAway, ADR 0029"),
    ]
    x, w, gap = 48, 270, 48
    hb = []
    for i, (p, t, lines, code) in enumerate(hold):
        hb.append(d.card(x + i * (w + gap), 524, w, p, t, lines, code, h=150))
    labels = ["held", "not settled", "answer"]
    for (a, b), lab in zip(zip(hb, hb[1:]), labels):
        d.arrow([(a[0] + a[2] + 2, a[1] + 75), (b[0] - 2, b[1] + 75)], lab)
    return d


# MARK: - 2. Capture

def capture() -> Diagram:
    d = Diagram("02-capture", 1320, "1 · Capture: the collector",
                "A root process reads four kernel sources, drops what you said not to watch, masks secrets and sends "
                "one JSON line per event. Only Hostwatch's own signed code may connect.", "capture")
    d.text(48, 150, "SOURCES", 11.5, "capture-ink", 700)
    src = [
        ("Endpoint Security", ["Launches, exits and file opens, with the full command line and the parent."], "ESSource.swift"),
        ("Packet tap", ["DNS answers and connection starts: the name behind every address."], "pktap, AgentNet.swift"),
        ("Connection statistics", ["Every TCP and UDP flow with its process and bytes. nettop as a fallback."], "NetStats.swift"),
        ("libproc", ["The socket list and the busiest processes, for what the others miss."], "AgentSystem.swift"),
    ]
    y = 166
    sb = []
    for t, lines, code in src:
        b = d.card(48, y, 300, "capture", t, lines, code, h=120)
        sb.append(b)
        y += b[3] + 16

    d.text(428, 150, "IN THE COLLECTOR · ROOT", 11.5, "capture-ink", 700)
    mid = [
        ("One event", ["Each source's record becomes the same shape: kind, process, parent, target, arguments."], "AgentEvent"),
        ("Not watched", ["Your lines and an app card's switch drop it here. Sensitive places and threat-list hits are never hidden."], "Agent.isExcluded, files-of:"),
        ("Secrets masked", ["Tokens, keys and passwords in command lines are replaced before anything leaves the collector."], "Secrets.mask"),
        ("A JSON line", ["One compact line per event, written the same way every time."], "JValue.write"),
    ]
    y = 166
    mb = []
    for t, lines, code in mid:
        b = d.card(428, y, 380, "capture", t, lines, code, h=120)
        mb.append(b)
        y += b[3] + 16
    bus = 388
    for b in sb:
        d.add(f'<path d="M{b[0] + b[2] + 2},{b[1] + b[3] / 2} H{bus}" class="line" stroke-width="1.8" fill="none"/>')
    d.add(f'<path d="M{bus},{sb[0][1] + sb[0][3] / 2} V{sb[-1][1] + sb[-1][3] / 2}" class="line" stroke-width="1.8" fill="none"/>')
    d.arrow([(bus, mb[0][1] + mb[0][3] / 2), (mb[0][0] - 2, mb[0][1] + mb[0][3] / 2)])
    for a, b in zip(mb, mb[1:]):
        d.arrow([(a[0] + a[2] / 2, a[1] + a[3] + 1), (b[0] + b[2] / 2, b[1] - 2)])

    d.text(888, 150, "TO THE APP", 11.5, "capture-ink", 700)
    sock = d.card(888, 166, 384, "capture", "Unix socket",
                  ["Accepts only Hostwatch: the client's audit token and its designated requirement are checked."],
                  "CollectorSocket.swift", h=120)
    last = mb[-1]
    d.arrow([(last[0] + last[2] + 2, last[1] + last[3] / 2), (860, last[1] + last[3] / 2), (860, sock[1] + 60), (sock[0] - 2, sock[1] + 60)])
    live = d.card(888, 336, 180, "intake", "Live pipeline", ["The window, patterns, stories."], "HUDModel", h=130)
    hist = d.card(1092, 336, 180, "act", "History", ["Its own connection, so pausing the list never loses a line."], "HistoryRecorder", h=130)
    d.arrow([(980, sock[1] + sock[3] + 1), (980, 334)])
    d.arrow([(1182, sock[1] + sock[3] + 1), (1182, 334)])
    d.card(888, 492, 384, "plain", "Also on the socket",
           ["• Held launches and opens: guard_ask", "• Held connections: fw_ask", "• Busiest processes, network map, sensor health"],
           None, h=120)
    return d


# MARK: - 3. Intake

def intake() -> Diagram:
    d = Diagram("03-intake", 1320, "2 · Intake: from a line to a signature",
                "The app reads each line. Questions and reports go to their owners at once, even while the list is paused. "
                "An event is parsed, filtered and given its signature: who did what.", "intake")
    line = d.card(48, 150, 250, "intake", "A line arrives", ["JSON, possibly split across reads: buffered until its newline."], "HUDModel.consumeLines", h=128)
    d.text(48, 340, "CONTROL LINES, BY THEIR FIRST KEY", 11.5, "intake-ink", 700)
    ctl = [("fw_ask", "Firewall question"), ("guard_*", "Protection and packages"), ("top", "Busiest processes"),
           ("netmap", "Network map"), ("sensor", "Collector health"), ("restarting", "Planned restart")]
    y = 356
    for key, what in ctl:
        w = d.pill(48, y, key, "plain", mono=True)
        d.text(48 + w + 10, y + 16.5, what, 12.5, "muted")
        y += 32
    d.arrow([(110, line[1] + line[3] + 1), (110, 322)], "control", label_at=(150, 306))

    steps = [
        ("Parse", ["An ActivityEvent: kind, pid, parent, program, target, arguments, host."], "ActivityEvent.parse"),
        ("Filter", ["Not watched lines again, and an app's muted connections unless a threat list knows the place."], "rules.excludes, mutesConnection"),
        ("Signature", ["The pattern it belongs to, and a first local risk opinion."], "SignatureBuilder.signature"),
    ]
    x = 352
    prev = line
    sb = []
    for i, (t, lines, code) in enumerate(steps):
        b = d.card(x, 150, 270, "intake", t, lines, code, h=128)
        d.arrow([(prev[0] + prev[2] + 2, 214), (b[0] - 2, 214)], "event" if i == 0 else None)
        sb.append(b)
        prev = b
        x += 270 + 36

    d.text(352, 318, "A SIGNATURE IS  kind | process | pattern", 11.5, "pattern-ink", 700)
    kinds = [
        ("Launch", "parent → program", "Microsoft Excel → /usr/bin/osascript"),
        ("Connection", "process → protocol, place, port", "Slack → TCP internet:443"),
        ("File", "process → mode, folder or file", "rg → r ~/Documents/work/src/*"),
    ]
    y = 334
    for k, shape, ex in kinds:
        d.card(352, y, 470, "pattern", k, [shape, "`" + ex + "`"], None, h=86)
        y += 100
    d.text(852, 318, "WHAT SHAPES IT", 11.5, "pattern-ink", 700)
    d.card(852, 334, 420, "pattern", "What a pattern must name", [
        "• Interpreters and shells name the script, the folder or the destination, never just the program.",
        "• Tools name who is behind them: node via Cursor, zsh via Claude Code.",
        "• No pattern covers a whole area such as ~/* or /tmp/*.",
        "• A label ending in ] marks a sensitive place: r ~/.ssh/*  [SSH keys].",
    ], "isLolbin, withWho, isTooWide", h=200)
    d.card(852, 550, 420, "pattern", "First risk opinion", [
        "• routine: a system program started by another, scratch writes",
        "• high: run from a download or temp folder, an app starting a shell",
        "• Code signing adjusts it: a swapped binary raises it",
    ], "PatternRisk, withSigning", h=130)
    return d


# MARK: - 4. Patterns

def patterns() -> Diagram:
    d = Diagram("04-patterns", 1320, "3 · Pattern: decided once",
                "A pattern is the unit of decision. The first event of a pattern creates it, later ones count. Who decided "
                "is kept, and a weaker source never overrides a stronger one.", "pattern")
    ev = d.card(48, 150, 240, "intake", "Event with a signature", ["kind | process | pattern, risk, reason"], "SignatureStore.observe", h=118)
    known = d.card(360, 150, 400, "pattern", "Seen before", [
        "• Count and last seen go up.",
        "• Risk only rises. A rise reopens a Safe that was automatic.",
    ], None, h=118, tag="most events")
    d.arrow([(ev[0] + ev[2] + 2, 190), (known[0] - 2, 190)], "known key")
    new = d.card(360, 300, 400, "pattern", "First time", [
        "• Routine risk: Safe at once, decided automatically",
        "• Otherwise New, worth a look",
        "• The same pattern without who carries its decision over (ADR 0019)",
        "• A learned rule that covers it decides now",
    ], None, h=170)
    d.arrow([(164, ev[1] + ev[3] + 1), (164, 384), (new[0] - 2, 384)], "new key", label_at=(250, 377))

    d.text(830, 140, "WHO DECIDES · STRONGEST FIRST", 11.5, "pattern-ink", 700)
    ladder = [
        ("You", "A mark in Patterns or Needs You, an answer to a question, Classify with AI applied by you.", "you"),
        ("Your rules", "Rules you wrote or accepted: Safe, Suspicious or Dangerous by program, place or signer.", "rule"),
        ("AI", "Claude or the on-device model suggests. By itself it may mark Safe only plain reads of an exact project folder.", "claude, on-device"),
        ("Baseline", "Trust learned from code signatures: what a signed app normally does.", "baseline"),
        ("Automatic", "Routine patterns: macOS's own programs doing macOS's own work.", "auto"),
    ]
    y = ladder_top = 156
    for i, (who, what, src) in enumerate(ladder):
        b = d.card(830, y, 442, "pattern", f"{i + 1}. {who}", [what], f"source: {src}", h=96)
        y += b[3] + 10
    d.add(f'<path d="M812,{ladder_top + 20} V{y - 30}" class="line" stroke-width="1.8" fill="none"/>')
    d.arrow([(new[0] + new[2] + 2, 384), (810, 384)], "New")
    for yy in (ladder_top + 20, y - 30):
        d.arrow([(812, yy), (826, yy)])

    d.text(48, 512, "STATUS", 11.5, "pattern-ink", 700)
    x = 48
    for label, p in [("New", "plain"), ("Safe", "act"), ("Suspicious", "signal"), ("Dangerous", "story")]:
        x += d.pill(x, 526, label, p) + 10
    d.card(48, 572, 712, "story", "Guard rails", [
        "• Interpreters, shells and system tools that run any code are never trusted broadly. A Safe rule for them is refused.",
        "• A swapped or quarantined binary reopens its Safe patterns. Nothing lowers risk by itself.",
        "• A fired story reopens every pattern it used, whoever marked it Safe.",
        "• A pattern's text is its identity: changing how patterns are built needs a regroup.",
    ], "aiSafeRefusal, raise, SignatureStore.regroup", h=150)
    return d


# MARK: - 5. Signals and stories

def stories() -> Diagram:
    d = Diagram("05-stories", 1320, "4 + 5 · Signals and stories",
                "Each event is checked for signs. Signs from the same process tree are linked into a story, scored, and "
                "fired only when two different events agree, or a malware list is sure.", "story")
    d.text(48, 150, "SIGNALS ON EACH EVENT", 11.5, "signal-ink", 700)
    sig = [
        ("Connections", ["• New domain for this Mac", "• Beaconing: regular calls home", "• A raw IP with no name", "• Threat lists: known bad or listed"], "DomainRegistry, NetSignals, ThreatIntel.check"),
        ("Launches", ["• An untrusted program's SHA-256 against the malware file lists", "• Which coding-agent session it belongs to"], "ThreatIntel.checkLaunch, AgentSessions"),
    ]
    y = 166
    sb = []
    for t, lines, code in sig:
        b = d.card(48, y, 330, "signal", t, lines, code, h=150)
        sb.append(b)
        y += b[3] + 16

    link = d.card(430, 166, 360, "story", "Linked into a story", [
        "A step joins the story of the same process tree when it is close enough:",
        "• same process: 2 min",
        "• its launch or lineage: 10 min",
        "• a script it wrote: 3 min",
        "• the same new destination: 30 min",
        "• a login item and what it starts: 30 days",
    ], "StoryEngine.ingest, related", h=230)
    for b in sb:
        d.arrow([(b[0] + b[2] + 2, b[1] + b[3] / 2), (link[0] - 2, link[1] + 115)])

    d.text(430, 430, "STAGES AND THEIR WEIGHT", 11.5, "story-ink", 700)
    weights = [
        ("1", "Download, System tool, Outbound connection, New device"),
        ("2", "Ran a downloaded file, New domain, Raw-IP connection"),
        ("3", "Quarantine removed, App spawned shell, Encoded command, Credential access, Unsigned download ran, Beaconing, On a blocklist"),
        ("4", "Autostart write, Port scan, Router changed, Large upload"),
        ("5–6", "Binary replaced, Install script contained"),
        ("8", "Known malware, Malicious package"),
    ]
    y = 446
    for wgt, names in weights:
        lines = wrap(names, 300, 12.5)
        hh = 12 + 18 * len(lines)
        d.add(f'<rect x="430" y="{y}" width="360" height="{hh}" rx="8" class="tint story-tint"/>')
        d.text(452, y + 19, wgt, 13, "story-ink", 700, anchor="middle")
        for i, l in enumerate(lines):
            d.text(478, y + 19 + 18 * i, l, 12.5, "muted")
        y += hh + 6
    d.note_bottom(y)

    verdict = d.card(850, 166, 422, "story", "Does it fire?", [
        "• Two signs from two different events. A malware tracker's match stands alone.",
        "• From an app or the background: score 5 or more, with a strong sign or an app starting a shell.",
        "• From your terminal or editor: score 6 or more, with a strong sign.",
    ], "StoryEngine.verdict", h=196)
    d.arrow([(link[0] + link[2] + 2, link[1] + 100), (verdict[0] - 2, link[1] + 100)], "score")
    sev = d.card(850, 386, 422, "story", "How bad", [
        "• Dangerous: known malware, score 8 or more, or autostart with a connection, a downloaded run with autostart, quarantine removed with a downloaded run.",
        "• Suspicious: everything else that fired.",
    ], None, h=150)
    d.arrow([(1061, verdict[1] + verdict[3] + 1), (1061, sev[1] - 2)])
    d.card(850, 556, 422, "plain", "Raised straight away", [
        "The network map, malicious packages, contained install scripts and a list that fails to update make a story of one step.",
    ], "StoryEngine.raise", h=118)
    return d


# MARK: - 6. Act and record

def act() -> Diagram:
    d = Diagram("06-act", 1320, "6 · Act and record",
                "What happens once an event is judged. Holds act on the live process, the firewall and protection act on "
                "the connection or the file, and every event is kept.", "act")
    src = d.card(48, 150, 260, "story", "Judged event", ["Its pattern's status and the story stages it added."], "stages, status", h=120)
    acts = [
        ("Hold", ["Freezes your own process (SIGSTOP) on a strong sign or a new high-risk launch, until you allow or kill it. Safe patterns are never held."], "Hold.consider"),
        ("Protection", ["Launches and protected files: Watch rehearses, Ask and Strict stop it in Endpoint Security."], "ProtectionMonitor.consider"),
        ("Firewall", ["Watch says what it would do. Ask and Strict stop it in the relay, threat lists included."], "FirewallMonitor.observe"),
        ("Story fired", ["Its patterns reopen, a sound plays, and it appears in Stories."], "stories.onFired"),
    ]
    y = 150
    ab = []
    for t, lines, code in acts:
        b = d.card(380, y, 420, "act", t, lines, code, h=118)
        ab.append(b)
        y += b[3] + 14
    for b in ab:
        d.arrow([(src[0] + src[2] + 2, 210), (350, 210), (350, b[1] + 59), (b[0] - 2, b[1] + 59)])

    d.text(860, 140, "SHOWN AND KEPT · EVERY EVENT", 11.5, "act-ink", 700)
    d.arrow([(178, src[1] - 2), (178, 118), (838, 118), (838, 210), (858, 210)], "every event", label_at=(508, 111))
    shown = [
        ("act", "On screen", ["Events list, HUD and Needs You, refreshed in batches so a burst costs one redraw."], "flushUI"),
        ("act", "Notifications", ["Only what needs you: protection stopped, a package, a list that fails to update."], "CriticalAlerts"),
        ("act", "History", ["Every line, from its own connection to the collector. Compressed as written, append-only, sealed. Time Travel reads it back."], "HistoryRecorder, Vault"),
        ("pattern", "Decision log", ["Every decision you made, with its time: answers, marks, rules, modes."], "DecisionLog"),
        ("plain", "AI, when you ask", ["Ask AI and the read-only MCP server see masked events, patterns and stories."], "AskAI, MCPServer"),
    ]
    y = 150
    for p, t, lines, code in shown:
        b = d.card(860, y, 412, p, t, lines, code, h=104)
        y += b[3] + 12
    return d


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for make in (overview, capture, intake, patterns, stories, act):
        d = make()
        (OUT / f"{d.name}.svg").write_text(d.svg())
        print(f"wrote docs/pipeline/{d.name}.svg")


if __name__ == "__main__":
    main()
