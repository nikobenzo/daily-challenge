"""Numeric checks of the body part inside Blender: contract, bones, control helpers, water against glass.

  ./bl -b -P tools/body_check.py

Renders nothing. Prints PASS / FAIL lines and the measurements behind them.
"""
import math

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from jug import common, rigbase, spec
from jug.parts import body

MM = 1e3
fails = []


def report(ok, text):
    print(("PASS  " if ok else "FAIL  ") + text)
    if not ok:
        fails.append(text)


def posed(ob):
    """World positions of the vertices of `ob` with shape keys and armature applied."""
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me = ev.to_mesh()
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    ev.to_mesh_clear()
    return co.reshape(-1, 3).astype(float)


def reset():
    for pb in arm.pose.bones:
        pb.location, pb.scale, pb.rotation_euler = (0, 0, 0), (1, 1, 1), (0, 0, 0)
    body.set_fill(body.DEFAULT_FILL)


def shell_matrix():
    """The rigid transform the body bone applies to the shell, as a 4x4 numpy array."""
    bpy.context.view_layer.update()
    m = arm.pose.bones["body"].matrix @ arm.data.bones["body"].matrix_local.inverted()
    return np.array(m)


def v3(a):
    return "(%7.2f %7.2f %7.2f)" % tuple(np.asarray(a) * MM)


common.reset_scene()
col = common.new_collection("Jug")
arm, objects = rigbase.build_rig(col, [body])
glass, handle, water, drop = (objects[n] for n in (body.GLASS, body.HANDLE, body.WATER, body.DROP))
C = body.C

# ------------------------------------------------------------------ contract ----
problems = rigbase.check(arm, objects)
report(not problems, "rig contract: %d problems %s" % (len(problems), problems))
total = 0
for name, ob in sorted(objects.items()):
    ob.data.calc_loop_triangles()
    n = len(ob.data.loop_triangles)
    total += n
    print("      %-11s %5d triangles %5d vertices, %d quads of %d faces" % (
        name, n, len(ob.data.vertices), sum(len(p.vertices) == 4 for p in ob.data.polygons), len(ob.data.polygons)))
report(total <= 25000, "triangle budget: %d of 25000" % total)

print("      bones (armature space, mm):")
for name in ("body", "lip", "drop", "water"):
    b = arm.data.bones[name]
    print("      %-5s parent %-4s deform %d head %s tail %s  X (%5.2f %5.2f %5.2f) Y (%5.2f %5.2f %5.2f) Z (%5.2f %5.2f %5.2f)  mode %s" % (
        name, b.parent.name if b.parent else "-", b.use_deform, v3(b.head_local), v3(b.tail_local),
        *b.x_axis, *b.y_axis, *b.z_axis, arm.pose.bones[name].rotation_mode))

g = body.glass_arrays()
rest_glass = posed(glass)
report(np.abs(rest_glass - g["verts"]).max() < 1e-6, "glass at rest equals the generated vertices")
tip_i = int(np.argmin(np.linalg.norm(rest_glass - body.TIP, axis=1)))
lat = np.degrees(np.arcsin(np.clip((rest_glass[:, 2] - C[2]) / np.linalg.norm(rest_glass - C, axis=1), -1, 1)))
belly = lat <= math.degrees(body.LAT_MAX) + 1e-6
rest_drop = posed(drop)
drop_top_i, drop_bot_i = int(np.argmax(rest_drop[:, 2])), int(np.argmin(rest_drop[:, 2]))
print("      glass tip vertex %s, spec tip %s; drop top %s bottom %s" % (
    v3(rest_glass[tip_i]), v3(body.TIP), v3(rest_drop[drop_top_i]), v3(rest_drop[drop_bot_i])))

# ------------------------------------------------------------------- set_shell ----
reset()
body.set_shell(arm, tip_up=math.radians(30))
p = posed(glass)
d0, d1 = rest_glass[tip_i] - C, p[tip_i] - C
elev = lambda d: math.degrees(math.atan2(d[2], math.hypot(d[0], d[1])))  # noqa: E731
bearing = lambda d: math.degrees(math.atan2(-d[1], -d[0]))               # noqa: E731  0 = -X, + toward the viewer
report(abs(elev(d1) - elev(d0) - 30) < 0.01 and abs(d1[1]) < 1e-6, "set_shell tip_up=30: spout elevation %+.2f deg, stays in the screen plane (y %.3f mm)" % (elev(d1) - elev(d0), d1[1] * MM))
report(abs(np.linalg.norm(p[belly] - C, axis=1).max() - np.linalg.norm(rest_glass[belly] - C, axis=1).max()) < 1e-6
       and abs(np.linalg.norm(d1) - np.linalg.norm(d0)) < 1e-6, "set_shell turns the shell about BODY_C")
reset()
body.set_shell(arm, toward_viewer=math.radians(40))
d1 = posed(glass)[tip_i] - C
report(abs(bearing(d1) - 40) < 0.01 and abs(d1[2] - d0[2]) < 1e-6, "set_shell toward_viewer=40: spout bearing %+.2f deg toward the camera, height unchanged" % bearing(d1))
reset()
body.set_shell(arm, tip_up=math.radians(50), toward_viewer=math.radians(40))
spout = shell_matrix()[:3, :3] @ np.array([-1.0, 0.0, 0.0])      # the spout axis: -X at rest
side = shell_matrix()[:3, :3] @ np.array([0.0, 1.0, 0.0])
report(abs(elev(spout) - 50) < 0.01 and abs(bearing(spout) - 40) < 0.01 and abs(side[2]) < 1e-6,
       "set_shell tip_up=50 + toward_viewer=40: spout axis elevation %+.2f, bearing %+.2f, no roll (side axis z %.4f)" % (elev(spout), bearing(spout), side[2]))
reset()
body.set_shell(arm, twist=math.radians(20))
p = posed(glass)
up_axis = shell_matrix()[:3, :3] @ np.array([0.0, 0.0, 1.0])
report(abs(math.degrees(math.asin(-up_axis[1])) - 20) < 0.01 and abs(p[tip_i][0] - rest_glass[tip_i][0]) < 1e-6,
       "set_shell twist=20: rolls about the spout axis, the opening leans %.2f deg toward the viewer" % math.degrees(math.asin(-up_axis[1])))
p_w0 = posed(water)
reset()
report(np.abs(posed(water) - p_w0).max() < 1e-7, "the water does not follow the shell")

# --------------------------------------------------------------------- set_lip ----
for up, side in ((25, 0), (-25, 0), (0, 25), (0, -25), (25, 25)):
    reset()
    body.set_lip(arm, up=math.radians(up), side=math.radians(side))
    p = posed(glass)
    move = np.linalg.norm(p - rest_glass, axis=1)
    quads = np.array([q.vertices[:] for q in glass.data.polygons])
    nr = np.cross(rest_glass[quads[:, 2]] - rest_glass[quads[:, 0]], rest_glass[quads[:, 3]] - rest_glass[quads[:, 1]])
    npo = np.cross(p[quads[:, 2]] - p[quads[:, 0]], p[quads[:, 3]] - p[quads[:, 1]])
    flipped = int(((nr * npo).sum(1) <= 0).sum())
    e_r = np.linalg.norm(rest_glass[quads] - rest_glass[np.roll(quads, -1, axis=1)], axis=2)
    e_p = np.linalg.norm(p[quads] - p[np.roll(quads, -1, axis=1)], axis=2)
    stretch = e_p / e_r
    dt = p[tip_i] - rest_glass[tip_i]
    ok = move[belly].max() < 1e-7 and flipped == 0 and (dt[2] > 0) == (up > 0 or up == 0) and (side == 0 or (dt[1] < 0) == (side > 0))
    if up == 0:
        ok = move[belly].max() < 1e-7 and flipped == 0 and (dt[1] < 0) == (side > 0)
    report(ok, "set_lip up=%+d side=%+d: tip moves %s mm, belly moves %.4f mm, %d flipped faces, edge stretch %.2f..%.2f" % (
        up, side, v3(dt), move[belly].max() * MM, flipped, stretch.min(), stretch.max()))
    pd = posed(drop)
    gap = np.linalg.norm(pd[drop_top_i] - p[tip_i]) - np.linalg.norm(rest_drop[drop_top_i] - rest_glass[tip_i])
    axis = pd[drop_bot_i] - pd[drop_top_i]
    report(abs(gap) < 0.0015 and abs(axis[0]) + abs(axis[1]) < 1e-5, "   the drop stays under the tip (distance changes %.2f mm) and hangs straight down" % (gap * MM))

# -------------------------------------------------------------------- set_drop ----
reset()
body.set_shell(arm, tip_up=math.radians(50), toward_viewer=math.radians(40))
p, pd = posed(glass), posed(drop)
axis = pd[drop_bot_i] - pd[drop_top_i]
gap = np.linalg.norm(pd[drop_top_i] - p[tip_i]) - np.linalg.norm(rest_drop[drop_top_i] - rest_glass[tip_i])
report(abs(axis[0]) + abs(axis[1]) < 1e-5 and abs(gap) < 1e-5, "tipped shell: the drop follows the tip (%.3f mm) and still hangs straight down" % (gap * MM))
reset()
body.set_drop(arm, fall=0.010)
pd = posed(drop)
report(np.abs(pd - rest_drop - np.array([0, 0, -0.010])).max() < 1e-6, "set_drop fall=0.010: the drop is 10 mm lower")
reset()
body.set_drop(arm, stretch=1.3)
pd = posed(drop)
length = (pd[:, 2].max() - pd[:, 2].min()) / (rest_drop[:, 2].max() - rest_drop[:, 2].min())
width = (pd[:, 1].max() - pd[:, 1].min()) / (rest_drop[:, 1].max() - rest_drop[:, 1].min())
report(abs(length - 1.3) < 1e-3 and abs(width - 1 / math.sqrt(1.3)) < 1e-3 and abs(pd[drop_top_i][2] - rest_drop[drop_top_i][2]) < 1e-4,
       "set_drop stretch=1.3: length x%.3f, width x%.3f, top stays put" % (length, width))
reset()
body.set_drop(arm, swing=math.radians(20))
pd = posed(drop)
report(pd[drop_bot_i][0] < rest_drop[drop_bot_i][0] - 0.004, "set_drop swing=20: the bottom of the drop swings %.2f mm toward -X" % ((pd[drop_bot_i][0] - rest_drop[drop_bot_i][0]) * MM))

# ------------------------------------------------------ water against the glass ----
quads = [tuple(q.vertices) for q in glass.data.polygons]
tree = BVHTree.FromPolygons([Vector(v) for v in rest_glass], quads)
face_n = np.array([q.normal[:] for q in glass.data.polygons])
o0, o1 = g["outer_faces"]
i0, i1 = g["inner_faces"]
keys = body.water_keys()
wall = (np.abs(np.linalg.norm(keys["Basis"] - C, axis=1) - body.RW) < 1e-6) & (np.abs(np.linalg.norm(keys["Fill_100"] - C, axis=1) - body.RW) < 1e-6)
print("      water: %d vertices, %d on the wall; glass normals point out of the glass: %s" % (
    len(wall), wall.sum(), bool((face_n[o0 + 500] * (rest_glass[quads[o0 + 500][0]] - C)).sum() > 0)))


def water_vs_glass():
    """Where the posed water sits relative to the posed (rigid) shell. Distances in metres.
    Returns (wall vertices outside the jug, their worst distance, wall vertices with an air gap, worst gap,
    least cover: how far the best-hidden... the least-covered wall vertex still is below the outer skin)."""
    pw = posed(water)
    m = np.linalg.inv(shell_matrix())
    local = pw @ m[:3, :3].T + m[:3, 3]
    out_n = out_d = gap_n = gap_d = 0
    cover = 1.0
    surf_out = 0
    for k, q in enumerate(local):
        loc, _, idx, dist = tree.find_nearest(Vector(q))
        s = float((q - np.array(loc)) @ face_n[idx])            # > 0: outside the glass material
        outside_jug = s > 0 and o0 <= idx < o1
        if not wall[k]:
            surf_out += outside_jug
            continue
        if outside_jug:
            out_n += 1
            out_d = max(out_d, s)
        elif s > 2e-5:
            gap_n += 1
            gap_d = max(gap_d, s)
        if o0 <= idx < o1 and s <= 0:
            cover = min(cover, -s)
    return out_n, out_d, gap_n, gap_d, cover, surf_out


worst = dict(out=0, out_d=0.0, gap=0, gap_d=0.0, cover=1.0)
for fill in (0.0, 0.06, 0.125, 0.2, 0.3, 0.4, 0.55, 0.7, 0.79, 0.9, 1.0):
    for slosh, ripple in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (1, 1)):
        reset()
        body.set_fill(fill, slosh, ripple)
        if slosh == 0 and ripple == 0:
            top = posed(water)[:, 2].max()
            want = spec.WATER_MIN_Z + fill * (spec.WATER_MAX_Z - spec.WATER_MIN_Z)
            if abs(top - want) > 2e-5:
                report(False, "fill %.3f: surface at %.3f mm, wanted %.3f" % (fill, top * MM, want * MM))
        a, b, c, d, e, f = water_vs_glass()
        if a or c or f:
            print("      fill %.3f slosh %+d ripple %+d: %d wall vertices outside (%.3f mm), %d with a gap (%.3f mm), %d surface vertices outside" % (
                fill, slosh, ripple, a, b * MM, c, d * MM, f))
        worst["out"] += a + f
        worst["out_d"] = max(worst["out_d"], b)
        worst["gap"] += c
        worst["gap_d"] = max(worst["gap_d"], d)
        worst["cover"] = min(worst["cover"], e)
report(worst["out"] == 0 and worst["gap"] == 0,
       "upright, 11 fills x 7 wave settings: %d vertices outside the jug (worst %.3f mm), %d with an air gap (worst %.3f mm); "
       "the wall of the water stays at least %.2f mm under the outer skin" % (worst["out"], worst["out_d"] * MM, worst["gap"], worst["gap_d"] * MM, worst["cover"] * MM))

reset()
body.set_fill(0.79, 1.0, 0.0)
pw = posed(water)
surf = ~wall
spout_side = pw[surf & (pw[:, 0] < -0.02)][:, 2].mean()
handle_side = pw[surf & (pw[:, 0] > 0.02)][:, 2].mean()
report(spout_side > handle_side + 0.004, "Wave_Slosh +1: surface %.2f mm higher on the spout side than on the handle side" % ((spout_side - handle_side) * MM))
body.set_fill(0.79, 0.0, 1.0)
pw = posed(water)
ring = pw[body._water_topology()["contact"]]                     # the waterline; index 0 is at the spout, then toward the viewer
near = ring[: len(ring) // 2 + 1] - np.array([0, 0, body.water_level(0.79)])
print("      Wave_Ripple +1: waterline seen from the front, spout to handle, every 22.5 deg (mm): " + " ".join("%+.1f" % (v * MM) for v in near[::3, 2]))
report(near[0, 2] > 0 and near[:, 2].min() < -0.004 and near[len(near) // 2:, 2].max() > 0.004,
       "Wave_Ripple +1 is the S of the brand art: up at the spout, a trough of %.1f mm under the eyes, a crest of %.1f mm toward the handle" % (
           near[:, 2].min() * MM, near[len(near) // 2:, 2].max() * MM))

# --------------------------------------------- the tipped shell and level water ----
print("      shell tipped up 50 deg and swung 40 deg toward the camera, water level:")
tilt = math.radians(50)
for fill, settle in ((0.8, False), (0.8, True), (0.6, False), (0.6, True), (0.45, False), (body.max_level_fill(tilt), False), (0.3, False)):
    reset()
    body.set_fill(fill)
    body.set_shell(arm, tip_up=math.radians(50), toward_viewer=math.radians(40))
    lean = body.settle_water(arm, fill) if settle else 0.0
    a, b, c, d, e, f = water_vs_glass()
    print("      fill %.2f%s: %4d wall vertices outside the jug (worst %.2f mm), %4d with an air gap (worst %.2f mm), %3d surface vertices outside" % (
        fill, " settled (water leans %.1f deg with the shell)" % math.degrees(lean) if settle else " level", a, b * MM, c, d * MM, f))
    if settle or fill <= body.max_level_fill(tilt) + 1e-9:
        report(a == 0 and f == 0 and c == 0, "   water inside the tipped glass at fill %.2f%s" % (fill, " after settle_water" if settle else ""))
    elif fill == 0.8:
        report(a == 0 and f == 0, "   the brief's claim: level water at fill 0.8 sits inside the glass tipped 50/40")
print("      max_level_fill: " + ", ".join("%d deg -> %.2f" % (t, body.max_level_fill(math.radians(t))) for t in (0, 10, 20, 30, 40, 50, 60)))

# ------------------------------------------------------------------ keyframes ----
reset()
body.set_fill(0.2, frame=1)
body.set_fill(0.8, 0.5, 0.2, frame=12)
body.set_shell(arm, tip_up=0.3, frame=1)
body.set_lip(arm, up=0.2, frame=1)
body.set_drop(arm, stretch=1.2, fall=0.01, frame=1)
body.set_water(arm, tilt_spout=0.1, frame=1)
act_a = arm.animation_data.action if arm.animation_data else None
sk = water.data.shape_keys
act_k = sk.animation_data.action if sk.animation_data else None
report(act_a is not None and act_k is not None, "frame=... inserts keyframes on the armature and on the shape keys")

print("RESULT: %d failed" % len(fails))
for f in fails:
    print("   FAILED:", f)
if fails:
    raise SystemExit(1)
