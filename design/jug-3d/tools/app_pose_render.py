"""Render what the iPhone app will show, from the app's own files and the poses its code produced.

    ./bl -b -P tools/app_pose_render.py -- <scenario.json> <outDir> [samples]

Opens out/app/Jug.usdz alone (the model the app ships), puts each joint where the app's director put it
(joint transforms relative to the parent joint, exactly what the app hands to the skeleton), sets the
water's blend shape weights, and renders through the app's camera. This checks the data path
file -> Swift -> joints on the real model. It does not check the phone's renderer or its lighting.
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[sys.argv.index("--") + 1:]
scenario = json.load(open(args[0]))
out_dir = args[1]
samples = int(args[2]) if len(args) > 2 else 24

# The app's stage, in the model's world (metres, Y up, the face toward +Z): see JugCharacterView.swift.
EYE, TARGET, FOV_Y = (0.0105, 0.1725, 0.893), (0.0105, 0.1425, 0.0), 20.0
VIEW = (120, 166)                              # points


def to_blender(p):                             # Y-up world -> Blender's Z-up
    return Vector((p[0], -p[2], p[1]))


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=os.path.join(os.path.dirname(HERE), "out", "app", "Jug.usdz"))
scene = bpy.context.scene
arm = next(o for o in scene.objects if o.type == "ARMATURE")
water = next(o for o in scene.objects if o.type == "MESH" and o.data.shape_keys)
names = scenario["joints"]
missing = [n for n in names if n not in arm.pose.bones]
print("APPPOSE bones", len(arm.pose.bones), "| missing", missing, "| water keys",
      [k.name for k in water.data.shape_keys.key_blocks][:14])


def local(v):
    """A joint transform from the app (10 floats) as a matrix."""
    m = Quaternion((v[6], v[3], v[4], v[5])).to_matrix().to_4x4()
    m = Matrix.Translation(v[0:3]) @ m @ Matrix.Diagonal((v[7], v[8], v[9], 1.0))
    return m


def rest_local(bone):
    return bone.parent.matrix_local.inverted() @ bone.matrix_local if bone.parent else bone.matrix_local.copy()


def apply(shot):
    for name, v in zip(names, shot["joints"]):
        pb = arm.pose.bones[name]
        pb.matrix_basis = rest_local(pb.bone).inverted() @ local(v)
    blocks = water.data.shape_keys.key_blocks
    for name, w in zip(scenario["shapes"], shot["water"]):
        blocks[name].slider_min, blocks[name].slider_max = -2.0, 2.0
        blocks[name].value = w
    bpy.context.view_layer.update()


world = bpy.data.worlds.new("W")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.93, 0.95, 0.98, 1.0)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.55
scene.world = world
for name, loc, energy, size in (("Key", (-0.45, -0.75, 0.75), 4.0, 0.6), ("Rim", (0.5, 0.45, 0.4), 2.0, 0.4)):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.size = energy, size
    lamp = bpy.data.objects.new(name, data)
    lamp.location = loc
    lamp.rotation_euler = (Vector((0, 0, 0.11)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(lamp)
floor = bpy.data.meshes.new("Floor")
floor.from_pydata([(-3, -3, 0), (3, -3, 0), (3, 3, 0), (-3, 3, 0)], [], [(0, 1, 2, 3)])
scene.collection.objects.link(bpy.data.objects.new("Floor", floor))

cam_data = bpy.data.cameras.new("Cam")
cam_data.sensor_fit = "VERTICAL"
cam_data.angle_y = math.radians(FOV_Y)
cam = bpy.data.objects.new("Cam", cam_data)
cam.location = to_blender(EYE)
cam.rotation_euler = (to_blender(TARGET) - to_blender(EYE)).to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(cam)
scene.camera = cam
scene.render.engine = "CYCLES"
scene.cycles.samples = samples
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = VIEW[0] * 3, VIEW[1] * 3
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "Standard"

# The mapping check: the app's rest pose must leave every bone exactly where the model has it.
rest_shot = next((s for s in scenario["shots"] if s["name"] == "rest"), None)
os.makedirs(out_dir, exist_ok=True)
for shot in scenario["shots"]:
    apply(shot)
    worst = max((pb.matrix.translation - pb.bone.matrix_local.translation).length for pb in arm.pose.bones)
    scene.render.filepath = os.path.join(out_dir, "app_%s.png" % shot["name"])
    bpy.ops.render.render(write_still=True)
    print("APPPOSE rendered", shot["name"], shot["move"], shot["face"], "fill %.3f" % shot["fill"],
          "| furthest bone from rest %.1f mm" % (worst * 1000.0))
