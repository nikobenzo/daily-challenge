"""Open the iPhone file on its own, with nothing else from the build, and render frames of its timeline.

Run:  bl -b -P usd_roundtrip.py -- <file.usdz> <manifest.json> <outDir> Walk:0.3,Face_Happy:1.0,...

Each item is a clip name and how far through it (0..1). This reads only what is inside the .usdz, so it shows
what the file itself carries: shapes, skeleton motion, water level, materials as plain opacity.
"""
import json
import os
import sys

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
path, manifest_path, out_dir, wanted = args[0], args[1], args[2], args[3]
ranges = json.load(open(manifest_path))["usdRanges"]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=path)
scene = bpy.context.scene
print("ROUNDTRIP objects:", sorted(o.name for o in scene.objects)[:40])
print("ROUNDTRIP armatures:", [o.name for o in scene.objects if o.type == "ARMATURE"],
      "| actions:", [(a.name, tuple(round(v) for v in a.frame_range)) for a in bpy.data.actions])

world = bpy.data.worlds.new("W")
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.93, 0.94, 0.97, 1.0)
bg.inputs[1].default_value = 1.0
scene.world = world

def lamp(name, loc, energy, size):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.size = energy, size
    obj = bpy.data.objects.new(name, data)
    obj.location = loc
    obj.rotation_euler = (Vector((0, 0, 0.10)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)

lamp("Key", (-0.35, -0.45, 0.50), 9.0, 0.5)
lamp("Rim", (0.40, 0.35, 0.35), 5.0, 0.4)

floor = bpy.data.meshes.new("Floor")
floor.from_pydata([(-2, -2, 0), (2, -2, 0), (2, 2, 0), (-2, 2, 0)], [], [(0, 1, 2, 3)])
scene.collection.objects.link(bpy.data.objects.new("Floor", floor))

cam_data = bpy.data.cameras.new("Cam")
cam_data.lens = 70
cam = bpy.data.objects.new("Cam", cam_data)
cam.location = (-0.30, -0.62, 0.17)
cam.rotation_euler = (Vector((0, 0, 0.105)) - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(cam)
scene.camera = cam

scene.render.engine = "CYCLES"
scene.cycles.samples = 20
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 340, 400
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "Standard"

os.makedirs(out_dir, exist_ok=True)
for item in wanted.split(","):
    name, frac = item.split(":")
    start, end = ranges[name]
    frame = round(start + float(frac) * (end - start))
    scene.frame_set(frame)
    scene.render.filepath = os.path.join(out_dir, f"usd_{name}_{frame}.png")
    bpy.ops.render.render(write_still=True)
    print("ROUNDTRIP rendered", name, "frame", frame)
