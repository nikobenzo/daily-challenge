#!/usr/bin/env python3
"""Cuts the nine milestone badges out of the Soft 3D rewards picture.

    python design/brand-art/tools/cut_badges.py <rewards.png> <vision-mask.png> design/brand-art/badges

<vision-mask.png> is what subject-mask.swift (Vision's subject lifting) makes of <rewards.png>: it
says which blobs are badges and keeps the floor shadows out, but its edge is several pixels wide and
it runs 4 to 5 pixels into the shadow under each badge. This script turns it into a real cut-out:

1. Alpha by closed-form matting (pymatting), twice: first in a wide band around Vision's edge,
   then in a narrow band around the edge that pass found.
2. The floor shadow under a badge is a ramp of one blue from the pale ground down to a dark line
   where it touches the badge. Pixels in the band that lie on that ramp and touch the shadow outside
   are ground, not badge; the alpha is solved a third time with them fixed as ground.
3. The colour of every edge pixel is the badge's own (pymatting's foreground estimate), with the
   pale ground taken out of it, so nothing light is left to show as a halo on a dark ground.
4. Each badge goes, pixel for pixel (no scaling), onto one square canvas: centred left to right,
   standing on one common base line. badges.json records where each one sits.

Needs numpy, pillow, scipy and pymatting (requirements.txt beside this file).
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from pymatting import estimate_alpha_cf, estimate_foreground_ml
from scipy import ndimage as ndi

DAYS = [1, 3, 7, 14, 21, 30, 45, 60, 75]  # reading order in the picture
CANVAS = 448  # square, pixels: the largest badge (75) is 416 high and 403 wide
BASE_LINE = 432  # the row every badge stands on: its lowest solid pixels are the row above
PEARL, INK = (0xF8, 0xF9, 0xFC), (0x10, 0x1B, 0x34)
MIST, GLACIER = (0xE8, 0xED, 0xF5), (0xAA, 0xCD, 0xFF)


def disk(radius):
    y, x = np.ogrid[-radius : radius + 1, -radius : radius + 1]
    return x * x + y * y <= radius * radius


def trimap(solid, inside, outside):
    """1 well inside the shape, 0 well outside, 0.5 (to be solved) in the band between."""
    result = np.full(solid.shape, 0.5)
    result[ndi.binary_erosion(solid, disk(inside))] = 1
    result[~ndi.binary_dilation(solid, disk(outside))] = 0
    return result


def floor_shadow(picture, alpha, band):
    """The pixels at a badge's edge that are floor shadow rather than badge."""
    far = ndi.distance_transform_edt(alpha < 0.5) > 60
    ground = np.median(picture[far], axis=0)
    darker = -np.log(np.clip(picture, 1 / 255, 1) / ground)
    red, green, blue = darker[..., 0], darker[..., 1], darker[..., 2]
    # The shadow darkens red most, green about three quarters as much and blue hardly at all. The
    # badges' own blue keeps far more green for its red, and the boots and ribbons keep no blue.
    on_ramp = (green > 0.6 * red) & (green < 1.15 * red + 0.05) & (blue < 0.25 * red + 0.12)
    seeds = (band == 0) & on_ramp & (red > 0.3)
    # Soft shadow in the band, where the matting was unsure.
    soft = (band == 0.5) & (alpha < 0.6) & on_ramp & (red > 0.3)
    # And the dark line where the shadow meets the badge, which the matting sometimes takes for the
    # badge's own rim: never deeper than 4 pixels, and only where real shadow lies right outside it
    # (the dark underside of the 60 has the line's colour, but pale ground below it).
    outside = (alpha < 0.5) | (band == 0)
    deep = ndi.uniform_filter((outside & on_ramp & (red > 0.5)).astype(float), size=7) > 0.2
    line = (band > 0) & on_ramp & (red > 1.6) & deep & (ndi.distance_transform_edt(alpha >= 0.5) <= 4)
    may_grow = soft | line
    # Only from real shadow outside, and only a few pixels in: the soft edge of pale glass over clean
    # ground has the same colours and must stay.
    grown = ndi.binary_dilation(seeds, structure=np.ones((3, 3), bool), iterations=12, mask=seeds | may_grow)
    return grown & may_grow


def cut(picture, vision):
    solid = vision > 0.5
    # Vision leaves a small hole in the 7 (a glint); the hole in the jug's handle is real and large.
    holes, count = ndi.label(ndi.binary_fill_holes(solid) & ~solid)
    for index in range(1, count + 1):
        if (holes == index).sum() < 1500:
            solid |= holes == index
    alpha = estimate_alpha_cf(picture, trimap(solid, 8, 8))
    band = trimap(alpha > 0.5, 3, 3)
    alpha = estimate_alpha_cf(picture, band)
    shadow = floor_shadow(picture, alpha, band)
    band[shadow] = 0
    # The badge's pixels next to shadow just taken away are solved again, so the new edge is soft.
    # (Once only: a second round starts to nibble the badges' own dark undersides.)
    band[ndi.binary_dilation(shadow, np.ones((3, 3), bool)) & (band == 1)] = 0.5
    alpha = estimate_alpha_cf(picture, band)

    alpha = np.where(alpha < 0.02, 0, np.where(alpha > 0.98, 1, alpha))
    # Solid all through: three pixels in from the edge nothing is left for the matting to thin out.
    # (Holes that small are filled too; the one in the jug's handle is 4,700 pixels and stays.)
    body = alpha > 0.5
    gaps, count = ndi.label(ndi.binary_fill_holes(body) & ~body)
    for index in range(1, count + 1):
        if (gaps == index).sum() < 1500:
            body |= gaps == index
            alpha[gaps == index] = 1
    alpha[ndi.binary_erosion(body, disk(3))] = 1
    # Nothing that is not part of a badge: specks have no solid core.
    pieces, count = ndi.label(alpha > 0, structure=np.ones((3, 3), bool))
    for index in range(1, count + 1):
        piece = pieces == index
        if piece.sum() < 2000 or alpha[piece].max() < 0.9:
            alpha[piece] = 0
    colour = estimate_foreground_ml(picture, alpha)
    return np.clip(colour, 0, 1), alpha


def split(colour, alpha):
    """The nine badges in reading order, each as (rgb, alpha, box in the source)."""
    bodies, count = ndi.label(alpha > 0.5, structure=np.ones((3, 3), bool))
    sizes = ndi.sum(alpha > 0.5, bodies, range(1, count + 1))
    kept = [index + 1 for index in np.argsort(sizes)[::-1][:9]]
    if len(kept) != 9:
        raise SystemExit(f"expected nine badges, found {len(kept)}")
    # Every pixel goes with the nearest body, so soft edges stay with their badge.
    nearest = ndi.distance_transform_edt(~np.isin(bodies, kept), return_distances=False, return_indices=True)
    owner = bodies[nearest[0], nearest[1]]
    centres = {index: ndi.center_of_mass(bodies == index) for index in kept}
    rows = sorted(kept, key=lambda index: centres[index][0])
    order = [index for row in range(3) for index in sorted(rows[row * 3 : row * 3 + 3], key=lambda i: centres[i][1])]
    badges = []
    for index in order:
        own = np.where(owner == index, alpha, 0)
        ys, xs = np.where(own > 0)
        top, bottom, left, right = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
        badges.append((colour[top:bottom, left:right], own[top:bottom, left:right], (left, top, right, bottom)))
    return badges


def place(rgb, alpha):
    """One badge on the common canvas: centred left to right, standing on the base line."""
    ys, xs = np.where(alpha >= 0.5)
    height, width = alpha.shape
    left = round((CANVAS - (xs.max() + 1 + xs.min())) / 2)
    top = BASE_LINE - (ys.max() + 1)
    if left < 0 or top < 0 or left + width > CANVAS or top + height > CANVAS:
        raise SystemExit("a badge does not fit the canvas")
    canvas = np.zeros((CANVAS, CANVAS, 4))
    canvas[top : top + height, left : left + width, :3] = rgb
    canvas[top : top + height, left : left + width, 3] = alpha
    # Colour only where it can be seen, and three pixels beyond (for software that scales the colour
    # without the alpha); plain nothing elsewhere.
    near = ndi.binary_dilation(canvas[..., 3] > 0, disk(3))
    canvas[~near, :3] = 0
    solid = np.where(canvas[..., 3] >= 0.5)
    box = [int(solid[1].min()), int(solid[0].min()), int(solid[1].max()) + 1, int(solid[0].max()) + 1]
    return np.round(canvas * 255).astype(np.uint8), box


def sheet(tiles, ground, shape_colour, shape_opacity, labels):
    """The nine on one ground: as they are (left) and as plain silhouettes made of their alpha (right)."""
    gap, cell = 24, CANVAS
    side = 3 * cell + 4 * gap
    page = Image.new("RGB", (2 * side, side + 30), ground)
    draw = ImageDraw.Draw(page)
    ink = PEARL if sum(ground) < 380 else INK
    for index, tile in enumerate(tiles):
        x, y = gap + (index % 3) * (cell + gap), gap + (index // 3) * (cell + gap)
        picture = Image.fromarray(tile, "RGBA")
        page.paste(picture, (x, y), picture)
        mask = picture.getchannel("A").point(lambda value: round(value * shape_opacity))
        page.paste(Image.new("RGB", (cell, cell), shape_colour), (side + x, y), mask)
        # The base line, just outside each cell, to see that they stand level.
        for offset in (0, side):
            draw.line([(offset + x - 10, y + BASE_LINE), (offset + x - 2, y + BASE_LINE)], fill=ink)
        draw.text((x + 4, y + 2), labels[index], fill=ink)
    draw.text((gap, side + 6), "Left: the cut-outs. Right: their alpha alone as a flat shape (a badge not yet earned).", fill=ink)
    # Half size keeps the two sheets under a megabyte together; the badges themselves are full size.
    return page.resize((page.width // 2, page.height // 2), Image.LANCZOS)


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    source, mask, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    out.mkdir(parents=True, exist_ok=True)
    picture = np.asarray(Image.open(source).convert("RGB")).astype(np.float64) / 255
    vision = np.asarray(Image.open(mask).convert("L")).astype(np.float64) / 255
    if vision.shape != picture.shape[:2]:
        raise SystemExit("the mask is not the picture's size")
    colour, alpha = cut(picture, vision)
    tiles, record = [], {"canvas": [CANVAS, CANVAS], "baseLine": BASE_LINE, "source": source.name, "badges": {}}
    for day, (rgb, own, found) in zip(DAYS, split(colour, alpha)):
        tile, box = place(rgb, own)
        Image.fromarray(tile, "RGBA").save(out / f"badge-{day}.png", optimize=True)
        tiles.append(tile)
        record["badges"][f"badge-{day}.png"] = {
            "day": day,
            # Left, top, right, bottom of the solid badge on the canvas (right and bottom exclusive).
            "box": box,
            "size": [box[2] - box[0], box[3] - box[1]],
            "cutFromSource": [int(value) for value in found],
        }
        print(f"badge-{day}.png  box {box}  {box[2] - box[0]} x {box[3] - box[1]}")
    (out / "badges.json").write_text(json.dumps(record, indent=2) + "\n")
    labels = [str(day) for day in DAYS]
    sheet(tiles, PEARL, MIST, 1.0, labels).save(out / "sheet-light.png", optimize=True)
    sheet(tiles, INK, GLACIER, 0.28, labels).save(out / "sheet-dark.png", optimize=True)


if __name__ == "__main__":
    main()
