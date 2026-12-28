"""Export experiment: which channels does each export mode write for layered clips?
./bl -b -P tools/export_test.py -- out/_example/test MODE KEEP     (MODE: ACTIONS | NLA_TRACKS, KEEP: 0 | 1)

Clips: Move (example bone moves), Hold (example bone held away from rest, never changes),
CogOnly (only cog turns), Morph (shape key only)."""
import sys

import bpy

from jug import common, rigbase
from jug.parts import _example

args = sys.argv[sys.argv.index("--") + 1:]
out, mode, keep = args[0], args[1], args[2] == "1"
common.reset_scene()
col = common.new_collection("Jug")
arm, objects = rigbase.build_rig(col, [_example])
ball = objects["Example_Ball"]
ball.shape_key_add(name="Basis")
big = ball.shape_key_add(name="Big")
for i, v in enumerate(ball.data.vertices):
    big.data[i].co = v.co + (v.co - _example.POS) * 0.4


def push(owner, name, act):
    track = owner.animation_data.nla_tracks.new()
    track.name = name
    track.strips.new(name, 1, act)
    owner.animation_data.action = None


arm.animation_data_create()
pb = arm.pose.bones[_example.BONE]
cog = arm.pose.bones["cog"]

act = bpy.data.actions.new("Move")
arm.animation_data.action = act
for frame, k in ((1, 0.0), (15, 1.0), (30, 0.0)):
    pb.location = (0.03 * k, 0, 0)
    pb.keyframe_insert("location", frame=frame)
push(arm, "Move", act)
pb.location = (0, 0, 0)

act = bpy.data.actions.new("Hold")
arm.animation_data.action = act
for frame in (1, 30):
    pb.location = (0, 0.02, 0)
    pb.keyframe_insert("location", frame=frame)
push(arm, "Hold", act)
pb.location = (0, 0, 0)

act = bpy.data.actions.new("CogOnly")
arm.animation_data.action = act
for frame, k in ((1, 0.0), (20, 0.5)):
    cog.rotation_euler = (0, k, 0)
    cog.keyframe_insert("rotation_euler", frame=frame)
push(arm, "CogOnly", act)
cog.rotation_euler = (0, 0, 0)

keys = ball.data.shape_keys
keys.animation_data_create()
act = bpy.data.actions.new("Morph")
keys.animation_data.action = act
for frame, k in ((1, 0.0), (24, 1.0)):
    big.value = k
    big.keyframe_insert("value", frame=frame)
push(keys, "Morph", act)
big.value = 0.0

bpy.ops.export_scene.gltf(filepath=out + f"_{mode}_{int(keep)}.glb", export_format="GLB", export_animations=True,
                          export_animation_mode=mode, export_def_bones=False,
                          export_optimize_animation_size=True,
                          export_optimize_animation_keep_anim_armature=keep,
                          export_cameras=False, export_lights=False, export_yup=True)
print("EXPORTED", out, mode, keep)
