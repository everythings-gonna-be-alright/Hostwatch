# 0026 Calm command lines are one pattern per shape, local ports one per program, and a sweep is a story

**Context.** Measured on the developer's Mac, 88% of undecided patterns were shells and interpreters, never listed and
never decided (0003). 1,545 were shell command lines, each distinct text its own pattern: `kubectl get crd …` alone
was 518, a `make` build's `printf …; gcc …` lines 358. Python's connections to a console on the local network were
464 patterns, one per port (`lan:1043`, `lan:1072`…). None reached the user, but they filled the store, the Patterns
page and every AI check, and buried the few that matter.

**Decision.**

1. **A shell's calm command line is its shape.** `CommandShape.of` reads a `sh`, `bash`, `zsh`, `dash` or `ksh` `-c`
   line with the Claude Code guard's own splitting. When every command in it is a known read-only program and verb
   (`kubectl get`, `git status`, `jq`, `ls`, a compiler…), the pattern is `/bin/zsh -c ‹kubectl get …›`. Anything
   else keeps its full text:
   - substitutions, backticks, here-documents, process substitution, any redirection but to `/dev/null`
   - background `&`, assignments before a command, a command named by a variable
   - a program or verb not on the list (`curl`, `base64`, `sh`, `kubectl exec`, `kubectl config`, `git push`)
   - arguments that run or delete something (`find -exec`, `-delete`, a compiler's `-fplugin`, `-B`, `-specs`,
     `@file`, `sort --compress-program`)
   A high-risk launch (an app starting a shell) keeps its words as evidence. The command line is all that follows
   `-c`: the collector doesn't escape quotes inside an argument, so `-c 'ls; echo 'a b'; curl …'` comes back in
   pieces, and reading only the first piece let `ls ; echo` hide the curl. A line the collector cut at 400
   characters is never shaped. Shaping only groups: a shell's launches stay unlisted and no AI may mark them Safe (0013).
2. **A local connection to an ordinary port is one bucket per program.** On this Mac or your network, ports 1024 to
   49151 become `lan:registered`. The ports intruders go for keep their number: databases, remote desktop and screen
   sharing, Docker and Kubernetes control, proxies, `4444`, and everything below 1024.
3. **Earlier patterns move.** At launch, a shell pattern whose whole command line was saved (under 80 characters, so
   nothing was cut) moves into its shape, and an undecided local-port pattern into its bucket. Nothing you, a rule or
   an AI decided moves, nor anything high-risk or reopened. Other connections are still never regrouped (0007).
4. **Decisions move with their key.** The regroup moves only what nobody decided. A decision you, a rule, Claude or
   the learning day made on a renamed key moves too (`SignatureStore.carryPlan`), and the old key answers for the
   new one. A new key takes the decisions over only when every one is Safe, with the strongest who-decided among
   them. One Blocked, Suspicious or Dangerous decision among them and nothing moves: the new key starts New, so the
   firewall asks again (Strict blocks) and nothing is allowed by itself. A read of a place newly marked sensitive is
   asked again on purpose. On the developer's Mac 18 decisions moved into 14 keys, and 5 sensitive reads ask again.
5. **A sweep from this Mac is a story.** One program reaching 30 ports on one device, or 30 devices, within a minute
   raises a Port scan story, once an hour per program. macOS's own programs and Hostwatch aren't judged. On the
   developer's history the most any program reached was 58 ports (a Python script probing a console), then 29 (pfctl,
   part of macOS) and 21 devices (AirPlay, part of macOS).

6. **Python's calm inline code is its imports** (added later, see 0030). `PythonShape.of` reads `python -c` code. When it
   imports only modules that compute, parse and read (`json`, `sys`, `re`, `csv`, `collections`, `yaml`…) and holds
   nothing that runs other code or reaches past its imports, the pattern is `python3 -c ‹import json,sys …›`. Never
   calm: any other module, `exec`, `eval`, `compile`, `getattr`, `vars`, a dunder, a private attribute, a frame's
   builtins, a module a calm one carries as an attribute (`glob.os`), `open` with a mode, `yaml.load`, any
   non-ASCII character (Python folds `ｅｘｅｃ` into `exec`). `operator`, `string`, `typing` and `dataclasses` are left
   off the list: they look up attributes or evaluate text by a name built at run time. Node's inline code stays
   unshaped. On the developer's Mac a third of the undecided launches were Python one-liners an agent ran to read
   JSON, each its own pattern.

**Consequences.** On the developer's Mac the regroup at launch moves 967 patterns (15,709 to 14,742), and new shapes
and buckets keep them from coming back. A variant inside a shape or a bucket is no longer its own line in Patterns,
but history keeps every event as it happened. What could hide code, a write or a download never joins a shape, and
spreading across ports, which used to show as new patterns, now shows as a story.
