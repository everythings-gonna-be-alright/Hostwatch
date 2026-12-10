# 0031 Command lines are read the way a shell reads them, and agents are known by their signature

**Context.** On 9 December 2026 a real Mac had 20 stories, 5 of them Dangerous. One cause was behind most of them.
*Encoded/piped command* was a search for words anywhere in a command line. `eval` in a branch name, `'ci|eval|test'`
given to grep, and `curl|libcurl` inside a jq filter all counted, 63 times in 11 stories. A second cause made each one
a story: the Claude app keeps its own copy of Claude Code in a folder Hostwatch didn't know. So that agent was judged
as an app that suddenly starts shells, 3 points for every command. The CLI copy of the same agent had the opposite
fault: its shell counted as one you type into, the steps of one command were never joined, and `curl … | sh` run by an
agent told no story.

**Decision.**

1. **A pipe or an `eval` counts only where a shell acts on it** (`ShellEvidence`): in the text after `-c`, outside
   quotes, comments and heredocs. What runs inside double quotes, `$(…)` and backticks, still counts. In the arguments
   of jq, git, grep or curl these are data.
2. **`eval` of a fixed text is judged by that text.** It is how Claude Code runs every command. An `eval` of anything
   else counts.
3. **A pipe counts when its end runs what it gets:** a shell, an interpreter with no script of its own, or
   `xargs sh`. `curl … | jq` doesn't. `sh <(curl …)`, `sh -c "$(curl …)"`, `/dev/tcp` and `nc -e` now count too.
4. **Quotes that never close** (a cut or masked command) can't be read, so every word is judged, as before. An
   `eval '…` that was only cut is a fixed text still: what is left of it is read as its own script, wherever the cut
   lands. Counting the quotes left over judged the same command differently from one length to the next.
5. **Inline code** counts when it runs something, goes online, or calls a decoded name. Decoding or compiling alone
   doesn't.
6. **An agent is known by its install path, or by its maker's certificate and identifier** (`VerifiedAgent.proven`).
   A program only named `claude` stays an app. One agent command is one tree.
7. **A program that reads a credential and then reaches a place new to this Mac** is a story at score 5 from your
   terminal or agent too (`StoryEvidence.carriesSecretsOut`). That is what a stealer does.
8. **Naming a file isn't running it.** A file just written counts as run by an interpreter's script or a shell's
   `source`, not as `-o x.json` or `tail x.log`.
9. **Smaller ones:** the Package.swift program `swift build` compiles and runs in a sandbox, known by the signed Swift
   tool that started it. Trivy reading Docker's sign-in. `httpbin.org`, a test service anyone can link through. One
   package's stopped attempts are one story for 15 minutes, which alerts again only if it turns Dangerous.

10. **What an agent starts isn't high-risk for being started by it.** Its commands share one pattern, *a command Claude
    Code ran*, since each program a command starts has its own. A command that hides or pipes its code keeps its own
    text, and one cut at the limit is in a group of its own, so a Safe on the group covers neither.
11. **Claude Code's wrapper is shortened before the 400 characters kept** (`AgentCommand.trimmed`). On a real Mac it was
    532 characters, so the command after it was never recorded. Only the wrapper's exact words go.
12. **The warnings the old rule left are cleared once**, at launch, from what nobody decided. This lowers a risk, which
    only a signing fact may do: here it is the agent's signature. Your Safe moves with its pattern. Any other decision
    stays where it was.

**Measured.** The command lines of those 20 stories, as the report prints them: 63 *Encoded/piped command* signs
before, 0 after. The corpus has seven new false stories, all of which alerted before and none now. Of its seven new
attacks the old rules missed three, all run by the CLI copy. All seven alert now.

**Consequences.** A command that hides its pipe from the shell parser would hide it from this sign, but the shell it
starts is a launch of its own and is read again. Agents need score 6 like your terminal, so one that only starts `nc`
to a new domain is quiet. Still open: a downloaded script run as `bash x.sh` isn't linked to its download.
