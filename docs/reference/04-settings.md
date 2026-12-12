## Settings

Open Settings with ⌘,. It has one pane per area. Every control is listed below with its default.

### Settings: General

This pane covers startup, agents in the menu bar, the collector, permissions, updates and resetting Hostwatch.

- **Startup:** *Open Hostwatch at login* is off by default. It uses macOS's login item for the app, so Hostwatch is
  listed in System Settings ▸ General ▸ Login Items, where you can also remove it. If macOS asks for approval first,
  the setting says so, with **Open Login Items…**. Together with *Start collector when Hostwatch opens*, watching starts
  at login, with no password: the collector is a background service.
- **Agents:** *Show agents in the menu bar menu* is off by default. When on, the
  [menu](02-everyday-use.md#menu-bar-icon) lists each running agent, with *Pause* and *Stop…*.
- **Collector:** the status, and *Start…* or *Remove…*. The collector runs as a **background service**. The pane
  also shows its log (`/var/log/hostwatch-collector.log`).
- **The first start:** macOS asks for your password once. It lists the collector under System Settings ▸ General ▸
  Login Items ▸ *Allow in the Background*, where you approve it once if asked. From then on macOS starts it at boot,
  as root, and Hostwatch connects to it: no password at launch.
- **Remove…:** unregisters it (your password again), for example before uninstalling. *Register the collector when
  Hostwatch opens* is on by default.
- **One collector per Mac:** it belongs to the copy of Hostwatch that registered it last. Open another copy and it
  takes the collector over by itself, with macOS's password prompt and no alarm. While the other copy is still open,
  the window asks instead, with **Use This Copy**, and takes over once that copy quits.
- **Permissions:** shows your Full Disk Access status, with an **Open Settings…** button, and *Data on disk*: whether
  Hostwatch's files are encrypted and where the key is kept (see
  [Encryption at rest](06-privacy-security-and-limits.md#encryption-at-rest)).
- **Updates:** shows the version you run. *Check for updates automatically* is on by default and checks once a day.
  Use **Check Now** / **Open Release Page** to check by hand or see the release.
- **Reset:** *Reset Hostwatch…* asks what to erase: learned data, settings and history. All three are ticked by
  default. Full Disk Access stays granted. See [Reset Hostwatch](06-privacy-security-and-limits.md#reset-hostwatch).

### Settings: Notifications

Every macOS notification Hostwatch sends, each with its own switch. All are on by default.

- **Allow notifications:** one switch for all of them. Off, none is sent. Stories, the red dot and everything recorded
  stay the same.
- **New stories:** a story first appears. Click it to open the story.
- **Attempts to reach this Mac:** a device scans this Mac's ports, a new device reaches it, or anyone tries on a
  network you don't trust. Click it to open its story.
- **New open ports:** a program starts listening on a port other devices can reach. Click it to open the network map.
- **Dangerous packages:** a malicious package in a project, or an install script that tried something it shouldn't.
- **Protection stops:** the collector or the network filter stopped, or Hostwatch was ended without you quitting it.
- **Lists that can't be updated:** a threat list or malicious-package list failed to download (see Features, *When a
  list stops updating*).
- **Play Hostwatch's own sounds:** on by default. The sound for a new story, and for a question that waits for you.

macOS asks once whether Hostwatch may send notifications. If you said no, the pane says so, with **Open System
Settings…**. Questions always show, since a program waits for your answer. Urgent security notices are in *General*, and
the AI's notices in *AI*.

#### When protection stops

- **Hostwatch isn't watching:** comes the moment the connection to the collector drops, although you started it and
  didn't stop or remove it. It comes even if something else stopped the collector and macOS starts it again seconds
  later, and it says when. After launch it waits half a minute, while the service comes up. After an update the
  collector says it restarts as the new version: that second isn't news, unless it isn't back within 20 seconds.
- **The network filter stopped:** comes when the filter stops by itself while the Network Firewall is in Ask or
  Strict, not when you choose Watch or Off.
- **One notification per problem:** it stays in Notification Center as a record, even when the problem lasted
  seconds. A click opens where to fix it: Settings ▸ General, or Network Firewall.
- **With or without the switch:** while either problem lasts, the menu bar icon has a red dot and the main window a
  banner with the way to fix it.

### Settings: HUD

The HUD is Hostwatch's on-screen overlay. This pane sets what it shows and how it looks.

- **Show HUD:** turns it on or off. It is off by default. Shortcut: ⌃⌥⌘H.
- **Click-through:** off by default.
- **Show CPU, memory, network and events per second:** on by default.
- **Background:** choose Glass, Clear Glass or Solid. Preview tiles show each one. With Reduce Transparency on, glass
  shows as Solid.
- **Contrast:** goes from Lighter to Darker, at 0.45 by default. A warning appears below 0.25.
- **Appearance:** text size is Small, Medium (default), Large or Extra Large. You can also reset the size and position,
  which returns the HUD to 24 rows × 360 pt.

### Settings: Detection

This pane decides how Hostwatch reacts to suspicious and unusual activity.

- **Hold:** *Hold suspicious processes* is off by default. When you don't answer within 60 s, the process is either
  resumed (the default) or killed. You pick which.
- **Baseline:** *Trust new apps from developers you trust*.
- **Heavy processes:** *Highlight heavy processes in Events* marks processes that use a lot of resources. You set the
  limits:
  - CPU: 25%, 50% (default), 100% or 200%.
  - Memory: 500 MB, 1 GB (default), 2 GB or 4 GB.
- **Baselines:** Update Baseline, Show in Rules.
- **Known threats:** *Check against known threats* is on by default. The pane shows counts per list. It also holds the
  **ThreatFox and MalwareBazaar** key, with Add Key… / Replace Key… / Remove Key.
- **Exploited macOS vulnerabilities:** *Watch for exploited macOS vulnerabilities* is on by default.

### Firewall settings

The firewall is set in *Protection*, next to launch and file protection, not in Settings. See
[Launch and file protection](03-features.md#launch-and-file-protection-protection) and
[Firewall](03-features.md#firewall).

### Settings: AI

This pane controls how Hostwatch uses AI and how Claude Code can work with it.

- **Classifying new patterns and Ask AI:** choose the engine: hybrid (the default), the local model or Claude. The
  pane also shows the local model's status and the Claude Code command.
- **Assistant:** on by default. Off removes it from the app: the field, the button, the menu items and the shortcut.
  Choose who answers: Claude (recommended), the on-device model or your server. See [Assistant](03-features.md#assistant).
- **Local model:** Apple On-Device (*General* or *Content Tagging*) or a custom OpenAI-compatible server, with its
  address, model, API key and a *Test* button.
- **Agents:** *Plain words for agent commands*, a short sentence under each command in the agent graph and timeline.
  On by default with Apple's model or a server on this Mac. With a server elsewhere it starts off, as the commands
  would be sent there.
- **Strong model:** who answers when the engine includes it. Claude Code (Haiku by default, or Sonnet, Opus or its
  own default), Codex, Gemini CLI, the OpenAI API, the Google Gemini API or another OpenAI-compatible server. Each has
  its model, an API key where it needs one, and *Test*.
- **Suggestions:** *Suggest for new patterns automatically* and *Accept AI suggestions without asking*.
- **Protection:** *Check new launches, file access and connections with AI first*. Then how its notices at the top
  right show: *Cards* (one for each check, the default), *One line* (every check in one small line, each outcome as a
  line for a moment) or *Off*. *Show them for* picks the kinds: launches, files, connections. Only the notices
  change: the checks still run, and the Decision Log keeps what the AI let go on.
- **Claude Code guard:** turn it on or off, see the hook fragment, and read the log. See
  [Claude Code guard](03-features.md#claude-code-guard).
- **Use with Claude Code:** *Allow Claude Code to read Hostwatch data (MCP)*, with its token. The token is shown only
  once. See [MCP server](03-features.md#mcp-server).
- **Claude usage:** the tokens and cost Hostwatch has used, all-time. The tooltip breaks them down per feature. A Reset
  button clears the count.

### Settings: History

This pane controls the activity history. See [Activity history](#activity-history).

- **Record activity history:** turns recording on or off.
- **What isn't watched:** *Leave out of history what isn't watched*.
- **Size limit:** 5 GB by default, or Custom….
- **Location:** where the history is kept.
- **Clearing:** you can clear the history from here.

### What isn't watched

Exclusions moved to Protection, next to the rules they sit beside: a switch on an app's Files and Network cards,
**Not watched** in each page's Global rules, and **Programs not watched** on the Overview. Your lines kept their
meaning. See [Not watched](03-features.md#not-watched).

They are saved with your settings, in `~/Library/Preferences/tech.hostwatch.app.plist`.

### Activity history

Hostwatch writes all activity to disk, so you can look back at it later. The history lives in
`~/Library/Logs/Hostwatch/History` by default: `activity-*` files for events, `metrics-*` for resource samples and
`processes-*` for process lists. The files are compressed and encrypted as they are written.

You control it in *Settings ▸ History*:

- **On/off:** turn recording on or off.
- **Maximum size:** 500 MB … 50 GB, or Custom….
- **Location:** with **Show in Finder**.
- **Clear History…:** erases it.

The activity window footer shows how much space it uses now.

#### What gets recorded

Everything, unless you say otherwise.

- **Leave out of history what isn't watched** is off by default, so everything is recorded. Turn it on to record
  only what Hostwatch watches.
- The history is not limited by the overlay's display rate.
- It keeps recording while the overlay is paused or a kind is hidden.

#### Maximum size of the history

The default is **5 GB**. It caps the space all history files take on disk together, activity, resource samples and
process lists alike.

- Files are compressed, so the cap holds far more history than its size in plain text.
- When the total would go over the cap, the oldest day goes first: its activity, then its samples and process lists.
- Today's files and the file being written are never deleted.

#### Crash safety

If the app crashes, at most the last second of history is lost. The next launch recovers what was written. After a
kernel panic or power loss, the last few seconds can be lost. New activity shows up in Time Travel within about 30
seconds.

#### Exporting the history

The history files are encrypted, so `zcat` and `grep` can't read them. Export them as plain JSON lines, one event per
line, from Terminal.

```bash
/Applications/Hostwatch.app/Contents/MacOS/Hostwatch --export-history > history.jsonl
/Applications/Hostwatch.app/Contents/MacOS/Hostwatch --export-history | jq -c 'select(.kind=="net")' | tail
```

Without an argument it exports the whole history folder. You can also pass one file or another folder. Each event looks
like this:

```
{"kind":"net","time":"20:25:36","pid":812,"ppid":1,"name":"curl","proc":"/usr/bin/curl","target":"140.82.112.3:443","extra":"TCP","ts":"2026-10-31T20:25:36.385+02:00"}
```
