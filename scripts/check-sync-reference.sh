#!/bin/bash
# Shows that Tests/ReferenceCore and Tests/ReferenceSyncKit are the package's code at the
# baseline commit (Tests/ReferenceCore/README.md), and that the two worlds the tests compare are
# driven by the same glue. Prints nothing and exits 0 when they are.
#   scripts/check-sync-reference.sh --write   writes OldWorld.swift again from NewWorld.swift
set -euo pipefail
cd "$(dirname "$0")/.."
BASELINE=c419efb416cffaaf6a66cfcff1d73c4cc5b7de07
status=0
for file in Tests/ReferenceCore/*.swift; do
  diff <(git show "$BASELINE:Sources/ChallengeCore/$(basename "$file")") "$file" || status=1
done
for file in Tests/ReferenceSyncKit/*.swift; do
  diff <(git show "$BASELINE:Sources/ChallengeSyncKit/$(basename "$file")" | sed 's/^import ChallengeCore$/import ReferenceCore/') "$file" || status=1
done
# The glue for the reference is the glue for today's code with the module names changed, less
# the lines marked as today's only (the reference has no step to prepare fetched entries).
old_world() {
  grep -v '// today only$' Tests/SyncEquivalenceTests/NewWorld.swift | sed -e 's/ChallengeCore/ReferenceCore/g' -e 's/ChallengeSyncKit/ReferenceSyncKit/g' \
      -e 's/New\([A-Z]\)/Old\1/g' -e 's/new\([A-Z]\)/old\1/g' -e 's/\.new\([^A-Za-z]\)/.old\1/g' -e 's/\.new$/.old/' \
      -e "s/today's code/the code at c419efb/"
}
if [ "${1:-}" = "--write" ]; then old_world > Tests/SyncEquivalenceTests/OldWorld.swift; fi
diff <(old_world) Tests/SyncEquivalenceTests/OldWorld.swift || status=1
exit $status
