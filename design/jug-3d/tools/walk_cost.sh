#!/usr/bin/env bash
# What the app costs while the jug is walked through its steps: processor time, work done
# (instructions) and the processor's energy during each step of the walkthrough UI test, and the
# app's memory near the end.
#   tools/walk_cost.sh <simulator id> <derived data> <steps> [water at the start, default 0] [launch arguments]
#   tools/walk_cost.sh "$UDID" .build/jug-derived "wait@4,add@2,add@2,add@2" 3150 "-jug-meter"
# Build for testing first (docs/jug-character.md). The test prints the moment each step ended; the
# kernel's counters for the app are read several times a second (app_counters.swift, see
# app_cost.sh for how to read the figures), and the two are laid over each other. The first step is
# left out: it holds the launch. Every step holds the test's own questions to the app (finding the
# button, reading the jug's value), which cost the app a little; they are the same on every build,
# so compare builds with one another, and neither with a phone.
set -euo pipefail
UDID="$1"; DERIVED="$(cd "$2" && pwd)"; STEPS="$3"; WATER="${4:-0}"; ARGUMENTS="${5:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"; IOS="${JUG_IOS:-$HERE/../../../iOS}"
counters="${TMPDIR:-/tmp}/jug-app-counters-$(cksum < "$HERE/app_counters.swift" | cut -d' ' -f1)"
[ -x "$counters" ] || xcrun --sdk macosx swiftc -O "$HERE/app_counters.swift" -o "$counters" 2>/dev/null
work="$(mktemp -d)"; trap 'touch "$work/stop"; wait 2>/dev/null || true; rm -r "$work"' EXIT
(
  turn=0
  while [ ! -e "$work/stop" ]; do
    pid="$(pgrep -f "CoreSimulator/Devices/$UDID/.*/Daily Challenge.app/Daily Challenge" | head -1 || true)"
    if [ -n "$pid" ]; then
      echo "$(python3 -c 'import time; print("%.3f" % time.time())') $pid $("$counters" "$pid" 2>/dev/null || true)"
    fi
    sleep 0.15
  done
) > "$work/samples" &
(cd "$IOS" && TEST_RUNNER_JUG_WALKTHROUGH="$STEPS" TEST_RUNNER_JUG_FIXTURE_WATER="$WATER" TEST_RUNNER_JUG_ARGUMENTS="$ARGUMENTS" \
  xcodebuild -project DailyChallenge.xcodeproj -scheme DailyChallenge -configuration Debug -destination "id=$UDID" \
  -derivedDataPath "$DERIVED" test-without-building \
  -only-testing:DailyChallengeUITests/JugWalkthroughUITests/testWalkThrough 2>&1 || true) | grep -E "jug walk:|Test Case.*(failed|skipped)" > "$work/steps"
touch "$work/stop"; wait 2>/dev/null || true
python3 - "$work/samples" "$work/steps" <<'PY'
import re, sys

# time, pid, then the counters: processor seconds, of them on fast cores, instructions, cycles, joules, bytes
samples = []
for line in open(sys.argv[1]):
    parts = line.split()
    if len(parts) == 8:
        samples.append((float(parts[0]), parts[1], [float(v) for v in parts[2:]]))

def counted(moment, pid):
    """The app's counters at a moment, between the two readings around it."""
    own = [s for s in samples if s[1] == pid]
    before = [s for s in own if s[0] <= moment]
    after = [s for s in own if s[0] >= moment]
    if not before or not after:
        return None
    a, b = before[-1], after[0]
    part = 0 if b[0] == a[0] else (moment - a[0]) / (b[0] - a[0])
    return [x + (y - x) * part for x, y in zip(a[2], b[2])]

steps = []
for line in open(sys.argv[2]):
    found = re.search(r"jug walk: (\S+) -> (.*), at ([0-9.]+)", line)
    if found:
        steps.append((found.group(1), found.group(2), float(found.group(3))))
    elif "Test Case" in line:
        print(line.strip())
if len(steps) < 2 or not samples:
    sys.exit("The walkthrough printed no steps, or the app was not seen running.")
pid = [s for s in samples if s[0] <= steps[-1][2]][-1][1]

def line(name, a, b, window, note):
    cpu = b[0] - a[0]
    print("%-12s %5.1f%% of one core (%3.0f%% fast cores)  %5.0f M instructions/s  %4.0f mW  over %4.1f s   %s"
          % (name, 100 * cpu / window, 100 * (b[1] - a[1]) / cpu if cpu > 0 else 0, (b[2] - a[2]) / window / 1e6,
             1000 * (b[4] - a[4]) / window, window, note))

first = last = None
for (_, _, start), (name, state, end) in zip(steps, steps[1:]):
    a, b = counted(start, pid), counted(end, pid)
    if a is None or b is None:
        continue
    first, last = first or (start, a), (end, b)
    line(name, a, b, end - start, state)
if first:
    line("all steps", first[1], last[1], last[0] - first[0], "memory %.0f MB" % (last[1][5] / 1e6))
PY
