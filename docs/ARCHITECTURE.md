# Architecture

One Swift package, one binary. `Hostwatch` is the menu-bar app; the same binary run with a flag is the root
collector (`--collector`), its launcher, the MCP server (`--mcp`), the Claude Code hook (`--claude-hook`) and the
developer tools (`--signature-report`, `--regroup-report`, `--origin-report`, `--triage-benchmark`, `--story-replay`, `--time-travel-probe`,
`--firewall-probe`…). `Main.swift` dispatches on the flag; everything else is ordinary code.

## The flow

Drawn phase by phase, with the code each step lives in: [docs/pipeline](pipeline/README.md).

```
 root collector (Agent*.swift)                       app, main actor
 ───────────────────────────                         ───────────────────────────────────────────────────────────
 Endpoint Security ───────┐                          HUDModel.receive(line)
 pktap DNS + SYN ─────────┼─ JSON lines, masked ──▶    ActivityEvent (Events.swift)
 NetworkStatistics ───────┤   over a Unix socket        │ SignatureBuilder.signature(for:)   pure: kind|process|pattern + risk
 libproc processes ───────┘   (CollectorSocket)         ├─ SignatureStore.observe   ──▶ PatternStore: status, source, counts
                                                        ├─ StoryEngine.ingest      ──▶ Stories: suspicious steps per process tree
                                                        ├─ DomainRegistry.observe  ──▶ first-seen domains
                                                        ├─ FirewallMonitor.observe ──▶ Watch / Ask / Strict (relay in the collector)
                                                        ├─ ThreatIntel             ──▶ known-bad domains, IPs, hashes
                                                        └─ HistoryRecorder.append  ──▶ compressed JSONL on disk (HistoryStream)
                                                      views read the engines (ObservableObject); AppDelegate wires them
```

A pattern (`SignatureEntry`) is the unit of decision: *who* (normalized program path) does *what* (a normalized
target) → New / Safe / Suspicious / Dangerous, with `source` = who decided (you, rule, baseline, claude,
on-device, auto). Everything downstream — Needs You, Stories, the firewall, the AI — reads that.

## Map of `src/hostwatch`

One folder per area; a folder is the map, a file is one concept named after its main type. Views read the engines
and never the reverse, so they sit in `Views/` (a few live next to their engine as `…View.swift`). The structure
test (`tests/swift/StructureTests.swift`) keeps it so: every file in an area folder, no SwiftUI outside `Views/`,
`App/`, `AI/` and `Events/`, nothing over 1,000 lines.

**`Events/`** — `Events.swift` (`ActivityEvent`, `EventKind`, parsing the collector's JSON), `Exclusions.swift`,
`HUDModel.swift` (the live event list, filters, search), `Secrets.swift` (masking), `Vault.swift` (everything on
disk sealed with the data key kept in the Secure Enclave or the keychain, ADR 0009).

**`Patterns/`**
- `PatternModel.swift` — `SignatureEntry`, `SignatureStatus`, `PatternRisk`, the Show filter.
- `PatternBuilder.swift` — `SignatureBuilder`: normalization, path knowledge (sensitive places, zones, LOLBins),
  the pattern rules (the general rule `specificPath` / `isTooWide`, projects, scratch trees, Homebrew, system
  programs' ordinary reads, plain tools), code-signing adjustments (`withSigning`).
- `AgentCommand.swift` — an AI agent's shell launches as one pattern, its wrapper shortened, and the old warnings cleared.
- `GitFetch.swift` — a git fetch over ssh as one pattern per host (ADR 0042).
- `PatternStore.swift` — `SignatureStore`: observe, decide, rules applied, persistence (`PatternFile.swift`: snapshot + journal), tidy
  (prune, fold), regroup (migration into today's pattern forms), merges and aliases, `dropInterpreterTrust`.
- `Handoff.swift` — a macOS shim's handoff (`/bin/sh` to bash, `python3` to Xcode's) is routine (ADR 0041).
- `PatternStore+OwnTools.swift` — your decision counts for all your own tools: terminals, editors, Claude Code.
- `PatternClassifier.swift` — batch classification with Claude or the on-device model (`OnDeviceTriage.swift`).
- `PatternMerges.swift`, `BuiltInSafe.swift`, `MemoCache.swift`, `PatternTools.swift` (developer reports).
- `Baseline.swift` — `BaselinePolicy` (what a trusted app may do), `BaselineLearner` (rules from code signatures).
- `Rules.swift` — learned rules: `LearnedRule`, evaluation and regression, `RuleBook`, `RuleText` (plain words).
- `Signing.swift` — who signed a binary, cached (`SigningCache`).

**`Detection/`**
- `Stories.swift` — `StoryEngine`: stages, scoring per process tree, what counts as a step. `StoryReplay.swift`. `StoryAlert.swift`: what a new story's notification says.
- `AttackTechnique.swift` (a step's ATT&CK technique), `KnownAttacks.swift` (published Mac attacks, for Ask AI) and
  `NextSteps.swift` (what most often came next): pure, and they decide nothing (ADR 0034).
- `AgentSessions.swift` — coding-agent sessions (Claude Code, Cursor agent, Codex, Gemini CLI): one per agent process
  and its tree, by lineage at event time, processes of one Claude conversation folded into one; replayed from history
  for Time Travel. `AgentSessions+Transcript.swift`: what the transcript, command line and git checkout say about it.
- `AgentActivity.swift` — one session's events as a tree for Events ▸ Agents (by command or by kind, repeats folded):
  pure. `AgentTimeline.swift` makes its lanes over time (a command per lane, runs and calls on it): pure.
  `AgentTranscript.swift` reads Claude Code's transcript (prompts, reasoning, replies, tool calls), `AgentTrace.swift`
  joins each tool call to the events it caused, `AgentTraceReplies.swift` makes it a tree (replies, their calls, a
  subagent's under its call): pure, the reader follows the file in the background.
  `AgentGraph.swift` makes the graph of it (agent, commands, what they touched): pure. `AgentEvidence.swift`: a session as Ask AI evidence.
- `AgentDesk.swift` — what you can do with a session (ADR 0032), wired in `App/AppDelegate+Agents.swift`.
  `AgentFindings.swift`: what needs a look, each thing once: pure, kept on the session by `AgentSessions+Findings.swift`.
  `AgentChain.swift`: what came before a command in its session (a download it runs, a secret read before it), ADR 0033.
  `AgentBrief.swift`: a session in one sentence. `AgentLook.swift`: the inbox's rows and keys: both pure.
  `AgentTurn.swift`: whether a turn is over, read from the transcript's end: pure.
  `AgentUndo.swift`: taking back Fine and Block, with ⌘Z. The menu bar's agents and View ▸ Agent View are in `App/AppDelegate+AgentsMenu.swift`.
  `AgentPause.swift`: pause and stop for its whole tree. `AgentChanges.swift`: what it changed and each file's lines added and removed, with git as a reader
  that runs nothing, `WordDiff.swift` (the changed words) and `CodeInk.swift` (code colours): pure. `AgentTokens.swift`: every session's tokens.
- `NetSignals.swift`, `Domains.swift`, `DomainDetails.swift` — beaconing, raw IPs, first-seen domains, risk score.
- `ThreatIntel.swift` — threat lists, matched locally. `Hold.swift` — holding a process while you decide.
- `PackageGuard.swift` — malicious packages in your projects (ADR 0024): `MaliciousPackages.swift` (OSV's MAL-
  records as a text index, version ranges), `Lockfiles.swift` (one parser per lockfile format: pure),
  `ZipReader.swift` (OSV's bulk export, read in place), `PackageScanReport.swift` (`--package-scan`),
  `InstallContext.swift` (which launch installs which package: pure), `ListedPackages.swift` (the lists as name
  hashes, for the collector), `PackageGuard+Stop.swift` (what was stopped, Strict's quarantine),
  `InstallContainment.swift` (what contained install scripts may not do: pure), `PackageNames.swift` (lookalike
  names), `PackageGuard+Signs.swift` (containment lines, the age check). The collector's
  side is `Collector/AgentPackages.swift`. The page is
  `Views/PackagesView.swift` (Protection ▸ Packages). `StoryStage.swift` holds the stages, their weights and titles.
- `Watch.swift` — Watch Closely (a second eslogger on one process). `CommandGuard.swift`, `ClaudeGuard.swift` —
  the Claude Code hook: judge a tool call before it runs.

**`Firewall/`** — `Firewall.swift` (modes, what it would do), `FirewallRelay.swift` (the relay), `PFRedirect.swift`
(pf rules), `SocketOwner.swift`, `FirewallProbe.swift`, `FirewallRelayTest.swift` (the `sudo` self-checks),
`NetworkMap.swift` (devices and incoming tries, the map's stories) and `NetworkMapBuilder.swift` (the map's columns
and edges: pure, ADR 0017), `NetworkMapCallers.swift` (who tried to connect), `IncomingDetails.swift` (one address's
tries as Ask AI evidence). The map is `Views/NetworkMapView.swift` with `NetworkMapInspector.swift`, and Ask AI about a
try `IncomingDetailView.swift`.

**`Protection/`** — `ProtectionPolicy.swift` (modes, protected-file cards, what a launch or file access gets: pure),
`ProtectionMonitor.swift` (the Watch rehearsal on the live feed, findings, the collector's settings and questions,
ADR 0011), `AppFileRules.swift` (one card per app with its own places, and the collector's lists from them: pure,
ADR 0021), `ReactiveEnforcer.swift` (Ask and Strict until Endpoint Security: stop or pause right after the event),
`AgentLimits.swift` (what a project's agents may not open or reach: pure, and its store) and `AgentLimitGuard.swift`
(holds sessions to it at the earliest place that can), both ADR 0032,
`SessionAllow.swift` (Allow for This Session) and `TestRun.swift` (a test run's question goes on), both ADR 0042,
`HoldPrograms.swift` (programs the collector settles itself) and `AwayReport.swift` (what it decided while the app was
away), both ADR 0029.
The page is `Views/ProtectionView.swift` (Rules ▸ Protection) with `Views/AppFileRulesView.swift`, the question panel
`Views/ProtectionPromptView.swift`, the wiring `App/AppDelegate+Protection.swift`.

**`History/`** — `HistoryRecorder.swift` (what to write, rotation, the cap), `HistoryStream.swift` (compressed as
written, crash safety), `HistoryFiles.swift` (files, indexes, gunzip), `HistoryArchive.swift` (reading by time),
`TimeTravel.swift` (state), `ProcessHistory.swift`, `Metrics.swift`, `ProcessVitals.swift`, `DecisionLog.swift` (every
decision you made, with its time: answers, marks, rules, modes).

**`Collector/`** (runs as root, no UI) — `Agent.swift` (loop, sources, JSON out), `AgentNet.swift` (parsers, pure),
`ESSource.swift` (the Endpoint Security client: exec, exit, open; `eslogger` without the entitlement),
`AgentSystem.swift` (libproc), `AgentProcesses.swift`, `AgentFirewall.swift`, `AgentWatch.swift`, `NetStats.swift`,
`AgentNetMap.swift` (the network map's facts: incoming tries, listeners, neighbours, routes), `AgentGuard.swift` and
`HoldAway.swift` (the Endpoint Security holds, and what they get while the app is away, ADR 0029);
`Collector.swift` (start and stop from the app), `CollectorDaemon.swift` (the background service: `SMAppService`
registration and status), `CollectorLauncher.swift`, `CollectorSocket.swift`, `UpdateRestart.swift` (when the service restarts as an updated app:
only once the new app is whole and signed, pure).

**`voice/`** (outside the app's sources, GPL) — *Hostwatch Voice*, the sandboxed program that turns speech into text (ADR 0038). `AI/VoiceInput.swift` starts it and reads its lines, `AI/VoiceCopy.swift` keeps the checked copy it runs from.

**`AI/`** — `AskAI.swift` / `AskAIView.swift` (the Ask AI window), `QuickAskView.swift` (a double-click's quick answer), `CommandExplainer.swift` (an agent's commands in
plain words: its own, else the local model's), `ClaudeUsage.swift` (tokens and cost).
Read-only MCP (ADR 0036): `MCPServer.swift` (the protocol), `MCPTools.swift` (the tools and the shape of their answers),
`MCPServer+Answers.swift`, `+Processes`, `+Top`, `+Protection` and `+History` (what they answer), `MCPResources.swift` (resources
and prompts), `MCPApp.swift` (the page other hosts draw results with), `MCPAccess.swift` (the token).
The assistant (ADR 0035): `Assistant.swift` (the conversation and its loop), `AssistantTools.swift` (what it may do, and
reading its replies: pure), `AssistantEngine.swift` (Claude, on-device, your server), `AssistantResult.swift` (a lookup's data as rows and
figures: pure). `App/AppDelegate+Assistant.swift` opens its pages. `Spotlight.swift`
is what it can point at and what is lit now, `AppDelegate+Spotlight.swift` shows it. `Views/AssistantBar.swift` is the field over every
page and the toolbar's button, `AskBarSpace.swift` the room lists keep for it, `AskBarFlight.swift` the way between the two, `AssistantPeek.swift` the answer above the field, `AssistantView.swift` the panel, `AssistantResultView.swift` a result you can work with.
Pattern Composer (ADR 0037): `PatternComposer.swift` (the steps), `Patterns/WorkKind.swift` (the kinds of work and their names: pure), `Patterns/Workload.swift`
(what may be on the list: pure), `WorkloadCheck.swift` (the strict second check: pure), `Assistant+Workload.swift` (the assistant's proposal),
`AppDelegate+Workload.swift` (the window, finding, Touch ID, marking), `Views/PatternComposerView.swift`.
Quitting from the chat (ADR 0039): `Detection/ProcessQuit.swift` (what is never offered: pure), `Assistant+Quit.swift` (the card's steps),
`AppDelegate+Quit.swift` (Touch ID, ending, the log), `Views/AssistantQuitCard.swift`.

**`App/`** — `Main.swift` (entry point and command-line modes), `App.swift` (`AppDelegate`'s state and launch
wiring), `AppDelegate+Features/Overlay/Menus/Windows.swift`, `Settings.swift`, `Updates.swift`, `LoginItem.swift`,
`Reset.swift`, `AppPaths.swift`, `HotKey.swift`, `MenuBarIcon.swift`.

**`Views/`** — `HUDView.swift` (the overlay), `ActivityWindowView.swift` (the main window), one `…View.swift` per
tab or window (`PatternsView` with `PatternInspector`, `RulesView`, `StoriesView`, `NetworkView`, `RunningView`, `WatchView`,
`FirewallView`, `StoryDetails`, `DiskView`, `TimelineBar`, `ClaudeGuardView`, `FullDiskAccessView` (its steps and the check: `App/FullDiskAccessGuide.swift`, pure), `HeldView`,
`DomainDetailView`, `MetricsViews`, `VitalsViews`),
`OverviewView.swift` (the tab bar), `SharedViews.swift`, `DesignSystem.swift` (tokens, header actions, secondary windows), `SessionViews.swift` (the makers' marks, session facts), `AgentsView.swift`, `AgentTraceView.swift`, `StepRail.swift`, `AgentTimelineView.swift`, `AgentTimelineOverview.swift`, `AgentGraphView.swift`, `AgentGraphInspector.swift`, `AgentsState.swift`, `AgentReviewView.swift` (Events ▸ Agents, and Ask AI about a session), `Tables.swift` (row models),
`EventsTable.swift` + `EventsTableCells.swift` (the Events list as an AppKit outline view with reused cells, ADR 0010), `EventMenus.swift` (its
right-click menus), `LaunchChainView.swift` (the Show Launch Chain window), `Demo.swift` (demo build only).

## Where things live on disk

`~/Library/Application Support/Hostwatch/`: `signatures-v2.json` + `.journal` (patterns), `rules.json`,
`domains.json`, `firewall-watch.json`, `quiet.json` (`SealedPreferences`), `settings.plist` (`SealedDefaults`), `claude-guard.json`, `decisions.jsonl` (the decision log, append-only), `intel/`,
`collector.token`.
`~/Library/Logs/Hostwatch/History/`: `activity-*.jsonl.gz` + `.blocks`/`.idx`, `metrics-*`, `processes-*`.
Settings in `settings.plist`, sealed (`SealedDefaults`, a `UserDefaults`: `UserDefaults.sealed`, ADR 0046). The preferences file
keeps only AppKit's window frames (`local.hostwatch.app` up to 0.13.0, carried over by `Migration`).

## Tests

`tests/swift`, Swift Testing. Suites mirror the map: `PatternTests`, `FewerPatternsTests`, `RuleTests`,
`StoryTests` (attack chains fire, everyday work stays quiet), `AgentTests` (real captured lines), `HistoryStream`,
`TimeTravel`, `MCPServer`, `PerformanceBudgetTests` (CPU, writes, memory against `tests/perf-baseline.json`, each
alone in its own process). `./scripts/test.sh` is the gate; `--changed` and `--only` for the edit loop.

## Decisions

See `docs/adr/` for the decisions behind the shape: zone-based patterns, no blanket trust of interpreters,
compressed-as-written history, the single binary, Developer ID signing, and the "fewer patterns" rules.
