# Design archive

Everything made while redesigning the iPhone app around the jug character, kept here so that it
does not live on one machine only. This branch (`design-archive`) holds the large files; the app
itself does not need any of them. The app's own jug files are in `iOS/DailyChallenge/Jug/`.

## redesign/

The proposals, in the order they were made.

| Folder | What it is |
| --- | --- |
| `before-after/` | The first proposal: one page comparing the app as it is with the proposed changes (Today, first run, reminders, rewards). Open the HTML file. |
| `directions/` | Round 1 artwork: four hand-drawn directions (`painted-jug`, `watercolour-day`, `sticker-book`, `stamp-card`), full-size originals. `_reference/` is the app as it was. |
| `visual-directions/` | The page that shows round 1. Open `index.html`. Direction A, the painted jug, was chosen. |
| `directions2/` | Round 2 artwork: the jug in four premium finishes (`clean-cut`, `midnight`, `soft-3d`, `soft-grain`), full-size originals. |
| `jug-directions/` | The page that shows round 2. Open `index.html`. Soft 3D was chosen. |
| `briefs/` | The written briefs given to the image model and to the three model builders (body, eyes, boots). |

## jug-3d/

The 3D model's scripts (see [jug-3d/README.md](jug-3d/README.md)) and, on this branch, what they
built:

- `out/jug/jug.blend` is the Blender scene, `out/jug/jug.usdz` the model with every move on one
  timeline, `out/jug/stills/` and `out/jug/sheets/` the rendered pictures.
- `out/jug/jug-rebuild-2026-12-28.blend` is a later rebuild of the scene, made during the review of
  pull request #1. The app's `Jug.usdz` is from the earlier build, the one `jug.blend` belongs to.
- `out/app/` holds the two files the app ships, the values its tests check, and a sheet of the
  poses the app's code produces.
- `out/body/`, `out/eyes/`, `out/boots/` and `out/_example/` are the previews made while each part
  was being shaped.
- `viewer/` is the interactive page, complete with the model (`jug.glb`), its pictures and
  three.js 0.170.0, so it runs from any local web server.

## working/

Tools and checks from the work, kept for reference rather than for reuse.

- `tools/` are the scripts that built the proposal pages, took their screenshots, and checked the
  model and the Xcode project. The Node scripts need `npm install` first.
- `jug-linux-tests/` is a Swift package that runs the jug's tests without Xcode: `swift test`
  inside the folder. It links to the app's own source and test files.
- `review/`, `shots/` and `img/` are check renders, page screenshots and build logs.
