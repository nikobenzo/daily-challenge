"""Measure where the water stands in captures of Today, and lay them out side by side.

    python3 tools/level_ladder.py measure <captures folder> [--profile sphere|<profile.json>] [--height 194]
    python3 tools/level_ladder.py sheet   <captures folder> <out.png> [--title "..."]

Plain Python with numpy and Pillow; no Blender. The captures are full iPhone screenshots of Today
(1206 x 2622 pixels) named `full-<millilitres>.png`, taken with the jug held still
(`-jug-pose Idle:1 -fixture-water <ml>`, see docs/jug-character.md).

`measure` finds the belly's outline in each capture (a circle fitted to its left edge), which fixes
the picture's place and checks its size, then looks down one pixel column a little right of the
belly's middle (clear of the eyes) for the first row of water. That row is the far edge of the
surface, which the camera sees from slightly above; the surface's height in the model follows from
the app's own camera (the framing constants below are `JugStage`'s). Heights are given from the
floor of the glass (the inside of its bottom) and as a share of the way to the brim (the lowest
point of the rim).

`--profile` says how far back the water reaches at each height, which the far edge depends on:
`sphere` is the old water (a ball inside the belly, never in the neck); a JSON file is the list
`[[height, radius], ...]` that `tools/export_water.py --profile` writes for the real inner shape.
"""
import json
import math
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

# ---- the model (jug/spec.py), in metres, heights from the ground
BELLY_C = 0.110
BELLY_R = 0.058
GLASS_T = 0.0026
FLOOR = BELLY_C - (BELLY_R - GLASS_T)          # the inside of the glass's bottom
OLD_WATER_R = BELLY_R - 0.65 * GLASS_T         # the old water was a ball of this radius
BRIM = 0.165397                                # just under the lowest point of the rim (export_water.py --facts)

# ---- the app's framing (JugStage in JugCharacterView.swift), at the standard slot of 140 points
SLOT = 140.0
VIEW = (176.0, 196.0)
METRES_PER_POINT = 0.0016
FLOOR_INSET = 9.0
CENTRE_X = 0.0085
FIELD_OF_VIEW = 20.0
CAMERA_RISE = 0.03
PIXELS_PER_POINT = 3.0
COLUMN_X = 0.010                               # the measuring column: this far toward the handle


class Camera:
    """The app's camera for a jug `height` points tall: model metres to pixels of the drawn area."""

    def __init__(self, height):
        self.scale = height / SLOT
        self.size = (VIEW[0] * self.scale * PIXELS_PER_POINT, VIEW[1] * self.scale * PIXELS_PER_POINT)
        tall = VIEW[1] * METRES_PER_POINT
        self.centre = np.array([CENTRE_X, tall / 2 - FLOOR_INSET * METRES_PER_POINT, 0.0])
        self.tan = math.tan(math.radians(FIELD_OF_VIEW / 2))
        distance = tall / 2 / self.tan
        self.eye = self.centre + np.array([0.0, CAMERA_RISE, distance])
        self.forward = (self.centre - self.eye) / np.linalg.norm(self.centre - self.eye)
        self.right = np.array([1.0, 0.0, 0.0])
        self.up = np.cross(self.right, self.forward)
        self.per_metre = self.size[1] / tall         # pixels per metre at the jug's own depth

    def project(self, x, up, toward_viewer):
        """A point of the model (x toward the handle, up from the ground, toward the viewer)."""
        v = np.array([x, up, toward_viewer]) - self.eye
        depth = float(v @ self.forward)
        half = self.size[1] / 2
        return (self.size[0] / 2 + float(v @ self.right) / depth / self.tan * half,
                half - float(v @ self.up) / depth / self.tan * half)


def background(image):
    return image[4:24, 4:24].reshape(-1, 3).mean(axis=0)


def fit_circle(points):
    """Least squares circle through points (N, 2): centre x, centre y, radius."""
    x, y = points[:, 0], points[:, 1]
    a = np.stack([2 * x, 2 * y, np.ones(len(x))], axis=1)
    cx, cy, c = np.linalg.lstsq(a, x * x + y * y, rcond=None)[0]
    return cx, cy, math.sqrt(c + cx * cx + cy * cy)


def find_belly(image, camera):
    """The belly's outline in a screenshot: centre and radius in pixels."""
    ground = background(image)
    far = np.abs(image - ground).sum(axis=2) > 14
    far[:, :30] = False
    rows = np.nonzero(far[:, :640].any(axis=1))[0]
    # The jug is the first tall run of rows with something in the left half, below the day strip.
    rows = rows[(rows > 780) & (rows < 1420)]
    top, bottom = rows.min(), rows.max()
    radius = BELLY_R * camera.per_metre
    guess = bottom - (BELLY_C + 0.004) * camera.per_metre
    cy = guess
    for share_up, share_down in ((0.4, 0.4), (0.45, 0.6)):
        edge = []
        for row in range(int(cy - share_up * radius), int(cy + share_down * radius)):
            columns = np.nonzero(far[row, :640])[0]
            if len(columns):
                edge.append((columns[0], row))
        cx, cy, r = fit_circle(np.array(edge, dtype=float))
    return cx, cy, r, radius, top


def surface_row(image, column, top, bottom, dark):
    """The first row of water down a pixel column, or None: water is far bluer than glass."""
    strip = image[top:bottom, column].astype(float)
    excess = strip[:, 2] - strip[:, 0]
    limit = 105 if not dark else 95
    rows = np.nonzero(excess > limit)[0]
    # Three water rows in a run: the rim's own edge is a single bluish row.
    for row in rows:
        if row + 3 < len(excess) and (excess[row:row + 3] > limit).all():
            between = (limit - excess[row - 1]) / max(excess[row] - excess[row - 1], 1e-6) if row > 0 else 0.0
            return top + row - 1 + min(max(between, 0.0), 1.0)
    return None


def measure(folder, profile, height):
    camera = Camera(height)
    if profile == "sphere":
        def reach(z):
            return math.sqrt(max(OLD_WATER_R ** 2 - (z - BELLY_C) ** 2, 0.0))
    else:
        table = np.array(json.load(open(profile)))

        def reach(z):
            return float(np.interp(z, table[:, 0], table[:, 1]))
    results = []
    for name in sorted(os.listdir(folder), key=lambda n: int(re.sub(r"\D", "", n) or 0)):
        match = re.fullmatch(r"full-(\d+)\.png", name)
        if not match:
            continue
        image = np.asarray(Image.open(os.path.join(folder, name)).convert("RGB")).astype(float)
        dark = background(image).mean() < 90
        cx, cy, r, expected, top = find_belly(image, camera)
        px, py = camera.project(0.0, BELLY_C, 0.0)
        ox, oy = cx - px, cy - py                      # the drawn area's top left corner on the screen
        column = int(round(ox + camera.project(COLUMN_X, BELLY_C, 0.0)[0]))
        floor_row = oy + camera.project(COLUMN_X, FLOOR, 0.0)[1]
        row = surface_row(image, column, int(top), int(floor_row), dark)
        entry = {"millilitres": int(match.group(1)), "radius": r, "expected": expected, "row": row}
        if row is not None:
            lo, hi = FLOOR, 0.2
            for _ in range(50):
                mid = 0.5 * (lo + hi)
                back = math.sqrt(max(reach(mid) ** 2 - COLUMN_X ** 2, 0.0))
                if oy + camera.project(COLUMN_X, mid, -back)[1] > row:
                    lo = mid
                else:
                    hi = mid
            entry["height"] = 0.5 * (lo + hi)
        results.append(entry)
    print("Jug %g points tall: %.1f pixels a millimetre; belly radius found %.1f pixels, expected %.1f"
          % (height, camera.per_metre / 1000, np.mean([e["radius"] for e in results]), results[0]["expected"]))
    print("%6s %9s %12s %10s %10s %8s" % ("ml", "row", "px > floor", "pt > floor", "of brim", "rise pt"))
    before = 0.0
    for e in results:
        if "height" not in e:
            print("%6d %9s %12s %10s %10s %8s" % (e["millilitres"], "no water", "-", "-", "-", "-"))
            before = 0.0
            continue
        above = e["height"] - FLOOR
        points = above * camera.per_metre / PIXELS_PER_POINT
        print("%6d %9.1f %12.1f %10.1f %9.1f%% %8.1f" % (
            e["millilitres"], e["row"], above * camera.per_metre, points, 100 * above / (BRIM - FLOOR), points - before))
        before = points
    return results


def sheet(folder, out, title):
    camera = Camera(194.0)
    names = sorted((n for n in os.listdir(folder) if re.fullmatch(r"full-\d+\.png", n)),
                   key=lambda n: int(re.sub(r"\D", "", n)))
    tiles = []
    for name in names:
        picture = Image.open(os.path.join(folder, name)).convert("RGB")
        cx, cy, _, _, _ = find_belly(np.asarray(picture).astype(float), camera)
        # Room at the left for the water that runs over and the puddle it leaves.
        box = (int(cx - 300), int(cy - 250), int(cx + 268), int(cy + 310))
        tiles.append((int(re.sub(r"\D", "", name)), picture.crop(box)))
    per_row = (len(tiles) + 1) // 2
    w, h = tiles[0][1].size
    label, head = 64, 90 if title else 0
    ground = tiles[0][1].getpixel((3, 3))
    dark = sum(ground) / 3 < 90
    ink = (240, 243, 250) if dark else (16, 27, 52)
    page = Image.new("RGB", (per_row * w, head + 2 * (h + label)), ground)
    draw = ImageDraw.Draw(page)
    big, small = ImageFont.load_default(size=44), ImageFont.load_default(size=38)
    if title:
        draw.text((24, 22), title, fill=ink, font=big)
    for index, (millilitres, tile) in enumerate(tiles):
        x, y = (index % per_row) * w, head + (index // per_row) * (h + label)
        page.paste(tile, (x, y))
        text = "{:,} ml".format(millilitres)
        draw.text((x + (w - draw.textlength(text, font=small)) / 2, y + h + 8), text, fill=ink, font=small)
    page.save(out, optimize=True)
    print("wrote", out, page.size)


def option(name, default):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "measure":
        measure(sys.argv[2], option("--profile", "sphere"), float(option("--height", "194")))
    elif len(sys.argv) >= 4 and sys.argv[1] == "sheet":
        sheet(sys.argv[2], sys.argv[3], option("--title", ""))
    else:
        sys.exit(__doc__)
