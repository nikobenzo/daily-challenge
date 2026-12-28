# Brand art for the Soft 3D redesign

Ready-made pictures for the Journey tab and the widgets: the nine milestone badges, cut out of the
design's rewards picture, and stills of the app's own 3D jug. Every file was made on one Mac with the
scripts in `tools/`. Nothing was sent to an online service.

All pictures are sRGB PNG files (no colour profile embedded) with a transparent background, colour
and alpha stored apart, the ordinary way. Two colours are used for checking them: Pearl `#F8F9FC`
and Ink `#101B34`. The folder is 11.2 MB: 2.0 MB of badges, 9.1 MB of jug stills.

## Badges: `badges/`

| File | What |
| --- | --- |
| `badge-1.png`, `-3`, `-7`, `-14`, `-21`, `-30`, `-45`, `-60`, `-75` | One badge each, 448 × 448 pixels |
| `badges.json` | Canvas, base line and each badge's box, for code that needs them |
| `sheet-light.png`, `sheet-dark.png` | All nine on Pearl and on Ink, half size; right half: the alpha alone as a flat shape |

- **Canvas:** 448 × 448 for all nine. Nothing is scaled: every badge is pixel for pixel what the
  rewards picture holds (1254 × 1254, about 418 pixels a cell), so they keep the sizes the designer
  gave them relative to each other.
- **Base line: row 432.** Every badge's lowest solid pixels are in row 431, so nine pictures drawn
  at one size stand on one shelf. Left to right each badge is centred on its solid outline
  (column 224).
- **Alpha:** one solid shape per badge with no pinholes (the handle of badge 75 is the only real
  hole), so the alpha alone draws a clean "not yet earned" silhouette. The frosted upper glass,
  ribbons, wings, crown and boots are all inside it and fully solid; only the outline is soft.
- The pale ground and the soft floor shadow of the source are gone. The colour of the outline
  pixels is the badge's own, with the pale ground taken out, so no light halo shows on Ink.

Solid outline of each badge inside the canvas (left, top, right, bottom):

| Badge | Box | Size |
| --- | --- | --- |
| 1 | 101, 106, 347, 432 | 246 × 326 |
| 3 | 51, 124, 397, 432 | 346 × 308 |
| 7 | 78, 101, 370, 432 | 292 × 331 |
| 14 | 67, 72, 381, 432 | 314 × 360 |
| 21 | 59, 110, 390, 432 | 331 × 322 |
| 30 | 71, 101, 377, 432 | 306 × 331 |
| 45 | 62, 74, 385, 432 | 323 × 358 |
| 60 | 39, 76, 409, 432 | 370 × 356 |
| 75 | 23, 16, 426, 432 | 403 × 416 |

## Jug stills: `jug/`

Drawn from the real model: the app's own `JugStage` (model, materials, key light, studio light,
camera position), posed from `JugClips.bin`, drawn offscreen with real alpha.

| File | What |
| --- | --- |
| `jug-fill-0.png` … `jug-fill-8.png` | Standing at rest, nine water levels (table below) |
| `jug-hello.png` | The greeting: `Hello` at 0.5 s, the top of its first swing. 3,500 ml |
| `jug-cheer.png` | The goal's cheer: `Cheer` at 0.4 s, legs split, 25 mm off the floor, happy eyes. 4,000 ml |
| `jug-jump.png` | The plain jump at its highest: `Jump` at 0.617 s, 52 mm off the floor, wide eyes. 4,000 ml |
| `jug-happy.png` | A finished day: standing, full, happy eyes. 4,000 ml |
| `jug-sleep.png` | Resting: `Sleep` at 0 s, asleep on its feet, eyes closed. 3,500 ml |
| the same fourteen names ending `-dark.png` | The app's dark look of each (see "Two looks") |
| `jug.json` | Canvas, lines and each still's box and settings |
| `sheet-light.png`, `sheet-dark.png` | The light look on Pearl, the dark look on Ink, at 0.3 size |

- **Canvas:** 960 × 1240 for all 28 stills, at 7.5 pixels per point of the app's jug view
  (176 × 196 points), cut from it at left 180, top 224.
- **Ground line: row 1209.** The standing jug's solid box is 71, 303, 889, 1209: it is 906 pixels
  high and its boots end in row 1208. The jug is placed exactly as the app places it, so every still
  shares that floor; the ones in the air (`cheer`, `jump`) are above it by their real height.
- **The app's floor line: row 1178.5** (`JugStage.floorInset`). The boots' near edges are drawn
  below it because the camera looks slightly down. The app's own soft shadow is centred on this
  line; none is baked into the stills. To draw it as the app does: an ellipse 412.5 × 52.5 pixels,
  centred at x 440.2, y 1178.5, blurred 26.25 (55 × 7 points, blur 3.5; `Theme.jugBottom` at 16% on
  light, black at 30% on dark).
- **Centre: column 480** is the middle of the app's view. The jug itself stands a little left of it
  (the handle sticks out to the right), as in the app.

### Water levels

The number is eighths of the day's goal. In the model's terms: `progress` is millilitres over the
goal (0…1), and the water's `fill` is `progress × designFill`, where `designFill` is 0.85 of the
glass (`JugWaterShapes.designFill`, "what a full day's water looks like"). Each step is 500 ml of a
4,000 ml day and 0.10625 of the glass.

| Still | Millilitres of 4,000 | `progress` | Model `fill` |
| --- | --- | --- | --- |
| `jug-fill-0` | 0 (no water is drawn) | 0 | 0 |
| `jug-fill-1` | 500 | 0.125 | 0.10625 |
| `jug-fill-2` | 1,000 | 0.25 | 0.2125 |
| `jug-fill-3` | 1,500 | 0.375 | 0.31875 |
| `jug-fill-4` | 2,000 | 0.5 | 0.425 |
| `jug-fill-5` | 2,500 | 0.625 | 0.53125 |
| `jug-fill-6` | 3,000 | 0.75 | 0.6375 |
| `jug-fill-7` | 3,500 | 0.875 | 0.74375 |
| `jug-fill-8` | 4,000 (goal reached) | 1 | 0.85 |

Level 8 is the app's full jug, which is the top of the bowl and not the brim of the spout: the app
never fills the model past 0.85, so that the water stays out of the neck when the jug leans.

The standing stills are the app's own picture of the jug with Reduce Motion on: `Idle` at 0 s, open
eyes looking ahead, the water's surface in its still wave (`ripple` 0.9).

### Two looks

The app has two looks of the glass and switches by the card behind it: blue glass on a light card
(`glassOnLight`), pale thin glass on a dark card (`glassOnDark`). Use the plain names on light
grounds and the `-dark` names on dark grounds, as the light and dark variants of one image.

They are not interchangeable. The dark look on Pearl is nearly invisible. The light look on Ink
reads well, but is not what the app shows in the dark. The last three tiles of each sheet show the
wrong look on that ground.

### Retouched

- `jug-fill-0`, both looks: in the model the tops of the legs reach into the bowl, and with no water
  they show through the empty glass as two pink bumps. The empty jug was drawn a second time without
  legs, and that picture is used wherever its glass covers a pixel, so the legs end at the glass as
  they do in every other still.
- `jug-fill-0`, light look: a few dark blue pixels in the middle of the empty glass (6 at twice the
  final size) were replaced by their surroundings.

## How they were made

### Badges

1. `tools/subject-mask.swift`: Vision's subject lifting (on the Mac) finds the nine badges and
   leaves the ground and the floor shadows out. Its edge is too coarse to use as it is, and it runs
   4 to 5 pixels into each shadow.
2. `tools/cut_badges.py`: closed-form matting (the `pymatting` library, run locally) works the edge
   out again from the picture itself, in a band around Vision's edge and then in a narrower one. The
   floor shadow under each badge is recognised by its colour (one blue, from the pale ground down to
   a dark line where it meets the badge) and fixed as ground before a last pass. The outline's colour
   is then cleaned of the pale ground, and each badge is put on the common canvas.

### Jug stills, and the route to transparency

**Route taken: real alpha from an offscreen render.** No second render on Pearl and Ink was needed.

1. `tools/JugStillsHarness.swift` is a test that runs inside the app on an iOS simulator. It loads
   the jug through the app's `JugStage.load()`, sets one pose and water level, and draws it with
   RealityKit's `RealityRenderer` into a texture with a clear background: the app's whole
   176 × 196 point view, from the app's own camera, at 15 pixels per point.
   `tools/render-jug-stills.sh` appends it to an existing test file for the run and restores that
   file afterwards, so the Xcode project and everything under `iOS/` stay as they were.
2. `tools/jug_stills.py finish` turns the drawn pictures into the stills. Three things about the
   renderer's output were measured, not assumed:
   - **Settings.** The renderer's defaults (tone mapping on, the stage's own lights, 4× multisample)
     give the app's picture. Drawn that way, the pose of `docs/screenshots/ios/today-jug-half-light.png`
     differs from that screenshot by 0.55 levels of 255 on average (tone mapping off: 8.4).
   - **Colour space.** The texture is in Display P3 (a pure sRGB red square comes back as
     234, 51, 35). It is converted to sRGB; no colour of the jug lies outside sRGB.
   - **Alpha.** It is real: about 0.51 through the light look's glass, about 0.13 through the dark
     look's. The colour comes multiplied by alpha, mixed in linear light. The app shows those numbers
     plus (1 − alpha) of the card, which makes glass and soft edges brighter than an ordinary PNG can
     say with that alpha. So each still is solved for the ground it is meant for: the light look to
     show on Pearl what the app shows on a light card, the dark look to show on Ink exactly what the
     app shows there (its alpha is raised a little where that is needed).
3. Drawn at twice the final size and averaged down, on top of the 4× multisample.

Checked end to end against the app's own screenshots of the same pose (2,000 ml, `Idle` at 1 s):

| Look | Compared with | Mean difference | 95% of pixels within |
| --- | --- | --- | --- |
| light | `today-jug-half-light.png` | 1.21 of 255 | 3.3 |
| dark | `today-jug-half-dark.png` | 2.56 of 255 | 13.4 |

The dark figure is higher because the dark stills are solved for Ink and the app's dark card is a
slightly different colour; through thin glass that shows.

## Making them again

From the checkout's root. `DerivedData/` is gitignored and holds the tools' environment and the
working files.

```sh
# Python tools (uv was used; any environment with tools/requirements.txt will do)
uv venv DerivedData/art-venv
uv pip install --python DerivedData/art-venv/bin/python -r design/brand-art/tools/requirements.txt
mkdir -p DerivedData/art-work
```

Badges. `<rewards.png>` is the approved Soft 3D rewards picture (1254 × 1254, SHA-256
`7abc264f98c44c8d7665a41e8dd6737f1eb3e94cf188662a786cfb3a0b78ba8d`); it is the owner's unpublished
design and is not kept in this repository.

```sh
swiftc -O design/brand-art/tools/subject-mask.swift -o DerivedData/art-work/subject-mask
DerivedData/art-work/subject-mask <rewards.png> DerivedData/art-work/vision-mask.png
DerivedData/art-venv/bin/python design/brand-art/tools/cut_badges.py \
  <rewards.png> DerivedData/art-work/vision-mask.png design/brand-art/badges
```

Jug stills. The app must build, which needs `.env.local` at the checkout's root
(`docs/ios-testflight.md`). Use a simulator of your own; the test runs the app on its Debug fixtures,
with no account, Keychain or network.

```sh
xcrun simctl create "iPhone 17 dc-art" "iPhone 17" com.apple.CoreSimulator.SimRuntime.iOS-27-0   # prints its id

DerivedData/art-venv/bin/python design/brand-art/tools/jug_stills.py plan DerivedData/art-work/jug-plan.json
DEVICE_ID=<id> bash design/brand-art/tools/render-jug-stills.sh \
  DerivedData/art-work/jug-plan.json DerivedData/art-work/jug-drawn
DerivedData/art-venv/bin/python design/brand-art/tools/jug_stills.py finish \
  DerivedData/art-work/jug-drawn design/brand-art/jug docs/screenshots/ios

xcrun simctl delete <id>
git status --short iOS    # prints nothing: the test file was put back
```

The render builds the app and its tests (some minutes the first time, half a minute after that)
and draws 32 pictures; `finish` takes about 7 minutes, most of it squeezing the PNG files. Made with
Xcode 27.2 and the iOS 27.0 simulator on macOS 27.3.

To draw other poses, add them to `STILLS` in `tools/jug_stills.py`: a `move` and `time` from
`JugClips.bin` (Idle, Walk, Dance, Jump, Hello, Cheer, Pour, Boing, Sleep, Thirsty), a `face`
(Open, Happy, Wide, Sleepy, Asleep, Focus, Sad) and `millilitres`.

## What is not here, and what is not perfect

- **No walking set.** The model's `Walk` is a small march on the spot: the boots lift 9 mm on a jug
  190 mm high, and no frame of it reads as the stride of the design's widget art. Nothing was faked.
  `jug-hello` (one boot kicked out, body tipped) is the liveliest standing still.
- **The cheer is not at its highest point.** `Cheer` spins once and is highest with its back to the
  viewer (0.67 s). The still is the last moment it faces the viewer on the way up. `jug-jump` is a
  true peak.
- **No lying or sitting rest pose** exists in the clips; `jug-sleep` stands with closed eyes.
- **The model is plainer than the painted design.** Its glass and water are flatter and less glossy
  than the jug in the design pictures, and it stands upright facing the viewer. The stills show the
  app's jug, not the painting.
- **Badge 30** may keep one or two dark pixels of the shadow's contact line under the left of its
  base, and badge 60 has a slightly uneven edge at its bottom left. Neither shows at the sizes the
  sheets are drawn at.
- **Each still is right on its own ground.** On a mid-tone or coloured ground the glass will be a
  little off from what the app would draw there, most of all the dark look, whose glass is nearly
  clear.
