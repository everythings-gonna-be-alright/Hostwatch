# The event pipeline

How an event travels from the kernel to a decision, in six phases. For developers: each card names the code it lives
in. [ARCHITECTURE.md](../ARCHITECTURE.md) is the map of the code, this is the map of the flow.

Each page shows its place among the six phases in the top right corner. One example runs through every page, under
*Follow one event*: a setup script downloads a program to /tmp, runs it, and the program calls home.

The diagrams are drawn by `scripts/draw-pipeline.py`. When the pipeline changes, change the words there, run it, run
`scripts/build-docs.py` (the website's developer docs show them) and commit what both write.

## In plain words

The same flow without code, for the Features page: what happens to every event, and what reaches you.

![How Hostwatch decides](00-how-hostwatch-decides.svg)

## Overview

Every event takes the top lane after it happened. A launch, a file open or a connection that is held also takes the
bottom lane, before macOS lets it happen.

![How an event becomes a decision](01-overview.svg)

## 1. Capture

The root collector reads four kernel sources, drops what you said not to watch, masks secrets and sends one JSON line
per event over a socket only Hostwatch may use. History has its own connection.

![Capture: the collector](02-capture.svg)

## 2. Intake

Control lines (questions, reports, health) go to their owners at once. An event is parsed, filtered and given its
signature: `kind|process|pattern` and a first risk opinion.

![Intake: from a line to a signature](03-intake.svg)

## 3. Pattern

The pattern is the unit of decision. It is created once, counted after, and decided by the strongest source: you, your
rules, an AI, the baseline, automatic.

![Pattern: decided once](04-patterns.svg)

## 4 and 5. Signals and stories

Each event is checked for signs. Signs from one process tree become a story, scored, and fired only when two different
events agree or a malware list is sure.

![Signals and stories](05-stories.svg)

## 6. Act and record

Holds act on the live process, the firewall and protection on the connection or file. A project's limits on its coding
agents come before both. Everything is shown, and kept in
history.

![Act and record](06-act.svg)
