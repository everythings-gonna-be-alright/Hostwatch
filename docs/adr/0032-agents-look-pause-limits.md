# 0032 Agents: what needs a look, pause and stop, changes and limits

**Context.** Events ▸ Agents showed what a coding agent did and left you with it. The orange count was a number of
events with no list behind it, a session that went wrong could only be ended from its terminal, and nothing held an
agent to one project. An agent can be tricked by a web page or a README, so what it writes, its repository's `.git`
included, isn't trusted here.

**Decision.**

1. **One list.** A session keeps its findings (`AgentFinding`), each thing once with how often and when last, and the
   open stories its processes are in. The switch, the sidebar, the overview and the panel above the trace all read
   that list. *Fine* is kept per project and only takes a thing off the list: patterns, stories and protection don't
   change. A pattern marked Safe is quiet, but for a threat list or a stop. What no tool call explains is a tag on a
   finding, not a finding: hooks and servers do that all day.
   *Fine* and *Block* happen at once and can be undone, through the window's own undo so ⌘Z keeps its order. An undo
   takes back only what that act added: limits you changed since stay, and a pattern decided again since is left alone.
2. **Pause freezes the whole tree** with SIGSTOP. The shells right above the agent are frozen before it and let go
   after it, so the terminal shows nothing and the agent keeps it. tmux wakes a stopped shell, so there it is left
   running and you are told to type `fg`. Processes are known by pid and start time, so a reused pid is never touched.
   A small watcher outside Hostwatch lets everything go on if Hostwatch ends. *Stop* asks with SIGTERM, then SIGKILL
   after 2 seconds.
3. **Changes are read from the disk and git**, as the collector sees a file opened for writing and not a deletion. The
   base is the last commit before the session. A repository's settings can name programs that git's own `diff` and
   `status` start, so git only hands over stored contents (`cat-file`, `rev-list`, `check-ignore`), never fetches, and
   the difference is made in the app, secrets masked.
4. **Limits belong to a project**, its worktrees included: places its agents may not open, sites they may not reach,
   or the only sites they may. They cover everything a session starts and come before every other rule. Each stop
   happens as early as it can:
   - Claude Code's guard refuses a tool call that names a limited place or site.
   - The collector (Files on Ask or Strict, the places it already guards) and the firewall (Ask or Strict) refuse it
     for this time only, since the same program may do it outside the session.
   - Otherwise the command is stopped when its event arrives, a few milliseconds late.
   - An agent that opens a limited file by itself is paused, not ended: your conversation is in it. Its own
     connections are only marked.

5. **A finish is read from the transcript's end**, which is read for each session's topic anyway. It says when you
   asked and whether the last reply ended the turn. Silence would be wrong: an agent thinks for minutes without
   touching a file. The first reading after launch, a turn under two minutes, one older than two minutes and one you
   stopped are no news. The files it counts come from *Changes*, so build output isn't counted.

**Consequences.** The last stop is late: a command may have read the file. The limits window says so and shows which
early stops are on. The agent's AI service passes *Only these sites* for the agent itself and not for its commands,
which could upload your files there. The keychain isn't offered: every program opens its files through macOS. A limit
on SSH keys also stops `git push` over ssh, and the window says that too. A session's repository is fixed when first
seen, as the agent could rewrite `.git` to leave its project. Limits pause with protection, and don't hold while
Hostwatch isn't running.
