# 0044. The strong model can be Codex, Gemini or an API

**Status:** accepted

**Context.** Classify with AI, Ask AI, Suggest Rules and the assistant asked only Claude, through the Claude Code CLI.
People pay for ChatGPT or Google, or hold an API key, and want those instead.

**Decision.**
1. **One choice, the strong model** (*Settings ▸ AI*): Claude Code, Codex, Gemini CLI, the OpenAI API, the Google
   Gemini API or another OpenAI-compatible server. The local model stays as it is.
2. **Claude Code keeps its own path:** streaming, cost, and Ask AI reading files when you allow it.
3. **The others answer through one runner** (`StrongAI.complete`): the same prompts and parsers, text in and text
   out, every prompt masked there.
4. **Each runs with the least it allows.** The evidence can hold text an attacker wrote.
   - Gemini CLI: a policy that denies every tool and MCP server, and Hostwatch's instructions in place of its own
     (`GEMINI_SYSTEM_MD`).
   - Codex: `exec` in its read-only sandbox, nothing kept, your execpolicy rules ignored. It has no switch to turn
     its tools off, so it could read files while it answers. Settings says so.
   - An API: no tools at all. OpenAI's own API gets `max_completion_tokens` and no temperature, as its newer models
     require.
5. **Decisions keep the source "claude".** It names the strong tier in the precedence, not a vendor. Messages name
   the provider.

**Rejected.**
- *Codex or Gemini CLI reading files for Ask AI:* neither can be held to reading only what it is asked about.
- *A source per vendor:* every precedence check would learn five names for one tier.

**Consequences.** Evidence goes to whoever you chose: Anthropic, OpenAI, Google or your server. API keys are sealed
through the Vault, one per provider. A CLI's flags can change under it: the tests pin the arguments Hostwatch sends.
