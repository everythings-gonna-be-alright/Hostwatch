# 0049 Questions at a human pace

**Context.** In the burst behind ADR 0048, about 50 file questions came in 11 minutes. Five ran out and were blocked
while the user was answering the ones before them, four of Claude's in one second. A person answers a question in
seconds. macOS gives a held open or launch a few, and each question's clock ran from its arrival, not from when the
person reached it.

**Decision.**

1. **The clock waits while you answer** (`ProtectionMonitor+Pace`). For 30 s after any answer you count as answering.
   Then a question that would run out doesn't:
   - A hold the collector keeps is let go a second before macOS's deadline (`guard_defer`) and paused the old way
     at once, as a late answer is (`collectorLate`).
   - A paused program stays paused.
   - A question waits for `ReactiveEnforcer.longestPause` (180 s) at most. The watchdog and the collector's hold
     limit wait as long.
   - One paused program can carry several questions. It goes on when the last is answered, and a Block stops it
     at once. Another program waiting on one of them takes the question over.
   - A Block pressed while a hold is handed over stops the program when the collector's word comes.
2. **A folder's burst is one answer.** When three or more waiting file questions fall in one of the front question's
   folders, the footer answers them together: *Block All Once*, or *Allow All in Folder* (Always Allow in Folder for
   each program, Touch ID once). Shells, interpreters, downloads and secrets keep their own question.
3. **Your developer tools in a project.** After you let three programs into one folder this session, a question
   there offers *Allow Developer Tools Here*. Until you quit, file opens there by programs that aren't shells,
   interpreters or LOLBins, from temp or Downloads, or downloaded go on without a question. It is kept in memory
   only and decides no pattern.

**Limits.**

- Strict keeps the hold, and it's blocked at macOS's deadline, as you chose there.
- A copy, link or move that names a protected file elsewhere is never let go early: that would make the copy.
- A secret is never let go early: a file in a sensitive place (SSH keys, credentials, browsers), or a project's env
  file or key. Developer tools let into a folder are still asked about it.
- Only what can be paused is let go early. A terminal or another user's program is held to the deadline. One that
  goes on unpaused anyway is logged as *No Answer: Went On*.
- A file let go early has been opened before the pause. Block stops the program, as for any paused question.

**Rejected.**

- *Longer holds:* macOS ends a client that misses its deadline.
- *Stopping the clock while the window is open:* a question nobody is looking at would freeze a program for minutes.
- *A permanent project rule from three answers:* trust in a project needs its own decision (planned separately).

**Consequences.** In Ask, a protected file can now be opened before your answer while you're working through
questions. Without you answering, nothing changes. Questions stop being blocked mid-burst.
