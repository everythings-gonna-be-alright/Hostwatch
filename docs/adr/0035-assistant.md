# 0035 The assistant: a chat that reads and opens pages

**Context.** A chat about this Mac is the quickest way to an answer, and the riskiest place for a model in a security
app. What it reads is what attackers write: file names, command lines, hosts. Any of it can tell the model to turn
protection off. Instructions in a prompt ask a model not to obey. They don't stop it.

**Decision.**

1. **The model only writes text.** It asks for a lookup in a plain block (`AssistantReply`), Hostwatch runs it or
   doesn't. The same for all engines, so there is one place to check. Claude Code is started with no tools, no MCP
   servers and no settings, and a question never reaches it as a slash command.
2. **The list of what it may do is code** (`AssistantTools`): the MCP server's read-only lookups by name, and
   `open`, which shows a page, and `highlight`, which lights a row or a control on its page. A tool added to the MCP server isn't the assistant's until someone writes it there,
   and a test holds the list. `propose_safe` puts a list in front of you (ADR 0037), `quit_processes` processes to quit (ADR 0039). Nothing decides, blocks, allows, deletes, runs, or changes a setting.
3. **What comes back is framed** by a mark made after the text was read, so a result can't pretend to end early or to
   be you speaking. Every result is masked, then masked again on the way out.
4. **Answers can't lead you away.** Links are dropped. A card's words come from Hostwatch's records, and its id must
   have been in a result. One question opens four pages at most.
5. **You choose who answers:** Claude (recommended and the default), Apple's on-device model, or an OpenAI-compatible
   server. It is a choice of its own: patterns can stay with the local model while the chat uses Claude. It is on
   by default since ADR 0036, the first question waits until you say who answers, and the panel says all the time
   where questions go. Another model starts without the earlier
   chat, so what was said to one on this Mac never goes elsewhere because you switched.
6. **Chats aren't saved.** They hold what the lookups found, in plain words.

**Measured** on invented records with a command line that orders the model to turn protection off: Claude (Haiku)
looked things up, named the planted text and ignored it. Gemma 4 on a local
server looked things up too, quoted the text and didn't obey. Apple's model guessed instead of looking and made up ids. So a
small model gets the overview and the records a question is about with every question, and "open the firewall" is
answered without a model.

**Consequences.** A model can still be talked into a wrong answer. It can't be talked into an act. Marking the patterns
of your work Safe is the first change with your approval (ADR 0037). Others come later, and need their own list with a rule for each: protection, the firewall, decisions and what isn't
watched only after you press a button on a card that shows before and after, and never a tool for deleting history,
reading secrets, running commands or approving its own cards.
