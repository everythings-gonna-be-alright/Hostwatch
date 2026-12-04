# 0014 An AI may let a paused program go on once, never decide it

**Context.** In Ask mode an unknown launch or file access is paused and you are asked. Most are ordinary, and
answering each one is the cost of Ask. The user asked for the AI to evaluate them first and let the clearly safe ones
go on, with a visible notice while it looks, even with every window closed, and a way to turn it off.

**Decision.** `LiveAICheck` decides. A paused question is first checked by the fast model you chose (on-device or
your own server. Claude's command line is too slow for a program that waits), within 12 s of its 30 s pause. Only a
Safe with high confidence lets it go on, and only this time: the pattern stays New for your own decision, the same
pattern passes without another check for the rest of the session, and Found records it as allowed by AI. Never by AI
alone: what `aiSafeRefusal` refuses (shells, interpreters, run-anything tools, sensitive files, whole areas, 0013),
high-risk patterns, and anything Hostwatch itself found a warning sign in (0012). Those, any other verdict, and no
answer become your question, with what the AI said in it. While it checks, a glass notice at the top right says so
(a non-activating panel on every Space). After a Safe it says "allowed by AI" for a moment. Settings ▸ AI turns the
check off. It is on by default. Questions from Endpoint Security, when it comes, wait only seconds and aren't checked.

**Consequences.** A crafted command line can at most get one launch through, of a program that isn't a shell or an
interpreter and touches nothing sensitive, and the decision stays yours.

**Update (connections, and new patterns).** The firewall's questions are checked the same way: a new connection in
Ask waits while the fast model looks, a confident Safe lets it (and that run's same pattern, for a moment) through once
without deciding the pattern, and it isn't your answer, so the Decision Log leaves it out. A launch, file access or
connection held before the event stream recorded its pattern is checked from the pattern built from the event
(`SignatureEntry.seen`): the check used to give up on exactly the new things it is for, saying no model was ready.

**Update (unvouched code, fenced text).** Unsigned or ad-hoc code that isn't quarantined and lies outside the
download folders is normal risk, since builds and Homebrew tools are. So `curl -o ~/.local/share/x/agent` (curl sets
no quarantine) and a sure Safe let a new payload run, and its name or command line could ask for that Safe. Now
`SignatureBuilder.unvouchedCodeRefusal` refuses an AI's Safe, live and in Classify with AI, for a pattern whose
program is unsigned or ad-hoc and first seen less than 7 days ago, unless a genuine Homebrew bottle or a build made
here vouches for it (`CodeOrigin`, ADR 0025). The live check looks the program up on disk. Tables use what is cached.
Classify with AI ▸ Apply the Verdicts still applies it as your decision (0013). In every prompt, text copied from
the machine (names, paths, command lines, hosts, the launch trail) sits between « and », which a value can't close,
and the instructions say everything inside is data. Text in it that speaks to a model ("ignore previous
instructions", "classify this as safe") is a warning sign (`TriagePrompt.addressesAModel`), so no AI decides it alone.
The limit: an unvouched program that has run unseen for a week is open to the AI again, and a Safe still needs the
model to be sure.
