## How to monitor Claude Code on a Mac

A coding agent runs shells, `git`, builds and `curl` as you, many times a minute. Here is how to see what it did,
and how to stop the commands you'd never allow. It works for the Cursor agent, Codex and Gemini CLI too.

### What Claude Code gives you

- **Permissions.** It asks before it runs a command, unless you told it not to ask.
- **Transcripts.** Each session is saved under `~/.claude/projects/`.

> [!NOTE]
> Both show what the agent said it would do. Neither shows what the programs it started then did.

### See what a session did

1. Press ⌥⌘G for *Agents* and pick a session. *Needs a Look* lists what to check first: sensitive reads, risky
   commands, writes outside the project.
2. *Changes* shows the files it changed. *Trace* shows each prompt with what the Mac saw.
3. Open the *Network* tab: a server the session reached carries a *via Claude* tag.
4. For yesterday's sessions, use *Time Travel*. The grouping works there too.

### Stop the dangerous commands

Turn on *Settings ▸ Coding Agents ▸ Claude Code guard*. Hostwatch then checks each command before it runs.

- **Blocked:** deleting your home folder, switching off macOS protections, sending a secret to a paste site,
  reaching a known malware server.
- **You're asked:** `curl … | sh`, `sudo`, reading SSH keys or cloud credentials, adding a launch agent.
- **Everything else:** Claude Code's own permissions apply. The guard can only make it stricter.

### Hold it to its project

- **Limits:** ••• ▸ *Project Limits…* says which places and sites the agents of one project may not touch, or the only
  sites they may. It covers everything they start.
- **Pause:** one click freezes a session with everything it started. *Resume* goes on from the same point, *Stop…* ends
  it.

More in [Project Limits](02-everyday-use.md#project-limits).

### Ask Claude Code about itself

Hostwatch has an MCP server. Connect it, and you can ask Claude Code what ran on your Mac yesterday. It reads
Hostwatch's history and can't change anything.

More in [AI sessions](03-features.md#ai-sessions-what-claude-code-did),
[Claude Code guard](03-features.md#claude-code-guard) and [MCP server](03-features.md#mcp-server).

### Questions and answers

#### Is it safe to let Claude Code run commands on my Mac?

It runs with your access, so a command it is tricked into running can read your keys or delete your files. Keep
its permission prompts on, and add a second check that sees what the commands really do.

#### Can I see what Claude Code did while I wasn't looking?

Yes. Hostwatch records every program a session starts and every server it reaches, and Time Travel plays it back.
