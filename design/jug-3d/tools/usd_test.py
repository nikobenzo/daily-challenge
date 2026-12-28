"""USD experiment: can this Blender write a USDZ with skeleton, skin, shape keys and animation, headless?
./bl -b -P tools/usd_test.py -- out/_example/test.usdz"""
import sys

import bpy

from jug import clipkit, common, rigbase
from jug.parts import _example

out = sys.argv[sys.argv.index("--") + 1]
common.reset_scene()
clipkit.setup_scene()
col = common.new_collection("Jug")
arm, objects = rigbase.build_rig(col, [_example])
ball = objects["Example_Ball"]
ball.shape_key_add(name="Basis")
big = ball.shape_key_add(name="Big")
for i, v in enumerate(ball.data.vertices):
    big.data[i].co = v.co + (v.co - _example.POS) * 0.4

pb = arm.pose.bones[_example.BONE]
with clipkit.Clip(arm, "Move") as clip:
    for f in range(0, 31):
        pb.location = (0.03 * (1 - abs(f - 15) / 15), 0, 0)
        clip.key(f, [_example.BONE])
with clipkit.Clip(arm, "CogTurn") as clip:
    for f in range(0, 21):
        arm.pose.bones["cog"].rotation_euler = (0, f / 40, 0)
        clip.key(f, ["cog"])

# Lay the clips end to end on one timeline: USD carries a single animation.
ad = arm.animation_data
cursor = 0
ranges = {}
for track in ad.nla_tracks:
    strip = track.strips[0]
    length = int(strip.action.frame_range[1])
    strip.frame_start_ui = cursor if hasattr(strip, "frame_start_ui") else cursor
    strip.frame_start = cursor
    strip.frame_end = cursor + length
    strip.extrapolation = "NOTHING"
    track.mute = False
    ranges[track.name] = (cursor, cursor + length)
    cursor += length + 1
scene = bpy.context.scene
scene.frame_start, scene.frame_end = 0, cursor - 1
print("RANGES", ranges)

res = bpy.ops.wm.usd_export(filepath=out, selected_objects_only=False, export_animation=True,
                            export_armatures=True, export_shapekeys=True, only_deform_bones=False,
                            export_materials=True, generate_preview_surface=True,
                            export_lights=False, export_cameras=False, root_prim_path="/Jug")
print("USD", res, out)

from pxr import Usd, UsdSkel  # noqa: E402  (bundled with Blender)

stage = Usd.Stage.Open(out)
print("STAGE", stage.GetStartTimeCode(), stage.GetEndTimeCode(), stage.GetTimeCodesPerSecond(), "up", stage.GetMetadata("upAxis"), "mpu", stage.GetMetadata("metersPerUnit"))
for prim in stage.Traverse():
    t = prim.GetTypeName()
    extra = ""
    if t == "Skeleton":
        extra = " joints=" + str(list(UsdSkel.Skeleton(prim).GetJointsAttr().Get()))
    if t == "SkelAnimation":
        an = UsdSkel.Animation(prim)
        extra = " joints=" + str(len(an.GetJointsAttr().Get() or [])) + " rotSamples=" + str(an.GetRotationsAttr().GetNumTimeSamples()) + \
                " blendShapes=" + str(list(an.GetBlendShapesAttr().Get() or []))
    if t in ("Skeleton", "SkelAnimation", "Mesh", "BlendShape", "Material", "SkelRoot", "Xform"):
        print("PRIM", t, prim.GetPath(), extra)
