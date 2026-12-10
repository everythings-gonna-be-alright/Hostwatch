# 0030 Apple's code is known by its certificate chain, and a build's output by the project's .gitignore

**Context.** A census of the developer's Mac: 34,736 patterns, 8,834 undecided. Three sources made noise without
signal.

- **Apple's code outside the sealed volume read as an untrusted developer.** A binary counted as Apple's only as a
  platform binary or with a leaf certificate named exactly "Software Signing" and no team ID. Xcode's tools carry
  Apple's team ID (`59GAB85EFG`), the iOS Simulator's system is signed "macOS Software Signing", Xcode itself comes
  from the Mac App Store. 761 recent undecided patterns went to Needs You as "developer not trusted", nearly all the
  Simulator's daemons (News, Health, SpringBoard…) and Xcode.
- **The Simulator's services were a pattern each.** Its launchers (`xpcproxy_sim`, `launchd_sim`) start hundreds of
  daemons, and cryptexd mounts the runtime under a random name, so one daemon was two patterns: 389 in all.
- **A build's output was a pattern per folder.** Tools and interpreters get no project-wide pattern (0003), so
  `codesign` reading `build/<config>/Build/Products/<variant>/App.app/…` made 533 patterns, one per folder and
  configuration. A list of build layouts would miss the next build system.
- Python one-liners an agent runs to read JSON: see 0026, decision 6.

**Decision.**

1. **Apple is a certificate chain, not a name.** `SigningCache.isApple` checks the signature against `anchor
   apple`: Apple's root signed it, whatever the leaf is called. Apple's Mac App Store apps (Xcode) have the store's
   certificate, which every store app has, so they count only with a `com.apple.` identifier, which the store gives
   no one else. The check covers the signature and the chain, not every page: the full check runs later
   (`validateLater`), and a binary that fails it is high risk as before. Shells and tools stay what they are: an
   Apple signature never trusts `bash` or `curl` broadly (`isLolbin`).
2. **The Simulator's services are one pattern.** A Simulator launcher starting a program of its own runtime, both
   Apple's by the check above and neither a shell nor a tool, is `iOS Simulator system service`. The runtime's mount
   name is one name in patterns (`SimulatorRuntime-<mount>`). A rebuilt or unsigned daemon keeps its own pattern,
   so the shared one only ever stands for Apple's code.
3. **A build's output is the folder the project names.** Reads inside a folder the project's own `.gitignore`
   leaves out are one pattern for that folder: `r ~/src/app/build/**`. Any build system counts (`build/`,
   `.build/`, `dist/`, `DerivedData/`, `target/`, `node_modules/`), since the project says what it generates.
   - Tools and interpreters too: one named folder of one project is as specific as the exact folder they get now.
   - Reads only. Writes stay per folder: a build's output is what runs next.
   - Left out: lines with `**`, names without two letters or digits (`*`, `.*`), and a folder the `.gitignore` takes
     something back from (`!out/keep/`). The root `.gitignore` only, read again when it changes.
   - The general rule still applies (`isTooWide`), and sensitive places are decided before this (`[SSH keys]`).
4. **Earlier patterns move at launch** (`regroupPlan`), as in 0026: only undecided or automatic ones, never what
   you, a rule or an AI decided.

**Consequences.** Apple's Simulator and Xcode programs are trusted like macOS's own: their everyday activity is
routine, and a swap or a broken signature still raises risk. An interpreter is the exception in stories: Apple's
Python reading `~/.aws` is still a credential read, since its signature says nothing about the script it runs
(`StoryEvidence.runsScripts`). A malicious repository could list `src/` in its
`.gitignore` and so group a tool's reads of it, but never beyond that one folder of that one project, and only
reads. The census of the developer's Mac sizes the change at about 700 fewer Needs You patterns, 390 fewer launch
patterns and 500 fewer file patterns, before Python's one-liners (0026).
