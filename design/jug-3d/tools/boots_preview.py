"""Build the boots and legs, pose them, check the rig and render several shots in one Blender run.

  ./bl -b -P tools/boots_preview.py -- [options]

  --shots a,b,...   each shot is pose:view[:distance[:tx/ty/tz]], e.g. stand:front  stride:side_r:0.34
                    poses: stand stride star tiptoe heelup stretch squash pitch30 pitch60 toes kick wide
                    views: common.VIEWS names, or azimuth/elevation in degrees ("-60/20").
                    Put c@ in front of a shot (c@pitch60:side_r) to render just that one in clay.
                    Views from below hide the ground and switch on a soft light under the floor.
  --clay            grey clay render (fast): judge shape first
  --res N --samples N --distance D --target x,y,z
  --no-standin      leave out the frosted sphere that stands in for the belly
  --no-ground       no ground at all
  --check           print measurements, triangle counts and rig tests (mirror symmetry, soles on
                    the ground, helper conventions on both sides, pivots, keyframes, hose thickness)
  --out PREFIX      default out/boots/<clay|mat>_
  --save FILE.blend

Poses are plain functions that call the helpers in jug/parts/boots.py and return how far the body
(the "cog" bone) moves; copy them as examples of how to drive the feet.
"""
import argparse
import math
import sys

import bpy
from mathutils import Vector

from jug import common, rigbase, spec
from jug.parts import boots

D = math.radians


# ----------------------------------------------------------------------------- poses ----
def stand(arm):
    boots.reset_feet(arm)
    return (0, 0, 0)


def stride(arm):
    """Right foot forward on its heel with the toe up, left foot behind pushing off the toe."""
    p = D(30)
    ox, oy, oz = boots.pivot_offset("R", pitch=p, pivot="heel")
    boots.set_foot(arm, "R", dx=ox, dy=oy - 0.048, dz=oz, pitch=p)
    p, t = D(-38), D(25)
    ox, oy, oz = boots.pivot_offset("L", pitch=p, pivot="toe", toe=t)
    boots.set_foot(arm, "L", dx=ox, dy=oy + 0.052, dz=oz, pitch=p, toe=t)
    return (0, -0.004, 0.002)


def star(arm):
    """Star jump: both legs kicked out sideways, toes up, soles facing outward (ref/done.jpg)."""
    for side, sx in (("L", 1), ("R", -1)):
        boots.set_foot(arm, side, dx=sx * 0.046, dy=-0.003, dz=0.056, pitch=D(68), turn_out=D(62))
    return (0, 0, 0.050)


def tiptoe(arm):
    """Up on the front edge of the toe pads, heels high."""
    p, t = D(-42), D(25)
    for side in ("L", "R"):
        ox, oy, oz = boots.pivot_offset(side, pitch=p, pivot="toe", toe=t)
        boots.set_foot(arm, side, dx=ox, dy=oy + 0.026, dz=oz, pitch=p, toe=t)
    return (0, 0, 0.015)


def heelup(arm):
    """Heels lifted 25 degrees with the toe pads flat on the ground (right), and half that (left)."""
    for side, a in (("R", D(25)), ("L", D(12))):
        ox, oy, oz = boots.pivot_offset(side, pitch=-a, pivot="ball")
        boots.set_foot(arm, side, dx=ox, dy=oy, dz=oz, pitch=-a, toe=a)
    return (0, -0.004, 0.004)


def stretch(arm):
    """Legs stretched to 2.5 times their rest length (the body rises, the boots stay)."""
    boots.reset_feet(arm)
    return (0, 0, 1.5 * (spec.HIP_Z - spec.ANKLE_Z))


def squash(arm):
    """Legs squashed to 0.6 of their rest length."""
    boots.reset_feet(arm)
    return (0, 0, -0.4 * (spec.HIP_Z - spec.ANKLE_Z))


def pitch60(arm):
    """Stress test: right toe up 60 degrees, left toe down 60 degrees, ankles where they were."""
    boots.set_foot(arm, "R", pitch=D(60))
    boots.set_foot(arm, "L", pitch=D(-60))
    return (0, 0, 0.004)


def pitch30(arm):
    boots.set_foot(arm, "R", pitch=D(30))
    boots.set_foot(arm, "L", pitch=D(-30))
    return (0, 0, 0)


def toes(arm):
    """Toe bend only: right toe up 25 degrees, left toe up 12."""
    boots.set_foot(arm, "R", toe=D(25))
    boots.set_foot(arm, "L", toe=D(12))
    return (0, 0, 0)


def kick(arm):
    """Right leg kicked forward and up with the sole to the camera, left planted."""
    boots.set_foot(arm, "R", dy=-0.046, dz=0.030, pitch=D(62), turn_out=D(-6))
    boots.set_foot(arm, "L", turn_out=D(8))
    return (0, 0.004, 0.004)


def wide(arm):
    """Feet planted wide and far forward/back with flat soles: the hose has to bend into each cuff."""
    boots.set_foot(arm, "L", dx=0.022, dy=-0.020)
    boots.set_foot(arm, "R", dx=-0.022, dy=0.016, turn_out=D(25))
    return (0, 0, 0.002)


POSES = {f.__name__: f for f in (stand, stride, star, tiptoe, heelup, stretch, squash, pitch60, pitch30, toes, kick,
                                 wide)}


def apply_pose(arm, name, standins):
    for pb in arm.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
    dx, dy, dz = POSES[name](arm)
    arm.pose.bones["cog"].location = (dx, dz, -dy)      # cog points up: its Y is the character's Z
    for ob in standins:
        ob.location = Vector(spec.BODY_C) + Vector((dx, dy, dz))
    bpy.context.view_layer.update()


# ---------------------------------------------------------------------------- checks ----
def world_verts(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me = ev.to_mesh()
    out = [ev.matrix_world @ v.co for v in me.vertices]
    ev.to_mesh_clear()
    return out


def bone_head(arm, name):
    return arm.matrix_world @ arm.pose.bones[name].head


def cuff_dig(arm, objects, side):
    """How deep the hose digs into the rubber of its own cuff, in mm (0 = clear of it)."""
    pb = arm.pose.bones[f"foot.{side}"]
    to_rest = (arm.matrix_world @ pb.matrix @ arm.data.bones[pb.name].matrix_local.inverted()).inverted()
    r_out = boots.R_CUFF - 0.04
    rc = 0.5 * (r_out + boots.R_OPEN)
    a = r_out - rc
    b = min(a, 2.0)
    zc = boots.TOP - b
    sx = spec.HIP_X if side == "L" else -spec.HIP_X
    worst = 0.0
    for v in world_verts(objects[f"Leg_{side}"]):
        p = to_rest @ v
        r, z = math.hypot(p.x - sx, p.y) * 1000, p.z * 1000
        if z < boots.Z_LINING or z > boots.TOP:
            continue
        if z <= zc:
            d = min(r - boots.R_OPEN, boots.R_CUFF - r)
        else:
            d = (1.0 - math.hypot((r - rc) / a, (z - zc) / b)) * min(a, b)
        worst = max(worst, d)
    return worst


def check(arm, objects, standins):
    print("\n==== CHECK ====")
    total = 0
    for name in sorted(objects):
        me = objects[name].data
        tris = sum(len(p.vertices) - 2 for p in me.polygons)
        total += tris
        print(f"  {name:8s} verts {len(me.vertices):5d}  faces {len(me.polygons):5d}  triangles {tris:5d}")
    print(f"  TOTAL triangles {total}  (budget 24000)")

    apply_pose(arm, "stand", standins)
    for part in ("Boot", "Leg"):
        left, right = world_verts(objects[f"{part}_L"]), world_verts(objects[f"{part}_R"])
        err = max((Vector((-a.x, a.y, a.z)) - b).length for a, b in zip(left, right))
        print(f"  mirror {part}: largest L/R difference {err * 1000:.6f} mm")
    for side in "LR":
        zs = [v.co.z for v in objects[f"Boot_{side}"].data.vertices]
        print(f"  Boot_{side} rest mesh: lowest z {min(zs) * 1000:.9f} mm, vertices with z == 0 exactly: "
              f"{sum(1 for z in zs if z == 0.0)}, below: {sum(1 for z in zs if z < 0.0)}")
    bl = world_verts(objects["Boot_L"])
    print("  Boot_L bounds mm: x %.2f..%.2f  y %.2f..%.2f  z %.2f..%.2f" % (
        min(v.x for v in bl) * 1e3, max(v.x for v in bl) * 1e3, min(v.y for v in bl) * 1e3,
        max(v.y for v in bl) * 1e3, min(v.z for v in bl) * 1e3, max(v.z for v in bl) * 1e3))
    ll = world_verts(objects["Leg_L"])
    inside = [v for v in ll if (v - Vector(spec.BODY_C)).length < spec.BODY_R]
    far = max(((v - Vector((spec.HIP_X, 0, spec.HIP_Z))).length for v in inside), default=0)
    print(f"  Leg_L: {len(inside)} of {len(ll)} vertices inside the belly sphere, at most {far * 1000:.2f} mm from the hip pivot")

    print("  bones:")
    for b in arm.data.bones:
        if b.name in rigbase.CORE_BONES:
            continue
        m = b.matrix_local.to_3x3()
        ax = lambda c: "(%+.2f %+.2f %+.2f)" % tuple(m.col[c])
        print(f"    {b.name:10s} parent {b.parent.name:7s} deform {int(b.use_deform)} head mm (%6.1f %6.1f %6.1f)  X{ax(0)} Y{ax(1)} Z{ax(2)}"
              % tuple(v * 1000 for v in b.head_local))

    # the feet stay where they are put, and the helper means the same thing on both sides
    rest = {s: bone_head(arm, f"foot.{s}").copy() for s in "LR"}
    for side in "LR":
        boots.set_foot(arm, side, dx=0.01, dy=-0.02, dz=0.03, pitch=0.4, turn_out=0.3, roll=0.2)
    arm.pose.bones["cog"].location = (0.01, 0.02, 0.0)
    bpy.context.view_layer.update()
    for side in "LR":
        d = (bone_head(arm, f"foot.{side}") - rest[side]) * 1000
        print(f"  set_foot {side}: ankle moved by ({d.x:.3f}, {d.y:.3f}, {d.z:.3f}) mm, asked for (10, -20, 30)")

    def toe_tip(side):
        pb = arm.pose.bones[f"foot.{side}"]
        m = arm.matrix_world @ pb.matrix
        return m @ Vector((0, 0.03, 0)), m.to_3x3() @ Vector((0, 0, -1))

    for label, kw, test in (("pitch", dict(pitch=0.5), lambda t, n, s: t.z > spec.ANKLE_Z + 0.005),
                            ("turn_out", dict(turn_out=0.5), lambda t, n, s: abs(t.x) > spec.HIP_X + 0.012),
                            ("roll", dict(roll=0.5), lambda t, n, s: n.x * s > 0.3)):
        res = []
        for side in "LR":
            apply_pose(arm, "stand", standins)
            boots.set_foot(arm, side, **kw)
            bpy.context.view_layer.update()
            t, n = toe_tip(side)
            res.append("%s %s" % (side, "ok" if test(t, n, 1 if side == "L" else -1) else "WRONG"))
        print(f"  {label} > 0 does the same on both sides: {', '.join(res)}")

    # pivot_offset keeps the chosen point of the sole where it was
    for pivot in ("toe", "ball", "heel"):
        res = []
        for side in "LR":
            apply_pose(arm, "stand", standins)
            p0 = Vector(boots.to_world(boots.PIVOTS[pivot], side))
            kw = dict(pitch=-0.6, turn_out=0.3, roll=0.2)
            ox, oy, oz = boots.pivot_offset(side, pivot=pivot, **kw)
            boots.set_foot(arm, side, dx=ox, dy=oy, dz=oz, **kw)
            bpy.context.view_layer.update()
            pb = arm.pose.bones[f"foot.{side}"]
            rest_m = arm.data.bones[pb.name].matrix_local
            p1 = arm.matrix_world @ (pb.matrix @ (rest_m.inverted() @ p0))
            res.append("%s %.4f mm" % (side, (p1 - p0).length * 1000))
        print(f"  pivot_offset {pivot}: point drifts {', '.join(res)}")
    res = []
    for side in "LR":                                    # the toe pivot rides on the bent toe
        apply_pose(arm, "stand", standins)
        p0 = Vector(boots.to_world(boots.PIVOTS["toe"], side))
        kw = dict(pitch=-0.7, turn_out=0.2, roll=-0.1)
        ox, oy, oz = boots.pivot_offset(side, pivot="toe", toe=0.4, **kw)
        boots.set_foot(arm, side, dx=ox, dy=oy, dz=oz, toe=0.4, **kw)
        bpy.context.view_layer.update()
        pb = arm.pose.bones[f"toe.{side}"]
        p1 = arm.matrix_world @ (pb.matrix @ (arm.data.bones[pb.name].matrix_local.inverted() @ p0))
        res.append("%s %.4f mm" % (side, (p1 - p0).length * 1000))
    print(f"  pivot_offset toe with a bent toe: point drifts {', '.join(res)}")
    # lowest point of each boot in the ground-contact poses (0 = just touching, negative = through the floor)
    for name in ("stride", "tiptoe", "heelup"):
        apply_pose(arm, name, standins)
        print(f"  lowest point in {name}: " + ", ".join(
            "%s %.3f mm" % (s, min(v.z for v in world_verts(objects[f'Boot_{s}'])) * 1000) for s in "LR"))

    # frame= inserts keyframes: rest at frame 1, lifted at frame 11, so halfway at frame 6
    apply_pose(arm, "stand", standins)
    scene = bpy.context.scene
    boots.reset_feet(arm, frame=1)
    boots.set_foot(arm, "L", dz=0.02, pitch=0.6, toe=0.3, frame=11)
    boots.set_foot(arm, "R", dz=0.02, pitch=0.6, toe=0.3, frame=11)
    scene.frame_set(6)
    lift = [(bone_head(arm, f"foot.{s}").z - spec.ANKLE_Z) * 1000 for s in "LR"]
    toe = [arm.pose.bones[f"toe.{s}"].rotation_euler.x for s in "LR"]
    print("  keyframes: at frame 6 of 1..11 the ankles are up %.2f / %.2f mm of 20, toes bent %.3f / %.3f of 0.3"
          % (lift[0], lift[1], toe[0], toe[1]))
    arm.animation_data_clear()
    scene.frame_set(1)

    # hose thickness: cross-section across each ring of the visible hose, relative to the rest diameter
    ring = boots.NL
    for name in ("stand", "stretch", "squash", "pitch30", "pitch60", "tiptoe", "stride", "star", "kick", "wide"):
        apply_pose(arm, name, standins)
        out = []
        for side in "LR":
            vs = world_verts(objects[f"Leg_{side}"])
            rest_z = [p[2] for p in boots.design_meshes()["leg"].verts]
            worst = 9.0
            for r0 in range(0, len(vs) - 1, ring):
                if not (boots.TOP <= rest_z[r0] <= boots.HIP):
                    continue
                pts = vs[r0:r0 + ring]
                c = sum(pts, Vector()) / ring
                # thinnest diameter through the ring centre
                dia = min((pts[i] - pts[i + ring // 2]).length for i in range(ring // 2))
                worst = min(worst, dia / (2 * spec.LEG_R))
            hip, ankle = bone_head(arm, f"hip.{side}"), bone_head(arm, f"foot.{side}")
            out.append("%s len x%.2f thinnest %.2f in cuff rubber %.2f mm" % (
                side, (hip - ankle).length / (spec.HIP_Z - spec.ANKLE_Z), worst, cuff_dig(arm, objects, side)))
        print(f"  hose in {name:8s}: {'   '.join(out)}")
    # How far can a foot pitch, turn or roll before the hose meets the cuff, with the ankle left under the hip?
    for label, key in (("pitch", "pitch"), ("roll", "roll"), ("turn_out", "turn_out")):
        out = []
        for deg in (-60, -45, -35, -25, -15, 15, 25, 35, 45, 60):
            apply_pose(arm, "stand", standins)
            boots.set_foot(arm, "R", **{key: D(deg)})
            bpy.context.view_layer.update()
            out.append("%+d: %.2f" % (deg, cuff_dig(arm, objects, "R")))
        print(f"  ankle under hip, {label} only -> hose in cuff rubber (mm): {'  '.join(out)}")
    for stretch_by in (0.006, 0.012, 0.022):
        out = []
        for deg in (-60, -45, -35, 35, 45, 60):
            apply_pose(arm, "stand", standins)
            arm.pose.bones["cog"].location = (0, stretch_by, 0)
            boots.set_foot(arm, "R", pitch=D(deg))
            bpy.context.view_layer.update()
            out.append("%+d: %.2f" % (deg, cuff_dig(arm, objects, "R")))
        print(f"  body {stretch_by * 1000:.0f} mm higher, pitch only -> hose in cuff rubber (mm): {'  '.join(out)}")
    apply_pose(arm, "stand", standins)
    print("==== END CHECK ====\n")


# ------------------------------------------------------------------------------ main ----
def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--shots", default="stand:front,stand:quarter_r")
    ap.add_argument("--clay", action="store_true")
    ap.add_argument("--res", type=int, default=None)
    ap.add_argument("--samples", type=int, default=24)
    ap.add_argument("--distance", type=float, default=0.34)
    ap.add_argument("--target", default="0,0,0.034")
    ap.add_argument("--no-standin", action="store_true")
    ap.add_argument("--no-ground", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--out", default=None)
    ap.add_argument("--save", default=None)
    args = ap.parse_args(argv)

    common.reset_scene()
    col = common.new_collection("Jug")
    common.setup_studio(ground=not args.no_ground)
    standins = [] if args.no_standin else list(common.standin_body(col))
    arm, objects = rigbase.build_rig(col, [boots])
    print("OBJECTS", sorted(objects))
    print("BONES", [b.name for b in arm.data.bones])
    if args.check:
        check(arm, objects, standins)

    res = args.res or (384 if args.clay else 448)
    prefix = args.out or f"out/boots/{'clay' if args.clay else 'mat'}_"
    base_target = tuple(float(v) for v in args.target.split(","))
    for shot in [s.strip() for s in args.shots.split(",") if s.strip()]:
        clay = args.clay or shot.startswith("c@")        # c@pose:view renders that one shot in clay
        parts = shot.replace("c@", "", 1).split(":") if shot.startswith("c@") else shot.split(":")
        pose, view = parts[0], parts[1]
        distance = float(parts[2]) if len(parts) > 2 and parts[2] else args.distance
        target = tuple(float(v) for v in parts[3].split("/")) if len(parts) > 3 else base_target
        apply_pose(arm, pose, standins)
        v = view if view in common.VIEWS else tuple(float(x) for x in view.split("/"))
        tag = view if view in common.VIEWS else view.replace("/", "_")
        # From below the ground would hide the soles: take it away and let a soft light stand in
        # for the bounce off a pale floor.
        below = (common.VIEWS[v] if isinstance(v, str) else v)[1] < 0
        ground = bpy.data.objects.get("Studio_Ground")
        if ground is not None:
            ground.hide_render = below
        bounce = bpy.data.objects.get("Under_Bounce")
        if bounce is None:
            data = bpy.data.lights.new("Under_Bounce", "AREA")
            data.shape, data.size, data.energy = "DISK", 0.6, 2.2
            bounce = bpy.data.objects.new("Under_Bounce", data)
            bounce.location = (-0.22, -0.42, -0.30)
            bpy.context.scene.collection.objects.link(bounce)
            common.aim(bounce, Vector((0, 0, 0.01)))
        bounce.hide_render = not below
        name = f"{prefix}{pose}_{tag}.png" if args.out or clay == args.clay else f"out/boots/clay_{pose}_{tag}.png"
        path = common.render(name, res=(args.res or 384) if clay else res, samples=args.samples, view=v,
                             target=target, distance=distance, clay=clay)
        print("WROTE", path)
    if args.save:
        apply_pose(arm, "stand", standins)
        bpy.ops.wm.save_as_mainfile(filepath=args.save)
        print("SAVED", args.save)


main()
