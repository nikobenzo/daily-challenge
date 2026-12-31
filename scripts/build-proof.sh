#!/usr/bin/env bash
# Builds build/Daily Challenge.app. By default it is Developer ID signed with the
# hardened runtime, notarized, stapled and zipped to build/DailyChallenge.zip for sharing.
#   --adhoc          ad-hoc sign for local development only (never shareable)
#   --skip-notarize  Developer ID sign and verify, but do not notarize or zip
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
ADHOC=0
NOTARIZE=1
for arg in "$@"; do
  case "$arg" in
    --adhoc) ADHOC=1; NOTARIZE=0 ;;
    --skip-notarize) NOTARIZE=0 ;;
    *) echo "Unknown option: $arg (expected --adhoc or --skip-notarize)" >&2; exit 2 ;;
  esac
done
if [[ ! -f .env.local ]]; then
  echo 'Missing .env.local. Copy .env.example and supply the public URL/publishable key.' >&2
  exit 1
fi
# Last KEY= value in .env.local, trimmed and unquoted. The environment takes precedence.
env_local() {
  sed -n "s/^[[:space:]]*$1=//p" .env.local | tail -n 1 |
    sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'\$/\1/"
}
SIGNING_IDENTITY="${SIGNING_IDENTITY:-$(env_local SIGNING_IDENTITY)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-$(env_local NOTARY_PROFILE)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-dc-notary}"
# Sparkle automatic updates: the appcast URL and the EdDSA public key printed by
# Sparkle's generate_keys (docs/releases.md). Both are public values.
SPARKLE_FEED_URL="${SPARKLE_FEED_URL:-$(env_local SPARKLE_FEED_URL)}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-$(env_local SPARKLE_PUBLIC_ED_KEY)}"
if [[ -z "$SPARKLE_FEED_URL" || -z "$SPARKLE_PUBLIC_ED_KEY" ]]; then
  if (( ! ADHOC )); then
    echo 'SPARKLE_FEED_URL and SPARKLE_PUBLIC_ED_KEY must both be set (environment or .env.local);' >&2
    echo 'a shared build without them could never update itself. See docs/releases.md, or pass --adhoc.' >&2
    exit 1
  fi
  echo 'Notice: SPARKLE_FEED_URL or SPARKLE_PUBLIC_ED_KEY is not set; this build has automatic updates turned off.' >&2
  SPARKLE_FEED_URL=''
  SPARKLE_PUBLIC_ED_KEY=''
fi
export SPARKLE_FEED_URL SPARKLE_PUBLIC_ED_KEY
if (( ! ADHOC )); then
  if [[ -z "$SIGNING_IDENTITY" ]]; then
    echo 'No SIGNING_IDENTITY set (environment or .env.local), so this build cannot be shared.' >&2
    echo 'Set SIGNING_IDENTITY="Developer ID Application: <Name> (<TEAMID>)", or pass --adhoc for a local development build.' >&2
    exit 1
  fi
  if ! security find-identity -v -p codesigning | grep -F "\"$SIGNING_IDENTITY\"" >/dev/null; then
    echo "Signing identity not found in the keychain: $SIGNING_IDENTITY" >&2
    echo 'Check `security find-identity -v -p codesigning`, or pass --adhoc for a local development build.' >&2
    exit 1
  fi
fi
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
# Retain the bundle identifier and Keychain service, but give the functional app
# its product name. The running older proof bundle is left untouched.
BUILD_OUTPUT_DIR="${BUILD_OUTPUT_DIR:-$ROOT/build}"
APP="$BUILD_OUTPUT_DIR/Daily Challenge.app"
ZIP="$BUILD_OUTPUT_DIR/DailyChallenge.zip"
# Never remove the bundle of a running user app.
python3 - "$APP" <<'PYGUARD'
import subprocess, sys
from pathlib import Path
executable = str(Path(sys.argv[1]).resolve() / 'Contents/MacOS/DailyChallengeProof')
commands = subprocess.check_output(['ps', '-axo', 'comm='], text=True).splitlines()
if executable in [line.strip() for line in commands]:
    raise SystemExit('This build destination is running. Choose a separate BUILD_OUTPUT_DIR; the app was left untouched.')
PYGUARD
# Start from a clean bundle so no stale signature or stapled ticket survives, and
# never leave a shareable zip that does not match this build.
rm -rf "$APP" "$ZIP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/DailyChallengeProof" "$APP/Contents/MacOS/DailyChallengeProof"
# SwiftPM also records rpaths into its own build folders; a shipped app must only
# find Sparkle in Contents/Frameworks.
otool -l "$APP/Contents/MacOS/DailyChallengeProof" | awk '$1 == "path" && $2 ~ /^\// && $2 !~ /^\/usr\/lib\// { print $2 }' |
  while read -r rpath; do install_name_tool -delete_rpath "$rpath" "$APP/Contents/MacOS/DailyChallengeProof"; done
# ditto keeps the framework's symlinks. The Downloader and Installer XPC services
# are only for sandboxed apps (Sparkle's sandboxing guide), so they are not shipped.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"
# WidgetKit reads only a presentation snapshot in the shared Mac group.
WIDGET="$APP/Contents/PlugIns/DailyChallengeWidgets.appex"
bash "$ROOT/scripts/build-mac-widget.sh" "$WIDGET"
# Pack the committed iconset (regenerate it with scripts/make-app-icon.sh). Never ship without the icon.
if ! iconutil -c icns "$ROOT/Resources/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"; then
  echo 'iconutil failed to pack Resources/AppIcon.iconset; refusing to build a bundle without the app icon.' >&2
  exit 1
fi
# SwiftPM dependencies may contain resource bundles; preserve them next to the executable.
for bundle in "$BIN"/*.bundle; do
  [[ -d "$bundle" ]] || continue
  ditto "$bundle" "$APP/Contents/Resources/$(basename "$bundle")"
done
# The brand's pictures (the mark and the nine badges) come from the iPhone's asset catalogue,
# so the Mac keeps no second copy (BrandArt in Components.swift). Never ship without any of them.
ART="$APP/Contents/Resources/Art"
CATALOG="$ROOT/iOS/Shared/Brand.xcassets"
mkdir -p "$ART"
ART_FILES=("$CATALOG/BrandMark.imageset/mark@3x.png:BrandMark.png")
for badge in 1 3 7 14 21 30 45 60 75; do
  ART_FILES+=("$CATALOG/Badge$badge.imageset/Badge$badge@3x.png:Badge$badge.png")
done
for entry in "${ART_FILES[@]}"; do
  file="${entry%%:*}"
  if [[ ! -s "$file" ]]; then
    echo "Missing or empty brand picture: $file; refusing to build a bundle without its artwork." >&2
    exit 1
  fi
  cp "$file" "$ART/${entry##*:}"
done
# The 3D jug: its model, its moves and the still pictures that stand in for it, light and dark.
# They are kept once, in the iPhone's folders; the Mac reads them from Contents/Resources/Jug
# (Sources/DailyChallengeProof/Jug/MacJugAssets.swift). Never ship without any of them.
JUG="$APP/Contents/Resources/Jug"
mkdir -p "$JUG"
JUG_FILES=("$ROOT/iOS/DailyChallenge/Jug/Jug.usdz" "$ROOT/iOS/DailyChallenge/Jug/JugClips.bin")
for still in JugFill0 JugFill1 JugFill2 JugFill3 JugFill4 JugFill5 JugFill6 JugFill7 JugFill8 \
             JugCheer JugHappy JugHello JugJump JugSleep; do
  for look in '' '-dark'; do
    JUG_FILES+=("$CATALOG/$still.imageset/$still$look@3x.png")
  done
done
for file in "${JUG_FILES[@]}"; do
  if [[ ! -s "$file" ]]; then
    echo "Missing or empty jug file: $file; refusing to build a bundle without its jug." >&2
    exit 1
  fi
  cp "$file" "$JUG/"
done
python3 - "$ROOT" "$APP" <<'PY'
from pathlib import Path
from urllib.parse import urlparse
import base64, json, os, plistlib, sys
root, app = map(Path, sys.argv[1:])
values = dict(line.split('=', 1) for line in (root / '.env.local').read_text().splitlines()
              if line.strip() and not line.lstrip().startswith('#'))
url = values['SUPABASE_URL'].strip()
key = values['SUPABASE_PUBLISHABLE_KEY'].strip()
if not url.startswith('https://') or not key.startswith('sb_publishable_'):
    raise SystemExit('Expected an HTTPS URL and public sb_publishable_ key; never supply an admin key.')
(app / 'Contents/Resources/Configuration.json').write_text(
    json.dumps({'supabaseURL': url, 'publishableKey': key}, indent=2) + '\n')
version = dict(line.split('=', 1) for line in (root / 'VERSION').read_text().splitlines()
               if line.strip() and not line.lstrip().startswith('#'))
version = {name: value.strip() for name, value in version.items()}
for name in ('CFBundleShortVersionString', 'CFBundleVersion'):
    if not version.get(name):
        raise SystemExit(f'VERSION must set {name}.')
info = {
    'CFBundleIdentifier': 'app.daily-challenge.proof',
    'CFBundleName': 'Daily Challenge',
    'CFBundleDisplayName': 'Daily Challenge',
    'CFBundleExecutable': 'DailyChallengeProof',
    'CFBundlePackageType': 'APPL',
    'CFBundleIconFile': 'AppIcon',
    'CFBundleIconName': 'AppIcon',
    'CFBundleShortVersionString': version['CFBundleShortVersionString'],
    'CFBundleVersion': version['CFBundleVersion'],
    'LSMinimumSystemVersion': '14.0',
    'LSUIElement': True,
    'NSHighResolutionCapable': True,
    'CFBundleURLTypes': [{'CFBundleURLName': 'Daily Challenge', 'CFBundleURLSchemes': ['dailychallenge']}],
}
feed, public_key = os.environ['SPARKLE_FEED_URL'], os.environ['SPARKLE_PUBLIC_ED_KEY']
if feed:
    host = urlparse(feed).hostname or ''
    if not feed.startswith('https://') and not (feed.startswith('http://') and host in ('127.0.0.1', 'localhost')):
        raise SystemExit('SPARKLE_FEED_URL must be an https:// URL (http:// is accepted only for 127.0.0.1 testing).')
    try:
        key_bytes = base64.b64decode(public_key, validate=True)
    except ValueError:
        key_bytes = b''
    if len(key_bytes) != 32:
        raise SystemExit('SPARKLE_PUBLIC_ED_KEY must be the base64 public key printed by generate_keys.')
    # Checks daily without asking first; downloading and installing still asks (SUAutomaticallyUpdate defaults to NO).
    info.update({'SUFeedURL': feed, 'SUPublicEDKey': public_key,
                 'SUEnableAutomaticChecks': True, 'SUScheduledCheckInterval': 86400})
with (app / 'Contents/Info.plist').open('wb') as file:
    plistlib.dump(info, file)
PY
# Sparkle's helpers, innermost first, then the framework (never --deep).
SPARKLE_NESTED=("$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE")
if (( ADHOC )); then
  for nested in "${SPARKLE_NESTED[@]}"; do codesign --force --sign - "$nested"; done
  codesign --force --sign - --entitlements "$ROOT/macOS/DailyChallengeWidgets/Widget.entitlements" "$WIDGET"
  codesign --force --sign - --entitlements "$ROOT/macOS/App.entitlements" "$APP"
  codesign --verify --strict --deep "$APP"
  printf '\nBuilt: %s\nLaunch: open "%s"\n' "$APP" "$APP"
  echo '!!! AD-HOC BUILD: for this Mac only, NOT shareable; Gatekeeper blocks it on other Macs. Omit --adhoc to build a notarized copy. !!!' >&2
  exit 0
fi
# Nested code first (Sparkle's helpers and framework, SwiftPM resource bundles), then
# the app itself. The host retains its non-sandboxed model; only the widget is sandboxed.
# Both carry the shared Mac group, with no network entitlement in the widget.
sign() { codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$1"; }
for nested in "${SPARKLE_NESTED[@]}" "$APP"/Contents/Resources/*.bundle; do
  [[ -e "$nested" ]] || continue
  sign "$nested"
done
codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY"   --entitlements "$ROOT/macOS/DailyChallengeWidgets/Widget.entitlements" "$WIDGET"
codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY"   --entitlements "$ROOT/macOS/App.entitlements" "$APP"
codesign --verify --strict --deep --verbose=2 "$APP"
if (( ! NOTARIZE )); then
  printf '\nBuilt (Developer ID signed, NOT notarized; do not share): %s\n' "$APP"
  exit 0
fi
if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null; then
  echo "Notarization credential profile \"$NOTARY_PROFILE\" is missing or invalid." >&2
  echo "Store it once with: xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <id> --team-id <TEAMID>" >&2
  echo 'Or pass --skip-notarize to stop after signing.' >&2
  exit 1
fi
SUBMIT_ZIP="$BUILD_OUTPUT_DIR/DailyChallenge-submit.zip"
rm -f "$SUBMIT_ZIP"
ditto -c -k --keepParent "$APP" "$SUBMIT_ZIP"
SUBMIT_LOG="$(mktemp)"
trap 'rm -f "$SUBMIT_LOG" "$SUBMIT_ZIP"' EXIT
xcrun notarytool submit "$SUBMIT_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$SUBMIT_LOG" || true
SUBMISSION_ID="$(sed -n 's/^[[:space:]]*id: //p' "$SUBMIT_LOG" | head -n 1)"
if ! grep -q '^[[:space:]]*status: Accepted' "$SUBMIT_LOG"; then
  echo 'Notarization was not accepted. Read the log with:' >&2
  echo "  xcrun notarytool log ${SUBMISSION_ID:-<submission-id>} --keychain-profile $NOTARY_PROFILE" >&2
  exit 1
fi
# A zip cannot be stapled; staple the app, then zip the stapled app for sharing.
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
ASSESSMENT="$(spctl --assess --type execute -vv "$APP" 2>&1)" || true
echo "$ASSESSMENT"
if ! grep -q ': accepted' <<<"$ASSESSMENT" || ! grep -q 'source=Notarized Developer ID' <<<"$ASSESSMENT"; then
  echo 'Gatekeeper did not accept the app as Notarized Developer ID; do not share it.' >&2
  exit 1
fi
printf '\nBuilt (Developer ID signed, notarized, stapled): %s\nShare: %s\nLaunch: open "%s"\n' "$APP" "$ZIP" "$APP"
