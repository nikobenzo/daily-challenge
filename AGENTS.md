# Project agent memory

- Read `HANDOFF.md` for current acceptance and roadmap boundaries; `CONTEXT.md` defines challenge terminology.
- Read `docs/DEVELOPMENT.md` (the former README) for build, status and owner-step details; `README.md` is the public overview.
- Real records exist. Tests must inject temporary directories/accounts and avoid production Keychain; see fixture initializers and `Tests/TrackerInterfaceTests/`. Preserve the legacy identity identifiers documented in `HANDOFF.md`.
- For sync/storage work, read `docs/production-sync.md` for migration and conflict policies. Hosted migrations are owner-only; verify RLS with `scripts/test-sync-security.sh` on disposable local PostgreSQL.
- For appearance work, read `docs/appearance-verification.md`: isolated renders with a test-added backing can hide defects in the real popup. Use the production root regression and distinguish in-process renders from real-popup acceptance.
- For iPhone screens and widgets, read `docs/brand.md`: they use the `Brand` layer in `iOS/Shared/Brand/`, never the Mac's `Theme`; `docs/design-system.md` describes the Mac only.
- The Mac borrows from the iPhone's folders: `Sources/DailyChallengeProof/Jug/` symlinks `JugDirector`, `JugClips` and `JugWater` from `iOS/DailyChallenge/Jug/`, and `scripts/build-proof.sh` copies the jug's model and the brand pictures from `iOS/`. Changing or renaming those on the iPhone side changes the Mac: run `swift build` and the Mac tests too.
- For iPhone speed work, read `docs/ios-performance.md`: measure on the optimised fixture build, count rather than time, and keep its rules (bodies run only on a visible change, the history is read once, saving is never delayed).
- `scripts/build-proof.sh` needs local public configuration. A placeholder configuration validates packaging only, not a usable authenticated app. Never replace a running user app as part of automated testing.

## Maintaining this file

Keep this file for knowledge useful to almost every future agent session in this project.
Do not repeat what the codebase already shows; point to the authoritative file or command instead.
Prefer rewriting or pruning existing entries over appending new ones.
When updating this file, preserve this bar for all agents and keep entries concise.
