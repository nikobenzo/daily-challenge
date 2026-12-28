#!/usr/bin/env python3
"""The stills of the 3D jug: what to draw, and how the drawn pictures become the files in ../jug.

    python design/brand-art/tools/jug_stills.py plan <plan.json>
        writes the list of pictures for render-jug-stills.sh (which draws them inside the app)
    python design/brand-art/tools/jug_stills.py finish <drawn folder> design/brand-art/jug [<app screenshots>]
        turns the drawn pictures into the stills, their contact sheets and jug.json; with the
        folder docs/screenshots/ios it also measures them against the app's own screenshots

What the renderer hands over, found by measuring (see ../README.md):
- Colours in Display P3 (a pure sRGB red square comes back as 234, 51, 35). They are converted to
  sRGB here; nothing of the jug lies outside sRGB.
- Colour already multiplied by alpha, mixed in linear light and then given the sRGB curve. The app
  shows exactly these numbers plus (1 - alpha) of the card behind. Glass and soft edges are
  therefore brighter than their alpha allows in an ordinary PNG, which stores colour and alpha apart.
  So each still is solved for one ground: the light look (blue glass) to show on Pearl what the app
  shows on a light card, the dark look (pale glass) to show on Ink what the app shows on a dark one.

Needs numpy, pillow and scipy; zopfli, if installed, makes the files about 8% smaller (same pixels).
"""

import io
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi

GOAL = 4_000
POINTS = (176, 196)  # the app's drawn area (JugStage.viewSize): the whole of it is drawn
DENSITY = 7.5  # pixels per point in the stills: the standing jug is 907 pixels high
OVERSAMPLE = 2  # drawn at twice that (with the app's 4x multisampling) and averaged down
# The stills' canvas, cut from the drawn area (1320 x 1470 at 7.5 pixels per point).
CUT_LEFT, CUT_TOP, WIDTH, HEIGHT = 180, 224, 960, 1240
PEARL = np.array([0xF8, 0xF9, 0xFC]) / 255
INK = np.array([0x10, 0x1B, 0x34]) / 255
P3_TO_SRGB = np.array(
    [[1.2249401, -0.2249404, 0.0], [-0.0420569, 1.0420571, 0.0], [-0.0196376, -0.0786361, 1.0982735]]
)
LEGS = ["hip_L", "hip_R", "foot_L", "foot_R"]

# name -> what the harness draws. Levels 0...8 are eighths of the day's goal.
STILLS = {f"fill-{level}": {"millilitres": GOAL * level // 8} for level in range(9)}
STILLS.update(
    {
        # The wave at the top of its first swing: boot highest, body tipped furthest.
        "hello": {"millilitres": 3_500, "move": "Hello", "time": 0.5},
        # The goal's cheer spins once and is at its highest with its back to us (0.67 s). This is
        # the last moment it still faces us on the way up: legs split, 25 mm off the floor.
        "cheer": {"millilitres": 4_000, "move": "Cheer", "time": 0.4},
        # The plain jump at its highest (52 mm off the floor), with the move's own wide eyes.
        "jump": {"millilitres": 4_000, "move": "Jump", "time": 0.6167},
        "happy": {"millilitres": 4_000, "face": "Happy"},
        # Asleep on its feet (the model has no lying pose), at the bottom of a breath.
        "sleep": {"millilitres": 3_500, "move": "Sleep", "time": 0.0},
    }
)
ORDER = [f"fill-{level}" for level in range(9)] + ["hello", "cheer", "jump", "happy", "sleep"]
# The pose of docs/screenshots/ios/today-jug-half-*.png (-fixture-water 2000 -jug-pose Idle:1).
CHECK = {"millilitres": 2_000, "move": "Idle", "time": 1, "gaze": 1, "ripple": 0.989}


def plan():
    shots = []
    for look in ("light", "dark"):
        for name in ORDER:
            shots.append({"name": f"{name}-{look}", "dark": look == "dark", **STILLS[name]})
        shots.append({"name": f"fill-0-nolegs-{look}", "dark": look == "dark", "hide": LEGS, **STILLS["fill-0"]})
        shots.append({"name": f"check-{look}", "dark": look == "dark", **CHECK})
    return {
        "width": round(POINTS[0] * DENSITY * OVERSAMPLE),
        "height": round(POINTS[1] * DENSITY * OVERSAMPLE),
        "pixelsPerPoint": DENSITY * OVERSAMPLE,
        "shots": shots,
    }


def decode(value):
    return np.where(value <= 0.04045, value / 12.92, ((value + 0.055) / 1.055) ** 2.4)


def encode(value):
    value = np.clip(value, 0, None)
    return np.where(value <= 0.0031308, value * 12.92, 1.055 * value ** (1 / 2.4) - 0.055)


def drawn(path):
    """A drawn picture as the renderer wrote it: red, green, blue, alpha in 0...1."""
    return np.asarray(Image.open(path).convert("RGBA")).astype(np.float32) / 255


def despeckle(picture):
    """Takes out the one or two dark blue pixels the empty glass has in its middle."""
    alpha = picture[..., 3]
    glass = ndi.binary_erosion((alpha > 0.2) & (alpha < 0.98), iterations=12)
    around = np.stack([ndi.median_filter(picture[..., channel], size=9) for channel in range(4)], axis=-1)
    darker = ((around[..., :3] - picture[..., :3]) > 0.09).sum(axis=-1) >= 2
    speck = glass & darker & (np.abs(around[..., 3] - alpha) < 0.01)
    blobs, count = ndi.label(speck, structure=np.ones((3, 3), bool))
    removed = 0
    for index in range(1, count + 1):
        blob = blobs == index
        if blob.sum() <= 8:
            picture[blob] = around[blob]
            removed += int(blob.sum())
    return removed


def without_leg_tops(picture, legless):
    """The empty jug with its legs ending at the glass, as they do when water hides their tops.

    `legless` is the same picture drawn without legs and boots. Wherever its glass covers a pixel,
    that pixel is taken from it; the edge of the glass decides how much. The glass is far thinner
    in the dark look (alpha about 0.13) than in the light one (about 0.5), so "covers" is measured
    against the look's own glass.
    """
    alpha = legless[..., 3]
    glass = np.median(alpha[(alpha > 0.02) & (alpha < 0.98)])
    cover = np.clip(alpha / (0.5 * glass), 0, 1)[..., None]
    return cover * legless + (1 - cover) * picture


def prepared(picture):
    """To sRGB, averaged down: colour still multiplied by alpha and sRGB-encoded, and alpha."""
    linear = decode(picture[..., :3]) @ P3_TO_SRGB.T.astype(np.float32)
    alpha = picture[..., 3]
    height, width = alpha.shape
    rows, columns = height // OVERSAMPLE, width // OVERSAMPLE
    linear = linear.reshape(rows, OVERSAMPLE, columns, OVERSAMPLE, 3).mean(axis=(1, 3))
    alpha = alpha.reshape(rows, OVERSAMPLE, columns, OVERSAMPLE).mean(axis=(1, 3))
    return encode(linear), alpha


def as_the_app_shows(colour, alpha, ground):
    return np.clip(colour + (1 - alpha[..., None]) * ground, 0, 1)


def separate(colour, alpha, dark):
    """Colour and alpha apart, as a PNG stores them, to look on its ground as the app does."""
    if dark:
        # On Ink exactly what the app shows there, with the least alpha that can do it.
        target = as_the_app_shows(colour, alpha, INK)
        needed = ((target - INK) / (1 - INK)).max(axis=-1)
        alpha = np.clip(np.maximum(alpha, needed), 0, 1)
        plain = (target - (1 - alpha[..., None]) * INK) / np.maximum(alpha, 1e-6)[..., None]
    else:
        # On Pearl what the app shows, to within the 3 levels by which Pearl is short of white.
        plain = colour / np.maximum(alpha, 1e-6)[..., None]
    plain = np.clip(plain, 0, 1)
    plain[alpha <= 0] = 0
    return plain, alpha


def still(colour, alpha, dark):
    """The finished picture on the stills' canvas, as bytes of red, green, blue, alpha."""
    plain, alpha = separate(colour, alpha, dark)
    cut = np.dstack([plain, alpha])[CUT_TOP : CUT_TOP + HEIGHT, CUT_LEFT : CUT_LEFT + WIDTH]
    picture = np.round(cut * 255).astype(np.uint8)
    # Three pixels of colour beyond the visible edge, for software that scales colour without alpha.
    seen = picture[..., 3] > 0
    distance, nearest = ndi.distance_transform_edt(~seen, return_indices=True)
    fringe = ~seen & (distance <= 3)
    picture[fringe, :3] = picture[nearest[0][fringe], nearest[1][fringe], :3]
    return picture


def save(picture, path):
    buffer = io.BytesIO()
    Image.fromarray(picture, "RGBA" if picture.shape[-1] == 4 else "RGB").save(buffer, "PNG", optimize=True)
    data = buffer.getvalue()
    try:
        import zopfli.png

        data = zopfli.png.optimize(data, num_iterations=5, num_iterations_large=3)
    except ImportError:
        pass
    path.write_bytes(data)


def on_ground(picture, ground):
    alpha = picture[..., 3:].astype(np.float64) / 255
    return picture[..., :3] / 255 * alpha + (1 - alpha) * ground


def sheet(stills, other, ground, ground_line, note):
    """A look's stills on its ground, a third of their size; last, three of the other look."""
    scale = 0.3
    width, height = round(WIDTH * scale), round(HEIGHT * scale)
    ink = (16, 27, 52) if ground.mean() > 0.5 else (248, 249, 252)
    page = Image.new("RGB", (9 * width, 2 * (height + 22) + 26), tuple(int(round(value * 255)) for value in ground))
    draw = ImageDraw.Draw(page)
    tiles = [(name, stills[name]) for name in ORDER] + [(f"{name} (other look)", other[name]) for name in ("fill-0", "fill-4", "fill-8")]
    for index, (name, picture) in enumerate(tiles):
        x, y = (index % 9) * width, (index // 9) * (height + 22)
        tile = Image.fromarray(np.round(on_ground(picture, ground) * 255).astype(np.uint8))
        page.paste(tile.resize((width, height), Image.LANCZOS), (x, y + 18))
        draw.text((x + 8, y + 4), name, fill=ink)
        line = y + 18 + round(ground_line * scale)
        draw.line([(x + 6, line), (x + 26, line)], fill=ink)
    draw.text((8, 2 * (height + 22) + 6), note, fill=ink)
    return page


def measure(colour, alpha, dark, screenshot):
    """How far the still's pose, drawn here, is from the app's own screenshot of it (levels of 255)."""
    app = np.asarray(Image.open(screenshot).convert("RGB")).astype(np.float64) / 255
    card = app[250, 10]
    plain, alpha = separate(colour, alpha, dark)
    mine = np.dstack([plain, alpha])
    # The screenshot is 3 pixels per point: bring the still's pose to that size.
    size = (round(mine.shape[1] * 3 / DENSITY), round(mine.shape[0] * 3 / DENSITY))
    multiplied = np.dstack([mine[..., :3] * mine[..., 3:], mine[..., 3:]])
    small = np.asarray(Image.fromarray(np.round(multiplied * 255).astype(np.uint8), "RGBa").resize(size, Image.LANCZOS)).astype(np.float64) / 255
    shown = small[..., :3] + (1 - small[..., 3:]) * card

    def box(picture):
        ys, xs = np.where(np.abs(picture - card).max(axis=-1) > 0.16)
        return xs.min(), ys.min(), xs.max(), ys.max()

    theirs, ours = box(app), box(shown)
    best = None
    for shift_x in range(-2, 3):
        for shift_y in range(-2, 3):
            dx, dy = ours[0] - theirs[0] + shift_x, ours[1] - theirs[1] + shift_y
            rows, columns = slice(theirs[1], theirs[3] - 8), slice(theirs[0], theirs[2])  # not the app's shadow
            part = shown[theirs[1] + dy : theirs[3] - 8 + dy, theirs[0] + dx : theirs[2] + dx]
            difference = np.abs(app[rows, columns] - part) * 255
            result = (difference.mean(), np.percentile(difference, 95))
            if best is None or result < best:
                best = result
    return best


def finish(source, out, screenshots):
    out.mkdir(parents=True, exist_ok=True)
    looks = {}
    record = {
        "canvas": [WIDTH, HEIGHT],
        "pixelsPerPoint": DENSITY,
        "goalMillilitres": GOAL,
        "stills": {},
    }
    for look in ("light", "dark"):
        dark = look == "dark"
        looks[look] = {}
        for name in ORDER:
            picture = drawn(source / f"{name}-{look}.png")
            if name == "fill-0":
                legless = drawn(source / f"fill-0-nolegs-{look}.png")
                specks = despeckle(picture) + despeckle(legless)
                picture = without_leg_tops(picture, legless)
                print(f"fill-0 ({look}): leg tops taken out of the glass, {specks} speck pixels replaced")
            finished = still(*prepared(picture), dark)
            file = f"jug-{name}{'-dark' if dark else ''}.png"
            save(finished, out / file)
            looks[look][name] = finished
            ys, xs = np.where(finished[..., 3] >= 128)
            entry = {"look": look, "box": [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1], **STILLS[name]}
            record["stills"][file] = entry
            print(f"{file}  solid box {entry['box']}  {(out / file).stat().st_size // 1024} KB")
    standing = record["stills"]["jug-fill-4.png"]["box"]
    floor = POINTS[1] * DENSITY - 9 * DENSITY - CUT_TOP  # JugStage.floorInset is 9 points
    record["groundLine"] = standing[3]  # the first row below the standing boots
    record["floorLine"] = floor  # where the app's floor is (the boots' near edge is drawn below it)
    record["centreX"] = POINTS[0] * DENSITY / 2 - CUT_LEFT  # what the app centres in its slot
    record["standingHeight"] = standing[3] - standing[1]
    # The app's soft shadow (an ellipse of 55 x 7 points, blurred 3.5), in this canvas.
    record["appShadow"] = {"centre": [record["centreX"] - 5.3125 * DENSITY, floor], "size": [55 * DENSITY, 7 * DENSITY], "blur": 3.5 * DENSITY}
    (out / "jug.json").write_text(json.dumps(record, indent=2) + "\n")
    line = record["groundLine"]
    notes = {
        "light": "The light look on Pearl. Last three: the dark look on Pearl, which is not made for it.",
        "dark": "The dark look (-dark) on Ink. Last three: the light look on Ink, which reads, but is not the app's dark look.",
    }
    for look, ground in (("light", PEARL), ("dark", INK)):
        other = looks["dark" if look == "light" else "light"]
        save(np.asarray(sheet(looks[look], other, ground, line, notes[look])), out / f"sheet-{look}.png")
    if screenshots:
        for look in ("light", "dark"):
            mean, most = measure(*prepared(drawn(source / f"check-{look}.png")), look == "dark", screenshots / f"today-jug-half-{look}.png")
            print(f"against the app's today-jug-half-{look}.png: mean difference {mean:.2f} of 255, 95% of pixels within {most:.1f}")
    total = sum(file.stat().st_size for file in out.iterdir())
    print(f"{out}: {total / 1e6:.2f} MB")


def main():
    arguments = sys.argv[1:]
    if len(arguments) == 2 and arguments[0] == "plan":
        Path(arguments[1]).write_text(json.dumps(plan(), indent=1) + "\n")
    elif len(arguments) in (3, 4) and arguments[0] == "finish":
        finish(Path(arguments[1]), Path(arguments[2]), Path(arguments[3]) if len(arguments) == 4 else None)
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
