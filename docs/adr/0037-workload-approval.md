# 0037 Marking the patterns of your work Safe together

**Context.** New work brings many new patterns at once: start iOS development and the simulators alone bring dozens.
Deciding each is tedious, and tedium ends in approving without reading. But a list one press approves is what an
intruder would like to be on, under a name that fits.

**Decision.** The assistant may propose (`propose_safe`). It can't approve. Four steps, and each after the first can
only take patterns off:

1. **Facts choose the list.** The model gives words to look for, such as *CoreSimulator*. Hostwatch finds undecided
   patterns with them, 60 at most, and `WorkloadRules.refusal` leaves to you, with the reason: high risk, reopened, in
   an open story, a sensitive place, too wide, any address on the internet, what run-anything tools do, any warning
   sign, and code that is missing, replaced, quarantined, broken or that nothing vouches for. For a launch, the
   program that starts it is checked too.
2. **You confirm it is you.** Touch ID, Apple Watch or your password, asked by macOS. No way to ask is no. Software
   that clicks buttons, or someone at your open Mac, stops here.
3. **A second model call looks for the trick.** It hasn't seen the chat. It gets your own words, the facts of each
   pattern between marks, and orders to refuse what it isn't sure of. No answer for a pattern is no. One sign of a
   trick, or an unclear answer, and nothing is marked.
4. **The rules run again**, with each program checked whole against its signature at that moment.

What is left is marked Safe as your decision, with the purpose in the note and the decision log. *Undo* gives each
back what it had, unless it was decided again.

**Limits.**

- Only patterns already seen. A future one is never approved in advance: ask again.
- Not from a question about a record: a program wrote that text.
- Not in the MCP server: another app's model gets no way to propose.
- Not with the on-device model. It guesses, and a strict check that guesses is worse than none.
- The model that was told your words does the check. After a switch you ask again.

**Rejected.** *A standing rule for a workload* ("all of CoreSimulator is fine"): it would cover what nobody has seen.
*Touch ID after the second check*: you would confirm twice or be asked a minute after your press. The check only takes
off, so confirming first loses nothing.

**Consequences.** A program signed by a real developer that fits the work and does one narrow thing can still get
through. It is then Safe for that one thing. A swap, a story or a new behaviour brings it back, as with any Safe.
