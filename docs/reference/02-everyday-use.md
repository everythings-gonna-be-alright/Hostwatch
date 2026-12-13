## Everyday use

Most days Hostwatch needs only a glance. This chapter shows where everything is and how to look closer: the menu bar
icon, the HUD, the window, Running Now, Agents and Time Travel.

### Controls at a glance

- **[Menu bar icon](#menu-bar-icon).** A quick glance and quick actions: the status, pausing protection, opening a tab.
- **[HUD](#hud).** A compact overlay that shows activity as it happens, on top of other windows.
- **[Window tabs](#window-tabs).** Events, Patterns, Protection, Stories and Network.
- **[Running Now](#running-now).** Every process running at this moment, like Activity Monitor.
- **[Agents](#agents).** What each coding agent was asked, thought and did, and what the Mac saw it do.
- **[Time Travel](#time-travel).** Go back to any recorded moment and see what happened.
- **[Assistant](03-features.md#assistant).** The field that floats over every page. Ask about this Mac in your own words, or say
  what to open.
- **[Right-click a row](#right-click-a-row).** Ask AI, see who started it, mark it or hide it.

The shortcuts you'll use most:

| Shortcut | What it does |
|----------|--------------|
| ⌃⌥⌘H | Show the HUD. This one works from any app. |
| ⌘1 to ⌘5 | Events, Patterns, Protection, Stories, Network |
| ⌥⌘R | Running Now |
| ⌥⌘G | Agents |
| ⌥⌘A | Assistant. ⇧⌥⌘A fills the window with it. |
| ⌥⌘S | Speak to the assistant. Again to stop and keep the words. |
| ⌥⌘T | Time Travel. ⌘[ and ⌘] step earlier and later. |
| ⌥⌘P | Pause the list |
| ⌘K | Clear the list |
| ⌘F | Find |
| ⌘↩ | Ask AI about the selection |
| ⌥⌘W | Watch the selected process closely |
| ⌥⌘L | Show the launch chain |
| ⇧⌘P | Pattern Composer |
| ⇧⌘E | Export events |
| ⌘, | Settings |

> [!NOTE]
> Pausing the list never pauses detection. *Pause List*, the pause button in the window and the HUD's pause button
> stop the list scrolling so you can read it. Patterns, stories, threat lists, holds and protection go on, and what
> arrived meanwhile appears when the list resumes. To stop protection itself, use *Pause Protection*, which always
> ends by itself.

#### Menu bar icon

The icon is the app icon's list mark, tinted like your other menu bar icons. It is for a quick glance and quick
actions.

- **Status line:** Live, Starting… or Collector off, then whether you're protected (*Protecting*, *Rehearsing*,
  *Paused until 14:20* or *Protection is off*), plus the number of open stories and high-risk patterns.
- **Extra lines, only when they apply:**
  - *N processes held — Review…*
  - *N known-bad matches this week…*
  - *A macOS update fixes N exploited flaws…* (or *N exploited macOS flaws since your last update…*)
  - *Claude Code guard was removed — Restore*
  - *Claude Code: N actions blocked today…*
  - *Learning this Mac · 14 h left · 812 learned*
  - *<version> Available…*
- **Agents,** while some run and *Settings ▸ General ▸ Show agents in the menu bar menu* is on (off by default): each
  with its state, how long, and what needs a look. *Done in 14 min, waiting for you for 3 min · 1 thing needs a look.*
  Its submenu has *Open Session*, *Show Changes*, *Pause* and *Stop…*. Six show, *All 9 Sessions…* opens the rest.
- **Actions:**
  - **Start Collector…** (shown when the collector is off)
  - **Open Hostwatch** (⌘O)
  - **Ask Hostwatch…**, the [assistant](03-features.md#assistant), unless it is off
  - **Stories**, **Patterns**, **Rules** and **Network**, which open those tabs (no counters: the tabs badge what
    needs you).
  - **Pause Protection ▸ 15 Minutes / 1 Hour / Until Tomorrow**, or **Resume Protection** while paused. Hostwatch
    asks first, and a pause always ends by itself.
  - **Show HUD** (⌃⌥⌘H). This shortcut works from any app.
  - Hold Suspicious Processes
  - **Settings…** (⌘,)
  - **Quit** (⌘Q)

#### App menus

The app's menus are available while a Hostwatch window is open.

| Menu | Commands |
|------|----------|
| *File* | Export Events… (⇧⌘E: the list, or the selected events, as JSON lines), Close Window (⌘W) |
| *Edit* | Undo, Redo, Cut, Copy, Paste, Select All, Find (⌘F) |
| *View* | Events ⌘1 · Patterns ⌘2 · Protection ⌘3 · Stories ⌘4 · Network ⌘5, Collapse Sidebar (⌃⌘S: to a rail of icons, on Patterns, Protection and Agents), Two-Line Rows (Patterns), Running Now (⌥⌘R), Agents (⌥⌘G), Agent View (⌥1 to ⌥4, Go to Needs a Look ⌥⌘N), Assistant (⌥⌘A), Assistant in Full Window (⇧⌥⌘A), **Show** (event kinds in Events, the pattern filter in Patterns), Show HUD, Enter Full Screen (⌃⌘F, Esc leaves) |
| *History* | Time Travel (⌥⌘T), Earlier (⌘[), Later (⌘]), Back to Now, Pause List (⌥⌘P), Clear List (⌘K) |
| *Selection* | Ask AI… (⌘↩), Watch Closely… (⌥⌘W), Show Launch Chain (⌥⌘L), Mark As ▸ Safe / Suspicious / Blocked / Unclassified, Pattern Composer… (⇧⌘P), Stop Watching… |
| *Protection* | Whether you're protected, Pause Protection ▸ 15 Minutes / 1 Hour / Until Tomorrow, Resume Protection, the mode of Launches, Files and Network, Hold Suspicious Processes, Start/Stop Collector, Protection Overview |
| *Window* | Hostwatch (⌘0), Held Processes |
| *Help* | **Hostwatch Help** (these docs), Welcome Guide, Threat Model and Coverage, Collector Log, Full Disk Access Settings |

#### Right-click a row

A right-click works on events, patterns and domains, and in the HUD while click-through is off.

Each item has a small icon. The menu offers:

- **Ask AI: Is This Dangerous?** and **Watch Closely**
- **Show Launch Chain**: who started the process, in its own window. One sentence says where it came from (a
  terminal, an app, an AI session, macOS itself). Then the chain reads top-down from launchd to the process, each
  step with its icon, pid and command line.
- **Reading the chain:** the step that decided the origin is marked, and each says how Hostwatch knows it: a recorded
  launch, the process list, or running now. It is rebuilt from what Hostwatch recorded, so it still works after every
  process in the chain has exited. *Copy* gives it as text, and Ask AI gets the same chain.
- Mark its pattern, or **Mark All … From This Process** (with *Clear Rule*). With several events selected, the menu
  marks all their patterns at once.
- **Don't Watch ▸** names things briefly, never by a full path. *Don't Watch “curl”* (by its path), *Don't Watch
  What “zsh” Starts*, *Don't Watch api.example.com*, *Don't Watch \*.example.com*, *Don't Watch Folder “Documents”*,
  or *Edit What Isn't Watched*.
- **Copy Detail**, **Copy Process Path**, **Reveal in Finder**.

#### Details panel

Double-click an event to open its details under the list, as in Running Now.

The panel shows four things:

- the facts: kind, time to the microsecond, pid, parent, who signed it, who decided its pattern and its risk
- what it is about: the command line, the destination with its network signals, or the file and how it was opened
- its pattern
- who started it, as a short launch-chain trail

Buttons: *Ask AI…*, *Launch Chain…*, *Watch Closely…*, *Reveal in Finder* and *Mark*. The panel follows the
selection, so the arrow keys walk through events. Escape or × closes it. In a history search, a double-click still
opens that moment.

#### Events toolbar

The toolbar holds the tab bar, Time Travel, Pause, **HUD** and search, in the same places on every tab.

The row under it starts with one filter per event kind (launches, connections, files: click one to hide that kind,
its tooltip has the count since launch), then Show and Group. Clear List (⌘K) is in the History menu and Settings
(⌘,) in the app menu. Process names read in the system font. Times, pids, paths and patterns stay monospaced.

### HUD

The HUD is a compact overlay that shows your Mac's activity as it happens, on top of other windows. It can be
click-through, so your clicks pass through it to the apps underneath.

Show it with ⌃⌥⌘H from any app, or with *Show HUD* in the menu bar icon's menu.

![The HUD: a story at the top, then one row per event with new domains and raw IP addresses marked, and one line of resources at the bottom.](../images/site/hud.webp)

#### What the HUD shows

From top to bottom: a header, what needs a look, the stream of events and one line of resources.

- **Header:** *Hostwatch · Live* (or *Paused* while the list is paused, *Collector off*), with Pause and Open
  Hostwatch (the window, not full screen) buttons while the HUD takes clicks. Drag the HUD by any spot that isn't a
  row or a button.
- **Needs a look:** only when something does. Flagged, threat-listed or stopped events of the last ten minutes, with
  why, and processes running heavy.
- **The stream:** one row per event, in words: *x.plist in ~/Library/Preferences*, *started by zsh*, or the
  destination of a connection, with how long ago (*now*, *12s*, *4m*). The same program doing the same kind of thing
  within a few seconds folds into one row with a count: *read 12 files in Shortcuts.app*. Anything with a badge keeps
  its own row.
- **Colour only for exceptions:** New and Suspicious rows have an orange bar and a coloured icon, dangerous,
  threat-listed or stopped ones red. Safe rows have no bar and a grey icon, so the exceptions stand out.
- **Resources:** one quiet line at the bottom, *CPU 15% · Memory 74% · Net 613 KB/s ↓ · Events 42/s*, coloured only
  when the CPU is busy or memory is under pressure. A narrow HUD leaves out the events.

The kind toggles only **hide** rows from view. Collecting, patterns, stories and history always get every kind.

#### Moving and resizing the HUD

While click-through is off, you can move and resize the HUD with the mouse. Click-through is off by default.

- **Move:** drag its header bar.
- **Resize:** drag the ◣ grip in its bottom-left corner. Width changes smoothly. Height snaps to whole rows. The
  top-right corner stays put.
- **Width or height only:** drag the HUD's left edge to change only the width, or its bottom edge to change only the
  height.

Position and size are remembered. The HUD starts at 24 rows × 360 pt.

#### System row

A line of CPU, memory, network and events per second sits at the bottom unless you turn it off (Settings ▸ HUD).

### Window tabs

The activity window has five tabs: Events ⌘1 · Patterns ⌘2 · Protection ⌘3 · Stories ⌘4 · Network ⌘5. Network covers
domains and the firewall.

![The Events tab: processes, files and connections, with what's new and risky marked.](../images/site/events.webp)

#### Badges and banners

A tab badges only what needs you.

- **Badges:** *Rules* counts what waits for your decision, *Network* the connections waiting for your answer, and
  *Stories* the dangerous stories, in red. New domains and open stories show in the window's subtitle on their own
  tab. When the window is narrow, only the icons show.
- **Event-kind counters:** these appear on Events only.
- **macOS flaw banner:** when exploited macOS flaws aren't fixed yet, a slim banner at the top says so. It offers
  *Details*, *Software Update* and ✕. Closing it with ✕ hides it until another flaw is listed.

#### The Show filter

**Show** narrows the list to what needs your attention. It is a scope bar on Events and Patterns, also at
*View ▸ Show*.

It applies to the HUD, Events and Patterns. The choices are **All · New · Important**:

- **New:** not decided yet.
- **Important:** Suspicious and Blocked, plus new high-risk items.
- **Both:** new domains, beacons, raw IPs and known-bad matches count as both New and Important.

Each choice shows how many rows it would list in that tab. On Events it counts events, taking the kind toggles, search
and *Only These* as they are. On Patterns it counts patterns.

### Running Now

Running Now shows every process running on your Mac at this moment, like Activity Monitor, inside Hostwatch. It is
the quickest way to see what is busy right now and where it came from.

To open it, use the Events tab's switch (**Events · Running Now**), or *View ▸ Running Now* (⌥⌘R). It replaces the
event list. While the window is on screen, the list refreshes every 3 s.

![Running Now: every running process.](../images/site/running.webp)

#### Resource charts

Three charts above the list show CPU, memory and network over the last 5, 10 or 30 minutes.

Each one stacks the ten programs that used the most in that time, and Other for the rest. An app's helpers count as
the app, so Google Chrome is one program. The legend lists them by name (**A–Z**) or biggest first (**By Load**). The
order changes only the legend. Click a program to see only it, in all three charts, and click it again (or **Only …**
above the charts) to see them all.

Each chart has its scale in it, and a ring on its highest point. CPU counts all cores as 100%.
Point at a colour to see that program: its use at that moment, and its peak with the time. The card's number and legend show the moment too.

Network shows what each program received above
the line and what it sent below it. Network by program needs the collector. A time with no data, such as Hostwatch not
running or the collector restarting, is a grey hatched band, never a curve drawn across it. Memory by program can add
up to more than is used, because programs share memory. Click **Resources** to fold the charts away.

In Time Travel the charts show the minutes up to the playhead, from history. Hostwatch records each program's CPU,
memory and network every 5 s for this, by name only. After a relaunch the charts start with the last half hour from
the same record.

#### Columns

You can sort the list by any column.

| Column | What it shows |
|--------|---------------|
| process | name with its app's icon, ✦ when Hostwatch saw it start |
| PID | process ID |
| user | root is shown in orange |
| % CPU | since the previous refresh, orange from 50% |
| *Writing* | bytes per second written to disk since the previous refresh, orange from 1 MB/s |
| CPU time | total processor time used |
| memory | physical footprint, as Activity Monitor's *Memory* |
| threads | number of threads |
| running for | time since it started |
| parent | the process that started it |

The search field matches name, path, command line, user or PID. No footer: the charts above the list show CPU and
memory. Memory is counted as Activity Monitor does (app, wired and compressed). The rows don't add up to it: a footprint
includes memory the process shares with others.

#### Process information

Double-click a row, or right-click ▸ *Show Info*, to open a panel below the list. Click the selected row again to
unselect it and close the panel.

The panel follows the selection until you close it. It shows:

- path, parent, user, started, running for
- CPU now, CPU time, and average CPU share since it started
- memory and threads
- the full command line, with secrets masked
- the pattern status of its launch, when Hostwatch recorded it

**Show Spawn in Timeline.** This button is only in the information panel, so a double-click never leaves the list. It
opens Time Travel at the moment the process started, with its launch selected. Anything that would hide it is
cleared: the search, *Only These* and the Show filter. A process that started before the recording began can't be
shown there.

**Other actions:** Watch Closely…, Ask AI… (when its launch was recorded this session), Reveal in Finder, Copy Command
Line, Copy Path, Copy PID.

#### Running Now in Time Travel

Running Now shows what was running at the playhead, and follows it as you drag or play.

Hostwatch takes the list recorded at or just before the playhead and rebuilds the moment between that list and the
next:

- Processes appear at the moment they started.
- CPU time and memory move between the two lists.
- CPU % is the rate across them.
- "Running for" counts to the playhead.

#### How the process list is recorded

Hostwatch records the list once a minute while the collector runs and history is on (Settings ▸ History).

- **Size:** a few tens of MB a day, compressed when the day is over.
- **Limits and cleanup:** it is counted in the history size limit and removed together with the activity history.
- **Gaps:** moments from before recording started, or more than 3 minutes after the last list (Hostwatch closed),
  say so.

While the list is closed or the window is hidden, it isn't refreshed. Only the once-a-minute recording goes on.

### Agents

Agents shows each coding agent on this Mac (Claude Code, Codex, Cursor agent, Gemini CLI) and what it is doing.

To open it, use the Events tab's switch (**Events · Running Now · Agents**), or *View ▸ Agents* (⌥⌘G). The switch
shows a warning sign and a count while a session did something worth a look.

- **Sessions on the left,** in sections: *Needs You* (something worth a look), *Working*, *Waiting*, and in Time
  Travel *Ended*. Newest first in each, so a session moves only when its state changes. An agent that quits leaves
  the list.
- **A row** has its topic in bold, where it works and when it started (*ProcessHUD › brant · main · 20:56*), and an
  orange count of what is worth a look. A filled, pulsing dot means it is working, a ring means it waits for you.
- **Fold the sidebar** with its button or ⌃⌘S, as on Protection: a rail keeps each agent's mark, its dot and its
  count in view.
- **The header** answers in one sentence: *Working for 12 min. 2 things need a look.* Or *Done in 14 min, waiting for
  you for 3 min. Nothing unusual.* For Claude Code the transcript decides: thinking is working.
  - **ⓘ** holds the rest: what you asked last, what the agent did last, its project, branch, processes and tokens.
  - Scrolled into the trace, the header is one line. It opens again at the top.
- **All Sessions**, on top of the sidebar: every session on one page, working or idle, with its time, tokens,
  commands, files, sites and what needs a look. Click one to open it, or pause it there. Tokens are counted for
  Claude Code, whose transcripts Hostwatch reads.
- **Needs a Look:** above the trace, [what to check in this session](#what-needs-a-look), one at a time. A clean
  session has none.
- **Pause and Stop** in the header [freeze or end the agent](#pause-or-stop-an-agent) with everything it started.
- **None running:** the agents Hostwatch knows, and the sessions that ended in the last half hour, each with *Show in
  Events*. Right after Hostwatch starts it says *Looking for coding agents…* instead, until it has read the programs
  running now, and agents already running show within a second or two.
- **The trace** (the default, *Trace · Timeline · Graph · Changes* switches): Claude Code's session as a story, read from its
  transcript. Each prompt is a card, the newest on top, your prompt its headline.
  - **Summary** (the default, in the trace's bar): a card per prompt with the agent's last words and chips for what
    came of it (*1 worth a look · 3 files changed · 12 commands*). Click a card to open its steps.
  - **Detail** opens the newest prompt and those worth a look. The choice is kept. One quiet line beside *You asked*
  holds the time, tool calls, how long it took and its tokens (hover for the cache). Only *Working* and *Worth a look*
  stand out.
  - **Replies and their calls:** under your prompt, each of the model's replies (what it said, *Reasoning* on a
    click), and under each reply the tool calls it made. A subagent's calls hang under the call that started it.
  - **The newest step is on top,** under your prompt, and so are the newest call of a reply and the newest thing the
    Mac saw. On the left, each step's time since the prompt (*+0:12*, *+1:40*), with *now* first.
  - **A tool call reads in words first:** Claude Code's own description of a command (*Find the support card*) or
    the file it touched (*Edited TipJar.swift*). Under it, smaller, the command or the folder. On the right, small
    grey figures for what the Mac saw (processes, files, connections), how long it took or whether it failed. A click
    opens the full command, what the Mac saw it cause and its result.
  - **Every step on one screen:** each reply with its reasoning, its words and every call it made. The last reply
    leads the card as *Where it ended up*.
  - **While the agent runs,** the newest prompt starts with where it is now: *Thinking*, *Running for 17 s* or
    *Done, waiting for your next prompt*. The running call below it is lit. Its header says *Working* or *Waiting for you*, even
    folded. What works now has a slow light around it: the live step, a running call, a working session's chip.
  - **Tokens:** a prompt and the whole session show their total. Each reply shows what the model
    read for it (the conversation so far) and wrote, as *in 148k · out 3.0k*, and its name and time. Hover for the
    cache: most of what is read again comes from it.
  - Click a card's header to open or fold it.
  - **The *Show* menu** shows or hides the model's *Reasoning* and *Replies*. Long text opens on
    *More*. Under *What the Mac Saw* it picks what a call lists: *Processes*, *Files* or *Connections*, one alone or
    together.
  - **Not from a tool call** closes a card: what the Mac saw in that turn that no call explains (the agent's own
    reads, hooks, servers it runs). Click it, or its count, to list them. Anything worth a look there shows without a
    click. Look here first.
  - *Worth a Look* keeps only the prompts where something was. It shows only when something was. Double-click a call
    for a quick AI answer.
  - Codex, Cursor agent and Gemini CLI keep no transcript Hostwatch reads. Their trace offers the timeline.
  - **A long transcript** shows its latest steps first, the rest a moment later. Over 16 MB, the earliest prompts are
    left out.
- **The timeline:** a lane per command, the newest on top, time running left to right, now at the right edge. A lane
  shows the command and, under it, what it does in plain words or what it did (*started 3 · 12 reads*).
  - **Wider names:** drag the edge between the names and the tracks to read long commands. Double-click it for the
    standard width. The width is kept.
  - **Bars** are when a command ran, from its start to the last thing it did. A command run again is one lane with
    a bar per run (`ls -la ×3`). Four or more different commands of one program share a lane (`git`).
  - **Marks** on a bar are its calls: a dot for a read, a square for a write, a green dot for a connection, an orange
    triangle for something worth a look.
  - **Folded lanes** draw everything below them. Click a lane's arrow to open what it started, the folders it read
    and wrote, and where it connected, a lane each. *Open All* opens them all.
  - **Click a command's name** to find it in the trace. Under the pointer it lights up, with the trace's sign beside
    it. The call that ran it opens, outlined, what you clicked
    marked in what the Mac saw. A script run three times lands on its last run. What no call ran lands in *Not from
    a tool call*. Without a transcript the name opens the lane.
  - **Running now:** a pulsing dot on a lane's icon and a light around its name while it moved in the last seconds.
  - **Zoom:** *5 min · 15 min · 1 hour · Session*, or pinch the lanes. Lanes that ended earlier are left out, and
    *Show Session* brings them back.
  - **One prompt at a time:** each prompt's first words are a button above the lanes, lit with a zoom sign under the
    pointer. Click it. The lanes show only its stretch, from
    it to the next prompt, or to now for the latest. The arrows step to the prompt before or after, *Show in Trace*
    opens it there, and *Back* or a pinch out returns to the span you had.
  - **Look back:** the strip above the ruler is the whole session, its calls stacked by kind, orange on top where
    something was worth a look. Drag its frame to move the window. *Back to Now* follows the latest calls again.
  - **The conversation** (Claude Code): two rows above the lanes. Your prompts with their first words, the agent's
    reasoning and replies as dots. Its tool calls as bars from call to result, labelled with what each was for, calls
    at the same time on a track each. Click a dot or a bar to read it in the trace, a prompt to see its stretch. A bar
    under the pointer lights up with the trace's sign at its end.
  - **The key** to the marks sits in the strip under the lanes. No stripes: the row under the pointer is lit.
  - **Point at the lanes:** a line follows the pointer with its time, and a card beside it reads the call under it.
    Click a mark to keep it in the strip below, with *Show in Trace*, *Ask AI…* and *Launch Chain…*. Right-click a
    lane for *Show in Trace*, *Ask AI…*, *Launch Chain…*, *Watch Closely* and *Copy*.
- **The graph:** the agent, then its commands, then what they touched, in the Network map's style. A command's box
  says what it does in plain words, then the command, the commands it started small beneath it, its calls and how long
  ago. Folders and destinations are one box each, however many commands reached them. Lines are thicker for more calls
  and orange where something is worth a look.
  - **Your prompts** (Claude Code) hang from the agent, newest first, each with the reasoning that opened it. Its
    lines go to the commands it led to. Click one for the whole prompt, its reasoning, what it ran and *Show in
    Trace*.
  - **Without a prompt** holds what the agent ran or opened on its own: its hooks, its status line, its own checks
    of the project. So every line goes one level: the agent, a prompt, a command, what it touched.
  - **Wider than the window,** the graph scrolls sideways. The button in the panel's corner folds it to a slim rail
    for room.
  - **Point at a box:** its lines light up. **Click it** to keep them lit while the rest dims. The panel on the right shows what it did. For a command: its
    full line, what it started, the folders it read or wrote and where it connected. For a folder or destination: its
    files or ports, and who reached them. *Ask AI…* and *Launch Chain…* are there too.
  - **Busy sessions:** each column shows its newest 12. *and 8 more commands* lists them all.
  - **Plain Words** (the graph and the timeline): what each command does, in a short sentence. Claude Code's own
    description comes first (marked with a speech bubble). The rest are written by the local AI model in *Settings ▸
    AI* (marked with sparkles), a dozen at a time, secrets masked, and kept so a command is asked once. Turn them
    on or off in *Settings ▸ AI ▸ Agents*.
- **One pick in every view:** the call, box or file you click stays picked when you switch. Click a file's write in the
  trace, and the timeline, the graph and *Changes* open on it.
- **Ask AI…** in the header asks whether the session did anything risky. The AI reads the whole session: its
  commands, files written, files read by folder, connections and what was worth a look, secrets masked. For Claude
  Code it also reads the latest prompts and tool calls, to compare what the agent said with what the Mac saw.
- **Show in Events** in the header's ••• menu lists only the session's events.
- **Search:** the window's search field keeps the steps, lanes and rows that match, with those that lead to them.
- **Time Travel:** Agents shows the sessions in the window, rebuilt from what was recorded.

The trace, timeline and graph read the events the list holds (the latest 5,000). For an older session, use Time
Travel.

#### What needs a look

Each thing is listed once, the most serious first, and reviewed one at a time. Answer one and the next takes its place.

- **The card** says what happened, the program, how often and when. *Fine* (F), *Block* (B) and *Show in Trace* (↩)
  are always shown.
- **Step** with *1 of 4* and the arrows, or ← →. *Show All* lists them, a line each.
- **All reviewed** shows when the last one is answered, with *Undo*.

| Listed | What it means |
|---|---|
| A story | Steps that add up, with this session in them |
| On a threat list | It reached or ran something known to be bad |
| Protection or a limit stopped it | It tried something you don't allow |
| Read a sensitive place | SSH keys, credentials, cookies, or a place that starts programs by itself |
| Read a secret, then connected | The command that read it went online within 10 minutes, or one given the copy did |
| Downloaded it, then ran it | A file from `curl` or `wget`, run by this command or a later one |
| Ran a program it built itself | From a temporary folder. One line, however many programs |
| High-risk pattern | A command that is risky for what it does |
| Beacon | It connects again and again at a steady pace |
| Wrote outside its project | Files elsewhere, by folder. Caches, logs, package stores and git's own files don't count |

A command is judged by what came before it in the session, not by its name. Starting shells, compilers and tools is an
agent's everyday work and isn't listed by itself.

- **Show in Trace** opens the prompt and the call it came from. An older one opens in Time Travel.
- **Block** keeps this project's agents out of that place or site from now on ([Project Limits](#project-limits)). For
  a command it marks the pattern Blocked.
- **Fine** takes it off the list, now and in later sessions of the project. It changes nothing else: protection,
  patterns and stories stay as they are.
- **Undo** shows for ten seconds after *Block* or *Fine*. ⌘Z works later too, and only takes back what you did there.
- **No tool call explains it** marks what Claude Code's transcript has no call for. A hook or a server it started can
  be the reason, or something hidden in a script.

An agent started in your home folder has no project, so nothing counts as outside.

#### Agent keys

| Key | What it does |
|---|---|
| ⌥1 to ⌥4 | Trace, Timeline, Graph, Changes |
| ⌥⌘N | Go to Needs a Look. ↩ on a session in the sidebar does it too |
| ↑ ↓ | Move between the rows |
| ↩ | Show it in the trace, or open the story |
| Space | Preview: the whole command, how often, and its latest calls |
| F | Fine. The next row is selected, so F again goes on |
| B | Block |
| ⌘Z | Undo |
| Esc | Let go of the row |

*View ▸ Agent View* lists the first five.

> [!NOTE]
> An agent that asks for your permission in its terminal still reads as *Working*. Its transcript shows only a call
> without a result.

#### Pause or stop an agent

- **Pause** freezes the agent and everything it started, builds and servers too. Nothing is lost. **Resume** goes on
  from the same point. In tmux or screen, type `fg` in its terminal after.
- **Stop…** ends them. It names what ends and asks first. The conversation is kept, so `claude --resume` can go on
  with it.
- **If Hostwatch quits,** everything paused goes on by itself.

#### What an agent changed

*Changes* lists the files the session created, edited or deleted, those outside the project first. Pick one to see the
difference from the last commit before the session, so work it committed shows too.

- **Lines added and removed,** as git counts them: *+12 −4* on each file and in all above the list, with five blocks
  in proportion. They move as the agent writes.
- **All Files** shows every changed file in one scroll, as `git diff` prints them. A file's header stays on top while
  you read it. Click it to fold the file. *One File* shows the picked file beside the list.
- **The exact words** that changed are darker than the rest of their line, and code has its colours.
- **Claude Code's transcript counts too,** so files it edited before Hostwatch was restarted are listed.
- **A git worktree under /tmp counts,** as agents make for side work. Other files there are temporary and don't.
- **Folded below:** files git ignores, and files that are back as they were.
- **Outside a git repository** there is no earlier version, so only new files show their text.
- **Secrets are masked,** and nothing in the repository is run to make the comparison.

#### Project Limits

Say what the agents of one project may not do: ••• ▸ *Project Limits…* in the header.

1. **May Not Open:** SSH keys, developer credentials, browser passwords, or any folder or file.
2. **May Not Reach:** domains with their subdomains, or addresses.
3. **Only these sites:** everything else on the internet is blocked. Add what the project needs, such as `github.com`.

They hold for every agent in that folder and its worktrees, and for everything it starts. Your own commands are not
affected. A command that breaks a limit is stopped and you get a notification. An agent that does it by itself is
paused and waits for you.

> [!NOTE]
> Without help, a stop comes a few milliseconds late, and the command may have read the file. Turn on the [Claude Code
> guard](03-features.md#claude-code-guard) and set the Network Firewall to Ask or Strict: both refuse before anything
> happens.

### Heavy processes

A process that keeps using a lot of CPU or memory can be a sign of trouble, such as a hidden cryptominer. Hostwatch
highlights such processes in Events so you notice them.

#### Which processes are followed

Only processes Hostwatch **saw start** and that are still running. Apps that were already running when Hostwatch
started aren't followed. Otherwise Xcode and browsers would be flagged all day.

#### What counts as heavy

Heavy means sustained use, by either measure.

- **CPU:** averaged over 30 s (at least 25 s of samples), at or above the limit. The default is 50% of one core.
- **Memory:** a memory footprint at or above the limit. The default is 1 GB.

*Settings ▸ Detection ▸ Heavy processes* sets both limits, or turns the feature off.

#### What you see

A live badge on the launch row, a flame in the HUD and a banner above the list.

- **Badge on the launch row:** a live badge such as `🔥 380% CPU · 2.1 GB · 12 min`, or a memory chip when memory is
  the reason. A flame appears in Status.
- **In the HUD:** `🔥 380%`.
- **After it exits:** the badge turns grey for 10 minutes, for example `ended 1 min ago · peak 240% · 900 MB`.
- **Banner above the list:** it names the heavy ones. For each it shows the app icon, the name (with an *Untrusted*
  tag when it is), the program that started it, a CPU gauge (400% fills it), memory and running time.
- **Banner actions:** ✦ asks AI. ⋯ has Show in Finder and Copy Path. **Only These** filters Events to them.
- **Collapsing:** the chevron collapses the banner to one line with the busiest names. So it never hides that
  something is there.
- **Shown once:** live, the banner appears when a process turns heavy, then folds away after 20 seconds (or with ×).
  The *Running Now* switch keeps a flame and the count while anything runs heavy. A process that calms down and
  turns heavy again shows again. In Time Travel and with Only These on, the banner stays.

#### Heavy processes in Time Travel

At the playhead the banner reads *Running heavy at 14:32:05*. The launch rows carry the same badges as they did live,
with the running time computed for that moment.

#### Heavy and untrusted

A heavy process that is unsigned, ad-hoc, quarantined or from a download/temp folder adds the story stage *Heavy
untrusted process* (3 points, strong). This is the cryptominer pattern.

An app Xcode installed in the iOS Simulator is ad-hoc signed by how it's built, so for it only quarantine or a broken
signature counts. The Simulator's own iOS system, mounted under `/Library/Developer/CoreSimulator/Volumes`, isn't a
download folder either: only a path that starts with `/Volumes` is a mounted disk. Its programs, and Xcode's tools,
count as Apple's: Hostwatch checks that the signature chains to Apple's root, whatever the certificate is called
(ADR 0030).

### Resource use (CPU, memory, network, disk)

Hostwatch keeps an eye on how hard your Mac is working, so you can spot unusual load and see which program caused it.
Every 5 seconds it records system-wide resource use and events per second.

#### The footer strip

The Events tab's footer shows resource use live, with 5-minute sparklines (small trend lines).

- **CPU:** share of all cores.
- **Mem:** apps + wired + compressed, the same as Activity Monitor's "Memory Used". The line turns orange or red with
  macOS memory pressure.
- **Events:** how many events per second Hostwatch received (launches, connections, files), on average since the
  reading before. What isn't watched isn't counted. The trend line is scaled to the busiest moment it shows. Missing
  while the collector is off, since no events then doesn't mean a quiet Mac.
- **network:** download ↓ / upload ↑ over Wi-Fi, Ethernet and cellular. VPN tunnels and loopback aren't
  double-counted.
- **disk:** read/write.

The list button shows the **busiest processes** at that moment: CPU % of one core, memory footprint and disk
throughput.

#### Disk space

The strip shows the startup disk's free space, as Finder counts it, purgeable space included.

Click it to see:

- free space over the last hour or 24 hours, live or ending at the playhead in Time Travel
- the programs that **wrote the most** to disk in that period, with bytes and how many processes.

Writes come from two sources. One is the collector: each process's bytes written since it started (its rate is the
*Writing* column in Running Now). The other is the once-a-minute process lists, so programs that already ended count
too. A process that lived less than a minute between two lists isn't seen.

macOS doesn't track the space each program occupies, so bytes written is the measure. Temporary files that were
deleted again count too.

#### Resource use in Time Travel

The timeline shows CPU (blue) and memory (green) lines under the activity bars, on the same time axis. The footer
strip shows the slice around the playhead. The banner shows the values, events per second and the busiest process at the
playhead. Older recordings have no events per second.

#### How resource use is recorded

Resource use is recorded while Hostwatch is open, a few MB per day. Past days are compressed, and they are deleted
together with the activity history and by *Clear History*.

#### Where the numbers come from

CPU, memory and network come from macOS's own counters. The busiest processes and disk throughput come from the
collector, which can see every process (the app alone can't see about a third of processes, all of them system
ones). They go only to the live window, never into the event history.

### Time Travel

Time Travel lets you go back and see exactly what happened on your Mac at any recorded moment. It is how you
investigate something after the fact.

To open it, click *Time Travel* in the activity window's toolbar, or use *View ▸ Time Travel* (⌥⌘T). The Events tab
switches from the live stream to recorded history. Live collection carries on in the background.

![Time Travel: five recorded minutes in the list, here the eight events of a story, and the timeline of the whole recording at the bottom.](../images/site/time-travel.webp)

Moving through time:

- **Step:** ⌘[ and ⌘] (or ◀︎ ▶︎) step one window.
- **Play:** ▶︎ plays forward at 1× (real time), 10×, 60× or 600×.
- **Jump:** the date picker jumps anywhere.
- **Back to live:** **Return to Live** (Esc) goes back.

#### Timeline

The timeline floats at the bottom of the window.

- **Bars:** they show how busy the Mac was across the whole recording. They use a square-root scale, so one burst
  doesn't flatten the rest. Gaps are when nothing was recorded.
- **Dots:** red and orange dots mark stories. Purple dots mark new domains.
- **Using it:** hover for the time and drag to move. Clicking near a dot lands on it.

#### The slice

The list shows the window of time ending at the playhead: 1 min, 5 min, 15 min or 1 hour.

Newest is first. It uses the same Show filter, kind toggles, what isn't watched and search as live.

The list is read a page at a time, about 3,000 events. Scrolling to the end of the list loads the next older page. A
very busy window stops at its newest ~20,000 events and says so. A shorter window shows the rest.

The banner has the window (1 min, 5 min, 15 min, 1 hour), the playback speed (1×, 10×, 60×, 600×) and a date picker.

**From a story.** *Show in Timeline* opens the slice around it.

![Show in Timeline on a story: the list keeps only that story's events.](../images/site/story-events.webp)

Only the slice you look at is loaded, so Time Travel stays fast even with a large history.

#### Search all history

Type two characters or more in the toolbar search field. The list then shows matches from everything recorded, not
only the slice.

- **Results:** newest first, with the day in the Time column. Tick marks on the timeline show where they happened.
- **What it matches:** the same as the live search: name, path, detail, host, or the exact PID.
- **Speed:** the search runs in the background and the list fills as it goes (≈5 s for 20 GB of history).
- **Limit:** it stops at the newest **1,000 matches** and says how far back it got. A more specific search reaches
  older ones.
- **Opening a match:** double-click it (or *Show in Timeline*) to open its moment, with it selected.
- **Scope:** the scope bar switches between **All History** and **This Window** (only the shown slice).

### After a restart

After a restart, the event list isn't empty. It starts with the newest recorded events from history, up to its
5,000-event limit. The footer shows how many came from before the restart.

These older events are display only, because detection already saw them. They sort below every new event. Time
Travel shows the rest.
