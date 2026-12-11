# 0039 Quitting processes from the chat

**Context.** "What eats my CPU" is followed by "close it". The assistant may not act (ADR 0035): what it reads is what
attackers write, and talking it into ending a security tool is a good first step of an attack.

**Decision.** The model can put a card in front of you (`quit_processes`). You end the processes, with Touch ID, an Apple
Watch or your password. A row of a running process has the same button, with no model involved.

1. **Only for your own words.** Not for a question about a record, and only for pids that were in a result or your question.
2. **The card shows macOS's facts,** not the model's words: the name, the pid and the path, read when the card is made.
3. **Some are never offered** (`QuitRules`, pure): Hostwatch, parts of macOS, and what runs as another user or the system.
   The root collector could end those. It has no such command and gets none.
4. **Looked at again after you confirm.** Another start time or path under the same pid is another process, and is left alone.
5. **Asked first, forced later.** An app gets the same request as from its own Quit, so it can offer to save. One that
   stays can be force quit, with a second confirmation.
6. **Nothing happens unseen.** Clear the chat while macOS asks and nothing ends. Each quit is in the decision log.

**Rejected.** *Quitting without a confirmation for what you named*: voice and small models mishear. *Ending root
processes through the collector*: a chat's way to root, for little. *A list by name*, ended as found: a name is something any program can take.

**Consequences.** Closing an app takes a touch even when you are sure. A program that restarts by itself comes back.
