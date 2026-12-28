# The jug, as a 3D model

The source of the jug character on the iPhone's Today screen. The model is not drawn by hand in
Blender: Python scripts build it, so every change is a change to a script and the result is
repeatable. See [docs/jug-character.md](../../docs/jug-character.md) for how the app uses it.

- `jug/` builds the parts (`parts/body.py`, `eyes.py`, `boots.py`), the skeleton (`rigbase.py`) and
  the moves (`clips.py`). `spec.py` holds the sizes and colours.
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
cp out/app/Jug.usdz out/app/JugClips.bin ../../iOS/DailyChallenge/Jug/
```

`JugGolden.json` lists the sample values that `iOS/DailyChallengeTests/JugCharacterTests.swift` checks;
after a change to the skeleton, the moves or the water, copy the new values into that test.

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
are the previews and measurements used while the parts were being shaped.

## What the files are

| File | For |
| --- | --- |
| `out/app/Jug.usdz` | The app: the model with its 50-joint skeleton and the water's 12 blend shapes, no timeline. |
| `out/app/JugClips.bin` | The app: every move as joint samples at 30 a second, plus the water tables. Format in `tools/export_app_assets.py`. |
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
