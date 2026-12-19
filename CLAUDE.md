# Hostwatch — working notes for Claude Code (and anyone new)

Behaviour-based intrusion detection for macOS, one Swift package, one app binary that is also the collector, the
MCP server and every command-line tool. Read `docs/ARCHITECTURE.md` first (the map), then the chapter of
`docs/reference/` for the area you touch (the spec: the website docs are generated from it).

## Build, test, release

```bash
swift build                                  # debug binary at .build/debug/Hostwatch (command-line modes work from it)
./scripts/build-app.sh                       # dist/Hostwatch.app, signed with the Developer ID when the keychain has it
                                             #   (local builds skip whole-module optimisation: ~40 s, not ~77 s; RELEASE=1 keeps it)
./scripts/test.sh                            # everything (~30 s): the merge gate runs exactly this
./scripts/test.sh --docs                     # docs pages match their Markdown: all the gate runs for a docs-only merge
./scripts/test.sh --changed                  # only the suites that mention types declared in changed files
./scripts/test.sh --only 'FewerPatterns|RuleText'
HOSTWATCH_PERF_RECORD=1 ./scripts/test.sh    # new performance baseline (tests/perf-baseline.json), on purpose only
./scripts/memory-check.sh                    # the demo app weighed at launch and after a tour of every page (~2 min)
./scripts/package.sh                         # release: tests, memory check, universal build, notarized, stapled, zipped
```

- **Memory is tested at three levels**, as 0.30.0 shipped at 4 GB with only the first: engines (`MemoryLeakTests`,
  `PerformanceBudget`), single views and parsers fed real volumes (`RunningNowMemory`, `TranscriptMemory`), and the whole
  app launched (`memory-check.sh`, run by every release). Tests that weigh the process run alone in `test.sh`. A change
  made for speed is weighed too: building pages ahead was timed, never weighed. Parse lines with an autorelease pool.
- Swift Testing (`@Suite`, `#expect`), in `tests/swift`. Tests use scratch folders and in-memory stores, never the
  user's data. `HOSTWATCH_SIGNING_DB` points the signing cache at a scratch file.
- Command Line Tools toolchain, not Xcode: SwiftUI's `@State` macro is unavailable, use a small `ObservableObject`
  (`ExpandState`) instead. Swift 6 language mode: data races are compile errors. The build's only warnings are the
  file keychain's two deprecated calls in `Vault.swift`; keep it that way. A `nonisolated(unsafe)` or `@unchecked
  Sendable` says on its line why it is safe (immutable once made, only touched under a lock, a wait orders it).
- Demo build (`DEMO=1 ./scripts/build-app.sh`) adds `Demo.swift` behind `-DDEMO`; the release has no demo code.
- Other worktrees open only the demo build: any other `Hostwatch.app` you open takes over the Mac's one collector.

## Git workflow (local-only repository)

- Never push. Work on a branch, then `git merge --no-ff` into `main`; the `pre-merge-commit` hook runs the full gate
  and refuses a failing merge. Don't commit on `main` directly. The full gate runs only for a merge into `main` that
  changes app code: words, `.github/` and the contribution checker get their light checks, and a merge into another
  branch (main into a version branch) gets the contribution rules only. Don't run the full suite by hand on top.
- The contribution rules (CONTRIBUTING.md) bind us too, and `scripts/check-contribution.py` enforces them in the
  hooks and on GitHub: a branch made from `main` and named `<type>/<short-name>` (feat, fix, docs, chore, refactor,
  perf, test, build, ci, style, revert, version branches like `0.28.0` are the maintainer's), every commit signed,
  only `main` merged into a branch.
- An issue you open on GitHub follows CONTRIBUTING.md ▸ "Issues written by an AI agent": observed facts only,
  signed off by the person, at most three per session.
- Commit messages: what changed and why, in plain words. `CHANGELOG.md` is for people: group by New / Faster and
  lighter / Fixes; the top section is "Unreleased" until a release.
- Before a release, the privacy scan must find no personal names or private hosts in the repo (the Developer ID
  inside the signed binary is expected).

## Invariants that bite (learned the hard way)

- **Pattern text carries meaning.** A file pattern ending in `]` (`r ~/.ssh/*  [SSH keys]`) is *sensitive*:
  `isTooWide` lets it through, `withSigning` never makes it routine, Baseline and Stories treat it as a sensitive
  read. A new label must not end in `]` unless it is sensitive; `[ordinary files]` is the exception by name.
- **`SignatureBuilder.isTooWide` is the general rule**: no file pattern may cover a whole area (`r ~/*`,
  `r ~/Documents/*`, `r /tmp/*`). Rules, merges and the tidy fold are validated against it, and
  `dropInterpreterTrust()` deletes wide patterns at launch unless you or a rule decided them. A new pattern form
  that is wide by text but specific by meaning needs an explicit exemption there.
- **Interpreters, shells and LOLBins are never trusted broadly** (`isLolbin`, `runsAnyCode`): their patterns name the
  script, the exact folder or the destination, and a Safe rule for them is refused. Keep it that way. The one bounded
  exception, off until you turn it on per place: they work on your own repositories, never their secrets (`ProjectTools`, ADR 0050). By itself an AI
  may mark Safe only their plain reads of an exact folder in your own projects (`aiSafeRefusal`, ADR 0013). An
  explicit Classify with AI ▸ Apply the Verdicts is the user's decision and applies the rest, recorded as "you".
- **Precedence:** you > your rules > Claude / on-device > automatic. `source` on a `SignatureEntry` records who
  decided; code that changes a status must respect it (`ruleOverridable`, `mayRegroup`, tidy). Your decision also
  answers the same launch from another starter and an identical copy of a program (`DecisionCarry`, ADR 0048): an
  Allow never onto a risky starter or a riskier pattern, an AI's verdict never.
- **Risk only goes up by itself.** `raise` reopens a Safe decision when a binary is swapped or quarantined; nothing
  lowers risk automatically except `reassess` after signing facts change.
- **History is append-only and crash-safe**: compressed as written, a block list that only grows, nothing written
  twice. Readers must tolerate a streaming file with no finished blocks yet.
- **The collector runs as root**, as an `SMAppService` daemon in Developer ID builds (registered once; the agent in
  `--daemon` mode serves the console user, idles without a client, ignores shutdown) and as an admin-prompted job
  otherwise. It talks over a Unix socket that accepts only Hostwatch's own code (audit token + designated requirement). Everything it sends is masked
  (`Secrets`) before it reaches history or any prompt. Nothing leaves the Mac except: calls to the strong model you chose
  (Claude, Codex, Gemini or an API, ADR 0044), a custom AI server you configured off this Mac, threat-list downloads, the update check and the urgent-notice check
  (one signed text file from the same repository, ADR 0027), the firewall relay's self-check,
  the package age check you turned on (a package name to its public registry, ADR 0024),
  and the network map's Bonjour questions, which stay on the local network (ADR 0017).
- **The app has no entitlements, ever.** What needs one is a program of its own inside the bundle: the collector
  (Endpoint Security, ADR 0018) and *Hostwatch Voice* (the microphone, ADR 0038). `voice/` is GPL: the app shares no code
  with it, only lines of JSON, and it never gets network access. It runs from a checked copy outside the app (`VoiceCopy`):
  macOS counts a program inside an app as the app, and refuses it what the app isn't entitled to.
- **Every file is sealed through `Vault.shared`** (`read`/`write`/`appendLine`/`lines`, history blocks as records):
  never `Data(contentsOf:)` or `write(to:)` a Hostwatch data file directly. A store's periodic save encodes and writes
  through `DiskWriter`, off the main thread (`sync: true` only at quit). Tests get an in-memory key; the real
  key is in the Secure Enclave or a keychain item only Hostwatch's code may read (ADR 0009).
- **Every setting is sealed** (ADR 0046): `UserDefaults.sealed` and `@AppStorage(key, store: .sealed)`, quiet choices in
  `SealedPreferences`. Never `UserDefaults.standard`, a suite or plain `@AppStorage`: any program running as you can
  rewrite the preferences file. `settingsAreSealed` fails the gate on them.
- **Confirm with Touch ID** (ADR 0047): a new action that lets something through or lowers protection goes through
  `PresenceGate` (engines hold `presence`, the window uses `PresenceCheck.then`). Blocking never waits. A batch asks once
  and passes `confirmed: true`. What runs after the finger checks its question is still waiting.
- **Not watched is not Allow** (ADR 0028). Allow and Block decide and keep watching. Only *Not watched* stops
  recording and judging: your lines (saved as `exclusions`) and an app card's switch, compiled to `files-of:` and
  `net-of:` lines. Reads in sensitive and protected places (`keep:`) and threat-list hits are never hidden by a card.
  The collector never filters `net-of` (threat lists are in the app). A line Hostwatch writes names a program by its
  path, never a bare name a program could borrow. A new filter form goes into both `ExclusionRules` and
  `Agent.compileRules`/`isExcluded`, with a parity test.
- **Urgent notices are signed plain text** (ADR 0027): never Markdown, links or actions, and shown only when they
  verify against `NoticeFormat.publicKey`. The private key stays in the developer's Keychain, never in the repo.
- **Patterns are keys.** `kind|process|pattern` is the identity of a decision; changing how a pattern is built
  orphans old decisions unless `SignatureStore.regroup` (or a merge alias) moves them.

## Design

- **Read `docs/DESIGN.md` before adding or changing anything you can see.** It turns Apple's HIG (macOS 26, Liquid
  Glass) into this app's rules: controls (an action is a button, never a link), colour (selection in the text colour,
  status colours reserved), type (monospaced only for data), card anatomy shared by places and destinations, layouts
  that work from 1,240 × 720 to full screen, words, feedback and accessibility. `DesignRules` fails the gate on the
  mechanical ones. Use its tokens (`DS` in `Views/DesignSystem.swift`) instead of fresh numbers, and reuse the components
  it lists (§11) before writing new ones. Windows beside the main one come from `SecondaryWindow.make`.
- **Every state has its room** (DESIGN.md §4). A badge, dot or glow keeps one frame across its states, room reserved for
  the largest. A corner mark goes through `cornerMark`, never `.offset` out of its frame, where a scroll view clips it.

- **All documentation is minimalist, clean and sharp**, written for the fastest human understanding: the reference,
  README, changelog, ADRs, CONTRIBUTING, these notes and code comments. The point first, short sentences, no filler,
  nothing said twice. Length only for a real reason (a security rule, a decision's trade-offs), never by habit.

- **Read `docs/DOCS-DESIGN.md` before writing or changing a chapter in `docs/reference/`.** It is the design system
  of the website docs: the shape of a page, and which plain Markdown becomes steps, cards, rows, keys and folds.
  `scripts/build-docs.py` draws it. Run it after every change and commit what it writes.

- **The pipeline diagrams follow the code.** A change to how an event travels (a collector source or filter, intake
  routing, signatures, who decides, signals, story weights, windows or verdict, holds, firewall, protection, history)
  updates `docs/pipeline/` in the same branch: change the words in `scripts/draw-pipeline.py`, run it, run
  `scripts/build-docs.py` (the developer docs show them), commit what both write. Every name, number and the running
  example on each page must match the code.

## Style

- `src/hostwatch/<Area>/`: one folder per area (`Events`, `Patterns`, `Detection`, `Firewall`, `History`,
  `Collector`, `AI`, `App`, `Views`), as `docs/ARCHITECTURE.md` maps them. Files are one concept each, named after
  the main type; keep them under ~700 lines (split along `// MARK:` when they grow). `Foo.swift` is the
  model/engine, `FooView.swift` the SwiftUI (in `Views/`), `AppDelegate+Foo.swift` the wiring. The structure test
  fails the gate on a file outside an area, SwiftUI in a logic folder, or a file over 1,000 lines.
- Pure functions over values for anything decided (`SignatureBuilder`, `RuleText`, `BaselinePolicy`): testable
  without a store, no singletons inside. Engines are `@MainActor` `ObservableObject`s owned by `AppDelegate`.
- Comments say *why* and what would break, not what the line does. User-facing text is plain language, no jargon,
  no semicolons.
- Measure before and after on real data when a change is about volume or speed (`--pattern-census`, `--regroup-report`,
  `--signature-report`, `--time-travel-probe`); report the numbers.
