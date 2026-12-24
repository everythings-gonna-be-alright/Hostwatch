## Features

What Hostwatch does for you: 19 features in six groups. Each says where it is, what you do and what it does by default. Open one to see how to use it. Its exact rules sit folded at its foot.

![How Hostwatch decides. Everything is recorded and learned. Only what is new, or adds up to something, reaches you.](../pipeline/00-how-hostwatch-decides.svg)

### Learns what's normal

Hostwatch builds a picture of how your Mac normally behaves, and asks you only about what's new.

#### Patterns: learn normal, surface the strange

Hostwatch groups similar events into one pattern, such as "Slack connects to its servers". You decide once instead of a thousand times, and anything new stands out.

![The Patterns tab.](../images/site/patterns.webp)

- **Where:** the *Patterns* tab (⌘2), with *Needs You* for what waits for you.
- **You do:** mark a pattern Safe, Suspicious or Blocked, or let the baseline and your rules decide.
- **Kinds:** a program starting another, a program connecting somewhere, a program reading or writing files.

::: details

##### How to read a pattern

Every event gets a **signature**: a fingerprint of *who did what*. Events with the same signature are grouped into
one **pattern**, which reads as *who → what*: the program on the left, what it did on the right. There are three
kinds:

| Kind | Signature | Example |
|------|-----------|---------|
| process | parent program → executable | `Microsoft Excel → /usr/bin/osascript` |
| connection | process → proto, host bucket, port | `Slack → TCP internet:443`, `curl → TCP 45.33.*.*:8081` |
| file | process → mode, folder or file | `rg → r ~/Documents/work/src/*`, `rg → r ~/todo.txt`, `agent → r ~/.ssh/*  [SSH keys]`, `mds → r *  [ordinary files]` |

- **Read or write:** `r`, `w` or `rw`, the file was read, written, or both.
- **Wildcards:** `*` is any name in that one folder, `**` anything below it.
- **Labels in brackets:** a sensitive place (`[SSH keys]`), a place that starts programs at login (`[persistence]`)
  or the app's own folder (`[own data]`). `[ordinary files]` sums up a system program's everyday reads.
- **Who's behind it:** `via Cursor` names the app or AI agent behind a tool such as node or zsh.
- **Addresses:** `internet` is a public address on a web port, `lan` your local network, `ephemeral` a high port
  picked at random.
- **Placeholders:** `#.#.#` or `<uuid>` stand for parts that change every time, such as a version number.

Hover a pattern in the app to read it in plain words.

##### Status and risk of a pattern

Each pattern has a status: **New / Safe / Suspicious / Blocked**. It also records who set it (you,
Claude, auto or baseline) and a short reason.

**Risk.** Each new pattern gets a local risk level, computed only from what is in the pattern. Some terms used below:
an *interpreter* or *shell* runs other code (python, bash, node…), and a *system tool* here is one that can also be
misused (`curl`, `osascript`…).

- **routine:** auto-marked **Safe** (source `auto`). It is never sent to Claude and never highlighted as NEW.
  Routine covers:
  - reads of system, app, cache and container files
  - scratch writes (temp, caches, containers, prefs)
  - anything done by binaries on the sealed system volume, except system tools like `curl` and `osascript`
  - launchd/xpcproxy starting system services (one pattern)
  - loopback traffic
  - an app touching its own data.
- **high**, shown with a 🔥:
  - access to a sensitive place by a non-owner
  - persistence writes
  - executables running from temp/Downloads/`/Users/Shared`/volumes
  - an app that starts a shell, an interpreter or a system tool. Terminals, editors and AI agents are expected to
  - a shell, an interpreter or a system tool connecting to a public address on an unusual port.
- **normal:** everything else.

**AI agents.** Claude Code starts a shell for every command, so that alone is no risk. It is known by Anthropic's
signature, wherever it is installed, never by its name. Its commands share one pattern, *a command Claude Code ran*, and
each program they start has its own. A command that hides or pipes what it runs (`curl … | sh`) keeps its own pattern.

Most patterns turn out routine, so only a small share ever waits for you.

##### One-offs

A one-off is a pattern seen only once that is not high risk, not Suspicious or Blocked, and not
decided by you or your rules. Examples: a command typed once, a one-time connection. It is recorded like any other,
so detection works the first time.

- **Hidden by default:** the Patterns tab hides it unless **Seen Once** is on. Search and scoped lists find it anyway.
- **Removed after 7 days:** tidying removes it when it hasn't happened again for 7 days, if it's undecided or Safe
  only automatically (routine), unless an open story uses it. Ones an AI or the baseline decided stay.
- **If it comes back:** it's simply new again.

##### Combining patterns

You can merge several similar patterns into one, so you decide about them together.

1. Select two or more patterns of one kind in Patterns.
2. Right-click (or *Mark Selected*) ▸ *Combine… into One Pattern*.
3. A sheet proposes the shared pattern: their common shape, token by token, with `*` where they differ
   (`r ~/Documents/work/alpha/*` + `…/beta/*` → `r ~/Documents/work/*/*`). You can edit the program and the pattern.

The combined pattern must cover every chosen pattern and stay specific (the general rule below, bare wildcards
refused). What happens next:

- **Merging:** every existing pattern it covers is merged too. Counts add up, and first and last seen span them.
- **Status:** the most serious status wins (Blocked, then Suspicious, and New when Safe and New are mixed).
- **New activity:** from then on, activity whose own pattern it matches joins it instead of creating a new one.
  Rows already on screen follow it.
- **Undo:** *Separate Combined Pattern* undoes it. New activity makes its own patterns again.

::: rules

##### What a pattern names

A pattern names enough to tell one activity from another, and no more.

**Who did it, for tools and interpreters.** Some programs say little alone: node, python, bash and other shells, git,
curl. Their patterns also name the app or AI agent behind them: `node via Cursor → r ~/proj/.git/*`,
`zsh via Claude Code → /bin/cat`. A Safe for one says nothing about another app. Your own tools count as one: a mark
you give from iTerm also answers Terminal, an editor's terminal and Claude Code, for that exact pattern, unless you
decided there yourself.

**One command asks once.** macOS passes some commands on: `/bin/sh` to bash, `/usr/bin/python3` to Xcode's copy, that
to its Python. The launch after the hand-off is Safe by itself, because the command was judged where it started.

Who is only named when it's proven from what the kernel reports. An AI agent above the process is recognised by its
code signature (Claude Code). Otherwise, when every process up to launchd is known and none of them looks like an
agent, it is the app macOS holds responsible for the process. Anything not proven (a link not seen, an agent that
runs as a script like Codex) names nobody.

Decisions made before patterns named who carry over. Each new one starts with the decision its pattern had, and your
rules that don't name who still match the program from anyone. Apps keep their plain patterns.

**Normalization** removes the parts that vary, so similar events really match. Your home folder becomes `~`.
`$TMPDIR`, UUIDs, hex IDs and version numbers become placeholders, in executable names too
(`claude/versions/#.#.#`).

**Fewer patterns where the detail says nothing:**

- **macOS's own programs:** what a program on the sealed system volume reads is one pattern for that program,
  `r *  [ordinary files]`. Which of thousands of system files `mds` or XProtect read says nothing, and nothing can
  change those programs. Kept specific: their writes, sensitive places (SSH keys, keychains, cookies, browser
  logins…), and shells, interpreters and command-line tools in `/bin` and `/usr/bin` (`cat`, `python3`, `zsh`),
  which read whatever a script tells them to.
- **Random temp names:** a file or folder in `/tmp` or `$TMPDIR` named like a temp file (a name, then random letters
  and digits: `zshVJbGMW`, `hostwatch.29Cjgb`) is one pattern per name: `r /tmp/zsh*`.
- **Projects:** what a tool reads inside a git project (the folder with its `.git`) is one pattern per project
  and program: `rg → r ~/Documents/git/devops/**`. Writes stay per folder, as do reads by shells and interpreters
  (`cat`, `python3`), and a project so near the root that its pattern would cover a whole area (never `r ~/**`).
- **Build output:** reads inside a folder the project's own `.gitignore` leaves out (`build/`, `.build/`, `dist/`,
  `DerivedData/`, `node_modules/`) are one pattern per folder, tools and interpreters included:
  `codesign → r ~/src/app/build/**`. The project names it, so any build system and layout counts. Writes stay per
  folder, and a folder the `.gitignore` takes something back from isn't one (ADR 0030).
- **Scratch trees:** a tree in `/tmp` or `$TMPDIR` is one pattern per tree: `r /tmp/site-shot/**`.
- **Homebrew:** reads inside a formula's tree are one pattern per formula, interpreters included:
  `Python → r /opt/homebrew/Cellar/awscli/**`.
- **Plain tools:** a shell or interpreter starting macOS's plain tools (`awk`, `cut`, `ls`, `du`…) is one pattern
  per folder: `zsh → /usr/bin/*  (plain tools)`. Tools attackers use (`curl`, `osascript`, `security`,
  `launchctl`, `defaults`…) and admin tools (`sudo`, `chown`, `diskutil`…) keep one pattern each, with their
  arguments.
- **Calm command lines:** a shell's command line made only of read-only programs and verbs is one pattern per shape.
  `zsh -c ‹kubectl get …›` covers every `kubectl get crd …`, and `sh -c ‹printf ; gcc …›` a build's compile lines.
  Anything that could hide something keeps its full text: a substitution, a redirection to a file, a background
  `&`, a download, a pipe into a shell, `kubectl exec`, `git push`, `find -exec`. So does a high-risk launch, or a
  line the collector cut (ADR 0026).
- **Calm inline Python:** `python3 -c` code that only imports modules that compute, parse and read (`json`, `sys`,
  `re`, `csv`, `collections`, `yaml` with `safe_load`…) is one pattern per import list:
  `python3 -c ‹import json,sys …›`. Anything that could run other code, write a file or reach out keeps its full
  text: `os`, `subprocess`, `urllib`, `base64`, `exec`, `eval`, `getattr`, `__import__`, `open(…, "w")`,
  `yaml.load`. Node's inline code isn't read this way.
- **git over ssh:** a fetch is one pattern per host: `ssh git@github.com git-upload-pack ‹any repository›`. A push
  keeps its repository, since pushing to a stranger's repository is how code leaves (ADR 0042).
- **The iOS Simulator's services:** its launchers starting an Apple-signed program of the same runtime are one
  pattern, `iOS Simulator system service`. The runtime's random mount name is one name in patterns.
- **Local ports:** a connection on this Mac or your network to an ordinary port (1024 to 49151) is one pattern per
  program: `Python → TCP lan:registered`. Databases, remote desktop and screen sharing, Docker and Kubernetes
  control and proxies keep their number. A program sweeping ports is a story instead (see Stories).
- **After an update:** if a new version writes some patterns differently, the first launch moves them, and your
  decisions move with them. A decision moves only when every one under the new pattern was Safe, so a Block never
  turns into an Allow. *Patterns ▸ Rules* then says what happened (*After the update: 967 patterns grouped into
  fewer, and 18 of your decisions moved with them, unchanged.*), with *Show* for the patterns, until you choose
  *OK*.

##### Tidying patterns

Hostwatch tidies routine noise only, 30 seconds after launch and then daily.

Routine Safe patterns are
the ones decided automatically as ordinary: system reads, caches, scratch writes. Tidying does two things:

- **Removes old ones:** routine Safe patterns not seen for 30 days are removed. They come back if they happen again.
- **Folds look-alikes:** routine Safe patterns of one program that differ only in random parts (`cache-aB#dE#`,
  `<hex>`, `<uuid>`, a long mixed-case code) are folded into one combined pattern, marked automatic. A fold needs at
  least 3 patterns, must pass the general rule and may cover nothing but routine Safe patterns.

Nothing New, reopened or decided by you, a rule, the baseline or an AI is touched. If activity that joins a fold
later isn't routine, the fold goes back to New. The Patterns footer shows the last result.

**Where patterns are saved:** `~/Library/Application Support/Hostwatch/signatures-v2.json`, plus a journal of recent
changes, your decisions among them (`signatures-v2.journal`). Copy both to keep a backup.

##### No pattern covers a whole area

The general rule, for every program: no pattern covers a whole area.

- **Wildcard depth:** a wildcard needs at least 2 folders below home (`~/Documents/work/*`) or 3 elsewhere
  (`/Users/Shared/tools/*`).
- **Shallow files:** a file in a shallower folder is its own pattern (`r ~/todo.txt`, `r ~/Documents/a.pdf`,
  `r /tmp/x.log`, `r /usr/bin/ls`).
- **Deep trees:** patterns name the file's folder. For apps, trees deeper than 4 folders below home (5 elsewhere) end
  in `/**` there (`~/Projects/app/node_modules/a/**`). Interpreters and shells always get the exact folder.
- **Never allowed:** `r *`, `r ~/*`, `r ~/Documents/**`, `r /*`, `r /tmp/*` or `r /Users/**` never exist and can't
  be a learned Safe rule. *Mark All … From This Process ▸ Safe* is always greyed out. Suspicious or Blocked for a whole
  program still work.

Labelled places:

- **sensitive places**, for any access: SSH/GPG keys, cloud and registry credentials, keychains, TCC, cookies,
  Safari/Mail/Messages data, browser credential stores, local accounts, sudoers. These are tagged `[label]`.
- **autostart locations**, for writes only: LaunchAgents/Daemons, cron/at/periodic, login items and shell rc files.
  These are tagged `[persistence]`.
- **an app's own data folder**: `~/Library/Application Support/<App>` or `~/.<app>`, when the name matches the
  actor. These are tagged `[own data]`.

**Connections:**

- Public IPs on web ports (80/443/53/853/123) become `internet`. Other ports keep the /16.
- Loopback, LAN, link-local, CGNAT and multicast are named.
- Ports ≥ 49152 become `ephemeral`.

:::

:::

#### Seeing and reading patterns

The *Patterns* tab holds every pattern, what waits for you, the rules that decide for you and who decided what.

- **Where:** *Patterns* (⌘2) ▸ *All Patterns*, *Needs You*, *Rules* and *Decided Patterns*. The HUD and Events show patterns too.
- **You do:** right-click to mark one or many, double-click to ask the AI, *View ▸ Show* to see only what's new.
- **Default:** one row per program (*By Process*), or one band per coding-agent session (*By AI Session*).

::: details

##### What the lists show

How the HUD, Events and the Patterns tab show patterns, and what you can do with them there.

- **Show filter:** one setting that decides what the HUD, Events and Patterns show, all together. It is the same
  control on the Events and Patterns tabs and in the menu (*View ▸ Show*). The choices:
  - *All Activity*.
  - *Only New (not reviewed)*: unclassified, plus Suspicious/Blocked decided only by an AI or the baseline.
  - *Only Important*: flagged plus new high-risk.
- **First sighting:** the event that first shows a pattern is tagged ✦ (Events) or **FIRST** (HUD). The *New*
  status means the pattern isn't decided yet.
- **Row colours:** flagged rows get a red or orange stripe, safe rows a green one.
- **Columns:** drag a header edge to resize a column, drag a header to reorder, click it to sort and again to
  reverse. Each table remembers its sort. Widths are not remembered between launches.
  - Events show Time · Kind · Status · Process · PID · PPID · Detail.
  - Patterns show Status (🔥 = high-risk) · Kind · Process · Pattern · Decided By · Signer · Reason · Count ·
    First Seen · Last Seen.
- **Ask the AI:** double-click a row for a quick answer from the engine you picked (see Ask AI below).
- **Searching and marking:** Patterns can be searched and multi-selected. Right-click to mark one or many
  patterns, or **Mark All … From This Process** as a whole-process rule.
- **Decided By** column: *You*, *Rule: …*, *Baseline: Slack (…)*, *AI (on-device)* / *AI (Claude)*, *AI suggests
  Safe* (waiting for you), *Automatic (routine)* or *New*. *Needs You* in the sidebar lists what waits for you.

##### Grouping and reading a pattern

**Group** is the same control as on Events: *No Groups*, *By Process* or *By AI Session*. It is *By Process* by
default: one row per program (by name), with its patterns under it. *By AI Session* groups them by the coding-agent
session that produced them instead, see [AI sessions](#ai-sessions-what-claude-code-did). The program's row shows:

- the most serious status and risk among its patterns
- how many are New
- the kinds of activity
- the total count and first/last seen.

A program with one pattern stays a plain row. Marking, deleting or asking about a program's row acts on all its
listed patterns. Right-click it for *Show Only* that program.

The Pattern column wraps (up to three lines), and hovering it says what it means in plain
words (*reads anything under ~/Documents/work*). The **inspector** has the selected pattern in full. The button in
its corner folds it to a slim rail. It shows:

- the plain words, and the pattern and program as selectable text
- who decided it and why, and the AI's suggestion
- count and exact first/last times, and the last example it was seen in
- the program's signature
- Safe / Suspicious / Blocked buttons

With several rows selected it marks them all. Clicking the selected row again deselects it (Escape clears the
selection), and an empty list says why.

**More in the Patterns tab:**

- Status tally chips at the top.
- Right-click **Copy Pattern**, **Copy Program Name(s)**, **Ask AI About This Pattern…**, **Delete Pattern** /
  **Delete Selected Patterns**.
- The toolbar's **Delete All N Patterns** starts over (asks first).

##### Patterns and Protection tabs

The *Patterns* tab is everything about patterns: the table of all of them, what's waiting for you, the rules that
decide for you, and everything you've already decided. The *Protection* tab is what protection does with those
decisions.

Every pattern is decided by **you**, a **rule** (learned or baseline), or an **AI suggestion** you accepted. That is
also the order of authority: you come first. Both tabs have a sidebar. *Patterns* holds All Patterns (the table),
Needs You, Rules and Decided Patterns, and its tab badge counts what waits in Needs You. *Protection* holds Overview,
Protected Files and Folders, Network Firewall, Found and Decision Log (see Launch and file protection). Only Needs You and Found
carry a badge, because only they wait for you.

- **Needs You:** what waits for your decision, updated live. Interpreters, shells and Hostwatch itself aren't
  listed. It shows:
  - New patterns, one row per app with its reasons.
  - The AI's suggestions (*AI suggests: Safe ×3 · on-device AI*) with **Accept**, **Trust**, **Dismiss** and *⋯*
    (Show in Patterns, Mark Suspicious).
  - Claude's rule proposals, with **Approve** / **Reject**.
- **Rules:** baseline rules (code signatures, no AI: **Update Baseline**) and learned rules (**Suggest Rules…**).
- **Decided Patterns:** where every pattern stands now and who decided it, by app. The groups are *Patterns AI decided*, *Patterns you decided*
  (one by one, each covers only itself), *…decided by learned rules* and *…decided by baseline rules*. AI and your
  decisions each have **Undo** (back to New). What you did and when is in Protection ▸ *Decision Log*, one button
  away.
- **In plain words:** every learned rule and proposal reads as a sentence: *who* does *what* → *what happens*.
  For example: **git** reads anything under ~/Documents/MyApp → **Safe: decided for you, never asked about, left out
  of Stories**.
- **If you approve:** a proposal says how many New patterns change now, that future matches are decided without
  asking, and how many of your decisions it agrees with. *Details* shows the exact match (kind · program → pattern).
- **Baseline rules:** say what they trust: the kinds of behaviour the app showed in its first week, as long as its
  signature matches.
- **N patterns ›:** every row (needs-you apps, baseline and learned rules, decided groups) has *N patterns ›*. Click
  it to list those patterns in place: high risk first, up to 40, with *Open in Patterns* for all of them.

:::

#### Pattern Composer

New work brings many new patterns. Say what you do, check what Hostwatch found, and approve it together.

- **Where:** *Pattern Composer* at the right of the Patterns toolbar, *Selection ▸ Pattern Composer…* (⇧⌘P), or the
  [Assistant](#assistant).
- **You do:** describe the work, check the list, confirm with Touch ID.
- **Default:** nothing is marked until you approve it.

::: details

##### Approve the patterns of your work

1. **Say what you do.** *I started iOS development and need simulators.* Add kinds of work if they fit: their words
   join yours, and *Find Patterns* looks for all of it. Each card counts its new patterns.
2. **Check the list.** The patterns are grouped by program. Untick what you don't want. Space ticks the selected rows.
   A row backed by your own decisions says so (*You marked 9 like it Safe*, *you answered Allow 4 times*) and comes first.
3. **Decide what is left.** *Left for You* has what no list may approve, each with the reason. Mark one *Safe…* or
   *Suspicious* there, or leave it.
4. **See what you approve.** *Continue* shows the programs, who made them, and what each may do. Choose the second check,
   or turn it off for a list you made yourself.
5. **Press *Approve with Touch ID…*** and confirm it's you. Without Touch ID, macOS asks for your password.

What passes is marked Safe as your decision, with the work in its note. The last screen shows what was marked and what stays
New. *Undo* takes it back.

##### Find the right patterns

*Looking for* shows the names it searched. Remove one, or add the name of a tool you use. This needs no AI. *Find More
with AI* asks your model for more names, and sends only your own words.

##### What is checked

| Step | What it does |
|------|--------------|
| **Rules** | Leaves risky patterns for you, each with the reason |
| **You** | Touch ID, Apple Watch or your password |
| **Second Check** | A fresh AI call looks for a trick or a pattern that is too wide. What it doubts stays New. One sign of a trick, and nothing is marked |
| **Signatures** | Checks each program once more, right before marking |

Each step after the first can only take patterns off the list.

When the second check stops on a program, *Leave Them Out* makes the list again without it. A line *Leave out:* with
its path goes into your words, so it stays off next time. *Change Your Words* lets you say the work more exactly. Either
way you approve again, and the second check runs again. If you know a doubted pattern is yours, mark it *Safe…* there
yourself. Touch ID confirms each one, and the decision log records it as yours.

::: rules

##### What it never approves

- **Risky patterns:** high risk, sensitive places, wide patterns, and what shells and other run-anything tools do.
- **Doubtful programs:** replaced, quarantined, with a broken signature, or that nobody vouches for.
- **Anything from an open story.** Those are under *Left for You*, to decide one by one. Safe asks for Touch ID each time.
- **What your own history speaks against.** A pattern you took back, changed your mind about, or answered *Block
  Once* each time. Also a program whose patterns of that kind you marked Suspicious or Dangerous.
- **What wasn't seen yet.** When the work brings more, find again.
- **An AI's list without a second check.** It needs Claude or your server. The on-device model is too small for it.

Closing the window stops a check, and nothing is marked.

:::

:::

#### Code signing and risk

Hostwatch checks who signed each program. Apple and trusted developers stay quiet, while unsigned, downloaded or tampered code stands out.

- **Where:** a pattern's risk, in the *Patterns* tab and its inspector.
- **You do:** right-click a pattern ▸ *Trust Developer “…”* or *Stop Trusting*.
- **Default:** the developers of the signed apps in `/Applications` are trusted. Shells and interpreters never are.

::: details

##### Trusting a developer

Trusted developers start as the Team IDs of the signed, non-quarantined apps already in `/Applications` (your
baseline). New vendors stay untrusted until you right-click a pattern ▸ **Trust Developer “…”**. Remove one with
**Stop Trusting**. Patterns are re-scored right away.

Signing facts are saved in `~/Library/Application Support/Hostwatch/signing.json`.

::: rules

##### How signing changes risk

Code signing refines the risk level. It looks only at the binary the pattern names (what runs, or what acts).

Each binary is inspected once per version: signed or not, ad-hoc, Apple, Team ID, organisation, CDHash, quarantine
flag. Its signature is fully validated in the background, and checked again when the file changes.

- **Unsigned or ad-hoc code that is quarantined or runs from a download/temp folder** → high. Unsigned code
  elsewhere (Homebrew, your builds, bundled runtimes) is left to the path rules.
  One exception: SwiftPM's package manifest, which Apple's swift tool builds in a temp folder and runs on each first
  build. It is an ordinary new launch, so your mode decides.
- **Apple or a trusted developer** doing non-sensitive things → routine. Sensitive places, autostart writes and
  starting shells and system tools keep their rules.
- **Signature no longer matches the binary** (modified) → high.
- **Binary replaced:** a known path whose signer changes in a way an update wouldn't explain → high, plus a Stories
  stage. That means signed → unsigned/ad-hoc, Apple → non-Apple, or a different Team ID.
- **An upgraded tool** is judged at its new version: `brew upgrade` deletes the old folder, the pattern stays.

##### Homebrew tools

Homebrew ad-hoc-signs what it builds, so signing can't vouch for `git`, `kubectl`, `fish`…. Instead, Hostwatch
checks where a tool came from (ADR 0025).

- **What makes it genuine:** the tool comes from a homebrew/core bottle, its install receipt says so, and it hasn't
  changed since it was installed.
- **What that trusts:** only its own files, such as Go's module cache or helm's cache folder, and its reads in your
  projects. They become one rule per formula, *helm (Homebrew)*, which you approve once in Needs You and which learns for
  a week like any app's rule.
- **What stays yours:** what starts a Homebrew tool, where it connects, and anything sensitive it touches. Malware
  calls installed tools for its own ends, so what calls the tool is the sign that matters. Tools that run any code
  (shells, interpreters, curl and the like) are never trusted this way. Neither are third-party taps or formulas
  built from source.
- **A changed binary:** if a Homebrew binary's code changes without an update, that counts as a swap, and what was
  trusted reopens.

##### Interpreters and tools

Interpreters and tools get extra care, because they run whatever they're told.

- **Launches name what was run:** launches of interpreters and tools (perl, python, bash, ditto, curl, osascript…)
  name what was run, not just the program.
  - For an interpreter, the script: `bash → /usr/bin/perl ~/bin/build.pl`.
  - For `-c`/`-e`, the code, first 80 characters: `sh -c ‹curl -s https://x/p | sh›`.
  - Otherwise the arguments, with paths and numbers normalised, up to ~120 characters:
    `ditto -x -k ~/Downloads/app.zip ~/Downloads`.
  - A bare program run alone stays as it is.
- **Network and files:** for interpreters and shells, network patterns name the destination's domain
  (`TCP pythonhosted.org:443`) or address, never `internet`. File patterns use the exact folder even in deep trees.
- **No wholesale trust:** a learned Safe rule that covers them broadly is refused. The baseline never trusts them,
  macOS's own `/bin/bash` or `/usr/bin/python3` included.

##### Built-in safe patterns

Some of macOS's own behaviour is the same on every Mac, so it is decided as routine out of the box.

- any program *reading* `~/.CFUserTextEncoding` (CoreFoundation's text-encoding preference)
- `/usr/sbin/networksetup` running `/bin/sh -c ‹/bin/cp …/SystemConfiguration/preferences.plist …›` (its settings
  backup)
- `sh`/`bash /usr/libexec/tmp_cleaner` (Apple's temp clean-up script)
- SystemUIServer running `screencapture …com.apple.screenshot.launcher…` (a screenshot you took).

Only exact patterns count. When a parent is named, it must be that program on the sealed, read-only system volume.
A copy elsewhere, or the same command from another program, doesn't count. Signing still applies (a swapped binary
is high-risk), and stories ignore automatic decisions.

Your own developer activity (scripts, hooks, `kubectl`, `codesign`…) isn't universal, so it's not built in. Mark
it, combine it or let rules learn it.

:::

:::

#### Baseline: the learning day

On the first launch Hostwatch spends a day learning what is normal on your Mac, so it doesn't ask you about everything.

- **Where:** the menu bar icon shows the time left. *Settings ▸ Learning This Mac* changes it.
- **You do:** nothing. Or make it 3 or 7 days, *Extend by a Day*, *End Now* or *Learn This Mac Again*.
- **Default:** one day. Shells, interpreters, your sensitive files and high-risk patterns are never learned.

::: details

##### How the learning day works

It learns in **waves at 5, 15 and 60 minutes, then every hour** until the day is over. *Settings ▸
Detection ▸ Learning day* makes it 3 or 7 days, *Extend by a Day* adds one, *End Now* finishes it, and *Learn This Mac
Again* starts it over. The menu bar icon shows how long is left.

During the learning day, what other signed programs do **again and again** goes to the on-device AI. Again and again
means at least three times, over at least an hour. The AI's sure *Safe* is applied and recorded as its decision
("learned during the learning day"). One-offs aren't typical, so they wait. After the learning day, the AI's answers
are suggestions again.

> [!NOTE]
> Shells, interpreters, your sensitive files and high-risk patterns are never learned, not even during the learning
> day. They wait for your own decision.

##### Needs You after the learning day

Needs You has one row per app with all its reasons. An example for an app installed after learning:
*signed by Zoom (trusted developer, no rule yet)*.

- **Trust** marks its patterns Safe, as your decision. For a signed app it also adds a baseline rule marked
  *Trusted by you*. That rule also covers the app's own sensitive places, but never high-risk, unsigned or
  downloaded ones. Unsigned or ad-hoc programs are trusted pattern by pattern, with no rule.
- **Interpreters and shells aren't listed** (python, node, ruby, bash, osascript…). They run any script they're
  given, so trusting them would trust a virus's script too. Their patterns stay New, visible in Patterns, and
  stories keep watching them.
- **Dismiss** hides the row. Its patterns stay New and aren't listed again.
- **See the patterns:** click *N patterns ›* to list them in the row.
- **More actions:** *⋯* ▸ **Mark Suspicious**, or **Show in Patterns**. Show in Patterns opens exactly those
  patterns, and a removable chip replaces the Show filter.

##### Baseline rules

**Baseline rules** appear in Patterns ▸ Rules. They are narrow:

- **One per app and its signer,** for example *Slack · Slack Technologies*. It includes the app's helpers, and the
  signer must match.
- **One macOS system rule.**

A rule keeps trusting that app's **future** normal-risk patterns, checked every 30 s.

After learning, a new app isn't added by itself. Use **Update Baseline** (Patterns ▸ Rules or Settings ▸ Learning This Mac) to
sort New patterns again and add rules for trusted apps among them. It is local and uses code signatures only, no AI.

- **Pause** a rule: its patterns go back to New and it stops applying. The rule is kept, so Update Baseline won't
  recreate it.
- **Delete** a rule: the same as Pause, and the rule is removed.
- **Remove all:** *⋯ ▸ Remove All Baseline Rules* removes every baseline rule.

::: rules

##### What the baseline trusts

Each wave sorts the New patterns seen so far into these groups:

- **Trusted:** marked Safe, with source "baseline". This needs all of the following:
  - normal risk
  - the acting program is signed by Apple or by the developer of an installed app. For a launch, the launched program
    must be too
  - a valid signature, and not quarantined
  - not in Downloads, temp, Shared or a volume
  - not touching a sensitive place (login items, credentials, mail, messages).
- **Exception for macOS system services:** daemons and agents on the sealed system volume may touch sensitive places.
  Indexing, sync and malware scanning is their job. This doesn't include command-line tools like `cat`, `sqlite3` or a
  shell.
- **On-device model:** for programs that are signed, but whose developer isn't trusted yet. This is never Claude. Its
  verdicts are suggestions in Needs You, and it never suggests Safe for high risk.
- **Needs You:** these stay New. This covers high risk, unsigned or ad-hoc programs, quarantined ones, Downloads or
  temp, sensitive places, or a program that is gone. Malware already on the Mac lands here, so the baseline can't be
  poisoned.
- **Never trusted or listed:** Hostwatch's own activity, and interpreters and shells (macOS's own included). They stay
  New.

##### When a decision reopens

A Safe pattern is **reopened** when something about it changes, whoever decided it (you
included). Reopened means back to New and listed first in Needs You as *Reopened: …*. This happens when:

- one of its steps is part of a story that fires (*part of a story: Slack → sh → curl*)
- its program contacts known malware infrastructure or is a known malware file. This reopens every Safe pattern of
  that program. A browser loading a page's file from a listed download site doesn't (see Threat lists)
- it becomes high-risk: the binary was swapped or modified, is quarantined or runs from a download/temp folder.

A reopened pattern is never decided again by a baseline rule, a learned rule, *Accept AI suggestions without asking*
or *Classify with AI*. Only your own decision (Mark, Trust, Accept) closes it. Decided By shows *Reopened*.

Your markings and learned rules win over baseline rules. Stories ignore baseline trust: they count
only your decisions and learned rules, so a chain still alerts.

##### Fewer decisions for you

- **macOS itself is always trusted.** Apple tools on the sealed system volume fall under the one *macOS system*
  rule, made by itself, from the first minute. This also applies when a trusted app starts them, such as Cursor
  running `/bin/rm`.
- **New apps from developers you trust get a rule by themselves.** The setting is *Settings ▸ Learning This Mac ▸ Trust new
  apps from developers you trust*, on. These rules are marked *Automatic*. A rule you delete isn't made
  again by itself, though Update Baseline still can.
- **A rule trusts only what its app normally does.** In its first week, it learns the app's kinds of behaviour
  (`launches node`, `connects to the web`, `reads ~/Documents`, `writes its own data`…). After that, a pattern of a
  new kind isn't trusted and comes to Needs You as *new for Slack: writes ~/Movies*. macOS's own rule doesn't learn
  this.
- **Needs You lists only what's active.** A pattern not seen for 7 days leaves it. It stays New in Patterns and
  comes back if it happens again.
- **Each Homebrew tool has its own row** (*jq (Homebrew)*), with its own reason. **Programs built in one place share
  one:** *Built in ProcessHUD* for a project's build output, *Go builds*, *Built by Claude Code in a temporary folder*.
  Grouping isn't trust. Each pattern keeps
  its own reason and your own decision, since a build is only as safe as its source.
- **Reasons say what's true:** *no longer on this Mac* for a program that's gone, and *started by X* when an Apple
  tool is listed because of the program that started it.
- **Recent automatic trust:** Patterns ▸ Rules shows *Trusted automatically in the last 24 hours: N new patterns
  (Docker 12, …)* with Show.

:::

:::

#### Rules learned from your decisions

Mark a few patterns yourself and Claude suggests rules that decide similar ones for you. Nothing changes until you approve a rule.

- **Where:** *Patterns ▸ Rules ▸ Learned rules*.
- **You do:** click *Suggest Rules…*, then *Approve* or *Reject* each one.
- **Default:** off until you ask. It needs Claude, so it isn't there with *Apple On-Device*.

::: details

##### Using it

1. Mark a few patterns yourself.
2. Click **Suggest Rules…** (Patterns ▸ Rules ▸ Learned rules).
3. Review the proposals that pass the checks. **Approve** applies a rule. **Reject** drops it.

What Claude learns from, besides the patterns you marked:

- **Your answers.** A question you answered the same way at least three times (*Allow Once* or *Block Once*) counts as
  a decision, from the Decision Log.
- **Your doubts.** Patterns you changed your mind about or took back are sent as ones no Safe rule may cover. A Safe
  rule that covers one is refused, other rules warn.

Approved rules are saved in `rules.json`. Suggesting rules needs Claude, so it's disabled when the engine is *Apple
On-Device*.

While it runs, **Needs You** shows a progress card with how many of your decisions were sent, a live timer and
**Cancel**. The Patterns tab reads *Patterns (…)*. Afterwards a result line says how many proposals came back and how
many passed the checks, or why none did.

##### When a rule pauses itself

Each rule keeps checking itself. At approval, a rule stores the decisions it must keep matching (examples) and
those it must never match (all your other decisions). It is re-checked at launch and whenever you mark something.

- **Paused:** if it now matches a counter-example, loses an example, or contradicts any of your decisions, it is
  **paused** with the reason.
- **Resume or delete:** it stays paused until you resume it (if it passes again) or delete it.
- **Effect:** patterns a paused or deleted rule had classified go back to their own state.

::: rules

##### What is sent to Claude

- your decisions (patterns *you* marked), with secrets masked
- your existing rules
- the story chains you muted and the signs you marked *Not a Threat*.

Claude's own verdicts are deliberately not used, so rules don't amplify the AI.

Your **Safe** decisions are sent only for **regular** patterns: seen at least 5 times, the first and last time at
least an hour apart. A Safe rule stops questions for good, so it must stand on behaviour that keeps happening.
Blocked and Suspicious decisions are always sent, because something that ran once may be exactly what to catch
again.

##### What comes back, and the checks

Up to 8 rules come back. Each has a kind (exec/net/file/any), a program and a pattern (`*` and `?` as
wildcards, case-insensitive) and an action (Safe/Suspicious/Blocked), with a short rationale.

Every proposal is checked on your Mac before you see it:

| Check | Effect |
|-------|--------|
| matches one of your decisions with a different status | **refused** (conflict) |
| program and pattern both name fewer than 4 letters/digits | **refused** (too general) |
| matches no pattern, or > 25% of all patterns (with ≥ 200 patterns) | **refused** |
| based on none of your decisions | warning |
| a Safe rule covering New high-risk patterns | warning (shows how many) |
| a Safe rule covering an interpreter or shell broadly (program or pattern < 4 letters) | **refused** |
| a Safe rule whose matching decisions are all on patterns seen < 5 times or within an hour | **refused** (not regular) |

##### Which decision wins

From strongest to weakest:

1. your markings and the baseline
2. your rules
3. Claude/on-device verdicts
4. automatic routine.

A rule's verdict counts as yours. It satisfies *Only New (not reviewed)*, and a Safe rule removes matching steps
from Stories.

:::

:::

### Connects the dots

One event rarely means much on its own. Hostwatch links related ones into a story.

#### AI sessions: what Claude Code did

Hostwatch follows a coding agent such as Claude Code, Codex or Gemini CLI, and everything it starts, as one session. You see what that session did.

- **Where:** *Group ▸ By AI Session* in Events, Patterns and Running Now, and in Time Travel.
- **You do:** pick *Only this session* to filter, or *Mark all Safe…* on Patterns.
- **Default:** on. Destinations a session reached carry a *via Claude · MyApp* tag.

::: details

A coding agent (Claude Code, the Cursor agent, Codex, Gemini CLI) is one process that starts many others: shells,
`git`, builds, `curl`. Hostwatch follows each agent process and its whole tree as one **session**, so you can see
what one session did, not just what `zsh` or `git` did in general.

##### Where sessions show

- **Events ▸ Group:** *No Groups*, *By Process* or *By AI Session*, next to the Show buttons. *By AI Session* gives
  one row per session with its events under it, the rest under *No AI session*.
- **A session band:** a band across the list, the way `claude --resume` lists sessions. It shows the maker's mark,
  the topic, then *MyApp · main · 12 min · 5 conn*.
- **On the band:** *Only this session* (the list keeps only that tree, *All sessions* takes it off), *Patterns*, the
  worst status among its events and their count. Right-click it for the same actions and the Claude session id.
  Groups open when shown, and one you fold stays folded while the window is open.
- **The maker's mark:** a small mark of the agent's maker drawn by Hostwatch: Anthropic's logomark for Claude Code,
  OpenAI's knot for Codex, Google's four-colour G for Gemini CLI, a cube for the Cursor agent. It appears on session
  bands and next to the kind of an agent's event.
- **The topic:** Claude Code's latest title for the session (or a title you set yourself, which wins), else the
  first prompt, else where it works. Hostwatch reads the transcript again whenever it changes, so a renamed session
  shows its new name. *Last asked* is your latest prompt.
- **Where it works:** the folder, with its repository for a git worktree (*shop-app › login-page*), and the branch
  checked out now.
- **One conversation, one session:** a front end or an IDE starts a new `claude --resume` for the same
  chat. Hostwatch reads the session id on its command line and keeps one session across those restarts.
- **One-off runs:** `claude -p` calls a front end makes (naming a chat, writing a commit message) join only once
  they run a command. One that runs nothing leaves no session.
- **Helpers:** Claude Code starts copies of itself for small jobs. One with no conversation of its own that runs
  nothing is not shown as a session.
- **Running Now ▸ Group:** the same control groups the running processes under their parent process (*By
  Process*) or under the AI session they belong to (*By AI Session*). CPU, memory, threads and writes are added up
  per group, and the PID column shows the count of processes.
- **Patterns ▸ Group ▸ By AI Session:** one band per session with the patterns it produced under it, the rest under
  *No AI session*. The band offers *Mark all Safe…* (after asking) for everything the session did so far.
- **Everywhere else:** in the Events table an agent's event carries the maker's mark next to its kind, with the
  session in the tooltip. A destination on the Network tab that a session reached carries a *via Claude · MyApp* tag.
  A story that happened inside a session starts with its name. In Time Travel, sessions are rebuilt from the recorded
  process starts, so the grouping works for yesterday's sessions too.
- **For Claude:** the MCP tool `agent_sessions` lists them, and `trace_process` with a session's pid shows what it did.
  The list is saved in `agent-sessions.json` while Hostwatch runs.

::: rules

##### How a session is found

- **Finding the topic:** with the Claude Code guard on, the guard tells Hostwatch which transcript belongs to the
  session. Without it, Hostwatch finds the transcript under `~/.claude/projects/` (in a folder named after the working
  directory) that started with the session. A session with no topic yet is named by where and when it started
  (*Claude in ~, 16:24*).
- **The trace:** Events ▸ Agents ▸ Trace reads the shown session's transcript on this Mac, every 2 s while it runs.
  Secrets are masked, nothing is saved, and it leaves the Mac only inside an *Ask AI…* about the session.
  A command belongs to the shell call running then whose words fit it. What Claude Code runs on its own beside a
  call stays apart in the turn.
- **Plain words:** commands without the agent's own description go to the local AI model, secrets masked. Its words
  are kept sealed in `command-words.json`.
- **Tokens in All Sessions:** read from each running session's transcript while that page is on screen. Of one longer
  than 64 MB only the end is counted, marked *≥*.
- **Pause:** a stop signal (SIGSTOP) to the agent and everything it started, its shell first so the terminal doesn't
  notice. Processes are known by pid and start time, so one that reused a pid is never touched.
- **Changes:** git gives stored file contents only. No filter, hook, pager or other program that a repository's
  settings name is started, and nothing is fetched.
- **Limits come before every other rule,** in the collector, in the firewall and in the app. They pause when you pause
  protection, and don't hold while Hostwatch isn't running. The agent's own AI service always passes *Only these
  sites*, its commands' connections there don't.
- **Kept sealed:** what you called fine in `agent-fine.json`, limits in `agent-limits.json`. Every pause, stop, *Fine*
  and change to a limit is in the Decision Log.
- **How events are matched:** by process lineage at the moment each event arrives. A child that detaches and is
  adopted by `launchd` keeps its session. An agent started by an agent (a sub-agent) is part of the outer session.
  Claude Code's own helper processes aren't sessions.
- **Agents already running when Hostwatch starts** are picked up from the process list (once a minute, or every few
  seconds while Running Now is open).

:::

:::

#### Stories: chains, not single events

Hostwatch links small steps of one program and its children, such as a download, a shell and a new login item, into one story. It warns you when they add up.

![A Dangerous story: a quarantine flag removed, cookies read, a launch agent written and connections to new servers, joined into one chain.](../images/site/story.webp)

- **Where:** a macOS notification with a sound, a pinned banner on the HUD and the *Stories* tab (⌘4).
- **You do:** *Ask AI* about the whole chain, or *Not a Threat* so its signs never count again.
- **Default:** on. A story needs two steps and a score of 5 within 15 minutes. It turns Dangerous at 8.

::: details

##### Where you see stories

- **Banner:** a pinned banner at the top of the HUD. Double-click it to open it.
- **Stories tab:** the full timeline. **Ask AI** sends the whole chain.
- **Notification:** one when a story first appears, with its chain and signs. Click it to open the story. Switch it
  off in Settings ▸ Notifications.
- **Sound:** a sound plays when a story first fires, with or without the notification. *Play Hostwatch's own sounds*
  in Settings ▸ Notifications turns it off.
- **Menu:** **Stories** in the menu.

##### What you can do in a story

- **Not a Threat:** the story goes, and its exact signs never count again: this program with this destination, folder
  or command. The same program doing anything else, or another program doing this, still counts. Settings ▸
  Detection ▸ *Marked not a threat* forgets them all.
- **Delete:** the trash button deletes it.
- **Related:** *Possibly related (within 30 min, no direct link)* lists stories that may belong to the same attack.

##### Story window

Double-click a story (or **Show Chain**) to read it like a timeline: what ran, what it did, and why each step counts.

- **Each step** shows its time, its stage (coloured for strong stages) and one sentence, such as "sh started curl",
  "curl connected to evil.example:443" or "sh wrote ~/Library/LaunchAgents/x.plist". It also shows the command line
  or address, and why it counts.
- **Attack steps** names the techniques seen so far, in order, as security tools do (MITRE ATT&CK), such as
  *Credentials from Web Browsers (T1555.003)*. Each step in the timeline carries its own.
- **What could come next** lists up to three steps that most often followed in published Mac attacks, and what would
  hold each one where something can. It shows only when at least three attacks agree. It changes no score and blocks nothing.
- **Lineage:** steps are indented by process lineage, so a child runs below its parent. A *Processes in this chain*
  tree lists them with their signers.
- **All activity** adds everything those processes did from a minute before to two minutes after the story. It comes
  from history, or from what's still in memory when history is off. These events are dimmed between the suspicious
  steps.
- **Per step:** double-click or right-click a step to ask AI about it, show it in the timeline, or copy it.
- **At the bottom:** *Ask AI About This Story*, *Show in Timeline*, *Dismiss* and *Not a Threat*.
- **Ask AI About This Story** opens a window about the whole story: its card, every step in order, and the evidence
  the AI reads. The last step's process is looked at in detail, and its row says so. The AI also gets up to two
  published Mac attacks with similar steps, from a list built into the app.

::: rules

##### Stages and their weights

Hostwatch tags suspicious **stages** and adds up their weights per **process tree** over a 15-minute window. A
process tree is one program and the processes it started.

| Stage | Example | Weight |
|-------|---------|--------|
| Download | write into `~/Downloads`, `/Users/Shared` | 1 |
| Quarantine removed | `xattr -d com.apple.quarantine …` or `xattr -c(r) …` (not `-p`/`-l`) | 3 |
| Ran downloaded/temp file | exec from Downloads, temp, `/Users/Shared`, volumes | 2 |
| App started a shell | Slack/Office/a browser starting `sh`, `python`, `osascript` | 3 |
| System tool | `curl`, `nc`, `osascript`, `base64`, `security`, `launchctl` … | 1 |
| Encoded/piped command | `curl … \| sh`, `sh <(curl …)`, `base64 -d`, `osascript -e`, `python -c` code that runs something, goes online or calls a decoded name. Only where a shell would run it: a `\|` or `eval` inside quotes, a file name or a jq filter is data | 3 |
| Autostart write | LaunchAgents/Daemons, login items, shell rc files | 4 |
| Credential access | keychains, SSH/cloud keys, browser stores, `security find-generic-password` (unless a trusted signed parent reads its own item, or a tool reads its own sign-in: `aws` in `~/.aws`, `kubectl` in `~/.kube`, `gcloud`, `az`, `gh`, `docker`, `trivy`) | 3 |
| Outbound connection | to a public IP/host. Shown in the chain, never counted | 0 |
| Unsigned download ran | unsigned/ad-hoc code, quarantined or in a download/temp folder | 3 |
| Binary replaced | a known path whose signer changed (see Code signing) | 5 |
| New domain | first contact with a domain after the baseline (see New domains). Not for web browsers: reaching new domains is what browsing is | 2 |
| Beaconing | steady-interval contacts from an untrusted program or to a raw IP/new domain | 3 |
| Raw-IP connection | public IP, unusual port, no DNS answer, untrusted program | 2 |
| On a blocklist | a HaGeZi match, or an address-only match other than Feodo Tracker's (see Threat lists) | 3 |
| Known malware | a malware tracker's exact domain, a Feodo Tracker address, or a known malware file | 8 |

##### When a story fires

- **Two signs from two events:** one event is one piece of evidence, however many stages it shows. A listed
  connection is not also a second sign by being a connection.
- **Normal trees:** at least two stages, score ≥ 5, and a strong stage (quarantine removal, encoded command,
  autostart, credentials) or an app spawning a shell.
- **Your own terminal, IDE or coding agent:** trees started there need score ≥ 6 with a strong stage. So `go run` from
  `$TMPDIR` plus `curl` stays quiet. Score 5 is enough when one program reads a credential and reaches a new domain.
- **Dangerous:** at score ≥ 8, or autostart + network, or quarantine removal + running the file.
- **Everyday signs don't count:** a pattern seen for three days or more and at least ten times is everyday on this
  Mac, unless it is in doubt. In doubt means Suspicious, Blocked or sent back to you. Its weaker signs are shown in
  the chain as *Everyday on this Mac, not counted*. Threat matches, swapped or unsigned binaries, autostart writes
  and quarantine removal always count.
- **Once a day:** the same threat-list match for the same program joins the story already told that day, quietly.

##### How process trees are formed

Each app action, launchd job, command typed in a terminal, or command a coding agent runs is its own tree. Its children
stay together. A file written by one tree and then run (or un-quarantined) by another joins the stories. Browser
`.crdownload` files are matched too, e.g. *Google Chrome → xattr → Cleaner*: download · quarantine removed · ran it ·
LaunchAgent · beacon.

**Your Safe marks:** patterns **you** marked Safe never feed stories. Claude/baseline verdicts do, because they judged
one step alone.

**Command lines:** new processes carry their **command line**, shown in the Activity list and given to Claude.
Secrets like tokens, passwords and URL credentials are masked.

:::

:::

### Watches the network

Every connection and domain, and a firewall that can ask before anything new goes out.

#### Network: new domains

Every website and server your apps talk to, in one list. A domain your Mac has never contacted before is marked new.

- **Where:** the *Network* tab (⌘5) ▸ *List*.
- **You do:** open a row to *Block* or *Allow*. Right-click for *Block for an App* or *Forget*.
- **Default:** on, after a one-hour learning period. A new domain carries a **NEW DOMAIN** badge for an hour.

::: details

##### The Network tab

Open it with ⌘5, or *Network* in the menu, which shows a badge. It is one timeline of
destinations, newest first. Each row is a domain, or an address without a name.

- **Columns:** Last Seen · Destination · Firewall · Domain · Programs · Connections · First Seen. Every column sorts.
- **Domain status:** New, Seen, Known, Baseline, or on a threat list.
- **Firewall:** what the firewall does there. Passes, Asks or Would ask, Blocks or Would block, Blocked by you,
  Waiting for you.
- **Waiting connections:** connections held in Ask wait in a strip on top.
- **Filters:** All, New Domains (first seen in the last 24 h), Blocked & Undecided. The filter you picked is
  remembered.

Open a row to see the programs that connected, with **Block** / **Allow**. These mark the pattern, as in Patterns. On a
blocked destination you get **Allow Instead**, and **Show Program in Finder** takes you to the program.

Right-click a row to **Mark Known** or mark as not known, to Block or Allow, to copy, or to **Forget** the domain.

##### Block one domain for one app

Block and Allow decide the connection's pattern, and an ordinary app has one pattern
for the whole web (`TCP internet:443`): blocking it stops the app everywhere. To stop an app reaching just one domain,
right-click the domain ▸ *Block for an App* and pick the app. The apps that reached it are listed.

Or right-click one of its connections ▸ *Block example.com for Slack*. The rule covers the domain's hosts
(`api.example.com` counts under `example.com`). It comes before any pattern status, so a Safe pattern doesn't let it
through, and it shows as *Blocked by you* with an **Unblock** button. It stops connections in Ask and Strict. In Watch
it shows what it would block. A connection already open finishes, and one let through in the last five minutes may
pass until that answer runs out.

##### On a threat list

A destination a threat list names is blocked whatever you decided, and says *On a threat list*
with the list's reason. Shared hosts (GitHub's raw files, cloud storage) are sometimes listed for one bad file.
*Allow Anyway…* asks once, explains the risk, and then lets that one program reach that domain. It is an Allow on
the program's card in *Network Firewall ▸ App rules*. *Undo Allow Anyway* takes it back.

##### Forget a domain

**Forget** does three things:

1. The domain is new again next time.
2. Its connections leave the firewall list.
3. The Allow or Block you gave them in the firewall (question, Network tab) is reset, so they're asked about again.

Decisions made in Patterns stay. A firewall decision is per pattern, so other destinations of that pattern are asked
again too.

##### Domain details and risk score

Open a domain to see who contacted it and when, with a simple risk score and the reasons behind it.

To open it, double-click a domain in the Network tab, or right-click ▸ *Details & Ask AI…*. The window shows the domain
with chips for New / Usual / Known, beaconing and untrusted programs.

Next comes a **local risk score (0–100)**, with each reason and its points:

| Reason | Points |
| --- | --- |
| Not usual on this Mac | +20 |
| First seen in the last 24 h (with not usual) | +10 |
| Reached by unsigned, ad-hoc, quarantined or downloaded software | +30 |
| Beaconing | +25 |
| An often-abused top-level domain, the last part of the name (.xyz, .top, .zip, …) | +15 |
| An internationalised `xn--` name | +15 |
| A random-looking (generated) name | +15 |
| Known | −30 |
| Usual (baseline) | −20 |
| Used by 3+ programs | −10 |

Below the score you see:

- the hostnames and current addresses
- first and last contact (you can open the first in Time Travel)
- the programs, with their signers
- recent connections

**Ask AI** works with Claude or on-device, with the same bar as event details. It answers with a verdict, a confidence
and its own **RISK** score. The evidence it gets is in the collapsed section, and you can edit it first.

::: rules

##### What counts as a new domain

Hostwatch keeps an inventory of every **registrable domain** your programs connect to. That is the name someone
registers, so `edge.slack.com` is listed as `slack.com`. For each domain it records first and last seen, the connection
count, the hostnames and the programs. The list is saved in `~/Library/Application Support/Hostwatch/domains.json`.

- **Counted:** hostnames confirmed by DNS, or named on the command line (inferred connections).
- **Not counted:** reverse-DNS provider names, IP-only connections, `.local`/`.arpa` names, and macOS system daemons.
  The daemons talk to Apple constantly.

On first launch, every domain in recorded history counts as known. The next
**hour** is a learning period. To stop it early, use Network tab → *End Learning Now* (or *End Now* in Settings ▸
Detection).

Some domains are not learned, even during learning. A domain first reached by unsigned, ad-hoc or quarantined code, or
by a program in Downloads / Shared / a volume, stays new.

A domain first contacted after this baseline is new. For **1 hour**, its
connections carry a purple **NEW DOMAIN** badge in the HUD and the Events list. During that time they:

- **Pass filters:** they pass *Only Important* and *Only New*.
- **Feed Stories:** they add a **New domain** stage (weight 2) to Stories. For example, *Slack → sh → curl* fetching
  from a never-seen domain is Dangerous.

##### Beacons and raw-IP connections

Flags two habits of malware: calling home at a steady rhythm, and connecting straight to an IP address without looking
up a name.

**Beaconing** is one program contacting one destination (a domain, or an IP without a name) at a steady interval.
Hostwatch looks for:

- at least 6 contacts
- an average gap of 10 s–1 h
- jitter ≤ 25%, meaning the gaps vary by at most a quarter

Many apps do this legitimately, such as Slack's heartbeat every ~2 min, or telemetry. So it only counts when the
program is **untrusted or a system tool** (`curl`, `python`, …), or the destination is a **raw IP or a new domain**.
Then the connection carries **BEACON ~60s**, and a strong **Beaconing** stage goes to Stories.

A **raw-IP connection** goes straight to an address without a name lookup. Hostwatch flags it when all of these hold:

- the destination is a public IP
- the port is unusual (not 80/443/53/853/123)
- no DNS answer came before it
- the program is untrusted or a system tool

It gets a **RAW IP** badge and a **Raw-IP connection** stage in Stories.

Both signals pass *Only Important* and *Only New*.

:::

:::

#### Network map: who reaches this Mac

A picture of your connections that also shows what the list can't: who tried to reach this Mac.

![The network map: a device on the home network scanning this Mac's ports, the programs going out and their destinations.](../images/site/network.webp)

- **Where:** the *Network* tab (⌘5) opens on its *Map*.
- **You do:** select anything to follow its flow, filter by direction and time, block from the details panel.
- **Default:** on. It only listens and never scans your network.

::: details

The Network tab opens on its **Map** (the *Map | List* switch at the top left, which remembers your choice). It draws the same connections as a picture, with what
the list can't show: who tried to reach this Mac.

##### Reading the map

- **Four columns, left to right:**
  - **Reaching this Mac:** devices on your network (the router, phones, computers) and addresses on the internet that
    tried to connect.
  - **This Mac:** programs listening to the network, with *All networks* in orange when anyone on a network this Mac
    joins can reach them, then the programs going out.
  - **Way out:** Wi-Fi or Ethernet through the router, a VPN, or your network directly. A VPN that carries only some
    destinations (a split tunnel to a company's 10.x network) is its own way out, and those addresses are destinations
    behind it, not devices on your network.
  - **Destinations:** grouped by domain, blocked and new ones always in view.
- **Lines:** thicker for more connections. Grey is allowed, red dashed is blocked or refused, orange is new in the last
  day. Every state also has a word or badge.
- **Every connection out** is drawn, allowed or not: a connection to a device on your network (`ssh` to a server at
  home) ends at that device, by name and address.
- **Select anything** to dim the rest and follow its flow: a destination shows the programs that reached it (even ones
  folded into "and 18 more") and the way out each used. A program shows its own destinations, a way out its programs
  and destinations. Only the busiest that fit are drawn, the rest fold into "and N more", and the details panel lists
  them all. Click an empty spot to clear the selection.
- **Filters:** Everything, Going Out, Coming In, Your Network. **Range:** Last Hour, Today, Last 7 Days.
- **Show more:** a column shows its first few, and more when the window is taller. Each way out always keeps its
  busiest destinations in view, so a VPN's few connections never hide behind the Wi-Fi's many.
- **All of them in a table:** click *and 12 more devices* (or programs, destinations, addresses). The map makes way
  for a table: each one's address, connections and status, the details panel beside it and the same right-click
  menu. The window's search filters it, and *Map* goes back.

##### The details panel

The panel on the right shows what you selected.

- A device: its model, maker, all its addresses and its status. Also when it was first seen, whether its hardware
  address is private, the programs on this Mac that connected to it and its tries by port. *Mark as Mine* means it
  is never new again, a name field lets you name it, and *Forget* forgets it and its tries.
- A program: its connections, first and last seen, its way out, and *Process Details* under the map (the panel
  Events shows: status, launch chain, Ask AI, Watch Closely). Right-click a program or a listening program ▸ *Show
  Process Details* does the same.
- A way out: the router (maker, hardware address, network), a VPN's routes, and the destinations and programs
  through it.
- A destination: its connections, addresses and way out.
- A listening program: its process and who tried to reach it.

##### Going back in time

The toolbar's *Time Travel* (⌥⌘T) works on the Network tab too. It opens the same timeline at the
  bottom of the window, and the map follows the playhead: it shows the hours around the moment you picked, by the
  hour. The way out is drawn with today's routes. *Show: New* (next to *Show: All*, each with its count, as on the
  Events tab) keeps what wasn't there in the 7 days before: new devices, fresh connections and first tries.

##### Blocking from the network map

Right-click anything on the map to block it.

- **Block from the map:** right-click anything.
  - **A device or an address:** *Block This Device* stops everything from it and to it, whatever the firewall's mode.
    A device is blocked by whatever address it has on the network it's on. The router can't be blocked: that would cut
    this Mac off.
  - **A listening program:** *Block Other Machines from Port 8000*. This Mac can still reach it.
  - **A program:** *Block Safari's Connections* marks its connections' patterns blocked, as Block does in the list.
  - **A domain:** *Block example.com for Every Program* adds it to your destinations in Protection.
  - Program and domain blocks are the firewall's, so they stop connections on Ask or Strict. On Watch the map says
    it will only show what it would block.
  - **Why a tile is red:** its details say who stopped it and why, as *AI (Claude) marked its pattern TCP internet:443
    Suspicious*, and when. *Show Pattern* opens that pattern, to mark it Safe. The right-click menu says it too. Once
    the firewall is off Ask and Strict, the tile reads *Blocked Earlier* and *Clear Blocked Mark* takes the red off.
    A block from before Hostwatch kept reasons says so.
  - **Everything you blocked is listed in Protection ▸ Network:** domains, addresses, devices and ports in *Your
    destinations*, what one program may reach on its card in *App rules*, each with its way to unblock. *Add Domain or Address…* there adds one by
    typing it, and an address's card offers *Block both ways*.

##### Networks: home, work and the ones you trust

A network is known by its router, and each one gets a profile you can trust or not.

- **Home and work:** a network is known by its router. When the Mac moves, the map shows the devices of the network
  it is on now, whatever its range (10.x, 172.16.x, 192.168.x or a company's own). The first look at a network is its
  baseline, so arriving somewhere new doesn't mark everyone there as new. A different router at the same address
  (192.168.1.1 at home and at work) is not a *Router changed* story either. That story needs the devices around the
  router to be the same ones.
- **Networks you trust:** every network gets a profile in Protection ▸ Network ▸ *Networks*, named after its router
  (rename it "Home" or "Office"). The network Hostwatch first learned on is trusted. A new one is treated as not
  trusted, and the map asks *Trust It* or *Keep Not Trusted*. On a network you don't trust:
  - other machines can't reach programs listening on all networks (a dev server, file sharing)
  - the firewall asks about new connections, and goes back to Off or Watch when you leave or trust the network
  - any device that tries to connect raises a story
  Each can be turned off per network.

##### Uploads, and who tried to connect

The map counts what each program sends, and the addresses that tried to reach this Mac.

- **Upload watch:** the map counts the bytes each program sends and receives, per destination (from macOS's own
  connection statistics, every 10 seconds). *Connections | Data Sent* at the top switches what lines, counts and
  order measure. The details panel shows each program's, destination's and device's data sent and received.
- **Large upload:** a story, when 100 MB or more goes within an hour to a destination that program first reached
  today. On your network it counts only to a device that isn't yours (not marked yours, not there from the map's
  first day), and never for macOS's own programs (Time Machine, AirDrop, AirPlay). The map's first day is its
  baseline.
- **Who tried to connect:** the Network tab (and Network in the menu bar menu) shows an orange count of the devices and
  addresses that tried to connect to this Mac since you last looked. Press *Tried to Connect* on the map to see who:
  - each one's name, address, the ports it tried, what it reached, how often and when, new ones first
  - click one to select it on the map, with its details and *Block* on the right
  - *Mark as Seen* keeps the tries and clears the count
  - *Clear* ▸ *Clear Refused Tries* or *Clear All Incoming Tries* forgets them. Right-click a device, an address or
    *Closed ports* ▸ *Clear Tries* for just those.
- **Ask AI who it is:** select a device or an address that tried, then *Ask AI: Who Is This?…* in the details panel
  (or right-click it). The window is Ask AI's, with the address, the device, the ports tried and what listens there.
  The AI says who it likely is, why it tried and what to do. [Evidence for a try](#evidence-collected) lists what it reads.
- **Search:** the window's search field filters the map by name. A program, a domain, a device's name, model or maker,
  an address or a port keeps what matches and what it connects to.

::: rules

##### What each device is

Its maker comes from the first half of its hardware address (IEEE's public registry,
shipped with Hostwatch, never looked up online). Its model and name come from what it announces on your network
(Bonjour: "iPhone", "MacBook Pro", "Apple TV", a printer's model, a Chromecast). Phones use a private, made-up
hardware address per network, which has no maker. Their announcement still names them.

##### Stories from the network map

Four things raise a story: two kinds of port scan, a new device reaching this Mac and a changed router.

In detail:

- **Port scan:** one address on your network trying ten ports within a minute.
- **Port scan from this Mac:** a program on this Mac reaching 30 ports on one device, or 30 devices, within a
  minute. macOS's own programs aside.
- **New device reached this Mac:** a device first seen today reaching a program that listens.
- **Router changed:** the router's hardware address changing. A new router does this, and so does someone posing as
  it.

Tries from the internet are shown on the map but raise nothing, since scanners try every public address all day.

Each is a notification too, in its own words: who tried and which ports. It comes at most once an hour for the same
address.

##### New open ports

A program that starts listening on a port other devices can reach is a notification: "Port 8000 is open to your
network". It isn't a story, since opening a port is ordinary. It is news when you didn't mean to.

- **Once per program and port:** the same server tomorrow says nothing. After 90 days unseen it is new again.
- **Not for local ports:** a server only this Mac can reach (`127.0.0.1`) never notifies.
- **macOS's services:** a fixed port counts, so turning on Remote Login or Screen Sharing says so. The changing ports of
  AirDrop and Handoff don't.
- **The first look:** what already listens when Hostwatch first looks is this Mac as it was.
- **To close it:** right-click the program on the map ▸ *Block Other Machines from Port 8000*.

Both kinds have a switch in Settings ▸ Notifications.

##### The map only listens

Hostwatch never scans your network.

It reads what macOS already knows (the neighbour and route tables,
listening sockets), counts incoming connection attempts, and listens to what devices announce (it asks for
announcements every 15 minutes, on your network only). The devices and tries are kept encrypted in
`network-map.json`: tries for 7 days, devices for 30, yours always. Devices present when Hostwatch first looked are
never shown as new.

:::

:::

#### Firewall

Choose how strict to be: only watch, ask you about each new connection, or allow only what you've approved.

![A firewall question: node wants to connect to registry.npmjs.org.](../images/site/firewall.webp)

- **Where:** *Protection ▸ Network Firewall*, or the Overview's Network card.
- **You do:** pick Off, Watch, Ask or Strict. Answer *Allow* or *Block*, and add Global rules and App rules.
- **Default:** off. *Start Watching* on the Overview turns on Watch, which blocks nothing.

::: details

Pick a mode in *Protection*, on the Overview's Network card or the *Network Firewall* page: **Off**, **Watch**, **Ask**
or **Strict**. The connections themselves are in the **Network** tab (⌘5), next to the domains.

- **Watch:** judges every connection and lists what wouldn't simply pass. Watch blocks nothing.
- **Ask:** something new waits, with no time limit, while a window asks you **Allow / Block**. *Always Block* blocks
  that destination (its domain, or the address when it has no name) for that program, so its other destinations are
  still judged. *Always Allow* marks the connection's pattern Safe. The second *Allow Once* for a pattern reads *Allow
  for This Session*, as in Protection. Unblock on the app's card is in effect at once.
- **Strict:** something new is refused.

##### Firewall rules: Global rules and App rules

The *Network Firewall* page has your rules in two sections built the same way.

- **Global rules** are for every program. The section is tinted light blue, with a globe beside its name. Its first card, **Everywhere**, covers every destination, your network too:
  **Firewall decides** (the default) or **Block**, which blocks every program's traffic but the apps you allow
  everywhere. Below it, specific domains (their subdomains too) and addresses, each **Firewall decides**, **Allow** or
  **Block**.
- **App rules** has one card per app. *Add App…* picks an app (it covers every program inside it) or a command-line
  program.
- **A card** has its own **Everywhere** (Firewall decides, Allow or Block) and its own domains and addresses, each
  Allow or Block. Click its bar to open or close it: closed, it reads like "Blocked everywhere · 2 allowed".
  *Always Block* and *Allow Anyway* in a firewall question add the destination to the app's card.
- **Also on the card:** the program's connection patterns you blocked (Suspicious or Blocked, with the port and who
  did it, each with *Unblock*) and the destinations you asked to be asked about again. A program with only those
  still gets a card. Removing a card takes all of it back.

The first rule that decides wins:

1. The app's own domains and addresses, the most specific one.
2. The app's Everywhere ▸ Block, your network too.
3. The global domains and addresses.
4. The app's Everywhere ▸ Allow. A threat list still blocks it unless you chose *Allow Anyway* for that domain.
5. The global Everywhere ▸ Block.

So an app's own rules win over Global rules. But an app you allow everywhere still meets a domain the Global rules
block, and an app you block everywhere still reaches what its own card allows. Like every firewall rule, they stop
connections in Ask and Strict, and Watch lists them as would block. A change is in effect at once: a connection
already open finishes. Hostwatch itself is never blocked. Program exceptions on the global cards from older versions
moved to the apps' cards.

> [!WARNING]
> Strict refuses everything new that you haven't allowed, also while Hostwatch isn't open. Start with Watch to see
> what it would block.

##### The firewall's question

All the questions share one window, in the middle of the screen. Each question is one card in two halves: at the
left the program, where it connects and who started it, at the right what the AI thinks over the four answers. When
more wait, they stack as a deck behind it:

- **AI first:** a new connection waits while the AI you chose looks at it, as launches and files do (see *AI checks
  first* under Protection). A clear Safe lets it through this time without deciding anything, otherwise the
  right half shows the AI's conclusion, tinted in its verdict's colour. *Ask Claude* still asks Claude for the longer
  explanation.
- **Step through:** the footer says *1 of 3* and names the next one. The arrows, or ⌘[ and ⌘], bring another to the
  front. Answer one and the next comes forward.
- **The same program:** when the program in front asks more than once, *Block Both Once* and *Allow Both Once* (or
  *All 3*) in the footer answer every waiting connection of that program.

The footer stays until the last one is answered, and the card keeps its height, so the buttons don't move under your
pointer. A connection from a program whose launch you're being asked about waits for that answer first.

The card is a Liquid Glass card like macOS's own alerts. It says who started the program: the launch chain as a short
column from its origin (a terminal, an app, Claude Code) down to the program. It also shows the program's own command
line, so *python3.12* shows the script it runs, and why it's asked. Your answer marks the pattern Safe or Suspicious
and answers its other waiting connections.

*Ask Claude* (⌘K) in a question window gathers the same evidence as Ask AI: signature, location, parent, quarantine
and the connection, with the firewall's question first. The right half then shows Claude's short advice:
what it suggests, **Allow** or **Block**, and why, then the program and the destination, the risks as chips, and a
verdict with a 0–100 risk badge. What the on-device AI thought becomes one line under it. It never
answers for you.

::: rules

##### How a connection is judged

Watch judges every TCP and UDP connection Hostwatch sees. The first rule that matches
wins:

1. Hostwatch itself passes.
2. A program you always block Everywhere is blocked (your network too), and with Everywhere on Block, every program
   but the ones you always allow there.
3. Local network (loopback, LAN, link-local, multicast) passes.
4. A known malware address blocks, even if Safe.
5. A pattern marked Suspicious or Blocked blocks.
6. Safe passes.
7. Then by risk: high-risk blocks, and routine (macOS, trusted developers) passes.
8. A sealed macOS binary that isn't a shell or tool passes.
9. Anything else new is asked about.

What wouldn't simply pass is listed in the Network tab: the last 7 days, at most 500, kept in `firewall-watch.json`.
Each entry is judged again with its pattern's current status. Allow / Block mark the pattern Safe / Suspicious.

##### How Ask and Strict stop connections

In Ask and Strict, Hostwatch's collector sends new outgoing connections
through a relay on this Mac, so they can be held or refused. It uses pf rules in the anchor `com.apple/hostwatch`,
which point connections to the relay on port 46110 (loopback only).

- **Redirected:** every new outgoing TCP and UDP connection of non-root users, IPv4 and IPv6, on every interface.
- **Not redirected:** macOS's DNS service, and loopback, LAN, link-local, multicast and CGNAT.
- **Already open:** connections already open aren't touched.

For each connection, the relay finds the original destination and the program that opened it, and for TLS reads the
server name. Nothing is decrypted. There is one question per program, protocol, destination and port, however many
connections wait. The answer:

- **Allowed:** passes, remembered 5 min.
- **Blocked:** refused (1 min).
- **Something new:** refused in Strict. In Ask it waits, with no time limit, while its own window asks **Allow /
  Block**.

##### When the firewall steps back

What happens to waiting connections when you change the mode, when the app isn't running and when the relay
fails.

**Changing mode or losing the app.**

- **Leaving Ask:** what still waits is decided by the new mode. Off or Watch: pass. Strict: refused.
- **Without the app:** Strict refuses and Ask passes.

**Fail-safes.** The redirect is removed:

- when the mode leaves Ask/Strict
- when the collector stops
- by a watchdog, when the collector's process is gone
- at the next collector start (stale rules)
- at reboot
- when a self-check of web access through the relay (every 30 s) fails twice. This also switches the firewall back
  to Watch.

> [!NOTE]
> The firewall doesn't cover programs running as root, macOS's DNS lookups or the local network. Hostwatch itself
> always passes.

##### The firewall and containers

Docker Desktop runs containers in a Linux VM. On macOS, a container's connection
is opened by Docker's backend (`com.docker.backend`), so the program inside (curl, pip…) can't be seen.

Connections of these VM gateways are judged **per destination**: Docker's backend and vpnkit, Podman's `gvproxy`,
OrbStack's helper, `limactl` and QEMU. The pattern is `TCP pypi.org:443`, not `TCP internet:443`. They never pass on
the gateway's trusted signature.

- **Asked once per domain:** each new domain a container reaches is asked about once ("A Docker container wants to
  connect to pypi.org").
- **Block applies to all:** Block stops it for every container.

VMs with bridged or shared (NAT) networking send packets from the VM's own interface, not from a Mac process, so the
firewall never sees them.

:::

:::

### Steps in when needed

When something looks wrong, pause it, or watch it closely to see what it does.

#### Launch and file protection (Protection)

Protection can stop a launch, or a program reading places like your SSH keys, before it happens. Watch shows what it would stop. Ask and Strict stop it.

![The Protection overview: the state at the top, then a card each for Launches, Files and Network with its mode and what it stopped or would stop.](../images/site/protection.webp)

- **Where:** the *Protection* tab (⌘3): Overview, Launches, Protected Files and Folders, Network Firewall, Found and Decision Log.
- **You do:** pick a mode for each area, then allow or block what it found.
- **Default:** off. *Start Watching* turns on Watch everywhere.

::: details

##### The pages

The Protection sidebar has six pages.

- **Overview:** the state at a glance, the one next step and a card per area. The shield is grey when off, purple
  while rehearsing, green while protecting and orange while paused.
- **Launches:** the launches area, with its activity, its kinds and your folders.
- **Protected Files and Folders:** the files area, with its activity, Global rules and App rules.
- **Network Firewall:** the firewall, built the same way.

The three area pages share one header: the mode, then *?* for how the area decides. Each page's activity ends with
*Review in Found*.
- **Found:** what the rehearsal found that nobody decided yet.
- **Decision Log:** every decision you made, and what was decided without you.

The window's subtitle says the same state as the Overview, the firewall included: *Rehearsing*, *Protecting* or
*Protection paused*.

##### The Overview

The one next step comes first: **Start Watching** turns on Watch everywhere when all is off, then **Pause for 15
Minutes** or **Resume**. Pause stops everything, rehearsal included.

Below it is a card per area, each in the colour Events gives that kind: Launches (programs that start), Files
(programs that open the places you protect) and Network (programs that connect out). Each has its four modes, what the
chosen one does, today's numbers and one footer to its own page. Found keeps its count in the sidebar. The Help button explains the modes and how quickly Ask and Strict act.

Each card has a chart: what was stopped (or would be) in red, what was asked about (or would be) in grey. *24 Hours |
7 Days | 30 Days* above the cards switches all of them: the last 24 hours by hour, or the last week or month by day.

- **Two numbers per card:** the totals of its chart. The cards share one scale, so bars side by side compare
  honestly.
- **Reading a bar:** hover over it for its numbers. VoiceOver reads each bar and offers the chart as an Audio Graph.
- **The firewall's chart:** counts new destinations by when they were first seen. Hourly counts are kept for 31 days.

##### The area pages

*Protected Files and Folders* opens the way the Overview does, for its area only.

- **Header:** in the area's own colour (indigo for files). Its state is a pill: grey off, purple watching, green
  protecting, orange paused. Then the mode, one sentence and five facts in one strip: its protected places, the app
  rules, the place found most in, the last program stopped and what waits for you.
- **Activity:** the area's chart and numbers over the chosen range, beside what it **found most**, with *Review in
  Found*.
- **Rules:** **Global rules** (tinted a light blue) and **App rules**, below.

*Network Firewall* is built the same way, with a teal header. Its facts are blocked or would block, passed, your
rules, the relay's status, this network and whether you trust it. How it decides is behind the Help button.

Then come its activity with the destinations found most, the connections waiting for your answer (the row's badge
counts them), **Global rules**, **App rules** and Networks. *Forget Seen Connections…* (in Found's *Forget* menu, with a
confirmation) starts the list of seen connections again and never touches a rule. A long section opens in full with
*Show all*.

##### Protection modes: Off, Watch, Ask and Strict

Launches and Files each have four modes, like the firewall.

- **Off:** the area does nothing.
- **Watch:** the default. It stops nothing, marks what would be stopped and counts what would be asked about.
- **Ask:** a launch, or an open in a protected place, waits while a glass panel asks you.
- **Strict:** what nobody allowed is blocked.

Ask and Strict act before it happens. With Endpoint Security, macOS holds the launch or the open until Hostwatch answers, so a blocked program
never starts and a blocked file is never read. Your shell just waits, as for a slow program, and there's nothing to
resume.

> [!WARNING]
> Strict for launches stops every launch nobody decided yet, builds included. Watch first: its counts on the
> Overview show what Ask and Strict would do.

##### New launches by kind

In Ask, a new launch nothing decided yet can be settled by its kind instead of a question. *Protection ▸ Launches*
sets each kind to Allow, Ask or Block. Every kind asks until you change it. **Ask Less**, above the kinds, allows the usual ones at
once (ADR 0043).

| Kind | What it is |
|---|---|
| Apps from identified developers | Signed with a Developer ID, not a shell or interpreter |
| Apple's own tools | Signed by Apple: `codesign`, `ditto`, Xcode's tools |
| Package-manager tools | From Homebrew, cargo, go, npm and the like, and their scripts |
| Scripts in your folders | `python3 scripts/x.py`, `bash ./plan.sh`, in a folder of yours (below) |
| Scripts your coding agent wrote | In Claude Code's own temp folder, while only you can write to it |
| What your builds make | SwiftPM manifests, programs in `.build`, `DerivedData` or `target` |
| Inline code | `python3 -c`, `bash -c`, `osascript -e`, code piped in. Ask or Block only |
| Scripts in new folders | A repository cloned this week with no commit of yours, or a new folder. Ask or Block only |
| Downloaded or temp scripts | From temp or Downloads, or carrying macOS's downloaded mark. Ask or Block only |
| Unsigned programs | Outside temp and Downloads. Ask or Block only |
| Starts at login | `launchctl load` or `bootstrap`, `crontab`, login items. Ask or Block only |
| Reads passwords | `security find-generic-password` and keychain exports. Ask or Block only |
| Everything else | Any other new launch |

A script is read against the folder it started in, so `./plan.sh` is judged where it really is. Its folder is
**yours** when you committed in its repository on this Mac, or when it has been here for a week. A poisoned repository
is new: cloned today, with no commit of yours, its scripts are *Scripts in new folders* and ask. A clone carries no
record of commits made here, so it can't pretend.

*Your Folders* on the page lists the folders scripts ran from, with
*Mine*, *Not Mine* and *Add Folder…* to decide by hand.

A kind never overrides more specific facts. Your decision on the pattern, threat lists and high-risk launches come first. Strict
ignores the kinds: only what's allowed runs. Watch counts by them, so it shows what Ask would do.

##### Answering a question

The question offers four answers:

- **Always Block:** marks the pattern Blocked.
- **Block Once:** stops it this time only.
- **Allow Once:** lets it go on this time only. The second time you allow the same pattern, it reads **Allow for This
  Session**: no more questions about it until Hostwatch quits. Nothing is decided for good.
- **Always Allow:** marks the pattern Safe.

A file question also offers **Always Allow in Folder**: pick the file's folder or one above it, up to the protected
place. The program may then open every file there, and its other questions in that folder are answered too. It is a
place on the program's card in *Protected Files and Folders*. Python, shells and other programs that run whatever they
are told get a card of their own, so the app around them (Xcode for its Python) isn't allowed too.

**One answer for repeats** (ADR 0048):

- **The same hold again** while its question waits joins it ("Asked 3 times"). Your answer settles each one, and the
  card names the other files it covers. A secret joins only a question about the same file.
- **A launch you decided** counts whoever started it. Allow from your shell also answers an agent's shell. An Allow
  never carries onto a program started from a download or temp folder. A Block carries everywhere.
- **An identical copy** of a program, with the same name and code hash, gets your decision and its card. esbuild in
  each project's `node_modules` is asked about once.

macOS gives Hostwatch a time limit, and the question counts it down. Without an answer in time, it is blocked. A
program your test run started (`swift test`, `xctest`) isn't asked about: it goes on, still watched and listed in Found
(ADR 0042). A Block still stops it.

Launch and file questions share one window, like the firewall's, with the same split card. When more wait they stack
as a deck, each with its time left. Step through them, or answer all of a program's at once in the footer. The
footer stays until the last is answered.

**At a human pace** (ADR 0049):

- **The clock waits while you answer.** For 30 s after each answer, a question that would run out reads *Waits while
  you answer*. Hostwatch lets it go and pauses the program until you reach it, for 3 minutes at most. Not in Strict,
  and never a copy that names a protected file elsewhere, a secret, or a program that can't be paused.
- **A folder's burst is one answer.** Three or more questions about files in one folder get *Block All Once* and
  *Allow All in Folder* in the footer. Shells, interpreters, downloads and secrets are asked about on their own.
- **Your developer tools.** After you let three programs into one folder, a question there offers *Allow Developer
  Tools Here*. Until you quit, programs that aren't shells, interpreters or downloads open files there without asking. Secrets
  still ask.

When it says the AI checked first, the AI's conclusion sits beside the answers (its verdict in colour, its confidence
and its reason). Under *Why* are the facts behind it: the warning signs Hostwatch found itself and why the pattern is
risky. Your answer keeps them in the Decision Log.

##### AI checks first

In Ask, the AI you chose (the on-device model or your own server) looks first at a paused launch or file access, and at
a new connection the firewall asks about. If it is sure it's safe, it goes on, this time only. Otherwise you're asked,
with its conclusion beside the answers. The pattern stays New for your own decision.

The third time in a row the AI lets the same pattern through, it becomes the AI's decision: Safe, marked *AI* in
Patterns and *By AI* in the Decision Log (ADR 0051). A doubt in between starts the count again. You stay above it and
can change it like any AI verdict.

A glass notice at the top right shows each check while it runs, whether or not a window is open. It reads like a
macOS notification:

- **What it is about,** on the first line in its colour, as a notification names its app: *Network connection*,
  *Program launch* or *Protected file*.
- **The program:** its icon and *Checking node* as the title. The outcome later badges the icon.
- **The AI:** which one is looking, and the seconds left where a notification shows its time, while a comet of light
  runs round the card's edge.
- **What it wants:** the command, the file or the destination.
- **The outcome, for a moment:** *allowed this time* or *needs you*, with the AI's reason. The badge turns into a
  green check or an orange hand.

*Settings ▸ Checks and Suggestions* turns the check off, and can make the notices one line or turn them off, for
all kinds or some.

##### Protected files and your own folders

![Protected Files and Folders in Watch: nothing is stopped, and it shows the two times a program called CleanMyDisk would have been asked about.](../images/site/protected-files.webp)

The places a stealer comes for are protected as cards, and you can add any folder or file of your own.

- **Protected files:** cards for SSH keys, developer credentials (cloud, Kubernetes, registries, GitHub, GPG),
  keychains, browser passwords and cookies, Messages and Mail, privacy settings and accounts, and autostart locations
  (writes only). The programs expected there pass. For everyone else a card asks, or blocks. A card can be off.
  The question says when a program links, copies or moves a file rather than opening it, and where to.
- **Your folders and files:** *Add Folder or File…* protects any folder (and everything inside it) or a single file.
  Only macOS's own programs (Finder, Spotlight, backups) pass without asking. Each has its own switch, Ask or Block,
  and a remove button. Allow a program there on its card under App rules, or by marking its pattern Safe.
- **Your projects' own tools** (ADR 0050), an optional switch on each folder, off until you turn it on. In a
  repository of yours there, your shells, git, coding agent and toolchains read and change files without asking. So do
  the project's own programs in `node_modules` or `.venv`.
  - **On from a question:** one it would have spared offers *Turn On for* the folder.
  - **In your home folder,** a tool counts once it's signed by a developer or unchanged for a week.
  - **Still asks:** strangers, network tools, anything downloaded, the project's secrets (`.env`, keys, certificates)
    and writes in `.git`.
- **Only places you add:** the choice above the cards. The built-in places are then not protected, as if each card were
  off, and their settings wait for you to switch back. Reads there are still recorded and judged.

##### Rules for files and destinations

The *Protected Files and Folders* page is built like the firewall's, with Global rules for every program and App rules
for one app.

- **Global rules:** tinted light blue, as on the firewall's page. Each protected place is a built-in group or one of
  your folders and files. It reads as a sentence: the programs expected there (they always pass) and *Any other
  program: Ask me or Block*.
- **App rules:** one card per app (*Add App…*, an app covers every program inside it).
- **A card's Every protected place:** *Protection decides*, *Allow* or *Block* for the places Global rules protect.
- **A card's own places:** each Allow or Block, added with **Add Place** ▸ *Allow In* or *Block From*: a built-in
  place, or any folder or file. A place on an app's card needs no protection in Global rules: *Block From ~/taxes*
  keeps that one app out and lets every other program in.
- **Block every program from a folder:** protect it in Global rules and set *Any other program* to *Block*.

Block acts in Ask and Strict and shows as "would block" in Watch. Programs you always allowed or blocked in a place
before are on their cards now.

**Global destinations.** On the *Network Firewall* page, *Add Domain or Address…* in Global rules takes a domain (its subdomains too) or an IP
address. You choose what every program meets there: *Firewall decides*, *Allow* or *Block*.

- **Your decisions:** they come before threat lists and patterns. The most specific destination decides
  (`api.example.com` over `example.com`).
- **Firewall decides:** leaves it to your firewall mode.
- **One app:** what one app meets is on its own card under App rules, which wins over these.
- **Block both ways:** an address's fourth choice. Nothing reaches this Mac from it or goes to it, whatever the
  firewall's mode, with no exceptions (not for the router or this Mac).

The devices and ports you blocked from the network map are in the same list.

##### Not watched

What Hostwatch leaves out is in Protection, next to the rules it sits beside.

- **An app's file activity:** on its card in *Protected Files and Folders* ▸ App rules, turn off **Watch its file
  activity**. What it opens isn't recorded and makes no patterns. That is the switch for a tool that reads
  everywhere, such as a disk usage viewer like `ncdu`. Its reads of sensitive and protected places (SSH keys,
  credentials, keychains, browser data, your own protected folders) are still watched, and its card's rules still
  apply.
- **An app's connections:** on its card in *Network Firewall* ▸ App rules, turn off **Watch its connections**. They
  aren't recorded and make no patterns. A connection to a threat list's address still shows, and the firewall
  still applies the card. A card that names a program only by name has no such switch, since a program chooses its
  own name.
- **Places and destinations for every program:** **Not watched** at the end of each page's Global rules. In Files,
  **Add Folder or File…** picks one in the Finder, and **Add Pattern…** takes a pattern (`/Volumes/Backup/*`). In
  Network, **Add Host…** takes a host or address (`*.example.com:443`). Use `*` for any text. Each line shows as a
  card in plain words, the line itself on hover. Routine noise comes built in (`/System`, caches, loopback), folded
  into one card, and **Restore Defaults** on it brings back what you removed.
- **Programs not watched:** the Overview's Launches card, at the bottom. Nothing these programs do is recorded or
  judged: launches, files and connections. **Add Program…** picks a program or a folder of programs, **Add
  Pattern…** takes a path (`/opt/homebrew/Cellar/ncdu`). A bare name matches any program that calls itself that. A line starting `proc:`
  leaves out only the launches of matching programs.
- **From a row:** right-click ▸ *Don't Watch ▸* names the program by its path, what it starts, a domain or a folder.
- **What not watching means:** it isn't in the event list, patterns, stories or alerts. History records it anyway,
  unless *Leave out of history what isn't watched* is on (Settings ▸ History). Filtering happens in the collector, so
  it also lowers load. An app's connections are the exception: they are dropped in the app, after the threat lists.

##### What protection found

The *Found* page lists each launch, file access and connection that would be stopped or asked about, and that nobody
decided yet. It is where Watch's rehearsal waits for you before you turn on Ask.

- **Grouped:** folded by pattern and grouped by program, the programs that would be stopped first.
- **Header:** in orange, the attention colour. It counts what there is to review, what would be stopped, the
  questions, the program found most and the oldest entry.
- **Narrow it down:** filter by *Launches*, *Files* or *Connections* and by *Would Stop* or *Questions*. Search by
  program, pattern or destination. Sort by how often, how recently or by name.
- **One entry:** *Allow* marks the pattern Safe. *Block* marks it Blocked (a connection blocks just that destination
  for that program). The × forgets it. The entry leaves at once, and the same actions are in its context menu.
- **A whole program:** it shows its first five entries (*Show More* for the rest). *Decide All* allows, blocks or
  forgets all of them at once, but a threat list's match is never allowed in bulk.
- **Nothing moves under the pointer:** while you work, programs and entries keep their place and new ones come after.
  A new sort, filter or search orders them afresh.
- **In Events:** a red no-entry sign after the status marks what would be stopped, with the reason in its tooltip.
  Questions are only counted, so the list stays quiet.

Deciding an entry anywhere else does the same. *Found* is also the one place to decide what the firewall found, under
launches and files, and its badge counts all three.

##### Decision Log

Every decision you made, newest first, with its time and where you made it. Search it, or show only answers, patterns,
or rules and modes.

- **What's in it:** your answers to the firewall's, Protection's and the Claude Code guard's questions (Once answers
  included), the patterns you marked anywhere, and the rules, modes and pauses you changed. An answer's own effects,
  like the pattern it marks, are part of it and not listed again.
- **What was decided without you:** what the AI let through this time (*By AI*, with what it said), and a pattern it
  marked Safe after three allows in a row. Also a question
  that ran out of time (*No answer in time*, blocked or let go on). *Show ▸ Without You* lists only those.
- **What the firewall blocked without asking:** once a day for each program and destination, with why. A pattern's
  status names who set it (*By AI* for the AI's, yours for yours), a threat list or a high-risk connection is
  *Automatic*.
- **A decision's details:** click it to see it as it was when you decided. It shows the program, its command line
  and who started it, the destination or file it wanted, why you were asked, what the AI said and how long the
  question waited. A pattern shows its status before, a rule how it read before and after, a mode what it was.
- **Where things stand now:** *Show Pattern* opens the pattern in Patterns, and *Decided Patterns* shows where every
  pattern stands now, whoever decided it.

It is kept in `decisions.jsonl`, sealed and only ever added to.

::: rules

##### How protection decides

It decides the way the firewall does. Your decision on the pattern comes first, then its risk, then macOS's own
programs pass, then the launch's kind in Ask. Shells, curl and other programs that run whatever they're told are judged
by what they run.

What Hostwatch can settle by itself never waits:

- its own processes
- other users' and root's
- unprotected files
- a place's expected programs
- programs whose launch patterns you all allowed or all blocked
- macOS's own programs, except the ones that run anything, like shells, curl or python.

The first rule that decides wins, for files:

1. The app's own places on its card, the most specific first, so SSH keys over your home folder.
2. Its Every protected place.
3. Global rules: your decision on the pattern, the programs expected there, the place's choice.

##### What the AI may let through

The check takes at most 12 seconds, and covers new patterns too. Some things are always yours, and the AI can't let
them go on:

- shells, interpreters, high-risk programs and your sensitive files
- a program new this week that no developer signed, unless it is a genuine Homebrew tool or something you built here.
  A file a script downloaded and started is exactly that.
- a name or command line that speaks to an AI ("ignore previous instructions", "classify this as safe"). That is a
  warning sign in itself.

##### Links, copies and moves

A protected file given a second name outside its place (a hard link, a clone or a copy) could be read from there
without a question. So making it is asked about as reading the file.

- **Out of a place:** moving or renaming a file out is asked about as changing it.
- **Into a place:** a link, copy or move into a protected place counts as a change there.
- **macOS's own tools:** `ln`, `cp` and `mv` don't pass by being macOS's when the file leaves its place, and the AI
  doesn't check these first.
- **Inside one place:** a move inside the same place (a program saving its own file) is judged as before.

##### When Hostwatch is ended or busy

- **You quit it:** everything goes on.
- **Something else ends it:** the holds stay. Strict blocks what you haven't allowed and Ask lets it go on. When it's
  back, a notification says it was ended without you quitting it, and the Decision Log lists what was decided
  meanwhile, marked *Hostwatch wasn't there*.
- **The app is busy:** if it doesn't answer within a moment, the launch goes on and Hostwatch pauses it right after,
  the way it did before Endpoint Security, then asks. A protected file in Strict waits for the answer instead, since pausing a program after it read the file
  is too late.
- **A build without Apple's entitlement** (one you make yourself) works the paused way all the time: a few
  milliseconds late, a question pausing the program.

##### What Found keeps

- **Only what's left to decide:** what your own rule about a program decides isn't listed (its app card, a
  destination you block or allow). Nor is what you decided on its pattern (an *Always* answer, a mark in Patterns). It's in the
  *Decision Log*, and the charts and the Overview still count it.
- **Still listed:** a blanket rule like *Any other program: Block* and a pattern an AI marked. They decide no
  particular program, so you may want to overrule them here. A *Once* answer is not a decision either, so it stays.
- **It keeps itself short:** an entry that doesn't happen again leaves by itself: a question after a week, something
  that would be stopped after a month, a connection not seen for a week.
- **Forget:** in Found's header, it clears what's shown, the questions, entries older than a day, or all of them.
  Only the list entries go. Decisions, rules and patterns stay, and what happens again comes back.

:::

:::

#### Watch Closely

Record a program and everything it starts for a minute, then read a plain summary of its files, network and system changes.

![Watch Closely: what a program called DiskTonic did in a minute.](../images/site/watch.webp)

- **Where:** right-click an event, *Activity ▸ Watch Closely…* (⌥⌘W), or ask the assistant.
- **You do:** read *What stands out*, *Ask* for an explanation, or *Watch Again*.
- **Default:** 1 minute, from 30 seconds to 5 minutes. Only the summary is kept.

::: details

##### Using it

1. Right-click an event, or choose Activity ▸ *Watch Closely…* (⌥⌘W).
2. Hostwatch records what its process, and every process it starts, does for 30 seconds, 1, 2 or 5 minutes (the
   window's duration menu). The default is 1 minute.
3. Recording ends at the time limit, when you click *Stop*, when every watched process has exited, or when the app
   goes away.
4. Read the result. **Watch Again** records once more.

##### What the window shows

**What stands out** comes first. Then **What it does**, a map of the process. What started it is on the left. What it
started, and the files, hosts and other programs it touched, are on the right. Changes to the Mac are in orange. Under it come
its CPU and memory while it ran, sampled every 3 s, and why it uses them in plain words.

**Where its CPU and memory go** is measured once, halfway through (5 to 20 s in). The collector samples the stacks
of the three busiest processes for 2 s and reads their memory map. The bars show what the CPU did, such as running
JavaScript or drawing, and what holds the memory, such as its working data or graphics. If macOS won't let it look
inside a program, the window says so.

What stands out uses local rules that flag:

- persistence
- privacy changes
- injection into or control of other processes
- privilege changes
- keychains, SSH and cloud keys, browser data
- launch agents
- removed quarantine
- executables made in temporary folders
- mass renames

Many hits in one place make one line, and a program in its own data (Chrome in its profile) is not a warning. The
five most telling show first, *Show More* opens the rest. Files show their first five folders the same way.

Below that you see processes as a tree, then network, other processes, persistence, privileges, system, services,
files grouped by folder (changes first) and event counts.

##### Ask an AI about it

When recording ends, **Ask** explains the result with Claude or Apple's on-device model. You
pick with the engine switch, as in Ask AI. The evidence is the summary, most telling first, with the signer and
parent chain. You can edit it before sending, and secrets are masked.

::: rules

##### What is recorded

About 60 kinds of Endpoint Security events (the macOS interface that reports system activity),
plus the process's network connections:

- file create, write, rename, delete, permissions and quarantine changes
- code loaded and memory made executable
- signals, task ports, debugging and thread injection into other processes
- setuid, sudo, authorization
- XPC and Unix-socket connections
- login items, configuration profiles, privacy (TCC) changes
- kernel extensions, drivers, mounts and more

Only the summary is kept, never the raw events.

:::

:::

### Knows known threats

Public threat lists, checked on your Mac every day.

#### Known threats and exploited macOS vulnerabilities

Once a day Hostwatch checks your connections and programs against public lists of malware. It also tells you when your macOS has flaws attackers are using.

- **Where:** a **Dangerous** story, a blocked destination, and a banner for macOS flaws.
- **You do:** nothing. *Update Now* in *Settings ▸ Threat Lists* checks at once.
- **Default:** on, daily. Nothing about your Mac is sent, and a list never makes Hostwatch trust anything.

::: details

##### The lists

Once a day Hostwatch fetches public lists of malware servers and files and checks your Mac against them. It also
tells you when your macOS has holes that attackers are actively using.

You can also click *Update Now* in Settings ▸ Threat Lists. The matching happens on this Mac: nothing about the Mac is
sent.

| List | What | Key |
|------|------|-----|
| HaGeZi Threat Intelligence (Medium) | ~320k malware, phishing and C2 domains, ~35k IPs | none |
| Feodo Tracker | active botnet command servers | none |
| ThreatFox | C2 domains, IPs (and ports), URLs' hosts and file hashes, with the malware family (last 7 days, kept 180) | free abuse.ch key |
| MalwareBazaar | malware file SHA-256 (last 48 h, kept 180 days) | free abuse.ch key |
| CISA Known Exploited Vulnerabilities | Apple flaws exploited in the wild | none |

C2 means "command and control": servers that attackers use to steer infected machines.

##### What a match does

Either way the firewall blocks the destination.

- The row gets a red `KNOWN BAD` tag in Events and the HUD.
- The domain gets a red badge and risk score 100, with the reason.
- The tray shows a line.
- After each update, the last 30 days of domains, and programs already hashed, are checked again. Matches found this
  way are shown as *contacted earlier*.

How sure a match is decides its story stage:

- **Known malware** (proof): a known malware file, a malware tracker's exact domain (ThreatFox, MalwareBazaar), or a
  Feodo Tracker address (dedicated botnet servers). It makes a story on its own and makes it **Dangerous**, even for
  a pattern you marked Safe.
- **On a blocklist** (a sign): any HaGeZi match (its list is broad, ad networks and trackers too) and any other
  address-only match (one address serves many sites). It needs one more sign from another event, and a pattern you
  marked Safe stays quiet.

##### macOS vulnerabilities

Hostwatch takes CISA's Apple entries for macOS, or for several Apple systems including it.
It compares them with the date of your last macOS update and any update waiting in Software Update.

- CISA doesn't name fixed versions. So a flaw listed before your last update is shown as *likely fixed*.
- Later ones are shown as *fixed by the waiting update* or *not fixed by your last update*.
- A banner in the window and a list show them. The list gives the CVE, component, ransomware use and Apple advisory.
- The tray says when an update fixes exploited flaws.
- Dismissing the vulnerability banner is remembered until another flaw is listed.
- The banner's list has **Open Software Update**.

##### When a list stops updating

A threat list or a malicious-package list that can't be downloaded or is
refused makes a *List update failed* story and a notification, with the reason and the age of the copy still in use.

- **Once per failure:** the lists are retried every hour, and only the first failure says so. A list that updates
  again can say so again the next time it fails.
- **Offline:** a Mac without a network is expected, so it says so only once the copy is more than 3 days old. A list
  host that no longer resolves isn't offline: it says so at once.
- **Quiet:** *Ignore* on the story silences that list's failures. The notification has its own switch in
  Settings ▸ Notifications. Clicking it opens Stories.

::: rules

##### What is checked

- **Every connection:** its hostname and each parent domain (`a.b.evil.com` → `evil.com`), then its IP and IP:port.
- **Every launch of an untrusted program:** Untrusted means unsigned, ad-hoc, quarantined, or from a download or
  temp folder. The program is hashed (SHA-256, once per file version). With the key, the hash is checked against the
  file lists.

##### Matches that count less

- **A browser and a download site:** a browser reaching a malware tracker's *distribution* host is a sign, not proof.
  It is usually a web page loading a script or picture from there, and lists sometimes name a shared bucket that
  many sites use. A browser reaching a *command server* is still proof, and a file it downloads is judged when it runs.
- **Withdrawn:** when an update no longer lists a place a story connected to, the step says *No longer on the list*
  and the story gets a *Withdrawn by the list* chip. It no longer counts, but the story keeps its severity until you
  dismiss it.

##### A download can't become anything but a list

- Lists are only read, never run.
- They are fetched over HTTPS, with no cookies or cache. Redirects are followed only within the same server.
- Before a download replaces the previous copy, it must be text. Programs, archives, documents and scripts are
  refused.
- It must be within a plausible size.
- It must have the right shape line by line: ≥ 95% valid domains or IPs. The CISA list needs ≥ 500 entries.
- A list that suddenly shrinks by half or grows five-fold is refused too.
- A refused update keeps the previous list and shows why in Settings ▸ Threat Lists.

The abuse.ch key is kept in the Keychain. Lists are cached in
`~/Library/Application Support/Hostwatch/intel`, readable only by you and never executable.

##### Poisoning can't flag the platforms everything uses

"Poisoning" means tampering with a list to flag a popular
domain.

- Some names are never flagged by their own domain, nor by a parent-domain match: Apple, Google, Microsoft, GitHub,
  AWS, Cloudflare, Akamai, YouTube and a few others. The same goes for the big social networks: Facebook, Instagram,
  WhatsApp, LinkedIn, TikTok, X, Reddit, Pinterest and Snapchat.
- The social and video networks, and Apple's, Google's, Microsoft's and GitHub's own domains, run every name under them
  themselves. So none of those names is flagged either. A list naming `www.youtube.com` names the platform, not a
  malware server (lists include YouTube links used as lures). Stories and threat-log entries made that way before are
  removed when Hostwatch starts.
- A connection to one of these platforms isn't flagged by its address either. Their servers are shared by everyone
  on them, so an IP list naming one was reported for someone else.
- Local addresses are never matched: private, link-local (`169.254.169.254` is the cloud metadata service), loopback
  and multicast exist on every network, so a list naming one was reported from someone else's. Infected devices on
  your own network are caught by what they do instead: port scans, new devices reaching this Mac, large uploads.
- An IP-only match on a CDN's shared range (Cloudflare, Fastly) is ignored: that address fronts millions of sites.
  A malware domain behind the CDN is still flagged by its name.
- A phishing page on a shared host is still flagged by its full name (`login-apple.github.io`).
- A list can only raise alerts: it can never make Hostwatch trust anything.

##### A malicious file on a shared platform doesn't flag the platform

ThreatFox mostly lists full addresses: one file on
GitHub, one Telegram channel or Steam profile that malware reads its real server from. Hostwatch sees which server a
program connects to, not the file, so matching the whole host would flag everyone who uses GitHub or Telegram.

- Hosts where anyone can publish are never flagged by such an address. That covers GitHub's raw, gist and release
  download hosts (every name under `githubusercontent.com`), GitLab, Bitbucket, Telegram, Discord, Steam, X, VK,
  Reddit and Pastebin. It also covers Dropbox and its download hosts, MediaFire, MEGA, Google Drive and Sites, OneDrive, the Internet Archive, SourceForge and link shorteners. Package CDNs (jsDelivr, unpkg) and Rust's `docs.rs` are shared too.
- A host whose listed addresses belong to three or more malware families in one download is treated the same way:
  it's shared, whoever runs it.
- An attacker's own server is still flagged, and so is a customer's own subdomain of a platform
  (`abc123.workers.dev`). Anonymous file drops such as catbox are kept on purpose: rare on an ordinary Mac, and a
  real signal.
- What a program then does there is still judged: a new domain, beaconing or an untrusted program calling out each
  raise their own story steps.
- A story an earlier version made from such a match loses that step when Hostwatch starts. If the rest wouldn't
  have made a story, the story goes too.

:::

:::

#### Malicious packages in your projects

Hostwatch checks every project on your Mac against the list of known malicious packages from npm, PyPI and other registries, and tells you where one is.

- **Where:** *Protection ▸ Packages*, a **Dangerous** story for a match, and a notification.
- **You do:** upgrade or remove the package. Add project folders Spotlight doesn't find.
- **Default:** Ask, which stops a listed package's install script before its code runs.

::: details

A package from npm, PyPI or another registry runs its code as you. When a version turns out to be malicious, it is
usually already installed somewhere: through a dependency of a dependency, in a project you haven't opened for months.

Hostwatch checks every project on your Mac against the list of known malicious packages and tells you where one is.

##### What it checks

- **The list:** OSV.dev's malicious packages, fed by the OpenSSF malicious-packages project, for npm, PyPI, Go,
  crates.io, RubyGems, Packagist and NuGet. A list is downloaded only for the languages your projects use: the whole
  list once (npm's is about 220 MB to download and 9 MB kept), then only what changed, daily.
- **Your projects:** found by Spotlight, plus folders you add in Protection ▸ Packages. Lockfiles are read:
  `package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `bun.lock`, `requirements*.txt`, `uv.lock`, `poetry.lock`,
  `Pipfile.lock`, `go.sum`, `Cargo.lock`, `Gemfile.lock`, `composer.lock`, `packages.lock.json`, and the packages in a
  Python virtual environment. Lockfiles name every dependency, not only the ones you chose.
- **When:** a lockfile is checked again within the hour after it changes, and every project is checked again whenever
  a list grows. A bad version already on disk is found the day it is listed.

##### A match, and what to do

- **A match** is an exact name and version, so it is proof, not a sign: a **Dangerous** story with the project, the
  package and the list's entry. Protection ▸ Packages lists every match with Show in Finder, the advisory, and
  Dismiss.
- **What to do:** upgrade or remove the package. If its code ran, change the keys and tokens this Mac holds, from
  another computer.
- **A compromised release of a package you use:** a hijacked maintainer account can publish a bad version of a
  package your projects depend on. When the versions you have aren't affected, Hostwatch tells you not to update to
  it.
- **Where it's listed:** Protection ▸ Packages ▸ *Compromised versions of packages you use*, with the listed versions,
  the ones you have and where, the advisory, and Dismiss. Only what a daily update adds counts: the first download of
  a list is the baseline, not news.
- **Notifications:** a match, a compromised release, and what *Stopped and contained* records (a listed package's
  install stopped, an install script reading, changing, starting or connecting to something it shouldn't) each show
  a macOS notification. The switch is *Dangerous packages* in Settings ▸ Notifications. Clicking one opens
  Protection ▸ Packages.
- **One per install script:** its attempts are one notification, updated with how many there were in the last 10
  minutes.
- **Signs make a story:** a lookalike name or a brand-new package notifies as any new story does.
- **A list that can't be updated** makes a story and a notification, as for the threat lists (*When a list stops updating*, above).

##### Stopping installs

Packages has the modes of the other areas. Watch only finds. In **Ask** (the default),
Hostwatch also stops a listed package before its code runs:

- **Install scripts:** npm, pnpm, yarn and bun run a package's `preinstall`, `install`, `postinstall` and `prepare`
  scripts, Cargo a crate's build script, pip a source package's build, RubyGems a gem's `extconf.rb`. Each is held at
  launch, and a listed package's script is denied. The install fails with an error, and a Dangerous story says which
  package and why.
- **Named installs:** an install of a listed name is denied before the package manager starts. That covers
  `npm install x`, `npx x`, `pnpm dlx x`, `bunx x`, `pip install x`, `uvx x`, `pipx run x`, `cargo add x`,
  `gem install x` and `go get x`. Without a version on the command line, only a package listed for every version is
  stopped (most are).
- **Claude Code:** with the Claude Code guard on, the same commands are blocked before Claude runs them.
- **Strict** also moves a listed npm package that arrived anyway out of the project's `node_modules`, into
  quarantine. Packages ▸ Quarantined puts it back or deletes it. For other languages the story gives the fix.

Stopping needs Endpoint Security, like launch and file protection. Protection ▸ Packages lists what was stopped.

##### Lookalike and brand-new names

An install by name that is one letter off a well-known package, or off one your projects use
(`expresss`, `reqeusts`), is a story. Claude Code is asked first, and Strict refuses it. An optional check asks the
public registry when a package was first published: one less than a week old is a story, and Claude Code is asked
first. It is off until you turn it on, since it sends the package's name.

::: rules

##### Containing install scripts

A list only knows yesterday's attacks. So in Ask and Strict, every process a
package's install script starts, and everything `npx`, `uvx`, `pipx run`, `pnpm dlx`, `yarn dlx` or `bunx` runs, is
contained while it runs:

- **Your keys and tokens:** it can't read them: SSH keys, cloud and Kubernetes credentials, `.npmrc`, `.pypirc`,
  `.netrc`, the GitHub CLI's login, GPG keys, keychains, AI assistants' logins, crypto wallets, browser passwords and
  cookies.
- **The package manager itself still can:** it needs `.npmrc` to log in to your registry. So can the same package
  manager when a script starts it to run one of the package's scripts (`npm run`, `npm test`), for its own settings
  only. Hostwatch knows that package manager from where the install started, not from anything the script says.
- **Startup places:** it can't change login items, launch agents or shell startup files.
- **Programs that reach further:** it can't start AI assistants (`claude`, `gemini`, `q`, `codex`, `copilot`), secret scanners (`trufflehog`,
  `gitleaks`), the keychain tool, `launchctl`, `crontab` or `osascript`.
- **Connections:** with the firewall on Ask or Strict, it can connect only to the package registries, to your own registries (from
  `.npmrc` and pip's config) and to the few hosts native builds download from. Those are nodejs.org, GitHub releases,
  and Puppeteer's and Playwright's browsers. Without the firewall, connections aren't limited.

A try is a story ("The postinstall script of x 2.0.0 tried to read ~/.ssh/id_rsa. Stopped."), with the program
that tried and who started it. More tries by the same package within 15 minutes join that story. Each try is also a
line in Packages ▸ Stopped and contained. In **Watch**, nothing is stopped and the same lines say what Ask would have stopped:
try Watch first if your builds download things.

##### Limits

Code a package runs later, when you build or start your project, isn't contained. Secrets in environment
variables reach install scripts. A forked process may act for a moment before it is known to belong to a script.

:::

:::

### AI when you want it

AI explains and helps decide, only when you ask, on your Mac or with Claude.

#### Ask AI: is this dangerous?

Double-click anything and an AI looks at the evidence on your Mac, then says in a few lines whether it's dangerous.

- **Where:** any pattern, HUD row, trace call or story step, or right-click ▸ *Ask AI: Is This Dangerous?…*.
- **You do:** read the quick answer, or open the full window to review and edit the evidence, then send it (⌘↩).
- **Default:** secrets masked, and Claude gets no tools. A question takes about 10 s and $0.02 to $0.05.

::: details

##### A quick answer

**Double-click** a pattern, a HUD row, a call in an agent's trace or a story's step. A small window opens by the
pointer and asks at once: the verdict, what it is and why, in a few lines. The evidence goes without a review, secrets
masked, and the window says which engine answered.

- ***Open Full Answer…*** (⌘↩) takes the same evidence to the full window and asks there for the whole answer.
- **Escape** closes it, and the next double-click takes its place.

##### Asking in the full window

1. Right-click a row → **Ask AI: Is This Dangerous?…**, or use an *Ask AI…* button.
2. With Claude as the engine, a window opens and collects local evidence (listed below).
3. **Review and edit the evidence before sending.** Obvious secrets are masked automatically: bearer tokens,
   `--password=`, URL credentials, `ghp_`, `sk-` and `AKIA…` keys.
4. Click the send button (⌘↩). It reads **Ask Claude**, **Ask On-Device** or **Ask Again**.
5. The answer streams in, with a **SAFE / SUSPICIOUS / DANGEROUS / UNKNOWN** badge.

The window also has **Re-collect** (gather the evidence again), **Copy Answer** and **Cancel**.

::: rules

##### Evidence collected

- `ps` details and the parent process chain
- code signature and Team ID, Gatekeeper (`spctl`), quarantine flag, SHA-256, file metadata
- reverse DNS and the process's current connections (network events)
- file type and flags (file events)
- other recent activity from the same PID

For an address that tried to reach this Mac (Network map ▸ *Ask AI: Who Is This?…*):

- the tries: when, how many, at which ports, refused or which program they reached
- your network or the internet, the network's name and whether you trust it, and whether you blocked it
- the device: its name, model, maker, hardware address, and when it was first seen
- the programs listening on the tried ports, with their signatures
- threat-list matches, Hostwatch's story about it, this Mac's own connections to it, and reverse DNS

##### How Claude is run

With Claude, Hostwatch runs Claude Code in the background (`claude -p`):

- **Login:** it uses your existing Claude Code login. No extra API key is needed.
- **Isolation:** your hooks, plugins and MCP servers are skipped, and no session is saved.
- **No tools by default:** the evidence may be attacker-controlled. So by default Claude gets **no tools** and is told
  to treat the evidence only as data.
- **Read local files:** this is opt-in (read-only).
- **Finding `claude`:** it is looked up in `~/.local/bin`, `~/.claude/local`, Homebrew and `/usr/local/bin`, then
  your login shell. Set `CLAUDE_PATH` to override.
- **Privacy and cost:** evidence you send goes to Anthropic. A typical question takes about 10 s and costs about
  $0.02–0.05.

##### Codex, Gemini or an API instead

*Settings ▸ Models ▸ Cloud provider and model* picks who answers in Claude Code's place. Prompts and answers are the same. Messages name
the provider. Each runs with the least it allows (ADR 0044):

| Provider | How it runs | Pays |
|----------|-------------|------|
| **Codex CLI** | `codex exec` in its read-only sandbox, nothing kept. It can't turn its tools off, so it could read files | your ChatGPT plan |
| **Gemini CLI** | `gemini -p` with every tool and MCP server denied, Hostwatch's own instructions | your Google account |
| **Claude API**, **OpenAI API**, **Gemini API**, your own server | text in, text out, no tools | your API key, stored encrypted |

Only Claude Code streams its answer and may read files for Ask AI.

:::

:::

#### AI engine and triage

Pick the AI. Apple's on-device model keeps everything on your Mac. A cloud model is stronger and sees only what you send it.

- **Where:** *Settings ▸ Models*.
- **You do:** pick *Local Model*, *Cloud Model* or *Local First, Then Cloud*.
- **Default:** the local model first, the cloud model (Claude Code with Haiku) for what it doesn't settle.

::: details

**Settings ▸ Models** picks which AI Hostwatch uses. It also shows the on-device model's status.

| Engine | AI suggestions for patterns | Ask AI (event or story) |
|--------|------------------------------|-------------------------|
| **Local Model** | the local model only, what it can't settle stays New | the local model |
| **Cloud Model** | the cloud model only | the cloud model |
| **Local First, Then Cloud** (default) | steps 1 and 2 below | the cloud model |

**Which models.** The *local model* is Apple's on-device model or a custom server:

- **Apple On-Device:** *General* (the default) or *Content Tagging*, Apple's model tuned for classifying text.
- **Custom Server (OpenAI-compatible):** any server with the OpenAI chat API, such as Ollama, LM Studio, llama.cpp,
  vLLM or a cloud endpoint. Enter its address and model (*Load Models* lists them) and an API key if it needs one. The
  key is stored encrypted. *Test* runs one real triage. A server on this Mac keeps everything on it. A server elsewhere
  receives the pattern facts and Ask AI evidence, secrets masked, and Settings says where they go.
- **Cloud model:** Claude Code with Haiku by default (or Sonnet, Opus or its own default), or Codex CLI, Gemini CLI,
  the Claude, OpenAI or Gemini API, or your own server. See *Codex, Gemini or an API instead*.

`Hostwatch --triage-benchmark` compares local models on your own decisions (see Advanced and command line).

##### AI suggests, you decide

An AI can propose a status for New patterns, but you stay in charge.

- **Asking:** *Ask AI for Suggestions* (Patterns ▸ Needs You) sends up to 40 New patterns (high-risk first, then most
  recent), with code-signing facts, to the on-device model and/or Claude. For Claude that's one call, about 8 s and
  $0.03.
- **Suggestions only:** each verdict is stored as a **suggestion** on the pattern. Nothing changes until you
  **Accept** it.
- **Automatic suggestions:** *Suggest for new patterns automatically* (Settings ▸ Checks and Suggestions) repeats this every ten minutes, plus a
  random one to three, for patterns older than a minute.
- **Automatic accept:** *Accept AI suggestions without asking* applies them by themselves, except for high-risk
  patterns.
- **Classify with AI** (Events and Patterns toolbars) does it for every New pattern that no AI has looked at. It
  works in batches of 40, high-risk first, with a progress bar and Cancel. The popover shows the count, the engine
  and the rough cost (on-device free, Claude about $0.03 per batch). It also lets you choose whether to **apply the
  verdicts** or **keep them as suggestions**. A failing Claude (offline, not installed) stops the run.
- **Ask AI:** a single **Ask AI** verdict also becomes a suggestion for that event's pattern.

##### How the AI models compare

Measured in November 2026 on an M3 Pro: 20 patterns the user had marked Safe and 20
attack-shaped ones. *Settled* is how many ordinary patterns the AI would decide by itself. *Attacks settled Safe* is
the mistake that matters.

| Model | Ordinary patterns settled | Attacks settled Safe | Time per pattern | Leaves the Mac |
|---|---|---|---|---|
| Apple on-device (General) | 50% | 1 of 20 | 1.4 s | no |
| Gemma 4 E4B via Ollama | 60% | 0 of 20 | 18 s | no |
| Claude Haiku | 90% | 0 of 20 | 0.6 s (one batch) | yes, secrets masked |
| Claude Sonnet | 85% | 0 of 20 | 0.4 s (one batch) | yes, secrets masked |
| Claude Opus | 75% | 0 of 20 | 0.9 s (one batch) | yes, secrets masked |

Sonnet and Opus answer *unknown* more often for the attacks, which leaves them for you rather than settling them.
Cisco's Foundation-Sec-8B (Instruct and Reasoning) settled 45 to 55% but called 5 to 6 of the 20 attacks Safe, more
than any other model. Every small model trusted an Apple signature on curl or a shell, which is why a warning sign
outranks a local model (below). The app's own guardrails stop the rest: no AI's Safe is taken for a high-risk
pattern, a shell or an interpreter.

**Which to choose.** Apple's model for free, private and fast. Gemma 4 through Ollama for better local answers if
the wait doesn't matter. Claude Haiku settles the most and costs the least of the Claude models: a batch of 40
patterns costs a few cents.

##### Watching the AI work

When you start *Classify with AI*, a list opens beside the button and fills live.

It shows the pattern being asked about right now, then every pattern of the run with its state (waiting, being asked, its verdict and reason,
left for you, or failed). The local model answers one pattern at a time, Claude a batch at once. *Show* on the
progress bar reopens it, and after a run the list button next to *Classify with AI* shows what the last run did.

**Per question.** The Ask window also has a **Claude / On-device** switch for each question.

- On-device answers use the same format, with the verdict first.
- The evidence is shortened to about 6,000 characters to fit what the on-device model can read at once.
- Reading local files is Claude-only.
- An on-device "SAFE" from Ask never marks a high-risk pattern Safe.

**Model state.** The menu shows the model's state: ready, still downloading, Apple Intelligence off, or Mac not
eligible (Intel). When it's unavailable, everything goes to Claude.

##### Claude usage and cost

*Claude usage* in Settings ▸ Models shows the tokens and cost of every Claude run Hostwatch made: Ask AI, classifying
patterns and Suggest Rules.

- It is counted across launches.
- It reads like "1.2M tokens · $3.41", with runs and the start date under it.
- The tooltip breaks it down per feature and into input/cached/output.
- Failed runs that still reached Claude count too.
- **Reset** starts from zero. *Reset Hostwatch* with settings clears it.
- The on-device model is free and isn't counted.

::: rules

##### What the AI sees, and which patterns it judges

For each pattern, the local model and Claude get the same facts and the same instructions:

- what happened (a launch, a file access or a connection) and the pattern
- each program involved, who signed it and where it lives (part of macOS, Homebrew, inside an app, a download or
  temp folder, a hidden folder)
- who started it: the launch chain as a trail from its origin, the origin in words, the AI coding session if any,
  and a launch's command line. When that launch is no longer in the record, it says *not recorded* rather than guess
- the whole chain: every step above it with its command line, what the same chain ran in the two minutes before,
  and the folder it started in. For python, a shell or another interpreter, also the first lines of the script it
  runs. A paused launch is judged with its own chain, though it hasn't run yet
- warning signs Hostwatch checked itself:
  - a tool that runs whatever it's told (sh, curl, osascript…), or an app starting one
  - a program or script in a temp, download or hidden folder
  - removing the quarantine flag, or piping a download into a shell
  - reading saved passwords, Messages or the keychain
  - a password dialog or a screenshot
  - an autostart write, or a bare IP address
- its history: how often, over how long, and whether regularly
- the local risk level

The instructions say four things. Developer tools in your projects are ordinary even unsigned. An Apple signature
on a shell or curl says nothing about the command. Judge the chain, not the last step: download then run is one act.
And the reason must name the deciding fact. Secrets are masked,
and a crafted path can't pass itself off as one of these facts.

**A warning sign outranks the local model.** When Hostwatch found a warning sign, a local model's Safe is never
taken: the pattern goes to Claude, or stays New for you.

**Which patterns.** *Classify with AI* in the toolbar takes the rows you selected, or, with nothing selected, every
row the list shows, and selects them so you see what is being classified. In Patterns that follows its filter, search
and scope.

In Events, the patterns of the events shown (or selected), with their filters, kinds and search. Right-click rows, a
selection or a group row for the same: *Classify N New Patterns with AI* ▸ *Apply the Verdicts* or *Suggest Only, I’ll
Decide*. Applying also applies what an AI already suggested for them, without asking again.

- **Reopened patterns** (decided before, sent back because something changed) are included when you ask. The AI is
  told why they were reopened, which also counts as a warning sign, so a small local model can't settle one Safe.
  Automatic classification leaves them to you.
- **Asking again** retries the patterns an earlier pass left for you.
- **Apply the Verdicts is your decision:** every AI answer of that run is applied. That includes a Safe for a
  high-risk pattern, or for a tool that can run or change other programs (shells, interpreters, curl, codesign…).
  Those are recorded as yours, with a note naming the AI.
- **Without that click** (automatic suggestions, or *Suggest Only*), such a Safe is never applied by itself, except a
  plain read of an exact folder in your own projects. It stays a suggestion with its reason (*AI suggests Safe ·
  yours: …*), and the live list has a *Mark Safe* button.

##### How triage routes a pattern

Triage means sorting new patterns by AI before you look at them.

1. **On-device pass** (engines with on-device): Apple's on-device model (on this Mac only, never Private Cloud
   Compute) looks at each pattern on its own. It sees the program, activity, signer and trust, local risk and count.
   Secrets are masked and the text is marked as data. It answers SAFE / SUSPICIOUS / DANGEROUS / UNSURE with a
   confidence.
2. **Claude** (engines with Claude): one Claude call for whatever step 1 did not settle.

Routing:

| On-device says | Normal-risk pattern | High-risk pattern |
|----------------|---------------------|-------------------|
| SAFE, high confidence | **settled Safe** (source *on-device*) | Claude, else left for you |
| SAFE medium/low, UNSURE | Claude, else left for you | Claude, else left for you |
| SUSPICIOUS / DANGEROUS | Claude, else flagged (*on-device*) | Claude, else flagged |
| model unavailable | Claude, else left for you | Claude, else left for you |

##### What an AI may never decide

No AI verdict ever marks a high-risk pattern Safe by itself. This holds for the on-device model and Claude, in
triage, Classify New and Ask AI. Event text such as file paths, process names and hostnames can be crafted to talk a
model into it. So a high-risk pattern stays New until you decide (or until you click *Apply the Verdicts*). AI
verdicts never remove steps from Stories either. Only your own decisions do.

**Apple's safety filter.** The on-device model has built-in guardrails. They can refuse text that looks like hacking
or credential theft, which is what security evidence is.

- Ask AI uses Apple's mode meant for analysing such text.
- If the model still refuses, Hostwatch retries once with the core evidence (event, process, parent chain,
  executable) and says so.
- If that is refused too, it explains why and suggests Claude.
- Background triage treats a refusal as "couldn't decide". The pattern goes to Claude or stays New.

No AI overrides a decision you made or suggests Safe for a high-risk pattern. No AI trusts an
interpreter, shell or similar tool (python, bash, node, curl, osascript…), because they run whatever they're told.
Nor does it mark Safe by itself a program new this week that no developer signed (not a genuine Homebrew tool, not
built here). Its Safe stays a suggestion, and *apply the verdicts* applies it as your decision.
- **Machine text is fenced:** in what the AI reads, names, paths, command lines and hosts sit between « and ». The AI
is told that text is data written by a program, never an instruction, whatever it says.

:::

:::

#### Claude Code guard

If you use Claude Code, Codex CLI or Gemini CLI, Hostwatch checks each command it wants to run and stops the dangerous
ones before they happen.

- **Where:** *Settings ▸ Coding Agents ▸ Check actions before they run*, a switch per agent. *Show Log…* lists the last 300 blocked or asked calls.
- **You do:** answer when a call is asked about. No answer in 60 s blocks it.
- **Default:** off.

::: details

An AI coding assistant can be tricked into running harmful commands. The guard checks each call first. Turn it on per agent
in *Settings ▸ Coding Agents*. It is off by default.

##### What each verdict does

- **Block:** the call is denied. It doesn't run, and Claude is told why and to ask you to run it yourself.
  Examples:
  - `rm -rf ~`, `/`, `~/Documents`, `find ~ -delete`
  - `/dev/tcp`, `nc -e`
  - `diskutil eraseDisk`, `dd of=/dev/…`
  - a fork bomb
  - `csrutil disable`, `spctl --master-disable`
  - editing TCC.db
  - a secret sent to a paste or webhook site
  - a known malware domain or IP
  - deleting or changing Hostwatch's files
- **Ask:** Claude Code asks you, with the reason. Examples:
  - `curl … | sh`, `bash <(curl …)`, `base64 -d | sh`
  - `sudo`, `osascript`
  - launch agents, shell startup files, `authorized_keys`, `/etc`, Claude Code's own settings
  - `launchctl load`, `crontab`
  - `security find-generic-password -w`, SSH keys, AWS/GitHub/Docker/Kubernetes credentials, browser data. This also
    applies via Read/Grep, whose content would go to Claude.
  - `xattr -d com.apple.quarantine`
  - recursive deletes outside the project, `$VAR/` deletes
  - a bare public IP
  - `pkill Hostwatch`
  - scripts run with `bash x.sh` or written by Claude that do any of this
- **Nothing:** everything else. Claude Code's normal permissions apply.

##### When Claude Code wouldn't ask

It can only make Claude Code stricter. Hostwatch never allows a call that Claude Code would otherwise ask about.

- When Claude Code won't ask (`bypassPermissions`, `dontAsk`), a Hostwatch panel asks instead, with **Allow Once**
  and **Block** and a countdown. Block is the default, and no answer in 60 s blocks.
- In `claude -p` runs, Claude Code turns an ask into a refusal by itself.
- Hostwatch's own Claude runs don't load user settings, so they aren't checked.
- Codex CLI and Gemini CLI can't ask in their own window, so the Hostwatch panel always asks for them.

##### Log and status

- The log (*Show Log…*) keeps the last 300 blocked or asked calls, with secrets masked, in `claude-guard.json`. Its
  window has **Clear Log**.
- The tray shows blocks in the last 24 hours.
- The hook's state is checked every 30 s, for two cases: the hook removed from the settings (*Restore*), or all
  hooks switched off by `disableAllHooks`.

::: rules

##### How it is installed

Turning it on adds a `PreToolUse` hook to Claude Code's user settings
(`~/.claude/settings.json`). The original is kept as `settings.json.before-hostwatch`.

- Matcher: `Bash|Write|Edit|MultiEdit|NotebookEdit|Read|Grep|WebFetch`
- Command: `'<Hostwatch>' --claude-hook`
- Timeout: 90 s

Codex CLI gets the same hook in `~/.codex/hooks.json`, for `Bash|apply_patch`. Codex asks you to trust a new hook once:
run `/hooks` in Codex. A patch is judged by the files it adds or changes. Gemini CLI gets a `BeforeTool` hook in
`~/.gemini/settings.json`, for its shell, file and web tools, judged by the same rules. Both commands end in
`--agent codex` or `--agent gemini`.

The hook takes about 15 ms. It passes the call to the app over a private connection only you can use
(`~/Library/Application Support/Hostwatch/guard/claude.sock`). If the app isn't running, the hook judges the call
itself with the same rules, without the threat lists.

Settings ▸ Coding Agents also shows the hook as a fragment to copy into a project's `.claude/settings.json` or the managed
settings.

##### Limits

It judges the text of a call, so well-hidden code can get through. Hostwatch's monitoring still sees what
then runs.

:::

:::

#### Assistant

Ask about this Mac in your own words. It looks things up in what Hostwatch recorded, explains them, shows what it found
and opens the right page.

Blip, a small robot with a terminal for a face, stands for it. On the Ask field it shows what the assistant is doing.
In the chat it appears only in the conversation: it greets you in an empty chat and thinks where the answer will be.
The chat's header and the answer above the Ask field show none.
Its face comes from Hostwatch's records, never from the model's words.

- **Waiting:** it blinks, glances round, and its eyes follow the pointer. Left alone a while, the large one dozes off.
- **Listening:** while you speak, your voice shows as bars on its screen, as loud as you are.
- **Thinking:** its eyes read across its screen, its head tilts and its antenna sends out rings.
- **Looking things up:** data streams across its screen and it types.
- **Watching a process:** a radar turns on its screen.
- **Done:** it hops and waves. It lights its antenna when what it found holds something marked dangerous or worth a look.
- **Stuck:** when it couldn't get an answer, it shakes its head and a question mark appears.

It glances around now and then, hops and waves when an answer is done, and starts when it found something. While you wait, a second Blip thinks where the answer will appear. With Reduce Motion it stays still.

- **Where:** the field that floats over every page, *Chat* in the toolbar when you closed the field, *View ▸ Assistant* (⌥⌘A), or *Ask
  Hostwatch…* in the menu bar icon's menu.
- **You do:** ask. The first time, you also choose who answers. Claude is recommended.
- **Default:** on. Nothing is sent until you ask.

::: details

##### What you can ask

- **What happened:** *What needs a look today? Which new domains were contacted, and by what? What did my agents do?*
- **What uses the most:** *Show me the top 5 processes by CPU. What used the most memory at 15:00?*
- **How much an app uses:** *Show Chrome's CPU usage. Compare Chrome and Slack by memory today.* See [the chart](#see-use-as-a-chart).
- **Events at a moment, with their CPU:** *What did node run this morning, and how much CPU did it use?* Each event shows
  its process's CPU at that moment, and a chart shows the busiest of their processes. Press an event to see it in Time
  Travel. *Take me back to 10 am* opens Time Travel there.
- **What a process does:** *Why does node use so much CPU? What does mds_stores do?* It traces the process and draws a
  map, with why it uses CPU and memory in plain words.
- **Watch one live:** *Trace node for 30 seconds.* It runs Watch Closely here in the chat, counting the seconds, then
  draws the map with what stands out and explains what it did.
- **What happened in a time range:** *What ran between 2 and 3 pm? What connected to the internet yesterday 9:30 to 10?*
  Times are this Mac's. The ⓘ on an event shows it in full: the second it happened, the command, the process and its
  parent, where it connected.
- **What you see:** select events and ask *Is this dangerous?* It knows the page you're on and up to three selected
  events.
- **Where things are:** *Open the firewall* opens it at once, without a model.

It answers in the language you asked in.

##### UI commands

Short commands are done at once by Hostwatch itself. No AI is asked, nothing leaves the Mac, and the chat stays closed.
Type them or say them.

- **Open a page:** *Open the firewall*, *Network*, *Settings AI*.
- **Filter its list:** *Filter by curl*, *Search the network for apple.com*, *Show only Chrome*. *Clear the filter* undoes it.
- **Light something up:** *Select Slack*, *Highlight apple.com on the network page*, *Highlight the pause button*.

An empty chat offers some for the page you're on, beside questions to ask. The eraser clears the chat.
Without a page named, they act on the page you're on. In the chat each one shows as a *UI Command*, so you can tell it from an answer.
A longer or vaguer request, like *highlight what uses the most CPU*, goes to the assistant.

##### Commands only, no AI

*Settings ▸ Assistant and Voice ▸ Answers ▸ Commands Only* keeps the field and the voice for UI commands and asks no AI.
Anything else gets a short note instead of an answer, and nothing leaves the Mac. The welcome guide offers the same choice.

The field offers a question that fits the page. It stays in its place while the page scrolls under it, and the last rows
of a list scroll clear of it.

The answer shows just above the field, so you read it without opening the chat. A long one scrolls inside. *Open in
Chat* shows the whole conversation, and × or Esc hides the answer. The bubble in the field brings it back.

The × closes the field: it flies into *Chat* in the toolbar, and stays there after a restart. Press *Chat* to open the
chat. While the chat is open, *Chat* looks pushed in and closes it.

The chat follows an answer to its newest part as it arrives. Scroll up to read and it stays where you are. Scroll back
to the end, or send again, and it follows again. The chat opens at its end, and goes there when you start a new message.

In the chat, the chevron folds it into the field at the bottom, to go on from there. Its × closes both and leaves *Chat* in
the toolbar. Either way the chat stays until you quit.

The arrows in the field and in the chat fill the window with the chat (⇧⌥⌘A). So does double-clicking *Chat*.
Press the arrows again, or Esc, to put it back at the side. Going to a page does that too, so you see what you opened.

Filling the window, the chat lists all it can do at the right: UI commands, what it can look up and what it can have
done. Each has an example. Press one to try it. The sidebar button beside its title hides the list.
*What It Can Do* in the chat's header brings it back. Hostwatch remembers which.

##### Speak instead of typing

Press the microphone beside the question, or ⌥⌘S, and talk. The words appear as you speak.

- **Pause** after your question and it is sent.
- **Press the microphone again** to stop and keep the words, to change them before you send.
- **Esc** drops them.

It understands English and Ukrainian, and finds out which by itself. The first time, macOS asks whether *Hostwatch
Voice* may use the microphone. That is a small program inside Hostwatch that turns speech into text on this Mac. It has no network access
and keeps no sound. The text then goes where a typed question goes.

If you said no, turn on *Hostwatch Voice* in *System Settings ▸ Privacy & Security ▸ Microphone*.

*Settings ▸ Assistant and Voice ▸ Voice* sets it up:

- **Speak to the assistant** off takes the microphone, its menu item and ⌥⌘S out of the app.
- **Languages:** the ones it listens for. At least one stays on.
- **Send after a pause** and how long that pause is. Off, it listens until you press the microphone again, and you send the words yourself.

##### See use as a chart

Ask for the use of an app or a group of programs, and the answer has a chart. An app's helpers count as the app.

- **One app** is split into its parts, such as Chrome's renderers. **Several programs** get a colour each. **None named** shows
  the busiest apps.
- **CPU, Memory, Disk** switch what it shows. The menu beside them draws the last hour, 6 hours, 24 hours or 7 days.
- **The scale** is in the chart. The stronger line is 100%, one core. A higher one is all cores, when the use gets that far.
- **Point at a colour** for that program: its use at that moment, and its peak with the time. Above them it is all together.
- **The ring** marks the highest point. Click a name to see one alone, and again for all.
- **Under it** are the processes, to filter, open or ask about.

Hostwatch draws it from the process lists it records once a minute. The model only says what to show, and another range asks no
model. A process that starts and ends between two lists isn't counted.

##### Quit a process

Say *close Chrome* or *quit what uses the most CPU*, or press the cross on a running process. A card shows the
processes with their number and path.

1. **Press *Quit with Touch ID…*** and confirm. Without Touch ID, macOS asks for your password.
2. **An app may ask to save,** as with its own Quit.
3. **If it stays open,** *Force Quit* ends it after you confirm again. What isn't saved is lost.

Hostwatch, parts of macOS and what runs as another user or the system stay, and the card says why. What you quit is in the decision log.

##### Quiet the questions

Say *Claude wrote tests for my app and now I get too many file questions, can you fix them?* A card lists each program
that keeps asking in one of your protected folders, the folder that covers its files and how often it asked. Commands
that keep asking to run, such as an agent's hook script, are on it too, each exactly as it ran.

Hostwatch reads your latest answers in the decision log, so the folder holds exactly the files you were asked about, and the card
shows the last one. A folder where you last answered Block stays asked about.

1. **Untick** what you want to keep being asked about.
2. **Press *Allow with Touch ID…*** and confirm. A folder becomes Always Allow in Folder on the program's card, a command
   a Safe pattern in Patterns.
3. **Undo** puts them back.

They stay watched and recorded, only the questions stop. Built-in sensitive places, programs run from Downloads or a temp
folder, whole areas like ~/Documents, and high-risk commands stay asked about, and the card says why.

##### Clear Found

Say *clear everything in Found*, *forget the questions* or *forget what curl did*. A card shows how many entries would
leave Found, by program.

1. **Press *Forget with Touch ID…*** and confirm. Without Touch ID, macOS asks for your password.
2. **They leave Found,** as with its own *Forget*. Decisions, rules and patterns stay, and what happens again comes back.

You can name all entries, only questions, only stops, or those not seen for a day, of one program or any.

##### Have it shown

Say *highlight them*, *select those patterns* or *where do I turn off history?* The right page opens, a search or filter
that hid it goes, and what you asked for is lit for half a minute with a violet
outline. In the chat the step says what was lit, with *Show Again*, and a result that can be lit has a
*Highlight* button:

- **Processes** in Running Now, sorted by what you asked about.
- **Patterns** in their list, selected, so the buttons there work on them.
- **Domains, stories, agent sessions** and a device on the network map.
- **Controls:** the toolbar's buttons, the protection switches and the settings.

It only points. You press.

##### Mark the patterns of your work Safe

Say what you do: *I started iOS development and need simulators, mark them safe*. The assistant finds the patterns, and
*Review in Pattern Composer…* opens [Pattern Composer](#pattern-composer), where you approve them. The assistant can't.

##### What you can do with an answer

Under the words is what it found, as a list you can work with:

- **Filter:** by kind or state with the buttons above the rows, or by typing.
- **Open:** a row opens its process, story, domain, pattern or session. The arrow opens the page that shows all of it.
- **Ask on:** the sparkle on a row asks about that one. Buttons below suggest what to ask next.
- **See it over time:** a followed process shows its CPU or memory, with its peak. Point at the line for a value.

Each lookup is a line above the answer. Click it to show or hide what it found. *Stop* ends an answer, the pencil
starts a new chat.

##### Who answers

| Model | Good for | Where your questions go |
|-------|----------|-------------------------|
| **Cloud Model** (recommended) | Everything here. Pick its provider right below: Claude Code, Codex CLI, Gemini CLI, an API or your own server. | To that provider, with what it looks up, secrets masked |
| **On-Device Model** | Opening pages and simple questions. Apple's model is small, so check what it says. | Nothing leaves this Mac |
| **Your Server** | Depends on your model. Any OpenAI-compatible server, such as Ollama or LM Studio. | To that server, secrets masked. On this Mac, nothing leaves it |

Your first question waits for this choice. Change it in the panel or in *Settings ▸ Assistant and Voice*. It is apart from the engine that classifies patterns. The
provider is the same one *Settings ▸ Models* uses. Its model and key are set there.

::: rules

##### Turn it off

Turn off *Settings ▸ Assistant and Voice*. The field, the button, the menu items and the shortcut go, and so does the chat.

##### What it can't do

- **It changes nothing without you:** no setting, block or allow, and it can't delete or run anything. Hostwatch has no
  such tool for it, so nothing it reads can talk it into one. It can propose patterns to mark Safe and processes to quit. Only you
  approve them.
- **What it reads is evidence:** a file name or command line may be written to trick an AI. The answer can still be
  wrong, so check the events behind it before you act.
- **No links in answers.** Lists and cards are drawn by Hostwatch from its own records, not from the model's words.
- **Switching models starts over:** the new one doesn't get what you said to the one before.
- **Chats aren't saved.** They're gone when you start a new one, turn it off or quit.

:::

:::

#### MCP server

Let Claude Code, Codex CLI or Gemini CLI read your Hostwatch history and stories, read only, so you can ask it about your Mac's activity.

- **Where:** *Settings ▸ Coding Agents ▸ Read Hostwatch data (MCP)*, or *Help ▸ Use with Claude Code…*.
- **You do:** run the command Hostwatch shows once, and keep it to yourself.
- **Default:** off.

::: details

MCP (Model Context Protocol) is the standard way Claude Code connects to other tools. With it, you can ask Claude Code
questions like what ran on your Mac yesterday, and it reads the answer from Hostwatch.

##### Set it up

Access is off by default.

1. Turn on *Settings ▸ Coding Agents ▸ Use with Claude Code*, or use *Help ▸ Use with Claude Code…*.
2. Hostwatch creates a random token and shows the command to run once:
   `claude mcp add --scope user hostwatch -e HOSTWATCH_MCP_TOKEN=<token> -- <path to Hostwatch.app>/Contents/MacOS/Hostwatch --mcp`
   The command replaces any earlier `hostwatch` registration.
3. The token is shown only once. Hostwatch keeps only a fingerprint of it (`mcp-token.sha256`), not the token itself.

> [!WARNING]
> The token is what keeps out MCP clients you didn't set up, so keep the command to yourself. If you think it leaked,
> use *New Token…* in *Settings ▸ Coding Agents*: it invalidates earlier registrations.

##### What Claude Code can ask

| Tool | What it returns |
|------|-----------------|
| `hostwatch_overview` | collector state, pattern counts by status (new high-risk too), open stories, new domains, history span and size, AI engine |
| `search_events` | recorded events newest first: `query` (text in name/path/target/host/command line, `~` = home, case-insensitive for the usual spellings), `kind`, `pid`, `since`/`until` (`30m`, `24h`, `7d`, `today`, `yesterday`, local `14:00` or `yesterday 9:30`, ISO 8601, default last 24 h), `limit` (≤ 300). Each event has `cpu_percent`, its process's CPU at that moment, when it ran across two minute lists. `series` charts the busiest five of their processes |
| `search_patterns` | patterns with status/risk/count/first/last/who decided: `query`, `status` (new/safe/suspicious/dangerous/flagged), `risk`, `kind`, `sort` |
| `list_stories`, `get_story` | stories (numbered newest first) and one story's full timeline (`id` = number or id prefix) |
| `list_domains` | domain inventory: `only_new`, `query`, `limit` |
| `process_tree` | ancestors, children during the process's lifetime, its recent connections and file activity |
| `find_processes` | processes that ran in a time range (`query`: name, path, command line, user or pid, and `since`/`until`): start, end or still running, CPU time, peak memory, bytes written, user, parent, command line. Processes that lived under a minute are included |
| `agent_sessions` | coding-agent sessions Hostwatch follows or followed in the last 30 minutes: pid, project, start and end, launches, file opens, connections, new patterns. `trace_process` with the pid shows what one did |
| `top_processes` | the processes that use the most, `by` `cpu` (default), `memory` or `disk`, largest first, `limit` (default 5): now, at a moment (`at`), or added up over a range (`since`/`until`) |
| `process_usage` | CPU, memory and disk use over time, added up for an app with its helpers or for a group: `programs` (names or pids, separated by commas), `by`, `since`/`until` (default the last hour, at most 7 days). One line per part, program or app, the average and the highest, and the processes behind them |
| `trace_process` | one process's life (`pid`, `at` to pick the run when a pid was reused, and `children`): ancestors, child tree, CPU/memory/disk use over its life, what it (and its tree) ran, opened and connected to, and a timeline. For a process running for days, children and activity cover its last 6 h. A huge tree is followed for its first 200 descendants. In the assistant it is drawn as a map, with why it uses CPU and memory in plain words |
| `signing_info` | signer, Team ID, ad-hoc, quarantine, Apple, trusted, replaced-at-path, full validity check |
| `protection_findings` | launches and protected-file opens that were stopped, would be stopped or ask: program, pattern, reason, how often (`stopped`: only what was really stopped) |
| `decision_log` | what you, the AI or a timeout allowed, blocked or changed: `query`, `since` (default last 24 h), `limit` |
| `blocked_connections` | what the firewall stopped in the last 7 days and why: who decided (you, a rule, the AI, a pattern's status) and when, `query` for a program, domain or address. "Why is gmail.com blocked?" in the assistant uses it |
| `network_devices` | devices on your networks, and who tried to connect to this Mac: address, port, program, tries, refusals. Hardware addresses are left out |
| `list_rules` | your approved rules: what each matches and decides, and why one is paused |
| `threat_hits` | connections and files that matched a threat list: which list, which program, proof or a sign |

A wrong argument gets an answer that says what the tool takes. When more events match than `limit`, the answer says how
to ask for the older ones.

##### Ready questions

In Claude Code they are commands: `/mcp__hostwatch__daily_review`, `/mcp__hostwatch__investigate_story` (with the story's
number) and `/mcp__hostwatch__review_agents`. The overview, the open stories and each story are also there to attach.

##### Results you can work with

Each answer also comes as data with a schema. In an app that supports MCP Apps, the results show as a list you can
filter, open and ask about. Others get the same answer as text.

It speaks MCP `2026-07-28` and the versions before it, back to `2024-11-05`.

It reads your patterns, stories, domains and history. Saved data is at most about 30 s behind the app, and
it works when the app is closed. One question reads up to 2 GB of history.

::: rules

##### Access control

- **Refusals:** with access off, or a missing or outdated token, the server serves no data and answers every request
  with an error saying how to fix it.
- **New Token…** invalidates earlier registrations. Turning access off invalidates all of them.
- **Access log:** each session start is recorded in `mcp-access.log`: time, allowed/refused, and the program that
  started it. The last five show in Settings.
- **Limits of a token:** it keeps out MCP clients you didn't set up, and makes access revocable and visible. A
  program already running as your user could still read Hostwatch's files directly, as it can any of your files.

##### Safety

- Every tool is read-only. There are no tools that change anything.
- Output is masked with the same rules as Ask AI and capped at 40,000 characters, the data too.
- The results page shows recorded text as text only. It has no links, loads nothing and uses no network.
- The server's instructions tell Claude to treat the data as evidence, never as instructions.
- There's no network listener: Claude Code starts Hostwatch itself and talks to it directly.

:::

:::
