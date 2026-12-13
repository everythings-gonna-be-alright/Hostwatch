# 0042 Fewer repeat questions

**Context.** The decision log showed questions you answered the same way again and again. curl got Allow Once many
times in an afternoon. Each repository fetched over ssh was its own pattern. Hostwatch's own tests raised about 100
questions a run, and the ones that ran out of time were blocked, which failed the run and left blocks nobody chose.

**Decision.**

1. **Allow for This Session.** The second Allow Once of a pattern, in Protection or the firewall, reads *Allow for This
   Session*. That pattern is then not asked about until Hostwatch quits. Kept in memory only (`SessionAllow`). Any
   block starts the count again. A pattern you decide is judged by that decision first, so Always Block still stops it.
   The firewall never offers it for a connection with no program named.
2. **git fetches per host.** `ssh … git-upload-pack <repo>` (and `git-upload-archive`) is one pattern per host:
   `ssh git@github.com git-upload-pack ‹any repository›` (`GitFetch`). Only when the remote command is the fetch and one
   plain repository path. A push keeps its repository. Your decisions on old per-repository patterns move with the
   key when all of them are Safe (`renamedKey`, ADR 0026).
3. **Test runs go on, unasked.** A program started by Swift's test helper or `xctest`, from Xcode or the Command Line
   Tools (`TestRun`), goes on at once and stays watched, listed in Found. Blocks, dangerous patterns and drop-zone
   launches stop as before. At first it still asked and went on at the time-out, but a run raised dozens of cards
   nobody needed to answer.

**Rejected.** *Allow for This Session as a fifth button*: the card is already full, and the second Allow Once is the
signal. *One decision for everything a test run starts*: it would trust shells, `nc` and `perl` broadly, which
Hostwatch never does. The project isn't in the child's event either. *Fetches and pushes alike*: a push to another
repository on an allowed host is a way out for code.

**Consequences.** A tool you allowed twice runs unasked until you quit Hostwatch. What a test run starts runs unasked,
from any package you test: only its direct children, what they start in turn is asked about as usual. A test helper
placed where Xcode lives needs an administrator. New per-repository patterns made before this stay as they were, unless
decided Safe.
