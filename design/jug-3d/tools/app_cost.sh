#!/usr/bin/env bash
# What the app costs in a booted simulator over a stretch of time: processor time, the work done
# (instructions), the processor's energy, and memory.
#   tools/app_cost.sh <simulator id> [seconds, default 20] [label]
# A simulator app is an ordinary process of the Mac, so the kernel's own counters for it can be read
# at the start and the end of the window (app_counters.swift, compiled here on first use). Prints one
# line. Read it with care:
# - The share of a core is processor time. A light load runs on slower cores at a lower clock, so
#   less work can show as more time. Instructions a second is the steadier measure of work.
# - Milliwatts are the processor's share for this process, as the kernel bills it; the graphics
#   chip and the screen are not in it.
# - All of it is this Mac drawing through the simulator's bridge to its graphics chip, not a phone.
#   Compare one build with another, not either with a phone.
set -euo pipefail
UDID="$1"; SECONDS_TO_WATCH="${2:-20}"; LABEL="${3:-app}"
HERE="$(cd "$(dirname "$0")" && pwd)"
counters="${TMPDIR:-/tmp}/jug-app-counters-$(cksum < "$HERE/app_counters.swift" | cut -d' ' -f1)"
[ -x "$counters" ] || xcrun --sdk macosx swiftc -O "$HERE/app_counters.swift" -o "$counters" 2>/dev/null
pid="$(pgrep -f "CoreSimulator/Devices/$UDID/.*/Daily Challenge.app/Daily Challenge" | head -1 || true)"
[ -n "$pid" ] || { echo "The app is not running in simulator $UDID" >&2; exit 1; }
before="$("$counters" "$pid")"; started="$(python3 -c 'import time; print(time.time())')"
sleep "$SECONDS_TO_WATCH"
after="$("$counters" "$pid")"; ended="$(python3 -c 'import time; print(time.time())')"
python3 - "$LABEL" "$started" "$ended" $before $after <<'PY'
import sys
label, started, ended = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
a, b = [float(v) for v in sys.argv[4:10]], [float(v) for v in sys.argv[10:16]]
window = ended - started
cpu = b[0] - a[0]
print("%-22s %5.1f%% of one core (%3.0f%% of it on fast cores)  %5.0f M instructions/s  %4.0f mW  memory %3.0f MB  over %2.0f s"
      % (label, 100 * cpu / window, 100 * (b[1] - a[1]) / cpu if cpu > 0 else 0, (b[2] - a[2]) / window / 1e6,
         1000 * (b[4] - a[4]) / window, b[5] / 1e6, window))
PY
