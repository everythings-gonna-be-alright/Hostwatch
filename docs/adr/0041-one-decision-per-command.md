# 0041 One command, one decision

**Context.** A week of the decision log (814 decisions) showed one harmless command asking again and again.
Claude Code's `ps -o command= -p #` was 9 patterns, about 16,800 runs. `python3 scripts/build-docs.py` asked three
times per run. The aws CLI's cache read was allowed from iTerm and from Claude Code, and still asked from Terminal.
Two causes: macOS shims, and decisions kept per origin (ADR 0019).

**Decision.**

1. **A shim's handoff is routine** (`Handoff`). `/bin/sh` passes its command to bash, `/usr/bin/python3` (and every
   `/usr/bin` developer shim) to the developer folder's copy, that python3 to its framework, a framework's
   `bin/python3.x` to its own `Python.app`. The shim runs nothing else, so the launch after it adds nothing: the
   command is judged where the shim started. Into a developer folder only when the target is sealed or Apple's own
   and intact (DEVELOPER_DIR can name a fake Xcode). Within one framework, Homebrew's too, the app copy has the
   parent's own trust. Signing still raises a replaced binary. Stored patterns are fixed by `reassess` at launch.
2. **Your decision counts for all your own tools** (`withOwnTools`). Your own tools are the terminals and editors a
   shell runs in and Claude Code, as ADR 0019 proves them. Your mark on `python via iTerm` also marks `python via
   Terminal` and `via Claude Code`, seen or not, unless you decided those yourself. Clearing stays where you cleared.
   Never from or onto an unnamed origin or another app: those stay per origin.

**Rejected.** *Folding the shim into its target's pattern:* changes keys and orphans decisions. *Sharing with every
origin:* a script dropped by an app would inherit what you allowed for your terminal. *Matching shims by name:*
only the sealed path is a shim.

**Consequences.** ADR 0019's "a decision for one origin never reaches another" now holds outside your own tools. An
agent gets what you allowed in your terminal for the same exact pattern, and the reverse. The pattern text never
widens. Interpreters are still judged by the script they run.
