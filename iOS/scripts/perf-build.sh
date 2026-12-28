#!/bin/bash
# Builds the iPhone app as TestFlight gets it (Release, optimised) but with the Debug fixtures
# compiled in, so the fixture scenes can be measured at the speed people get. For measuring on a
# simulator only: see docs/ios-performance.md. The archive refuses this flag
# (bundle-configuration.sh), and scripts/ios-archive.sh never sets it.
#
#   bash iOS/scripts/perf-build.sh <simulator id> [derived data folder]
#
# Prints the path of the built app. Install it with `xcrun simctl install <simulator id> <path>`.
set -euo pipefail
cd "$(dirname "$0")/../.."
DEVICE="${1:?Usage: perf-build.sh <simulator id> [derived data folder]}"
DERIVED="${2:-build/dd}"
# Only the app target reads DC_PERF_FIXTURES, so the packages and the widget extension are built
# exactly as in Release.
xcodebuild -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge -configuration Release \
  -destination "id=$DEVICE" -derivedDataPath "$DERIVED" \
  DC_PERF_FIXTURES=DEBUG ONLY_ACTIVE_ARCH=YES build >"$DERIVED.perf-build.log" 2>&1 \
  || { tail -40 "$DERIVED.perf-build.log" >&2; exit 1; }
echo "$PWD/$DERIVED/Build/Products/Release-iphonesimulator/Daily Challenge.app"
