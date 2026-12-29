"""Write the water's part of the app's moves file, without Blender.

    python3 tools/export_water.py <JugClips.bin> [<out JugClips.bin>] [--profile <out.json>] [--golden <out.json>] [--facts]

The moves (joint samples) in JugClips.bin come from a Blender build (tools/export_app_assets.py).
The water does not: it is the glass's own inner shape, which jug/parts/body.py works out with numpy
alone (jug/vessel.py). This tool reads a moves file, replaces what it says about the water and
writes it back as version 2, leaving every joint sample as it was. tools/export_app_assets.py writes
the same water through the same code when a full build is run.

    --profile  how far back the water reaches at each height, for tools/level_ladder.py
    --golden   values for iOS/DailyChallengeTests/JugCharacterTests.swift
    --facts    prints the vessel's main numbers

Needs numpy; run it from design/jug-3d.
"""
import json
import os
import struct
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
try:
    import bpy  # noqa: F401  (inside Blender nothing needs standing in for)
except ImportError:
    # jug.parts.body imports Blender for the functions that build objects. Its geometry is plain
    # numpy, so empty modules of those names are enough here.
    for name in ("bpy", "mathutils"):
        sys.modules[name] = types.ModuleType(name)
    sys.modules["mathutils"].Matrix = sys.modules["mathutils"].Vector = object

from jug import vessel  # noqa: E402

VERSION = 2


def read(path):
    data = open(path, "rb").read()
    if data[:4] != b"JUGC":
        raise SystemExit("%s is not a moves file" % path)
    version, length = struct.unpack("<II", data[4:12])
    header = json.loads(data[12:12 + length].decode("utf-8"))
    count = (len(data) - 12 - length) // 4
    values = list(struct.unpack("<%df" % count, data[12 + length:]))
    return version, header, values


def write(path, header, values):
    blob = json.dumps(header, separators=(",", ":")).encode("utf-8")
    blob += b" " * (-len(blob) % 4)
    with open(path, "wb") as fh:
        fh.write(b"JUGC")
        fh.write(struct.pack("<II", VERSION, len(blob)))
        fh.write(blob)
        fh.write(struct.pack("<%df" % len(values), *values))


def replace_water(header, values):
    """Drops the tables of the water that was there (they are the last values in the file) and puts
    the vessel in their place."""
    old = header.get("water", {})
    tables = [old[key] for key in ("room", "head", "lean", "points", "normals", "levels") if isinstance(old.get(key), int)]
    if tables:
        start = min(tables)
        stride = 10
        used = header["rest"] + len(header["joints"]) * stride
        for clip in header["clips"]:
            used = max(used, clip["offset"] + clip["frames"] * len(header["layers"][clip["layer"]]) * stride)
        if start < used:
            raise SystemExit("the water's tables are not the last values in the file")
        del values[start:]

    def put(floats):
        at = len(values)
        values.extend(float(f) for f in floats)
        return at

    header["version"] = VERSION
    header["water"] = vessel.section(put)


def option(name):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else None


if __name__ == "__main__":
    paths = [a for i, a in enumerate(sys.argv[1:], 1)
             if not a.startswith("--") and sys.argv[i - 1] not in ("--profile", "--golden")]
    if "--facts" in sys.argv:
        for key, value in vessel.facts().items():
            print("%-14s %.6f" % (key, value))
    if option("--profile"):
        json.dump(vessel.back_profile(), open(option("--profile"), "w"))
    if option("--golden"):
        json.dump(vessel.golden(), open(option("--golden"), "w"), indent=1)
    if paths:
        version, header, values = read(paths[0])
        before = len(values)
        replace_water(header, values)
        out = paths[1] if len(paths) > 1 else paths[0]
        write(out, header, values)
        water = header["water"]
        print("WATER version %d -> %d | %d x %d points | %d levels | values %d -> %d | bytes %d"
              % (version, VERSION, water["rows"], water["columns"], water["levelCount"], before, len(values),
                 os.path.getsize(out)))
    elif not any(a in sys.argv for a in ("--facts", "--profile", "--golden")):
        sys.exit(__doc__)
