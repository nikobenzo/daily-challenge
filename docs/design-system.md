# Daily Challenge design system (Mac)

The Mac app's look and motion: **a toy on a still stage**. Controls are solid objects that sink
when pressed; the screen around them stands still; colour means done or next. The redesign of
31 December 2026 replaced the glass sheet of October 2026. The iPhone has its own layer
([iPhone brand](brand.md)); the two share the brand's six colours, its artwork and the jug,
nothing else.

The code is the source of truth for values:

| What | Where |
| --- | --- |
| Tokens: palette, type scale, sizes, motion | `Sources/DailyChallengeProof/Shared/Theme.swift` |
| The toy's parts: keys, stops, the press, the pulse, the tube, the floor | `Shared/Toy.swift` |
| Shared components | `Shared/SharedComponents.swift`, Mac-only ones in `Components.swift` |
| The jug | `JugActor.swift` over `Jug/MacJugView.swift` ([jug character](jug-character.md)) |
| The status item, the popup panel, its throw and its height | `PopupWindow.swift` |
| Screens | `TrackerView.swift` (root, tab bar, setup), `TodayView.swift`, `JourneyView.swift`, `HistoryTrackerView.swift` (Journey's calendar), `DayDoneView.swift`, `AccountView.swift` (Me), `AuthView.swift`, `WelcomeView.swift` |
| The words for progress | `ProgressWords.swift` (the Mac's own copy of the iPhone's wording) |

## The ten rules

1. **Solid.** Depth is a hard lip under a flat face: the same hue at 80% brightness
   (`accentLip`, `greyLip`, `line`), 4 pt under a key (`Size.keyLip`), 8 pt under a round stop
   (`Size.stopLip`), 6 pt under the slab itself. No gradients, no glass, no shadow on any
   control. The one soft shadow in the app lifts the slab off the desktop (`slabShadow`).
2. **A press sinks.** The face drops by the lip's depth in one frame and the bottom edge stays
   where it was (`KeyStyle`, `RoundKeyStyle`, `PressingLabelStyle` with `StopFace`), with a light
   haptic on a trackpad that has one (`pressFeedback`).
3. **State flips.** Chosen, done, locked and the section shown change in one frame
   (`.transition(.identity)`, `transaction { $0.animation = nil }`). Animation is only for things
   that travel or live.
4. **Travel is a throw.** `Motion.fly`: `timingCurve(0.16, 1, 0.3, 1)` over 0.25 s, no bounce.
   The popup, the slab's height and the day-done confetti use it.
5. **One pulse, and none on Today.** At most one control on a screen breathes (`PulseRing`):
   today's stop on the Journey path and "Start challenge" in setup. Nothing on Today pulses
   (the owner's choice, 31 December 2026): its "Next up" line names the next thing to do. The
   ring is the control's own outline at a constant 6 pt stroke, opening a gap from -0.75 pt to
   6.5 pt in 1 s and closing in 1 s, while its opacity runs 65% to 100% in 0.5 s and back over
   1.5 s. On the path its segments show how many of the day's five goals are met.
6. **One actor.** At most one character on a screen, and it is the jug (`JugActor`): Today's
   hero, the stop it stands on in Journey, the day-done scene, the welcome window. Under the
   day-done scene Today's jug is told it cannot be seen, so the scene's jug is the only one.
7. **Big changes are announced.** Finishing the day (`DayDonePresenter`): the stop that was
   pressed swells to 1.18 (ease-out 0.4 s), tucks to 0.41 (ease-in 0.2 s), an 80 ms beat, then
   the scene wipes up over Today (linear 0.12 s).
8. **Unearned is grey.** An open goal, a day to come, a locked stage or badge and a disabled key
   are `grey` on `greyLip`. Colour is `accent` (done, chosen, next) or `flame` (the streak and a
   miss). The brand has no green and no amber.
9. **Reduce Motion** shows end states: no pulse, no swell or wipe, the popup fades in 0.12 s, the
   jug is its still picture in a pose. Presses and haptics stay.
10. **Readable.** Text on a coloured face is at least 4.5:1 (3:1 from 24 pt, or 19 pt bold);
    `greyInk` and `flame` are for glyphs only. The ratios are in the token comments.

Colour is never the only signal: a done stop carries a check, a missed day a ring, a locked
stage a lock, a chosen key an edge.

## The stage

One **slab**, 420 pt wide with 26 pt corners: the `ground` colour (Pearl, Ink in Dark, or the
user's App colour mixed into it), a 2 pt edge (`SlabEdge`, drawn over the content so a scene
that fills the slab keeps it) and a 6 pt lip. Sections are separated by 2 pt rules
(`HairlineDivider`), never boxed. `View.slab()` puts all of it on.

Signed in, the slab's foot is the **tab bar** (`TabBar`, 60 pt): Today, Journey, Me. The
chosen tab is a pale accent key with an accent edge; Journey is locked until a challenge
exists. Sync's state is said in full only on Me, so while sync is failing or the clocks
disagree Me's tab carries a red dot (`SyncMarkedTabBar`), with the reason in its tooltip and
its VoiceOver value. Signed out, checking and setup show `BrandHeader` (the mark and the app's name) with
`QuitKey` or the rules key at the right.

- **Today**: the day and the streak's flame, this week as seven days, the jug beside the
  day's water with the pour key, Undo and "more", the "Next up" line, the five goals as round
  stops, then the extras checklist.
- **Journey** (596 pt, `Size.wideSectionHeight`): Path (the level tube, stages as banners,
  days as stops on a winding track, the jug standing on today), Calendar (the month, the
  chosen day's marks and corrections) or Badges (three numbers, the next badge, the nine
  badges and Comeback).
- **Me** (596 pt, scrolls): the mark, the email and Quit; sync; goals, extras, reminders,
  appearance, updates, backup; "Sign out on this Mac".
- **Day is done** (`DayDoneScene`): over Today when the fifth goal is met.

## Components

Keys are `KeyStyle`: `.primary` (accent), `.plain` (ground with a `line` edge and lip),
`.choice(chosen)` (pale accent with an accent edge when chosen); `RoundKeyStyle` for icon keys.
A disabled key is flat, down and grey; a key that shows a state rather than offers an action
keeps its colours (`keepsLookWhenDisabled`). Round stops are `StopFace` (an ellipse, a gloss
band, an 8 pt lip) inside a button with `PressingLabelStyle`, which hands `\.toyPressed` to its
label. `StillStyle` is for a button that must not dim or move (the week's days).

`CheckFace` (checkbox), `ToyToggleStyle` (48 × 28), `IconSegmented` (choice keys in a row),
`PillStepper`, `InputField` (46 pt, focus / error / valid / password reveal), `TubeBar`
(progress), `ToyFloor` (the flat disc the jug stands on), `Badge`, `HeroIcon`, `SettingRow`,
`Eyebrow`, `FieldError`, `LinkStyle`, `CodeBoxes` and `RuleChips` complete the set. Every
control draws its own focus ring and halo (`focusHalo`); the popup root disables the system
focus effect, which on custom shapes renders as a stray rectangle.

Corners never take half the height as a continuous radius: on macOS 27 that draws flattened
ends. `KeyStyle` caps its radius at 0.36 of the face; true capsules use `Capsule(style: .circular)`.

Type is the system font in sentence case, heavy for numbers and titles. Icons are SF Symbols.
Pictures (the mark, the nine badges, the jug's stills and model) are the iPhone's, read from
the app's `Resources/Art` and `Resources/Jug`, which `scripts/build-proof.sh` fills from
`iOS/Shared/Brand.xcassets` and `iOS/DailyChallenge/Jug`; the Mac keeps no second copy
(`BrandArt`, `MacJugAssets`). A badge not yet earned is its own silhouette in grey with its
number (`BadgePicture`).

**A picture is shrunk once, to the pixels it covers, never by the display.** The catalogue's
pictures are many times larger than they are shown: the mark is 720 pixels wide and stands 48
wide in Me on a 1x display. A display shrinks a picture by reading the nearest of its pixels and
skipping the rest, so edges turned to steps and thin lines broke up (the owner's screenshot of
Me, 31 December 2026). `SharpImage` (`Components.swift`) asks `SharpPicture` for a bitmap of
exactly the pixels its frame covers on this display, the plain average of the source, made once
and kept; `BrandPicture` (the mark, the badges) and `MacJugPicture` (the jug's stills) draw
through it. Give such a picture a frame of whole points and it is shown pixel for pixel.
`SharpPictureTests` measures the average and the pixel-for-pixel drawing at 1x and 2x.

**A tip explains a row, and its arrow points at the key that was pressed.** A row that needs
more than its title carries a small glyph key: "?" beside the title where the row's end holds a
control (Reminders), "i" at the row's end where the whole row is the key (Desktop widget). The
key opens a tip inside the popup (`Tips.swift`): a title and short notes on a field's face and
2 pt edge, 300 pt wide, with a 14 by 7 pt arrow whose tip stands 3 pt from the middle of the
key. The bubble keeps 8 pt inside the section, so the arrow, not the box, moves to the key; it
stands above a key in the lower half of the section and below one in the upper half. The key
fills with the accent while its tip is open. It opens and closes in one frame. A press
anywhere, Escape (before it closes the popup), the same key again, another tip, the popup
closing, or its key scrolled out of the section puts it away. `View.tips()` makes a section a
room for tips; `TipTests` measures the arrow against the key from the pixels. Controls that
change a value keep the system popover, anchored to their own key.

## Menu bar icon and popup

The status item is the jug's outline as a template image, filled to one of nine levels with
the day's water (`MenuBarJug`, kept current by `MenuBarWater`, which also refreshes it at
midnight). Clicking it toggles `PopupPanel`, a borderless, non-activating, transparent `NSPanel`
hosting `TrackerPopup` (`PopupController`).

**Opening is a throw out of the icon, closing a tuck back into it.** The content layer scales
from 0.41 to 1 over 0.25 s on `(0.16, 1, 0.3, 1)` about the point under the status item, with
opacity 0 to 1 in 0.08 s; closing scales to 0.41 with ease-in over 0.2 s while fading, then
orders the window out. The window's top edge never moves. With Reduce Motion both are a 0.12 s
fade.

The window starts at the menu bar; the slab sits 8 pt below it with its left edge under the
item, kept 8 pt inside the screen, and with a menu bar on several displays it opens under the
copy that was clicked. It closes on Escape, the status item, a click outside the slab or in
another app, another app activating, or a Space change; clicks in its own popovers keep it
open. The window has no shadow of its own: 60 pt of transparent margin at the sides and bottom
hold the slab's shadow, a pre-rendered image (`OuterShadow`) so it moves with the slab and
looks the same on screen and in captures.

`AnimatedPopupStack` animates the slab to each new height with `Motion.sectionResize`; the
transparent window grows before an animation and shrinks only after it. Journey and Me share
one height so switching between them moves nothing, and setup is no taller than they are.

Today is the tall one: about 624 pt with no extras, 744 pt with three, and more after a missed
day or with its add field open. The slab is never taller than the screen has room for
(`PopupRoom.slabLimit`: from the menu bar to 8 pt above the bottom of the usable area, where
the Dock may be). A taller section is held at that height and scrolls inside the slab, so
the tab bar stays on screen.

**Decision (9 October 2026), not SwiftUI's `MenuBarExtra(.window)`.** Measured on the real popup
on macOS 27.0.1 with the developer probe ([evidence](appearance-verification.md#real-popup-probe)),
macOS 27 presents `MenuBarExtra(.window)` through a system scene session, which sizes the
window from the root's minimum size and never shrinks it, fills it with its own Liquid Glass
backdrop that cannot be removed, and opens only on a click relayed by the system, so nothing
in-process could open it to verify it. Owning the window removes all three. `TrackerPopup`
still reports the slab's 420 pt minimum width (`popupRootReportsTheSheetWidth`), so no host can
squeeze it.

## Welcome window

The first-run window (`WelcomeView.swift`, [first launch](tracker-interface.md#first-launch)) is
the one ordinary window: 460 pt wide, titled with a transparent title bar, on the solid
ground. A flat sketch of the menu bar with the real jug glyph and a "lives here" callout comes
first. The steps are discs: accent with a check (done), accent with a numeral (current) or grey
(to come). One primary key and one link. Starting the challenge brings the jug on, cheering,
with one seeded confetti burst in the brand's colours (`Confetti.swift`), only while the
window is on screen and never under Reduce Motion.

## Decisions

- **The slab keeps one soft shadow.** "No shadows" is about controls; a window that floats over
  any desktop needs to be told apart from it, and the system does the same for every popup.
- **The jug has no shadow of its own on the Mac.** `MacJugView`'s soft contact shadow is the
  iPhone's; here the jug stands on the flat `ToyFloor`, so `JugActor` turns it off.
- **Tabs, not a switcher in the header.** Three destinations that are always reachable belong
  at the foot, as on the iPhone; the header is free for the day and the streak.
- **Quit is a round key at the top of Me** (and of the signed-out header), because Me scrolls
  and Quit must never be below the fold.
- **Extras' add field is behind the plus key**, so Today is not taller than it needs to be.
- **The update row** shows "Up to date" only implicitly: the app does not know it is current
  until a check runs. Development builds show "Updates off".
- **The code screens show one navigation link each**: "Different email" on the sign-up code
  screen and "Back to sign in" on the reset screen.
