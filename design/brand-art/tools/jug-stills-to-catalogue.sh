#!/bin/bash
# Scales the jug stills in design/brand-art/jug into the app's shared asset catalogue.
#
#   bash design/brand-art/tools/jug-stills-to-catalogue.sh
#
# Each still (960 x 1240) becomes the catalogue's one picture per look, 604 x 780 at 3x, with macOS's
# own `sips`: jug-fill-4.png -> JugFill4.imageset/JugFill4@3x.png, jug-fill-4-dark.png ->
# JugFill4-dark@3x.png, and so on for Hello, Cheer, Jump, Happy and Sleep. The image sets and their
# Contents.json are already there; only the pictures are replaced. Run it after jug_stills.py finish.
set -euo pipefail
TOOLS="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$TOOLS/../../.." && pwd)"
FROM="$ROOT/design/brand-art/jug"
TO="$ROOT/iOS/Shared/Brand.xcassets"
count=0
for still in "$FROM"/jug-*.png; do
  name="$(basename "$still" .png)"          # jug-fill-4-dark
  look=""
  if [[ "$name" == *-dark ]]; then look="-dark"; name="${name%-dark}"; fi
  set="Jug"
  IFS='-' read -ra words <<< "${name#jug-}"  # fill 4
  for word in "${words[@]}"; do set+="$(tr '[:lower:]' '[:upper:]' <<< "${word:0:1}")${word:1}"; done
  [[ -d "$TO/$set.imageset" ]] || { echo "No image set $set in $TO" >&2; exit 1; }
  sips -z 780 604 "$still" --out "$TO/$set.imageset/$set$look@3x.png" >/dev/null
  count=$((count + 1))
done
echo "$count pictures written into $TO"
