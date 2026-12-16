# 0045. What makes Hostwatch quiet is sealed

**Status:** accepted

**Context.** Trusted developers, muted chains, signs marked Not a Threat and the firewall's mode lived in the
preferences file. Any program running as you can write it (`defaults write`). Malware could add its own Team ID or
the exact signs of its own story, and from the next launch Hostwatch stayed quiet about it. Your pattern decisions were
already sealed, so the weaker copy sat beside them.

**Decision.**
1. **One sealed file, `quiet.json`,** written through `Vault` (`SealedPreferences`). It holds those four and whether
   trust was seeded.
2. **Moved once.** At the first launch after the update, values in the preferences file move in and leave it. A value
   already sealed wins, so one written there later is never taken in.
3. **Read from disk each time,** so the MCP server sees what the app last saved.
4. **Seeding trust only on a real first run:** nothing sealed yet and no signing facts saved. A deleted file must not
   trust an app malware just put in `/Applications`.

**Rejected.**
- *Signing the preferences file:* macOS rewrites it, and the key would have to sit next to it.
- *Sealing every setting:* the rest change how Hostwatch looks or how much it shows, not what it stays quiet about.

**Consequences.** Deleting the file makes Hostwatch stricter: nothing trusted, nothing muted. The firewall's mode is
the exception and goes back to Off, as when malware quits the app. A test run gets a scratch file, since one sealed
with the test key would replace your choices. Values malware planted before the update move in with the rest.
