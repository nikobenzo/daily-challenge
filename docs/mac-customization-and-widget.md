# Mac colours, quick-add extras and desktop widget

Implemented 7 November 2026. The existing glass layout and default palette stay intact.
No records, identity identifiers, Keychain names or production storage paths change.

The Mac's look changed on 31 December 2026 (built, not released; see
[design system](design-system.md)). The first two sections describe that build: the glass is
gone and these settings are in **Me**. The dated results and pictures further down are from
the look before it, where Me was Account and Journey's Calendar was History.

## Appearance

Me → **App colour** opens the native macOS colour picker. Any opaque sRGB colour can be
chosen, is applied immediately to the slab (its ground, lip and edge) and to popover surfaces,
and is saved locally as `customAppColor`. Reset removes it and restores the original palette.
System, Light and Dark remain separate. Colours are mixed into light/dark surfaces to preserve
text contrast; the accent, the streak's flame and the red for errors keep their own colours.
No colour is synced.

The setting flows from the production `TrackerPopup` root through the view environment.
Tests use an isolated preferences suite. The probe accepts
`DAILY_CHALLENGE_POPUP_PROBE_COLOR=C92B88` for the isolated fixture copy only.

## Extras

Today's quick-add field stays open after the first extra is added; on a later visit it is
behind the plus key in the Extras header. Return adds the item, clears the
field and keeps focus for the next item; rejected input keeps its text and shows the save
error. At the ten-open limit it explains how to archive an item. The checklist scrolls after
five rows, keeping the popup bounded.

Manage extras has a creation-time Once / Every day / Weekdays choice, and still supports
chosen weekdays and every N days through Edit. Definition and initial schedule are committed
atomically, so a rejected schedule cannot leave an unintended one-off behind. Its list also
scrolls when long. Existing carry-over, history, archive and streak rules are unchanged.
No new server action or migration was introduced; the existing custom-goals migration in
[production sync](production-sync.md#custom-goals-update-owner-only-once) was applied to the
hosted project on 12 October 2026 and Mac 1.1 already shipped using it.

## Mac widget

One native WidgetKit widget, **Today · This Mac**, in small (water and completion count), medium (also
the daily five) and large (also extras) sizes. It follows this Mac's appearance choice and
custom colour. Click opens Today in the menu-bar app; it does not log an action.

The app alone writes an atomic presentation snapshot to
`L644Y3WX5T.app.daily-challenge.mac/mac-widget.json`. The extension has no SDK, network
entitlement, session tokens, owner identifiers, challenge history or writable queue. The
host's original store is untouched. Session changes invalidate the snapshot synchronously;
model updates then publish only if the auth and tracker accounts match. Failed reads and
unknown versions display “Open the app”. Sign-out requests a timeline refresh, but macOS
controls when already displayed widget content is replaced.

Snapshots include eight challenge-zone days. Future entries derive the correct scheduled
extras and reset water/ticks at local midnight, including daylight-saving boundaries. After
the horizon, the widget asks to open the app rather than showing old progress as today.
The host republishes after observed edits, merges, date refreshes and appearance changes.
WidgetKit controls refresh scheduling; updates are not guaranteed instantaneous.

The extension is embedded by `scripts/build-proof.sh`, signed inside-out before the host.
The Mac App Group uses Apple's team-prefixed convention ([Apple documentation](https://developer.apple.com/documentation/xcode/configuring-app-groups)).
The host gains only the group entitlement and retains its existing non-sandboxed storage.
The extension is sandboxed. The group prefix must match the signing team when distributing.

## Reproduce verification

Use temporary test records only:

```bash
swift test
DAILY_CHALLENGE_SNAPSHOT_DIR="$PWD/.build/customization-renders" \
  swift test --filter CustomizationTests
BUILD_OUTPUT_DIR="$PWD/build/customization-preview" bash scripts/build-proof.sh --adhoc
BUILD_OUTPUT_DIR="$PWD/build/customization-preview" \
  DAILY_CHALLENGE_POPUP_PROBE_COLOR=C92B88 bash scripts/capture-real-popup.sh
```

The separate build directory avoids replacing a running app; the build script also refuses
to overwrite the exact running executable's bundle. The capture script strips the widget
extension, URL scheme, public configuration and update feed from its isolated probe copy.

Widget layout renders (fixtures, **not placed desktop widgets**):

```bash
mkdir -p .build/widget-verification
xcrun swiftc -D WIDGET_RENDER -parse-as-library \
  Sources/MacWidgetData/MacWidgetSnapshot.swift \
  macOS/DailyChallengeWidgets/DailyChallengeWidgets.swift \
  scripts/render-mac-widget.swift -o .build/widget-verification/render
.build/widget-verification/render .build/widget-verification/renders
```

These never-shown hosts supply a fixture background; they verify content/layout only, not
WidgetKit's container rendering, placement, account refresh or desktop interaction.

## Verification results (7 November 2026)

- `swift test`: **250 tests passed** across all five test products. The five new
  customization tests also passed in isolation.
- Disposable PostgreSQL security suite passed, including owner isolation and retry behaviour.
- Release compilation, WidgetKit extension compilation, ad-hoc bundle assembly and strict
  signature verification passed in `build/customization-preview/Daily Challenge.app`.
  Host and extension have the same group; only the extension is sandboxed; the original
  host bundle identifier is unchanged.
- Real isolated popup captures on macOS 27.2 (26B123), using the WindowServer, show custom
  colour `C92B88` in Light and Dark. Sheet width remains 420 pt; corner alpha is zero,
  the window is non-opaque, and no foreign materials are present. Today with three extras
  and quick-add is 617 pt high; Account remains 661 pt. Existing real-popup probes cover
  setup, sign-in, history, carry-over, goals, section switching and expansion.
- Reviewed all three widget fixture sizes in Light and Dark. These are in-process layout
  renders with a test background, **not WidgetKit desktop placement evidence**.
- `git diff --check` passed. The build still emits the pre-existing Sparkle concurrency
  warning; it does not fail compilation.

Selected evidence: [Today Light](screenshots/mac-customization/today-extras-light.png),
[Today Dark](screenshots/mac-customization/today-extras-dark.png),
[Account Light](screenshots/mac-customization/account-light.png),
[Account Dark](screenshots/mac-customization/account-dark.png).
Their adjacent JSON files record capture provenance and geometry.
[Small widget render](screenshots/mac-customization/widget-small-light.png),
[medium widget render](screenshots/mac-customization/widget-medium-light.png),
[large widget render](screenshots/mac-customization/widget-large-dark.png).

## Installation acceptance (not automated)

Use a properly signed build and a disposable account, without a second writer to real
history. This local ad-hoc preview is not a distributable release or proof of signed
App Group access.

1. Verify the same group entitlement and signing team on host and extension. Install the
   signed app in Applications, launch it, right-click the desktop → Edit Widgets → Daily
   Challenge. Place all three sizes.
2. On the disposable account, add water, tick a habit and add/complete an extra. Verify
   each appears in the widget; click while Journey is selected and confirm Today opens.
3. Sign out and switch accounts. Confirm old content disappears and no old record returns.
4. Check the next challenge-zone midnight, a relaunch, and an offline edit/reconnect.
5. Exercise the native colour picker (including black, white and bright colours), Reset,
   relaunch persistence, Light/Dark/System, Reduce Transparency and Increase Contrast.
6. Repeat the existing real-account/two-Mac acceptance separately when the owner is ready.

No hosted migration, login to a real account, notarization, upload or running-app replacement
is part of this verification.

## Local installation follow-up (7 November 2026)

After the owner explicitly requested updating this Mac, build **1.1 (12)** was Developer ID
signed, accepted by Apple notarization, stapled and accepted by Gatekeeper. The same bundle
identifier, designated requirement, signing team, public account configuration and Sparkle
feed/key were verified against the installed build before replacement. The app was quit
normally, its local challenge/proof folders and preferences were copied to the private
`~/Library/Application Support/DailyChallengeBackups/20261107-143451/` backup directory,
and the prior app was retained there. The new app was installed at
`/Applications/Daily Challenge.app` and reopened.

Read-only UI verification showed the existing signed-in account, synced status, App colour,
Reset and Desktop widget controls. PlugInKit reports the widget from the installed app path.
The shared snapshot file exists; the terminal cannot read its protected group container,
so its contents were not inspected or permissions changed. Desktop placement and refresh
remain separate checks. No challenge entries or appearance preferences were edited, and no
public release or update feed was published.

## Colour-picker presentation fix (build 13)

Computer reproduced the build-12 defect in the installed app: pressing the native colour
well, including its “Show color panel” accessibility action, left the interface unchanged.
The earlier renders and preference tests had not exercised this native presentation path.

The swatch is now an explicit, labelled button with a palette icon. `AppColorPanel` opens
the native chooser, activates the accessory app and raises it above the menu-bar popup
(the popup is at level 101; a normal floating colour panel is lower). The presenter is
retained by the appearance model and routes continuous colour changes to the existing
local preference. Programmatic panel updates are guarded: AppKit sends the target action
on a programmatic colour assignment too, so resetting must not recreate a custom-blue
preference. Opening/reopening without choosing a colour also leaves the preference alone.

The presenter regression exercises actual native panel visibility, level, colour delivery,
persistence, reset and reopening using isolated preferences. It initially caught the reset
callback problem and now passes. All **251 Swift tests** pass. The original real click is
verified separately on the installed build; a controller test alone is not that acceptance.

Build **1.1 (13)** was then signed, notarized, stapled and installed in Applications.
Computer repeated the original real click: **Account → Choose app colour** now opens a
visible floating **App colour** window with Colour Wheel, Sliders, Palettes and Pencils.
The picker was left open for the owner; no colour preference or challenge entry was changed
during that verification. Build 12 and local records are retained in
`~/Library/Application Support/DailyChallengeBackups/20261107-144058/`.

## Native widget discovery fix (build 14)

Computer showed that the gallery initially offered only the iPhone Water, Daily requirements
and Extras widgets, all identified as `app.daily-challenge.ios` and labelled From iPhone.
Those correctly invoke iPhone Mirroring. The registered Mac extension was crashing during
`_EXRunningExtension._shared` startup, before descriptor queries completed (chronod error
4099). Registration and successful signing had therefore not established runtime usability.

A comparison with an Xcode-built macOS app-extension target identified the omitted linker
entry point: `-e _NSExtensionMain`. The direct Swift build now passes that entry point,
and its build-time check requires the corresponding symbol import. The installed build-13
binary fails that check; the fixed binary passes. No URL scheme collision existed: the
iPhone uses `daily-challenge`, while the Mac uses `dailychallenge`.

Build **1.1 (14)** was signed, notarized, stapled and installed, with the prior app and
records backed up at `~/Library/Application Support/DailyChallengeBackups/20261107-145110/`.
Computer then observed all three native sizes under **Today · This Mac**, with the local
`app.daily-challenge.proof.widgets:DailyChallengeMacToday` identity and no From iPhone label.
System logs confirm successful native descriptor, snapshot and medium timeline requests.
The gallery add action was invoked for medium; the computer tool could not independently
inspect the resulting desktop/Notification Centre placement, so a physical widget tap is
not claimed as verified. Read-only Launch Services resolution of `dailychallenge://today`
returns `/Applications/Daily Challenge.app`. The gallery was left on the native choices.
The app's Desktop widget help now explains which entry to choose. Other iPhone widgets and
system iPhone-widget settings were left unchanged.

## Mac 1.2 (15) release validation (8 November 2026)

The public release candidate carries the owner's 7 November changes, including the colour
panel fix from local build 13 and extension bootstrap fix from local build 14. All 38 carried
files were byte-identical before the version and documentation updates; no files were excluded.

- Full `swift test`: **251 tests passed** across five test products.
- `bash scripts/build-proof.sh` compiled the release app and embedded widget, signed both
  with Developer ID team `L644Y3WX5T`, and notarized with profile `dc-notary`.
  Apple accepted submission `d43e662e-2e06-46b8-966b-9e80e8d934ee`; stapling and validation passed.
- `spctl -a -vv` accepted the app with `source=Notarized Developer ID`;
  `codesign --verify --deep --strict` passed.
- Host and widget both carry App Group `L644Y3WX5T.app.daily-challenge.mac`;
  only the widget is sandboxed. Both are version 1.2 (15), arm64, minimum macOS 14.0.
- `SUFeedURL`, `SUPublicEDKey` and the host bundle identifier match the published 1.1 app.
  Both the old and new archive signatures verified against that same public key.
- Staging began with the published 1.1 appcast, archive and notes. The new appcast retains
  all four historical entries and pins their archive/notes links to the original tags.
  The 1.2 archive and notes use the versioned `v1.2` download path.

This verifies packaging and update compatibility. Placed-widget refresh, App Group runtime
access and the remaining installation checks above remain separate owner acceptance.
This release preparation did not launch an app, touch the installed copy, read real records,
or change the owner clone. The real public configuration was copied read-only and is ignored.
