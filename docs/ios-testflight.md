# iPhone app: build, TestFlight and owner steps

The iPhone app (`iOS/`) shares the challenge rules (`ChallengeCore`) and the auth, sync and
reminder code (`ChallengeSyncKit`) with the Mac app, so both clients read and write the same
events. Family members get it through **TestFlight internal testing**, not the App Store.

## Build 1.2.1 (20) for the App Store

Built from `393922e` (tag `testflight-1.2.1-20`) with `bash scripts/ios-archive.sh --app-store`.
The [reminder changes](water-reminders.md#iphone) take effect when you first open the update.
Check **Me → Water reminders** for the interval and daily maximum. With the default hours of
09:00 to 21:00 and an interval of 90 minutes, the maximum is nine. Check delivery and the
jug icon on a physical iPhone using [step 5](#owner-acceptance-checklist-on-a-real-iphone).

The release archive passed `--check`. Both distribution signatures and provisioning profiles
authorise the App Group. The signed app contains the production configuration, walking jug
icon and new reminder queue. The [handoff](../HANDOFF.md) records submission status.

## Build 1.2 (19), for the App Store

The same code as build 18, archived from `b800b52` (tag `testflight-1.2-19`) with `--app-store`,
so App Store Connect lists it as App Store eligible. It is on `main` on GitHub, as everything is
from now on. What to test is the list for build 18 below; **Me** shows 1.2 (19).

## Testing 1.2 (18)

Check the version at the bottom of **Me**: 1.2 (18), built from `58e9a9d` (local tag
`testflight-1.2-18`). It has run in the simulator only. What is new:

- **Today is calmer.** Its header is the day, the streak and the date. The sync state is in
  **Me**; drops, levels and badges are in **Journey**, where **?** opens **How progress works**
  ([Today](ios-today.md), [Journey](ios-journey.md)).
- **The jug shows the real water level** and spills when the goal is passed
  ([the jug](jug-character.md)).
- **The app should open faster and scroll and respond more smoothly**
  ([how that is measured and kept](ios-performance.md)).

On a real iPhone, please check:

1. A minute of scrolling Today, and one of Journey: any stutter, and a jug that jumps when the
   page comes to rest (while the page moves an idling jug is not drawn; it goes on where it
   stopped).
2. The jug at empty, half, the goal and past it, in Light and Dark; a tap, which makes it wave;
   Low Power Mode switched on and off while Today shows; heat and battery after a few minutes.
   If the phone cannot draw the jug, a still picture stands in its place: say so if you see
   one. The full list is under [Still open](jug-character.md#still-open).
3. A tick and a glass reach the Mac within a minute. In Airplane mode they are still there
   after quitting and opening the app, and go up when the network is back (steps 2 and 3 of
   the [owner checklist](#owner-acceptance-checklist-on-a-real-iphone)).
4. In **Me**, "Synced at …" stands still through a tick. Today says nothing about sync unless
   two attempts in a row failed or the iPhone's clock looks ahead.
5. With the app left open over midnight, Today moves to the new day by itself.
6. A tick or a glass in the app shows in the widgets, and one made in a widget shows in the app.

Known in this build: with an empty jug, a leg swung far out (the wave) shows pink through the
bowl; and at an exact tie between two still pictures (2,250 of 4,000 ml) the widget's jug
shows the lower one where Today's still shows the higher.

### Soft 3D, since 1.2 (17)

If you are already signed in, open
**Me → Play the welcome again** to see [all six scenes](ios-welcome.md). Pours and choices
in replay leave your history, goals and reminders unchanged. A new user sees the welcome
before signing in. An existing account keeps its challenge.

On [Today](ios-today.md), check the jug, pour and undo controls, five goals and completion
animation. [Journey](ios-journey.md) includes the calendar and corrections alongside the
path, weekly recap and badges. Check the [widgets](ios-widgets-look.md) on the Home Screen
in Light, Dark, Tinted and Clear. Screenshots from earlier releases show the previous design.

## App identity and configuration

- Bundle identifier `app.daily-challenge.ios`, team `L644Y3WX5T`, automatic signing.
- Deployment target iOS 26. Sparkle is not linked (the Mac target alone depends on it).
- **Privacy manifests:** `iOS/DailyChallenge/PrivacyInfo.xcprivacy` and `iOS/DailyChallengeWidgets/PrivacyInfo.xcprivacy`
  are bundle resources of the app and the widget extension. Neither tracks or lists tracking domains. Both declare the
  `UserDefaults` required-reason API with reason `CA92.1` (the app's own settings; the extension links the reminder
  code that reads them). No other required-reason category is used by the app, the extension, `ChallengeCore`,
  `ChallengeSyncKit` or `supabase-swift`; swift-crypto ships its own manifests. The app manifest declares the
  collected data of the App Privacy answers in [app-store-listing.md](app-store-listing.md): email address, fitness,
  other user content, user ID and device ID, all linked to the user, for app functionality, not used for tracking. The
  extension collects nothing. Fitness stands for the self-logged water, workout, walk, diet and reading marks; if the
  owner answers "Health" in App Store Connect instead, change that one type to match. `bash scripts/ios-archive.sh
  --check` fails if either archived bundle lacks its manifest or the contents drift. Re-audit when a dependency or
  an API such as file timestamps or disk space is added.
- Its own Keychain items (`app.daily-challenge.ios.auth`, no shared access group), coordinated history in App Group
  `group.app.daily-challenge.ios`, and device-local reminder and appearance settings. The same account works on the
  Mac; an iPhone signing in to an account whose Mac already has a challenge adopts it after a
  successful server check, exactly as a second Mac does.

## Build and run (developers)

```bash
cp .env.example .env.local          # public SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY only
open iOS/DailyChallenge.xcodeproj   # or:
xcodebuild -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild test -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge \
  -destination 'platform=iOS Simulator,name=iPhone 17'
bash iOS/scripts/capture-screenshots.sh   # every screen, Light and Dark, into docs/screenshots/ios/
```

The **Bundle configuration and version** build phase (`iOS/scripts/bundle-configuration.sh`)
writes `Configuration.json` from `.env.local` (the same public URL and publishable key as the
Mac build) and the version from `VERSION` into the built app. Nothing is hard-coded or
committed. A Debug build without `.env.local` shows "Configuration unavailable"; a Release
build refuses.

The Xcode project is generated from `iOS/project.yml` with XcodeGen and committed, so building
never needs XcodeGen. After editing `project.yml`, or adding or removing a source file in
`iOS/` or `Sources/DailyChallengeProof/Shared/`, run `cd iOS && xcodegen generate` and commit
both. XcodeGen writes the name of the checkout's folder into the project, so run it in a folder
named `daily-challenge`; in a git worktree with another name, run it through a symbolic link of
that name, or the diff renames the project's root group and package reference.

Debug builds accept `-fixture <screen>` (and `-appearance light|dark`) as launch arguments to
open on offline fixture data for UI tests and screenshots; Release builds do not contain the
fixtures. On the Today fixtures, `-fixture-water <ml>` sets the day's water and
`-jug-pose <move>:<seconds>` holds the 3D jug still at one moment of a move
([the jug character](jug-character.md)).

## Extras and widgets

See [iPhone widgets and water reminders](ios-widgets-look.md) for the Soft 3D layouts,
rendering modes and notification wording. The earlier evidence pages show the previous design.

The [phased iPhone widgets plan](../plans/ios-widgets.md) defines extras UI, coordinated App
Group storage, three widgets and owner signing/TestFlight acceptance. All five worker phases are
built: phone extras, coordinated storage, widgets, widget App Intents and Phase 5 polish,
accessibility and the Lock Screen water ring. Owner signing and real-phone acceptance (the
[release checklist](#widget-release-owner-steps-and-real-phone-acceptance) below) close the release.

Phase 1 fixture acceptance (10 October 2026) uses Xcode 27.0 (27A266a), iPhone 17 / iOS 27.0.
Commands A–D in the plan passed: XcodeGen regeneration, `swift test` (183 shared tests),
`xcodebuild test` (9 phone unit tests and 12 UI tests), and the screenshot helper. Tests cover
empty entry points, add/rename/archive and cancellation, the 10-active cap, title validation,
historical locking and relocking, archived extras on older days, and unchanged completion/streaks.
The hosted test app also launches on temporary fixture auth/storage.

All evidence below is from the running simulator app on synthetic fixtures, captured in Light
and Dark under [screenshots/ios/](screenshots/ios/); these are not in-process renders or real-phone
sync acceptance. Add `-light.png` / `-dark.png` to each prefix:

| Surface | Screenshot prefixes |
| --- | --- |
| Empty / populated Today | `today`, `todayExtras`, `today-extras-detail`, `extrasCap` |
| Manage extras: empty / populated / cap | `manage-extras-empty`, `manage-extras`, `manage-extras-cap` |
| Account entry point: empty / populated | `account`, `accountExtras` |
| History: locked / unlocked | `historyExtras`, `historyExtrasEditing` |
| Delete account: Account row / step one / step two (final alert) / Large text | `account-delete-row`, `delete-account`, `delete-account-confirm`, `delete-account-large-text` |
| Accessibility Large text | `today-extras-large-text`, `manage-extras-large-text`, `manage-extras-actions-large-text`, `history-extras-large-text`, `account-extras-large-text` |

The accessibility captures and interactive UI test verify wrapping checklist titles, growing
management controls and scrolling to lower rows; text is not clipped inside the extras controls.
Debug fixture launches reset restored scroll positions and can select a capture anchor, so the
helper is reproducible. Owner real-device/sync acceptance remains the checklist below.


Phase 2 uses fresh-load synchronous transactions under a stable advisory lock; no lock spans
network awaits. Active metadata contains only owner UUID, generation and challenge ID.
Session changes invalidate visibility immediately, while dormant history stays available for
later sign-in. There are no credentials in the group. Foreground and background refresh reload
committed disk state. Shared files use protection after first unlock; simulator tests inject
unavailability, while actual pre-first-unlock protection remains signed-device acceptance.

First launch stages and validates a copy of private phone history, pending queues, device IDs,
recovery backups and celebration ledgers. Originals remain untouched; appearance/reminders
stay device-local. Interrupted copies retry; differing destination history shows **History
unavailable** with a storage-recovery explanation, never empty setup. Keep both copies for
recovery; do not delete or manually overwrite them. `-fixture sharedToday` and
`-fixture storageRecovery` exercise these paths with temporary synthetic roots only. See
[Phase 2 verification evidence](ios-widgets-phase2-evidence.md).

## What the iPhone app does in v1

Sign in, create an account and reset a password with the emailed code; setup (start date and
timezone) only after the server confirms there is no challenge yet; Today (five rings, jug,
streak, day number); History (calendar, Edit this day for late entries, activity); Account
(email, sync status and Sync now, water reminders, appearance, sign out on this iPhone, delete
account).
Completing, undoing, late entries and conflicts follow the same rules as the Mac.

- **Sync** runs at launch, when the app comes to the foreground, every 30 seconds while it is
  open, on reconnect, after each edit, and in a background app refresh (`BGAppRefreshTask`,
  `app.daily-challenge.ios.refresh`) at times iOS chooses. Entries made offline wait in the
  same durable queue as on the Mac. Nothing else runs in the background. Its state shows on
  **Me** ("Synced at 19:27", with **Sync now**). Today says nothing while sync works and shows
  one line once a retry has failed too ([Today](ios-today.md#sync-quiet-on-today-at-home-in-me)).
- **Water reminders** are off until enabled in the welcome or Me. Permission is requested only
  when enabling them. The [iPhone interval](water-reminders.md#iphone) is 90 to 240 minutes.
  The iPhone queues eligible slots today and tomorrow (`ReminderPolicy.queued`), because a suspended
  app cannot schedule the next one in time. They are re-planned whenever the app learns a new
  total: an edit, a foreground sync or a background refresh. A goal met on the Mac therefore
  stops the iPhone's reminders only after the iPhone has synced; a reminder can still arrive in
  between.
- **Extras:** optional daily to-dos on Today, including an empty Add your own to-dos entry.
  Today and Account open the same Manage extras sheet: add, rename and permanently archive
  with confirmation, up to 10 active, one-line titles of 1–40 characters. History uses that
  day’s extras (including ones archived later) and requires Edit this day for ticks. Extras
  never affect complete days or streaks. Activity explicitly labels names, archives and ticks.
- **Widgets:** Water (small, medium and the read-only Lock Screen ring), Daily requirements
  (medium) and Extras (medium, large); see the widget sections below.
- **Delete account** (Account › Delete account, App Review Guideline 5.1.1(v)): a sheet explains
  that the account and all synced challenge history are permanently deleted from the server for
  every device, that this iPhone's copy (including unsynced changes) is removed, and that it
  can't be undone; **Delete account…** then a final **Delete your account permanently?** alert
  confirm it. Nothing changes unless the server confirms: offline or on a failure the account,
  session and every entry stay and the sheet says so. On success the app signs out, removes this
  account's history from the App Group and the private pre-group folder, and the widgets show the
  signed-out state. It needs the owner's [account deletion migration](production-sync.md#account-deletion-owner-only-once-before-app-review);
  until then it reports that the server needs the update and deletes nothing. The Mac app's
  account deletion comes later, with the Mac App Store.
- **Not in v1:** backups, change password.

## One-time owner steps

These need the Apple Developer Program membership (team `L644Y3WX5T`). TestFlight 0.3.0 (3)
already exists; preserve installed history. This phase's worker did not inspect or change team
registration, provisioning, credentials or uploads. The App Group association is a new owner
step; the remaining items below describe the existing distribution workflow.

1. **Xcode account.** Xcode › Settings › Accounts › + › Apple Account: sign in with an account
   that is Admin or Account Holder in the team. (Needed for the app-specific-password route;
   the API-key route signs without it.)
2. **App ID.** Either let the first archive create it (automatic signing with
   `-allowProvisioningUpdates` registers `app.daily-challenge.ios`), or create it yourself:
   developer.apple.com › Certificates, Identifiers & Profiles › Identifiers › + › App IDs ›
   App, explicit Bundle ID `app.daily-challenge.ios`, description "Daily Challenge iPhone". No
   background-refresh or local-notification capabilities are needed. Enable **App Groups**,
   register `group.app.daily-challenge.ios` on team `L644Y3WX5T`, and attach it to this App ID
   before signed-device acceptance. See [Apple’s configuration guide](https://developer.apple.com/documentation/xcode/configuring-app-groups)
   and [manual registration fallback](https://developer.apple.com/help/account/identifiers/register-an-app-group).
   Automatic signing can manage provisioning; an unsigned archive or an upload alone does
   not prove the group is registered and authorized. The widget extension's App ID needs the
   same group (see [Read-only widgets](#read-only-widgets-phase-3) and the release checklist).
3. **App Store Connect record.** appstoreconnect.apple.com › Apps › + › New App: platform iOS,
   name "Daily Challenge" (App Store names are unique across Apple; if it is taken, choose
   another, such as "Daily Challenge 75": testers see it in TestFlight), primary language
   English (U.K.), bundle ID `app.daily-challenge.ios`, SKU `daily-challenge-ios`, User Access
   Full Access.
4. **Upload credential**, one of:
   - **API key (recommended).** Users and Access › Integrations › App Store Connect API › Team
     Keys › +: name "Daily Challenge uploads", access **Admin** (Apple issues the cloud-managed
     distribution certificate only to Admin keys; an App Manager key fails the export with
     "Cloud signing permission error"). Download
     `AuthKey_<KEYID>.p8` (it can be downloaded only once) to
     `~/.appstoreconnect/private_keys/` and `chmod 600` it. Never put it in this repository or
     in `.env.local`. Note the Key ID and the Issuer ID shown above the list.
   - **App-specific password.** account.apple.com › Sign-In and Security › App-Specific
     Passwords › +, then store it once in the login keychain:
     `xcrun altool --store-password-in-keychain-item dc-asc -u <apple id> -p <app-specific password>`.
5. **Internal tester group.** App Store Connect › the app › TestFlight › Internal Testing › +:
   group "Family", with **Automatic Distribution** on. Internal testers must be users of the
   App Store Connect team (Users and Access › + with any role, for example Customer Support);
   up to 100. Add them to the group; they get an email invitation and install the free
   TestFlight app on their iPhone.
6. **Account deletion migration.** Before an iPhone build goes to external testing or App
   Review, apply `20261011000100_account_deletion.sql` once, following
   [account deletion](production-sync.md#account-deletion-owner-only-once-before-app-review).
   Delete account cannot work without it.
7. **Export compliance** is answered in the build (`ITSAppUsesNonExemptEncryption = NO`: the app
   uses only the system's HTTPS). Confirm this is still true before each release.

## Per-build steps

1. Raise `CFBundleVersion` in `VERSION` (every upload needs a new build number; the Mac and
   iPhone builds share the file) and `CFBundleShortVersionString` when the version changes.
2. Optional check, no credentials and no upload: `bash scripts/ios-archive.sh --check`
   (ad-hoc signed Release archive; confirms the app and widget extension carry the App Group,
   the configuration is bundled and Sparkle is absent).
3. In a terminal with the credential from step 4 above:
   ```bash
   export ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8 ASC_KEY_ID=<KEYID> ASC_ISSUER_ID=<issuer>
   # or: export ASC_APPLE_ID=<apple id> ASC_KEYCHAIN_ITEM=dc-asc
   bash scripts/ios-archive.sh
   ```
   It archives without a development profile (the team has no registered devices) and ad-hoc
   signs the widget extension and the app with their `.entitlements` files, because the export
   keeps only the entitlements the archived code carries. It then exports to disk with automatic
   signing and an `app-store-connect` export options plist (`testFlightInternalTestingOnly`,
   build number managed by `VERSION`), checks with `codesign -d --entitlements` that the signed
   app and `DailyChallengeWidgets.appex` in the IPA both carry `group.app.daily-challenge.ios`,
   and refuses to upload otherwise. It uploads that IPA with `xcrun altool --upload-app`, using
   the API key or the keychain item. It refuses to run without one of the two credentials and
   prints these steps.
4. Wait for App Store Connect's "ready to test" email (usually minutes). With Automatic
   Distribution the "Family" group gets the build; otherwise TestFlight › the build › Groups ›
   add "Family". Add a short "What to Test" note.

### App Store builds (`--app-store`)

The default export is marked `testFlightInternalTestingOnly`, which keeps a build out of external
testing and App Review for good. To upload a build that can be **submitted for review** (and used
for external TestFlight), run the same command with the flag:

```bash
bash scripts/ios-archive.sh --app-store
```

The only difference is that the export options omit `testFlightInternalTestingOnly`; archiving,
ad-hoc entitlement signing, the App Group check on the exported IPA and the upload are identical,
and `--check` cannot be combined with it. An internal-only build can never be converted, so raise
`CFBundleVersion` and upload again with `--app-store` rather than reusing an internal build. After
processing, pick the build under the app version's **Build** section in App Store Connect. The
listing text, privacy answers and screenshots are drafted in [app-store-listing.md](app-store-listing.md).

## What TestFlight internal testing does and does not review

- **Internal builds are not reviewed by App Review.** They are available to the internal group
  as soon as processing finishes. Apple still runs automated upload checks (signing, icon
  without transparency, Info.plist keys, private API use).
- Builds **expire after 90 days**; testers need a newer build after that.
- Internal testers must be App Store Connect users of the team (up to 100). There is no public
  link. Builds uploaded by this script are marked internal-only and cannot be moved to
  external testing.
- **External testing** (up to 10,000 people, invitation or public link) requires Beta App Review
  of the first build of each version, test information and a privacy policy, and is judged
  against the App Review Guidelines, which include in-app account deletion for apps that
  create accounts (guideline 5.1.1(v)). The app offers it (Me › Delete account). Apply the
  [account deletion migration](production-sync.md#account-deletion-owner-only-once-before-app-review)
  before external testing or App Review, or the reviewer's deletion fails.
- App Store release is out of scope.

## Owner acceptance checklist (on a real iPhone)

The worker verified the app only in the iPhone 17 simulator on fixtures and with fake
transports. On a real iPhone, after installing from TestFlight:

1. Sign in with the existing account; the challenge, start date, timezone and history match the
   Mac without a setup screen.
2. Add 450 ml on the iPhone; within a minute the Mac shows it (open the popup). Add one on the
   Mac; bring the iPhone app to the foreground and it appears.
3. Airplane mode: add water and tick a habit, quit the app, reopen, turn the network back on;
   both entries sync and the Mac shows them.
4. In Journey, open a past day and tap **Edit this day**. Check that a correction updates
   both devices and that Today’s controls work after returning through Me.
5. On an upgrade from 1.2, check that a shorter reminder interval becomes 90 minutes, a
   longer one stays as chosen, and the existing hours and on/off choice survive. Opening the
   app should clear old water checks. In Me, turn on water reminders and allow notifications.
   Check the daily maximum and the 90-minute lower limit. Leave the app and check that a new
   banner uses the jug icon. Expand grouped notifications to compare individual times, noting
   any Focus or Scheduled Summary delays. Reach the goal and check that reminders stop.
6. Check that VoiceOver reads the goal states, water total and jug. Try Larger Text,
   Reduce Motion and Reduce Transparency under Settings › Accessibility.
7. Sign out on this iPhone; the Mac stays signed in.

8. Before real extras sync acceptance, confirm the existing [extras action-kind migration](production-sync.md#extras-update-owner-only-once)
   is deployed; no new migration accompanies the phone UI. From Today’s empty Extras row and
   Me → Extras, open Manage extras and try adding, renaming, cancelling and confirming an archive.
   At 10 open extras the inline cap explains how to add another. Blank, multiline and >40-character
   titles cannot save. Ticks and management leave complete days and streaks unchanged.
9. Journey shows extras archived after the selected day. Its ticks remain disabled until
   Edit this day; choosing a different day exits correction mode. Check explicit extras activity
   wording, Light/Dark, VoiceOver and accessibility text sizes on the real phone.
10. Carry-over ([day rules](tracker-interface.md#which-days-an-extra-shows)): the day after adding two
   extras and ticking one, Today, Journey and the Extras widget show only the open one, with a small
   "Late" caption that VoiceOver reads as "late"; the Mac shows the same.
11. Delete account, **with a disposable account only** (never the real one), after the
   [account deletion migration](production-sync.md#account-deletion-owner-only-once-before-app-review):
   create it on the iPhone, start a challenge, add water and place a widget. In Airplane mode,
   Me › Delete account › Delete account… › Delete account reports that nothing was deleted,
   and the account, entries and widget are unchanged. Back online, repeat: the app returns to
   sign-in saying the account was deleted, the widget shows the signed-out state, signing in
   with it fails, and the dashboard no longer lists the user. Check the sheet and alert in Light,
   Dark, VoiceOver and a large text size.

## Read-only widgets (Phase 3)

The embedded `app.daily-challenge.ios.widgets` extension contains exactly three stable kinds:
`DailyChallenge.Water` (small/medium), `DailyChallenge.Requirements` (medium), and
`DailyChallenge.Extras` (medium/large). It reads only the coordinated active account's local
history. It has no auth composition, network requests, credentials or server configuration.
The extension's version-only build phase reads unchanged `VERSION`; `scripts/ios-archive.sh
--check` verifies embedding, the WidgetKit extension point, bundle ID and matching versions.

**Owner signing steps:** associate the same registered `group.app.daily-challenge.ios` group
with the extension App ID as well as the phone App ID. Regenerate both provisioning profiles
through Xcode automatic signing (or the Apple Developer portal fallback). Before a signed
installation, inspect both profiles' `com.apple.security.application-groups` entitlement and
confirm the same group is authorized. The embedded extension needs no separate App Store
Connect app record. An unsigned archive cannot verify registered capabilities or profiles.

Widget links open Today or Manage extras through the phone's existing auth/setup gating.
Every timeline includes now and three upcoming challenge-zone midnights, derived at each
entry's own date. WidgetKit controls delivery and may retain cached content; refresh is not
promised at an exact midnight. Local commits, adoption/sync, foreground reload and account
changes request fresh timelines. Remote activity requires app execution.

Debug-only `-widget-fixture <variant>` launches use synthetic data in a separate `WidgetFixtures`
group folder and explicitly publish a fixture switch for the independently running extension.
Variants: `empty`, `partial`, `full`, `overflow`, `pending`, `complete`, `missed`, `extras-empty`,
`extras-ten`, `long-names` (ten 40-character titles), the account states `signed-out`, `setup`
and `unavailable` (unreadable account metadata), and `reopen` (relaunch on the existing fixture
history without reseeding). Use these only on a disposable simulator. Release contains neither
fixture selection nor seeding. See [Phase 3 evidence](ios-widgets-phase3-evidence.md) for the
reproducible SpringBoard capture procedure and capture provenance.

## Interactive widgets (Phase 4)

Widget taps run five App Intents in the extension (`PourWaterIntent`, `UndoWaterIntent`,
`ToggleHabitIntent`, `SetDietIntent`, `ToggleExtraIntent`); the app process is not needed and
the extension still has no network, credentials or server configuration. `--check` now also
verifies that exactly these intents ship, non-discoverable, in the extension and none in the app.
**No new owner signing or portal steps** beyond Phase 3.

A tap is saved on the phone, not uploaded: it joins the normal pending queue and the app uploads
it on the next foreground or iOS-selected refresh. Minus undoes today's latest pour (disabled,
and a no-op, without one); the diet goes pending ↔ clean and a missed day opens the app. Taps
after sign-out, account switch or an app relaunch that has not yet refreshed the widget are
refused calmly. **Limitation:** a widget reaching 4,000 ml cannot cancel water reminders already
queued; they stay until the app next runs.

Real-phone checks with a disposable account: with the app closed and offline, tap + twice and −
once, tick a requirement and an extra, then relaunch and confirm Today/History; reconnect and
confirm another client receives them; confirm no-pour minus does nothing; mark the diet missed in
the app and confirm the widget leaves it; sign out and confirm old widget taps change nothing.
`WIDGET_CAPTURE_MODE=actions` in `iOS/scripts/capture-widgets.sh` reproduces the offline
simulator test; see [Phase 4 evidence](ios-widgets-phase4-evidence.md).

## Widget polish, accessibility and the Lock Screen ring (Phase 5)

The widgets draw the app's design system: the Today jug (`JugDrawing`, the same drawing as
`WaterJugView`, still), the ring gauges with the drop/dumbbell/walker/leaf/book icons, and the
extras checkbox rows, in the `Theme` tokens on the opaque `solidGlass` fill. Every state has a
glyph as well as a colour (check, dash, dashed ring with ×). Tinted and Clear Home Screens use
WidgetKit's accented rendering: the jug, done rings and ticks are accentable and the pour pill
becomes a translucent fill under full-opacity text. App appearance settings do not apply to
Home Screen widgets; they follow the system appearance and Home Screen style.

- **VoiceOver:** water reads the actual ml and the goal ("Water, 2,250 of 4,000 millilitres",
  uncapped above 4 L); + reads "Add 450 ml", − reads "Undo latest pour" (or "no pour today"
  when disabled); each ring reads its requirement and state; extras read their full title and
  state even when the row is truncated.
- **Large text:** text styles follow the widget's Dynamic Type size. Water stops growing at the
  largest standard size; the date label and badges yield space first; extras show five rows
  (large) or one (medium) at accessibility sizes and keep **Open all N extras**.
- **Lock Screen (D-W2):** the Water widget also offers `accessoryCircular`: a read-only ring with
  litres to one decimal (rounded down, so 3,990 ml never reads 4.0) and a drop. It has no
  controls and is privacy-sensitive, so iOS redacts it while the phone is locked. Extras and
  requirements are Home Screen only.
- **Manage extras** fields now use the design's field fill (the system rounded border drew a
  black box in Dark).

The simulator cannot lock behind a passcode, so the redacted Lock Screen rendering is an
in-process render and real locked-phone privacy is owner acceptance. See
[Phase 5 evidence](ios-widgets-phase5-evidence.md) for commands and capture provenance.

## Widget release: owner steps and real-phone acceptance

The worker never signs, uploads or touches the real account. Use a **disposable account** for
these checks, not the captain's.

**Before the upload**

1. App Group: `group.app.daily-challenge.ios` is registered on team `L644Y3WX5T` and enabled on
   **both** App IDs, `app.daily-challenge.ios` and `app.daily-challenge.ios.widgets` (Xcode
   automatic signing, or the portal fallback linked in owner step 2).
2. `scripts/ios-archive.sh` checks the signed entitlements of the app and the embedded
   `DailyChallengeWidgets.appex` in the exported IPA before uploading and refuses unless both
   carry the group. To review them yourself (neither should carry a Keychain access group), run
   `codesign -d --entitlements - <bundle>` on `build/ios/ipa-check/Payload/Daily Challenge.app`
   and its extension.
3. `bash scripts/ios-archive.sh --check` passes: App Group on the archived app and extension,
   embedded extension, bundle ID, WidgetKit extension point, matching app/extension versions, the
   five non-discoverable intents in the extension only, no server configuration or credentials
   in the extension, no Sparkle.
4. Raise `CFBundleVersion` in `VERSION` (TestFlight 0.3.0 (3) is already out). The app and the
   extension both take their versions from `VERSION`, so they always match.
5. Upload with `bash scripts/ios-archive.sh` and write the TestFlight **What to Test**: widgets
   (three Home Screen widgets, Lock Screen water ring), offline logging from widgets, and the
   list below.

**After installing over 0.3.0 (3)**

1. The previous phone challenge, history and any queued offline entries survive. The first
   launch copies them into the App Group; the old private copy stays as recovery. A
   **History unavailable** screen means two differing copies exist: keep both and report it,
   do not set up again.
2. Add all three widgets (Water small and medium, Daily requirements, Extras medium and large)
   and the Lock Screen water ring.
3. With the app closed and offline: + twice and − once, tick a requirement and an extra. Relaunch
   and confirm Today and History; reconnect and confirm another client (the Mac) receives them.
4. Undo the latest pour from the widget; with no pour today, − is dimmed and does nothing.
5. Tick and untick habits and extras. Diet: the widget toggles pending ↔ clean; mark the day
   missed in the app and confirm the widget's diet ring opens the app instead of changing it.
6. Archive an extra in the app; the widget drops it after the refresh.
7. Leave the widgets past midnight in the challenge timezone (or set the challenge zone away from
   the phone's): the new day starts at zero with pending rings and the date label changes.
   WidgetKit can delay a refresh; it is not promised at the exact minute.
8. Sign out, or switch account: widgets show "Open Daily Challenge to sign in" after their
   reload, and a tap on an old widget image changes nothing.
9. VoiceOver reads the spoken values above; Larger Text, Bold Text, Increase Contrast and
   Reduce Transparency stay legible; check Tinted and Clear Home Screens.
10. Lock the phone with a passcode: the Lock Screen ring is redacted until unlocked.
11. Reminders: reach 4,000 ml from the widget with reminders on. Already-queued reminders can
    still arrive until the app next runs (a known limitation); opening the app cancels the rest.

Simulator success is not real-phone acceptance: unsigned archives cannot prove App Group
authorization, locked-phone redaction or WidgetKit refresh cadence.
