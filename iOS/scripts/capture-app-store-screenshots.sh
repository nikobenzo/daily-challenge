#!/bin/bash
# Captures the App Store's app screens (6.9-inch class: iPhone 17 Pro Max, 1320 x 2868) from the
# iOS Simulator into docs/screenshots/app-store/raw/. Raw captures only: the frames are composed by
# scripts/render-app-store-marketing.py. The app runs on Debug fixtures (-fixture): invented data, no
# account, Keychain, network or notification permission.
#   DEVICE_ID     simulator UDID (a disposable iPhone 17 Pro Max); otherwise the first one named DEVICE
#   DEVICE        simulator name (default "iPhone 17 Pro Max")
#   APP           an already built Debug simulator app, to skip the build
#   CAPTURE_WAIT  settling seconds after each launch (default 8: the live jug fades in over its still picture)
# The widgets' picture (05-widgets-light.png) comes from iOS/scripts/capture-widgets.sh: see
# docs/app-store-listing.md.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
OUT="$ROOT/docs/screenshots/app-store/raw"
DERIVED="$ROOT/.build/ios-derived"
BUNDLE_ID=app.daily-challenge.ios
udid="${DEVICE_ID:-$(xcrun simctl list devices available -j | python3 -c '
import json, sys
print(next((d["udid"] for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"] == sys.argv[1]), ""))
' "${DEVICE:-iPhone 17 Pro Max}")}"
[[ -n "$udid" ]] || { echo "No available simulator named ${DEVICE:-iPhone 17 Pro Max}" >&2; exit 1; }
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null
if [[ -z "${APP:-}" ]]; then
  xcodebuild -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge -configuration Debug \
    -destination "id=$udid" -derivedDataPath "$DERIVED" build -quiet
  APP="$DERIVED/Build/Products/Debug-iphonesimulator/Daily Challenge.app"
fi
xcrun simctl install "$udid" "$APP"
xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100

mkdir -p "$OUT"
xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" -fixture todayStreak >/dev/null
sleep 6
capture() { # name fixture appearance [extra launch arguments…]
  local png="$OUT/$1-$3.png" fixture="$2" appearance="$3"
  shift 3
  xcrun simctl ui "$udid" appearance "$appearance"
  xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" \
    -fixture "$fixture" -appearance "$appearance" "$@" >/dev/null
  sleep "${CAPTURE_WAIT:-8}"
  xcrun simctl io "$udid" screenshot --type=png "$png" >/dev/null 2>&1
  echo "captured ${png##*/}"
}
capture 01-today todayStreak light -jug-pose Idle:1
capture 02-day-done todayDone light -day-done -day-done-time 2.0 -jug-pose Cheer:1.3
capture 03-journey journeyDay12 light
capture 04-badges journeyDay40 light -fixture-scroll-to journey-badges
# Personalised goals (Gym, Yoga, No sugar, Audiobook, 3,000 ml in 330 ml glasses).
capture 06-today-goals todayGoals dark -jug-pose Idle:1
xcrun simctl ui "$udid" appearance light
xcrun simctl status_bar "$udid" clear
xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
echo "App Store captures: $OUT"
