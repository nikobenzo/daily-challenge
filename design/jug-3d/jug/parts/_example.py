"""A minimal part that follows the contract in jug/rigbase.py: one rigid ball on its own bone.
Copy the shape of this file; it is only here as a working example and a smoke test."""
import bpy
from mathutils import Vector

from .. import common, rigbase, spec

BONE = "example"
POS = Vector((0.0, -spec.BODY_R - 0.012, spec.BODY_C[2]))


def build(col):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.010, location=(0, 0, 0), segments=24, ring_count=12)
    ob = bpy.context.active_object
    ob.name = "Example_Ball"
    for c in list(ob.users_collection):
        c.objects.unlink(ob)
    col.objects.link(ob)
    # Geometry goes into the mesh data in character space; the object transform stays identity.
    for v in ob.data.vertices:
        v.co += POS
    for p in ob.data.polygons:
        p.use_smooth = True
    common.assign(ob, common.principled("Example_Red", spec.VERMILION, roughness=0.5))
    rigbase.weight_all(ob, BONE)
    return {"objects": {ob.name: ob}}


def add_bones(arm):
    eb = arm.data.edit_bones
    b = eb.new(BONE)
    b.head = POS
    b.tail = POS + Vector((0, 0, 0.02))
    b.roll = 0.0
    b.parent = eb["cog"]


def setup_pose(arm):
    arm.pose.bones[BONE].rotation_mode = "XYZ"


def set_offset(arm, dx=0.0, dz=0.0):
    """Control helper: slide the ball sideways (dx, world X) and up (dz, world Z), in metres.
    The bone points up with roll 0, so bone-local X is world X and bone-local Y is world Z."""
    arm.pose.bones[BONE].location = (dx, dz, 0.0)
