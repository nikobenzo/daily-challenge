"""Smoke test of the glTF path: example part with two tiny clips. ./bl -b -P tools/export_smoke.py -- out/_example/smoke.glb"""
import sys

import bpy

from jug import common, rigbase
from jug.parts import _example

out = sys.argv[sys.argv.index("--") + 1]
common.reset_scene()
col = common.new_collection("Jug")
arm, objects = rigbase.build_rig(col, [_example])

arm.animation_data_create()
for clip, (dx, dz) in {"Slide": (0.03, 0.0), "Hop": (0.0, 0.03)}.items():
    act = bpy.data.actions.new(clip)
    arm.animation_data.action = act
    pb = arm.pose.bones[_example.BONE]
    for frame, k in ((1, 0.0), (15, 1.0), (30, 0.0)):
        pb.location = (dx * k, dz * k, 0.0)
        pb.keyframe_insert("location", frame=frame)
    track = arm.animation_data.nla_tracks.new()
    track.name = clip
    track.strips.new(clip, 1, act)
    arm.animation_data.action = None
    pb.location = (0, 0, 0)

bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=True,
                          export_animation_mode="NLA_TRACKS", export_def_bones=True,
                          export_cameras=False, export_lights=False, export_yup=True)
print("EXPORTED", out)
