# Hostwatch Voice

The small program that turns speech into text for Hostwatch's assistant. It listens only while Hostwatch asks it to,
works on this Mac, and writes the words to Hostwatch.

**Licence: [GPL-3.0-or-later](LICENSE).** It is a program of its own, apart from Hostwatch, because it is built with
[tinyasr](https://github.com/dkaraush/tinyasr), which is GPL-3.0-or-later with its models. Only this folder is under
this licence. Hostwatch starts it and reads its output, and shares no code with it.

**What it may do** is fixed by its signature ([voice.entitlements](voice.entitlements)): the App Sandbox and the microphone. It has
no network access and can't read your files.

## Build

```bash
./scripts/build-voice.sh        # needs Rust (rustup) and the Command Line Tools
```

tinyasr comes from one commit ([tinyasr.commit](tinyasr.commit)), and every file is checked against
[tinyasr.sha256](tinyasr.sha256) before it is compiled or shipped.

## How Hostwatch talks to it

Arguments: `--langs en,uk`. The model also knows `ru`: Hostwatch never passes it. `--samples` takes 16 kHz mono 32-bit floats from standard input instead of the microphone.

It writes one JSON object a line:

| Line | Means |
|---|---|
| `{"event":"listening"}` | The microphone is on |
| `{"event":"level","value":0.4}` | How loud it is, 0 to 1 |
| `{"event":"text","done":"Show","open":"my agents"}` | The words so far. `open` may still change |
| `{"event":"turn"}` | You finished a sentence and stopped |
| `{"event":"final","text":"Show my agents."}` | All of it, then it quits |
| `{"event":"failed","why":"denied"}` | `denied`, `microphone` or `model`, then it quits |

It finishes on a line `stop`, when its input closes, or after two minutes.
