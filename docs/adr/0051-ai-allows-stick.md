# 0051 The AI's repeated allows stick

**Context.** The live AI check (ADR 0014) lets a paused launch, file access or new connection through when it is
sure it's safe, this time only. The pattern stays New. So the same answer came back day after day: Docker to
`github.com:22` was "Allowed This Time" nine times in a day, `gateway.icloud.com` as often. Each time the program
waited for the model, and the pattern never left New.

**Decision.** The third clear allow in a row makes it the AI's decision (`SignatureStore.aiAllowed`).

- **What counts:** only what the check lets through by itself: a Safe with high confidence, no warning sign Hostwatch
  found, not a high-risk pattern, and nothing `aiSafeRefusal` keeps from an AI (shells, interpreters, sensitive
  files, unvouched new code).
- **In a row:** a doubt in between (any other verdict) starts the count again. No answer in time doesn't count.
- **Recorded as the AI's:** Safe with source "on-device" and the AI's reason, logged in the Decision Log as *By AI*.
- **Only where nobody decided.** You and your rules stay above it, and you can overturn it like any AI verdict.
  As an AI's verdict, it never carries to other starters or copies (ADR 0048). At launch, AI Safes that no AI may
  give are dropped, as before.

The count is kept on the pattern (`aiAllows`). Patterns saved before have none.

**Rejected.**

- *Leaving it a suggestion:* the check has already let it through. Turning the third time into a question would
  ask about something the AI allowed twice.
- *Tying it to "accept AI suggestions by itself":* that setting is about batch classifying. The live check already
  acts without you, and this setting would only keep it slow.

**Consequences.** A pattern the AI keeps allowing stops waiting for the model and stops showing as New. A wrong Safe
lasts until you or a reopen (a swapped binary, a story) change it, rather than being asked again next time.
