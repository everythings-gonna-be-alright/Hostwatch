## Getting started

Install Hostwatch, give it access once, and it starts learning what is normal on your Mac. Nothing else to set up.

### What you need

- **macOS 26 or later.**
- **Full Disk Access.** A setup window asks for it and shows you where to turn it on.
- **Your administrator password, once.** It starts the part of Hostwatch that watches in the background.

### Install

1. **Download it.** Get `Hostwatch-<version>-macOS-universal.zip` from
   [Releases](https://github.com/everythings-gonna-be-alright/Hostwatch/releases/latest).
2. **Move it to Applications.** Unzip the file and move `Hostwatch.app` to `/Applications`.
3. **Open it.** It is signed with a Developer ID and notarized by Apple, so macOS opens it without a warning.
4. **Turn on Full Disk Access.** In the setup window click *Open Settings…*, turn access on, then click
   *Quit & Reopen*.
5. **Enter your administrator password.** Once. Hostwatch starts watching and the learning day begins.

> [!WARNING]
> Keep Hostwatch.app in `/Applications`, or another folder only you can write to. The collector runs from it as root,
> so anything able to change the app would get root rights the next time the collector starts.

**Other choices in the setup window:** *Start Without Access* watches the network only. *Later* and *Not Now* close
the guide. *Start Watching* continues once access is on.

### Check the download

Optional. Two commands show that the file and the app are the real ones.

1. Check the file you downloaded: `shasum -a 256 Hostwatch-*.zip`. The result must match the `.sha256` file next to
   the download.
2. Check the app after you moved it: `spctl -a -vv /Applications/Hostwatch.app`. It says *Notarized Developer ID*.

### The first day

1. **A short welcome guide.** It says what Hostwatch does, what each tab is for, how decisions work and what the
   learning day is. You choose who classifies, and how you talk to Hostwatch: the AI assistant (recommended, not
   needed), commands only on this Mac, or neither. *Help ▸ Welcome Guide* opens it again.
2. **Hostwatch learns by itself.** For a day it sorts what it sees, in waves at 5, 15 and 60 minutes, then every
   hour. The normal activity of apps signed by Apple, or by the developers of your installed apps, is marked Safe
   without asking you.
3. **Some things always wait for you.** Shells, interpreters, your sensitive files and anything high-risk are never
   learned. They wait in Needs You for your own decision.
4. **The day ends.** The menu bar icon shows how long is left. After that, only what is new comes to you.

*Settings ▸ Learning This Mac ▸ Learning day* makes it 3 or 7 days, and *End Now* finishes it.

More in [Baseline: the learning day](03-features.md#baseline-the-learning-day).

### Where to go next

- **[How do I…](15-how-do-i.md).** The most common tasks, in a few steps each.
- **[Everyday use](02-everyday-use.md).** The HUD, the window and its tabs, Running Now and Time Travel.
- **[Features](03-features.md).** What Hostwatch does for you: patterns, stories, network, protection, threats and AI.
- **[Settings](04-settings.md).** Every setting, pane by pane, with its default.
- **[Privacy, security and limits](06-privacy-security-and-limits.md).** What is stored and sent, and what
  Hostwatch can't see.
- **[Glossary](16-glossary.md).** The words Hostwatch uses, in a sentence or two each.

### If something goes wrong

- **Nothing appears, or you see "Collector off".** Start the collector from the menu bar icon, then look at
  *Help ▸ Collector Log*.
- **"Hostwatch can't see launches or file opens".** Full Disk Access is missing, so only connections are recorded.
  The menu bar icon shows a red dot and the setup window opens. Turn Hostwatch on in Full Disk Access, then click
  *Start Watching*. The collector also tries again by itself every minute.
- **Hostwatch asks for your password again after an update.** macOS refused to start the background service. The
  service now waits until the new version is fully copied and signed before it restarts, so this should be rare. If
  it happens, Hostwatch registers it again.

More in [Troubleshooting](06-privacy-security-and-limits.md#troubleshooting) and
[The collector as a background service](05-advanced-and-command-line.md#the-collector-as-a-background-service).

### Uninstall

1. Choose *Settings ▸ General ▸ Remove…* and enter your password. The collector stops and won't start at boot.
2. Delete `Hostwatch.app`.
