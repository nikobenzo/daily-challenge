# The jug character on Today (iPhone)

On the iPhone's Today screen the water jug is a 3D character. It stands and breathes, glances
about and blinks, and its water follows the day's total. The [iPhone widgets](ios-widgets-look.md)
use jug stills and a silhouette. The Mac keeps its flat jug (`WaterJugView`, `JugDrawing`).

## What it does

| When | The jug |
| --- | --- |
| Always | Stands in its idle loop, looks around and blinks twice every six seconds. |
| The day's water changes | The level eases to the new total. A full jug is the day's goal; the level stops at 85% of the glass so the surface stays visible. |
| No water yet | The glass is empty: the puddle the model keeps at its lowest level is not drawn. |
| A glass is added | A short bounce (`Boing`) with wide eyes. |
| The glass that reaches the goal | A cheer (`Cheer`) with happy eyes. Glasses after the goal bounce. |
| An entry is undone | The level drops; no other reaction. |
| It is tapped | A wave (`Hello`). |
| Reduce Motion (system or the app's setting) | Stands still with eyes open; the level changes at once and the surface does not move. |
| The app is not on screen | Holds its pose (`trackerPopupVisible`). |
| The model is loading | A still from the same stage, matched to the water level, fades out over the first live frames. |
| The model cannot load, or no longer fits the moves | The still stays. A missing joint, water blend shape or named part is logged under subsystem `app.daily-challenge.ios`, category `jug`. |

VoiceOver reads the same label and value as the flat jug. The accessibility identifier is still
`water-jug`. See [Today and Day is done](ios-today.md) for sizing, cues, expressions, gaze and the Debug gallery.

## How it is built

- `iOS/DailyChallenge/Jug/Jug.usdz` is the model: one 50-joint skeleton and 12 blend shapes on the
  water. It carries no animation.
- `iOS/DailyChallenge/Jug/JugClips.bin` holds every move as joint samples at 30 a second, the rest
  pose and the tables that turn a water level into blend shape weights. `JugClipLibrary`
  (`JugClips.swift`) reads it and refuses a file it does not understand, including one whose water
  description names no fill shapes, fewer or more than four wave shapes, or a shape the list of
  shapes does not have.
- `JugDirector` (`JugDirector.swift`) decides the pose for each frame. Each joint belongs to exactly
  one of three layers (body 18, face 30, gaze 2), so a body move, an expression and the eyes' glance
  mix without touching each other. The director has no UI or RealityKit in it and is covered by
  `iOS/DailyChallengeTests/JugCharacterTests.swift`.
- `JugCharacterView` (`JugCharacterView.swift`) draws it: a RealityKit `RealityView` with its own
  camera, which puts the director's joints on the skeleton and the water's weights on its blend
  shapes once per drawn frame. The app moves the joints itself, rather than playing the file's
  animation, because RealityKit plays one animation on a skeleton at a time and the three layers
  have to mix. The view has no background of its own (the card shows through) and draws at the
  screen's scale with 4x multisampling. The soft shadow under the boots is a SwiftUI ellipse behind
  the view, so it stays on the floor when the jug jumps.
- The look is set in code, in `JugStage`, not taken from the model file. RealityKit draws the
  model's own materials (made for the Blender scene) as milky white glass over lavender water. So
  the stage gives the jug a key light and a small studio light of its own (a grey gradient, so
  nothing of the room around the phone tints it), paints water, handle and drop in the brand's
  cobalt, and draws the glass as one see-through layer tinted for the ground behind it: blue on the
  light ground (Pearl), a lighter blue on the dark one (Ink; a pale tint read as grey there). It
  finds these parts by name (`Jug_Glass`, `Jug_Water`,
  `Jug_Handle`, `Jug_Drop`).

The model and both files are built by the scripts in [design/jug-3d](../design/jug-3d/README.md).
The model's moves that Today does not use yet (walk, dance, jump, pour, sleep, thirsty, and the
sleepy, sad and focused faces) are already in `JugClips.bin`.

## Tuning

Everything is a constant in `JugStage` (`JugCharacterView.swift`).

- Framing: `metresPerPoint` is the jug's size, `viewSize` the drawn area (larger than the layout
  slot `JugCharacterView.slot`, so a jump has headroom and a lean has room at the sides),
  `floorInset` where the boots stand, `centreX` what is centred in the slot (the middle between the
  drop at the spout and the handle), `shadowWidth` the shadow.
- Light and colour: `keyLightIntensity`, `studioExponent`, `cobalt`, `waterGlow`, and `glassOnLight`
  and `glassOnDark` (tint and opacity of the glass per appearance). A transparent material keeps
  its full shine however low its opacity, so the glass's specular and roughness matter as much as
  its opacity.
- `puddleFade` is the level below which the water thins out to nothing.

To judge a change, hold a pose and look at it in both appearances (see Verification).

## Verification

- `JugCharacterTests` (14 tests): the file loads, samples and water weights match values taken from
  the model build, a file that is not the moves or whose water lists do not add up is refused, and
  the director's behaviour in the table above.
- `JugStageTests` (3 tests, inside the app on a simulator): the bundled model loads through
  `JugStage.load()` with all 50 joints, all 12 water blend shapes and every named part; the still
  pose on the model equals the director's, joint for joint; a tap moves the skeleton, an empty day
  draws no water and a hidden app holds the pose.
- `TodayScreenUITests`: the jug takes a tap, its value follows a pour and an undo, and an empty day
  fills from the first glass.
- The model file passes USD's format check with Apple's rules on, and renders of the director's
  poses on the model file match the source model.

Looking at it (Debug builds, on the Today fixtures):

- `-fixture-water <ml>` sets the day's water, `-jug-pose <move>:<seconds>` holds the jug at one
  moment of a move (`Idle:1`, `Hello:0.9`, `Cheer:0.75`); without it the jug is live.
- `bash iOS/scripts/capture-screenshots.sh` holds `Idle:1` on every capture, so Today is the same
  picture on every run, and with `CAPTURE_JUG_ONLY=1` captures only the close-ups
  `docs/screenshots/ios/today-jug-*.png` (idle, wave, bounce, empty, half, goal; Light and Dark).
  The close-ups are cut for the iPhone 17 screen (1206 x 2622 pixels); with another `DEVICE` the
  script skips them and says so.
- `JugWalkthroughUITests` walks the live jug through steps slowly enough to watch or record:

  ```bash
  xcrun simctl io <device id> recordVideo --codec h264 jug.mp4 &   # stop it with kill -INT
  TEST_RUNNER_JUG_WALKTHROUGH=wait,tap,add,undo TEST_RUNNER_JUG_PAUSE=3 \
    xcodebuild test -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge \
    -destination 'id=<device id>' \
    -only-testing:DailyChallengeUITests/JugWalkthroughUITests/testWalkThrough
  ```

  Steps: `wait`, `tap`, `add`, `undo`, `scroll`, `background`. `TEST_RUNNER_JUG_FIXTURE_WATER`
  sets the starting water. To cut stills from such a recording, pick frames by number; seeking by
  time misplaces frames in these variable-rate files.
- `xcrun simctl spawn <device id> log stream --level debug --predicate 'subsystem ==
  "app.daily-challenge.ios" AND category == "jug"'` shows "The 3D jug is ready after …" on a good
  load and the reason on a failed one.

## Simulator acceptance (28 December 2026)

Xcode 27.2 (27B52), iOS 27.0 (24A434) simulator, iPhone 17, on an Apple silicon Mac. Debug build on
fixtures only: no account, Keychain or network. The branch was written on Linux; this was the first
time the RealityKit view was compiled and run.

**Build.** One compile error: the moves' new `JugWater` type had the same name as the flat jug's
`JugWater` shape in `JugDrawing.swift`. It is now `JugWaterShapes`. The view compiled as written.

**Tests.** `xcodebuild test` on the whole scheme passes: 73 unit tests (66 Swift Testing tests,
among them the 13 for the moves and the director and the 3 new ones for the stage, and the 7 widget
render tests) and 24 UI tests, 2 of them new for the jug. The 8 skipped UI tests are the opt-in
captures (7 widget placements and the jug walkthrough). `bash scripts/ios-archive.sh --check` builds
the Release archive as 1.2 (16) with `Jug.usdz` and `JugClips.bin` inside; nothing was signed for
distribution or uploaded.

**After the review (later on 28 December).** iPhone build 1.2 (16) was then uploaded to TestFlight
for internal testing, from the state described above. The pull request's review afterwards led to
two changes in the app (the loader refuses a moves file whose water lists do not add up, and the
per-frame subscription no longer holds the stage) and one in the capture script (it takes the
close-ups only on the iPhone 17 screen). None of them changes what is drawn. With them the whole
scheme passes with 74 unit tests (67 Swift Testing tests, one more for the water lists, and the 7
widget render tests), 24 UI tests and the same 8 skipped; the jug was seen live in the simulator
again, and the capture script gave the 12 close-ups byte for byte as committed. Under a heavily
loaded Mac the script's 5-second wait can be too short (blank or flat-jug pictures, still exit 0);
`CAPTURE_WAIT=12` fixed it.

**What was checked, and what was seen.**

| Check | Seen |
| --- | --- |
| The 3D jug appears | Yes, on every launch. The log says "The 3D jug is ready after 0.24 seconds" (the model's own loading); from the launch command to that line took 2.7 to 3.1 seconds over 25 launches, nearly all of it the Debug app starting in the simulator. The flat jug stands in for the last quarter second, then fades over. No load error in any run. |
| Background | No rectangle: the card shows through in Light and Dark. |
| Framing | The whole jug with its boots stands in its slot on the shadow. The cheer's jump peaks about 15 points above the slot, inside the drawn area; the wave's kicked boot and the tipped spout stay in view. Sharp at 3x. |
| Light and colour | As first built the glass was opaque milky white and the water lavender (the model's materials under RealityKit's default light). With the look set in code the glass is see-through in both appearances, the water level reads at a glance, and the eyes are clear. Compared with `design/jug-3d/ref/today-jug.jpg`. |
| Water level | Looked at 0, 450, 1,350, 2,000, 2,250, 3,150 and 4,000 ml: the level matches the total. 0 ml shows an empty glass. |
| Idle | Breathes, glances about, blinks. |
| Tap | Waves (2.0 seconds), then idles. |
| A glass is added | Bounces (1.1 seconds) and the level rises with a slosh. |
| The glass that reaches the goal | Cheers (2.1 seconds): crouch, jump with a spin, happy eyes; the shadow stays on the floor. |
| Undo | The level drops; no other move. |
| Reduce Motion (the simulator's system setting) | Stands still: frames four seconds apart are identical. The level changes at once. Tap, add and undo start no move. |
| Home and back | Holds its pose while away. Afterwards it idles and a wave again takes 2.0 seconds: not frozen, not doubled. |
| Scrolling | The jug stays with its card. The recording averages 60 frames a second while Today scrolls. |
| Cost | About 14% of one core while Today shows, in the simulator's Debug build; the app's own work per frame is about 0.5% of that core, the rest is RealityKit drawing. 0% on History: nothing is drawn while Today is not shown. |

**Changed in this pass.**

- `JugWater` renamed to `JugWaterShapes`.
- The look moved into code (see How it is built), with one glass tint for the light card and one for
  the dark card; the jug re-tints when the appearance changes.
- Framing: slot 128 x 140 points (was 120 x 136), drawn area 176 x 196 (was 120 x 166),
  `metresPerPoint` 0.0016 (was 0.0019, so the jug is larger), `floorInset` 9, `centreX` 0.0085,
  `keyLightIntensity` 2,600 (was 1,800), multisampling on, lens effects off.
- No water at 0 ml, and a thinner puddle just above it.
- The load fails, and the flat jug stays, unless every joint, water blend shape and named part is
  found. Before, a model that fitted only in part would have shown.
- `-fixture-water` and `-jug-pose` for the fixtures, `JugStageTests`, two UI tests, the walkthrough,
  the capture script's held pose, longer wait and close-ups.

**Evidence.** `docs/screenshots/ios/today-jug-{idle,wave,bounce,empty,half,goal}-{light,dark}.png`
and the refreshed Today screens beside them (12 screens, Light and Dark; the taller jug also moves
the rows below it by a few points). Only these were committed from the full capture run. They show
the simulator's home indicator, which the older pictures of the other screens do not.

**Still open.**

- **Acceptance on a real iPhone has not been done.** Everything above is the simulator, whose
  renderer is not the phone's. To check on a phone: the look on a real display in both appearances,
  smoothness while scrolling and during a cheer, heat and battery over a few minutes on Today, the
  launch (how long the flat jug stands in), and the tap.
- At launch the flat jug shows for a moment and then fades into the 3D one. The two are drawn
  differently, so the change is visible; showing an empty slot instead is a design choice not made
  here.
- At 0 ml the tops of the legs show through the empty glass as two small pink bumps. Hiding them
  needs a change to the model (Blender was not available on this Mac, so the model was not rebuilt).
- In the middle of the empty glass there is a one-pixel blue speck at 3x.
- The model's own materials are no longer what the phone shows, so the Blender scene's look and
  the phone's look are tuned separately.
