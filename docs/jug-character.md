# The jug character on Today (iPhone)

On the iPhone's Today screen the water jug is a 3D character. It stands and breathes, glances
about and blinks, and its water follows the day's total. The Mac app and the widgets keep the flat
jug (`WaterJugView`, `JugDrawing`).

## What it does

| When | The jug |
| --- | --- |
| Always | Stands in its idle loop, looks around and blinks twice every six seconds. |
| The day's water changes | The level eases to the new total. A full jug is the day's goal; the level stops at 85% of the glass so the surface stays visible. |
| A glass is added | A short bounce (`Boing`) with wide eyes. |
| The glass that reaches the goal | A cheer (`Cheer`) with happy eyes. Glasses after the goal bounce. |
| An entry is undone | The level drops; no other reaction. |
| It is tapped | A wave (`Hello`). |
| Reduce Motion (system or the app's setting) | Stands still with eyes open; the level changes at once and the surface does not move. |
| The app is not on screen | Holds its pose (`trackerPopupVisible`). |
| The model cannot load | The flat jug stays, and the reason is logged under category `jug`. |

VoiceOver reads the same label and value as the flat jug. The accessibility identifier is still
`water-jug`.

## How it is built

- `iOS/DailyChallenge/Jug/Jug.usdz` is the model: one 50-joint skeleton and 12 blend shapes on the
  water. It carries no animation.
- `iOS/DailyChallenge/Jug/JugClips.bin` holds every move as joint samples at 30 a second, the rest
  pose and the tables that turn a water level into blend shape weights. `JugClipLibrary`
  (`JugClips.swift`) reads it and refuses a file it does not understand.
- `JugDirector` (`JugDirector.swift`) decides the pose for each frame. Each joint belongs to exactly
  one of three layers (body 18, face 30, gaze 2), so a body move, an expression and the eyes' glance
  mix without touching each other. The director has no UI or RealityKit in it and is covered by
  `iOS/DailyChallengeTests/JugCharacterTests.swift`.
- `JugCharacterView` (`JugCharacterView.swift`) draws it: a RealityKit `RealityView` with its own
  camera and one light, which puts the director's joints on the skeleton once per drawn frame. The
  app moves the joints itself, rather than playing the file's animation, because RealityKit plays
  one animation on a skeleton at a time and the three layers have to mix.

The model and both files are built by the scripts in [design/jug-3d](../design/jug-3d/README.md).
The model's moves that Today does not use yet (walk, dance, jump, pour, sleep, thirsty, and the
sleepy, sad and focused faces) are already in `JugClips.bin`.

## Tuning

The framing is set in `JugStage` (`JugCharacterView.swift`): `metresPerPoint` is the jug's size,
`viewSize` the drawn area (taller than the layout slot, so a jump has headroom), `floorInset` where
the boots stand, `keyLightIntensity` the light. The glass's opacity comes from the model file
(`USD_GLASS` in `design/jug-3d/tools/build_jug.py`).

## Verification

- `JugCharacterTests` (13 tests): the file loads, samples and water weights match values taken from
  the model build, and the director's behaviour in the table above.
- The model file passes USD's format check with Apple's rules on, and renders of the director's
  poses on the model file match the source model.
- Acceptance on a simulator and on a real iPhone is recorded below once done.
