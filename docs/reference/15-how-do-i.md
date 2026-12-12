## How do I…

Quick answers: the things people most often want to do with Hostwatch, in a few steps each. Every answer links
to the full description, and three subjects have a [longer guide](#longer-guides) of their own.

### See what happened

#### See what a program really does

Record it with Watch Closely.

1. In *Events*, right-click the program and choose *Watch Selected Process Closely…* (⌥⌘W).
2. Use the program as you normally would. Hostwatch records it and everything it starts.
3. Read the summary. **What stands out** comes first, then the processes, the network and the files.

More in [Watch Closely](03-features.md#watch-closely).

#### See what happened last night

Go back with Time Travel.

1. Click *Time Travel* in the window's toolbar, or press ⌥⌘T.
2. Drag the timeline at the bottom of the window, or pick a day with the date picker. Red and orange dots mark
   stories.
3. To find one thing, type two characters or more in the search field. The list then shows matches from everything
   recorded.

More in [Time Travel](02-everyday-use.md#time-travel).

#### Find out who started a process

Show its launch chain.

1. Right-click the event.
2. Choose *Show Launch Chain* (⌥⌘L).

One sentence says where it came from: a terminal, an app, an AI session or macOS itself. Then the chain reads from
launchd down to the process.

More in [Right-click a row](02-everyday-use.md#right-click-a-row).

#### See what an AI coding agent did

Open Agents, or group the events by session.

1. Press ⌥⌘G, or use the Events tab's switch, *Agents*. Pick a session on the left. *Needs a Look* lists what to check
   first. *Changes* shows the files it changed. *Trace* shows each prompt with what the
   agent thought, said and ran, and what the Mac saw for each call. *Timeline* shows it all over time.
2. Or in *Events*, set *Group* to *By AI Session*. Each session is one row, with everything it started under it.
3. Click *Only this session* to keep just that one.
4. Open the *Network* tab. A server the session reached carries a *via Claude* tag.

More in [How to monitor Claude Code on a Mac](14-how-to-monitor-claude-code-on-a-mac.md).

#### Stop an agent that went wrong

Pause it, look, then decide.

1. Press ⌥⌘G and pick the session.
2. Click *Pause*. The agent and everything it started stand still.
3. Read *Needs a Look* and *Changes*. Then click *Resume*, or *Stop…* to end it all.

More in [Pause or stop an agent](02-everyday-use.md#pause-or-stop-an-agent).

#### Keep an agent out of my keys

Set a limit for the project.

1. Press ⌥⌘G, pick a session of the project, then ••• ▸ *Project Limits…*.
2. Under *May Not Open*, click *Add Place* and pick *Developer credentials*, or any folder.
3. Under *May Not Reach*, add a site, or turn on *Only these sites* and list the ones it needs.

More in [Project Limits](02-everyday-use.md#project-limits).

#### See what is busy right now

Open Running Now.

1. Press ⌥⌘R, or use the Events tab's switch, *Events · Running Now*.
2. Click a column to sort by it, for example *% CPU*.
3. Double-click a row to see its details.

More in [Running Now](02-everyday-use.md#running-now).

#### Read the list without it scrolling away

Press ⌥⌘P to pause the list. Pausing the list never pauses detection: what arrived meanwhile appears when the list
resumes.

### Decide what's safe

#### Ask whether something is dangerous

Ask AI.

1. Right-click an event, a pattern or a domain.
2. Choose *Ask AI: Is This Dangerous?* (⌘↩).

An AI looks at the evidence on your Mac and explains in plain words whether it's dangerous.

More in [Ask AI](03-features.md#ask-ai-is-this-dangerous).

#### Stop being asked about an app I trust

Trust it in Needs You.

1. Open *Patterns* and find the app in *Needs You*, in the sidebar.
2. Click **Trust** on its row. Its patterns are marked Safe, as your decision.

For a signed app this also adds a rule, so the app's normal activity stays trusted. Shells and interpreters, such as
python, node and bash, aren't listed. They run any script they're given, so trusting them would trust a virus's
script too.

More in [Baseline: the learning day](03-features.md#baseline-the-learning-day).

#### Mark something safe or dangerous

Mark its pattern.

1. Select the event or the pattern.
2. Choose *Selection ▸ Mark As* and pick Safe, Suspicious or Blocked. A right-click offers the same.

More in [Patterns](03-features.md#patterns-learn-normal-surface-the-strange).

### Cut the noise

#### Hide activity I don't care about

Stop watching it.

1. Right-click the row and open *Don't Watch ▸*.
2. Pick what: the program, what it starts, a domain or a folder.

For a tool that reads everywhere, such as `ncdu`, turn off **Watch its file activity** on its card in *Protected
Files and Folders* ▸ App rules instead. Its reads of sensitive places stay watched.

More in [Not watched](03-features.md#not-watched).

#### Pause protection for a while

Pause it from the menu bar.

1. Click the Hostwatch icon in the menu bar.
2. Choose *Pause Protection*, then *15 Minutes*, *1 Hour* or *Until Tomorrow*.
3. Click *Pause* to confirm.

A pause always ends by itself. *Resume Protection* ends it sooner. Turning an area Off asks first too.

### Protect and block

#### Keep programs away from my keys and passwords

Turn on file protection.

1. Open *Protection ▸ Protected Files and Folders*.
2. Set its mode to *Ask*. A program then waits for your answer before it reads a protected place.
3. To protect a folder of your own, choose *Add Folder or File…*.

More in [Launch and file protection](03-features.md#launch-and-file-protection-protection).

#### Be asked before a program connects somewhere new

Set the firewall to Ask.

1. Open *Protection ▸ Network Firewall*.
2. Set its mode to *Ask*.

More in [Firewall](03-features.md#firewall).

#### Block a website or an address

Add it to the firewall's Global rules.

1. Open *Protection ▸ Network Firewall*.
2. In **Global rules**, choose *Add Domain or Address…* and enter the domain or the IP address.
3. Choose *Block*.

A domain covers its subdomains too.

More in [Firewall](03-features.md#firewall).

### Look after Hostwatch

#### Make the learning day longer, or start it again

*Settings ▸ Learning This Mac ▸ Learning day* makes it 3 or 7 days. *Extend by a Day* adds one, and *Learn This Mac Again*
starts it over.

#### Get my history out as a file

Export it from Terminal.

1. Run the export: `/Applications/Hostwatch.app/Contents/MacOS/Hostwatch --export-history > history.jsonl`. The
   result is plain JSON lines, one event per line.

More in [Exporting the history](04-settings.md#exporting-the-history).

#### Start over, or remove Hostwatch

[Reset Hostwatch](06-privacy-security-and-limits.md#reset-hostwatch) erases what it learned, your settings and the
history, whichever you choose. To remove the app, follow [Uninstall](01-getting-started.md#uninstall).

### Longer guides

- **[Detect an infostealer](12-how-to-detect-an-infostealer-on-a-mac.md).** The signs, what to check by hand, and
  what to do if you find one.
- **[See what an npm package does](13-how-to-see-what-an-npm-package-does-on-your-mac.md).** Check a package before
  you install it, and watch an install run.
- **[Monitor Claude Code](14-how-to-monitor-claude-code-on-a-mac.md).** See what an AI coding agent ran, and stop the
  commands you'd never allow.
