#!/bin/bash
# Owner/developer reproduction on a DISPOSABLE iPhone 17 / iOS 27 simulator only.
# UI is driven solely by SpringBoard XCUITest. No auth/Keychain/network is used.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
: "${WIDGET_SIMULATOR_ID:?Supply the UDID of a disposable iPhone 17 / iOS 27 simulator}"
APPEARANCE="${APPEARANCE:-light}"
# WIDGET_OUT and WIDGET_DERIVED move the pictures and the build products elsewhere (for evidence
# that is not committed); by default the committed set under docs/screenshots is refreshed.
OUT="${WIDGET_OUT:-$ROOT/docs/screenshots/ios/widgets}"
DERIVED="${WIDGET_DERIVED:-$ROOT/.build/widget-capture-derived}"
MODE="${WIDGET_CAPTURE_MODE:-placement}"
case "$MODE" in
  placement) SCHEME=WidgetCapture; METHOD=testPlaceWidgets ;;
  # Phase 4: place three kinds, terminate the app, tap widget controls, relaunch.
  actions) SCHEME=WidgetCapture; METHOD=testWidgetActionsOffline ;;
  gallery) SCHEME=WidgetGalleryCapture; METHOD=testCaptureGalleryOnly ;;
  # Phase 5: optionally place layout a|b (WIDGET_PLACE=1), then relaunch each fixture
  # variant in WIDGET_VARIANTS and capture the placed widgets. Text size and Increase
  # Contrast are simulator settings applied here; WIDGET_HOME_STYLE=tinted|clear is
  # switched through SpringBoard's Customize sheet.
  phase5) SCHEME=WidgetCapture; METHOD=testPhase5Home
    export TEST_RUNNER_WIDGET_LAYOUT="${WIDGET_LAYOUT:-a}" TEST_RUNNER_WIDGET_PLACE="${WIDGET_PLACE:-0}"
    export TEST_RUNNER_WIDGET_VARIANTS="${WIDGET_VARIANTS:-partial}"
    [[ -n "${WIDGET_TAG:-}" ]] && export TEST_RUNNER_WIDGET_TAG="$WIDGET_TAG"
    [[ -n "${WIDGET_HOME_STYLE:-}" ]] && export TEST_RUNNER_WIDGET_HOME_STYLE="$WIDGET_HOME_STYLE"
    # Reuse one placement to check the last variant on several Home Screen backgrounds.
    [[ -n "${WIDGET_EXTRA_STYLES:-}" ]] && export TEST_RUNNER_WIDGET_EXTRA_STYLES="$WIDGET_EXTRA_STYLES"
    xcrun simctl ui "$WIDGET_SIMULATOR_ID" content_size "${CONTENT_SIZE:-large}"
    xcrun simctl ui "$WIDGET_SIMULATOR_ID" increase_contrast "${INCREASE_CONTRAST:-disabled}" ;;
  # Tap mapping: optionally place layout c (Extras large) or d (Extras medium) with Daily
  # requirements (WIDGET_PLACE=1), then tap rows one at a time and rapidly.
  taps) SCHEME=WidgetCapture; METHOD=testWidgetTapMapping
    export TEST_RUNNER_WIDGET_LAYOUT="${WIDGET_LAYOUT:-c}" TEST_RUNNER_WIDGET_PLACE="${WIDGET_PLACE:-0}"
    # WIDGET_RAPID_ROUNDS=n skips the settled taps and measures n rapid rounds, WIDGET_RAPID_GAP_MS apart.
    [[ -n "${WIDGET_RAPID_ROUNDS:-}" ]] && export TEST_RUNNER_WIDGET_RAPID_ROUNDS="$WIDGET_RAPID_ROUNDS"
    [[ -n "${WIDGET_RAPID_GAP_MS:-}" ]] && export TEST_RUNNER_WIDGET_RAPID_GAP_MS="$WIDGET_RAPID_GAP_MS" ;;
  # Phase 5 Lock Screen: add the water ring to the Cover Sheet and capture WIDGET_VARIANTS.
  lock) SCHEME=WidgetCapture; METHOD=testPhase5LockScreen
    export TEST_RUNNER_WIDGET_VARIANTS="${WIDGET_VARIANTS:-partial}" ;;
  # Widget animations: optionally place layout a (WIDGET_PLACE=1), then tap the controls
  # while the simulator screen is recorded to .build/widget-animations-*.mov. REDUCE_MOTION
  # (enabled|disabled) writes the simulator's accessibility preference; SpringBoard is
  # restarted so the extension reads it.
  animations) SCHEME=WidgetCapture; METHOD=testWidgetAnimations
    export TEST_RUNNER_WIDGET_PLACE="${WIDGET_PLACE:-0}"
    xcrun simctl spawn "$WIDGET_SIMULATOR_ID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool \
      "$([[ "${REDUCE_MOTION:-disabled}" == enabled ]] && echo YES || echo NO)"
    xcrun simctl spawn "$WIDGET_SIMULATOR_ID" launchctl kickstart -k system/com.apple.SpringBoard >/dev/null 2>&1 || true
    sleep 5 ;;
  *) echo "Expected WIDGET_CAPTURE_MODE=placement|actions|gallery|phase5|taps|lock|animations" >&2; exit 2 ;;
esac
RESULT="$ROOT/.build/widget-$MODE-$APPEARANCE-$(date +%s).xcresult"
mkdir -p "$OUT"
xcrun simctl ui "$WIDGET_SIMULATOR_ID" appearance "$APPEARANCE"
RECORDER=
if [[ "$MODE" == animations ]]; then
  xcrun simctl io "$WIDGET_SIMULATOR_ID" recordVideo --codec h264 --force "${RESULT%.xcresult}.mov" &
  RECORDER=$!
fi
# Failure is retained as evidence; do not automatically retry placement indefinitely.
xcodebuild test -project iOS/DailyChallenge.xcodeproj -scheme "$SCHEME" \
  -jobs 2 -parallel-testing-enabled NO \
  -destination "platform=iOS Simulator,id=$WIDGET_SIMULATOR_ID" \
  -derivedDataPath "$DERIVED" \
  -only-testing:"DailyChallengeUITests/WidgetPlacementUITests/$METHOD" \
  -collect-test-diagnostics never -resultBundlePath "$RESULT" || result=$?
if [[ -n "$RECORDER" ]]; then kill -INT "$RECORDER"; wait "$RECORDER" || true; echo "Recording: ${RESULT%.xcresult}.mov"; fi
xcrun xcresulttool export attachments --path "$RESULT" --output-path "$RESULT-attachments" >/dev/null
python3 iOS/scripts/export-widget-attachments.py "$RESULT-attachments" "$OUT" "$APPEARANCE"
exit "${result:-0}"
