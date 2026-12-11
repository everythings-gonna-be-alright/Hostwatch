# 0037 Pattern Composer: the patterns of your work, marked Safe together

**Context.** New work brings many new patterns at once: start iOS development and the simulators alone bring dozens.
Deciding each is tedious, and tedium ends in approving without reading. But a list one press approves is what an
intruder would like to be on, under a name that fits.

**Decision.** A window of its own, *Pattern Composer*. You say what work you do, or pick a kind. It opens from Patterns,
the menu bar and the assistant, and works without any AI. Four steps, and each after the first can only take
patterns off:

1. **Facts choose the list.** Hostwatch knows the names common work uses, such as *CoreSimulator*, and takes names from
   your own words. It finds undecided patterns with them, 60 at most, and `WorkloadRules.refusal` leaves to you, with
   the reason: high risk, reopened, in an open story, a sensitive place, too wide, any address on the internet, what
   run-anything tools do, any warning sign, and code that is missing, replaced, quarantined, broken or that nothing
   vouches for. For a launch, the program that starts it is checked too.
2. **You confirm it is you.** Touch ID, Apple Watch or your password, asked by macOS. No way to ask is no. Software
   that clicks buttons, or someone at your open Mac, stops here.
3. **A second check looks for the trick.** A fresh model call that hasn't seen any chat gets your own words, the facts of
   each pattern between marks, and orders to refuse what it isn't sure of. No answer for a pattern is no. One sign of a
   trick, or an unclear answer, and nothing is marked.
4. **The rules run again**, with each program checked whole against its signature at that moment.

What is left is marked Safe as your decision, with the purpose in the note and the decision log. *Undo* gives each
back what it had, unless it was decided again.

**Four screens, one window:** your work, choose, approve, done. The approving screen shows each program, its maker and
what it may do before the button that starts the checks. What the rules leave to you is decided in the same window, one at a
time, with the reason beside it. Safe asks for Touch ID for each. It is the decision Patterns always offered, no list
takes part in it, and the assistant can't make it.

**When the second check is optional.** For a list you made yourself, it is yours to turn off: Patterns lets you mark any
selection Safe with no check at all, so this is stricter either way. Once an AI had a hand in the list, as the
assistant's proposal or with *Find More with AI*, it is a must. No model is chosen for you unless you already talk to
one in the assistant, and the window says where your words and the patterns go.

**The assistant only proposes** (`propose_safe`). It names what to look for, and its card opens Pattern Composer. It can't
approve, and it can't propose from a question about a record, because a program wrote that text.

**Limits.**

- Only patterns already seen. A future one is never approved in advance: find again.
- Not in the MCP server: another app's model gets no way to propose.
- The on-device model isn't offered for the second check. It guesses, and a strict check that guesses is worse than none.
- Closing the window stops it, and nothing is marked behind your back.

**Rejected.** *A standing rule for a workload* ("all of CoreSimulator is fine"): it would cover what nobody has seen.
*Touch ID after the second check*: you would be asked a minute after your press. The check only takes off, so
confirming first loses nothing. *The list inside the chat*: too narrow to read 60 patterns before approving them, and
gone for anyone who turned the assistant off.

**Consequences.** A program signed by a real developer that fits the work and does one narrow thing can still get
through. It is then Safe for that one thing. A swap, a story or a new behaviour brings it back, as with any Safe.

**Measured.** Counting 5,000 patterns for 13 kinds of work (14 now) took 39 s in a debug build. One plain search over a pattern's
joined words first made it 1.4 s, off the main thread.
