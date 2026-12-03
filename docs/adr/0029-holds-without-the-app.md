# 0029 The holds stay when the app is ended, and Strict fails closed

**Context.** Endpoint Security holds a launch or a protected file's open in the root collector, but the app decides
(ADR 0011, 0018), and the app runs as you. When it was gone, everything went on: the collector let any held request
through, stopped its holding clients, and went idle after 15 seconds. Any process of yours could quit Hostwatch and
then read `~/.ssh` or run anything, even in Strict, and nothing recorded it. A busy app had the same effect on a
smaller scale: after 150 ms of silence a held open went on and the program was paused afterwards, when the file was
already read.

**Decision.**

1. **The collector settles programs you decided.** The app compiles your launch patterns into two lists of program
   paths (`HoldPrograms`): allowed when every pattern for the program is Safe or routine, blocked when every one is
   marked Suspicious or Dangerous. Mixed or new programs, shells, interpreters and tools that run anything, macOS's
   own programs and drop zones stay out. The list is sent again when your patterns change. An allowed program is
   stamped (inode, size, modified time) when it first enters the list. A different file at that path goes to the app
   again, and the app's Allow stamps the new file.
2. **A quit is not an ending.** The app sends `guard_bye` when you quit it. Only then do the holds end with its
   connection, as before. Any other loss (the app killed, crashed, or its connection dropped) keeps the holding
   clients running with the last configuration: Strict blocks what nobody allowed, Ask lets it go on. Your blocks,
   the places' expected programs and the allowed programs apply as usual.
3. **What happened is kept and told.** Every hold decided while the app is away goes into a ring of 200 in the
   collector (`HoldAway`), with the counts of all of them. When the app connects again it receives the ring once. If
   the app's process had ended (not a dropped connection), it posts a notification. Every item goes into the
   Decision Log, marked *Hostwatch wasn't there*.
4. **Strict files wait out silence.** In Strict, a protected file's open is never let go because the app was slow.
   It waits for the app's answer or macOS's deadline, which blocks it. A launch still goes on after 150 ms and is
   paused right after, since a held launch freezes whatever started it.

**Consequences.** Quitting Hostwatch from outside no longer opens protected files or, in Strict, unknown launches.
In Strict without the app, programs you never decided don't start until it is back, by design. The away state lives
in the collector's memory: a restarted collector holds nothing until the app connects and configures it. The app's
own launch is always allowed, so it can come back. Allowing a program by path covers it under every parent, which
matches what the app answers for programs that don't run arbitrary code.
