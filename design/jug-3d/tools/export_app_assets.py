"""Write what the iPhone app plays: every move as plain joint samples, and the numbers for the water.

    ./bl -b -P tools/export_app_assets.py

Reads   out/jug/jug.usdz     the timeline file (all clips end to end)
        viewer/jug.json      clip ranges, layers, blink times
Writes  out/app/JugClips.bin the moves, sampled 30 times a second, in the skeleton's own joint space
        out/app/JugGolden.json  a few values straight from the source, for the app's tests

Why not let the phone play the timeline itself: the body, the face and the gaze have to run at the same
time on one skeleton, and the app mixes them joint by joint (as the web viewer does). So the app gets the
samples and does the mixing.

File layout (little-endian): "JUGC", uint32 version, uint32 header length, header (JSON, UTF-8), zero
padding to a multiple of 4, then float32 values. A joint sample is 10 floats: translation xyz, rotation
xyzw, scale xyz. Offsets in the header count floats from the start of the values.
"""
import json
import math
import os
import struct
import sys

from pxr import Usd, UsdGeom, UsdSkel

from jug import spec
from jug.parts import body

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
USD = os.path.join(ROOT, "out", "jug", "jug.usdz")
MANIFEST = os.path.join(ROOT, "viewer", "jug.json")
OUT = os.path.join(ROOT, "out", "app")
VERSION = 1
TABLE = 65                                   # water tables: this many fills, evenly from 0 to 1

manifest = json.load(open(MANIFEST))
ranges = manifest["usdRanges"]
stage = Usd.Stage.Open(USD)
skel_prim = next(p for p in stage.Traverse() if p.IsA(UsdSkel.Skeleton))
anim_prim = next(p for p in stage.Traverse() if p.IsA(UsdSkel.Animation))
skel, anim = UsdSkel.Skeleton(skel_prim), UsdSkel.Animation(anim_prim)

paths = [str(j) for j in skel.GetJointsAttr().Get()]
names = [p.rsplit("/", 1)[-1] for p in paths]
assert len(set(names)) == len(names), "joint names must be unique without their paths"
parents = [paths.index(p.rsplit("/", 1)[0]) if "/" in p else -1 for p in paths]
anim_paths = [str(j) for j in anim.GetJointsAttr().Get()]
to_anim = [anim_paths.index(p) for p in paths]           # skeleton order -> animation order


def trs(translation, rotation, scale):
    im = rotation.GetImaginary()
    return [float(translation[0]), float(translation[1]), float(translation[2]),
            float(im[0]), float(im[1]), float(im[2]), float(rotation.GetReal()),
            float(scale[0]), float(scale[1]), float(scale[2])]


rest = []
for m in skel.GetRestTransformsAttr().Get():
    t, r, s = UsdSkel.DecomposeTransform(m)
    rest.append(trs(t, r, s))

T, R, S = anim.GetTranslationsAttr(), anim.GetRotationsAttr(), anim.GetScalesAttr()


def pose_at(frame):
    """All joints at one time code, in skeleton order."""
    t, r, s = T.Get(frame), R.Get(frame), S.Get(frame)
    return [trs(t[a], r[a], s[a]) for a in to_anim]


def usd_name(blender_name):
    return blender_name.replace(".", "_")


layers = {}
for layer, bones in manifest["layers"].items():
    layers[layer] = [names.index(usd_name(b)) for b in bones]
owned = sorted(i for idx in layers.values() for i in idx)
assert owned == list(range(len(names))), "every joint belongs to exactly one layer"


def layer_of(clip):
    if clip == manifest["gazeClip"]:
        return "gaze"
    if clip.startswith("Face_") or clip.startswith("Blink_"):
        return "face"
    return "body"


values = []                                  # the float payload


def put(floats):
    at = len(values)
    values.extend(floats)
    return at


def keep_short_way(samples, previous):
    """Flip a rotation where needed so that neighbouring samples blend the short way round."""
    for sample in samples:
        q = sample[3:7]
        if sum(a * b for a, b in zip(q, previous)) < 0.0:
            sample[3:7] = [-c for c in q]
        previous = sample[3:7]


header = {
    "version": VERSION,
    "fps": manifest["fps"],
    "joints": names,
    "parents": parents,
    "rest": put([f for joint in rest for f in joint]),
    "layers": layers,
    "clips": [],
    "gazeClip": manifest["gazeClip"],
    "blinkTimes": manifest["blinkTimes"],
    "expressions": manifest["expressions"],
    "blinking": manifest["blinking"],
}

golden = {"samples": [], "water": [], "facts": {}}
for clip, (start, end) in ranges.items():
    layer = layer_of(clip)
    idx = layers[layer]
    frames = [pose_at(f) for f in range(start, end + 1)]
    for column, joint in enumerate(idx):
        keep_short_way([frame[joint] for frame in frames], rest[joint][3:7])
    info = manifest["clips"].get(clip, {})
    header["clips"].append({
        "name": clip, "layer": layer, "frames": len(frames),
        "loop": bool(info.get("loop", clip == manifest["gazeClip"])),
        "face": info.get("face"),
        "offset": put([f for frame in frames for joint in idx for f in frame[joint]]),
    })
    for at in sorted({0, len(frames) // 3, len(frames) - 1}):
        for joint in (idx[0], idx[len(idx) // 2], idx[-1]):
            golden["samples"].append({"clip": clip, "frame": at, "joint": names[joint],
                                      "value": [round(v, 6) for v in frames[at][joint]]})

# ---- water: which shape does what, and the tables the wave limits need
shapes = [str(s) for s in anim.GetBlendShapesAttr().Get()]
fills = [i / (TABLE - 1) for i in range(TABLE)]
floor = body.C[2] + body.RW * math.sin(body.W_LAT_BOT)
ceiling = body.C[2] + body.RW * math.sin(body.LAT_MAX - math.radians(1.0))
header["water"] = {
    "shapes": shapes,
    "fillKeys": list(body.FILL_KEYS),
    "waveKeys": list(body.WAVE_KEYS),
    "sloshAmp": body.SLOSH_AMP, "rippleAmp": body.RIPPLE_AMP, "waveMax": body.WAVE_MAX,
    "table": TABLE,
    "room": put([0.5 * (body.water_level(f) - floor) for f in fills]),
    "head": put([ceiling - body.water_level(f) for f in fills]),
    "lean": put([math.tan(body.water_lat(f)) for f in fills]),
    "designFill": 0.85,
}
for fill, slosh, ripple in [(0.0, 0.0, 0.0), (0.05, 0.6, 1.0), (0.3, 0.0, 1.0), (0.5, -0.8, 0.4), (0.62, 0.0, 1.0),
                            (0.85, 1.0, 1.0), (0.97, 0.5, -1.0), (1.0, 0.0, 0.0)]:
    w = body.fill_weights(fill, slosh, ripple)
    golden["water"].append({"fill": fill, "slosh": slosh, "ripple": ripple,
                            "weights": [round(w[name], 6) for name in shapes]})

blob = json.dumps(header, separators=(",", ":")).encode("utf-8")
blob += b" " * (-len(blob) % 4)
os.makedirs(OUT, exist_ok=True)
with open(os.path.join(OUT, "JugClips.bin"), "wb") as fh:
    fh.write(b"JUGC")
    fh.write(struct.pack("<II", VERSION, len(blob)))
    fh.write(blob)
    fh.write(struct.pack("<%df" % len(values), *values))

# ---- where things are in the world, for placing the camera in the app
to_world = UsdGeom.Xformable(skel_prim).ComputeLocalToWorldTransform(Usd.TimeCode.Default())
bind = skel.GetBindTransformsAttr().Get()
where = {}
for joint in ("root", "cog", "face", "lip", "drop", "foot_L", "foot_R", "eye_L", "eye_R"):
    p = (bind[names.index(joint)] * to_world).ExtractTranslation()
    where[joint] = [round(float(c), 4) for c in p]
golden["facts"] = {
    "joints": len(names), "clips": len(header["clips"]), "floats": len(values),
    "upAxis": str(UsdGeom.GetStageUpAxis(stage)), "metresPerUnit": UsdGeom.GetStageMetersPerUnit(stage),
    "where": where, "bodyCentre": [0.0, spec.BODY_C[2], 0.0], "bodyRadius": spec.BODY_R,
}
with open(os.path.join(OUT, "JugGolden.json"), "w") as fh:
    json.dump(golden, fh, indent=1)

print("APP joints", len(names), "| clips", len(header["clips"]), "| floats", len(values),
      "| bytes", os.path.getsize(os.path.join(OUT, "JugClips.bin")))
print("APP layers", {k: len(v) for k, v in layers.items()})
print("APP where", where)
print("APP shapes", shapes)
