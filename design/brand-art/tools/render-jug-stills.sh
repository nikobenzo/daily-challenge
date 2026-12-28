#!/bin/bash
# Draws the app's 3D jug offscreen, inside the app on an iOS simulator, into PNG files.
#
#   bash design/brand-art/tools/render-jug-stills.sh <plan.json> <output folder>
#
#   DEVICE_ID   the simulator to use (required; `xcrun simctl list devices`). Create your own:
#               xcrun simctl create "iPhone 17 dc-art" "iPhone 17" com.apple.CoreSimulator.SimRuntime.iOS-27-0
#   DERIVED     derived data folder (default DerivedData/brand-art in the checkout; gitignored)
#
# How: JugStillsHarness.swift (beside this script) is appended to an existing test file of the app's
# hosted unit tests, so the Xcode project itself is not touched; the one test it holds is run with
# the plan and the output folder passed through the environment; the test file is then put back as it
# was, whatever happened. Nothing under iOS/ is left changed. The app runs on its Debug fixtures: no
# account, Keychain or network. Needs .env.local at the checkout's root (docs/ios-testflight.md).
set -euo pipefail
[[ $# == 2 ]] || { echo "usage: $0 <plan.json> <output folder>" >&2; exit 2; }
TOOLS="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$TOOLS/../../.." && pwd)"
PLAN="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
: "${DEVICE_ID:?Set DEVICE_ID to a simulator id}"
DERIVED="${DERIVED:-$ROOT/DerivedData/brand-art}"
HOST="$ROOT/iOS/DailyChallengeTests/JugStageTests.swift"
KEPT="$(mktemp -t JugStageTests.swift)"

cp "$HOST" "$KEPT"
restore() { cp "$KEPT" "$HOST"; rm -f "$KEPT"; }
trap restore EXIT
cat "$TOOLS/JugStillsHarness.swift" >> "$HOST"

xcrun simctl boot "$DEVICE_ID" 2>/dev/null || true
xcrun simctl bootstatus "$DEVICE_ID" -b >/dev/null

cd "$ROOT"
xcodebuild build-for-testing -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge -configuration Debug \
  -destination "id=$DEVICE_ID" -derivedDataPath "$DERIVED" -quiet
rm -f "$OUT/report.txt"
# TEST_RUNNER_<NAME> reaches the test as <NAME>. The simulator shares this Mac's files, so the test
# reads the plan and writes the pictures by their paths here.
TEST_RUNNER_JUG_STILLS_PLAN="$PLAN" TEST_RUNNER_JUG_STILLS_OUT="$OUT" \
  xcodebuild test-without-building -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge \
  -destination "id=$DEVICE_ID" -derivedDataPath "$DERIVED" \
  -only-testing:DailyChallengeTests/JugStillsRender 2>&1 | grep -E "error|passed|failed|Test run|recorded an issue|\*\* TEST" || true
[[ -f "$OUT/report.txt" ]] || { echo "No pictures were drawn: see the test's output above." >&2; exit 1; }
echo "Drawn into $OUT:"
cut -f1-5 "$OUT/report.txt"
