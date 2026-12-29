# The jug, as a 3D model

The source of the jug character on the iPhone's Today screen. The model is not drawn by hand in
Blender: Python scripts build it, so every change is a change to a script and the result is
repeatable. See [docs/jug-character.md](../../docs/jug-character.md) for how the app uses it.

- `jug/` builds the parts (`parts/body.py`, `eyes.py`, `boots.py`), the skeleton (`rigbase.py`) and
  the moves (`clips.py`). `spec.py` holds the sizes and colours. `vessel.py` describes the inside of
  the glass, which the app fills with water itself.
- `tools/` holds the build and the checks. `ref/` is the artwork the model was matched to.
- `viewer/` is a web page for turning the model around and trying its moves.

## Build

Blender 4.5 LTS; nothing else. `./bl` finds it on the PATH, in `/Applications` on a Mac, or through
`JUG_BLENDER`. A full build takes a few minutes and about 3 GB of RAM, so `./bl` lets one Blender run
at a time (with `flock`, or `python3` where there is no `flock`) and makes the command fail when a
script stops on an error. The build stops before writing any file if the skeleton breaks the part
contract in `jug/rigbase.py` or the moves' axis check fails.

```bash
./bl -b -P tools/build_jug.py            # out/jug/jug.blend, jug.usdz (with timeline), out/app/Jug.usdz, viewer/jug.glb + jug.json
./bl -b -P tools/export_app_assets.py    # out/app/JugClips.bin and JugGolden.json, from the two files above
python3 tools/strip_app_water.py out/app/Jug.usdz out/app/Jug.usdz   # the app draws the water itself
python3 tools/seat_app_legs.py out/app/Jug.usdz out/app/Jug.usdz     # the legs end at the glass (below)
cp out/app/Jug.usdz out/app/JugClips.bin ../../iOS/DailyChallenge/Jug/
```

`JugGolden.json` lists the sample values that `iOS/DailyChallengeTests/JugCharacterTests.swift` checks;
after a change to the skeleton, the moves or the glass, copy the new values into that test.

### The water, without Blender

The app does not use the model's water mesh. It fills the glass's inner shape, which `jug/vessel.py`
works out with numpy alone from the numbers in `jug/parts/body.py`: a grid of 37 × 72 points on the
inside of the glass, in the space of the `body` joint, and the height the surface stands at for each
of 129 evenly spaced shares of the volume (docs/jug-character.md says how the app uses them). Two
tools bring the app's files up to date without a Blender build:

```bash
python3 tools/export_water.py ../../iOS/DailyChallenge/Jug/JugClips.bin   # rewrites the water's section in place, as version 2
python3 tools/export_water.py --facts --golden golden.json                 # the vessel's numbers, and the values for the app's test
python3 tools/strip_app_water.py <Jug.usdz> <out.usdz>                     # takes the model's own water mesh out (needs Xcode's usdcat, usdzip, usdchecker)
```

Both need only `numpy` (and Xcode for the second). The files in `iOS/DailyChallenge/Jug/` were last
made this way, from the build before: the joint samples and every other part of the model are byte
for byte what that build wrote. `tools/export_app_assets.py` writes the same water section through
the same `vessel.section`, but that path has not been run since it was changed: the Mac it was
written on had no Blender 4.5. Run a full build before relying on it.

### The legs at the glass, without Blender

The build ends each leg's hose in a ball around its hip, and the hip sits in the wall of the glass,
so 6 mm of that ball lie inside the bowl. The design renders hide it under a puddle that is there
even at 0 % (`spec.WATER_MIN_Z`). The app's water is truthful: an empty jug has none, and the two
balls showed through the empty glass as pink bumps, 13 × 8 points each on Today.

```bash
python3 tools/seat_app_legs.py <Jug.usdz> <out.usdz>   # needs Xcode's usdcat, usdzip, usdchecker; no Python packages
```

It ends each hose where it meets the belly: the 152 points of a leg that lie in the bowl or within
1.5 mm of it are put on the hose's own wall inside the glass's wall and follow `cog`, the joint the
belly's ball is centred on, and the 146 faces that closed the hose's end are taken away. The points'
order, the skeleton and every other part of the file stay as they are; it checks that itself, and
run on a seated file it changes nothing. The app's `Jug.usdz` was made this way from the file
before, and `JugStageTests` holds the result (no point of a leg nearer the belly's centre than the
glass).

What it does not mend: in a move that swings a leg far out (the wave, the walk, sleep, thirsty) the
hose itself still passes through the wall, and that part shows in an empty bowl. Moving the hips out
of the wall would end it; that is a change to `jug/parts/boots.py` and the skeleton, a full build
and new moves.

## Checks

```bash
./bl -b -P tools/check_usdz.py -- out/app/Jug.usdz     # USD's own format check with Apple's rules on
./bl -b -P tools/render_stills.py -- poses,faces       # stills of the source scene, into out/jug/stills/
# Opens the timeline file alone and renders chosen moments (clip:how far through it):
./bl -b -P tools/usd_roundtrip.py -- out/jug/jug.usdz viewer/jug.json out/check Walk:0.3,Face_Happy:1.0
# Draws joint poses and water weights given as JSON on out/app/Jug.usdz, through the app's camera
# (read from JugCharacterView.swift at each run):
./bl -b -P tools/app_pose_render.py -- scenario.json out/check
```

`check_usdz.py`, `body_check.py` and `app_pose_render.py` end with a non-zero exit code when what
they check is wrong. Each script's header says what it reads and writes. The other files in `tools/`
are the previews and measurements used while the parts were being shaped. `app_pose_render.py` draws
the model's own water from blend-shape weights, so it shows water only on a model that still has it
(`out/app/Jug.usdz` before `strip_app_water.py`).

Checks of the app itself, on a simulator (docs/jug-character.md, "How to check"):

```bash
python3 tools/level_ladder.py measure <screenshots> --profile profile.json   # where the surface stands in each screenshot, in points
python3 tools/level_ladder.py sheet <screenshots> ladder.png                  # the screenshots side by side, cropped and labelled
tools/app_cost.sh <simulator id> 20 idle                                      # share of one core and memory of the running app
tools/walk_cost.sh <simulator id> <derived data> "wait@4,add@2,add@2" 3150    # the same for each step of the walkthrough UI test
tools/frame_cost.sh                                                           # the jug's own per-frame code, optimised: allocations and time
```

## What the files are

| File | For |
| --- | --- |
| `out/app/Jug.usdz` | The app: the model with its 50-joint skeleton, no timeline. The build also writes a water mesh with 12 blend shapes into it; `tools/strip_app_water.py` takes that out for the app, and `tools/seat_app_legs.py` ends its legs at the glass. |
| `out/app/JugClips.bin` | The app: every move as joint samples at 30 a second, plus the inside of the glass for the water (`jug/vessel.py`). Format in `tools/export_app_assets.py`. |
| `out/jug/jug.usdz` | The same model with all moves end to end on one timeline, to open in Quick Look. |
| `viewer/jug.glb`, `viewer/jug.json` | The web viewer, and the list of moves with their frame ranges. |

Blender's USD export drops the glass's transmission, so the build gives the glass plain opacity
(`USD_GLASS` in `tools/build_jug.py`) for the two USD files.

## The viewer page

`viewer/` is the whole page: serve the folder as it is (for example `python3 -m http.server` inside
it) after a build has written `jug.glb` and `jug.json` into it. Without those two files the page
shows its still pictures (`viewer/img/`, chosen renders from `tools/render_stills.py`) and says the
model did not load. three.js 0.170.0 comes from a public CDN at that exact version, so the page needs
a network connection, as its font already does.
