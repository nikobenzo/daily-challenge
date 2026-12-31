# Daily Challenge — Agent Handoff

Updated: 31 December 2026. Project: the owner's clone of this repository.

## Mac 1.3.1 (23): three fixes in Me · 31 December 2026

**Released on 31 December 2026 with the owner's approval.** Mac 1.3.1 (23) is the public Mac
release: tag `v1.3.1`, built from `9270025`, Developer ID signed, notarized and stapled. The
GitHub release holds the zip, its notes and the feed, whose newest item is 1.3.1 (23); the same
three files are in the owner's `releases/` folder. The next upload of either app needs build 24
or higher, and the iPhone's next version cannot be lower than 1.3.1.

The owner's first look at 1.3, on a 1x external display, showed three faults in Me. This
release fixes them and changes nothing else in the app:

- **The mark looked pixelated.** The display was shrinking a 720-pixel picture to 48 itself,
  skipping pixels. Pictures are now shrunk once to the pixels they cover (`SharpPicture` and
  `SharpImage` in `Components.swift`): the mark, the badges and the jug's stills.
  `SharpPictureTests` measures the average and the pixel-for-pixel drawing.
- **The "?" beside Reminders opened nothing**: it was a picture with a tooltip. It is a key now.
- **The Desktop widget's popover pointed at the middle of its row**, not at the "i". Both keys
  now open a tip inside the popup (`Tips.swift`): the box keeps inside the section and a small
  arrow points at the key that was pressed. `TipTests` measures the arrow against the key from
  the pixels, and checks Escape, a second press, scrolling and one tip at a time.

The rules are in [the design system](docs/design-system.md#components). The popup probe can
press a tip's key (`tip-desktop-widget`, `tip-water-reminders`), and its Me screen now has the
Reminders row, on a notification centre that asks and sends nothing.

**Checked for the release.** `swift test` on the released tree: all passed, the interface target
118 tests in 11 suites, the other targets 39, 5, 9, 90 and 99. Apple accepted the notarization
and Gatekeeper accepts the app. An isolated copy of the release build opened its real popup on a
1x display, and the WindowServer's captures show the mark smooth, the live jug on Today, and
each tip with its arrow at its key (`docs/screenshots/real-popup/me-*-tip-*`; the `me-*`
pictures beside them are older and lack the Reminders row). The feed's signature verifies and
its seven older entries are unchanged. After publishing, the public feed and zip matched the
staged files byte for byte, and the hosted `install.sh` installed 1.3.1 (23) into a temporary
folder. The owner's installed 1.3 was not touched.

**Not verified.** A tip's key pressed with a real pointer (the tests and the probe post the
key's action). The tips read by VoiceOver. Me scrolled with a wheel while a tip is open. The
update from 1.3 through Sparkle on an installed copy: the owner has 1.3 installed, and no run
of an update to or from the redesign has been reported.

**Not in this release.** Numbers standing off the middle of their discs in Journey's calendar
were fixed the same afternoon in a side chat (`Numeral`, `NumeralTests`). The owner asked for
this release to carry the three fixes above only, so that work is still uncommitted in the
`mac-toy-direction` worktree and needs a release of its own (build 24 or higher).

**Owner next:** on the installed 1.3, open **Me**, scroll to the version at the foot and click
**Check for updates**; that is the first test of the update itself. Or run
`curl -fsSL https://nikobenzo.github.io/daily-challenge/install.sh | bash`. Then press the "?"
beside Reminders and the Desktop widget row.

## Mac 1.3 (22): a toy on a still stage · 31 December 2026

**Released on 31 December 2026 with the owner's approval.** Mac 1.3 (22) was the public Mac
release until 1.3.1 (23) that evening: tag `v1.3`, built from `ea6fcb3`, Developer ID signed,
notarized and stapled. The owner approved it from pictures of the popup and had not run the
build when it was published.

The Mac popup is redrawn to the [Mac design system](docs/design-system.md): solid keys that sink
when pressed, a still screen around them, colour only for done or next. Only the Mac app target
(`Sources/DailyChallengeProof/`), its tests, four scripts (the build, the popup probe and the two
fixture builds that compile the new `Toy.swift`) and the docs changed. `ChallengeCore`,
`ChallengeSyncKit`, the iPhone app, Android and the server are untouched, so records, sync,
sign-in and the legacy identifiers below are as they were.

What a person now sees ([screens](docs/tracker-interface.md#what-is-built)):

- **Menu bar:** the jug's outline, filled to one of nine levels with the day's water. A click
  throws the popup out of the icon; Escape or a click outside tucks it back.
- **One solid slab** with a tab bar at its foot: **Today**, **Journey**, **Me**. No glass, no
  detached footer. Journey is locked until a challenge exists.
- **Today:** "Day 12 of 75" with the date and the streak's flame, this week as seven days, the
  live 3D jug beside the day's water with the pour key, Undo and a custom pour, a "Next up" line,
  the five goals as round stops, then the extras.
- **Journey:** **Path** (five stages, each day a stop, the jug standing on today), **Calendar**
  (the month, the chosen day, **Edit** and the Activity audit: the old History screen) and
  **Badges**.
- **Me:** the old Account screen, with Quit as a round key at the top and the sync state with
  **Sync now** under it.
- **Day is done:** when the fifth goal is met a scene wipes up over Today with the cheering jug.
- **The jug** is the iPhone's 3D character, ported as `MacJugView`
  ([on the Mac](docs/jug-character.md#on-the-mac)). The colours are the brand's six and the
  pictures are read from the iPhone's asset catalogue at build time ([brand](docs/brand.md)).

Sections below dated before 31 December describe the Mac as it looked then. Where they say
History, read Journey's Calendar; where they say Account, read Me; the sync footer is now the
sync row at the top of Me; the menu-bar drop is now the jug.

**Checked so far.** `swift build` is clean. `scripts/build-proof.sh --adhoc --skip-notarize`
builds the bundle. The [real-popup probe](docs/appearance-verification.md#real-popup-probe)
captured every screen in Light and Dark from the real popup window; this terminal has no Screen
Recording permission, so each picture is the window's own drawing with the live jug laid in from
its own renderer (`"capture": "cacheDisplay+jug"`). The probe measured the popup's throw (scale
0.43 to 1 in about 0.25 s) and its tuck (back to 0.45 with a fade in about 0.2 s); the window's
top edge does not move.

**Checked for the release.** Apple accepted the notarization and Gatekeeper reports "Notarized
Developer ID". A copy signed like the release, with the hardened runtime and the probe's bundle ID,
drew the live jug on Today, Journey and the day-done scene. After publishing, the public feed and
zip matched the staged files byte for byte, and the hosted `install.sh` installed 1.3 (22) into a
temporary folder. The feed's signature for the zip verifies against the key in
the app, and the feed URL, key and bundle ID are those of 1.2.1 (21), so installed copies accept
the update.

**Found by review before release, and fixed.** A finished day pressed on Today's week strip opened
today in Journey's calendar, so a correction made there would have landed on today:
`TrackerView` now keeps the pressed day until Journey has opened (`WeekStripOpenTests`). The
menu-bar jug's drawing handler belonged to the main actor and would have stopped the app if AppKit
drew it from another thread: it is now free of the actor (`MenuBarJugDrawingTests`).

**Tests.** `swift test` on 31 December 2026: all passed with no known issues. The interface
target ran 111 tests in 9 suites; the other targets ran 39, 5, 9, 90 and 99. A run narrowed with
`--filter` to a test that hosts Today can report its tests passed and then end with signal 11:
the process exits while RealityKit is still loading the jug's model. The whole suite ends cleanly.

**Not verified.** WindowServer screenshots or videos of the popup. Reduce Motion and VoiceOver by
a person. macOS 14 at run time, where the jug is its still picture. The update from 1.2.1 through
Sparkle on an installed copy. The jug's
[known gaps against the iPhone](docs/jug-character.md#on-the-mac).

**Pictures.** `docs/screenshots/real-popup/`, `docs/screenshots/onboarding/` and
`docs/assets/mac/` (the README's two Mac pictures) were remade from this branch on 31 December
2026; the October captures of the first two are kept in their `glass-2026-10/`. **Still showing the
October look:** `docs/screenshots/sign-up/`, `time-zone/`, `account-tab/`,
`appearance-fixtures/`, `popup-edges/`, the popup pictures in `mac-customization/` and the
README's `hero.jpg`. The README and the friends guide went to `main` with the release, and the
site's help pages now say Me for the Mac from 1.3 on.

**Owner next:** use it for a day: the motion, Reduce Motion and VoiceOver have not been judged
by a person. The parallel iPhone branch (`ios-toy-direction`)
must be rebased onto `main` before it lands: it edits `HANDOFF.md` and `docs/brand.md` too, and a
new jug model there changes the Mac ([AGENTS.md](AGENTS.md)).

## Mac and iPhone stay separate · 31 December 2026

**Owner decision:** the Mac is the menu bar app with its popup (`app.daily-challenge.proof`, from
GitHub with Sparkle). The iPhone is a standalone app (`app.daily-challenge.ios`, from the App
Store). The iPhone app must not be offered on Macs.

The App Store offered it there by default, and the owner's Mac ended up with the iPhone app where
the menu bar app had been: both bundles are named `Daily Challenge.app`. The owner turned it off in
App Store Connect on 31 December
([where](docs/app-store-listing.md#pricing-and-availability)); the public API has no field for it.
The listing still offered the Mac at the time of writing, so check that "Requires macOS" has gone.

**Mac 1.2.1 (21)**, tag `v1.2.1`, was the public Mac release until 1.3 (22) that afternoon. It has the jug icon, and water alerts
already delivered are cleared when the app starts, when its popup opens and when reminders are
turned off. Before that, macOS showed the last one again at every wake. The rest is 1.2's Mac code
with the shared sync and storage work the iPhone shipped in 1.2. It is signed, notarized and
installed on the owner's Mac, where its first start removed the alert 1.2 had left. All 323 Swift
tests and the sync reference check passed. `site/install.sh` now asks for the iPhone app to be
moved to the Trash instead of failing halfway. Build 22 then went to Mac 1.3.

**Open:** the owner's iPhone still showed the old drop on alerts after updating to 1.2.1 (20). The
shipped icons are all the jug; Apple says a restart is needed before notifications use a new icon
([Apple's reply](https://developer.apple.com/forums/thread/808387)). Alerts less than 90 minutes
apart after opening 1.2.1 would be a separate bug.

## iPhone 1.2.1 (20) · 30 December 2026

**Submitted to App Review at 12:33 GMT.** App Store Connect returned `WAITING_FOR_REVIEW`
for 1.2.1, both sets of six screenshots and the separate 3840 × 1646 product page header.
Release is automatic on approval, with no phased release. 1.2 (19) was live at submission.

Built from `393922e` (tag `testflight-1.2.1-20`). Apple confirmed `VALID` and
`APP_STORE_ELIGIBLE`. The sync reference check, 321 Swift tests, 216 iPhone unit tests and
55 UI tests passed on the Mac and a disposable iPhone 17 simulator running iOS 27.0.
Nine opt-in UI tests were skipped. The [archive checks](docs/ios-testflight.md#build-121-20-for-the-app-store)
passed. Both [galleries](docs/screenshots/app-store/marketing/README.md) were verified in
order and the safe-area crop was checked on Apple's processed header.

Open the update once to apply the [reminder changes](docs/water-reminders.md#iphone).
Me shows the daily maximum. Short intervals rise to 90 minutes and longer ones stay as set.
Opening the app clears old water alerts. The 1.2 notification already said “Water check”.
The signed app has the jug icon. Actual delivery, grouping, cleanup and the icon on a new
banner still need a physical iPhone check. The Mac interval range is unchanged.

## iPhone 1.2 (19) · 29 December 2026

The App Store build of 1.2: the same code as build 18, archived from `b800b52` (tag
`testflight-1.2-19`) with `scripts/ios-archive.sh --app-store`. App Store Connect showed it
`VALID` and `APP_STORE_ELIGIBLE`; build 18 was internal only and can never be submitted. The
redesign and everything since is on `main` on GitHub. The next iPhone upload needs at least 20
in `VERSION`.

**Submitted to App Review on 29 December 2026 at 17:20 GMT:** version 1.2, build 19, with new
[text and screenshots](docs/app-store-listing.md). App Store Connect showed `WAITING_FOR_REVIEW`.
It is released automatically once approved, without a phased release; 1.1 (11) stays live until
then. The site already says **Me** for the iPhone's
Account tab, with a note for people still on 1.1.

## iPhone 1.2 (18) · 29 December 2026

Available to the **Family** internal TestFlight group. App Store Connect showed `VALID` and
`IN_BETA_TESTING`, the build among Family's, and the en-GB "What to Test" note. The uploaded
app came from `58e9a9d` on local branch `app-smooth` (local tag `testflight-1.2-18`), which
holds build 17's branch and everything since; `redesign-soft-3d` was fast-forwarded to that
commit. The public Mac release stays 1.2 (15).

Build 18 adds three things to build 17:

- **A calmer Today.** Its header is the day, the streak and the date. The sync state lives in
  Me; drops, levels and badges are Journey's, with **How progress works** to explain them
  ([Today](docs/ios-today.md), [Journey](docs/ios-journey.md)).
- **The jug's water.** The level is the day's real share of the goal and runs over past it; the
  legs end in the wall of the glass; a jug the phone cannot draw leaves its still picture
  ([the jug](docs/jug-character.md)).
- **Speed.** The history is read from disk once. A sync that brings nothing saves, publishes
  and flushes nothing, and fetched receipt times are read off the main thread. The widgets
  reload only when the history changed, Journey draws again only what changed, and an idling
  jug is not drawn while its screen scrolls. In the simulator, with a history of 785 entries,
  the sync work alone took a tick with its sync from 401 to 186 ms of the main thread, and its
  longest block from 250 to 21 ms ([how it is measured and kept](docs/ios-performance.md)).

No file format, server protocol, conflict rule or migration changed, and a tick or a glass
reaches disk when it did. `ChallengeCore` and `ChallengeSyncKit` changed, and the Mac app
shares them: `swift test` holds today's code beside a frozen copy of the package at `c419efb`
(`Tests/ReferenceCore`, `scripts/check-sync-reference.sh`), but no Mac app was built or
released from this.

On `58e9a9d`: 315 package tests and the reference check passed, as did 216 iPhone unit tests
and 55 UI tests; 9 more UI tests, for captures, widget placement and measuring, need opt-in
and were skipped. The Release archive holds no fixture or probe name and refuses
`DC_PERF_FIXTURES`. An independent review tried to make the sync and storage changes lose,
duplicate, corrupt or fail to send a record and found no way; its tests are in the branch. The
exported IPA is 1.2 (18), its app and widget carry the App Group, and `Configuration.json`,
`Jug.usdz` and `JugClips.bin` are inside.

**Not verified on a real iPhone.** Everything above is the simulator, fixtures and fake
servers. Still to see on a phone ([test guide](docs/ios-testflight.md#testing-12-18)):

- the jug's drawing path, which has never run on a phone: its colours, the frame rates it
  asks for, Low Power Mode, heat and battery ([Still open](docs/jug-character.md#still-open));
- stutter and frame rate while Today and Journey scroll, and the real launch time;
- what a save's flush costs on a phone's disk and what a widget reload costs the app
  ([What a simulator cannot show](docs/ios-performance.md#what-a-simulator-cannot-show));
- sync with the hosted server and real records, and build 17's remaining checks (rendering,
  haptics, notification delivery).

**Open items.**

- With an empty jug, a leg swung far out shows pink through the bowl, in the wave most of all
  (78 square points on Today). Ending it needs the hips moved out of the glass's wall: a
  Blender build and new moves ([Still open](docs/jug-character.md#still-open)).
- On the Mac only, a history that was only read is compared with its file at every sync that
  brings nothing, until the first save: 3.5 ms where the iPhone takes 1.2, in the package's
  benchmark ([Known, and left](docs/ios-performance.md#known-and-left)).
- At an exact tie between two still pictures (2,250 of 4,000 ml) the widget's jug shows the
  lower one and Today's still the higher; Journey always rounds down
  ([The still pictures](docs/jug-character.md#the-still-pictures)).

## iPhone Soft 3D 1.2 (17) · 28 December 2026

Went to the **Family** internal TestFlight group on 28 December; App Store Connect confirmed
`VALID` and `IN_BETA_TESTING`, group membership and the en-GB testing notes. Build 18 follows
it. The uploaded app came from `e1858d8` on local branch `redesign-soft-3d`, based on
`main` at `5471808`.

Build 16 introduced the [RealityKit jug](docs/jug-character.md). Build 17 adds the
[brand and app icon](docs/brand.md), [six welcome scenes](docs/ios-welcome.md),
[Today and Day is done](docs/ios-today.md), [Journey](docs/ios-journey.md) with
[progress and badges](docs/progress-rules.md), and [widgets](docs/ios-widgets-look.md).
Signed-in testers can use **Me → Play the welcome again** without changing records or
reminder settings. Account and server checks still apply. No new migration is needed.

Across the suite and focused reruns, 275 package tests, 145 iPhone unit tests and 45 UI
tests passed. Eight capture-only tests require opt-in. Integration fixed controls that
stayed disabled after leaving Journey and the tab bar covering the last rows. Verified
the distribution-signed app and widget, App Group, configuration, artwork and jug files
in the exported IPA. See the [iPhone test guide](docs/ios-testflight.md) for the remaining
real-device checks, including rendering, haptics, notification delivery and sync.

## Mac 1.2 (15) release preparation (8 November 2026)

The release candidate includes the colour picker and native Today widget fixes from local
builds 12 to 14. All 251 Swift tests pass; the release app and embedded widget are Developer ID
signed, notarized, stapled and Gatekeeper accepted. The minimum remains macOS 14 on Apple silicon,
with the existing Sparkle feed/key and legacy identities. Publication follows the firstmate
land-and-publish gate. See [release validation](docs/mac-customization-and-widget.md#mac-12-15-release-validation-8-november-2026)
and [release steps](docs/releases.md).

## Mac customization and widget (7 November 2026)

Custom glass colour picker with local persistence/reset; Today keeps quick-add available;
Manage extras creates Once / Every day / Weekdays items atomically. A read-only WidgetKit
Today widget ships in small/medium/large sizes, backed only by an atomic presentation
snapshot in the team-prefixed Mac App Group. Legacy history and auth identities are unchanged.
Builds embed/sign the extension; `BUILD_OUTPUT_DIR` supports isolated packaging and the
script refuses to overwrite a running bundle. See [implementation and acceptance](docs/mac-customization-and-widget.md).
At the owner’s explicit request, version 1.1 (12) was Developer ID signed, notarized,
stapled and installed at `/Applications/Daily Challenge.app` on 7 November. The prior
app and local records were backed up under `~/Library/Application Support/DailyChallengeBackups/20261107-143451/`.
The running app shows the new colour controls and the existing signed-in, synced account;
macOS registered the installed widget extension. Actual desktop placement/refresh acceptance
remains unverified. No public release or update feed was published. The custom-goals server migration was applied on 12 October 2026 and Mac 1.1 shipped using it; do not rerun it.

**Colour-picker follow-up:** build **1.1 (13)** was installed as a signed/notarized Mac
copy. The SwiftUI colour well did not open a chooser in the production popup; an explicit
palette button and retained native panel presenter now handle activation, window level and
colour changes. Computer reproduced the original failure, then verified the same click
opens the native App colour window after installation. Reset's programmatic callback is
guarded; all 251 tests pass. See the [fix evidence](docs/mac-customization-and-widget.md#colour-picker-presentation-fix-build-13).

**Native widget follow-up:** installed build **1.1 (14)** corrects the macOS extension
entry point (`_NSExtensionMain`). Build 13 registered but crashed before descriptor discovery,
leaving only From iPhone widgets in the gallery. Computer now verifies all native sizes
under **Today · This Mac**; native snapshots/timelines succeed and the URL resolves to the
installed Mac app. Physical placement/tap was not independently verified; see
[discovery evidence](docs/mac-customization-and-widget.md#native-widget-discovery-fix-build-14).

## Start here: production sync implemented; owner deployment and two-Mac acceptance next

**Implementation update (8 October):** after the merged appearance fix, production challenge sync is implemented with isolated fixture/SDK/PostgreSQL verification. **No hosted migration, real-data access, installation, or actual two-Mac acceptance was performed by the worker.** Read [production sync](docs/production-sync.md) for policies, architecture, and limitations.

### Next task and completion criteria

The owner must follow the [exact hosted migration/install steps](docs/production-sync.md#owner-only-hosted-deployment) and [two-Mac acceptance checklist](docs/production-sync.md#two-actual-macs-owner-acceptance-checklist). Deploy the new migration once, sync the Mac containing the real challenge first, then let the second Mac adopt it. Preserve the existing login, start date, 900 ml plus later entries, and identifiers below. Never reset history to resolve a conflict. No cloud CI is configured.

Appearance backing and the device-local setting remain implemented; [appearance verification](docs/appearance-verification.md) still distinguishes in-process renders from real-popup acceptance. Automated testing must never quit or replace the running app.

## iPhone 1.1 (11) for App Review (13 October)

Apple asked for more information on iOS 1.0 (9) (Guideline 2.1). The answer goes out with **1.1 (11)**, unchanged `VERSION` (build 11 is new for the iPhone app), and a separate demo account. [Review pack](docs/app-review-1.1.md): owner steps (both server updates first, `bash scripts/ios-archive.sh --app-store`, renumber the unreleased App Store version to 1.1), the reply, Notes text (3,026 bytes), a one-take recording shot list and demo account steps. App Store frames in `docs/screenshots/app-store/marketing/` now show personalised goals and repeating extras. Worker verification: tests, `ios-archive.sh --check` and simulators only; nothing uploaded or signed in.

## Mac first launch and welcome window (12 October)

The empty "Daily Challenge Settings" window that every launch showed since the popup moved to its own panel came from the SwiftUI `Settings { EmptyView() }` scene, the app's only scene. The app now starts from `main.swift` with no SwiftUI `App`, so nothing opens a window it did not create. A first-run welcome window (four steps, a menu-bar sketch, confetti when the challenge starts) shows until this Mac is signed in with a challenge, never for existing users or upgraded installs. Diagnosis, decision table, regression script and evidence: [first launch](docs/tracker-interface.md#first-launch). Not released: the owner bumps `VERSION` and publishes as in [releases](docs/releases.md).

## Android app, phase 1 (12 October)

`android/` is a native Kotlin + Jetpack Compose app (`app.dailychallenge.android`, minSdk 29, target/compile SDK 36, Gradle Kotlin DSL with a committed wrapper) with the iPhone app's features: sign in, create account with code confirmation, password reset, setup with time zone (only after a successful server check), Today (rings, jug and pours, extras checklist with carry-over, streak), History (Edit this day), and Account (sync, water reminders as Android notifications, appearance, sign out on this phone, two-step in-app account deletion through `delete_own_account()`). `android/core` is a pure-JVM port of `ChallengeCore`/`ChallengeSyncKit` (rules, store and queue, sync coordinator, auth flow, a hand-written OkHttp Supabase client for full control of the wire) with byte-compatible encoding; `test-vectors/challenge-rules.json` is checked by both `Tests/ChallengeCoreTests/ParityVectorTests.swift` and `ParityVectorTest.kt` (no Swift behaviour changed). Sessions are Keystore-encrypted in no-backup storage; app backup is off. Sync runs on launch, foreground, every 30 s on screen, after edits, on reconnect and via WorkManager. Configuration comes from `.env.local` at build time. No schema, migration, RLS, Mac or iPhone change. **Worker verification used fixtures and fake transports only (Debug `--es fixture <screen>` entry point); no real account, sign-in, sync or deletion, no Play Console, signing or upload.** Build, install, tests, fixtures and the owner acceptance checklist: [Android app](docs/android.md). Screenshots: `docs/screenshots/android/`.

**Android widgets (12 October):** three resizable Jetpack Glance home-screen widgets matching the iPhone set (Water with + the day's glass size, 450 ml unless changed, and − for today's latest pour, Daily requirements rings, Extras checklist), in the app's design system. Taps run in the app process without the session or network: inside `StoreLock` they read the published `widget-account.json` (owner plus opaque generation, refused after sign-out, switch or deletion) and today's stored state at the tap time in the challenge zone, then record existing actions into the normal pending queue; the tracker's edits, setup and sync merge now load the store fresh inside the same lock, so no tap or edit is lost. A recorded tap queues one run of the app's sync worker. Redraws follow commits, sync, session changes and an inexact challenge-zone midnight alarm; no periodic job. Android 12+ follows Light/Dark with the app closed; Android 10 and 11 redraw on theme change while the app runs. Verified on Android 10 and Android 16 emulators with fixtures (`--es widgetFixture`); placing and tapping them on the Redmi, real-account widget sync to the Mac and iPhone, and MIUI battery/autostart behaviour are owner checks ([widgets](docs/android.md#widgets), [checklist](docs/android.md#widgets-real-account-real-phones)). Screenshots: `docs/screenshots/android/widgets/`.

**Google Play preparation (12 October):** release builds are R8-minified and signed with the owner's upload key, read from `~/.gradle/gradle.properties` or the environment (`DC_UPLOAD_*`); Gradle refuses a release without it or with a keystore inside the repository, and `scripts/android-upload-key.sh` creates the key outside the repository. `versionCode` counts Play uploads. WorkManager's unused foreground service and `FOREGROUND_SERVICE` are removed from the manifest. `site/delete-account.html` is the account deletion URL Play requires; the privacy policy covers Android. Listing, Data safety, content rating and reviewer instructions: [Google Play listing drafts](docs/play-store-listing.md); graphics: `docs/assets/play/` (`scripts/render-play-assets.py`); owner order from verified account to closed test (12 testers, 14 days) and production: [Google Play release checklist](docs/play-release.md). **Worker verification used a throwaway key, deleted afterwards; no Play Console access, upload or real upload key.**

## iPhone app, phase 8 (9 October)

**8a:** `ChallengeSyncKit` (SwiftPM library) now holds the Supabase transport, the sync coordinator and `SyncState` (`TrackerModel`), auth (`AuthModel`, taken out of `ProofModel`), the reminder controller, challenge dates and motion clocks; it depends only on `ChallengeCore` and `supabase-swift`. Each app supplies its lifecycle, Keychain names (`SessionStorage`) and wording (`DeviceWording`). The Mac's `ProofModel` is now its account object (kit auth under the unchanged legacy Keychain names, plus the diagnostics journal); identifiers, paths and data are unchanged. Tests: `Tests/ChallengeSyncKitTests/`.

**8b:** `iOS/` is a SwiftUI iPhone app (`app.daily-challenge.ios`, team `L644Y3WX5T`, iOS 26, no Sparkle) with sign-in/create/code confirmation/reset, setup with timezone (only after a successful server check; otherwise the existing challenge is adopted), Today, History (Edit this day), and Account (sync, water reminders, appearance, sign out on this iPhone), using the shared design tokens and components in `Sources/DailyChallengeProof/Shared/`. Sync runs on launch, foreground, while open, after edits and in `BGAppRefreshTask`; reminders queue the remaining slots of today and tomorrow (`ReminderPolicy.queued`) because a suspended app cannot schedule the next one. Phone extras now show a Today checklist/count and slim empty entry point, a shared native Manage extras sheet from Today and Account (add/rename/archive with confirmation, title validation and the 10-open cap), and History ticks gated by Edit this day; activity labels name extras actions. Extras never affect complete days or streaks. Phase 1 A–D passed (183 shared tests, 9 phone unit and 12 UI tests; Light/Dark and accessibility simulator captures); commit evidence is recorded in `plans/ios-widgets.md`; real sync acceptance still requires the existing extras migration. Phase 2 adds coordinated history in `group.app.daily-challenge.ios` through an opt-in fresh-load transaction seam; default Mac paths/callers stay unchanged. Account visibility is invalidated synchronously on session changes; private phone history/queue/device IDs and recovery/celebration files are conservatively copied with originals retained. Missing group access, corruption or differing roots shows recovery rather than empty setup. [Phase 2 evidence](docs/ios-widgets-phase2-evidence.md) distinguishes simulator tests from signed-device/file-protection acceptance. Phase 3 adds three read-only WidgetKit widgets (water small/medium, requirements medium, extras medium/large), challenge-zone midnight timelines, private local entries and fixed Today/Manage extras links. [Phase 3 evidence](docs/ios-widgets-phase3-evidence.md) records capture provenance and remaining placed-widget acceptance. Phase 4 makes them interactive through five extension-only App Intents: + 450 ml, − (today's latest pour; no-op without one), habit and extra ticks, and diet pending ↔ clean (a missed day links to the app, D-W1). Each re-reads today under the shared lock, binds to the opaque account generation/challenge ID (refused after relaunch, switch or sign-out) and records existing actions into the normal pending queue in `group.app.daily-challenge.ios`; the app's foreground/background sync uploads them and reconciles reminders. [Phase 4 evidence](docs/ios-widgets-phase4-evidence.md) includes the offline placed-widget tap test. Phase 5 redraws the widgets in the app's design system (the Today jug, ring gauges with requirement icons, extras checkboxes), adds VoiceOver values, large-text, Increase Contrast and tinted/clear rendering, the read-only privacy-sensitive Lock Screen water ring (`accessoryCircular`, D-W2), the Manage extras field fill fix and an archive scan for credentials in the extension; [Phase 5 evidence](docs/ios-widgets-phase5-evidence.md) separates placed SpringBoard captures, gallery and in-process renders. The owner must register/enable the App Group and associate it with both phone and extension App IDs before signing acceptance. Configuration comes from `.env.local` at build time. **Owner steps:** App ID, App Store Connect record, upload credential, internal "Family" group, then `scripts/ios-archive.sh` per build ([iPhone app](docs/ios-testflight.md)). **Worker verification is iPhone 17 simulator only, on fixtures and fake transports; workers used no App Store Connect access, upload, real device or real account.** TestFlight 0.3.0 (3) is already out (owner upload); the owner reconciles release records when preparing the widget build. Screenshots: `docs/screenshots/ios/`.

**iPhone widgets status (10 October):** worker phases 1–5 are built and simulator-verified; nothing is signed, uploaded or real-device accepted. History, queue and active-account metadata live in App Group `group.app.daily-challenge.ios` under `ChallengeHistory/` (Debug widget fixtures use `WidgetFixtures/`); the extension reads only the published account and never networks. Intent rules: + records a pour of the execution day's stored glass size, 450 ml unless changed (also past the goal); − records `.undoLatestPour` for today's latest pour and is a no-op without one; habit and extra rows reverse the stored completion read inside the lock; diet toggles pending ↔ clean and a missed day opens the app; the day comes from execution time in the challenge zone; every intent is bound to the opaque account generation and challenge ID and is refused after relaunch, switch or sign-out; archived/unknown extras are refused. Widget taps animate through WidgetKit entry changes (jug fill/drain on the app curve, rolling totals, ring fade, extras check; Reduce Motion dissolves); the iOS 27.0 simulator animates no widget entry change at all, so [animation evidence](docs/ios-widgets-animations-evidence.md) is from iOS 26.4 and iOS 27 needs a real-phone check. A widget intent reloads no timeline of its own kind (WidgetKit does that after `perform()`; an extra reload re-rendered the widget under the next tap, which SpringBoard then dropped), only Daily requirements after water ([tap fix evidence](docs/ios-widgets-tap-fix-evidence.md)). Pending owner steps: enable the group on both App IDs, inspect signed entitlements, raise the build number in `VERSION`, upload, then the [real-phone checklist](docs/ios-testflight.md#widget-release-owner-steps-and-real-phone-acceptance) on a disposable account.

## In-app account deletion, iPhone (11 October)

For the free, all-countries iPhone App Store release (App Review Guideline 5.1.1(v)). **Account › Delete account** opens a sheet (step one) explaining that the account and all synced challenge history are permanently deleted from the server for every device, that this iPhone's copy including unsynced changes is removed, and that it can't be undone; **Delete account…** then the **Delete your account permanently?** alert (step two) confirm. Nothing on the phone changes unless the server confirms: offline, a server error or the missing migration leave the account, session, entries and widgets untouched and say so. On success the app signs out locally, unpublishes the App Group account (widgets show signed out and refuse earlier taps) and removes that owner's history, queue, backups and celebration ledger from the App Group and the private pre-group folder; other accounts' files and device-local settings stay. Code: `AccountDeletion.swift` (transport protocol and `SupabaseAccountDeletion`), `AuthModel.deleteAccount(removingLocalData:)`, `TrackerModel.removeLocalData(ownerID:)`, `PhoneSharedStore.removeAccountData(ownerID:)`, `PhoneApp.deleteAccount()`, `DeleteAccountView` in `AccountScreen.swift`.

**Owner step:** apply the additive-where-possible `20261011000100_account_deletion.sql` once, after the extras migration and **before external testing or App Review** ([account deletion](docs/production-sync.md#account-deletion-owner-only-once-before-app-review)). It re-creates the two owner foreign keys with `on delete cascade` and adds `public.delete_own_account()` (security definer, no arguments, `authenticated` only; deletes `auth.users where id = auth.uid()`), so the publishable key suffices on the free plan. Until applied, the button reports "The server needs the account deletion update first" and deletes nothing. Other devices stop syncing and are signed out at their next session refresh, but **their local files remain**; the Mac app's deletion comes later with the Mac App Store. Known limitation: if the reply to a successful deletion is lost and the session ends before a retry, the phone signs out and keeps its unreachable copy until the app is deleted.

Verification (worker): `scripts/test-sync-security.sh` on disposable local PostgreSQL (`supabase/tests/account_deletion_security.sql`: self-deletion with cascades including a pre-existing pour and undo, idempotent retry, anonymous and identity-less refusal, another account untouched, no recreation after deletion, unchanged grants/policies); `swift test` (`AccountDeletionTests`: fake transport flow, offline/unmigrated failure, local-removal failure, intercepted SDK RPC wire); iPhone unit tests (`PhoneAccountDeletionTests`: App Group/private removal, widgets signed out, stale widget taps refused, offline no-op) and UI tests (two-step confirmation, offline failure) on an iPhone 17 / iOS 27.0 simulator; Light/Dark captures `docs/screenshots/ios/delete-account*`. **No hosted migration was applied and no real account, Keychain, device or App Store Connect was used.**

## Custom daily goals and recurring extras: shared rules (12 October)

Phases P1a and P1b of the custom goals plan; the captain took all eleven recommendations (R1 to R11) on 12 October: five fixed slots with renameable activities and reading, a water goal of 1 to 5 L plus a glass size, changes from today, recurring extras without carry-over, readers before editors. **Rules only, no UI:** `ChallengeCore` and the Android core gained `setTarget`, `setWater` and `scheduleExtra`, per-day targets (`Challenge.targets(on:)`, `DailySummary.targets`, the water rule against that day's goal), atomic setup with targets (`ChallengeStore.start(on:timeZone:targets:at:)`), recurring-extra day rules and the cap, backups v4, the reminder planner's per-day goal and new skipped-rows wording on all three clients. Screens still show the standard five, except the iPhone and Android water widgets: + pours the tap day's stored glass size (read inside the lock, never from the drawing) and the jug, totals, Lock Screen ring and spoken value follow that day's goal, unchanged at the defaults. The Mac welcome window names the standard five, which every new user starts with until setup offers targets (P4 updates it). The Activity audit lists the new kinds with neutral text so the apps compile. Rules, wire format and old-client behaviour: [custom daily targets and recurring extras](docs/tracker-interface.md#custom-daily-targets-and-recurring-extras-shared-rules); terms in `CONTEXT.md`.

**Hosted status:** `20261012000100_custom_targets_action_kinds.sql` was applied on 12 October 2026, before Mac 1.1 shipped. Do not rerun it; new deployments apply it once after account deletion and before writing these kinds ([custom goals update](docs/production-sync.md#custom-goals-update-owner-only-once)). Until then such an upload is rejected (`23514`) and holds its batch, with nothing lost.

**Compatibility (proved):** iPhone 1.0, Mac 1.0 and Android phase 1 skip the three kinds and keep syncing (`OldClientCompatibilityTests` feeds a new client's real upload to a frozen copy of the 1.0 decoder); they judge water against 4,000 ml and show standard labels until updated. The avoided designs are pinned by the same tests: a new definition kind would stop their sync on the first tick (`unknownExtra`), and a repeat key inside `defineExtra` would be dropped by their next rename. Out-of-range rows are unreadable to every decoder (skipped, never a merge failure), and the server checks are never stricter than the clients.

Verification (worker): `swift test`, `./gradlew :core:test` and `:app:compileDebugKotlin`, the parity vectors (93 cases) on both ports, and `scripts/test-sync-security.sh` on disposable local PostgreSQL. **No hosted migration was applied; no running app, real account, data or Keychain was touched.** Next: P2 readers per platform, then P3 (owner migration), P4 editors and P5 repeat picker ([roadmap](docs/tracker-interface.md#custom-daily-targets-and-recurring-extras-shared-rules)).

## Custom daily goals and repeating extras on the Mac (12 October)

Phases P2, P4 and P5 on the Mac, built together at the captain's request (branch `fm/dc-goals-mac`, not pushed). Today, History, the jug, the + button and the Activity audit follow each day's targets; setup's **Your daily five** rows open popover editors with the plan's presets and limits (defaults are still one click, writing nothing new); **Account › Daily goals** changes them from today; Manage extras gains the repeat picker and Today's checklist captions repeating extras; the welcome window's steps and celebration name the chosen goals. A server without the custom goals update refuses a goal or schedule upload with a clear message and keeps the batch pending. [Behaviour](docs/tracker-interface.md#custom-daily-goals-and-repeating-extras-on-the-mac), [evidence](docs/mac-custom-goals-evidence.md).

**Hosted status:** the [custom goals update](docs/production-sync.md#custom-goals-update-owner-only-once) was applied on 12 October 2026 and these Mac editors shipped in 1.1. Public text (App Store, README, site, friends guide) still describes the standard five (P6).

## Custom daily goals and repeating extras on the iPhone (12 October)

Phases P2, P4 and P5 on the iPhone (branch `fm/dc-goals-iphone`, on top of the Mac branch, not pushed): the iPhone app, widgets and intents show each day's targets everywhere the standard ones appeared (rings, pills, totals, jug, + glass, VoiceOver, History audit, Daily requirements widget, repeat captions in Today, History and the Extras widget); Setup offers the daily five as rows with editors (one tap still accepts the standard five); **Account › Daily goals** changes targets from today; Manage extras sets how an extra repeats. Gallery descriptions and the pour intent title no longer name 450 ml or 4,000 ml; App Store listing text is P6. It uses the Mac branch's shared pieces (`todayTargets`, `setTargets`, `scheduleExtra`, `addWater()` pouring the day's glass, the jug's goal, the ring label width, `serverNeedsCustomGoalsUpdate`); a refused upload stays saved on the phone, nothing lost. Details: [iPhone daily goals](docs/tracker-interface.md#custom-daily-goals-and-repeating-extras-on-the-iphone); [evidence](docs/ios-custom-goals-evidence.md). Simulator and fixtures only; the hosted custom-goals migration was applied on 12 October 2026.

## Daily checklist extras (9 October)

Roadmap phase 7, Mac only (the iPhone app adopts the same events later). Personal to-dos beside the five requirements; per captain decision D7 they **never count toward a complete day or the streak** (`isComplete`, streaks and milestones ignore them). Today shows a collapsible **Extras** checklist under the rings, with a one-time "All extras done!" celebration through the non-replaying ledger; with no extras that place holds one slim collapsed row, "Extras · Add your own to-dos" (captain, 10 October: most users never found Account › Extras), which drops the add field down inline and cross-fades into the checklist once the first extra exists; History's day card gets an extras pill whose ticks follow the habit correction rules; **Manage extras** (from the Today section header and **Account → Extras**) adds, renames and archives, at most 10 open. Three new `Action` cases, `defineExtra(id:title:)`, `archiveExtra(id:)` and `setExtra(id:completed:)`, sync through the unchanged transport; `Challenge.allExtras`/`extras(asOf:)`/`openExtras(asOf:)` and `DailySummary.extras`/`completedExtras`/`isLate`/`extrasDone`/`extrasTotal` derive the list. [Behaviour, wire format and validation](docs/tracker-interface.md#daily-checklist-extras); views in `ExtrasViews.swift`, model calls in the extras section at the end of `TrackerModel.swift`.

**Carry-over (captain, 11 October):** an extra is no longer shown on every day. It first appears on the day it is added, carries over to each new day while open with a small amber **Late** caption (never a pill; VoiceOver says "late"), and once ticked shows only on its completion day; the 10-extra cap counts open extras. It is derived from the same three events on the Mac, the iPhone and the Extras widgets, with no new action kind, server change or rewrite of stored events; earlier histories render under the new rule. [Day rules](docs/tracker-interface.md#which-days-an-extra-shows); [evidence](docs/extras-carryover-evidence.md) separates real-popup, in-process, simulator and placed-widget captures.

**Decisions (firstmate, 9 October):** (1) the roadmap's "no migration" predates the abuse-limit action-kind allowlist, so the owner applies the additive `20261010000100_extras_action_kinds.sql` once, after abuse limits and **before releasing this build** ([extras update](docs/production-sync.md#extras-update-owner-only-once)); until then an uploaded extras event is rejected and holds its upload batch, with nothing lost. (2) `merge` rejects only extras events for an extra never defined anywhere in the union (and invalid names); archives are order-independent and permanent, and a tick on an archived extra from another Mac is kept, because rejecting it would stop sync for both Macs. This Mac's own edits (`record`) still refuse ticks on archived or undefined extras.

**Legacy compatibility:** clients from before extras cannot decode the new events. Builds that skip unreadable server rows report them as skipped and keep syncing everything else; older builds stop syncing; a local snapshot containing extras cannot be opened by them (nothing is reset); and exports are now **format version 3**, which they refuse as an unsupported version. So every Mac must auto-update before extras are used. Tests: two-Mac define/rename/archive/tick convergence with clock order and archive races, the "extras never change `isComplete`" invariant, merge rejections, cap and title rules, backup v3 round trip and v2 import, the wire format, the celebration ledger, and Light/Dark fixture renders (`docs/screenshots/appearance-fixtures/*extras*`) plus a real-popup capture (`docs/screenshots/real-popup/today-extras-*.png`). **No hosted migration was applied and no running app, real data or Keychain was touched.**

## Visual redesign (9 October)

The Mac's look changed on 31 December 2026 (see [design system](docs/design-system.md), which now describes the new look, and [the section above](#mac-redesign-a-toy-on-a-still-stage--31-december-2026)). This section records the glass sheet it replaced; the app's own status item and panel stay.

Every screen now follows the captain-approved Paper design system: a 420 pt glass sheet with hairline sections, a detached footer capsule, five ring gauges on Today, an icon-only section switcher, icon-first controls with tooltips, and animated (never cut) height changes; History and Account share one height. [Design system](docs/design-system.md) lists the tokens (`Theme.swift`), components, window-height policy and the board ambiguities decided in code. Presentation only: behaviour, sync, auth, reminders, backups, updates and timezone logic are unchanged. Regressions: `productionPopupSurfacesHaveAdaptiveGlass`, `signedOutAuthScreensHaveAdaptiveGlass`, `PopupResizeTests`. **Popup fix (9 October):** on macOS 27 the `MenuBarExtra` window was 298 pt wide, kept stale heights and drew a system backdrop, so the captain saw a cut, banded popup. The popup is now the app's own status item and transparent panel (`PopupWindow.swift`; [decision](docs/design-system.md#menu-bar-icon-and-popup)), with the boards' sheet and footer shadows. `scripts/capture-real-popup.sh` opens and captures the real popup of an isolated copy without a click ([probe](docs/appearance-verification.md#real-popup-probe)); captures of every screen in both appearances and the animated resize traces are in `docs/screenshots/real-popup/`. Remaining captain checks: blur over the real desktop, outside-click/Escape closing, typing, popovers, a second display.

## Per-challenge timezone (9 October)

Each challenge now has an immutable IANA timezone, chosen at setup next to the start date and synced like it; every day boundary, streak, milestone, reminder window, midnight refresh and displayed date follows it instead of a fixed Europe/Jersey. Setup (`TrackerView.setup`, `TimeZonePicker.swift`) defaults to the Mac's zone with a searchable, region-grouped list showing each identifier and its current offset; adopting an existing challenge never shows it. `ChallengeDates.swift` (formerly `JerseyDates.swift`) is the per-challenge display/navigation helper. Europe/Jersey survives only as the default for legacy data: v2 snapshots and server rows without a zone, and version-1 exports (exports are now format 2). A zone-only settings difference is a conflict under the existing rule.

**Owner step:** apply `20261009000100_challenge_time_zone.sql` once before installing this build ([timezone update](docs/production-sync.md#timezone-update-owner-only-once)); the existing row becomes Europe/Jersey. Until then an existing challenge still syncs, and only a new challenge's settings upload shows "the server needs the timezone update". Tests: zone-parameterised boundaries/DST/streaks (Jersey, New York, Sydney, GMT), record/snapshot/backup decoding across versions, zone-only conflicts, non-UK reminder planning, intercepted unmigrated-server SDK requests, and a PostgreSQL seed proving the default on a pre-existing row. Setup renders: `docs/screenshots/time-zone/`. **No hosted migration was applied and no running app, real data or Keychain was touched.** This ships to users only after automatic updates are live (firstmate's sequencing).

## Automatic updates implementation (9 October)

Sparkle 2.10.0 (pinned) gives installed copies daily update checks and in-app installs; **Account › About › Check for updates** checks on demand. `SoftwareUpdates.swift` owns the single `SPUStandardUpdaterController`, activates the Dock-less app before Sparkle shows a window, and leaves later background finds in About ("Version X is available", **Install update**) rather than taking focus. It never starts when Info.plist lacks `SUFeedURL`/`SUPublicEDKey`. `scripts/build-proof.sh` writes those from `.env.local` `SPARKLE_FEED_URL`/`SPARKLE_PUBLIC_ED_KEY` (required unless `--adhoc`), embeds `Sparkle.framework` without the sandbox-only XPC services, strips SwiftPM's build-folder rpaths and signs Sparkle's nested code explicitly before the app. `scripts/release.sh` stages `releases/appcast.xml` plus the version-named zip for upload and uploads nothing. [Owner steps](docs/releases.md); [evidence](docs/update-verification.md).

**Distribution status:** GitHub Releases now hosts the public feed and archives; 1.1 (11) was published on 12 October. Preserve the existing feed and signing key. Copies at 0.2.0 or earlier still need a manual install because they have no updater. The worker used only a throwaway file key and a 127.0.0.1 feed; **no key was added to any keychain, nothing was uploaded except to Apple's notary service, and the running app was not touched.**

## Self sign-up and password reset (8 October)

The signed-out popup (`AuthView.swift`) offers Sign in, Create account and Forgot password, each code step with a 60-second Resend code countdown. `ProofModel` adds `signUp`, `confirmSignUp`, `requestPasswordReset`, `completePasswordReset`, `resendCode` and `changePassword(new:)`, which backs the Account tab's Change password row (inline form, fixture `docs/screenshots/account-tab/account-tab-change-password-*.png`). A nil session after sign-up means "code required". [Owner checklist, SDK mapping and known behaviour](docs/sign-up-setup.md); [friends guide](docs/getting-started-for-friends.md). Tests are intercepted-transport only; **no hosted sign-up, dashboard change or real email send was performed**. Owner acceptance is the checklist's step 6.

## Water reminders implementation (8 October)

Water-only reminders are implemented. See [README usage](docs/DEVELOPMENT.md) and the [scheduling contract, limitations and owner checks](docs/water-reminders.md), including target-day eligibility for midnight slots.

**Native delivery remains unverified:** the isolated ad-hoc fixture on macOS 27.0.1 returned `UNErrorDomain` code 1, including the bounded registered GUI-launch diagnostic. This does not prove signing is the root cause. Firstmate authorized implementation with truthful permission state, not signing/security changes. [Evidence](docs/notification-fixture-verification.md) must be retained in the PR. Owner acceptance: choose one Mac, enable in Account, allow native permission if offered, inspect System Settings > Notifications if denied, then verify actual delivery/completion/undo/sleep/synced completion. Neither fixture tests nor an enabled toggle prove native delivery. No cloud CI.

## Launch at login implementation (8 October)

Account offers opt-in, device-local launch at login using `SMAppService.mainApp`; startup only reads status, never registers. Enabled, approval-required, missing and failed states are surfaced. The login item targets the current bundle location (currently the captain's build folder); moving or rebuilding to another location requires re-toggling from the intended app. Ad-hoc-signed apps may require approval in System Settings > General > Login Items. Do not bypass security/company restrictions. [Fixture evidence and owner acceptance](docs/login-item-verification.md): isolated fixture registration/unregistration passed; no real-app login item was changed and actual login launch remains owner acceptance.

## JSON backup implementation (8 October)

Account → Backups now exports portable version-1 JSON and previews/ confirms same-account, same-challenge ID-based imports. See [user steps and personal-data warning](docs/DEVELOPMENT.md#personal-data-backups). `ChallengeBackup.swift` owns pure encoding/validation/planning; `ChallengeStore` uses the migration recovery-copy mechanism before atomic import and queues new immutable events for normal sync. Re-imports do not duplicate or acknowledge pending entries. Settings are the immutable challenge identity/start date, not device-local preferences; optional diet-rule text remains unimplemented. Empty devices must adopt through sync before import. No cross-account restore or destructive replacement.

Fixture tests cover validation, round trips, undo, derived recalculation, backup-before-apply/failure and normal sync retries. Actual native panels/popup interaction remain owner acceptance; no real files, Keychain or running app were accessed.

## What exists now

The Mac screens below are the redesign released as 1.3 (22). Versions up to 1.2.1 (21) have the October popup: Today with rings, History and Account, and none of Journey's Path and Badges, the week strip, the "Next up" line or the day-done scene.

- **Native SwiftUI menu-bar app**, no normal Dock icon/main window. Running bundle: `build/Daily Challenge.app`, version **0.2.0**. Archive: `build/DailyChallenge.zip`.
- **Setup:** authenticated account, server adoption/preflight, explicit start-date and timezone choice only when no challenge exists, the daily five as rows that can be changed. Setup cannot overwrite an existing challenge.
- **Today:** the day, the date and the streak's flame; this week as seven days; the 3D jug, full at the day's goal, beside the uncapped actual ml count, the pour key (+ 450 ml by default), Undo for the latest active pour and custom positive whole-ml pours; a "Next up" line; the five goals as round stops with reversible workout/walk/Bible marks and the pending/clean/missed diet cycle with direct context-menu selection.
- **Streaks:** the current streak beside the flame on Today, with the best in its tooltip; finished days, best streak, drops, levels and the nine badges plus Comeback in Journey ([progress rules](docs/progress-rules.md), shared with the iPhone). The count of 75-day milestones is no longer shown. Tracking continues beyond 75.
- **Extras:** optional personal to-dos (at most 10 open) that carry over, marked Late, until done, in a collapsible Today checklist whose add field is behind a plus key, corrections in Journey's Calendar and Manage extras; never part of a complete day.
- **Journey:** **Path** (the 75 days as stops in five stages, the jug on today), **Calendar** (monthly Monday-first calendar, day-state discs, explicit **Edit** unlock, immediate selected-day corrections, and the newest-first Activity audit, which scrolls inside the fixed Journey height; selection is not an edit, and selecting another date exits correction mode) and **Badges**.
- **Me:** retained email/password authentication, the sync state with **Sync now**, this Mac's settings, Quit, and separate test-message sync diagnostics behind the wrench key.
- **Motion:** the jug idles, bounces for a glass, cheers for the goal and runs over past it ([on the Mac](docs/jug-character.md#on-the-mac)); the fifth goal brings the day-done scene, once, through the separate device-local celebration ledger, never replayed from open/sync/import. Reduce Motion shows end states. The October [fixture CPU evidence and owner checks](docs/motion-verification.md) are for the flat jug this replaced; no energy measurement is recorded for the new motion.

**Real challenge activity now has its own production queue and sync coordinator.** The sync row at the top of Me shows pending/synced/error state and clock/delivery warnings. Until the owner deploys the schema, existing history remains locally usable with sync errors; an empty device waits for a successful server check before setup. Diagnostic test-message sync remains independent.

### Implementation map

| Location | Role |
| --- | --- |
| `Sources/ChallengeCore/Challenge.swift` | UI/network-independent rules, deterministic event union/undo reconciliation, day summaries, derived streaks/milestones and the extras list |
| `Sources/ChallengeCore/ChallengeStore.swift` | Account-scoped atomic history + pending queue, v1 backup/migration, exact acknowledgment; corrupt files throw rather than reset |
| `Sources/ChallengeCore/ChallengeSync.swift` | Immutable challenge settings/event wire records and injected transport seam |
| `Sources/ChallengeSyncKit/` | Platform-neutral library shared by the Mac and iPhone apps (depends on `ChallengeCore` and `supabase-swift` only); tests in `Tests/ChallengeSyncKitTests/` |
| `Sources/DailyChallengeProof/Shared/` | The Mac's design tokens (`Theme.swift`), the toy's parts (`Toy.swift`) and shared components, and the flat drawn jug kept as a last stand-in (`JugDrawing`, `WaterJugView`). The iPhone app compiles only `TrackerEnvironment.swift` from here and the widgets nothing (`iOS/project.yml`); their tokens and components are `iOS/Shared/Brand/` ([iPhone brand](docs/brand.md)) |
| `iOS/` | The iPhone app: `project.yml` (XcodeGen) and the committed `DailyChallenge.xcodeproj`, sources, unit/UI tests, `scripts/bundle-configuration.sh` and `scripts/capture-screenshots.sh` ([iPhone app](docs/ios-testflight.md)) |
| `android/` | The Android app (`core` JVM library ported from `ChallengeCore`/`ChallengeSyncKit`, `app` Compose UI); parity vectors in `test-vectors/` ([Android app](docs/android.md)) |
| `Sources/ChallengeSyncKit/SupabaseChallengeTransport.swift` | Authenticated insert-ignore batches, owner-scoped paginated reads; proof-style transport |
| `Sources/ChallengeSyncKit/TrackerModel.swift` | Main-actor UI/sync coordinator and `SyncState`, account generations, backoff, setup preflight and truthful status; one active writer |
| `Sources/ChallengeSyncKit/AuthModel.swift` | Supabase email/password auth with emailed codes, Keychain sessions under per-app names (`SessionStorage`), bundled public configuration |
| `Sources/ChallengeSyncKit/WaterReminderController.swift`, `ChallengeDates.swift`, `TrackerMotion.swift`, `DeviceWording.swift` | Reminder reconciliation (each app drives sleep/wake), dates and zone choices in the challenge's zone, finite motion clocks and celebration ledger, per-device wording ("this Mac") |
| `Sources/DailyChallengeProof/Shared/Theme.swift`, `Shared/Toy.swift`, `Shared/SharedComponents.swift`, `Components.swift`, `PopupWindow.swift` | Design-system tokens; keys, stops, the press and the pulse; shared components; the slab and the brand's pictures (`BrandArt`); the status item (the jug, filled with the day's water) and the transparent popup panel with its throw, tuck and animated height ([design system](docs/design-system.md)); `PopupProbe.swift` is the developer-only real-popup probe |
| `Sources/DailyChallengeProof/TrackerView.swift`, `TodayView.swift`, `TimeZonePicker.swift` | Root slab, tab bar (Today, Journey, Me) and setup with its timezone picker; Today's header and streak, week strip, jug and water, "Next up" line and goal stops; visible-window/midnight/wake refresh; dates in the challenge's zone |
| `Sources/DailyChallengeProof/JourneyView.swift`, `HistoryTrackerView.swift`, `ProgressWords.swift` | Journey: the level tube and Path, Badges, and Calendar (`HistoryTrackerView`: the month, the day card, correction unlock, Activity audit); the Mac's copy of the iPhone's words for progress |
| `Sources/DailyChallengeProof/DayDoneView.swift` | The day-done scene and the steps that bring it on (`DayDonePresenter`) |
| `Sources/DailyChallengeProof/JugActor.swift`, `Jug/` | The 3D jug: `MacJugView` and its stage, canvas, water mesh, power and files; `JugDirector.swift`, `JugClips.swift` and `JugWater.swift` are symlinks to the iPhone's files ([on the Mac](docs/jug-character.md#on-the-mac)) |
| `Sources/DailyChallengeProof/Shared/WaterJugView.swift`, `Shared/CompletionEffect.swift`, `PopupVisibility.swift`, `MacPlatform.swift` | The flat jug's finite motion (stand-in and motion fixture only), the "All extras done!" flourish, native visibility gating, the Mac's sync wording and reminder lifecycle |
| `Sources/DailyChallengeProof/ExtrasViews.swift` | Today's Extras section, the Calendar day card's extras key, Manage extras popover and Me's Extras row |
| `Sources/DailyChallengeProof/main.swift`, `DailyChallengeProofApp.swift`, `AuthView.swift` | AppKit entry with no SwiftUI `App` or scene, `AppDelegate` (models, `PopupController`, `MenuBarWater`) and the hidden `AppMenu`; signed-out screens (`ProofView`) and auth steps |
| `Sources/DailyChallengeProof/FirstRun.swift`, `WelcomeWindow.swift`, `WelcomeView.swift`, `Confetti.swift` | First-run decision, welcome window and its finite confetti ([first launch](docs/tracker-interface.md#first-launch)) |
| `Sources/DailyChallengeProof/AccountView.swift`, `AdvancedDiagnosticsView.swift` | The Me tab as settings rows between rules, with Quit and the sync row at the top; the sync row puts `TrackerModel.syncState` in plain words (there is no footer any more); test-message diagnostics unchanged behind the Advanced (wrench) key |
| `Sources/DailyChallengeProof/SoftwareUpdates.swift` | Sparkle updater, Dock-less window activation, the update state in Me's last row |
| `Sources/DailyChallengeProof/ProofModel.swift` | The Mac's account object: `AuthModel` under the legacy Keychain names, plus the proof queue/polling diagnostics; not production challenge sync |
| `Sources/ProbeCore/ProbeJournal.swift` | Durable independent test-message queue, retry IDs, validated remote acknowledgments |
| `supabase/migrations/`, `supabase/tests/` | Proof + production append-only schema and local role/RLS/child-ownership tests |

## Data and identity: preserve these

The user now has **real local records**, not only fixtures.

- Challenge files: `~/Library/Application Support/DailyChallenge/ujyvvyrugenknhjodfhc/challenge-<owner-uuid>.json`.
- Separate proof queues: `~/Library/Application Support/DailyChallengeProof/ujyvvyrugenknhjodfhc/<owner-uuid>.json`. Pending messages must survive.
- Bundle ID **`app.daily-challenge.proof`**, executable/Swift target **`DailyChallengeProof`**, Keychain service **`app.daily-challenge.proof.auth`**, and auth storage key **`daily-challenge-proof-ujyvvyrugenknhjodfhc`** intentionally retain legacy names for continuity. The visible product/bundle filename is now Daily Challenge.
- `build/Daily Challenge Proof.app` and `build/DailyChallengeProof.zip` are older artifacts. Use the new app/archive. Quit older/running versions before reopening; avoid simultaneous writers for the same account.
- Use temporary fixture accounts/directories for testing. Preserve live files; back them up before any future storage migration. Fixing theme must not require resetting setup or deleting data.

## Verification and build

See [appearance verification](docs/appearance-verification.md#automated-verification) for the recorded results and packaging limitation. User acceptance confirms opening and +450 ml twice, not all controls, relaunch durability, or correct themes.

```bash
swift test
bash scripts/test-sync-security.sh
bash scripts/build-proof.sh
bash scripts/capture-real-popup.sh   # after an --adhoc build; isolated copy, see docs/appearance-verification.md
bash scripts/test-first-launch.sh    # after an --adhoc build; no empty window at launch, welcome window states
bash scripts/test-update-fixture.sh --ed-key-file <throwaway key>  # isolated Sparkle probe, see docs/update-verification.md
# Quit the running older app first, then:
open "build/Daily Challenge.app"
```

Optional isolated visual fixtures:

```bash
DAILY_CHALLENGE_SNAPSHOT_DIR=/tmp/daily-challenge-interface-previews \
  swift test --filter nativeTrackerSurfaces
```

After a changed build, refresh the transferable archive if needed:

```bash
ditto -c -k --sequesterRsrc --keepParent "build/Daily Challenge.app" build/DailyChallenge.zip
```

The build script embeds **public** configuration from `.env.local`; standalone `swift run` is not the supported configured launch path. The package uses Swift 6, macOS 14 minimum, pinned `supabase-swift` 2.55.3 and pinned Sparkle 2.10.0.

## Product invariants

- All five daily requirements, always exactly five: **4,000 ml water, 45-minute workout (home/gym), 45-minute walk, clean diet, 10 Bible pages** unless the person changes a target; a target change applies from its day onward and never re-judges earlier days ([custom targets](docs/tracker-interface.md#custom-daily-targets-and-recurring-extras-shared-rules); no editor yet). Non-water activities are self-certified; amounts are display only; no rest-day exemptions or invented food rules.
- Every day is defined by the **challenge's own timezone** (chosen at setup; Europe/Jersey for challenges and data that predate it), including DST, independently of device timezone. Earlier-than-start and future dates cannot be completed. Unrecorded closed tracked dates are missed.
- Incomplete or explicitly missed **today** preserves the consecutive complete run through yesterday until midnight. Add today when complete. Corrections recalculate current/best streaks and valid 75-day milestones from history.
- Each pour has a stable ID; undo references a specific pour, not a mutable total. Keep correction history. Local command retries require the original ID and edit timestamp.
- Local snapshot storage has one serialized writer per account/device. Production ordering is client timestamp → device ID → event ID; server receipt never reorders edits. A >5-minute receipt/client difference warns without dropping edits (offline delay also qualifies). Independent pours union; duplicate undos target one pour. Full immutable event history prevents resurrection.
- Shared settings (start date and timezone) are immutable. Empty devices check the server/adopt before setup; offline new setup waits. Different challenge identities/settings stop sync and preserve both histories. There is no conflict-resolution UI in this increment.

## Backend and outstanding acceptance

Supabase replaced CloudKit because the Apple Developer membership was inactive at the time (it is now active, for Developer ID signing only) and the Macs use different iCloud accounts. Both Macs will use the same app login. Public client configuration lives in `.env.local` (template `.env.example`); no admin key/password is needed by the app.

- Password login works on the first Mac. The 2025 SMTP/OTP attempt failed on an unverified Resend domain; in-app sign-up and password reset by emailed code (8 digits documented; the app accepts 6 to 10) are now implemented over custom SMTP but need the [owner dashboard steps](docs/sign-up-setup.md#owner-only-dashboard-setup). Retain the existing Auth user. Passwords are not persisted; sessions use Keychain.
- Proof table `public.sync_probe_entries`: authenticated owner-only SELECT/INSERT, anonymous denied, client UPDATE/DELETE denied. Local RLS checks and a prior hosted anonymous-denial check passed; an actual uploaded test message was confirmed.
- Both Macs are **Apple Silicon, macOS 27.0.1 (26A434)**. Work policy permits the app. Home-Mac/two-Mac verification was explicitly deferred by the user, not passed.
- Keychain persistence after real relaunch, true offline recovery, all-interface/accessibility acceptance, and real two-Mac reconciliation remain manual/unproven.
- `scripts/build-proof.sh` builds are **Developer ID signed (team `L644Y3WX5T`), hardened runtime, notarized and stapled** by default, read `SIGNING_IDENTITY`/`NOTARY_PROFILE` (default keychain profile `dc-notary`) from the environment or `.env.local`, and refuse to fall back to ad-hoc; `--adhoc` is the explicit local-only path. Shareable builds also require `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_ED_KEY` ([releases](docs/releases.md)). No entitlements are used. [Verification](docs/notarization-verification.md). Preserve security controls. Paid memberships/subscriptions or deployment-policy bypasses require user approval. Keep credentials out of chat/docs; do not request service-role keys or delete Auth users to work around login issues.

## Roadmap and remaining acceptance

Work in separate verifiable increments; do not treat fixture success as owner/device acceptance:

1. **Production challenge sync — implementation complete, acceptance pending:** owner-protected migration, real activity/start-date sync, durable offline queue, idempotent retries, deterministic conflicts/undo, and pending/synced/error state. Version 1 is backed up before migration. Owner-hosted deployment and both actual Macs still need the [checklist](docs/production-sync.md#two-actual-macs-owner-acceptance-checklist).
2. **Settings/reminders/backups:** water reminder and opt-in launch-at-login implementations complete, native reminder delivery and owner checks pending (see above); validated JSON export/import with recovery backup implemented (native panel acceptance pending).
3. **Animation implementation complete; energy/owner acceptance pending:** bounded pour/slosh/undo/spill, non-replaying local daily/75-day celebrations and live Reduce Motion fallback. Fixture CPU measurements are recorded, but final settled-idle comparison is incomplete because the fixture became occluded. See [motion verification](docs/motion-verification.md) for exact numbers, remaining energy validation, and real-popup/VoiceOver/contrast/two-Mac checks. Optional dated diet-rule text is still deferred.
4. **Daily checklist extras — implementation complete; owner migration and acceptance pending:** apply the [extras update](docs/production-sync.md#extras-update-owner-only-once) before releasing, then on two Macs add, rename, archive and tick extras (including one ticked offline on one Mac while archived on the other) and confirm both converge and that no day's completion or streak changes.
5. **iPhone extras and widgets built; owner TestFlight acceptance pending:** all five phases of the [implementation plan](plans/ios-widgets.md) are built (phone extras, coordinated App Group storage, three widgets, App Intents, polish/accessibility and the D-W2 Lock Screen water ring). The owner signs with the group on both App IDs, raises the build number, uploads and runs the [real-phone checklist](docs/ios-testflight.md#widget-release-owner-steps-and-real-phone-acceptance).
6. **Custom daily goals and recurring extras: shared rules built (P1a, P1b), no UI yet:** next P2 (each platform shows the day's targets and recurring extras, writes nothing new), then the owner applies the [custom goals update](docs/production-sync.md#custom-goals-update-owner-only-once) (P3) before P4 editors and P5 repeat picker; public text last (P6). **Mac: P2, P4 and P5 built** ([above](#custom-daily-goals-and-repeating-extras-on-the-mac-12-october)); apply the update before releasing that Mac build.
7. **Mac redesign built on branch `mac-toy-direction`; the owner's approval and release pending:** nothing is committed, notarized or published ([above](#mac-redesign-a-toy-on-a-still-stage--31-december-2026)). Still to do before a release: the owner's look at the real popup, WindowServer captures, Reduce Motion and VoiceOver by a person, a run on macOS 14, a Developer ID build, and fresh public screenshots. Item 3's energy evidence is for the flat jug and does not cover the 3D jug.

For UI/storage details, read [tracker interface](docs/tracker-interface.md) and [local foundation](docs/local-foundation.md). Before sync work, read [sync/storage plan](plans/sync-and-storage.md) and [Supabase instructions](supabase/README.md). Before reminder or distribution work, read the corresponding documents under [the overall plan](PLAN.md). These describe intended scope; this handoff records the latest user report and immediate priority.
