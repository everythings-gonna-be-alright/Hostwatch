# 0047. Confirm with Touch ID

**Status:** accepted

**Context.** An AI agent that drives the Mac (computer use) sees Hostwatch's window and clicks like you. Allow on a
question, Mark Safe, Turn Off, Not watched: one click each, and Return answers *Allow Once* on a question. Hostwatch
can't tell its click from yours. It can tell your finger.

**Decision.**
1. **An optional switch,** *Settings ▸ General ▸ Confirm with Touch ID before letting anything through*. Off by default,
   and off it changes nothing: the action runs at once. Turning it either way asks, so a click can't take it away.
2. **What lets something through waits:** Allow on launch, file, network and coding-agent questions, Mark Safe or a
   block taken back, a Safe rule, AI verdicts applied, trust in a developer or app, Not watched, Allow Anyway and allow
   everywhere, Not a Threat, a mode turned down, a pause, the collector stopped, an agent resumed, a guard turned off,
   a coding agent's token, settings that weaken (AI accepted without asking, the AI check, known threats, notifications,
   starting the collector) and Reset. Blocking never waits.
3. **Touch ID or an Apple Watch,** with no password button under the finger. The password only on a Mac with neither,
   or after Touch ID locked itself.
4. **One gate, `PresenceGate`,** held by each engine (`presence`) at its choke point, with `confirmed:` for a batch that
   asked once. What runs after the finger checks that its question still waits: one that ran out stays decided.
5. **One dialog at a time.** A second click while macOS asks is dropped, not queued.

**Rejected.**
- *A grace period after one confirmation:* a clicker acts in that window.
- *Telling synthetic clicks apart:* macOS gives an app no reliable way, and an agent can drive real input.
- *On by default:* every Allow would need a finger, and questions run on short deadlines.

**Consequences.** A question's deadline keeps running while macOS asks: a slow finger means it is decided without you,
as before. The password fallback can be typed by software that knows it. A token shown on screen can be read. Quitting
Hostwatch still ends its holds, and software running as you can quit it anyway.
