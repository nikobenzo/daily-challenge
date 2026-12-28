"""Render the body part in any number of states in one Blender run.

  ./bl -b -P tools/body_shots.py -- --out out/body/wip --clay --res 384 --shots "front;top;lip=-70/25,dist=0.3"

  --shots   semicolon-separated shots. Each is  [name=]view[,key=value ...]
            view: a name from common.VIEWS or azimuth/elevation in degrees (e.g. -60/20)
            keys: fill slosh ripple             water (default fill 0.79)
                  tip yaw twist                 set_shell, degrees
                  lip_up lip_side               set_lip, degrees
                  stretch swing fall size       set_drop (swing in degrees, fall in metres, size 0 hides the drop)
                  wtilt                         set_water tilt toward the spout, degrees
                  settle=1                      settle_water after posing
                  dist tx ty tz                 camera distance and target
                  hide=Jug_Water+Jug_Drop       objects left out of the render
                  clay=1 wire=1 res samples     per-shot overrides
                  glass.roughness=0.2 water.color=#123CF0 ...   material trials for this shot only:
                                                <glass|handle|water|drop>.<principled input>, "color" = base colour
  --out     prefix; files are <prefix>_<name>.png
  --clay    grey clay render for every shot (fast; for judging shape)
  --parts   part modules to build (default body); e.g. body,eyes,boots. The water, shell, lip and drop
            keys and the material trials need the body among them; without it they are left alone.
"""
import argparse
import importlib
import math
import sys

import bpy

from jug import common, rigbase, spec
from jug.parts import body

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ap = argparse.ArgumentParser()
ap.add_argument("--shots", default="front")
ap.add_argument("--out", default="out/body/shot")
ap.add_argument("--res", type=int, default=448)
ap.add_argument("--samples", type=int, default=24)
ap.add_argument("--clay", action="store_true")
ap.add_argument("--parts", default="body")
args = ap.parse_args(argv)

common.reset_scene()
col = common.new_collection("Jug")
common.setup_studio()
parts = [importlib.import_module(f"jug.parts.{n}") for n in args.parts.split(",") if n]
arm, objects = rigbase.build_rig(col, parts)
for name, ob in sorted(objects.items()):
    ob.data.calc_loop_triangles()
    print("TRIS", name, len(ob.data.loop_triangles), "verts", len(ob.data.vertices))

wire_mat = common.principled("Wire_Line", "#16223D", roughness=1.0, emission_color=(0.01, 0.02, 0.06, 1.0), emission_strength=1.0)
base_mat = common.principled("Wire_Base", "#C9CED8", roughness=0.7)


mat_defaults = {}


def mat_inputs(short):
    """Inputs of the Principled BSDF of Jug_<Short>'s material (short: glass, handle, water, drop)."""
    return objects["Jug_" + short.capitalize()].data.materials[0].node_tree.nodes["Principled BSDF"].inputs


def add_wire():
    """Dark wireframe copies of the posed meshes over matte grey originals. Returns an undo function."""
    dg = bpy.context.evaluated_depsgraph_get()
    made, old = [], {}
    for name, ob in objects.items():
        if ob.hide_render:
            continue
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
        w = bpy.data.objects.new(name + "_wire", me)
        col.objects.link(w)
        mod = w.modifiers.new("Wire", "WIREFRAME")
        mod.thickness = 0.00022
        mod.use_replace = True
        common.assign(w, wire_mat)
        made.append(w)
        old[name] = ob.data.materials[0]
        ob.data.materials[0] = base_mat

    def undo():
        for w in made:
            bpy.data.objects.remove(w, do_unlink=True)
        for name, mat in old.items():
            objects[name].data.materials[0] = mat
    return undo


for i, shot in enumerate(s.strip() for s in args.shots.split(";") if s.strip()):
    fields = shot.split(",")
    head = fields[0]
    name, view = head.split("=", 1) if "=" in head else (head.replace("/", "_"), head)
    kv = dict(f.split("=", 1) for f in fields[1:])
    if "/" in view:
        view = tuple(float(v) for v in view.split("/"))
    deg = lambda key, default=0.0: math.radians(float(kv.get(key, default)))  # noqa: E731

    for (short, socket), value in mat_defaults.items():
        mat_inputs(short)[socket].default_value = value
    for key in [k for k in kv if "." in k]:                       # material trials, e.g. glass.roughness=0.2
        short, prop = key.split(".", 1)
        inputs = mat_inputs(short)
        socket = {k.lower().replace(" ", "_"): k for k in inputs.keys()}["base_color" if prop == "color" else prop]
        value = kv.pop(key)
        value = spec.hex_to_linear(value) if value.startswith("#") else float(value)
        mat_defaults.setdefault((short, socket), tuple(inputs[socket].default_value) if isinstance(value, tuple)
                                else inputs[socket].default_value)
        inputs[socket].default_value = value
    for ob in objects.values():
        ob.hide_render = ob.name in kv.get("hide", "").split("+")
    for pb in arm.pose.bones:
        pb.location, pb.scale = (0, 0, 0), (1, 1, 1)
        pb.rotation_euler = (0, 0, 0)
    if body in parts:                         # --parts eyes or boots alone: there is no body to pose
        body.set_fill(float(kv.get("fill", body.DEFAULT_FILL)), float(kv.get("slosh", 0.0)), float(kv.get("ripple", 0.0)))
        body.set_shell(arm, tip_up=deg("tip"), toward_viewer=deg("yaw"), twist=deg("twist"))
        body.set_lip(arm, up=deg("lip_up"), side=deg("lip_side"))
        body.set_drop(arm, stretch=float(kv.get("stretch", 1.0)), swing=deg("swing"), fall=float(kv.get("fall", 0.0)),
                      size=float(kv.get("size", 1.0)))
        body.set_water(arm, tilt_spout=deg("wtilt"))
        if kv.get("settle", "0") == "1":
            print("SETTLE", name, "lean %.1f deg" % math.degrees(body.settle_water(arm)))
    bpy.context.view_layer.update()

    wire = kv.get("wire", "0") == "1"
    undo = add_wire() if wire else None
    path = common.render(f"{args.out}_{name}.png", res=int(kv.get("res", args.res)), samples=int(kv.get("samples", args.samples)),
                         view=view, distance=float(kv.get("dist", 0.62)),
                         target=(float(kv.get("tx", 0.0)), float(kv.get("ty", 0.0)), float(kv.get("tz", 0.092))),
                         clay=(kv.get("clay", "1" if args.clay else "0") == "1") and not wire)
    if undo:
        undo()
    print("WROTE", path)
