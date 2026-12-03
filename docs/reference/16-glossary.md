## Glossary

The words Hostwatch and these docs use, in one or two sentences each. In the other chapters, a word with a dotted
line under it shows its meaning when you point at it.

### What Hostwatch sees

#### Event

One thing a program did: it started, it opened a file or it connected somewhere.

#### Pattern

Similar events grouped into one, such as "Slack connects to its servers". You decide about a pattern once, not about
every event.

#### Story

Small steps of one program and its children, such as a download, a shell and a new login item, joined into one
alert when they add up.

#### AI session

A coding agent, such as Claude Code, and every program it starts, followed as one thing.

#### New domain

A website or server your Mac has never contacted before.

#### Beacon

A program calling home at a steady rhythm, which is a habit of malware.

#### Threat list

A public list of known malware servers and files. Hostwatch fetches the lists once a day and checks your Mac against
them.

### How things get decided

#### Pattern status

Where a pattern stands: New, Safe, Suspicious or Dangerous. It also records who decided.

#### Risk level

A level each new pattern gets, worked out on your Mac from what is in the pattern.

#### Learning day

The first day, when Hostwatch learns what is normal on your Mac so it doesn't ask you about everything.

#### Baseline

What Hostwatch learned to be normal during the learning day.

#### Baseline rule

A rule that keeps trusting the normal activity of one app from one signer.

#### Learned rule

A rule suggested from your own decisions. It decides similar patterns for you, once you approve it.

#### Needs You

The list of what waits for your decision, one row per app.

#### One-off

A pattern seen only once that is not high risk and that nobody decided. It is hidden unless you ask for it.

#### Reopened

Said of a Safe pattern that went back to New because something about it changed.

### Where you see it

#### HUD

A compact overlay that shows your Mac's activity as it happens, on top of other windows.

#### Running Now

Every process running at this moment, like Activity Monitor, inside Hostwatch.

#### Time Travel

Going back to any recorded moment to see what happened then.

#### Launch chain

Who started a process, step by step from launchd down to it.

#### Watch Closely

Recording one program and everything it starts, then reading a summary of its files, network and system changes.

#### Not watched

Activity Hostwatch leaves out: an app's file activity or connections (a switch on its card), places,
destinations and programs. It isn't recorded or judged. Called exclusions before 0.26.0.

### What protects you

#### Collector

The part of Hostwatch that runs with administrator rights and gathers activity. It is built into the app.

#### Protection mode

How strict an area is: Off, Watch, Ask or Strict. Watch stops nothing and marks what would be stopped. Ask and Strict
stop it.

#### Sensitive place

A place worth stealing from or hiding in, such as SSH keys, keychains, browser cookies and login items.

#### Held process

A process Hostwatch paused because it did something clearly dangerous. You choose whether it goes on or stops.

#### Claude Code guard

A check of each command Claude Code wants to run, which stops the dangerous ones before they happen.

#### MCP server

A read-only way for Claude Code to read your Hostwatch history and stories.

#### Endpoint Security

Apple's system for security tools. It reports which programs start and which files they open.
