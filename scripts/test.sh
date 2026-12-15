#!/bin/bash
# Runs every test (Swift Testing: the app, the collector, the MCP server).
# Exit code is non-zero if anything fails. Used by the pre-merge-commit hook.
set -uo pipefail
cd "$(dirname "$0")/.."

# Only part of it:
#   ./scripts/test.sh --only 'FewerPatterns|RuleText'   suites or tests matching a regex (swift test --filter)
#   ./scripts/test.sh --changed                          the suites that mention types declared in files changed
#                                                        since main (plus uncommitted ones); the gate still runs all
#   ./scripts/test.sh --docs                             the docs only: the website pages match their Markdown. The
#                                                        gate runs just this when a merge changes nothing but docs
if [ "${1:-}" = "--docs" ]; then
  echo "== Docs"
  mkdir -p .build
  python3 scripts/build-docs.py >.build/docs-build.log 2>&1 || { cat .build/docs-build.log; echo "TESTS FAILED."; exit 1; }
  # A page carries the day its chapter changed, so one built on the branch yesterday says yesterday. A date alone
  # doesn't make it stale.
  stale=$(git diff --name-only -I '"dateModified"|<lastmod>|class="updated"' -- docs/docs docs/llms.txt docs/llms-full.txt docs/sitemap.xml)
  if [ -n "$stale" ]; then
    echo "The website docs don't match their Markdown. Run python3 scripts/build-docs.py and commit what it writes:"
    echo "$stale"
    echo "TESTS FAILED."
    exit 1
  fi
  echo "The website docs match their Markdown."
  exit 0
fi
if [ "${1:-}" = "--only" ] || [ "${1:-}" = "--changed" ]; then
  if [ "$1" = "--only" ]; then
    filter="${2:?a regex, e.g. --only 'FewerPatterns|RuleText'}"
  else
    changed=$( (git diff --name-only main -- src tests; git diff --name-only -- src tests; git ls-files --others --exclude-standard src tests) | sort -u)
    [ -z "$changed" ] && { echo "nothing changed since main"; exit 0; }
    # Types the changed source files declare, and test files that use them (a changed test file counts as itself).
    # </dev/null: with no file to read, grep would wait for input that never comes (the run hung for ten minutes).
    types=$(grep -hoE '^(struct|enum|final class|class|actor|extension) [A-Z][A-Za-z0-9_]+' $(echo "$changed" | grep '^src/' || true) </dev/null 2>/dev/null \
            | awk '{print $NF}' | sort -u | paste -sd'|' -)
    files=$(echo "$changed" | grep '^tests/' || true)
    [ -n "$types" ] && files="$files $(grep -lE "\b($types)\b" tests/swift/*.swift 2>/dev/null)"
    filter=$(grep -hoE '@Suite(\([^)]*\))? struct [A-Za-z0-9_]+' $files </dev/null 2>/dev/null | awk '{print $NF}' | sort -u | paste -sd'|' -)
    [ -z "$filter" ] && { echo "no test suite mentions the changed types ($changed)"; exit 0; }
    echo "== Suites for the changed files: $(echo "$filter" | tr '|' ' ')"
  fi
  swift test --skip "CollectorLineLoops|PerformanceBudget" --filter "$filter" 2>&1 | grep -E "error:|✘|✔ Test run with|Expectation failed|recorded an issue" | head -40
  exit "${PIPESTATUS[0]}"
fi
# The whole run is also kept in .build/last-gate.log: when a merge is refused, what failed stays readable even if
# the output on screen was cut short.
mkdir -p .build
exec > >(tee .build/last-gate.log) 2>&1
log=$(mktemp -t hostwatch-tests)
status=0

# Tests that measure this process's memory, CPU or disk writes run afterwards, each in a process of its own: in the
# parallel run other tests' work lands in the same measurement, and even one test's leftovers skew the next one's.
alone="CollectorLineLoops|PerformanceBudget|TranscriptMemory|RunningNowMemory"
alone_tests="CollectorLineLoops TranscriptMemory RunningNowMemory PerformanceBudget/appEventPipeline PerformanceBudget/historyWriting PerformanceBudget/collectorEsloggerLoop PerformanceBudget/timeTravelReading"

echo "== Contribution rules"
python3 scripts/check-contribution.py self-test || status=1

echo "== Swift tests"
if swift test --skip "$alone" >"$log" 2>&1; then
  grep -E "^✔ Test run with" "$log"
else
  status=1
  grep -E "error:|✘|Expectation failed|recorded an issue" "$log" | head -40
  grep -qE "✘ Test run with" "$log" || tail -20 "$log"   # build failure: show the end of the log
fi

echo "== Memory and performance budget (each alone)"
# A budget counts CPU time, which grows when the Mac is busy (a release build compiling beside it took
# app.eventPipeline to 87% of its budget). Over budget once, a test runs again: a busy moment passes the second
# time, a real regression costs several times more and fails both.
for t in $alone_tests; do
  if swift test --filter "$t" --no-parallel >"$log" 2>&1; then
    grep -E "^PERF " "$log" || echo "$t: ok"
  elif swift test --filter "$t" --no-parallel >"$log.again" 2>&1; then
    grep -E "^PERF " "$log.again" || true
    echo "$t: over budget once, passed when run again (the Mac was busy)"
  else
    status=1
    grep -E "^PERF |error:|✘|Expectation failed|recorded an issue|↳" "$log.again" | head -12
  fi
  rm -f "$log.again"
done

echo "== Demo build (demo mode compiled in)"
if swift test --build-path .build-demo -Xswiftc -DDEMO --filter DemoData >"$log" 2>&1; then
  grep -E "^✔ Test run with" "$log"
else
  status=1
  grep -E "error:|✘|Expectation failed|recorded an issue" "$log" | head -20
  grep -qE "✘ Test run with" "$log" || tail -20 "$log"
fi

rm -f "$log"
[ $status -eq 0 ] && echo "All tests passed." || echo "TESTS FAILED."
exit $status
