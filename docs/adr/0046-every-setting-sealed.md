# 0046. Every setting is sealed

**Status:** accepted

**Context.** ADR 0045 sealed what makes Hostwatch quiet and left the rest in the preferences file. The rest still
decides a lot: whether suspicious launches are held, critical alerts, the AI that judges, where history is kept, Not
watched lines. Any program running as you can rewrite that file with `defaults write`.

**Decision.**
1. **One sealed file, `settings.plist`,** written through `Vault` (`SealedDefaults`). It is a `UserDefaults`, so code
   reads `UserDefaults.sealed` and views use `@AppStorage(key, store: .sealed)`. Reads come from memory. Changes are
   written half a second later off the main thread, laying only the changed keys over the file so the MCP server's
   own changes survive. Everything is written at quit.
2. **Moved once.** At the first launch after the update every key of the preferences file moves in and leaves it, the
   quiet choices going to `quiet.json`. A sealed mark records it, so the file is never read again. A fresh install
   (the run that made the data key) takes nothing in: what waits there was put by another program.
   A launch with the data key but no mark is the update or a deleted `settings.plist`, which look the same. Nothing
   moves in by itself: you see what was found and choose Bring In or Start From Defaults, or are told the settings
   were missing. The alert opens from a timer, never inside a main queue block, which would hold the collector's
   messages until you answer.
3. **AppKit keeps its own keys** (window frames, open panels) in the preferences file, and the old bundle
   identifier's marker stays there for `Migration`.
4. **Reset clears settings inside the file.** The data reset spares `settings.plist` and `vault.key`, so settings kept
   by a data-only reset still open.
5. **The gate enforces it:** `UserDefaults.standard`, `UserDefaults(suiteName:)` and plain `@AppStorage` fail
   `settingsAreSealed`, outside the two sealed stores and `Migration`.

**Rejected.**
- *Sealing only the settings that matter for security:* every new setting would need that judgement, and one missed
  is a hole. A rule with no exceptions is checked by a test.
- *A sealed copy checked against the preferences file:* two sources of truth, and macOS rewrites the plain one.

**Consequences.** `defaults write` no longer changes Hostwatch. Deleting `settings.plist` brings back the defaults and
says so at the next launch, so it can't pass for an update. A test run and the root collector get a scratch file. A downgrade to 0.30 starts with default
settings.
