# The reference

`Tests/ReferenceCore` and `Tests/ReferenceSyncKit` are `Sources/ChallengeCore` and (the part the
sync coordinator needs of) `Sources/ChallengeSyncKit` exactly as they were at commit `c419efb`,
before the sync was made cheaper. `Tests/SyncEquivalenceTests` runs the same histories, server
answers and taps through this copy and through today's code and compares what comes out: the
merged history, the bytes on disk, the requests sent and the state the app is shown.

Do not edit these files. The only difference from `c419efb` is the module name in
`import ChallengeCore`, which reads `import ReferenceCore`. To check:

```bash
bash scripts/check-sync-reference.sh
```

A change to the sync that is meant to change a result needs a new reference: say so in the
commit, copy the files again from the commit that becomes the new baseline, and update the hash
in the script.
