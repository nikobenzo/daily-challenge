"""Build one or more parts into a rig and render previews. Also a template for your own test scripts.

  ./bl -b -P tools/preview_part.py -- <parts> [options]

  <parts>            comma-separated part modules from jug/parts, e.g.  eyes   or   body,eyes,boots
  --standin          add a plain frosted sphere in place of the real body (for eyes or boots alone)
  --views a,b        views from common.VIEWS (default: front,quarter_r)
  --res N            image height in pixels (default 448; keep previews <= 512)
  --samples N        Cycles samples (default 24; keep previews <= 32)
  --distance D       camera distance in metres (default 0.62; 0.30 is a close-up)
  --target x,y,z     point the camera looks at (default 0,0,0.092)
  --out PREFIX       output prefix (default out/<parts>/preview)
  --save FILE.blend  also save the scene

Prints RIG CHECK lines for any contract violation (see jug/rigbase.py) and renders all the same:
this is the script for looking at a part that is not finished.
"""
import argparse
import importlib
import sys

import bpy

from jug import common, rigbase

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ap = argparse.ArgumentParser()
ap.add_argument("parts")
ap.add_argument("--standin", action="store_true")
ap.add_argument("--views", default="front,quarter_r")
ap.add_argument("--res", type=int, default=448)
ap.add_argument("--samples", type=int, default=24)
ap.add_argument("--distance", type=float, default=0.62)
ap.add_argument("--target", default="0,0,0.092")
ap.add_argument("--out", default=None)
ap.add_argument("--save", default=None)
args = ap.parse_args(argv)

names = [n for n in args.parts.split(",") if n]
parts = [importlib.import_module(f"jug.parts.{n}") for n in names]

common.reset_scene()
col = common.new_collection("Jug")
common.setup_studio()
if args.standin:
    common.standin_body(col)
arm, objects = rigbase.build_rig(col, parts, strict=False)
print("OBJECTS", sorted(objects))
print("BONES", [b.name for b in arm.data.bones])

prefix = args.out or f"out/{'_'.join(names)}/preview"
target = tuple(float(v) for v in args.target.split(","))
for path in common.render_views(prefix, views=args.views.split(","), res=args.res, samples=args.samples,
                                distance=args.distance, target=target):
    print("WROTE", path)
if args.save:
    bpy.ops.wm.save_as_mainfile(filepath=args.save)
    print("SAVED", args.save)
