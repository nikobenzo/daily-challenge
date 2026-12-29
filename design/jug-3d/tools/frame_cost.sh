#!/usr/bin/env bash
# What one frame of the jug's own per-frame code costs, compiled the way a release is.
#   tools/frame_cost.sh
# Compiles the app's JugClips.swift, JugWater.swift and JugDirector.swift (they need nothing but
# Foundation and simd) with frame_cost.swift for this Mac, optimised, and runs a busy stretch: idle,
# a glass, the goal's cheer with its overflow, a further glass, a tap, an undo. Prints how often a
# frame asked the heap for memory (it must be never; the tool fails otherwise) and how long a frame
# took. The Debug unit test can only count allocations the size of a table, because unoptimised
# Swift loops allocate by themselves; this is the strict count. The time is this Mac's, not a phone's.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; JUG="$HERE/../../../iOS/DailyChallenge/Jug"
work="$(mktemp -d)"; trap 'rm -r "$work"' EXIT
xcrun --sdk macosx swiftc -O -swift-version 6 -parse-as-library \
  "$JUG/JugClips.swift" "$JUG/JugWater.swift" "$JUG/JugDirector.swift" "$HERE/frame_cost.swift" -o "$work/frame_cost"
"$work/frame_cost" "$JUG/JugClips.bin"
