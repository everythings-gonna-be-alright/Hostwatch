# 0052 Decisions go to the journal

**Context.** Patterns are saved as a snapshot and a journal of what changed since. Only counters and new patterns went
to the journal. Any decision, removal or rule rewrote the whole snapshot. With 46,000 patterns that is 47 MB, about ten
times an hour: most of what Hostwatch wrote to disk.

**Decision.** Every change goes to the journal (`PatternFile`).

- **One save is one sealed line:** the patterns changed, the ones removed, and the whole-process rules, combined
  patterns and upgrade notice when any of them changed. A crash leaves all of a save or none of it.
- **Changes note themselves.** Patterns are written only through `TrackedPatterns`, so none can be left out.
- **Lines are numbered and only grow.** Decisions now sit in the journal, so another program could copy an old line
  (Safe) behind a newer one (Block). An older number is ignored.
- **A new snapshot** is written when the journal is as big as the snapshot, when over half the patterns changed at once,
  after a save that failed, and when you delete patterns: they leave the disk, not only the list.
- **Readers open the journal first.** The other way round, it could be folded into a newer snapshot in between, and
  its decisions missed.

**Rejected.**

- *A database (SQLite):* sealing each row or the whole file is more code to trust than one append.
- *Writing the snapshot less often:* a crash would lose your last decisions.

**Consequences.** A decision writes about 1 KB instead of 47 MB, within 10 s as before. Version 0.30.1 and older skip
the new lines: going back to one loses the decisions made since the last snapshot. Putting back an older copy of both
files still works, as before: sealing proves who wrote a file, not when.
