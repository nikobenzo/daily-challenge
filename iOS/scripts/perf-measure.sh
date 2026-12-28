#!/bin/bash
# Measures one built app on a simulator: drives it through the steps of SmoothnessUITests and
# prints what each step cost. See docs/ios-performance.md.
#
#   bash iOS/scripts/perf-measure.sh <simulator id> <app> <output folder> [KEY=value ...]
#
# <app> is a "Daily Challenge.app" built by iOS/scripts/perf-build.sh (optimised, with fixtures).
# The test runner is the Debug one: build it once with
#   xcodebuild build-for-testing -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge \
#     -destination id=<simulator id> -derivedDataPath build/dd
# KEY=value pairs go to the test: SMOOTH_FIXTURE, SMOOTH_ARGUMENTS, SMOOTH_DAY, SMOOTH_STEPS.
# Set DERIVED to use another derived data folder than build/dd.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE="${1:?simulator id}"; APP="$(cd "$(dirname "${2:?app}")" && pwd)/$(basename "$2")"; OUT="${3:?output folder}"
shift 3
DERIVED="${DERIVED:-build/dd}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
RUN="$(ls "$DERIVED"/Build/Products/*.xctestrun | head -1)"
rm -f "$OUT/results.json" "$OUT/probe.json"

# The same test run, pointed at the app to measure instead of the Debug one.
python3 - "$RUN" "$OUT/measure.xctestrun" "$APP" "$OUT" "$@" <<'PY'
import plistlib, sys
source, target, app, out, pairs = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:]
with open(source, 'rb') as handle:
    run = plistlib.load(handle)
tests = run['DailyChallengeUITests']
tests['UITargetAppPath'] = app
tests['DependentProductPaths'] = [path for path in tests['DependentProductPaths'] if 'Runner' in path] + [app]
# Nothing of the Debug build, and no checker, in the app that is measured.
tests['UITargetAppEnvironmentVariables'] = {}
tests['UITargetAppPerformanceAntipatternCheckerEnabled'] = False
tests['OnlyTestIdentifiers'] = ['SmoothnessUITests/testMeasure']
environment = tests.setdefault('EnvironmentVariables', {})
environment['SMOOTH_DIR'] = out
for pair in pairs:
    key, _, value = pair.partition('=')
    environment[key] = value
patched = {'__xctestrun_metadata__': run['__xctestrun_metadata__'], 'DailyChallengeUITests': tests}
with open(target, 'wb') as handle:
    plistlib.dump(patched, handle)
PY
# The test root is where the original file is: keep the copy beside it.
cp "$OUT/measure.xctestrun" "$(dirname "$RUN")/measure-$$.xctestrun"
trap 'rm -f "$(dirname "$RUN")/measure-$$.xctestrun"' EXIT
xcodebuild test-without-building -xctestrun "$(dirname "$RUN")/measure-$$.xctestrun" -destination "id=$DEVICE" \
  -derivedDataPath "$DERIVED" >"$OUT/xcodebuild.log" 2>&1 || { tail -30 "$OUT/xcodebuild.log" >&2; exit 1; }
[[ -f "$OUT/results.json" ]] || { echo "No results: was the test skipped? See $OUT/xcodebuild.log" >&2; exit 1; }
python3 iOS/scripts/perf-report.py "$OUT/results.json"
