"""Render stills of the built jug (reads out/jug/jug.blend, written by tools/build_jug.py).

    ./bl -b -P tools/render_stills.py -- SETS [--res 448] [--samples 24] [--clay] [--only NAME,NAME]

SETS is a comma list of: hero, turn, faces, blink, fill, poses, spout, sheet
("sheet" is a quick clay check of every body clip at five moments). Output: out/jug/stills/<name>.png

The hero picture also takes --fill 0.62 --ripple 1.0 --tilt -14 (water level, waves, tilt of the eye pair;
the set on the viewer page was made with exactly these) and --draft (keep --res and --samples as given).
--set "light=0.9;world=0.8;Jug_Water:Emission Strength=0.5;Boot_Rubber:Base Color=x0.6" tries a look
without rebuilding; values that work belong in jug/common.py and the parts' materials.
"""
import math
import os
import sys

import bpy

from jug import clips, common, spec
from jug.parts import body, eyes

argv = sys.argv[sys.argv.index("--") + 1:]
sets = argv[0].split(",")


def opt(name, default=None):
    return argv[argv.index(name) + 1] if name in argv else default


RES = int(opt("--res", 448))
SAMPLES = int(opt("--samples", 24))
CLAY = "--clay" in argv
ONLY = opt("--only").split(",") if opt("--only") else None
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(HERE, "out", "jug", "stills")
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.open_mainfile(filepath=os.path.join(HERE, "out", "jug", "jug.blend"))
arm = bpy.data.objects["Jug_Rig"]
objects = {o.name: o for o in bpy.data.objects if o.parent is arm and o.type == "MESH"}
ground = clips.Ground(arm, objects)
clips.measure_room(ground)
FACE = spec.sphere_point(spec.FACE_YAW, spec.FACE_PITCH)
CZ = spec.BODY_C[2]
MID = (0.0, 0.0, CZ - 0.012)
HERO_RIPPLE = float(opt("--ripple", 0.0))
HERO_FILL = float(opt("--fill", body.DEFAULT_FILL))

# --set "light=0.8;world=0.6;Jug_Water:Emission Strength=0.5": try a look without rebuilding.
# light and world scale the studio's lamps and sky; Material:Input sets a Principled BSDF input.
for item in filter(None, (opt("--set") or "").split(";")):
    key, value = item.split("=")
    if key == "light":
        for lamp in bpy.data.lights:
            lamp.energy *= float(value)
    elif key == "world":
        bpy.context.scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value *= float(value)
    else:
        mat, socket = key.split(":")
        inp = bpy.data.materials[mat].node_tree.nodes["Principled BSDF"].inputs[socket]
        if value.startswith("x"):            # "x0.6" multiplies what is there (a colour keeps its alpha)
            k = float(value[1:])
            old = inp.default_value
            inp.default_value = old * k if isinstance(old, float) else [old[0] * k, old[1] * k, old[2] * k, old[3]]
        else:
            nums = [float(v) for v in value.split(",")]
            inp.default_value = nums[0] if len(nums) == 1 else nums
    print("LOOK", item)


def shot(name, clip=None, frame=0, face="open", look=(0.0, 0.0), fill=body.DEFAULT_FILL, tip=0.0, swing=0.0,
         view="front", target=MID, distance=0.62, res=None, samples=None, aspect=1.0, lids=None, ripple=0.0,
         face_tilt=0.0):
    if ONLY and name not in ONLY:
        return
    fn = clips.BODY_CLIPS[clip][0] if clip else None
    pose = fn(frame, clips.BODY_CLIPS[clip][1]) if fn else clips.Pose()
    pose.tip += tip
    pose.swing += swing
    pose.face_tilt += face_tilt
    ground.settle(pose)
    eyes.set_look(arm, look[0], look[1])
    if face in ("happy", "asleep"):          # closed-eye arcs are drawn where the eyes were looking
        eyes.set_look_at(arm, clips.VIEWER)
    eyes.set_expression(arm, face)
    if lids:                                 # (upper, lower): a moment of a blink
        eyes.set_lids(arm, upper=lids[0], lower=lids[1])
    body.set_fill(fill, ripple=ripple)
    bpy.context.view_layer.update()
    path = os.path.join(OUT, name + ".png")
    common.render(path, res=res or RES, samples=samples or SAMPLES, view=view, target=target,
                  distance=distance, clay=CLAY, aspect=aspect)
    print("STILL", path)


if "hero" in sets:
    draft = "--draft" in argv            # a quick look test: keep the size and samples asked for
    shot("hero", look=(-0.25, 0.3), res=RES if draft else max(RES, 800),
         samples=SAMPLES if draft else max(SAMPLES, 48), ripple=HERO_RIPPLE, fill=HERO_FILL,
         face_tilt=float(opt("--tilt", 0.0)))
if "turn" in sets:
    for v in ("quarter_r", "quarter_l", "side_r", "back"):
        shot("turn_" + v, view=v)
if "faces" in sets:
    for e in ("open", "happy", "asleep", "sleepy", "wide", "sad", "focus"):
        shot("face_" + e, face=e, target=FACE, distance=0.20, res=min(RES, 384))
    for name, xy in (("look_left", (-1, 0)), ("look_right", (1, 0)), ("look_up", (0, 1)), ("look_down", (0, -1))):
        shot(name, look=xy, target=FACE, distance=0.20, res=min(RES, 384))
if "blink" in sets:
    # the moments of eyes.key_blink: the upper lid drops, the lower one rises a little to meet it
    for i, b in enumerate((0.0, 0.55, 1.0, 0.60, 0.12)):
        shot("blink_%d" % i, lids=((1.0 - 0.13) * b, 0.13 * b), target=FACE, distance=0.20, res=min(RES, 384))
if "fill" in sets:
    for f in (0.0, 0.33, 0.66, 1.0):
        shot("fill_%03d" % round(f * 100), fill=f)
if "poses" in sets:
    shot("pose_walk", clip="Walk", frame=4, look=(0.2, 0.0))
    shot("pose_jump", clip="Jump", frame=18, face="wide", look=(0.0, 0.5), target=(0, 0, CZ + 0.012), distance=0.74)
    shot("pose_cheer", clip="Cheer", frame=20, face="happy", target=(0, 0, CZ + 0.016), distance=0.76)
    shot("pose_hello", clip="Hello", frame=20, face="happy")
    shot("pose_pour", clip="Pour", frame=34, face="focus", look=(-0.8, -0.6))
    shot("pose_dance", clip="Dance", frame=8, face="happy")
    shot("pose_sleep", clip="Sleep", frame=75, face="asleep")
    shot("pose_thirsty", clip="Thirsty", frame=80, face="sad", look=(0.0, -0.6), fill=0.08)
if "spout" in sets:
    shot("spout_up", tip=45, look=(-0.5, 0.8))
    shot("spout_front", swing=70, tip=10, look=(0.0, 0.2))
    shot("spout_back", swing=-150, look=(0.6, 0.0), view="quarter_l")
if "sheet" in sets:
    for clip, (fn, frames, loop) in clips.BODY_CLIPS.items():
        for i in range(5):
            f = round(frames * i / 5) if loop else round(frames * (i + 0.5) / 5)
            shot(f"sheet_{clip}_{i}", clip=clip, frame=f, res=min(RES, 320), view="quarter_r" if i % 2 else "front",
                 target=(0, 0, CZ + 0.002), distance=0.78)
