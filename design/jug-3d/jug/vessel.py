"""The inside of the glass, as the iPhone app needs it to draw the water.

The app does not carry a water shape. It carries the vessel: the surface the water lies against, as a
grid of points, and a table that turns a share of the jug's volume into the height of the surface.
Each frame it cuts that surface with the water's own level plane (JugWater.swift), so the water is
level whatever the jug does and can stand anywhere between empty and the brim.

Plain numpy: nothing here needs Blender (`jug.parts.body` imports it, but its geometry does not use
it; tools/export_water.py stands in for it when Blender is not there).

Vessel space is the "body" joint's own: origin at the middle of the belly (spec.BODY_C), x toward
the handle, y up, z toward the viewer. A point of the model (x, y, z; z up, -y toward the viewer)
is (x - Cx, z - Cz, Cy - y) there.
"""
import math

import numpy as np

from . import spec
from .parts import body

# The drawn water lies inside the glass wall, as the old water did (body.RW): seen through the outer
# skin alone there is no gap between glass and water.
WALL_DEPTH = 0.65
RADIUS = body.R - WALL_DEPTH * body.T
# The belly is a ball below the neck: rows every five degrees of latitude, the lowest one at the pole.
LATITUDES = np.radians(np.arange(-90.0, math.degrees(body.LAT_MAX) + 0.01, 5.0))
# How far under the top of the drawn wall the surface of a full jug stands.
BRIM_CLEARANCE = 0.0004
# Heights of the surface for this many shares of the volume, evenly from empty to the brim.
LEVELS = 129


def to_vessel(points):
    """Model coordinates (..., 3) to vessel space."""
    p = np.asarray(points, dtype=float)
    c = body.C
    return np.stack([p[..., 0] - c[0], p[..., 2] - c[2], c[1] - p[..., 1]], axis=-1)


def grid():
    """The surface the water lies against: points (rows, columns, 3) in model coordinates, from the
    pole of the belly up to the rim, on the glass's own columns."""
    g = body.glass_arrays()
    phi = g["phi"]
    rows = [body._sphere(RADIUS, np.full(len(phi), lat), phi) for lat in LATITUDES]
    wall = (1.0 - WALL_DEPTH) * g["outer"] + WALL_DEPTH * g["inner"]
    rows.extend(wall[1:])                       # wall[0] is the belly's top row again
    return np.stack(rows)


def normals(points):
    """Outward normals of the grid (rows, columns, 3): the belly's are exact, the neck's come from
    the grid itself."""
    n = body._grid_normals(points, periodic=True)
    belly = len(LATITUDES)
    n[:belly] = body._unit(points[:belly] - body.C)
    n[0] = np.array([0.0, 0.0, -1.0])           # the pole: all its columns are one point
    return n


def _area(skin, z):
    """Area of the neck's cross-section at height z, inside the glass's inner skin (K+1, n, 3)."""
    heights = skin[:, :, 2]
    ring = np.empty((skin.shape[1], 2))
    for column in range(skin.shape[1]):
        zz = heights[:, column]
        k = int(np.clip(np.searchsorted(zz, z) - 1, 0, len(zz) - 2))
        t = np.clip((z - zz[k]) / (zz[k + 1] - zz[k]), 0.0, 1.0)
        ring[column] = (skin[k, column] + t * (skin[k + 1, column] - skin[k, column]))[:2]
    x, y = ring[:, 0], ring[:, 1]
    return 0.5 * abs(float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))


_CURVE = {}


def _curve():
    """Volume against height, worked out once: heights from the floor of the glass to the highest
    point of the rim, and the cubic metres the glass really holds below each (the inner skin's ball
    up to the neck, then the neck's cross-sections)."""
    if not _CURVE:
        inner_r = body.R - body.T
        floor = body.C[2] - inner_r
        join = body.C[2] + inner_r * math.sin(body.LAT_MAX)
        skin = body.glass_arrays()["inner"]
        low = np.linspace(floor, join, 1500)
        h = low - floor
        ball = math.pi * h * h * (3.0 * inner_r - h) / 3.0
        high = np.linspace(join, float(skin[-1][:, 2].min()), 1500)
        areas = np.array([_area(skin, q) for q in high])
        neck = ball[-1] + np.concatenate([[0.0], np.cumsum(0.5 * (areas[1:] + areas[:-1]) * np.diff(high))])
        _CURVE["z"] = np.concatenate([low, high[1:]])
        _CURVE["v"] = np.concatenate([ball, neck[1:]])
    return _CURVE["z"], _CURVE["v"]


def volume(z):
    """Cubic metres the glass holds below height z (model coordinates), up to the lowest point of
    the rim; above that the glass holds no more."""
    zs, vs = _curve()
    return float(np.interp(z, zs, vs))


def brim(points):
    """Height (model coordinates) of the surface in a full jug: just under the lowest point of the
    top of the wall, which is where the rim is lowest (at the handle)."""
    return float(points[-1][:, 2].min()) - BRIM_CLEARANCE


def levels(top):
    """Height of the surface (model coordinates) for LEVELS shares of the volume below `top`, evenly
    from 0 to 1. Strictly rising."""
    zs, vs = _curve()
    full = volume(top)
    out = np.interp(np.linspace(0.0, 1.0, LEVELS) * full, vs, zs)
    out[0], out[-1] = zs[0], top
    return [float(h) for h in out]


def describe():
    """Everything the app's file says about the water. Lists of floats are flat; the caller places
    them among the file's values."""
    points = grid()
    top = brim(points)
    heights = levels(top)
    assert all(b > a for a, b in zip(heights, heights[1:])), "the level table must rise"
    assert (np.diff(points[1:, :, 2], axis=0) > 0).all(), "every column of the vessel must rise"
    local = to_vessel(points)
    nrm = to_vessel(normals(points) + body.C)
    lowest = int(points[-1][:, 2].argmin())
    return {
        "joint": "body",
        # "Up" in the skeleton's own space, which is the model's: z.
        "up": [0.0, 0.0, 1.0],
        "rows": int(points.shape[0]),
        "columns": int(points.shape[1]),
        "points": local.astype(float).ravel().tolist(),
        "normals": nrm.astype(float).ravel().tolist(),
        "levels": [h - body.C[2] for h in heights],
        "brim": top - body.C[2],
        "floor": heights[0] - body.C[2],
        # Where water leaves: the tip of the lip, and the column of the grid that runs up to it.
        "spout": to_vessel(np.array(spec.SPOUT_TIP)).tolist(),
        "spoutColumn": 0,
        # Where the rim is lowest (the handle's side): the first place a full jug runs over.
        "lowColumn": lowest,
        "capacity": volume(top),
    }


def facts():
    """Numbers for the documents and the tests."""
    points = grid()
    top = brim(points)
    floor = body.C[2] - (body.R - body.T)
    join = body.C[2] + (body.R - body.T) * math.sin(body.LAT_MAX)
    rim = body.glass_arrays()["neck"]["apex"][:, 2]
    return {
        "floor": floor, "brim": top, "neckFrom": join,
        "rimLowest": float(rim.min()), "rimHighest": float(rim.max()),
        "capacity": volume(top), "bellyShare": volume(join) / volume(top),
        "oldGoal": spec.WATER_MIN_Z + 0.85 * (spec.WATER_MAX_Z - spec.WATER_MIN_Z),
        "oldGoalShare": volume(spec.WATER_MIN_Z + 0.85 * (spec.WATER_MAX_Z - spec.WATER_MIN_Z)) / volume(top),
    }


def back_profile():
    """[[height above the ground, radius]] of the drawn water's far side (away from the viewer), for
    tools/level_ladder.py: how far back the surface reaches at each height."""
    points = grid()
    phi = body.glass_arrays()["phi"]
    column = int(np.argmin(np.abs(phi - 1.5 * math.pi)))
    return [[float(p[2]), float(math.hypot(p[0] - body.C[0], p[1] - body.C[1]))] for p in points[:, column]]


def section(put):
    """The "water" entry of the app file's header. `put(floats)` stores a list among the file's
    values and returns where it starts."""
    entry = describe()
    entry["levelCount"] = len(entry["levels"])
    for key in ("points", "normals", "levels"):
        entry[key] = put(entry[key])
    return entry


def golden():
    """A few values straight from the source, for the app's tests (JugCharacterTests)."""
    entry = describe()
    points = np.array(entry["points"]).reshape(entry["rows"], entry["columns"], 3)
    picks = [(0, 0), (9, 0), (18, 18), (26, 36), (30, 0), (entry["rows"] - 1, 0),
             (entry["rows"] - 1, entry["lowColumn"]), (entry["rows"] - 1, 18)]
    count = len(entry["levels"])
    return {
        "rows": entry["rows"], "columns": entry["columns"], "levelCount": count,
        "brim": round(entry["brim"], 6), "floor": round(entry["floor"], 6),
        "spout": [round(v, 6) for v in entry["spout"]], "lowColumn": entry["lowColumn"],
        "capacityMillilitres": round(entry["capacity"] * 1e6, 3),
        "points": [{"row": r, "column": c, "value": [round(float(v), 6) for v in points[r, c]]} for r, c in picks],
        "levels": [{"index": i, "value": round(entry["levels"][i], 6)} for i in (0, 1, count // 8, count // 2, count - 2, count - 1)],
    }
