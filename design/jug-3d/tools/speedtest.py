"""Timing check: frosted glass sphere with an opaque blue core, red boot stand-ins. ./bl -b -P tools/speedtest.py -- <out.png> <res> <samples>"""
import sys
import time

import bpy

from jug import common, spec

argv = sys.argv[sys.argv.index("--") + 1:]
out, res, samples = argv[0], int(argv[1]), int(argv[2])

common.reset_scene()
col = common.new_collection("Test")
common.setup_studio()

bpy.ops.mesh.primitive_uv_sphere_add(radius=spec.BODY_R, location=spec.BODY_C, segments=64, ring_count=32)
glass = bpy.context.active_object
bpy.ops.object.shade_smooth()
sol = glass.modifiers.new("Solidify", "SOLIDIFY")
sol.thickness = spec.GLASS_T
sol.offset = -1
common.assign(glass, common.principled("Glass", spec.GLACIER, roughness=0.32, ior=1.45, transmission_weight=1.0))

bpy.ops.mesh.primitive_uv_sphere_add(radius=spec.BODY_R - spec.GLASS_T * 0.6, location=spec.BODY_C, segments=64, ring_count=32)
water = bpy.context.active_object
bpy.ops.object.shade_smooth()
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.bisect(plane_co=(0, 0, spec.BODY_C[2] + 0.012), plane_no=(0, 0, 1), clear_outer=True, use_fill=True)
bpy.ops.object.mode_set(mode="OBJECT")
common.assign(water, common.principled("Water", spec.COBALT, roughness=0.15))

for sx in (-1, 1):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.016, location=(sx * spec.HIP_X, -0.006, 0.016))
    b = bpy.context.active_object
    bpy.ops.object.shade_smooth()
    common.assign(b, common.principled("Rubber", spec.VERMILION, roughness=0.55))

t = time.time()
common.render(out, res=res, samples=samples, view="brand")
print(f"RENDER_SECONDS {time.time() - t:.1f} res={res} samples={samples}")
