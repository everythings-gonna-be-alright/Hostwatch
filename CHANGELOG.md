# Changelog

## 0.30.0 – Agentic UI

### New

- **Blip** – the assistant's companion, a little robot with a terminal face. Thinking, its eyes read across its screen and its antenna sends out rings. Going through records, data streams past and it types. It hops and waves when done, and starts with its antenna lit when it found something worth a look.
- **Blip moves more** – it hops with squash and stretch, follows the pointer with its eyes and dozes when left alone. New faces for listening (your voice as bars), watching a process (a radar) and an answer it couldn't get (a head shake and a question mark). Click the large one and it bounces. It sits at the left of the Ask bar too, in colour, and a click opens the chat. The answer above the bar, now titled *Assistant*, and the chat's title show no face: in the chat it appears only in the conversation.
- **New ideas on the Ask bar** – the question it offers changes every few seconds, from the ones that fit the page. It holds still under the pointer.
- **Events in a time range, in full** – ask for *between 2 and 3 pm* or *yesterday 9:30* in this Mac's time. The ⓘ on an event in the chat shows all its details.
- **Events with their CPU** – the assistant finds events at any moment with each one's CPU then and a chart of their processes, in the app and in MCP hosts. An event opens Time Travel at its moment.
- **What the assistant can do** – the full-window chat lists it at the right: UI commands, every lookup and action, each with an example to press. The sidebar button hides it, with a short slide.
- **Double-click Chat** – opens the chat in the whole window.
- **Quiet the questions from the chat** – say what got noisy, and a card offers each program and folder, and each exact command, to allow, found from your latest answers. Touch ID approves it.
- **Always Allow in Folder** – a protected-file question allows the program in the file's folder, or one above it, not only this file.
- **Pick what a call lists in the trace** – *Show* ▸ *What the Mac Saw*: processes, files or connections. A reply with hundreds of calls builds only what is on screen.

- **Why it is blocked** – a red destination on the network map says who stopped it and why, and when, with *Show Pattern*. With the firewall off Ask and Strict it reads *Blocked Earlier*, and *Clear Blocked Mark* takes the red off. The Decision Log keeps what the firewall blocked without asking, and the assistant and MCP answer "why is gmail.com blocked?" (`blocked_connections`).
- **Rules and Pattern Composer learn from your Decision Log** – answers you gave the same way three times count as decisions. What you took back or changed your mind about is never approved in a list or covered by a Safe rule. Pattern Composer shows *You marked 9 like it Safe* on rows your decisions back.

- **Assistant** – ask about this Mac in the field that floats over every page (⌥⌘A), with Claude, Apple's on-device model or your own server. It looks things up and opens pages, and changes nothing without you. *Settings ▸ AI* turns it off completely.
- **Speak to the assistant** (⌥⌘S) – in English or Ukrainian. Your voice becomes text on this Mac, in a program without network access. *Settings ▸ AI ▸ Voice* picks the languages, whether a pause sends, or turns it off.
- **UI commands** – *Open the firewall*, *Filter by curl*, *Select Slack*: typed or said, done at once by Hostwatch, with no AI and no chat. The chat lists them as UI commands.
- **Things to have done** – an empty chat offers UI commands and actions for the page beside its questions. The eraser clears the chat.
- **Commands only** – keep the Ask field and the voice for UI commands, with no AI and nothing leaving the Mac. The welcome guide asks which you want: the AI assistant is recommended, not needed.
- **Protect only the places you add** – in Protected Files and Folders, leave the built-in sensitive places out and protect only your own folders and files.
- **Answers above the Ask field** – read the answer where you asked, without opening the chat. *Open in Chat* has the whole conversation.
- **Close the Ask field** – it flies into *Chat* in the toolbar, which opens the chat. In the chat, *Fold* puts it back in the field at the bottom, and × leaves only *Chat*.
- **The assistant in the whole window** (⇧⌥⌘A) – for long answers. It goes back to the side when you open a page.
- **Pattern Composer** (⇧⌘P, in Patterns) – say what work you do or pick a kind, and approve its new patterns together with Touch ID. Four screens in one window, from your work to what was marked. Works without AI, with a strict second check for tricks if you want one. The assistant can prepare the list.
- **"Highlight it"** – the assistant lights up processes, patterns, domains, stories, sessions, buttons and settings on their own pages.
- **Top processes** – *show me the top 5 by CPU*, or by memory or disk, now or at any recorded time, in the assistant and MCP.
- **Use as a chart** – *show Chrome's CPU usage*, *compare Chrome and Slack by memory*: an interactive chart in the answer, for an hour up to a week.
- **Charts that say more** – the scale with 100% marked, the peak, and the program under the pointer with its own peak. In Running Now too.
- **Quit from the chat** – *close Chrome* shows a card, and Touch ID closes it. Never Hostwatch or parts of macOS.
- **Answers you can work with** – the assistant shows what it found as a list to filter, open and ask about, with figures and a chart.
- **A better MCP server** – protection, decisions, network devices, rules and threat matches, ready questions, and results drawn in apps with MCP Apps. Speaks MCP 2026-07-28 and earlier.
- **Quick AI answers** – a double-click asks at once in a small window by the pointer: the verdict in a few lines, *Open Full Answer…* for the rest.
- **Dive into one prompt** – click a prompt's button on the agent timeline and the lanes show only its stretch, the arrows step to the next.
- **The agent graph is a tree** – the agent leads to your prompts, each prompt to its commands, and what no prompt asked for sits in its own box.
- **A panel's hide button is on the panel** – the agent graph's details and the Patterns inspector fold to a slim rail from their own corner.
- **Agent sessions in a sidebar** – on the left as on Protection, folding to a rail of agent marks (⌃⌘S), in sections: *Needs You*, *Working*, *Waiting*.
- **Review an agent one finding at a time** – *Needs a Look* is a card with *Fine* (F), *Block* (B) and *Show in Trace* (↩) always shown, then *All reviewed*.
- **Agent trace in Summary or Detail** – Summary shows a card per prompt with its last words and chips: what needs a look, files changed, commands, connections.
- **Live +/− in Changes** – lines added and removed on each file and in all, as the agent writes. *All Files* shows every difference in one scroll, as `git diff` does.
- **Plain words for agent commands in Settings** – the switch moved from the agent graph to *Settings ▸ AI ▸ Agents*.
- **Clickable on the agent timeline** – a tool call's bar and a command's name light up under the pointer, with the trace's sign.
- **The agent trace shows the newest step first** – *now* on top under your prompt, a time column beside it, each call in words before its command.
- **New stories notify you** – a macOS notification with the chain and its signs. Click it to open the story.
- **Attempts to reach this Mac notify you** – a port scan, a new device, or any try on a network you don't trust.
- **New open ports notify you** – once per program and port, only when other devices can reach it.
- **Settings ▸ Notifications** – a switch for each kind, one for all, and one for Hostwatch's sounds.
- **Turning protection off asks first** – a pause, or Launches, Files, Network or Packages set to Off, needs a confirm.
- **Fewer patterns from builds and agents** – a build's output is one pattern per folder the project's `.gitignore` names, an agent's calm Python one-liners one per import list, the iOS Simulator's services one.
- **One command asks once** – macOS passing a command on (`/bin/sh` to bash, `python3` to Xcode's copy) asks nothing more, and your mark from one terminal, editor or Claude Code answers the others for that exact pattern.
- **AI check notices read like macOS notifications** – *Checking node* as the title, the AI and the time in grey, the outcome as the icon's badge.
- **Ask AI who tried to reach this Mac** – from the network map: who it likely is, why it tried, what to do.
- **Agents in Events** – each coding agent's commands, files and connections as a story, a live timeline or a graph (⌥⌘G).
- **Tool calls under their reply** – each tool call under the reply that made it, a subagent's calls under its call, each call one line that opens.
- **A calm agent trace** – your prompt leads each card, figures sit in one quiet line, a folded card says how it ended.
- **A clean agent timeline** – no stripes, flat bars, the spans in plain words.
- **Commands in plain words** – the agent graph and timeline say what each command does, in the agent's words or the local AI's.
- **Agent trace** – each Claude Code prompt with its reasoning, replies and tool calls, every call joined to what the Mac saw it do. Every step on one screen, older prompts fold to their gist.
- **Live agent trace with tokens** – a running session shows where it is now (thinking, running a command, waiting for you), and every reply, prompt and session its tokens.
- **Working or idle** – each running agent says whether it works or waits for you, and the empty Agents view lists what ended lately.
- **From the timeline to the trace** – click a command and the trace opens on the call that ran it, outlined.
- **Your prompts in the agent graph** – each with its reasoning, joined to the commands it led to.
- **The agent timeline's names column resizes** – drag its edge, double-click for the standard width.
- **What works now is lit** – a slow light circles the live step, a running call, a working session, a busy lane and its graph box.
- **An agent writing outside its project is worth a look** – counted on the Agents switch, and Ask AI reviews a whole session.
- **Needs a Look** – each agent session lists what to check: stories, sensitive reads, risky commands, writes outside the project. *Show in Trace*, *Block* or *Fine*.
- **An agent's command is judged by what came before it** – *downloaded install.sh with curl, then ran it*, *read SSH keys, then connected to x.com*.
- **Agents answer in one sentence** – *Working for 12 min. 2 things need a look.* The facts wait behind ⓘ, and the header folds to one line as you read.
- **Agents from the keyboard** – ⌥1 to ⌥4 switch views, ⌥⌘N goes to Needs a Look: ↑↓, ↩ open, Space preview, F fine, B block.
- **Agents in the menu bar** – who works, who waits for you and what needs a look, with Pause and Stop right there. Off by default: Settings ▸ General ▸ *Show agents in the menu bar menu*.
- **What you pick stays picked** – across an agent's trace, timeline, graph and changes. A session opens out of its row in All Sessions.
- **Clearer differences** – the exact words that changed stand out, and code has its colours.
- **Undo for Fine and Block** – beside the list, or ⌘Z.
- **Pause or stop an agent** – with everything it started. Resume goes on from the same point.
- **What an agent changed** – files created, edited and deleted, outside the project first, with the difference.
- **All agent sessions on one page** – working or idle, time, tokens and what needs a look.
- **Project Limits** – places the agents of a project may not open, and sites they may not reach, or the only ones they may.
- **A list that fails to update is a story and a notification** – threat lists and malicious-package lists, once per failure.
- **Stories name their attack steps** – each step carries its MITRE ATT&CK technique, in order.
- **What could come next** – an open story shows the steps that most often followed in published Mac attacks, and what would hold them.
- **Ask AI knows published Mac attacks** – it gets the ones most like your story, from a built-in list.
- **Events per second** – in the Events footer, the HUD and Time Travel, recorded every 5 seconds.
- **Tried to Connect says who** – name, address, ports and when. Click one to see it on the map.
- **What a process does, as a map** – ask the assistant why a program uses CPU or what it does, and it draws who started it, what it ran, opened and connected to, with why it uses CPU and memory in plain words. Watch Closely shows the same map, with CPU and memory while it records. *Trace node for 30 seconds* runs Watch Closely in the chat and explains it.
- **Where its CPU and memory go** – Watch Closely samples the busiest processes and shows what the CPU did (JavaScript, drawing, encryption…) and what holds the memory, as bars with words.
- **Any cloud model, not only Claude Code** – *Settings ▸ Models ▸ Cloud provider and model*: Codex CLI, Gemini CLI, the Claude, OpenAI or Gemini API, or your own OpenAI-compatible server answers Classify with AI, Ask AI, Suggest Rules and the assistant. Gemini CLI runs with every tool denied, Codex in its read-only sandbox.
- **New launches by kind** – in Ask, allow, ask or block whole kinds: scripts in your folders, Apple's tools, what your builds make. *Ask Less* allows the usual ones. A script counts as yours only in a repository you committed in or one a week old, so a fresh clone still asks. On a busy day, 483 questions became 34.
- **The AI judges the whole chain** – a paused launch goes to the AI with every step above it and its command line, what the chain ran just before, and the start of the script python or a shell runs.
- **Codex and Gemini guarded too** – *Settings ▸ Coding Agents*: the guard's hook and the read-only MCP server work with Codex CLI and Gemini CLI, not only Claude Code. Codex and Gemini can't ask, so Hostwatch's panel asks for them.
- **Clear Found from the chat** – say *clear everything in Found*, and a card shows how many entries would leave, by program. You forget them with Touch ID. Decisions and patterns stay.
- **Settings, redesigned** – a glass sidebar of eleven pages with search (⌘F, finds settings by the words you use). The HUD page previews the HUD as you set it, AI pages draw where your evidence goes, a dot marks every setting changed from its default, and each page has Restore Defaults. A change offers Undo for ten seconds.
- **Settings at a glance** – the sidebar shows each page's current value, such as HUD *On* or Models *Claude*, and an orange dot where something needs you. General opens with the collector, Full Disk Access, encryption and version, each problem with its fix.
- **One header for Launches, Files and Network** – the mode and *?* in the same place on each, no *…* menu, and every Overview card ends with its own page.
- **One bottom bar** – Events, Patterns, Stories, Network and Rules share one bar at the bottom, the same height and margins on every page.

### Faster and lighter

- **Running Now's charts rest between samples** – a new sample slides in for 0.6 s. The charts slid all the time, so the app drew every frame while the page was open.
- **Decision Log** – shows 100 decisions at a time, filters once per change instead of on every redraw, and redraws only the row you open.
- **Automatic suggestions every ten minutes or so** – not every 90 seconds, so they spend far less of your Claude plan. A random one to three minutes is added each time.
- **Smooth window resizing** – a step of a resize took 46 to 59 ms on Events, a visible stutter. Now about 9 ms on Events, Stories and Network, and 18 on Patterns and Protection. Hidden tabs no longer follow the resize, and the filter bar measures itself once instead of nine times.
- **Tabs answer the click at once** – a click shows the new tab's shape right away, and its page follows once its lists are ready. Before, the old page stayed on screen until then.
- **Events, Running Now and Agents switch at once too** – each stays ready once opened. Running Now's list of 800 processes appears in about 10 ms instead of 250, and hidden pages no longer redraw in the background.
- **Protection and Patterns sections switch at once** – a section draws in 25 to 70 ms instead of 90 to 240, each keeps its own scroll position, and hidden sections no longer redraw in the background.
- **The chat opens and closes without a stall** – the slide's worst frame took 132 ms to open and 81 to close, now about 50 each. Filling the window and going back to the side drop from about 100 and 80 ms to 60.
- **Events in batches** – the app takes the collector's events four times a second, reads each line's kind once at its start and no longer copies the buffer for every line: half the main thread's time on intake. Questions from the firewall and protection still go through at once.
- **Clocks only on screen** – *Idle 12 min*, a session's timeline and other words that follow the clock tick together, and not at all on a hidden tab.

### Fixes

- **Danger reads at a glance** – a dangerous verdict, story or sign is bright red with white words, its main chips inverted. Story, Ask AI and detail windows no longer wash red, and Stories cards stay neutral.
- **Larger session state chips** – Working, Idle and Paused read at a glance beside an agent session’s title.
- **Chat is the one glowing button** – Classify with AI and the other AI buttons glow only under the pointer.
- **No questions while your tests run** – what `swift test` or `xctest` starts goes on at once, watched and listed in Found. A Block still stops it.
- **Patterns keep every column in view** – with the inspector open, the last column no longer runs past the list's edge.
- **Hold is gone** – *Hold suspicious processes* froze the same launches Protection already holds, and the two answered the same event twice. Protection stays, and the page is now *Heavy Processes*.
- **Always Allow sticks for held launches** – a launch from a fresh fork could be judged as an earlier process with the same pid, so it missed your decisions, and Always Allow was lost. A build asked about codesign 10 times.
- **Counts on corners stay whole** – the Agents rail no longer cuts a session's count.
- **Collector log** – every line has a timestamp, eslogger's own messages included. Past 5 MB the log rotates, three old ones kept. A deleted log comes back.
- **The main window keeps its minimum size** – 1,240 × 720. It went down to a few hundred points and every page broke.
- **Firewall names more programs** – a connection not named at once is looked up again, a second longer, before the question: Chrome's network helper showed as an unknown program.
- **Running Now: click again to unselect** – a second click on the selected row unselects it and closes its panel. The menu reads *Watch Closely…*, without the name.
- **A script in the agent trace shows in full** – the step's title keeps its first line, opening it shows every line. Programs Claude Code runs on its own, such as keychain reads and git polls, no longer land under the command running then.
- **Devices reaching this Mac show their IPv4 address** – a try from an IPv6 link-local address (`fe80::…`) showed as an unknown device. The device now keeps its IPv6 addresses after the Mac's neighbour table forgets them, so the try lands on the device with its name and IPv4 address.
- **No light circling the Chat button or what is highlighted** – while the assistant answers, the chat shows it working. What it highlights gets a violet outline, with no dot running round it.
- **The chat opens at the latest messages** – on the side or in the whole window, not at the start of the conversation.
- **No tags instead of an answer** – when Claude wrote a lookup in its own `<invoke>` tool format, the tags showed as the answer. Hostwatch now runs it.
- **Patterns and Events line up** – a pattern on its own and one in a group start their columns at the same place.

- **A held AI button on a light window** – Chat and the other AI buttons show a clear violet tint with a thin edge, not a muddy grey.

- **⌘A no longer freezes the window** – selecting every row on Patterns or Events stays quick with thousands of them.
- **Calmer Patterns** – a slate blue page instead of pink, and groups as headings under a line, not grey tiles that looked selected.
- **Several selected rows read as selected** – one outlined block with a mark down its edge, not a stack of grey lenses, and *12 Selected ×* in the toolbar. Classify with AI's progress fits beside Pattern Composer, and its list button looks the same while it runs and after.
- **Stop in the chat** – the same round button as Send, not a wider glass one.
- **Pattern Composer** – a kind of work adds its words to yours instead of replacing them, and every kind you name is searched, not only the first.
- **Pattern Composer** – after you approve, its progress shows at the top of the page, not under the list. Patterns and the composer are purple instead of pink, and its button is smaller.
- **Chart scales beside the chart** – *100% · all 11 cores* and the other labels are in a column at the right, no longer on the data. The peak is said once.
- **A stopped Pattern Composer offers a way on** – leave out what the second check stopped on, change your words, or mark a doubted pattern Safe yourself with Touch ID. A *Leave out:* line keeps it off.
- **Pattern Composer's button fits its bar** – it stood taller than the Patterns toolbar.
- **Top processes by CPU** – no longer empty for a minute every half hour, when the newest process list was a full one.
- **Fewer repeat questions** – the second *Allow Once* of a pattern offers *Allow for This Session*. A git fetch is one pattern per host, not per repository. A program your test run started goes on when you don't answer, still watched.
- **Blocked, not Dangerous** – the status Always Block sets is called Blocked, which is what it does. Stories keep Dangerous.
- **Claude's own icon on agent sessions** – the installed Claude app's, small and on the line with where and when, so the topic gets the row's width. It replaces a large tile with an A.

- **Changes shows work in a worktree under /tmp** – an agent's edits there were taken for temporary files and left out.
- **Running Now has no footer** – the charts above the list already show CPU, memory and network.
- **Swift builds start again under Protection** – SwiftPM's package manifest runs from a temp folder and was blocked unasked as a dropper. Started by Apple's swift tool, it is now an ordinary launch your mode decides.
- **A question says what it is about at a glance** – network connection, program launch or protected file in a large tile and the kind's colour down the card's edge. Where it connects, what it runs or which file it opens sits on its own labelled line.
- **No blank events in the chat** – an address search, like your router's, matched the network map's own reports in history. They showed as empty rows of a process "netm", and the MCP tool refused them.
- **AI check notices name what they are about** – *Network connection*, *Program launch* or *Protected file* on a quiet first line in its colour, as a macOS banner names its app. The icon's badge is left for the outcome.

- **The assistant answers in your language** – the language of your question, not of what it looked up.
- **A clearer send button** – a true circle, solid with a white arrow when there is something to send and faint when not. The microphone beside it is the same size.
- **No story from a Swift build** – an agent's long command that edits files and builds a Swift package was a dangerous story: the command was judged by where it was cut, and Swift's own build step taken for a dropped program.
- **A long agent session shows at once** – its latest steps first, the rest in under a second instead of four or more. Going back to one is instant.
- **Agents sort by who works** – *Working First* replaces *Running First*, which looked the same as *Newest First*.
- **Windows fit the screen** – a long list scrolls inside Pattern Composer, Ask AI and the other windows. It could push the bottom buttons off the screen.
- **A prompt with hundreds of tool calls opens at once** – only the steps on screen are drawn. Opening its session froze the window for 2 to 4 seconds.
- **An agent you stop with Esc is waiting** – it read as *Working* until your next prompt, and the stop showed as a prompt of yours.
- **An agent that thinks isn't idle** – the sidebar, All Sessions and the menu bar now go by the transcript too, not only the session on screen.
- **Fewer false "outside its project"** – caches, package stores, logs and git's own files no longer count, git hooks still do.
- **Agent sessions hold still** – a chat that a front end or an IDE restarts stays one session, one-off `claude -p` calls and Claude Code's helpers stay out, the chips keep their order.
- **Agents already running show at once** – at launch the Agents view says it is looking, not that none run, and finds them in a second or two instead of up to a minute.
- **A huge agent transcript opens fast** – the trace reads its last 16 MB, not all of it (758 MB seen).
- **The agent graph's lines stay on their boxes** – no line over a box or beside it while the boxes move, the graph scrolls sideways, its panel hides.
- **Fold All and Open All follow the session on screen** – folding one session no longer flips the button on another.
- **Agent sessions named clearly** – the latest title, the repository and branch under it, and your last prompt.
- **Apple's own code counts as Apple** – Xcode's tools and the iOS Simulator's system no longer ask as an untrusted developer.
- **A shell line in pieces is read whole** – a quote inside a `-c` command no longer lets a calm start hide the rest.
- **Far fewer false stories** – the word `eval`, a `|` inside quotes or a file named in a command is no longer a sign.
- **Claude Code is known by Anthropic's signature**, wherever it is installed. Its commands are one pattern, not a warning each.
- **Old warnings about its shells are cleared** – what you decided stays.
- **Claude Code's long commands are recorded** – its own wrapper used up the space, so `curl … | sh` could go unseen.
- **Plain words** – "an app started a shell", not "LOLBin".
- **An agent running `curl … | sh` is now a story** – the steps of one command belong together.
- **One package's stopped attempts are one story**, not one each.
- **Times read in hours and days** – a threat list updated last week no longer says "10080 min ago".
- **The chat follows the answer** – the newest part stays in view as it arrives. Scroll up to read and it stays put. Scroll back or send again and it follows again.
- **A calmer Working** – an agent at work shows a breathing dot and *Working*, with light passing over it, as macOS shows work in progress. Running calls and live steps get the same soft pass instead of a light spinning round their edge. It moves in Core Animation and only while you can see it, so the app draws nothing for it.
- **No seam at the bottom of Events and Patterns** – the list's ground now runs under the ask bar's room and a trackpad swipe's overscroll, instead of stopping at the last row.
- **A grey main page** – the Events page sits on a quiet grey ground instead of a blue wash, so its rows and status colours stand out.
- **A round seal on empty panels** – the circle over *Select anything on the map* was drawn out of round. Empty states now share one plain round seal.
- **Blip thinks where the answer will be** – while the AI works on your question, Blip thinks in its place, instead of a spinner.
- **A calmer Chat button while the chat is open** – a faint tint and a hairline instead of a bright ring and a strong glow.
- **Clearer Protection cards** – Launches, Files and Network each wear their Events colour, with a seal and a line saying what they watch: programs that start, open the places you protect, or connect out.
- **Calmer questions** – a firewall or protection question no longer has a coloured stripe down its left edge.
- **Whole times in a narrow window** – the Events Time column no longer shrinks to the minutes or slides past the window’s left edge. Only Detail gives way, and Time widens for dates in Time Travel’s search.

## 0.28.1 – Questions in a deck

### Fixes

- **Light Mode reads clearly** – lists are no longer dark grey, and cards, rows and pills have more contrast.

## 0.28.0 – Questions in a deck

### New

- **Question pop-ups are a split card** – who's asking on the left, the AI's view and your answers on the right.
- **A burst of question pop-ups is one deck** – step through with ⌘[ and ⌘], or answer one program's all at once.
- **Claude's advice is one card** – the suggestion first, the risks as chips.
- **Ask AI about a story** reads the whole story, not only its last step.
- **Quieter AI notices** – a card, one line or nothing, per kind.
- **A comet circles an AI check** while it looks.

### Faster and lighter

- **Content cards are drawn once**, not re-blurred every frame – the same look for less work.
- **Switching tabs is quicker with many patterns** – the Patterns list draws only the rows on screen.

### Fixes

- **Fewer false "known malware" stories** – from GitHub release downloads and from pages a browser loads.
- **Stories mark threat-list entries the list has withdrawn.**
- **`npm run` in an install script may read `.npmrc`** – publishing and other secrets stay blocked.
- **Install script stories name the program that tried.**
- **The iOS Simulator no longer makes stories.**
- **An unknown program can be allowed only once.**
- **Always Allow warns when it covers any website.**
- **Plain HTTP questions name the site you asked for**, and reverse DNS never decides.
- **Question pop-ups** lose the dark frame and stay on screen after Ask Claude.
- **No alarm or password prompt after an update.**
- **Another copy's collector is taken over without a dialog**, and Start Collector shows "Starting…" until it runs.
- **Each Claude session keeps its own topic**, even in a shared folder.
- **Claude's card says "Asking Claude…"** until it answers.
- **Collector log lines have timestamps.**

## 0.27.0 – Holds without the app

### New

- **Holds survive Hostwatch being ended** – Strict keeps blocking, and you're told when it's back.
- **Links, clones, copies and moves of protected files are held** like opening them.
- **Hostwatch says when it can't see launches or files**, and the collector stops retrying in a tight loop.

### Faster and lighter

- **Connection scans format addresses about a third faster.**

### Fixes

- **No AI lets new unsigned code run by itself**, and machine text in prompts is marked as data.
- **More secrets masked** – Stripe, Google, Slack, webhooks, logins and random-looking keys sent to an AI.
- **Four rare thread races in the collector closed**, two of which could crash it.

## 0.26.0 – AI looks first

### New

- **AI looks at connections too**, and its questions show why.
- **Not watched, in Protection** – a switch on an app's card.
- **Urgent security notices**, and package alerts that always notify.
- **Decision Log** shows what the AI let through.

### Faster and lighter

- **Lower CPU, smooth minimize, instant Trust in Needs You.**

### Fixes

- **AI notices fit on screen** – three at most, the rest stacked.
- **Firewall stays on under heavy UDP**, and the collector survives a burst of connections.
- **Fewer false threat-list matches**, and one Needs You row per Homebrew tool.

## 0.25.1 – Quiet questions

### Faster and lighter

- **Smooth minimize from Patterns and Protection** – Found's badge no longer re-checks every connection on each redraw.

## 0.25.0 – Quiet questions

### New

- **One window for questions** – a burst of connections, launches or file reads fills a list beside the card, not ten windows.
- **Decision Log** – every answer, pattern mark, rule and mode change you made, with its time and details, in Protection.

### Faster and lighter

- **Smooth minimize to the Dock** – the window no longer redraws on every connection, and a hidden HUD draws nothing.

### Fixes

- **Eight ways to hide from Hostwatch closed** – planted files, a fake `launchd`, look-alike terminals, part-name
  exclusions, forged DNS names and more.
- **Commands that print your data ask first** – Touch ID or your password, and each run is logged.
- **Unblocking on the network map clears the red at once** – not a week later.
- **Starts in seconds again** – patterns from older versions are regrouped in the background, not before the window.
- **Faster start after an update** – a collector macOS refused is registered again at once, not after 20 seconds.
- **Found lists only what's left to decide** – what your rules or your own marks already stop stays out.
- **Firewall questions stay centred** – the list opens beside the card without pushing the window left.
- **Questions don't steal your typing** – a new one waits on top until you click it, so Return in another app can't answer it.
- **One chime per burst** – five questions at once make one sound, not five.

## 0.24.1 – Fewer questions

### Faster and lighter

- **Needs You and Rules scroll smoothly** – rows built as you scroll and redrawn only when they change.

## 0.24.0 – Fewer questions

### New

- **Homebrew tools checked at the source** – a genuine tool's own files, trusted once you approve its formula.
- **Programs you build are grouped** – one row per project in Needs You, still yours to decide.
- **Port scans from this Mac** are a story.
- **GitLab tokens and OrbStack SSH keys** guarded like other credentials.

### Faster and lighter

- **967 fewer patterns** – calm command lines and local ports grouped. Your decisions move with them.

### Fixes

- **Needs You tells the truth** – upgraded tools, removed programs, who started what.
- **One design system** – capsule buttons, window titles over a soft blur, Check Now shows progress.

## 0.23.0 – Package guard

### New

- **Uploads on your network** – a large upload to a device on your network that isn't yours is a story.
- **Not a Threat** – replaces Always Ignore. Only that story's exact signs stop counting.
- **Malicious packages** – every project's lockfiles checked against OSV's malicious-package list for npm, PyPI,
  Go, crates.io, RubyGems, Packagist and NuGet. A match is a Dangerous story. In Protection ▸ Packages.
- **Malicious installs stopped** – in Ask, installing a listed package or running its install script is stopped
  before it starts, and so is Claude Code installing one. Strict also quarantines one that arrived anyway.
- **Install scripts contained** – scripts can't read your keys, change startup files or start AI assistants, and
  reach only package registries. Lookalike names are flagged. Optional check for brand-new packages.

### Fixes

- The firewall no longer turns itself off when the Mac sleeps or changes networks.
- Fewer false stories: no threat-list matches on local or CDN addresses, one match tells one story a day, `aws` and
  `kubectl` reading their own sign-in aren't credential theft.
- Blocklist and address-only matches need a second sign. Everyday activity and a browser reaching a new domain
  no longer count.

## 0.22.1 – Alerts when protection stops

### Fixes

- Grey columns in Events, Running Now and Patterns are easier to read.

## 0.22.0 – Alerts when protection stops

### New

- **Alerts when protection stops.** A notification, a red dot in the menu bar and a banner in the window when the
  collector or the network filter stops by itself.
- **Questions show why.** A connection question shows the command behind it, such as `git clone`.
- **Events and Patterns redesigned.** Glass cards, details beside the list, no header. Parent comes before Process.
- **Patterns toolbar.** Seen Once is a separate switch, Mark Selected sits with the selection tools.

### Fixes

- The network map links only to stories that still exist.

## 0.21.0 – Rules per app

### New

- **Rules for each app.** Give one app its own firewall and file rules: what it may reach, which folders it may
  open. They win over the global rules, which apply to every program.
- **Clearer Protection pages.** Files and Network Firewall each open with their state, their activity and what they
  found most.
- **A faster Found page.** Grouped by program, with filters, search and Decide All. An entry leaves the moment you
  click, and the list stays in place.

### Fixes

- YouTube and other big social networks are no longer flagged as malware.
- Always Block in a firewall question blocks only that site, not the program's whole internet.
- Unblocking takes effect at once.

## 0.20.0 – Who did it

### New

- **Patterns say who did it.** A tool's or interpreter's pattern names the app or AI agent behind it:
  `node via Cursor reads ~/proj/.git/*` and `bash via Claude Code reads /tmp/*` are decided apart, so a Safe for
  one no longer covers the other. Who is only named when the kernel's facts prove it: Claude Code by its code
  signature, never its name, and an app only when no agent is anywhere above. Otherwise nobody is named. Your
  decisions carry over: each new pattern starts with the one it had, and your rules still match. The AI is told who
  did it too.
- **Everywhere, in your destinations.** The first card covers every destination, your network too: block all of one
  program's traffic with Always block (its helpers included, whatever else you allowed), or set it to Block and
  only the programs you always allow there connect (in Ask and Strict). It's set apart at the top as the base rule.
- **Firewall rules take effect at once.** Unblocking an app, a domain or Everywhere used to leave the collector's
  remembered answers in place for up to a minute (five for an allow).
- **One list of your destinations.** Domains, addresses, devices and ports are one list with one Add Domain or
  Address…, every entry a card of the same kind. Blocking an address both ways (incoming too, whatever the
  firewall's mode) is a choice on its card, where it used to be a second, separate way to add the same address.

### Better

- **Ask AI in Liquid Glass**, like the Network page: soft colour behind the page that takes the verdict's colour
  once Claude answers, a clear title bar, the evidence as a card, recent activity as tiles, an "Is this safe?"
  prompt before you ask, and Ask Claude with the violet AI light. Evidence for the AI opens from its whole bar, not a
  small arrow. A story's chain, a domain's details and a launch chain get the same look, and a launch chain's
  origin and this event read clearly whatever your accent colour. The verdict card lost a stripe that stuck out
  past its corners, and Ask Again stays on one line.
- **The Events list in Liquid Glass.** Its ground and stripes match the Patterns list, the selected row is Liquid
  Glass instead of the system's blue (and keeps its text colours), group bands are soft tiles, and the column
  header has the system's blur.

### Faster and lighter

- **No more helper programs every half minute.** The network map reads routes and the devices on your network
  straight from the kernel instead of starting netstat, arp and ndp, and pfctl starts with none of the collector's
  connections. The collector uses a little less of your Mac.

### Fixes

- **A cleaner right-click menu in Events and the HUD.** Each item has a small icon, none ends in "…", the actions
  don't repeat the program's name (Watch Closely), and Exclude names what it hides by its short name, never a full
  path (Hide “curl”, Hide Folder “Documents”).
- **Hostwatch no longer shows up on the network map** connecting to other apps' destinations. A helper it starts is,
  for an instant, a copy of the collector holding its sockets (the firewall's relayed connections among them), and
  those were counted as connections of a program called Hostwatch at `/sbin/pfctl`. They are left out now, and what
  was stored from them is removed (patterns too, unless you decided one).
- **Classify with AI works again after a Cancel.** Cancelling left a note that stopped the next run before it asked
  anything, so pressing the button again showed nothing. A cancelled Claude answering late no longer ends the run
  you started next either.

## 0.19.1 – A lighter, smoother window

### Faster and lighter

- **Minimizing is smooth again.** On the network map and Stories the window dropped frames on its way to the Dock.
  Their glass is now drawn together, the way Protection's always was, and it looks the same.
- **The network map rests when nothing changes.** It was rebuilt nine times on every redraw. Now it's built when
  something new arrives, and with the map open Hostwatch uses about half the processor time it did.
- **Hidden pages hold still.** While the window is minimized, covered or on another tab, the Events list and the map
  wait, and catch up the moment you're back.
- **A lighter HUD.** Its "needs a look" card and its rows are kept between redraws instead of rescanning the list.

## 0.19.0 – Endpoint Security and Swift 6

### New

- **Protection stops things before they happen.** Apple granted Hostwatch the Endpoint Security entitlement. In Ask
  and Strict, macOS now holds a launch, or an open in a protected place, until Hostwatch answers: a blocked program
  never starts, a blocked file is never read. Your shell just waits for your answer instead of saying "Job has
  stopped". What Hostwatch can settle by itself never waits, and without the app everything goes on.
- **Finish updating Hostwatch.** When the part that works in the background is still an older one (or another copy's,
  in Downloads, say), Hostwatch offers to replace it, so the update really brings Endpoint Security.
- **Ports on the network map.** A destination's and a program's details list the ports their connections went to,
  with what usually speaks there ("443 HTTPS, 5223 Apple Push"). Destinations carry their kind of traffic as small
  tags, and the full lists have a Ports column.
- **Classify with AI says what happened to each pattern.** Decided, or still New with the AI's suggestion and why:
  high-risk, sent back to you, a program that runs anything, or AI answers waiting for you in Needs You.

### Better

- **Liquid Glass throughout.** The selected tab is a glass lens. Stories, Needs You, Rules and Decisions are glass
  cards with a seal in their colour. The network map sits on a glass card over soft colour, with a new details
  panel, lines that fan apart instead of bundling into one, and a second click that clears a selection.
- **Classify with AI** is a glass button with a violet light inside that wakes on hover.
- **A story's steps** open from a whole bar, list each connection once, and read left to right.
- **Readable badges.** Counts on orange carry dark digits, plain counts are a soft capsule in the text colour.
- **Process Details** on the map opens and closes from the same button, and takes only the room it needs.
- **The Claude session mark** in Events is a tile like the kinds beside it.

### Faster and lighter

- **Endpoint Security, directly.** The collector hears about launches and file opens straight from macOS, without
  running Apple's `eslogger` beside it. One process fewer, less work per event. Only the collector carries the
  entitlement, from its own bundle inside the app, so the app itself is signed as before and your data key stays
  where it was.
- **Running Now's charts stay smooth**, 30 minutes included: worked out once per sample, drawn in 15-second steps,
  and moving the pointer no longer redraws them (it took up to 88% CPU).
- **Switching tabs** no longer rebuilds the hidden ones (the network map alone cost 150 ms a switch).
- **Swift 6.** Hostwatch builds in Swift 6 language mode: a data race is now a compile error, not a rare crash. A
  race in Watch Closely's command-line tool was found and fixed on the way.

### Fixes

- **Your data key is never replaced.** If Hostwatch can't open its key file, it now says so and writes nothing,
  rather than making a new key over it, which made everything saved before unreadable. A failed Secure Enclave call is
  retried first. Rules saved before files were encrypted are encrypted now.
- **Allow Once and Block Once** answer this run of the program only: running it again asks again.
- **Settings** says plainly that the collector runs as a background service.

## 0.18.0 – UI improvements and bugfixes

### New

- **A new welcome guide.** Seven short pages, each with its own picture: what Hostwatch does, the window, how you
  decide, the learning day, which AI helps, a few settings and Protection. The choices on it are the settings
  themselves, so you can set Hostwatch up before it starts watching.
- **Choose your AI on day one.** On this Mac only, this Mac first (the default) or Claude, with whether the local
  model and Claude Code are ready. When you pick Claude, Haiku is used until you choose another model.
- **The learning day can be off.** Nothing is learned for you then, and every new pattern waits for your decision.
  Settings says so, and Learn This Mac Again turns it back on.
- **Answer a connection once.** The firewall's question has Block Once and Allow Once beside Always Block and Always
  Allow. Once answers this connection, and the program's next try of the same kind (curl trying the name's
  other address), then running it again asks again.
- **Show in Timeline shows the story.** The list narrows to the story's own events, with a bar that names it and
  brings everything back.
- **Running Now has charts.** CPU, memory and network over the last minutes, as three cards above the list, each
  split into the ten programs that used the most, an app with its helpers counted as one. Network shows received above
  the line and sent below it. Click a program to see only it. Time Travel shows them too, at the playhead.
- **A window for new versions.** What's new, by section, with the release page one click away. Nothing is installed
  by itself.
- **Questions say what they are.** A band in the kind's colour across the top of each one: Network connection,
  Program launch or Protected file. The windows are more square, with the answers in two groups,
  block on the left and allow on the right, all four alike so none looks like the right answer. Return answers Allow
  Once, so a reflex keypress never decides for good.

### Better

- **The Claude Code guard asks far less.** Tuned against a real week of work, about two thirds of its questions are
  gone: code in a heredoc or a Python file isn't read as shell commands, a variable set just before isn't "maybe
  empty", and AppleScript only asks when it shows a dialog, types keys, runs commands or deletes.
- **Hostwatch's own AI isn't stopped by Hostwatch.** Its calls to Claude run without a question, and Claude Code
  sending its context to Anthropic no longer counts as a large upload. Claude started by anything else is checked
  as before.
- **Claude is called claude**, not after its version (2.1.327) in every list, question and story.
- **A new Protection overview.** A soft backdrop in the state's colour, and five facts under it: how many areas are
  protected (Watch only rehearses, so it doesn't count), the program stopped last, protected places, questions
  waiting for you and how long Hostwatch has watched. The charts are redrawn: rounded bars on a faint track for every
  hour or day, questions in a calm blue, each card on its own scale, and an area that's off offers Turn On Watch.
- **Clearer windows.** Full Disk Access, the collector-off banner, the firewall question and the story buttons
  follow the same Liquid Glass style. Long commands can be opened in full and copied.
- **Network opens on the map.**

### Faster and lighter

- **Switching tabs is quicker.** Bars that came and went above every tab made all of them lay out again. Back to
  Events went from up to 355 ms to about 80, and the other tabs are built ahead so the first visit is quick too.

### Fixes

- **Settings that change what Hostwatch trusts can't be set from outside the app.** Four developer switches
  (another collector socket, signing database or own bundle, signing rules off) work only in debug builds now.
- **YouTube and social networks aren't called malware.** A threat list naming one of their shared addresses no
  longer flags a connection that names the platform, and the big social networks join the platforms never flagged.
- **Details… on the network map opens for every destination**, including one that was always blocked or that
  Hostwatch knows only from its traffic.
- **A connection question names the domain**, not only its address, when the program connected the moment its
  lookup returned (`curl test.ua`).
- **The zebra stripes match the rows** in a list that re-sorts itself, such as Running Now.
- **Reset ignored chains shows that it worked.**
- **A deleted story stays deleted** while its chain is still running.

## 0.17.1 – A map of your network

### Fixes

- **No crash when an AI session resumes.** Starting `claude --resume` could quit Hostwatch: the new process sometimes
  got the process number of an earlier Claude session it remembered, and two sessions with one number stopped the app.
  Now the earlier one gives way, and a session seen twice is one session.

## 0.17.0 – A network map: who reaches this Mac, what leaves, and where

### New: the network map

- **See your network.** The Network tab has a Map. On the left, the devices on your network and the addresses that
  tried to connect. In the middle, the programs listening to the network and the programs going out. On the right,
  the way out (the router or a VPN, a split tunnel as its own) and the destinations. Lines are thicker for more,
  red dashed when blocked or refused, orange when new. The map shows the network the Mac is on now, in any range.
- **Every device named.** Its maker from its hardware address (a registry shipped with Hostwatch, never looked up
  online), its model and name from what it announces: iPhone, MacBook Pro, Apple TV, a printer.
- **Select anything** to follow its flow and see its details: a destination shows every program that reached it, a
  program its destinations, a device its addresses and the ports it tried. *Process Details* opens the panel Events
  shows. Click "and 12 more" for all of them in a table. The window's search filters the map.
- **Block from the map.** Right-click a device, an address, a port, a program or a domain. Devices and addresses are
  blocked both ways in every firewall mode, and the router never. What you block turns red at once, and every block
  is listed in Protection ▸ Network.
- **Upload watch.** The map counts how much each program sends and where. *Data Sent* redraws it by bytes, and a
  **Large upload** story fires when a program sends 100 MB or more in an hour to somewhere it first reached today.
- **Networks you trust.** Name each network and say whether you trust it. On one you don't, like a café, other
  machines can't reach programs listening on all networks, the firewall asks, and anyone trying to connect raises a
  story. A new network waits for your answer, and moving between home and work raises no false alarms.
- **Who tried to connect.** The Network tab's badge counts the addresses that tried to reach this Mac since you last
  looked. Mark them as seen or clear them.
- **Time travel on the map.** The toolbar's Time Travel works on the Network tab, and *Show: New* keeps only what
  wasn't there the week before.
- **New stories:** a port scan from your network, a new device reaching this Mac, the router's hardware address
  changing, a large upload. Hostwatch only listens. It never scans your network.

### Design

- **Stories and Watch Closely in Liquid Glass:** a clear title bar, glass cards (the story's tinted by its severity),
  and a floating glass bar for the actions. Domain details and Ask AI share the same cards.
- **A quieter status bar.** The History size at the bottom of Events is plain text, still a click away from Finder.

### Fixes

- **Steady lists.** Nothing on the map or in its lists jumps when you select it or when counts change.

## 0.16.0 – A learning day, AI that checks first, and a window that fits

### New: the learning day

- **Hostwatch learns this Mac for a day.** For its first 24 hours (or 3 or 7 days, in Settings ▸ Detection), it
  learns what is typical here: ordinary activity of signed apps is trusted, and what other signed programs do again
  and again is decided by the on-device AI, so few patterns are left for you to classify. One-offs wait, and shells,
  your sensitive files and anything unsigned, downloaded or high-risk are never learned. The menu bar shows how long
  is left, and *Extend by a Day*, *End Now* and *Learn This Mac Again* are in Settings.
- **A welcome guide on the first launch.** Five short pages: what Hostwatch does, the five tabs, how your decisions
  work, the learning day, and how Protection starts. *Help ▸ Welcome Guide* opens it again.

### New: Protection

- **AI checks paused programs first.** With Protection on Ask, a launch or file access Hostwatch doesn't know is
  first looked at by the AI you chose (on-device or your own server). If it's sure the program is safe, it goes on,
  this time only, and you aren't interrupted. A glass notice at the top right shows "Checking … with AI", with a green
  progress ring filling over the seconds the program waits, then "allowed by AI", even with every window
  closed. Otherwise you're asked, with what the AI said. Shells,
  interpreters, high-risk programs and your sensitive files are always yours to decide. Turn it off in Settings ▸ AI.
  The question shows the AI's conclusion as a card: its verdict in colour, its confidence and its reason.
- **Block Once.** The question about a paused program offers the same choice on both sides: *Always Block* (marks the
  pattern Dangerous), *Block Once* (stops it this time, decides nothing), *Allow Once* and *Always Allow*.
- **Protection has its own tab.** The Rules tab mixed decisions about patterns with protection. The Protection tab
  holds Overview, Protected Files and Folders, Network Firewall and Found, every page in Liquid Glass panels. Found
  is the one place to decide what was found, launches, files and connections, instead of connections being listed
  twice: the Network Firewall page says how many are left, with *Review in Found*.
- **Always allow or always block a program in a place.** Every protected place, built-in or your own, now reads as
  a sentence: the programs expected there, *Any other program: Ask me or Block*, and an **Add Program** button to
  always allow or always block one, your choices shown as chips under it. Your decision, before patterns and AI.
- **Your destinations.** On the Network Firewall page, add a domain or IP address and decide it the way you decide a
  protected place: *Any other program: Firewall decides, Allow or Block*, plus programs you always allow or always
  block there. Before threat lists and patterns, the most specific destination decides.
- **Clearer charts.** Choose *24 Hours*, *7 Days* or *30 Days* for all cards at once. Each card's numbers add up what
  its chart shows, the cards share one scale so they compare honestly, and VoiceOver reads every bar and offers an
  Audio Graph. In a large or full-screen window the charts grow into the spare height.
- **Found clears itself, and in bulk.** Entries that don't happen again leave Found by themselves: a launch or file
  question after a week, something that would be stopped after a month, a connection not seen for a week. A *Forget*
  menu, for launches and files and for connections (in Found and on the Network Firewall page), clears the questions,
  what's older than a day, or everything at once. Decisions, rules and patterns stay, and anything that happens again
  comes back.

### New: Patterns and the window

- **Patterns fit the window.** The Patterns tab has a sidebar with All Patterns, Needs You, Rules and Decisions, and
  carries the badge for what waits for you. Each pattern takes two lines in four columns: the process over its
  pattern, who decided over the signer and reason, the count over when it was last seen. *View ▸ Two-Line Rows*
  switches back to the one-line table.
- **Collapse the sidebar to icons.** The Patterns and Protection sidebars fold into a narrow glass rail of icons,
  keeping the current page highlighted and the badges in view. The small button beside the sidebar's title or *View ▸
  Collapse Sidebar* (⌃⌘S) switches, and each tab remembers its choice.
- **A clearer menu bar.** Menus are named for what they act on: *History* (Time Travel, the list), *Selection* (Ask
  AI, Watch Closely, Show Launch Chain, Mark As, Exclude) and a new *Protection* menu with every security switch:
  whether you're protected, a timed pause, each area's mode, holds and the collector. *File ▸ Export Events…* saves the
  list or the selection as JSON lines. The menu bar icon says whether you're protected and offers a timed *Pause
  Protection*.
- **Quieter buttons.** Actions that looked like blue web links are buttons now, styled like the rest of the window.
- **A tidier toolbar.** The Settings button is back, the Protection tab has no search field since it has nothing to
  search, the selected tab stands out with any accent colour, and the Events switches show their icons.
- **The HUD starts hidden.** A new install opens with the window and the menu bar icon only. Turn the HUD on with
  *View ▸ Show HUD* (⌃⌥⌘H) or from the menu bar icon. A choice you already made stays.

### New: security documents

- **A security policy and a threat model.** `SECURITY.md` says how to report a vulnerability privately. A new docs
  chapter, *Threat model and attack coverage*, says what Hostwatch defends against and what it doesn't, its known
  weaknesses, and which MITRE ATT&CK techniques it alerts on, can stop, only records, or misses.

### Fixes

- **A pause your terminal doesn't notice.** When Protection pauses a program you started in a terminal, the shell no
  longer reports "Job has stopped" where macOS allows it: the collector suspends the program in a way the shell can't
  see. macOS refuses that for its own tools such as curl, which are paused as before, and the question then tells you
  to type fg after Allow to bring the program back to your terminal.
- **The HUD keeps its shape.** When a heavy process or a flagged event appeared at the top, the list pushed the bottom
  line and the rounded corners out of the HUD. The list now gives way instead.
- **One question at a time.** A command such as `curl https://example.com` raised a launch question and a connection
  question at once. The connection question now waits for your launch answer: block the launch and it goes, allow it
  and the connection question follows, saying you just allowed the program to run.
- **Pausing the list no longer pauses detection.** *Pause Live Stream* dropped every event while it was on, with no
  time limit, so patterns, stories and threat lists stopped until someone resumed it. It is now *Pause List*: the list
  stops so you can read it, detection goes on, and what arrived meanwhile appears on resume.
- **Fewer false "known malware" alerts.** ThreatFox lists single malicious files on GitHub, Telegram, Discord, Steam,
  Dropbox and similar platforms, and Hostwatch flagged the whole platform. A platform anyone can publish to is no
  longer flagged by one file on it, nor is a host shared by three or more malware families. Earlier alerts for these
  hosts are cleared.
- **Every page fits a smaller window.** The Events and Patterns bars drop their captions and show icons when space is
  short instead of cutting off, and the Protection cards wrap. The window can't be made smaller than 1,240 × 720
  points, where the whole toolbar fits.

## 0.15.0 – Protection, and the AI you choose

### New: Protection (Rules ▸ Protection)

- **Launch and file protection.** Hostwatch decides launches, and programs reaching protected files, the way the
  firewall decides connections: your pattern decisions first, then risk, then macOS's own programs. Each area, and
  the firewall now beside them, has four modes. *Watch*, the default, stops nothing and shows what would be stopped:
  Events marks it, and *Found* lists it to Allow or Block before anything is enforced. *Ask* and *Strict* act now,
  before Apple's Endpoint Security approval: a blocked program is stopped and a question pauses it on a glass panel,
  a few milliseconds after it starts or opens the file. Only your own programs, never the system UI, terminals or
  Hostwatch, and a paused program goes on if you don't answer.
- **Protected files and folders.** Seven groups (SSH keys, developer credentials, keychains, browser passwords and
  cookies, Messages and Mail, privacy settings and accounts, autostart locations), plus your own folders and files
  with *Add Folder or File…*. Expected programs pass, everyone else is asked about or blocked.
- **An Overview you read at a glance.** A coloured shield and one sentence for the state, with its next step:
  *Start Watching* when all is off (it stops nothing), then a pause. A card per area (Launches, Files, Network) with
  its four modes, what the chosen one does, today's numbers, a 24-hour chart and how many it found, and what was
  actually stopped kept apart from what only would have been. How the modes act is behind the Help button.
- **The firewall lives here now.** Its settings left Settings for a *Network Firewall* page built like the rest:
  the mode, the relay's status, numbers, what waits for you, what it found with Allow and Block, and **Your rules**,
  the full list of what you blocked, allowed despite a threat list, or asked to be asked about again, each with
  Unblock or Remove. *Clear List* became *Forget Seen Connections…*, in a menu, and never touches a rule.
- **A sidebar for Rules.** *Patterns* (Needs You, Rules, Decisions) and *Protection* (Overview, Protected Files and
  Folders, Network Firewall, Found), with badges only where something waits for you.

### New: AI and classification

- **Choose your models.** Settings ▸ AI picks the local model, Apple's on-device model (*General* or *Content
  Tagging*) or any OpenAI-compatible server (Ollama or LM Studio on this Mac, or a cloud endpoint, with a *Test* and
  the key stored encrypted), and the Claude model (Claude Code's default, Opus, Sonnet or Haiku).
- **Better triage.** The AI sees who started a pattern's example (the launch chain and command line), where each
  program lives and who signed it, its history, and warning signs Hostwatch checked itself. When there's a warning
  sign, a local model's Safe is never taken. Measured with the new `Hostwatch --triage-benchmark`: Apple's model
  settles 50% of ordinary patterns (was 15%), and no model settles an attack-shaped pattern Safe once Hostwatch's own
  rules apply.
- **Classify what you see or pick.** *Classify with AI* takes the rows you selected or, with nothing selected, every
  row the list shows (and selects them). Right-click rows, a selection or a group for the same. Reopened patterns are
  included when you ask, and the AI is told why they came back.
- **Watch it work.** A live list shows the pattern being asked about and every answer as it lands.
- **Apply the Verdicts applies them.** Your click on Apply is the decision: every answer of that run is applied,
  recorded as yours, Safes for shells, curl or codesign included. Without that click, an AI's Safe applies to such a
  tool only for its reads of your own project folders, and Patterns says why the rest wait for you.

### New: the window and the HUD

- **The HUD reads at a glance.** What needs a look first, then the stream in words with repeats folded (*read 12
  files in Shortcuts.app*), colour only on New and flagged rows, relative times, one quiet resources line, and Pause
  and Open in the header. Drag it from anywhere.
- **Questions say who started the program,** on Liquid Glass cards: the launch chain as a short trail and the
  program's command line.
- **Event details in a panel** under the list, as in Running Now, instead of a new window.
- **Show Launch Chain opens a window:** where the process came from in a sentence, then the chain from launchd down,
  with icons, pids and command lines.
- **A quieter window.** Kind filters without running totals, Clear and Settings in their menus, the heavy-process
  banner folds into Running Now, names in the system font, tab badges and the menu bar only for what needs you.

### Fixes

- **A threat-list block said "Blocked by you", and Allow did nothing.** It now says *On a threat list* with the
  reason, and *Allow Anyway…* asks once, then lets that program reach that domain (undo in Network or Your rules).
- **Allow did nothing** on a destination you blocked for an app (the block now lifts too), and on Hostwatch's own
  connections (their pattern is now recorded first).
- **Apply the Verdicts on a selection changed nothing** when the AI had already answered those patterns.
- **The HUD sometimes wouldn't move.**
- **The tabs shrank to "R…",** and in Events a status marker overlapped the status pill.

## 0.14.0 – Who started it, and a lighter Events list

### New

- **Who really started it.** Right-click an event ▸ *Show Launch Chain…* lists the process's parents up to launchd,
  each with its command line, and names the origin (terminal, app, AI session, launchd…). It is rebuilt from the
  recorded launches and process lists, so it works after the parents have exited, where the old chain stopped at
  "(exited)". Ask AI's evidence carries the same chain.
- **Block one domain for one app.** In the Network tab, right-click a domain ▸ *Block for an App* lists the apps that
  reached it, or right-click a connection ▸ *Block example.com for Slack*. Until now Block marked the app's network
  pattern, which for an ordinary app is the whole web. The rule covers the domain's hosts (`api.example.com` under
  `example.com`), wins over a Safe pattern, shows as *Blocked by you* with an **Unblock** button, and needs the
  firewall in Ask or Strict to stop anything.
- **A Parent column in Events** names the program that started the process ("zsh", "Claude", "launchd"), for file
  and network events as well as launches. The PPID column stays for the number.
- **The Time column shows hundredths of a second** ("14:05:09.48"), so events a burst apart read in order. The
  collector stamps to the microsecond: the full stamp is in the cell's tooltip and in exported history.
- **Grouping reads at a glance.** By Process and By AI Session group rows are section headings across the whole row:
  the program's icon or the agent's mark, the title and the session's facts, then *Only this session* and
  *Patterns* (on Patterns, *Mark all Safe…*), the worst status and the count. Events, Patterns and Running Now share
  one list style and the toolbar's *Show* and *Group* controls. Groups open when shown, and one you fold stays
  folded while the window is open. In Events the Session column is gone: an AI agent's event carries the maker's
  mark (Anthropic, OpenAI, Google, Cursor) next to its kind, with the session in the tooltip.
- **The heavy-process card is one line** for one process: the program, what it uses (CPU, memory, for how long) with
  the heavy measure in orange, and *Ask AI…* (its arrow has Show in Finder and Copy Path). Several processes fold
  into one summary line.
- **New icons for connections and files**, a globe and a document with text, in small tiles of their colour.
  Launches keep their play triangle.
- **A quieter resource strip** under Events and now Running Now: thin grey graphs like the text around them, orange
  or red only when the CPU is busy or memory is under pressure.

### Faster and lighter

- **The Events list is an AppKit table now.** The SwiftUI table built eight views for every new row and tore them
  down as rows scrolled off, which under a busy coding agent cost a quarter to half of a core. The new list reuses
  its cells, and only the list, its counts and the footer redraw when events arrive, not the whole window. Measured
  with an agent at work: 7–19% of a core instead of 25–45%. Same columns, menus, sorting and Time Travel.
- **Less work per event elsewhere too.** AI-session counters reach the window at most once a second, pattern counts
  every five seconds, the Show counts are made in one pass with the rows, and events arrive in batches twice a
  second instead of five times.

### Fixes

- **Forget in the Network tab let a blocked destination straight through.** It reset your Block to New, and a
  trusted app's web pattern (or a macOS service's) passes without asking when nothing is decided, so the next
  connection was simply allowed. A forgotten destination is now asked about again until you decide, ahead of
  rules, AI verdicts and routine trust, and Forget also lifts a Block for an App on it.
- **Marking several selected events Safe marked only one, or nothing.** The Events right-click menu acted on the row
  you clicked. Inside a selection it now acts on all of it. And an event whose pattern had since been combined into
  another (by you, or by the automatic tidy) showed the combined pattern's status but couldn't change it.
- Multi-line commands (shell scripts) showed as an empty or clipped Detail in Events. Line breaks now show as ⏎.
- With Events grouped, a selected event flickered between selected and not as new events arrived.
- Running Now's footer said *Memory 40 GB* on an 18 GB Mac: it added up every process's footprint. It now shows
  memory used as Activity Monitor counts it.
- The Events footer no longer says *5,000 events* all the time: the count shows while a search or filter hides
  events, and *from before the restart* counts down as live events replace the restored ones.
- The Events column legend matches the Patterns tab's, without the extra lines above and before it.

## 0.13.0 – No password at launch, encrypted at rest

- **Everything Hostwatch keeps is encrypted now.** Patterns, stories, domains, sessions, rules, logs and the whole
  activity history are sealed with a key kept in a keychain item that only Hostwatch's own code may read (the
  Secure Enclave takes over once the build is provisioned for it). Another program running as you, an AI agent included, can't read your
  activity. Older files still read and are rewritten sealed as they're saved. `zcat` on history files is replaced by
  `Hostwatch --export-history`. Settings ▸ General shows the state.
- **A new identity: `tech.hostwatch.app`** (it was `local.hostwatch.app`). Your settings are carried over on the
  first launch and the data key is re-stored under the new identity (one keychain dialog: choose *Always Allow*).
  macOS keys Full Disk Access by identity, so grant it once more; the setup window shows how. The collector service
  is registered again under the new identity (your password once). If you installed the first 0.13.0 build (before
  November 8), its registration stays in launchd and never runs: remove it once with
  `sudo launchctl bootout system/local.hostwatch.collectord`.

- **The collector is a background service now.** It's registered once (your password), approved once in System
  Settings ▸ Login Items, and from then on macOS starts it at boot by itself, as root, including after an update.
  Hostwatch just connects when it opens: no password at every launch, and *Open at login* really means watching
  from login. *Settings ▸ General ▸ Remove…* unregisters it. A build without a Developer ID signature keeps the
  old admin prompt.
- **Only Hostwatch may talk to the collector.** Every connection must come from Hostwatch's own signed code (checked
  through macOS code signing with the kernel's audit token), not just from your user account. With no app connected
  the service goes idle: no `eslogger`, no packet capture, firewall off, until Hostwatch opens again. After an
  update it restarts itself as the new version.
- **Coming from 0.12.0 or earlier:** the first launch asks for your password once more, to register the service; the
  old temporary job is left loaded but idle and disappears at the next restart.

## 0.12.0 – AI sessions, two thirds fewer patterns

**New**
- **AI sessions.** Claude Code (and the Cursor agent, Codex, Gemini CLI) is followed as one session: the agent and
  every process it started. Group Events or Patterns *By AI Session* and each session is one row, named the way
  `claude --resume` lists it (the topic, then project · branch · time · counts) with a small mark for its maker, and
  its events or patterns under it. Right-click a session for only its events, or its patterns. The Events table has
  a *Session* column, a Network destination a session reached says *via Claude · project*, a story inside a session
  starts with its name, and Time Travel replays sessions from history. Running Now groups the same way, with the
  numbers added up per group. Sessions are named from Claude Code's own transcript, with or without the guard hook.
  For Claude: the MCP tool `agent_sessions`.
- **Patterns you can read.** The Pattern column wraps instead of cutting off, and an inspector beside the table
  shows the selected pattern in full: what it means in plain words, the exact text (selectable), who decided it and
  why, when and how often, the last example, the signer, and the mark buttons.
- **Rules in plain words.** Every learned rule and proposal says who does what and what happens then: *git reads
  anything under ~/Documents/ProcessHUD → Safe: decided for you, never asked about*. A proposal lists what approving
  changes, and the glob is behind *Details*. Baseline rules say what they trust.

**Fewer patterns, same detection**
- What macOS's own programs read is one pattern per program instead of one per folder. What a tool reads inside a
  git project is one pattern per project, a scratch tree in `/tmp` is one, a Homebrew formula's tree is one, and
  temp files with random names are one per name. A shell starting plain tools (`awk`, `cut`, `ls`) is one pattern
  per folder. On a real Mac: 21,172 → 7,600.
- Still specific: writes, sensitive places (SSH keys, keychains, cookies, browser logins), shells and interpreters
  reading files, and every launch of a tool attackers use (`curl`, `osascript`, `security`, `sudo`…).
- Your store shrinks by itself on the first launch. Only patterns decided automatically are merged, and your decisions,
  rules and AI verdicts stay as they are. `Hostwatch --regroup-report` shows what would change.

**Fixes**
- Switching tabs is immediate: a visited tab stays alive instead of being rebuilt, and its table is never detached
  from the window (a switch cost up to a second before).
- The tab bar keeps its titles after leaving Events, and the Show filter on Patterns is a row of buttons again.
- Columns resize on Events and Patterns (a click watcher on Patterns used to cancel the drag), and every Events column
  has room to grow. Clicking the selected pattern again deselects it, and Escape clears the selection.

**Licence**
- From this version Hostwatch is source available under the PolyForm Shield License 1.0.0: free to use, change, fork
  and share, at home and at work, with the code public. The one thing it doesn't allow is using the code to make a
  product or service that competes with Hostwatch (your own server or cloud edition of it). The centralised versions
  for companies, a server for a whole fleet and a hosted cloud, will be paid editions (contact@hostwatch.tech).
  Versions up to 0.11.1 were released under MIT and stay under it.

**For developers**
- One folder per area under `src/hostwatch/`, one concept per file; `CLAUDE.md`, `docs/ARCHITECTURE.md` and
  `docs/adr/` explain the shape and the decisions, and a structure test keeps the dependency direction.
- `./scripts/test.sh --changed` runs only the suites for the files you changed, and `--only` takes a regex.

## 0.11.1 – Signed and notarized

- **No more “Apple could not verify Hostwatch”.** Hostwatch is now signed with a Developer ID and notarized by Apple,
  so macOS opens it like any other app: no trip to *Privacy & Security ▸ Open Anyway*.
- **Full Disk Access survives updates from now on.** The signature stays the same from one version to the next, so
  macOS keeps the access you granted. Coming from 0.11.0 or earlier, grant it once more after this update.

## 0.11.0 – Lighter, faster, sees further back

**New**
- **Search all of history in Time Travel.** Type in the search field and Hostwatch finds matches in everything it
  recorded, not just the window on screen. Double-click a match to jump to that moment.
- **Running Now in Time Travel.** See which processes were running at any past moment, with their CPU, memory and
  disk writes. Hostwatch now records the process list once a minute, so this works from this version on.
- **Who's writing to your disk.** Running Now has a *Writing* column (bytes per second), and the resource strip
  shows free disk space. Click it to see the trend and the programs that wrote the most.
- **Open at login** – a new option in Settings ▸ General (off by default).
- **A clear warning when the firewall turns itself to Watch** (its relay failed a check): a banner and the menu bar
  say so and why, with a button to turn it back on.
- **A search you forgot about can't hide events anymore.** While the search field filters a list, a highlighted bar
  says so, with *Clear Search*.
- **Running Now:** double-click a process for its details; *Show Spawn in Timeline* is offered there.
- **Known bad is shown everywhere:** a process or connection on a threat list now says *Known bad* in the Status
  column and in the Ask AI window, and the AI is told about it.
- **Safe rules learn only from regular behaviour** (seen at least 5 times, over an hour or more), never from a
  one-off.

**Faster and lighter**
- **Up to 10× less writing to your SSD.** History is compressed as it's written, and the pattern store saves only
  what changed instead of rewriting itself every few seconds.
- **Less memory.** Time Travel loads a window page by page, and the threat lists take ~3 MB instead of ~50 MB.
- **Time Travel loads about 6× faster** and stays smooth while you drag or play.
- **Crash-safe history:** if the app crashes, at most the last second of events is lost.

**Fixes**
- **The collector no longer grows to gigabytes of memory** over hours of running.
- **No more short-lived `sleep`/`kill` processes every 2 seconds** from Hostwatch's own helpers.
- **The history size limit holds again**, and now covers everything Hostwatch records.
- Right-clicking a row in Time Travel works; the empty Running Now screen fills the window.

**Website**
- The site says it plainly: Hostwatch for Mac is **free for personal use, always**, and shows what's planned next.

**For developers**
- **MCP server:** `find_processes` (what ran in a time range) and `trace_process` (one process's whole life: who
  started it, its children, resources, and what it ran, opened and connected to).
- **Performance tests:** CPU, disk writes and memory of the main paths are checked against a baseline, so a release
  that gets heavier fails the tests.

## 0.10.0 – Running Now, a new look

- **Running Now** (Events tab ▸ *Running Now*, ⌥⌘R): every process running at this moment, with % CPU, CPU time,
  memory, threads, user, parent and how long it has been running, refreshed every 3 s. Select one for its details
  and full command line; **Show Spawn in Timeline** (or double-click) opens Time Travel at the moment it started,
  with its launch selected. Watch Closely, Ask AI and Reveal in Finder from there too. Root processes included: the
  collector reads the list.
- **New icon:** the activity list in white on a graphite tile, the flagged row brightest, the dots above it joined
  by a thin timeline. The **menu bar icon** is the same mark, tinted by macOS like its own icons.
- **Website and docs:** <https://everythings-gonna-be-alright.github.io/Hostwatch/>, with documentation of every
  feature, setting and rule, searchable (`/` or ⌘K). *Help ▸ Hostwatch Help* opens it.
- **Fix:** the menu bar's *known-bad matches this week* counts open stories, so dismissing or deleting them clears it
  (it counted the threat log and stayed after the stories were gone).

## 0.9.0 – Watch Closely, and one Network tab

- **Network tab** (⌘5, was Domains): domains and the firewall on one timeline, newest first. Each destination
  shows its domain status (New, Known…) and what the firewall does there (Passes, Asks, Blocks, Blocked by you);
  open it for the programs that connected, with Block and Allow. Connections waiting for your answer sit on top.
  Filters: All, New Domains, Blocked & Undecided. The firewall's mode stays in Settings ▸ Firewall (a button in
  the tab opens it); Settings shows the counts, Clear List and *Show in Network…*.
- **Forget also forgets the firewall's decision:** in the Network tab, Forget removes the destination's connections
  from the firewall list and resets the Allow or Block you gave them there, so they're asked about again
  (decisions made in Patterns stay).
- **Containers and VMs in the firewall:** a Docker container's connections were Docker Desktop's, which passed on
  Docker's trusted signature, and one Allow covered every site. Connections of VM gateways (Docker, Podman,
  OrbStack, Lima, QEMU) are now judged per destination and asked about as "A Docker container wants to connect
  to pypi.org"; Block stops that destination for every container. Claude's advice is told it's a container.
- **Fix: "?" instead of the program** for short connections through the firewall, UDP above all (a DNS query
  closes in milliseconds). The relay keeps the program it found when the connection started (it was looked up
  again at the end, after a short-lived program had quit), and when a socket is already gone it asks macOS's
  connection statistics who had that port. When it really can't be known, it says "unknown program".
- **Patterns grouped by program** (Group by Process, on by default): one row per program with its patterns under
  it, showing the most serious status, how many are New and the total count. Marking a program's row marks all
  its patterns.
- **Watch Closely:** right-click an event (or ⌥⌘W) to record for a minute what that process and everything it
  starts actually does: files, network, other processes it touches, persistence, privileges, privacy permissions,
  services, memory. Shown in plain words with what stands out first; then Claude or the on-device model explains
  what the process is doing and whether it's dangerous. Built on Endpoint Security, no new permissions. Test tool:
  `sudo Hostwatch --watch-test <pid> [seconds]`.
- **Faster Patterns tab:** the list is rebuilt only when something it shows changed (at most a few times a second
  while events stream in, never on a redraw or a click), in the background from a copy of the patterns, with
  every count in the same pass and sort values worked out once. On 7,800 patterns the main thread's share went
  from about 230 ms per update to under 1 ms. Decided By now comes after Process and Pattern.
- **One-off patterns:** a command typed once (or a one-time connection) that you didn't decide and isn't risky is
  hidden in Patterns unless **Seen Once** is on, and forgotten after a week unless it happens again (if it's
  undecided or Safe only automatically). It's still
  recorded and judged the first time; your decisions, risky patterns and those in open stories stay.
- **No more `nettop` or `lsof`:** the collector reads macOS's own connection statistics (what `nettop` is built
  on) and every process's sockets directly. Every new TCP and UDP connection is seen with its real destination,
  even one that lasts milliseconds, with less CPU and no helper programs. On a macOS without that framework it
  falls back to `nettop`.
- **Fix:** a `nettop` left behind by a collector that was killed could spin at over 100% CPU. The fallback now
  stops when the collector is gone, a leftover one is stopped when the collector starts, and the collector's
  helpers can be stopped again (they had inherited its ignored SIGTERM).

## 0.8.0 – a firewall, and a guard for Claude Code

- **Firewall** (Settings ▸ Firewall: Off, Watch, Ask, Strict). Each program's new TCP and UDP connections are
  judged with Hostwatch's rules: the local network, macOS itself, Safe patterns and trusted developers pass; known
  malware addresses, patterns marked Suspicious or Dangerous and high-risk ones are blocked; anything new is asked
  about.
  - **Watch** blocks nothing and lists what would be blocked or asked about, with Allow and Block.
  - **Ask** holds a new connection, without a time limit, while a window in the middle of the screen asks
    **Allow / Block**; your answer decides the pattern. Answering doesn't bring Hostwatch's other windows forward.
  - **Strict** blocks anything not allowed, without asking.
  - How: the collector's relay (pf on the loopback, IPv4 and IPv6, every interface) takes your programs' new
    connections, finds where each was going and which program made it, and reads only the TLS server name
    (nothing is decrypted). No paid Apple entitlement is needed.
  - Fail-safes: the redirect goes away when you switch to Watch or Off, when the collector stops, through a
    watchdog if it crashes, at reboot, and if the web check through the relay fails twice.
  - Not covered: programs running as root, macOS's own DNS lookups, the local network.
  - Test tools (as root): `--firewall-probe`, `--firewall-relay-test [seconds]`.
- **Ask Claude in a firewall question** (✱ Ask Claude, ⌘K): Claude's advice appears in the window (Allow or
  Block first, then the program, the destination and the risks) with a verdict and risk badge. You still decide.
- **Claude Code guard** (Settings ▸ AI, off until you turn it on): a hook hands Hostwatch every command, file change,
  file read and web fetch Claude Code is about to make.
  - Blocked: deleting your home folder or a disk, a remote shell, a secret sent out, a known malware address,
    switching off SIP or Gatekeeper, deleting Hostwatch.
  - You're asked: code downloaded and run, decoded commands, launch agents and startup files, crontab, reading keys
    and passwords, sudo, AppleScript, deletions outside the project, scripts that do any of this.
  - Claude Code asks you; when it runs without asking, a Hostwatch window does (no answer in 60 s blocks).
    Hostwatch never approves anything itself; without the app the same rules apply, minus the threat lists.
  - A log of what was blocked or asked, a warning if the hook is removed, and the hook as a fragment to copy into
    a project's or the managed settings.

## 0.7.0 – known threats, far fewer decisions

- **Claude usage counter** in Settings ▸ AI: all-time Claude tokens and cost Hostwatch used (Ask AI, classifying,
  Suggest Rules), kept across launches; per feature in the tooltip, with Reset.

- **Built-in safe patterns:** macOS's own behaviour is decided out of the box: any app reading
  `~/.CFUserTextEncoding`, networksetup backing up network settings, the `tmp_cleaner` script, and screenshots
  started by SystemUIServer. Exact patterns only, and a named parent must be that program on the sealed system
  volume; signing and stories still apply.
- **Fix:** re-checking patterns (after you trust or untrust a developer, or on first launch) could send
  automatically-Safe patterns back to New when their program had since been deleted (an old app version, a
  removed installer). Patterns are now re-checked only while their program exists and its example still
  rebuilds the same pattern.

- **Tidying, routine noise only:** at launch and daily, routine Safe patterns not seen for 30 days are removed
  (they come back if they happen again), and those of one program that differ only in random parts (cache hashes,
  temp and version names) are folded into one, never too wide and never touching anything you, a rule or an AI
  decided, New or reopened. If later activity joining a fold isn't routine, the fold goes back to New.

- **Decided patterns reopen when something changes:** a Safe pattern goes back to Needs You, with why, when its
  step is part of a story that fires, when its program contacts known malware infrastructure or is a known malware
  file (all of that program's Safe patterns), or when it becomes high-risk (a swapped or quarantined binary, code
  from a download), whoever decided it. Until you decide again, no baseline, learned rule or AI run decides it;
  Decided By shows *Reopened*.

- **Combine similar patterns into one** (Patterns: select 2+ ▸ right-click or Mark Selected ▸ *Combine…*): a
  sheet proposes the shared pattern (a `*` where they differ), editable, shows what it covers and refuses one
  that's too wide; counts add up, the most serious status wins, later matching activity joins it. *Separate
  Combined Pattern* undoes it.

- **Classify with AI** (Events and Patterns): every New pattern, 40 at a time, with a progress bar and Cancel.
  A popover says how many, which AI (Settings ▸ AI) and the rough cost, and whether to apply the verdicts (never
  Safe for high-risk patterns or interpreters) or keep them as suggestions. Stops if Claude fails.

- **Show filter as a scope bar** (Events and Patterns): **All · New · Important**, each with how many rows it shows
  in that tab (events on Events, patterns on Patterns), one selected, a tooltip each. "Not Safe" (New + Important)
  and "Suspicious" (inside Important) are gone; a saved choice moves to New or Important.
- **Tab bar with icons** and count badges (icons only when narrow); event-kind counters only on Events. A slim
  banner shows exploited macOS flaws that aren't fixed yet (Details, Software Update).
- **Far fewer decisions:** macOS's own tools are always trusted (one rule, made by itself); new apps from
  developers you trust get an *Automatic* rule (setting, on); each rule trusts only the kinds of behaviour its app
  showed in its first week, and anything new for it comes to Needs You; Needs You lists only what was active in the
  last 7 days; Homebrew tools share one row; Rules shows what was trusted automatically in the last 24 hours.
- **Known threats:** HaGeZi Threat Intelligence and Feodo Tracker (no key), ThreatFox and MalwareBazaar (free
  abuse.ch key) downloaded daily and matched locally against every connection and every untrusted program's
  SHA-256. A match is a Dangerous *Known malware* story, a red KNOWN BAD tag, risk 100 for the domain; recent
  history is re-checked after each update.
- **Exploited macOS vulnerabilities:** CISA's list of Apple flaws exploited in the wild, compared with your last
  macOS update and any waiting update; a banner, a list sheet and the tray.
- **Settings ▸ Detection ▸ Known threats and macOS vulnerabilities:** lists with counts and freshness, the
  abuse.ch key (Keychain), Update Now (the Detection pane scrolls).
- **Safe downloads of the lists:** only text of the right shape and plausible size replaces a list (programs,
  archives and scripts are refused), no sudden collapse or explosion, HTTPS without redirects to other hosts,
  files private and never executable, and major platforms' core domains are never flagged (anti-poisoning).
- **Connections that close too fast show their address:** the collector's nettop backstop now reads each
  process's connections, so an inferred event names the real IP and port (and a hostname when known) instead
  of `TCP ?:?`. IPv6 connection lines are no longer mistaken for processes.
- **"First seen" isn't a second "New":** the yellow NEW tag next to the New status became a ✦ sparkle in
  Events and FIRST in the HUD (the first time a pattern was ever seen); "New" now only means undecided.

## 0.6.1 – a cleaner HUD and Events list

- **Specific launch patterns for interpreters and tools** (perl, python, bash, ditto, curl, osascript…): the
  pattern names what was run, `bash → perl ~/bin/build.pl`, `sh -c ‹curl … | sh›`, `ditto -x -k ~/Downloads/app.zip
  ~/Downloads`, never just `bash → perl`. Old bare ones that weren't your decision are dropped at launch.
- **Events:** narrower Status and Process columns; file reads and writes shown as icons (👁 read, ✎ write in
  orange, both) instead of `r` and `w`, and TCP / UDP as small tags.
- **HUD appearance:** three clearly different backgrounds with preview tiles (Glass, Clear Glass, Solid)
  instead of Liquid Glass, Blur, Dark and Transparent (Blur becomes Glass, Dark Solid, Transparent Clear
  Glass); no border on Solid. *Tint* is now *Contrast* (Lighter … Darker), from pure glass to nearly
  opaque. With Reduce Transparency on, glass shows as Solid.
- **HUD resize like a window:** the left edge changes only the width, the bottom edge only the height, the
  corner both; height changes in whole rows only after a full row of movement, so a sideways drag never
  changes it; the right edge no longer moves when you widen it from the left.

## 0.6.0 – decisions you can see

The Rules tab shows what needs you, what decides automatically, and who decided what; AI suggests and you
decide; patterns are specific; secrets are masked everywhere; stories open event by event; heavy
processes stand out, live and in Time Travel.

- **The main window opens when Hostwatch starts** (the Full Disk Access setup, when needed, comes in front of it).

- **Heavy processes in Time Travel, with a native design:** a tinted banner with app icons, a CPU gauge,
  tags and a ⋯ menu (collapsible to one line); badges are tinted tags. The heavy list is recorded with the
  metrics every 5 s, so Time Travel shows the same banner and badges at the playhead.
- **Heavy processes stand out in Events:** a process Hostwatch saw start that keeps using a lot of CPU (30 s
  average) or memory gets a live 🔥 badge on its launch row, a flame in the HUD, and a strip above the list
  (CPU bar, memory, running time, Show Only These, Ask AI); it turns grey with its peak when it ends. Unsigned
  or downloaded heavy processes add a *Heavy untrusted process* story stage (the cryptominer pattern).
  Thresholds in Settings ▸ Detection. The collector sends every process above a small floor with its start
  time, and launches carry their start time.

- **Friendlier Full Disk Access setup:** a window instead of an alert: what Hostwatch watches and that it stays
  on the Mac, two steps (turn on Hostwatch in System Settings, come back), in front of other windows when it appears, a live check that notices the grant by itself and turns the button into *Start Watching*, and
  *Quit & Reopen* when macOS needs a fresh start.

- **Story window:** double-click a story (or *Show Chain*) for the whole chain event by event: a vertical
  timeline indented by process, each step in one sentence with its command line or address and why it counts,
  *All activity* to add the processes' other events from history, and the process tree.

- **No wide patterns, for any program:** a file pattern names its folder at least 2 levels below home (3
  elsewhere), or the file itself: `r ~/Documents/work/*`, `r ~/todo.txt` instead of `r ~/Documents/**` or
  `r ~/*`. No learned Safe rule or whole-program Safe may cover an area. Interpreters and shells also get
  the destination's domain instead of `internet:443`. Wide patterns that weren't your decision are dropped.
- **Collector socket without a process-wide umask** (it raced other threads creating folders).

- **Secrets masked everywhere:** one stronger rule set (headers, cookies, `--password`, `FOO_TOKEN=`, URL
  credentials, `curl -u`, `security -w`, `sshpass`, `mysql -p`, token formats, JWTs, private keys) masks command
  lines before they reach history, and every prompt right before it goes to any AI. Existing history is
  masked once in the background, and each file again before it's compressed.

- **AI suggests, you decide:** AI verdicts on patterns (on-device or Claude) are suggestions you **Accept** in
  Rules ▸ Needs You; *Accept AI suggestions without asking* (Settings ▸ AI, off) restores hands-off use,
  except for high-risk patterns.
- **Rules tab in three views:** *Needs You* (New patterns by app, AI suggestions, rule proposals; live),
  *Rules* (baseline and learned) and *Decided* (who decided what: AI apart from you, with Undo). Patterns has a
  **Decided By** column; *Classify New* became *Ask AI for Suggestions* in Needs You.
- **No blanket trust in interpreters and shells** (python, bash, node, curl, osascript…): not by
  whole-process Safe, learned rules, AI or the baseline (macOS's own included). Earlier blanket trust is undone.

- **Removed "Trust Homebrew-installed tools":** Homebrew tools are judged like your own builds; mark
  their patterns yourself.

- **Reset Hostwatch…** (Settings ▸ General): erase patterns and the baseline, settings, and/or event history
  and logs, then restart as on the first launch.
- **Domain details with a risk score:** double-click a domain (or right-click ▸ *Details & Ask AI…*) for the
  same design as event details: a 0–100 risk score from what this Mac saw, with every reason and its points
  (new, untrusted program, beaconing, abused top-level domain, random-looking or look-alike name, how widely
  it's used), the domain's hostnames, addresses, first and last contact (with Time Travel), the programs with
  their signers, recent connections, and Ask AI (Claude or on-device) with its own risk score. Mark Known
  from the window. Event and pattern verdicts show the AI's risk score too.
- **First-run baseline in three waves (5, 15, 60 minutes), as baseline rules:** one narrow rule per trusted
  app and its signer (*Slack · Slack Technologies*), and one for macOS system services, in the Rules tab. A rule keeps trusting the app's normal-risk patterns, now and later. Never
  high-risk, unsigned, downloaded or temporary; sensitive places only for macOS services or apps you trusted.
  Signed-but-untrusted developers go to the on-device model; the rest waits in **Needs your review**, one row
  per app with its reasons: **Trust** (adds a rule marked *Trusted by you*), **Dismiss** (stays New, not listed
  again), Mark Suspicious; interpreters and shells (python, node, bash…) aren't listed, since they run any
  script: they stay New. Hostwatch's own activity is never listed. Pause, Delete and **Update Baseline**
  (local, no AI; separate from *Suggest Rules from My Decisions*, which asks Claude). Your decisions win and
  stories ignore baseline trust. It replaces the old "Trust Baseline…", which trusted everything.
- **`sqlite3` is recognised as a living-off-the-land tool** (its name was cut at the digit before).
- **Domain learning now lasts an hour** (was 12 hours), and a domain first reached by unsigned, quarantined or
  downloaded software during learning stays new.
- **CPU, memory, network and disk in the HUD:** one compact line under its title (sparklines when there's
  room, memory coloured by memory pressure). Settings ▸ HUD can hide it.
- **The event list isn't empty after a restart:** it starts with the newest recorded events (up to 5,000,
  display only, below new events), and the footer says how many came from before the restart.
- **On-device Ask no longer fails with "Detected content likely to be unsafe":** it uses Apple's
  guardrail mode for analysing sensitive text, retries once with the core evidence if still refused, and
  explains a refusal in plain words. A live test of the real model on security evidence is opt-in.
- **Redesigned Ask AI window:** a plain-English summary of what happened with status chips (pattern status,
  signer, first time, high risk, new domain, beacon, raw IP), detail cards with labelled rows for the
  connection (destination, protocol, traffic in readable sizes), file (access, size, modified, quarantine)
  and process (executable with Reveal in Finder / Copy, signature and team, running since, command line),
  the parent chain as breadcrumbs, recent activity of the process, and a verdict card with confidence. The
  raw evidence for the AI is a collapsed, editable section; the Ask bar stays at the bottom.

## 0.5.2 – no code injection

- **Hardened runtime:** Hostwatch is now signed with Apple's hardened runtime (free, also with ad-hoc
  signing). macOS ignores `DYLD_INSERT_LIBRARIES` and similar variables for it and loads only Apple-signed
  libraries, so no code can be injected into Hostwatch, its collector or its MCP server. The build fails
  if the flag is missing.

## 0.5.1 – lighter and harder

- **Much lower CPU for the app:** the event list, counters and HUD now update in batches (at most 5 times a
  second) instead of on every event, don't re-sort when showing newest first, and pause while neither the
  window nor the HUD is on screen. Detection, stories, the hold and history still see every event at once.

Security hardening from a design review:

- **No AI marks a high-risk pattern Safe** anymore, including Claude (before, only the on-device model was
  guarded): crafted file names or hostnames could talk a model into it. It stays New for you to decide.
- **Only the verified app's own process tree is hidden.** Other runs of the Hostwatch program (e.g. the MCP
  server) are reported, so malware can't hide by starting the Hostwatch binary with injected code.
- **tcpdump drops root** (`-Z nobody`) right after opening the capture device, so packets from the network
  are never decoded as root.

## 0.5.0 – resources and compact history

- **The collector is now Swift, built into the app** (`Hostwatch --collector`): no Python and no Command
  Line Tools needed to run Hostwatch. Same design and sources (eslogger, tcpdump, lsof, nettop, libproc),
  same socket security and the same history format; helpers no longer inherit open files.
- **Collector CPU fix:** the `nettop` network backstop used about 1.4 CPU cores all the time (it polled
  its `/dev/null` stdin for key presses in a tight loop). It now gets an open pipe as stdin: about 1%.
- **CPU, memory, network and disk** in the Events footer, live with sparklines, and recorded every 5 s for
  Time Travel: CPU and memory lines under the timeline, values and the busiest process at the playhead.
  A popover lists the busiest processes (from the collector, which sees every user's processes).
- **Compressed history:** finished history files are gzip-compressed in the background (≈24× smaller on
  real history, so the 5 GB cap now holds weeks instead of about a day). Files are split into independent
  ≈4 MB gzip blocks with a time index, so Time Travel and the MCP server read only what they need, as
  fast as before. Still normal `.gz` files (`zcat`/`zgrep`). Existing history is compressed on first
  start; files rotate at 100 MB at most (was 256 MB). **Older versions can't read compressed history.**
- **Hostwatch's own activity is hidden:** the app (history and metrics writes, update check, codesign
  checks), the MCP server and their children no longer show up in the HUD, events, history or stories.
  Only the exact executable of the app that started the collector counts; exited pids are dropped.
- Time Travel: slightly larger playback buttons.

## 0.4.0 – time travel

- **Time Travel** (toolbar button, *View ▸ Time Travel* ⌥⌘T): browse recorded history in the Events tab.
  A floating timeline shows activity over the whole recording with marks for stories and new domains;
  drag the playhead, step with ⌘[ / ⌘], play at 1×–600×, pick a date or a 1 min–1 h window. Story cards
  have **Show in Timeline**. Reads only the slice you look at, so large histories open instantly.
- **Stories chain only related steps:** links by cause (same process, parent → child, same script, same
  file) and by shared evidence (the same untrusted program, a login item and the program it starts,
  the same new domain or raw IP). Programs reading their own keychain items, AI coding agents' command
  wrappers and trusted apps reading their own config no longer raise stories. On a day of real use:
  0 false stories, down from 10.
- **Hold suspicious processes** (opt-in, *Settings ▸ Detection*): freezes your own process when it does
  something suspicious and asks you to allow or kill it. Fails open: a watchdog resumes it if Hostwatch
  quits or crashes. Best effort: quick commands can finish first.
- **Menus and Settings:** a short menu bar icon menu (status and quick actions), a full app menu bar
  (View, Activity, Window, Help, with ⌘1–⌘5 for tabs) and a **Settings window** (⌘,) with General, HUD,
  Detection, AI, Exclusions and History. A banner says when the collector is off; Exclude is on
  right-click for events and HUD rows.
- **MCP access requires permission and a token.** `Hostwatch --mcp` refuses everything until you allow it in
  *Settings ▸ AI*, which issues a random token for the Claude Code registration command (only its hash is
  stored). *New Token…* or turning access off cuts off earlier registrations; sessions are logged.
  **Existing registrations stop working:** copy the new command from Settings ▸ AI.
- **Check for Updates…** (*Hostwatch* menu, *Settings ▸ General*): asks GitHub for the latest release.
  Automatic once a day (can be turned off); nothing is downloaded or installed by itself.

## 0.3.0 – learn, investigate, secure

- **Rules learned from your decisions** (Rules tab): Claude proposes general rules from the patterns you
  marked. Hostwatch refuses any that contradict your decisions or are too broad, and applies only
  those you approve. Each rule re-checks itself and pauses if it contradicts you later.
- **MCP server for Claude Code** (`Hostwatch --mcp`, *Detection ▸ Use with Claude Code…*): read-only tools to
  search events, patterns, stories, domains, process trees and code signatures, for investigating by
  conversation.
- Stories: an inferred connection with an unknown destination no longer counts as an outbound connection.
- **Secure collector channel:** the TCP port 127.0.0.1:47831 is replaced by a Unix socket in a root-owned
  folder. The collector accepts only the app that started it (kernel peer credentials). The app connects
  only to a socket only root could have created. Other programs and users can no longer read the
  activity stream or pose as the collector.

## 0.2.0 – on-device AI

- **On-device AI triage:** Apple's on-device model triages new patterns first (private, offline, free);
  Claude only gets what it can't settle. High-risk patterns are never settled on-device.
  "Classify with Claude" is now "Classify New".
- **Choose the AI engine** in *Detection ▸ AI Engine*: Apple On-Device (private), Claude, or on-device
  first with Claude for the rest. The Ask window has a Claude / On-device switch; "Ask Claude" menus are
  now "Ask AI".

## 0.1.0 – first public version

Behavior-based intrusion detection for macOS.

- **Live HUD** (Liquid Glass): new processes, connections and file opens as they happen, with badges
  for anything new or worth a look. Movable, resizable, optional click-through.
- **Patterns with local risk:** events grouped into fingerprints; routine ones auto-marked safe; new
  ones rated routine / normal / high.
- **Code signing:** trusted developers (seeded from installed apps) and Apple are routine; unsigned
  code from downloads, modified binaries and binaries replaced at a known path are high risk.
  Optional trust for Homebrew-installed tools.
- **Stories:** suspicious steps correlated along the process tree into one Suspicious/Dangerous chain.
- **Network signals:** hostnames from DNS answers, first-seen domains (with a learning period),
  beaconing and raw-IP connections.
- **Ask Claude** (Claude Code CLI) for a verdict on any event or story; optional auto-classification.
- Activity window with sortable Events, Patterns, Stories and Domains tables; exclusions; history.
- Collector: eslogger, pktap packet capture, lsof and nettop, read-only, as root.
- Tests (Swift Testing + Python unittest) and a pre-merge test gate.
