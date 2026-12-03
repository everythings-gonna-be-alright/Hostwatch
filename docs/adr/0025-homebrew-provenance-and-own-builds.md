# 0025 Homebrew provenance trusts a genuine tool's own files, never what calls it, and your builds are grouped, not trusted

**Context.** After 0016 and the honest Needs You reasons, the largest groups left for the user were Homebrew tools
(148 patterns on the developer's Mac) and programs built on this Mac (about 130). Homebrew's tools are ad-hoc signed,
so no signer vouches for them, and `swapped(from:)` ignored ad-hoc binaries: a Homebrew tool rewritten in place went
unnoticed. Measured, 79 of the 148 Homebrew patterns were launches, a shell run by an AI agent calling `go`, `gh`,
`helm`, `kubectl` or `flux`, and 57 were a tool's own file activity (Go's module cache, gh's state). Malware uses
installed tools for its own ends: it pipes into them, calls them to move data, or replaces them. A program built
here is no safer than its source: building a stranger's repository is how a fake job interview runs its code.

**Decision.**

1. **Provenance proves a binary is genuine, nothing more.** `HomebrewProvenance.verify` passes a file only when it
   lies in `Cellar/<formula>/<version>/`, the receipt beside it names that formula, `homebrew/core` as its tap and
   `poured_from_bottle`, the formula's own `.brew/<formula>.rb` exists, the file is not quarantined, its signature is
   valid, and it is no newer than the receipt (bottle files keep their build time). The bottle's code hash is then
   remembered: a different hash at the same path is a swap (`SigningCache`), which reopens what was trusted (`raise`).
2. **What provenance trusts:** only a verified tool's own file patterns, as the actor, and only reads and writes in
   its own data folders (`~/Library/Application Support/<name>`, `~/Library/Caches/<name>`, `~/.cache`, `~/.config`,
   `~/.local/state`, `~/.local/share` of that name, Go's `~/go/pkg`) or reads in your own projects (the project place
   of 0013). They become one baseline rule per formula ("helm (Homebrew)"), with the rule's first-week profile gate. The rule
is never made by itself, unlike a signed app's: no developer signs a formula, so you approve each one once in Needs You.
3. **What provenance never trusts:**
   - launches, in either direction: what started a tool is the signal, so `zsh via Claude Code → gh` stays yours
   - connections, since data leaves through them
   - sensitive places (patterns ending in `]`) and anything wide
   - run-anything tools (`runsAnyCode`: shells, interpreters, curl, wget, socat…), which stay unlisted as before
   - third-party taps, formulas built from source, and anything that fails a check above, which stay "Homebrew tool
     (ad-hoc signed)"
4. **Two more credential places are sensitive:** GitLab's `~/.config/glab-cli` and OrbStack's `~/.orbstack/ssh`.
5. **Programs built here are grouped, not trusted.** An ad-hoc or unsigned program that is not quarantined and lies in
   a project's build output, Go's build cache or an AI agent's temporary folder is listed under one row per place
   ("Built in my-game", "Go builds", "Built by Claude Code in a temporary folder"). Each pattern keeps its own
   reason and decision. Nothing about it is decided automatically.

**Consequences.** Needs You loses the Homebrew tools' everyday file activity and gets fewer, clearer rows for your
builds, while every launch, connection and sensitive read stays a question. The limit: `/opt/homebrew` belongs to
the user, so malware already running as you can forge a formula folder and receipt. It gains little from that, since
only the forged tool's own files and project reads would pass, never a launch or a connection, and stories still
watch it. Building from untrusted source stays your decision, row by row.

**Update (0.26.0).** Homebrew tools no longer share one Needs You row. One row hid which tool did what and gave
every tool the same reason. Each one is listed by name, like its rule ("jq (Homebrew)"), with its own reason.
