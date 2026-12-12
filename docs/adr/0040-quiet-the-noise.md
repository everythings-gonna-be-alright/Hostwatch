# 0040 Quieting protection's questions from the chat

**Context.** An agent or a build writes hundreds of files in a protected project, and each one asks. "Claude wrote my
tests and now I get a question for every file" deserves a fix in one step. But "allow it" is what an attacker would
like a chat to say, and the model reads text attackers write.

**Decision.** The model can put a card in front of you (`quiet_noise`). You allow it there with Touch ID, an Apple Watch
or your password, and it is recorded as yours.

1. **Only for your own words,** not a question about a record, as with the other cards.
2. **The list is Hostwatch's,** built by `NoisePlan` (pure) from protection's findings and your latest answers in the
   decision log, in the window: each program asked about in your own protected places, and the closest folder holding
   every file it asked about. Your answers are the exact files, so they set the folder and rank first. A finding is
   gone after a week, an answer stays. The model gives a time and a program name, nothing else.
3. **Each file item is Always Allow in Folder** on the program's card (ADR 0021). It stays watched and recorded, only
   the question stops. An interpreter gets a card of its own, so the app around it isn't allowed too.
4. **Each launch item is Always Allow of that exact command:** its pattern marked Safe as yours. The pattern names the
   script or command, never the program alone, so a shell or Python is never allowed broadly.
5. **Left to you, with the reason:** built-in sensitive places (SSH keys, keychains, browser passwords), programs run from
   a download or temp folder, a folder that would cover a whole area, a high-risk command or one that came back to you,
   a pattern that covers too much, and anything where your newest answer was a Block.
6. **Undo** puts the cards back as they were, or takes only these folders off if you changed them meanwhile. A command
   goes back to what it was, unless you changed it since.

**Rejected.** *Marking file patterns Safe:* a pattern names one folder, so the next new folder asks again, and Safe
reaches beyond protection. A launch pattern is the exact command, so for launches Safe is the precise answer. *Not watched:* the files would go unrecorded, and protected places are kept from it on
purpose (ADR 0028). *Applying without Touch ID because you asked:* the model's call isn't your press.

**Consequences.** A program allowed in a project may change every file there. Threat lists, stories and a swapped
binary still raise it, as with any decision.
