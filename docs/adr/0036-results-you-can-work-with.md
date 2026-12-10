# 0036 One answer, two pictures: results as data, drawn by us

**Context.** The MCP tools answered in text only. A model could read it, a person could only read what the model made
of it. MCP has grown: `structuredContent` with a schema, MCP Apps (`io.modelcontextprotocol/ui`: a page the host
draws), and since `2026-07-28` no handshake. The assistant should be the way into the app, so its answers need things
to click, and those must not come from the model's words.

**Decision.**

1. **Every tool answers twice:** text for a model, the same facts as `structuredContent` for whoever draws them. The
   shapes (`MCPShape`) make the output schemas, and a test checks every tool's real answer against its own.
2. **Both are masked and capped the same way.** Long text is masked before it is cut: half a secret no longer looks
   like one.
3. **Inside Hostwatch the results are native** (`AssistantResult`): rows to filter, open and ask about, figures, a
   chart. Built from the data by our code. The model only says which result to show. A question about a row sends the
   record as framed evidence, because a program wrote it.
4. **For other hosts there is one page** (`MCPApp`, `ui://hostwatch/results`), offered only to clients that say they
   draw it. It puts text in with `textContent`, makes no link, loads nothing and asks for no network. The text answer
   stays complete, so a client without it loses nothing.
5. **Both protocol generations.** A request that carries its version is served as `2026-07-28`, anything else as the
   earlier kind. Clients change slowly, and a security tool that stops answering after an update is worse than two
   code paths.
6. **Wrong arguments are refused in words.** An unknown one used to be ignored: `hours: 1` quietly answered for a day.
7. **Everything stays read-only.** The five new tools (what protection stopped, decisions, network devices, rules,
   threat-list matches) read files the app saves. Hardware addresses are left out: they name a device for good.
8. **The assistant is on by default and floats over every page** as a question field, fixed
   to the window. Lists keep room to scroll their last rows clear of it. Nothing is sent by that: the
   first question that needs a model waits until you say who answers. One switch takes it out of the app, its
   button, field, menu items and shortcut too.

**Consequences.** A new tool needs a shape and, for the assistant, a line in `AssistantTools` and a picture in
`AssistantResult` (a test fails without it). The page is tested on a stand-in document and was run once in WebKit
under the extension's default content policy with markup planted in the data. How each host frames it is theirs.
