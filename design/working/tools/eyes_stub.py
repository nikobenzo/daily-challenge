"""Throwaway stand-in for jug/parts/eyes.py, only to dry-run the build pipeline before the real
eyes exist. Same helper signatures as the eyes brief; two plain balls."""
import math

import bpy
from mathutils import Matrix, Vector

from jug import common, rigbase, spec

LID_BONES = ["lid.L", "lid.R"]
CENTRE = Vector(spec.BODY_C)


def _eye_pos(sign):
    return Vector(spec.sphere_point(spec.FACE_YAW + sign * 0.17, spec.FACE_PITCH, spec.BODY_R + 0.002))


def build(col):
    objects = {}
    for side, sign in (("L", 1), ("R", -1)):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.009, location=(0, 0, 0), segments=16, ring_count=8)
        ob = bpy.context.active_object
        ob.name = f"Eye_Stub_{side}"
        for c in list(ob.users_collection):
            c.objects.unlink(ob)
        col.objects.link(ob)
        pos = _eye_pos(sign)
        for v in ob.data.vertices:
            v.co += pos
        common.assign(ob, common.principled("Eye_White", spec.PEARL, roughness=0.2))
        g = ob.vertex_groups.new(name=f"eye.{side}")
        lid = ob.vertex_groups.new(name=f"lid.{side}")
        for v in ob.data.vertices:
            w = 0.3 if v.co.z > pos.z + 0.004 else 0.0
            if w:
                lid.add([v.index], w, "REPLACE")
            g.add([v.index], 1.0 - w, "REPLACE")
        objects[ob.name] = ob
    return {"objects": objects}


def add_bones(arm):
    eb = arm.data.edit_bones
    face = eb.new("face")
    face.head, face.tail, face.parent, face.use_deform = CENTRE, CENTRE + Vector((0, 0, 0.02)), eb["cog"], False
    face.roll = 0.0
    for side, sign in (("L", 1), ("R", -1)):
        for name in ("eye", "lid"):
            b = eb.new(f"{name}.{side}")
            b.head = _eye_pos(sign)
            b.tail = b.head + Vector((0, 0, 0.01))
            b.roll = 0.0
            b.parent = face


def _key(arm, names, frame):
    if frame is None:
        return
    for n in names:
        pb = arm.pose.bones[n]
        for ch in ("location", "rotation_euler", "scale"):
            pb.keyframe_insert(ch, frame=frame)


def set_face(arm, yaw=spec.FACE_YAW, pitch=spec.FACE_PITCH, tilt=0.0, frame=None):
    pb = arm.pose.bones["face"]
    rest = arm.data.bones["face"].matrix_local.to_3x3()
    world = Matrix.Rotation(yaw - spec.FACE_YAW, 3, "Z") @ Matrix.Rotation(-(pitch - spec.FACE_PITCH), 3, "X") @ Matrix.Rotation(tilt, 3, "Y")
    pb.rotation_euler = (rest.inverted() @ world @ rest).to_euler("XYZ")
    _key(arm, ["face"], frame)


def set_look(arm, x, y, cross=0.0, frame=None):
    for side in "LR":
        arm.pose.bones[f"eye.{side}"].location = (0.002 * x, 0.002 * y, 0.0)
    _key(arm, ["eye.L", "eye.R"], frame)


def set_pupil(arm, size=1.0, frame=None):
    pass


def set_lids(arm, upper=0.0, lower=0.0, side="both", tilt=0.0, frame=None):
    for s in "LR":
        arm.pose.bones[f"lid.{s}"].location = (0.0, -0.008 * upper, 0.0)
    _key(arm, LID_BONES, frame)


def set_expression(arm, name, frame=None):
    set_lids(arm, upper={"open": 0, "happy": 0.3, "asleep": 1, "sleepy": 0.5, "wide": -0.2, "sad": 0.4, "focus": 0.25}[name], frame=frame)


def key_blink(arm, frame):
    for f, v in ((0, 0), (3, 1), (4, 1), (9, 0)):
        set_lids(arm, upper=v, frame=frame + f)
    return frame + 9


def key_look_around(arm, frame, seconds=5.0, seed=1):
    n = int(seconds * 30)
    for i in range(0, n + 1, 15):
        set_look(arm, math.sin(i * 0.2 + seed), math.cos(i * 0.13), frame=frame + i)
    set_look(arm, math.sin(seed), 1.0, frame=frame + n)
    for f, v in ((40, 0), (43, 1), (44, 1), (49, 0), (n, 0)):
        set_lids(arm, upper=v, frame=frame + f)
    return frame + n


def key_expression(arm, frame, name, frames=6):
    set_expression(arm, "open", frame=frame)
    set_expression(arm, name, frame=frame + frames)
    return frame + frames
