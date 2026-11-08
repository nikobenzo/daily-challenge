#!/usr/bin/env bash
# Build only. Signing is performed from the enclosing app build, inside-out.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:?Pass a new output path for DailyChallengeWidgets.appex}"
mkdir -p "$DEST/Contents/MacOS"
# macOS extensions must enter through NSExtensionMain, as Xcode app-extension targets do.
# Swift @main alone skips extension bootstrap and crashes before WidgetKit can query descriptors.
xcrun swiftc -O -parse-as-library -application-extension \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -target "$(uname -m)-apple-macosx14.0" \
  "$ROOT/Sources/MacWidgetData/MacWidgetSnapshot.swift" \
  "$ROOT/macOS/DailyChallengeWidgets/DailyChallengeWidgets.swift" \
  -o "$DEST/Contents/MacOS/DailyChallengeWidgets"
# Catch a regression to an ordinary executable before packaging/signing succeeds.
WIDGET_IMPORTS="$(xcrun nm -u "$DEST/Contents/MacOS/DailyChallengeWidgets")"
if [[ "$WIDGET_IMPORTS" != *"_NSExtensionMain"* ]]; then
  echo 'Widget is missing the macOS extension bootstrap entry point.' >&2
  exit 1
fi
python3 - "$ROOT" "$DEST" <<'PY'
import plistlib, sys
from pathlib import Path
root, dest = map(Path, sys.argv[1:])
version = dict(line.split('=', 1) for line in (root / 'VERSION').read_text().splitlines()
               if line.strip() and not line.lstrip().startswith('#'))
info = dict(CFBundleIdentifier='app.daily-challenge.proof.widgets',
            CFBundleName='Daily Challenge Widgets', CFBundleDisplayName='Daily Challenge',
            CFBundleExecutable='DailyChallengeWidgets', CFBundlePackageType='XPC!',
            CFBundleShortVersionString=version['CFBundleShortVersionString'].strip(),
            CFBundleVersion=version['CFBundleVersion'].strip(),
            LSMinimumSystemVersion='14.0',
            NSExtension={'NSExtensionPointIdentifier': 'com.apple.widgetkit-extension'})
with (dest / 'Contents/Info.plist').open('wb') as f: plistlib.dump(info, f)
PY
