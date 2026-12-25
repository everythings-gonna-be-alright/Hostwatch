## Advanced and command line

For the few times you look under the hood: the command-line flags, how the collector is started and what it watches,
and how updates are checked.

### Command-line flags

You don't need any of these. The app runs without flags. Run one as
`/Applications/Hostwatch.app/Contents/MacOS/Hostwatch <flag>`.

| Flag | What it does |
|------|--------------|
| `--export-history [file or folder]` | Prints the recorded events as plain JSON lines, for your own scripts or another tool. History is encrypted on disk, so this is the way to read it. Without a path it exports the whole history folder. It asks for Touch ID or your password first. |
| `--metrics-probe` | Prints three readings of CPU, memory, network and disk, 2 s apart, to compare with Activity Monitor or `top`. |
| `--mcp` | The read-only MCP server for Claude Code. You don't run it yourself. *Settings ▸ Coding Agents* gives the command that registers it with Claude Code, with its access token (see [MCP server](03-features.md#mcp-server)). |
| `--help` | Prints these flags. A flag Hostwatch doesn't know prints them too, instead of opening the app. |
| `--claude-hook` | Claude Code's check before each command. Hostwatch installs it when you turn on the [Claude Code guard](03-features.md#claude-code-guard). |

Every mode that prints or sends what the data key opens asks you first, with Touch ID or your password:
`--export-history`, `--metrics-probe`, `--suggest-rules`, `--triage-benchmark`, `--signature-report`, `--regroup-report`,
`--origin-report`, `--pattern-census`, `--story-replay`, `--story-report`, `--guard-report` and `--time-travel-probe`.
Any program running as you can start the binary, so without the question it could read your history. Each run is
logged in `cli-access.log` in the support folder, with the program that started it.

Tools for building and testing Hostwatch are listed in [For developers](07-for-developers.md).

### The collector as a background service

The collector is the part of Hostwatch that runs with administrator (root) rights and gathers activity. It is built
into the app, so there is nothing else to install. This is how macOS starts it, stops it and gives it access.

**How it starts:** as a background service, approved once.

1. The first time, Hostwatch registers the collector as a background service. macOS asks for your administrator
   password once, and may list it under System Settings ▸ General ▸ Login Items ▸ *Allow in the Background*, where
   you approve it once.
2. From then on macOS starts the collector itself: at boot, after a crash, after an update. Hostwatch connects to it
   when it opens, with no password.
3. If macOS ever refuses to start the service (this can happen when the app is replaced during an update), Hostwatch
   notices within half a minute of opening and registers it again, with your password.
4. *Settings ▸ General ▸ Remove…* unregisters the service (your password again), for example before uninstalling.
   It stops and won't start at boot. You can turn off the registration at launch with *Register the collector when
   Hostwatch opens*.

> [!NOTE]
> To uninstall, first choose *Settings ▸ General ▸ Remove…*, so the collector stops and won't start at boot. Then
> delete Hostwatch.app.

- **Where Full Disk Access goes:** macOS counts the collector's access as Hostwatch's, so Full Disk Access must be
  granted to **Hostwatch.app**. The app checks for it before asking for your password, and shows a guide if it's
  missing.
- **If it goes missing later** (a rebuilt or moved app): the collector keeps running and tells the app. The menu bar
  icon shows a red dot, the window says *Hostwatch can't see launches or file opens*, and only connections are
  recorded. It tries again after 10 seconds, then once a minute, and writes the change to its log once. Enable
  Hostwatch in **Open Full Disk Access Settings** and it is back within a minute, or at once from the setup window.
- **Where the log goes:** `/var/log/hostwatch-collector.log`, one timestamped line per event. Open it with *Help ▸
  Collector Log*. Past 5 MB it moves to `.1` and a new log starts. Three old logs are kept.
- **If the app quits or dies:** the collector keeps running but goes idle after 15 s with no app connected. It stops
  watching, and the firewall is off, until Hostwatch opens again. Launch and file protection in Ask or Strict keep
  holding unless you quit the app yourself.

### How the collector works

The collector is the part of Hostwatch that watches your Mac. It is built into the app and runs as root in the
background. It only watches and reports, and everything is decided in the app. It combines five sources:

- **Processes and file opens:** Apple's Endpoint Security reports which programs start and which files they open.
  The collector is its own Endpoint Security client. A build without Apple's entitlement (one you build yourself)
  reads the same events through Apple's `eslogger` instead.
- **Outgoing connections:** a read-only packet capture sees every new outgoing TCP connection, even one too short to
  notice any other way, like `curl google.com`. It gives up root right after it starts.
- **Connected sockets:** every second the collector looks at every process's open connections. This finds incoming
  connections and long-lived UDP traffic.
- **Connection statistics:** macOS's own network statistics, what `nettop` is built on, report every new connection
  with its real destination, even one that closes within milliseconds or is taken over by another security tool.
  When those statistics aren't available, a connection Hostwatch could only work out from a program's traffic is
  marked **inferred**, and its destination shows as `≈name`.
- **Hostnames:** the DNS answers your Mac receives give each connection the name that was looked up, such as
  `www.google.com`. If no answer was seen, for example with encrypted DNS, the name comes from a reverse lookup and
  shows as `~name`, often a provider's name like `~bt-in-f100.1e100.net`. Not watched lines match hostnames, such as
  `net:*.google.com:*`.

**Hostwatch's own activity is not reported**, live, in history or in stories. That covers the app, the collector's
own helpers and their children. Other runs of the Hostwatch program, such as the MCP server Claude Code starts, are
reported like any program, so malware can't hide by starting Hostwatch with injected code.

What isn't watched and the kinds of events you turned off are applied in the collector, so they also reduce load.

### Updates

Hostwatch can tell you when a newer version is out. It never downloads or installs anything by itself.

To check by hand, choose *Hostwatch ▸ Check for Updates…*. Hostwatch asks GitHub
(`api.github.com/repos/everythings-gonna-be-alright/Hostwatch/releases/latest`) for the newest published release,
ignoring drafts and pre-releases. If it's newer than yours, an alert shows the version, date and notes, with
**Open Release Page**. Otherwise it says you're up to date, or why it couldn't check (offline, GitHub's rate limit).

With *Check for updates automatically* (Settings ▸ General, on by default), the same check runs once a day, silently.
A newer release appears at the top of the menu bar icon menu and in Settings.

The request is anonymous. It sends only `Hostwatch/<version>` as its user agent.

### Urgent notices

For a serious security problem, Hostwatch's developer can tell everyone running it at once. With *Show urgent
security notices* (Settings ▸ General, on by default), Hostwatch reads `NOTICE.txt` from the public repository
(`api.github.com/repos/everythings-gonna-be-alright/Hostwatch/contents/NOTICE.txt`) about 20 seconds after it opens and
every 3 hours. A new notice opens in a window over your other apps until you choose **I've Read It** or **Remind Me
Later**.

A notice is text and nothing more. It can't open a link, show a picture or run anything. It is shown only when it is
signed with the developer's key, which is built into the app, so whoever else could write to the repository can't
make one. A file with anything but plain text (control characters, invisible ones, more than 8 KB) is ignored. A notice
can name the version that fixes the problem, and then only older versions show it.

The developer signs one with `Hostwatch --sign-notice draft.txt` (the key from `Hostwatch --notice-key`, kept in the
login Keychain) and withdraws it by deleting the file.
`Hostwatch --preview-notice NOTICE.txt` opens the window users will see on this Mac only, and says whether their
Macs would show the file.
