"""Build the whole jug: parts -> rig -> clips -> files.

    ./bl -b -P tools/build_jug.py -- [--clips Idle,Walk] [--no-usd] [--no-anim]

Writes:
    out/jug/jug.blend        the source scene: rig, materials, studio, every clip on its own NLA track
    viewer/jug.glb           for the web viewer (and any glTF engine)
    viewer/jug.json          manifest: clips, expressions, controls, layers, numbers
    out/jug/jug.usdz         for iPhone: one timeline with the clips end to end (ranges in the manifest)
"""
import json
import os
import sys
import time

import bpy

from jug import clipkit, clips, common, rigbase, spec
from jug.parts import body, boots, eyes

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def opt(name, default=None):
    return argv[argv.index(name) + 1] if name in argv else default


HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(HERE, "out", "jug")
VIEWER = os.path.join(HERE, "viewer")
os.makedirs(OUT, exist_ok=True)
only = opt("--clips").split(",") if opt("--clips") else None
t0 = time.time()

common.reset_scene()
clipkit.setup_scene()
col = common.new_collection("Jug")
arm, objects = rigbase.build_rig(col, [body, eyes, boots])
clipkit.remember_rest(objects.values())

axis_problems = clips.check_axes(arm)
for problem in axis_problems:
    print("AXIS CHECK FAILED:", problem)
if axis_problems:
    raise RuntimeError("the moves assume bone axes this rig does not have: " + "; ".join(axis_problems))

# ---- numbers
stats = {"objects": {}, "triangles": 0, "bones": len(arm.data.bones),
         "deformBones": sum(1 for b in arm.data.bones if b.use_deform), "shapeKeys": {}}
for name, ob in sorted(objects.items()):
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    stats["objects"][name] = tris
    stats["triangles"] += tris
    if ob.data.shape_keys:
        stats["shapeKeys"][name] = [k.name for k in ob.data.shape_keys.key_blocks[1:]]
print("STATS", json.dumps(stats))
layers = clips.layers()
print("LAYERS", json.dumps(layers))
print("PART_BONES", json.dumps(rigbase.PART_BONES))

# ---- clips
lengths, blink_times = {}, []
if "--no-anim" not in argv:
    lengths.update(clips.author_body_clips(arm, objects, only=only))
    print("BODY CLIPS", round(time.time() - t0, 1), "s")
    if not only:
        eye_lengths, blink_times = clips.author_eye_clips(arm)
        lengths.update(eye_lengths)
        lengths.update(clips.author_control_clips(arm, objects))
    print("ALL CLIPS", round(time.time() - t0, 1), "s", json.dumps(lengths))

# ---- source scene
common.setup_studio()
common.set_camera("front", target=(0.0, 0.0, spec.BODY_C[2] - 0.012))
clipkit.reset_pose(arm, objects.values())
bpy.context.scene.frame_set(0)
blend = os.path.join(OUT, "jug.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend, compress=True)
print("SAVED", blend)

# ---- glTF (studio objects are left out: export the character collection only)
for ob in bpy.context.scene.objects:
    ob.select_set(ob is arm or ob.name in objects)
glb = os.path.join(VIEWER, "jug.glb")
clipkit.export_glb(glb, selected_only=True)
print("EXPORTED", glb, os.path.getsize(glb))

# ---- manifest
eye_c = spec.sphere_point(spec.FACE_YAW, spec.FACE_PITCH)
built = [k for k in clips.MANIFEST_CLIPS if k in lengths]       # with --clips, only some of the moves
manifest = {
    "fps": clipkit.FPS,
    "defaultClip": "Idle" if "Idle" in built else (built[0] if built else None),
    "clips": {k: dict(v, frames=lengths.get(k)) for k, v in clips.MANIFEST_CLIPS.items() if k in lengths},
    "expressions": ["Open"] + [e.capitalize() for e in clips.EXPRESSIONS],     # clips Face_<Name>
    "blinking": [e.capitalize() for e in clips.BLINKING],                      # clips Blink_<Name>
    "controls": clips.manifest_controls(),
    "controlOrder": ["Swing", "TipUp", "Fill", "LookX", "LookY"],
    "gazeClip": "Eyes_LookAround",
    "blinkTimes": blink_times,           # seconds into the gaze clip at which to play a blink
    "layers": layers,
    "eyeCentre": [eye_c[0], eye_c[2], -eye_c[1]],          # glTF axes: Y up, -Z forward
    "bodyCentreY": spec.BODY_C[2] - 0.006,                 # where the viewer's camera looks
    "fillMl": 4000,
    "glbBytes": os.path.getsize(glb),
    "stats": stats,
    "lengths": lengths,
}

# ---- USDZ: one timeline, the body and eye clips end to end
# The glass in the iPhone file: see-through by opacity. Only the outer skin faces the viewer, so the water
# shows through one layer: at 0.22 it keeps about four fifths of its colour.
USD_GLASS = {"Alpha": 0.22, "Roughness": 0.30}
if "--no-usd" not in argv and lengths:
    ad = arm.animation_data
    cursor, ranges = 0, {}
    for track in ad.nla_tracks:
        if track.name.startswith("Ctl_"):
            track.mute = True
            continue
        strip = track.strips[0]
        length = int(lengths[track.name])
        strip.frame_start = cursor
        strip.frame_end = cursor + length
        strip.extrapolation = "NOTHING"
        strip.blend_type = "REPLACE"
        track.mute = False
        ranges[track.name] = [cursor, cursor + length]
        cursor += length + 2
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 0, cursor - 2
    usd = os.path.join(OUT, "jug.usdz")
    # The iPhone material has no refraction, and the exporter drops it: the glass would arrive solid and hide
    # the water. In the iPhone file only, the glass is see-through by opacity instead (numbers to tune on a phone).
    glass = next(n for n in bpy.data.materials[body.GLASS].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    before = {name: glass.inputs[name].default_value for name in USD_GLASS}
    for name, value in USD_GLASS.items():
        glass.inputs[name].default_value = value
    try:
        bpy.ops.wm.usd_export(filepath=usd, selected_objects_only=True, export_animation=True,
                              export_armatures=True, export_shapekeys=True, only_deform_bones=False,
                              export_materials=True, generate_preview_surface=True,
                              export_lights=False, export_cameras=False, root_prim_path="/Jug",
                              convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
                              export_global_up_selection="Y")
        # The app's own copy: the same model with no timeline. The app plays the moves itself, joint by joint
        # (tools/export_app_assets.py writes them), so it needs the shapes, the skeleton and the water only.
        app = os.path.join(os.path.dirname(OUT), "app")
        os.makedirs(app, exist_ok=True)
        usd_app = os.path.join(app, "Jug.usdz")
        bpy.ops.wm.usd_export(filepath=usd_app, selected_objects_only=True, export_animation=False,
                              export_armatures=True, export_shapekeys=True, only_deform_bones=False,
                              export_materials=True, generate_preview_surface=True,
                              export_lights=False, export_cameras=False, root_prim_path="/Jug",
                              convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
                              export_global_up_selection="Y")
        print("EXPORTED", usd_app, os.path.getsize(usd_app))
    finally:
        for name, value in before.items():
            glass.inputs[name].default_value = value
    manifest["usdRanges"] = ranges
    manifest["usdGlass"] = USD_GLASS
    print("EXPORTED", usd, os.path.getsize(usd))

with open(os.path.join(VIEWER, "jug.json"), "w") as fh:
    json.dump(manifest, fh, indent=1)
print("DONE", round(time.time() - t0, 1), "s")
