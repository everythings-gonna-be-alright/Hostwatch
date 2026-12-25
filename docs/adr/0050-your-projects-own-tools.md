# 0050 Your projects' own tools

**Context.** A folder you protect (`~/Documents/git`) held your code. In the burst behind ADRs 0048 and 0049,
nearly every question was a project's own tool at work: zsh, bash, git, node, Python, esbuild from `node_modules`
and Claude Code, reading and listing files in repositories you commit to. You allowed them all. A place you add
expects only macOS's programs, so every tool asked.

**Decision.** In a folder you protect, a repository of yours can be worked on by its tools without a question
(`ProjectTools`). It is optional: each folder has a switch, off until you turn it on. A question it would have
spared offers *Turn On for <folder>*, and that answers the waiting ones it covers. Turning it on waits for Touch ID
when you asked for that.

- **Yours:** the repository you committed in on this Mac, or one here for a week (ADR 0043). A fresh clone isn't.
  The place must hold the repository: a folder you protect inside one stays yours to guard.
- **Its tools:**
  - your shells and git,
  - your coding agent, from where it installs itself, when it's settled,
  - interpreters and toolchains from macOS, Apple's developer tools or a package manager (Homebrew only with its
    install record, one in your home folder when it's settled),
  - the project's own programs (`node_modules`, `.venv`, `.build`, `target`), in that project only.
- **Settled:** signed by a developer, or unchanged for a week. Anything running as you can write in your home folder,
  so a path there proves nothing. The week counts from the file's change time, which a program can't set back.
- **Lookups:** these tools may list a folder anywhere in the place, and read the settings files tools look for up
  the tree (`package.json`, `tsconfig.json`, `go.mod`). A project's own program only above its project.

**Still asked.**

- Every other program, and any program from temp or Downloads or carrying the downloaded mark.
- Network and automation tools (curl, nc, osascript), wherever they are.
- The project's secrets: env files, keys, certificates, tokens, Terraform state.
- A write in `.git` by anything but git: hooks and config run code later.
- A copy, link or move that names a file outside the place.

Your decision on a pattern and an app's card come first, as before.

**Rejected.**

- *Trusting a whole folder:* a downloaded program would get your code.
- *A rule per program and project, made for you:* the same trust, written into many rules you would have to read.

A secret's question never joins a tool's question as a repeat (ADR 0048), even with the same pattern: turning
the switch on answers the tool's, never the secret's.

**Consequences.** CLAUDE.md's "never trusted broadly" now has a bounded exception, where you turn it on: shells and interpreters pass in
your own repositories inside a place you protect, never for its secrets. A malicious dependency your toolchain runs
can read the project's code without a question. Its secrets stay asked about, and everything it does stays recorded.
