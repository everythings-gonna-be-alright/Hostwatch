## How to see what an npm package does on your Mac

When you run `npm install`, the package can run its own code on your Mac right away. That code runs as you. It can
open your files, read your keys and send them anywhere.

Most packages are fine. But in 2025 a few weren't:

- **nx** ran a script that asked AI assistants on the Mac to find passwords and tokens, then posted them online.
- **Shai-Hulud** stole npm and GitHub tokens and used them to spread to more packages.
- **chalk** and **debug**, used by almost every JavaScript project, shipped malware for a few hours after their
  maintainer was phished.

Here is how to check a package yourself, and how Hostwatch can do it for you.

### Check it yourself, before you install

1. **See what it runs on install:** `npm view <package> scripts`. Look for `preinstall`, `install` and
   `postinstall`.
2. **Install without running anything:** `npm install --ignore-scripts`
3. **Read the code first:** `npm pack <package>` downloads the package so you can open it.

> [!NOTE]
> This only shows what the package says it does. Code can hide, and one install brings in hundreds of other
> packages you'd have to check too.

### Let Hostwatch check for you

Hostwatch does this on every install, without you asking. You'll find it in *Protection ▸ Packages*.

**It stops packages known to be malicious.**
Hostwatch keeps a list of known malicious packages on your Mac. If you, or an AI agent, try to install one, the
install stops before any of its code runs. A story tells you which package it was and why.

**It keeps install scripts away from your secrets.**
Even a package nobody has flagged yet can't get far. While its install script runs, it can't:

- read your SSH keys, cloud logins, npm token or browser passwords
- add something that starts at login, or change your shell's startup files
- start an AI assistant to go looking for secrets
- send data anywhere but the package registry (when the Hostwatch firewall is on)

**It checks what you already have.**
Every project on your Mac is checked against the list. When a package turns out to be malicious next week, you hear
about it that day, with the project it's in.

**It notices names that look wrong.**
`expresss` instead of `express` is a classic trick. Hostwatch tells you, and asks before Claude Code installs one.

#### Pick how strict it is

| Mode | What happens |
|---|---|
| Watch | Nothing is stopped. You see what would have been. |
| Ask (the default) | Known malicious packages are stopped, install scripts are kept away from your secrets. |
| Strict | Also refuses lookalike names, and moves a malicious npm package you already have out of the project. |

Stopping needs Endpoint Security, the same as launch and file protection.

### Watch an install with your own eyes

Want to see everything a package does? Record it.

1. In Hostwatch, right-click your terminal's shell in *Events* and choose *Watch Selected Process Closely…* (⌥⌘W).
2. Run `npm install` in that terminal. Hostwatch records the shell and everything it starts, for up to 5 minutes.
3. Read the summary. **What stands out** comes first, then the processes, the network and the files.

#### What to look for

- **Reads of your secrets:** `~/.ssh`, `~/.aws`, your npm token, browser data.
- **Connections to anything but the package registry.**
- **Files written outside the project folder.**
- **Changes to what starts by itself:** launch agents, login items, your shell's startup files.

Want the details? See [Malicious packages in your projects](03-features.md#malicious-packages-in-your-projects),
[Watch Closely](03-features.md#watch-closely) and [Stories](03-features.md#stories-chains-not-single-events).

### Questions and answers

#### Can an npm package steal my SSH keys?

Yes. Its install script runs as you, so it can read `~/.ssh` and send your keys out. With Hostwatch in Ask, the
script is stopped before it can open them.

#### A malicious version is already in my project. What now?

Hostwatch shows it as a Dangerous story, with the project and a link to the advisory. Upgrade or remove the package.
If its code already ran, change your keys and tokens, from another computer to be safe.

#### Does Hostwatch send my packages anywhere?

No. The list of malicious packages comes to your Mac, and the check happens there. There's one optional extra: a
check of how new a package is, which sends the package's name to the public registry. It's off until you turn it on.

#### Does this work for pip, Homebrew and other tools?

Mostly, yes. Hostwatch checks pip, uv, Poetry, Cargo, RubyGems, Go and Composer projects too, and keeps pip, Cargo
and Ruby gem build scripts away from your secrets the same way. For Homebrew, or any other tool, use Watch Closely.
