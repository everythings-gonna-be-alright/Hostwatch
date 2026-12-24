# Architecture decision records

One file per decision that shaped the code and would be expensive to revisit. Short: context, decision, consequences.
Add one when a change settles a question that the next person (or AI) would otherwise reopen.

| # | Decision |
|---|---|
| [0001](0001-one-binary.md) | One binary: app, root collector, MCP server and tools |
| [0002](0002-patterns-as-decisions.md) | Zone-based patterns are the unit of decision; the general rule |
| [0003](0003-no-blanket-trust-for-interpreters.md) | Interpreters, shells and LOLBins are never trusted broadly |
| [0004](0004-history-compressed-as-written.md) | History compressed as it is written, append-only, crash-safe |
| [0005](0005-eslogger-prototype.md) | `eslogger` and `tcpdump` as sources until an Endpoint Security extension |
| [0006](0006-developer-id-signing.md) | Releases signed with a personal Developer ID and notarized |
| [0007](0007-fewer-patterns.md) | Fewer patterns where the detail says nothing, with a launch-time regroup |
| [0008](0008-flat-module-one-concept-files.md) | One module, one concept per file; no architecture framework |
| [0009](0009-encryption-at-rest.md) | Everything on disk encrypted; the key in the Secure Enclave or a code-bound keychain item |
| [0010](0010-appkit-event-list.md) | The Events list is an AppKit outline view with reused cells (SwiftUI's Table cost a core under a busy agent) |
| [0011](0011-protection.md) | Launch and file protection: rehearse on the event feed, enforce with Endpoint Security later |
| [0012](0012-triage-warning-signs.md) | One triage prompt with checked warning signs, and a warning sign outranks a local model's Safe |
| [0013](0013-ai-safe-project-reads.md) | An AI may mark Safe a run-anything tool's plain read of an exact project folder |
| [0018](0018-endpoint-security-client.md) | The collector is its own Endpoint Security client, eslogger only as the fallback |
| [0019](0019-patterns-name-who-did-it.md) | A tool's or interpreter's pattern names who did it (the app or AI agent behind it) |
| [0020](0020-firewall-rules-per-app.md) | Firewall rules per app (its own Everywhere and destinations), next to the general ones |
| [0021](0021-file-rules-per-app.md) | File rules per app (its own Every protected place and places), next to the general ones |
| [0022](0022-story-evidence.md) | What counts as evidence in a story: no list matches on local or CDN addresses, two signs from two events |
| [0023](0023-story-confidence.md) | How sure a sign is: blocklist matches are signs not proof, everyday signs don't count, Not a Threat remembers exact signs |
| [0024](0024-package-guard.md) | Package guard: a local malicious-package list, every lockfile checked, then install scripts stopped and contained |
| [0025](0025-homebrew-provenance-and-own-builds.md) | Homebrew provenance trusts a genuine tool's own files, never what calls it, and your builds are grouped, not trusted |
| [0026](0026-command-shapes-and-local-ports.md) | Calm command lines are one pattern per shape, local ports one per program, and a sweep is a story |
| [0027](0027-urgent-notices.md) | Urgent notices are signed plain text from the public repository |
| [0028](0028-not-watched-in-protection.md) | What isn't watched lives in Protection, on the apps' cards |
| [0029](0029-holds-without-the-app.md) | The holds stay when the app is ended, and Strict fails closed |
| [0030](0030-apple-code-and-generated-folders.md) | Apple's code is known by its certificate chain, and a build's output by the project's .gitignore |
| [0031](0031-command-lines-read-as-a-shell.md) | Command lines are read as a shell reads them, agents are known by their signature |
| [0032](0032-agents-look-pause-limits.md) | Agents: what needs a look, pause and stop, what changed, and limits per project |
| [0033](0033-agent-commands-judged-by-their-chain.md) | An agent's command is judged by what came before it in its session |
| [0034](0034-attack-steps.md) | Attack steps: ATT&CK names, known attacks for Ask AI, and what could come next, counted |
| [0035](0035-assistant.md) | The assistant is a chat that reads and opens pages, and changes nothing without you |
| [0036](0036-results-you-can-work-with.md) | MCP results come as data, drawn by Hostwatch or by a page for other hosts. The assistant is on by default |
| [0037](0037-workload-approval.md) | Pattern Composer: the patterns of your work, marked Safe together after Touch ID and a second check |
| [0038](0038-voice.md) | Speaking to the assistant: a sandboxed GPL program of its own has the microphone, the app never does |
| [0039](0039-quit-from-chat.md) | Quitting processes from the chat: the assistant shows a card, you confirm with Touch ID |
| [0040](0040-quiet-the-noise.md) | Quieting protection's questions from the chat: a card of folders to allow, built from findings, approved with Touch ID |
| [0041](0041-one-decision-per-command.md) | One command, one decision: a shim's handoff is routine, your decision counts for all your own tools |
| [0042](0042-fewer-repeat-questions.md) | Fewer repeat questions: Allow for This Session, git fetches per host, test runs go on when unanswered |
| [0043](0043-launch-kinds.md) | New launches by kind: Ask settles whole kinds you choose, risky kinds never allow |
| [0044](0044-ai-providers.md) | The strong model can be Codex, Gemini or an API: one runner, each with the least it allows |
| [0045](0045-sealed-quiet-choices.md) | What makes Hostwatch quiet is sealed: trusted developers, muted chains, Not a Threat and the firewall's mode |
| [0046](0046-every-setting-sealed.md) | Every setting is sealed: one `UserDefaults` in a sealed file, moved in once, enforced by the gate |
| [0047](0047-confirm-with-touch-id.md) | Confirm with Touch ID: optional, whatever lets something through waits for your finger, not a click |
| [0048](0048-one-answer-for-repeats.md) | One answer for repeats: a repeat hold joins its question, a launch decision counts whoever started it, identical copies are one program |
| [0049](0049-questions-at-a-human-pace.md) | Questions at a human pace: the clock waits while you answer, a folder's burst is one answer, your developer tools in a project until you quit |
| [0050](0050-your-projects-own-tools.md) | Your projects' own tools: in a folder you protect, your repositories are worked on by their shells, git, agent and toolchains without a question, secrets still asked |
| [0051](0051-ai-allows-stick.md) | The AI's repeated allows stick: the third clear allow in a row becomes the AI's decision, below yours |
| [0052](0052-decisions-go-to-the-journal.md) | Decisions go to the journal: a save appends what changed instead of rewriting every pattern, numbered so an old line can't undo a newer decision |
