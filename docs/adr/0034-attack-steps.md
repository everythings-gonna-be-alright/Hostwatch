# 0034 Attack steps: ATT&CK names, known attacks for Ask AI, what could come next

**Context.** A study of alert correlation (LANCE, IEEE TMLCN 2026) links alerts into attacks and predicts the next step
with a tuned language model and threat reports. Stories already link steps by cause. Its model is trained on Windows
servers, and it publishes no false alarm rate. What carries over: known attacks help more than a bigger model, and a
few candidates are right far more often than one.

**Decision.**
1. **A step carries its ATT&CK technique** (`AttackTechnique.of`, Enterprise v20.1), by its stage, path and command
   line. A stage that doesn't say how (an ordinary connection, a list match) gets none. A missing name is better than a
   wrong one.
2. **34 published Mac attacks are built in** (`KnownAttack`), 2023 to 2026, each with its source and its steps in the
   report's order. Only what the report says and Hostwatch can see. Ask AI gets up to two that share at least three
   techniques with the story, marked as our reference, not as evidence. The app never names a malware family itself.
3. **What could come next is counted** (`NextSteps`): what followed the story's last new technique in those attacks,
   when at least three agree, three at most. It changes no score, severity, rule or hold.

**Measured.** Each attack family left out, then asked for the next step after every step from the second on (150
questions). The reference always names the most common steps not seen yet, with the same number of guesses.

| | Next step named |
|---|---|
| Three guesses, counting what followed | 65% |
| Three guesses, matching whole attacks | 65% |
| Three guesses, the most common steps | 41% |
| **As shipped** (three attacks agree, 1.1 guesses on average) | 43% |
| The most common steps, same number of guesses | 11% |

The first three rows come from the prototype, on a slightly different list (31 attacks, 148 questions). Matching whole
attacks was no better than counting, so it isn't used here. Of the steps named as shipped, 69% came later in the attack.
`WhatCouldComeNext` checks this in the gate.

**Consequences.** The numbers say how alike published attacks are, not how often a real story is one: most stories aren't
attacks, so the card says *Only if this is an attack*. Reports tell steps in their own order, and they were written
down as techniques by hand. New attacks are added by hand, with a source. Nothing new leaves the Mac: the reference goes to Ask AI
with the story, where you send it.
