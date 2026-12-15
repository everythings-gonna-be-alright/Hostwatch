#!/bin/bash
# The app's memory, launched: the demo build on Events, then after a tour of every tab and page, against a budget.
# The unit tests weigh engines and single views. This weighs the whole app, as it starts and as you click around:
# 0.30.0 shipped at 4 GB because nothing did.
#   ./scripts/memory-check.sh            builds the demo first
#   ./scripts/memory-check.sh --no-build uses dist/Hostwatch Demo.app as it is
set -euo pipefail
cd "$(dirname "$0")/.."

LAUNCH_BUDGET_MB=400   # the demo on Events, peak: about 235 MB, and 805 to 940 MB with every page built ahead
TOUR_BUDGET_MB=500     # after visiting every tab and page, peak: 290 to 370 MB, and about 850 MB with every page kept

[ "${1:-}" = "--no-build" ] || DEMO=1 RELEASE=1 ./scripts/build-app.sh >/dev/null
APP="dist/Hostwatch Demo.app"
[ -d "$APP" ] || { echo "memory-check: no $APP" >&2; exit 1; }

# A footprint as Activity Monitor shows it, and its peak, in MB.
footprint_mb() { vmmap --summary "$1" 2>/dev/null | awk -v want="$2" 'index($0, want) == 1 { v=$NF; u=substr(v, length(v)); n=substr(v, 1, length(v)-1); print int(u=="G" ? n*1024 : u=="K" ? n/1024 : n); exit }'; }

status=0
weigh() {   # scene, seconds to wait, budget in MB
  local scene=$1 wait=$2 budget=$3 dir
  dir=$(mktemp -d)
  open -n "$APP" --args --demo "$dir" "$scene"
  sleep "$wait"
  local pid; pid=$(pgrep -f "Hostwatch Demo.app/Contents/MacOS/Hostwatch" | head -1)
  if [ -z "$pid" ]; then echo "memory-check: the demo didn't start" >&2; status=1; return; fi
  local now peak
  now=$(footprint_mb "$pid" "Physical footprint:")
  peak=$(footprint_mb "$pid" "Physical footprint (peak):")
  kill "$pid" 2>/dev/null || true
  rm -rf "$dir"
  if [ "${peak:-0}" -gt "$budget" ]; then
    echo "memory-check: $scene peaked at $peak MB (now $now MB), budget $budget MB"; status=1
  else
    echo "memory-check: $scene $now MB, peak $peak MB (budget $budget MB)"
  fi
  sleep 2
}

weigh events 20 "$LAUNCH_BUDGET_MB"
weigh tour 22 "$TOUR_BUDGET_MB"
exit $status
