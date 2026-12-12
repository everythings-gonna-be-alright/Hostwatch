# 0038 Speaking to the assistant: a program of its own with the microphone

**Context.** You should be able to ask by voice. [tinyasr](https://github.com/dkaraush/tinyasr) recognizes speech on the
Mac with a 38 MB model. Two things stand in the way of putting it into the app. It and its models are GPL-3.0, and
Hostwatch is under PolyForm Shield, whose limit the GPL doesn't allow on one combined program. And the microphone
needs an entitlement, while the app must never have one: the last one changed its keychain identity and cost the data
key (ADR 0018).

**Decision.** *Hostwatch Voice* is a separate program inside the app bundle (`voice/`, `tech.hostwatch.voice`), under the
GPL, with its source and notices in that folder. Hostwatch starts it when you press the microphone, reads lines of JSON
from it, and shares no code with it.

1. **Its signature is the promise.** The App Sandbox and the microphone, nothing else. It has no network, so a voice
   can't leave the Mac by it whatever a bug or the model does. A test holds the entitlements.
2. **macOS asks for the helper, not the app.** It is started as responsible for itself
   (`responsibility_spawnattrs_setdisclaim`, the call browsers and terminals use), so the app is never granted the microphone.
   It runs from a copy in `~/Library/Application Support/Hostwatch`. macOS counts a program inside an app as that app:
   it looked for the microphone entitlement on Hostwatch and refused without asking, and System Settings listed nothing.
   Before every start the copy must be whole, by the same signer and the same build as the one in the app, or it is made again.
3. **The words are yours as if typed.** They show in the field while you talk, and go when you finish a sentence and
   pause. Pressing the button again keeps them unsent, Esc drops them, typing wins over both. Audio is never kept.
4. **It never listens unseen.** It ends when the question is sent, after two minutes, when the chat is cleared or turned
   off, when the window closes or is minimized, and when Hostwatch quits.
5. **tinyasr is pinned.** One commit, every file checked by SHA-256 before it is compiled, no dependencies, built
   offline.

**Rejected.** *Linking tinyasr into the app*: the licence and the entitlement. *Apple's speech recognition*: no licence
question and more languages, and still a helper. tinyasr was chosen for being open, one model for the three languages
used most here, and the same on every Mac. *The microphone entitlement on the app*, which
macOS would accept for a helper inside it: the app has none, ever. *Downloading the model on first use*: one more thing that talks to the internet.

**Consequences.** The app grows by about 40 MB. Building it needs Rust: without it a local build has no microphone
button, and a release stops. The helper's source must stay public at each released version. Whether two programs in one
bundle are separate works is a legal question. We hold they are (own process, own licence, text between them), and a
lawyer should confirm it before the first release with it.

**Measured.** Four spoken test sentences by macOS voices, two in English, one in Ukrainian, one in Russian, came back
exact with the language found by itself. Six seconds of sound took 1.8 s with loading. Real voices and rooms will do worse.

**Later.** Russian was taken out of the app (2026-12-12). The model still holds it. Hostwatch asks only for English and
Ukrainian.
