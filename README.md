<p align="center">
  <a href="https://github.com/everythings-gonna-be-alright/Hostwatch/releases/latest"><img src="https://img.shields.io/github/v/release/everythings-gonna-be-alright/Hostwatch" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/status-prototype-yellow" alt="Status: prototype">
  <img src="https://img.shields.io/badge/license-PolyForm%20Shield-blue" alt="PolyForm Shield license">
  <a href="https://vshymanskyy.github.io/StandWithUkraine/"><img src="https://raw.githubusercontent.com/vshymanskyy/StandWithUkraine/main/badges/StandWithUkraine.svg" alt="Stand With Ukraine"></a>
</p>

<p align="center">
  <a href="https://hostwatch.tech/"><b>Website</b></a> ·
  <a href="#install"><b>Install</b></a> ·
  <a href="#what-it-does">Features</a> ·
  <a href="#whats-new">What's new</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="https://hostwatch.tech/docs/"><b>Docs</b></a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/everythings-gonna-be-alright/hostwatch-media/main/readme/hero-light.jpg">
    <img src="https://raw.githubusercontent.com/everythings-gonna-be-alright/hostwatch-media/main/readme/hero-dark.jpg" width="100%" alt="Hostwatch: intrusion detection that understands your Mac. Learns what's normal, flags what isn't, tells you the story and asks you about the rest. Beside it, the main window with every program that ran, opened a file or connected. Above it, the live HUD with a story about DiskTonic, and a question: node wants to connect to registry.npmjs.org, with what the AI thinks, Block or Allow.">
  </picture>
</p>

<p align="center"><sub>The pictures show made-up demo data.</sub></p>

---

## Why

Attacks now come through code you trust. In 2026 one poisoned editor extension cost
[GitHub](https://techcrunch.com/2026/05/20/github-says-hackers-stole-data-from-thousands-of-internal-repositories/)
3,800 repositories. A compromised npm package exposed
[Grafana Labs](https://grafana.com/blog/grafana-labs-security-update-latest-on-tanstack-npm-supply-chain-ransomware-incident/).
A fake job interview cost [Binance](https://www.bleepingcomputer.com/news/security/binance-says-fake-job-interview-led-to-63-billion-crypto-heist/)
$6.3 billion.

Hostwatch watches what runs, what it touches and where it connects. Small signs become one story. It never deletes
anything.

## What it does

- 👀 **See** – live activity, every running process, and Time Travel back through history.
- 🧠 **Learn** – a learning day, then only the unusual reaches you.
- 🚨 **Spot** – stories that link small signs, a network map, known threats.
- 🛡️ **Stop** – package guard, launch and file protection, firewall, Claude Code guard.
- ✨ **Ask AI** – Claude or Apple's on-device model explains anything. You decide.

Every protection has *Watch*, *Ask* and *Strict*. The package guard is on from the start, launch and file protection
start in *Watch*, and the firewall is off until you turn it on. [All features](https://hostwatch.tech/docs/features.html)

## What's new

**0.30.0** (0.30.1: memory stays low)
- 💬 **Agentic UI** – an assistant on every page, typed or spoken, with Claude, Apple's on-device model or your own server. Blip is its face. [The release post](https://hostwatch.tech/blog/agentic-ui.html).
- 🤖 **Agents** – what your coding agents do, change and need, with a live trace, review and pause.
- 🧩 **Pattern Composer** – say what work you do and approve its patterns at once. It learns from your past answers.
- 🔔 **Fewer, clearer questions** – one command asks once, each says what it is about, and new stories, ports and knocks notify you.
- 🗺️ **What a process does, as a map** – who started it, what it ran, opened and connected to, and where its CPU and memory go.
- ☁️ **Any cloud model** – Codex, Gemini or an API instead of Claude, and a redesigned Settings.

**0.28.0** (0.28.1: clearer Light Mode)
- 🃏 **Question pop-ups in a deck** – one split card each, a burst stepped through with ⌘[ and ⌘].
- 💬 **Claude's advice is one card**, and Ask AI about a story reads the whole story.
- 🎯 **Fewer false alarms** – GitHub downloads, page loads in a browser, `npm run` in install scripts, the iOS Simulator.
- 🔕 **Quieter AI notices** – a card, one line or nothing.

Earlier versions: [changelog](CHANGELOG.md).

## Install

1. Download the zip from [Releases](https://github.com/everythings-gonna-be-alright/Hostwatch/releases) and move
   `Hostwatch.app` to `/Applications`.
2. Open it and turn on **Full Disk Access**.
3. Enter your administrator password once. Done.

macOS 26 or later. Signed and notarized by Apple.

## How it works

```
┌──────────────────────────────────┐                    ┌───────────────────────────────────────┐
│  Collector  (root, background)   │                    │  Hostwatch.app  (you)                 │
│                                  │                    │                                       │
│  Endpoint Security  processes,   │  activity ───────► │  learns patterns, keeps the baseline, │
│                     files, holds │                    │  connects stories, records history    │
│  tcpdump       DNS answers       │                    │                                       │
│  NetworkStats  every connection  │                    │                                       │
│                                  │                    │  HUD · window · Time Travel           │
│  firewall relay (pf)             │ ◄─── allow / stop  │  Ask AI · MCP for Claude Code         │
│                                  │                    │                                       │
│  Watch Closely recorder          │  profile ────────► │  Watch Closely window                 │
└──────────────────────────────────┘                    └───────────────────────────────────────┘
                              one Unix socket, Hostwatch's own code only
```

The collector watches. The app decides. What you protect waits for the app's answer.

## Privacy

- Everything stays on your Mac, encrypted.
- Only these leave it: the AI you choose, the update check, threat and package lists (downloads only), the
  firewall's self-check, and an opt-in package age check.
- Passwords and tokens are masked before anything is recorded.
- The firewall never decrypts traffic.

[Privacy, security and limits](https://hostwatch.tech/docs/privacy-security-and-limits.html)

## Limitations

- A working prototype, not a commercial product.
- The firewall doesn't cover programs running as root, or VMs with bridged or NAT networking.
- Containers are judged by destination only.

[Threat model](https://hostwatch.tech/docs/threat-model.html)

## Development

Build and test: [For developers](docs/reference/07-for-developers.md). Contributing: [rules](CONTRIBUTING.md), [governance](GOVERNANCE.md), [code of conduct](CODE_OF_CONDUCT.md).

## License

**Free for everyone, at home and at work**, under the [PolyForm Shield License 1.0.0](LICENSE). The one limit: don't use
it to build a competing product.

[Hostwatch Voice](voice/README.md), the assistant's speech to text, is a separate program under the GPL 3.0, built with
[tinyasr](https://github.com/dkaraush/tinyasr).

Like most free software, it comes **as is, without a warranty**: we put a lot of care into it, but we can't take
responsibility for what happens on your Mac. [More](https://hostwatch.tech/docs/privacy-security-and-limits.html#no-warranty).

Server and cloud editions for companies are coming:
[contact@hostwatch.tech](mailto:contact@hostwatch.tech?subject=Hostwatch%20Server%20or%20Cloud).
Versions up to 0.11.1 stay under MIT.
