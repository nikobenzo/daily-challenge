# The jug character on Today (iPhone)

On the iPhone the water jug is a 3D character. It stands and breathes, glances about and blinks,
and its water shows how much of the day's goal has been drunk. Today, the welcome screens and Day
is done draw it live; the [iPhone widgets](ios-widgets-look.md) and Journey use still pictures of
it. The Mac draws the same character ([On the Mac](#on-the-mac)); its flat jug (`WaterJugView`,
`JugDrawing`) is only a last stand-in there now.

## What it does

| When | The jug |
| --- | --- |
| Always | Stands in its idle loop, glances about and blinks. Its water lies level and calm. |
| No water yet | The glass is empty. |
| Below the goal | The surface stands where that share of the goal really stands in a glass of this shape. Every glass shows. |
| At the goal | The jug is full: the surface is at the lowest point of the rim. |
| A glass is added | A short bounce (`Boing`). The level rises to its new place in about a second; the surface is thrown, rocks back and settles. |
| The glass that reaches the goal | A cheer (`Cheer`) with happy eyes. Landing exactly on the goal spills nothing. |
| A glass that takes the day past its goal | The jug fills to the brim and what is over runs out at the lip: the surface runs up the spout, the drop there lets go a short stream that breaks into drops, they fall to the floor by the boots and are gone within 1.6 seconds. The goal's glass spills as the cheer's jump lands; every later glass spills as its bounce springs back. |
| A day above its goal, at rest | Brim-full, a heavier drop at the lip, a small puddle by the boots. |
| An entry is undone | Never spills. The jug stays brim-full until the day is below its goal, then the level falls and the puddle dries; no other reaction. |
| The goal changes | The level moves to the new share. Nothing spills. |
| It is tapped | A wave (`Hello`), where `wavesOnTap` is on. |
| It leans, tips, jumps or spins | The surface stays level with the ground, swings with the move and settles within two seconds. |
| `reactsToWater` is off | Only the level follows the water: no bounce, no cheer, no spill. |
| Reduce Motion (system or the app's setting) | Stands still with eyes open. The level changes at once; no water flies; a day above its goal shows the heavier drop and the puddle at once. |
| Low Power Mode, or the phone is hot | Stands still like Reduce Motion; the level takes a short ease (about a third of a second); no water flies; nothing is drawn between changes. |
| It cannot be seen (app not active, another tab, scrolled away, a sheet or alert over it) | Nothing is worked out and nothing is drawn. It carries on when it is seen again. |
| Its screen is being scrolled (a finger on it, or coasting) and it only idles | Nothing is worked out and nothing is drawn; the idle goes on from the same pose when the scroll stops. A move, moving water, a look or a change of face carries on to its end, and a blink that has begun ends first. |
| The model is loading | The still `JugFill0`…`JugFill8` for the day stands in and fades out over the first live frames. The live jug starts at the still's level and glides to its own. |
| The model cannot load, or does not fit the moves or the glass | The still stays. The reason is logged under subsystem `app.daily-challenge.ios`, category `jug`. |

VoiceOver reads "Water jug" (or "Four-litre water jug") and "3,150 of 4,000 millilitres", with
", goal exceeded" above the goal. The accessibility identifier is `water-jug`. See
[Today and Day is done](ios-today.md) for sizing, cues, expressions, gaze and the Debug gallery.

## The water

### Where the surface stands

The jug shows `min(1, millilitres / goal)` of what its glass holds to the brim. `JugVessel`
(`JugWater.swift`) turns that share into a height with a table the model's build wrote from the
glass's own shape: the height of the surface for 129 evenly spaced shares of the volume, from the
inside of the bottom to the brim. The brim is a full jug's surface, 0.4 mm of the model (a third of
a point on Today) under the lowest point of the rim, which is on the handle's side; the tip of the
spout is the rim's highest point.

Physics and readability agree, so nothing is bent: the level rises strictly with the water for any
goal and any glass. On Today (194 points tall, 4,000 ml, 450 ml glasses), measured in the simulator:

| Water | Surface above the glass's bottom | Rise |
| --- | --- | --- |
| 450 ml | 20.9 pt | +20.9 |
| 900 | 30.6 pt | +9.6 |
| 1,350 | 38.9 pt | +8.3 |
| 1,800 | 46.4 pt | +7.5 |
| 2,250 | 54.2 pt | +7.7 |
| 2,700 | 61.9 pt | +7.7 |
| 3,150 | 70.5 pt | +8.6 |
| 3,600 | 81.9 pt | +11.4 |
| 4,000 | 95.3 pt (the brim is at 95.9) | +13.5 |

The smallest rise is where the belly is widest. A glass of a twelfth of the goal or more shows as
4 points or more for goals of 1 to 5 litres (`JugWaterTests`). The welcome screens (300 points) and
Day is done (340) scale the same picture.

Before this the level was `progress × 0.85` of a ball that could not enter the neck: the goal's
water stood 70% of the way up and stopped there.

### Past the goal

`JugDirector.waterChanged(from:to:goal:)` decides. What a glass puts in above the goal is what runs
out: `(new − max(old, goal)) / goal`, as a share of `wholeSpill` (a tenth of the goal, about a
glass). Less spills fewer drops, down to three. Only more water spills, only where the jug reacts
to water, and never with Reduce Motion or in the saving presentation.

A day above its goal is recognisable when nothing moves: the jug is brim-full, the drop at the lip
hangs 1.42 times as large, and a small puddle lies on the floor by the boots. The stills and the
widgets do not show this; they show `JugFill8`.

A spill is bounded. There are 8 pieces, made when the model loads and used again for every spill;
each lives 1.1 seconds at most and the last leaves the lip after 0.5, so nothing is in the air
after 1.6 seconds. They fall under a fixed pull; there is no physics engine and nothing is made
while they fall.

### How it moves

The surface is a flat plane that stays level with the ground, in the glass's own space
(`JugWaterSurface`). `JugWaterMotion` moves it with two damped springs, not a fluid: one leans the
plane when the jug changes speed or turns, the other lets the level dip when the jug drops. A glass
arriving throws the surface; the level itself eases to its place and never overshoots.

`JugWaterMesh` draws the water as one mesh of 5,256 triangles: the wall of the glass up to the
surface, and the surface. It is written again only when it has to be. While all the water lies in
the belly, which is a ball, the mesh is turned about the ball's middle instead (the same water,
exactly, for the cost of one transform): a standing jug below about 87% full writes nothing. In the
neck it is written again when the surface has moved by more than a tenth of a point.

### The still pictures

`JugFill0`…`JugFill8` (`iOS/Shared/Brand.xcassets`, made in
[design/brand-art](../design/brand-art/README.md)) show eighths of the goal with the same water, so
the still and the live jug agree at the swap. They are used in three places, which do not round
alike:

| Where | Which still |
| --- | --- |
| Today, the welcome screens, Day is done, while the model loads or if it fails (`JugCharacterView.Still`) | 0 only with no water, 8 from the goal on, else the nearest eighth from 1 to 7, a tie going up |
| Widgets (`WidgetJugLevel`) | The same, a tie going down |
| Journey (`JourneyScreen`) | Eighths rounded down, 7 at most; a finished day shows `JugHappy` |

So at an exact tie (2,250 of 4,000) Today's stand-in shows 5/8 and the other two 4/8, and Journey
shows up to one eighth less than the day holds (450 of 4,000 is the empty jug there). The widget
and Journey are not the jug's code and were left as they are.

## Light on the phone

- **Not seen, not drawn.** `JugCanvasView` stops its clock when the model has not loaded, the view
  is in no window, the scene is not active, something is presented over it (its tint is dimmed), or
  the screen says it is not visible or it is scrolled out of view (`trackerPopupVisible`,
  `onScrollVisibilityChange`). A stopped clock means no work at all.
- **Not idling while the screen scrolls.** `PhoneScreen` tells a `JugScroll` when its scroll view
  starts and stops moving (`onScrollPhaseChange`; a finger resting on the page counts). The object
  is not observable, so no view is worked out again for it; it tells the jug's stage, and the
  canvas stops its clock for as long as `JugStage.waitsForScroll` holds: the jug has been shown,
  only the idle loop runs, no blink is under way and no frame is owed to anything else (the end
  of a move, a new size, a new tint, a frame the layer had no picture for). The clock starts
  again with a step of no time, so the idle goes on where it stopped. This is a rest like any
  other (`Rest.scrolling`), never the failure path: a jug that cannot be drawn says
  `cannotDraw` first, and a missed frame is asked for again whatever the screen does.
- **The clock follows the jug.** `JugDirector.pace` is `still`, `idle` or `lively`. The display
  link is asked for 30 frames a second for the idle loop and 60 while a move plays or water moves,
  and is paused when nothing moves (Reduce Motion, the saving presentation, a held pose). It is
  never asked for 120. `RealityView` offers none of this: it draws every frame of the screen's
  refresh while it is in a window. So the jug is drawn with `RealityRenderer` into a `CAMetalLayer`
  under a `CADisplayLink` (`JugCanvas.swift`).
- **Saving.** `JugPower` listens for Low Power Mode and for a thermal state of serious or critical.
  Either one gives the cheapest presentation: the pose is held, there is no idle loop, the level
  takes a short ease, no water flies, and a frame is drawn only when something changed. Tests hand
  it their own notification centre and reading; `.environment(\.jugSavingOverride, true)` forces
  it for one jug and the Debug argument `-jug-low-power` for the app.
- **Nothing is made per frame.** The director, the level and the slosh write into a frame that is
  used again (`advance(by:into:)`); the presenter keeps its three pictures in room made once.
  `design/jug-3d/tools/frame_cost.sh` proves it on an optimised build: 1,500 frames, 0 allocations.
- **Loading does not hold up a touch for long.** Once the model has arrived, what is left runs on
  the main thread: the water and the spill's pieces, the lights, the renderer, the first frame. Each
  takes a turn of its own (`JugStage.load`, `JugCanvasView.tick`), so a touch or a scroll is
  answered in between. In a Debug build in the simulator the longest of these turns is the first
  frame, about a tenth of a second.

Measured costs are in "The water" under Acceptance below.

## If the phone cannot draw it

The still picture lies under the live jug from the start (`JugCharacterView.body`) and is taken
away only when a first frame has been shown. A jug that cannot be drawn leaves it there, at the
day's level, and it goes on following the day as any picture does. Four things end that way:

| What goes wrong | Caught in |
| --- | --- |
| The model does not load, does not fit the moves or the glass, or its water cannot be made | `JugStage.load` |
| The layer has no Metal device, or RealityKit's renderer cannot be made | `JugCanvasView.makeRenderer` |
| The layer has no picture to draw into, twice running | `JugCanvasView.draw` |
| Drawing a frame throws | `JugCanvasView.draw` |

Each is for good for that jug. The clock is taken away and the renderer and the model are let go
(`JugCanvasView.cannotDraw`, `JugStage.drawingFailed`), one line goes to the log, and the phone is
asked for nothing more, whatever the day, the screen or the app does next: no try on a later frame,
a tap, a new glass, a change of size or a return to the app. A jug made anew (the next launch, a
screen built again) tries once. A load that SwiftUI cancels because its screen went away is not a
failure; the jug loads when the screen is back.

Two limits. The layer waits up to a second for a picture before it says there is none, on the main
thread, so that one failure can hold Today for up to two seconds before the still is there to stay.
And RealityKit gives the code no error for a frame it accepted and did not finish; unfinished
frames can only show up as that same shortage, once the layer's three pictures are all held. That
case has no test.

`-jug-fault <water|layer|renderer|drawable|frame>` on a Debug fixture launch takes one of them away
(`JugFault`); a release build has no such switch.

## How it is built

- `iOS/DailyChallenge/Jug/Jug.usdz` is the model: one 50-joint skeleton, the glass, handle, drop,
  eyes and boots. It carries no animation and no water.
- `iOS/DailyChallenge/Jug/JugClips.bin` (version 2) holds every move as joint samples at 30 a
  second, the rest pose, and the inside of the glass: a grid of 37 × 72 points, the level table,
  the brim, the spout. `JugClipLibrary` (`JugClips.swift`) reads it and refuses a file it does not
  understand, including one whose glass does not add up.
- `JugDirector` (`JugDirector.swift`) decides the pose, the water, the spill and the pace for each
  frame. Each joint belongs to exactly one of three layers (body 18, face 30, gaze 2), so a body
  move, an expression and the eyes' glance mix without touching each other. It has no UI and no
  RealityKit in it.
- `JugWater.swift` is the water without any drawing: `JugVessel`, `JugWaterMotion`, `JugSpill`.
  `JugWaterMesh.swift` draws it: the water's mesh (`LowLevelMesh`), the spill's pieces and the
  puddle.
- `JugStage` (`JugCharacterView.swift`) loads the model, checks that it fits the moves and the
  glass, and puts each new frame on it. `JugCanvas.swift` draws it and keeps the clock.
  `JugCharacterView` is the SwiftUI view a screen uses. The soft shadow under the boots is a SwiftUI
  ellipse behind the picture, so it stays on the floor when the jug jumps.
- The look is set in code, in `JugStage`: a key light and a small studio light of its own, water,
  handle and drop in the brand's cobalt, and the glass as one see-through layer tinted for the
  ground behind it. It finds the parts by name (`Jug_Glass`, `Jug_Handle`, `Jug_Drop`).

The model and both files are built by the scripts in [design/jug-3d](../design/jug-3d/README.md).

## Tuning

Everything is a named constant with a comment beside it.

- **The level and the slosh** (`JugWaterMotion`): `rise` and `savingRise` (how fast the level gets
  there), `sloshFrequency` and `sloshDamping` (how the surface swings and how long it rings),
  `carry` and `swing` (how much a move throws it), `steepest` (the most it leans), `bobFrequency`,
  `bobDamping`, `weight`, `deepestBob` (the level's own dip), `pourKick` (how hard a glass stirs
  it), `surgeLean`, `surgeIn`, `surgeHold`, `surgeOut` (the run up the lip when it overflows).
- **The spill** (`JugSpill`): `pieces`, `life`, `releases`, `sizes`, `outward`, `upward`,
  `sideways`, `gravity`, `splash`.
- **When and how much** (`JugDirector`): `glassSpillDelay`, `goalSpillDelay`, `wholeSpill`,
  `heavyDrop`, `swellTime`, `dropReach`, `puddleDrift`, `puddleTime`.
- **Drawing the water** (`JugWaterMesh`, `JugSpillPieces`): `body`, `surface` and `glow` (the
  water's colours), `unseen` (how far the surface may move before the mesh is written again),
  `puddleReach`, `puddleDepth`, `puddleOpacity`, `flattened`, `drawnOut`, `longest`.
- **Framing, light and colour** (`JugStage`): `metresPerPoint`, `viewSize`, `floorInset`,
  `centreX`, `shadowWidth`, `keyLightIntensity`, `studioExponent`, `cobalt`, `glassOnLight`,
  `glassOnDark`, and `idleRate` and `livelyRate` (the clock).

The shape of the glass is not tuned here: it comes from `design/jug-3d` (`jug/vessel.py`,
`tools/export_water.py`). After a change to the water's look, draw the stills again
(design/brand-art) so the stand-in and the live jug still agree.

## Verification

- `JugCharacterTests` (21 tests): the moves load, samples and the glass match values taken from the
  model build, a file that is not the moves or whose glass does not add up is refused, and the
  director's moves, faces and glances.
- `JugWaterTests` (14 tests): the level is where that share really stands; empty at nothing, full
  at the goal and strictly rising for any goal and glass; every glass shows at Today's size; the
  overflow rules (the goal's glass, each later glass, exactly on the goal, undo, a little over);
  Reduce Motion and saving; the surface stays level and settles within two seconds; the pace; the
  power switch with injected readings; no table is copied while the jug runs.
- `JugStageTests` (17 tests, inside the app on a simulator): the bundled model loads with every
  joint and part and its water fits its glass; the still pose and a brim-full jug on the model;
  a hidden jug does nothing at all; saving draws only on a change and spills nothing; water past
  the goal runs over only for a jug that reacts to water; the water is turned, not written, in the
  belly, and stands where it was asked; the live jug takes over at the still's level; every
  stand-in picture is in the app; each leg ends in the wall of the glass, just outside the bowl.
  Each failure is injected (no Metal device, no renderer, no picture to draw into, a frame that
  throws over a jug that was showing, water that cannot be made) and must leave the still picture,
  the clock gone, the model let go and not one more request to the phone after a tap, a move, new
  water, a new size and a return to the app; a cancelled load is not a failure; the canvas draws
  at the screen's own scale, in the layer's format and colour space, and follows its size.
- `TodayScreenUITests`: the jug takes a tap and its value follows a pour and an undo.

Looking at it (Debug builds, on the Today fixtures):

- `-fixture-water <ml>` sets the day's water. `-jug-pose <move>:<seconds>` holds the jug at one
  moment of a move (`Idle:1`, `Hello:0.9`, `Cheer:0.75`); `-jug-still` shows the stand-in;
  `-reduce-motion` and `-jug-low-power` show those presentations; `-jug-fault <name>` makes the
  live jug fail in one way (see "If the phone cannot draw it").
- `-jug-meter` makes the jug say in the log what it draws:

  ```text
  jug meter: 60 ticks, 60 frames drawn and 60 shown in the last second, at most 21 ms between two, the water written again in 44
  jug meter: the clock stands, the jug is in no window
  jug meter: the clock stands, the screen is scrolling and the jug only idles
  ```

  Read it with `xcrun simctl spawn <device id> log stream --predicate 'subsystem ==
  "app.daily-challenge.ios" AND category == "jug"'`. The same log shows "The 3D jug is ready after
  …" on a good load and the reason on a failed one.
- `JugWalkthroughUITests` walks the live jug through steps slowly enough to watch or record:

  ```bash
  xcrun simctl io <device id> recordVideo --codec hevc jug.mp4 &   # stop it with kill -INT
  TEST_RUNNER_JUG_WALKTHROUGH=wait,add@2.6,add@4.5,undo TEST_RUNNER_JUG_FIXTURE_WATER=3600 \
    TEST_RUNNER_JUG_ARGUMENTS="-jug-meter" \
    xcodebuild test -project iOS/DailyChallenge.xcodeproj -scheme DailyChallenge \
    -destination 'id=<device id>' \
    -only-testing:DailyChallengeUITests/JugWalkthroughUITests/testWalkThrough
  ```

  Steps: `wait`, `tap`, `add`, `undo`, `scroll`, `away` and `back` (scrolled out of view, and
  back), `tab`, `alert`, `background`; `step@seconds` gives one step its own pause. After each step
  it prints what the day holds and when, and with `TEST_RUNNER_JUG_SHOTS=<folder>` it saves a
  picture. Use those to check a recording: the simulator's recorder stamps frames unevenly, misses
  a change that lasts one frame, and with `--codec h264` on a busy Mac has left out whole seconds.
- `python3 design/jug-3d/tools/level_ladder.py measure <folder>` measures the surface in Light
  screenshots of Today (`full-<ml>.png`, taken with `-jug-pose Idle:1 -fixture-water <ml>`), and
  `sheet` lays them side by side.
- `design/jug-3d/tools/app_cost.sh <device id> <seconds>` reads the running app's instructions,
  energy and memory; `walk_cost.sh` does it for each step of a walkthrough (after `xcodebuild
  build-for-testing` into the derived data folder it is given); `frame_cost.sh` counts allocations
  in the app's own per-frame code.
- `bash iOS/scripts/capture-screenshots.sh` holds `Idle:1` on every capture, so Today is the same
  picture on every run.

## Acceptance

### The legs in an empty jug, and a jug the phone cannot draw (29 December 2026)

Before build 1.2 (18). The same Xcode, simulator and Mac as below; fixtures only. **Nothing here
ran on a real iPhone**, the new drawing path least of all (see Still open).

**The legs.** Build 1.2 (17) had them too: with no water the round top of each leg stood in the
bowl, 13 × 8.3 points on Today (83 square points), Light and Dark. Each leg now ends in the wall
of the glass. What shows of it there, 13 × 2.7 points (29 square points), is what every level with
water has always shown; nothing stands in the bowl, through the idle sway either. Twelve amounts
against the commit before, Light and Dark: at each of the eleven with water about 750 pixels of
the screenshot differ at all and 26 to 30 by more than a tenth of the range, inside 48 × 7 points
at the hips; the rest is the same pixel for pixel. The stills were drawn again, and the empty one
shows what the live jug shows (it was retouched to show no legs in the glass at all). Nothing is
added to a frame: it is the model file that changed.

**A jug that cannot be drawn.** Each of the five failures, injected on Today at 3,150 ml, leaves a
screen that is pixel for pixel the one `-jug-still` gives, and one line in the log. A walk with no
picture to draw into (three glasses, an undo, a tap, a scroll, a change of tab, the background and
back, a glass) kept the still at the day's level, 7/8 and then 8/8, and logged the failure once.

**Tests.** `xcodebuild test` on the whole scheme passes at the first run: 170 unit tests (156
Swift Testing tests, 52 of them the jug's, and 14 XCTest tests) and 45 UI tests; 8 more UI tests
are opt-in and were skipped.

### The water (28 December 2026)

After the owner's test of build 1.2 (17): past 3,000 ml the jug did not look as full as it was, and
past 4,000 it stayed where it was and nothing spilled. Xcode 27.2 (27B52), iOS 27.0 (24A434)
simulator, iPhone 17, on an Apple M3 Pro Mac. Fixtures only. **Not checked on a real iPhone.**

**Tests.** `xcodebuild test` on the whole scheme passes: 164 unit tests (150 Swift Testing tests,
46 of them the jug's, and 14 XCTest tests) and 45 UI tests. 8 more UI tests are opt-in and were
skipped (7 widget placements and the jug walkthrough). `swift build` and `swift test` at the root
pass (275 tests). The first full run failed one UI test, `WelcomeUITests`' new person: see the
welcome's hand-over under Still open.

**Seen, Light and Dark.** Twelve amounts from 0 to 4,900 ml side by side: nine plainly different
levels, full at the goal, and the heavier drop and the puddle above it. From empty: eight glasses,
the goal's glass (cheer, then a small spill as it lands), two more (a bounce and a spill each),
three undos (nothing moves for the first two, the third lets the level fall and the puddle dry).
Reduce Motion: the same day's states with nothing moving. Low Power: the pose held, the level
eased, no drops.

**Measured** (the app's own code optimised, Debug configuration; before is the branch's base):

| | Before | After |
| --- | --- | --- |
| The goal's water, share of the way to the brim | 70% | 99% |
| Smallest rise for a 450 ml glass on Today | 6.6 pt | 7.5 pt |
| Standing on Today, 3,150 ml | 760 M instructions/s, 170 mW, 56 MB | 362 M/s, 67 mW, 54 MB |
| Eight glasses from empty | 1,808 M/s, 588 mW | 1,664 M/s, 518 mW |
| Six glasses past the goal | 1,611 M/s, 503 mW (a bounce) | 1,541 M/s, 477 mW (bounce and spill) |
| Low Power, standing | as standing | 7 M/s, 1 mW |
| Reduce Motion, standing | 336 M/s, 53 mW | 7 M/s, 1 mW |
| Frames a second: standing, a pour, a spill | 60, 60, 60 | 30, 60, 60 |
| From the launch command to the ready jug | 2.64–2.70 s | 2.57–2.61 s |
| Allocations in the director, level and slosh | not counted | 0 in 1,500 frames |

Instructions and energy are the yardstick because lighter work runs on the Mac's slower cores and
then takes more CPU time for the same work. What is left while standing is RealityKit moving the
skin on each drawn frame, which the simulator does by a slow path of its own.

### The first pass (28 December 2026, build 1.2 (16))

The record of the first time the RealityKit view ran. Where it and the sections above disagree,
the sections above are right: since then the stand-in became the `JugFill` stills, the sizes
changed with Soft 3D, the picture is drawn with `RealityRenderer`, and the app draws the water
itself. Its "Water level" row was wrong, as the owner's test showed.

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

## Still open

- **Acceptance on a real iPhone has not been done.** Everything above is the simulator, whose
  renderer is not the phone's. To check on a phone: the level against the table above, a spill, a
  minute of scrolling Today, heat and battery over a few minutes, Low Power Mode switched on and
  off while Today shows, and an iPhone 11 or SE for the same.
- **The drawing path has not run on a phone** (`RealityRenderer` into a `CAMetalLayer`). What the
  simulator could not show: the jug's colours and the glass's see-through edge on a phone's own
  display, in Light and Dark (in the simulator the picture is `RealityView`'s to within a level of
  255); whether a frame handed to the renderer just before the app leaves the foreground can be
  finished after it has left (no frame is started once the scene is not active); how often a
  phone has no picture to draw into. If any of it fails outright, the still picture stays (see
  "If the phone cannot draw it").
- The renderer, the model and the layer's three pictures are kept for as long as the jug's screen
  exists, also while it is hidden or the app is in the background: about 27 MB more than the still
  picture needs, in the simulator. Nothing lets them go after a time, and nothing answers a memory
  warning.
- The frame rates asked for (30 standing, 60 moving) are a request; what a phone gives was not
  seen.
- A full jug still writes its water's mesh on about three of four idle frames (the neck is no ball,
  so it cannot be turned instead).
- The puddle and a landed drop while it fades use RealityKit's `OpacityComponent`, which may cost
  an extra drawing pass. Nothing could be measured of it in the simulator.
- In the second in which a UI test taps, the jug's clock showed waits of 42 to 108 ms; the test's
  own queries run on the app's main thread just then. Whether a finger's tap costs a frame was not
  measured.
- Journey and the widgets round the still's level differently from Today (see The still pictures).
- For nearly two seconds after "Go to Today" at the end of the welcome, a touch on Today is not
  taken: the welcome's last scene is still folding away over it (`WelcomeRoot`). This is not the
  jug's and was left as it is. It showed because the lighter jug lets a UI test reach its next tap
  sooner; `WelcomeUITests` now waits for the hand-over before it taps Undo.
- Under the welcome's cover Today's jug cannot know that it is hidden, so it runs its idle loop
  there.
- With an empty bowl, a leg swung far out (the wave, the walk, sleep, thirsty) still shows pink
  in the bowl: the hose itself passes through the wall there. In the wave it is 78 square points
  on Today where it was 106 (Dark: 85 where it was 112), and its end is cut off where the old one
  was round; the other moves were judged by eye only. Standing, nothing of a leg is in the bowl:
  the model's legs end in the wall of the glass (`seat_app_legs.py`), and that end, 13 × 2.7
  points, shows through the glass at every level, the empty one too. Ending both needs the hips
  moved out of the wall: a Blender build and new moves.
- `design/jug-3d/tools/export_app_assets.py` writes the glass for a full Blender build but has not
  been run since it was changed (no Blender on the Mac this was written on). The app's files were
  brought up to date by `export_water.py` and `strip_app_water.py`.
- `level_ladder.py measure` reads Light captures only.

## On the Mac

The Mac's redesign of 31 December 2026 ([design system](design-system.md)) brings the same jug to
the menu-bar popup. It is built on branch `mac-toy-direction` and not released.

**What is shared.** `Sources/DailyChallengeProof/Jug/JugDirector.swift`, `JugClips.swift` and
`JugWater.swift` are relative symlinks to the iPhone's own files, so the moves, the faces, the
water and every rule under "What it does" are one code. The model, the moves and 28 still pictures
(`JugFill0`…`JugFill8` and the five poses `JugCheer`, `JugHappy`, `JugHello`, `JugJump` and
`JugSleep`, each light and dark) stay in the iPhone's folders; `scripts/build-proof.sh` copies
them into the app's `Contents/Resources/Jug/` and stops if one is missing (`MacJugAssets`).

**What is the Mac's own.** `MacJugView` is the port of `JugCharacterView`, with `MacJugStage`
(the iPhone's `JugStage`), `MacJugCanvas` (an `NSView` on a `CAMetalLayer` under the view's own
display link), `MacJugWaterMesh` and `MacJugPower`. `JugActor` wraps it for the Mac's screens: it
stands the jug on a flat floor disc (`ToyFloor`) and turns the soft shadow off. Today's jug is 176
points tall and waves when clicked; the one on Journey's path is 74 points, with no floor and no
wave; the day-done scene (216) and the welcome window (150) show it cheering.

| When | The jug on the Mac |
| --- | --- |
| macOS 15 and later | Drawn live. |
| macOS 14 | The still picture for the day's water, or for the pose a scene asks for. It lacks what the water is drawn with. |
| Reduce Motion | A jug asked for a pose (day done, the welcome's celebration) is that pose's still picture. Today's jug stands still, as on the iPhone. |
| It cannot be drawn | The still picture stays, for the same four reasons as on the iPhone. |
| The still pictures are not found (a development run outside the source tree) | The flat drawn jug (`WaterJugView`), which otherwise remains only for the motion fixture and its tests. |
| Low Power Mode, or the Mac is hot | Stands still and is drawn only when something changes (`MacJugPower`). |

It moves only where `\.trackerPopupVisible` is true; the value is false unless a screen sets it,
and the welcome window sets it itself. It idles at 30 frames a second and moves at 60. Its clock
stops when nothing moves and when it cannot be seen: the popup is closed, hidden or wholly
covered, the app is hidden, its screen says it cannot be seen, or it is scrolled out of view.

VoiceOver reads the iPhone's words. The log's subsystem is `app.daily-challenge.proof`, category
`jug`. The Mac's tests are `MacJugTests` and the opt-in `MacJugSnapshotTests` in
`Tests/TrackerInterfaceTests/`.

**Known gaps against the iPhone.**

- The idle loop does not pause while its screen scrolls: `JugScroll` is not ported. A jug
  scrolled out of view does stop.
- Only a wholly covered or hidden window stops the clock, so a popover over the jug does not.
  The one exception: Today's jug is told it cannot be seen under the day-done scene.
- The fixture launch arguments (`-jug-pose`, `-jug-still`, `-jug-fault`, `-jug-low-power`) are
  not ported. A test takes a part away through `MacJugStage.injected` instead.
- The meter is switched on differently: start the app with `-JugMeter YES` and it logs ticks and
  frames each second, and when and why the clock stops.

**Not verified on the Mac.** A run on macOS 14. Reduce Motion and VoiceOver by a person. A
WindowServer capture of the live jug: the [real-popup probe](appearance-verification.md#real-popup-probe)
ran without Screen Recording permission, so its pictures hold the jug as its own renderer drew
it, laid into the window's drawing (`"capture": "cacheDisplay+jug"`). No cost or energy
measurement is recorded for the Mac.
