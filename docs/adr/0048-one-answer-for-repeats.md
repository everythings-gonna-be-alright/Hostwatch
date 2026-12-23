# 0048 One answer for repeats

**Context.** A day of the decision log: with Files on Ask, about 50 questions in 11 minutes, all from developer tools
in `~/Documents/git`. Five ran out and were blocked, four of them Claude's at the same second. Most repeated an
answer already given. Three causes:

- Every hold was its own question. `bash → vireya-admin` came three times in 7 seconds.
- A decision was per copy of a program. The key names its path, and esbuild sits in each project's `node_modules`.
  You allowed it three times.
- A launch decision was per starter. `/bin/sh ~/.claude/rm-guard/<hex>/rm`, allowed from zsh, stayed undecided
  from bash, php and zsh under Claude Code: about 3,600 runs. `gh` is undecided under six starters.

**Decision.**

1. **A repeat joins its question** (`ProtectionMonitor.join`). A hold with the same pattern, area and operation as a
   waiting question adds to its count ("Asked 3 times"). Its answer settles every hold, with the same reuse time.
   The card names the other files it covers. A secret joins only a question about the same file.
   Out of time, the collector decides each hold by the mode, as before. A paused one goes on, as its question does.
2. **A launch decision counts whoever started it** (`DecisionCarry.launch`). For a pattern nobody decided, your
   decision on the same command from another starter answers. A Block always carries. An Allow doesn't carry onto a
   starter from a download or temp folder, a swapped binary, quarantined unsigned code, or a riskier pattern.
3. **An identical copy is the same program** (`DecisionCarry.sameBuild`, `cardProgram`). For a file or connection,
   your decision on the same pattern from a program with the same name and code hash answers, for the same who
   (ADR 0019). So does that program's card (Always Allow in Folder). Another build asks again.

The rest is unchanged:

- Your decision on a pattern itself comes first.
- Clearing a decision gives it back to your rules, and now also to your decision elsewhere.
- Keys and pattern text don't change, so nothing is orphaned.

**Rejected.**

- *Dropping the starter from launch keys:* it changes every key and orphans decisions.
- *Matching copies by name:* any program can be called esbuild. The code hash can't be borrowed.
- *Answering repeats once at the first answer only:* the collector would still hold the rest until they run out.

**Consequences.** ADR 0019's per-origin rule now ends at a launch's starter, for your decisions. A command you
allowed from your shell is allowed from an agent's shell, unless the starter is risky. An AI's or a baseline's
verdict never carries: only yours.
