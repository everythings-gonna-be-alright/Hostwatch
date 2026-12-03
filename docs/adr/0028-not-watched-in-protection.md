# 0028 What isn't watched lives in Protection, on the apps' cards

**Context.** Exclusions were a text list in Settings: one line per program, launch, host or file pattern, hiding it
from everything (the list, patterns, stories, alerts). Protection already had a card per app in Files and Network
(0020, 0021) with Allow and Block, so two places described what happens to one app's activity. And a tool that reads
everywhere, such as a disk usage viewer, could only be excluded whole: its launches, connections and reads of SSH keys
went unseen with its folder listings.

**Decision.**

1. **Two verbs, one home.** Allow and Block decide what an app may do and keep watching. *Not watched* stops
   recording and judging. They stay separate (an Allow never hides anything), but both live in Protection.
2. **A switch on an app's card.** Files: **Watch its file activity**. Network: **Watch its connections**, only on a
   card by path, since a name is chosen by the program. They compile to `files-of:<app>` and `net-of:<app>` lines
   (`NotWatched.cardLines`): links resolved, a Homebrew formula's version folder left out.
3. **Never hidden by a card:** reads in sensitive places (every `SignatureBuilder.sensitive` prefix), the built-in
   protected places and your protected folders, sent as `keep:` lines, and a connection to a threat list's address.
   The collector applies `files-of` with its `keep` lines. It never sees `net-of` as a rule: threat lists are in the
   app, so the app drops those connections after checking them (`ExclusionRules.mutesConnection`).
4. **Your lines keep their meaning and move:** program and `proc:` lines to *Programs not watched* on the Overview's
   Launches card (launches have no app cards), `file:` lines to Files' Global rules, `net:` lines to Network's. The
   text is saved as before (`exclusions`), so nothing migrates. Settings ▸ Exclusions goes.
5. **The right-click menu names a program by its path.** *Don't Watch "curl"* used to add the bare name, which any
   program could borrow.

**Consequences.** One switch handles a noisy scanner without blinding Hostwatch to what matters about it. The cards'
lines are rebuilt whenever a card or a protected place changes and aren't saved with your lines. `/opt/homebrew`
belongs to you, so malware already running as you could place a program under a folder you don't watch (as in 0025).
A program not watched by path still escapes everything, as an exclusion did.
