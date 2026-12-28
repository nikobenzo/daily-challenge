"""Pose the eyes and render test sheets.

  ./bl -b -P tools/eyes_preview.py -- <sets> [--clay] [--res N] [--samples N] [--tag NAME] [--out DIR]
                                             [--only shot,shot] [--fresh]

  <sets>: comma-separated list of
          check | split | shape | close | expr | keyexpr | blink | blink_a | blink_b | closed | gaze | lidgaze |
          face | lids | around | diff
          (check and split print numbers only; diff compares renders with out/eyes/_work/before_split)
Writes PNGs to <out>/<tag or set>_<name>.png (default out/eyes/_work) and prints numeric checks.
A shot is kept when its PNG is newer than this file and everything in jug/, and was rendered with
the same options (noted beside it in <name>.png.made), so a run that was cut short can simply be
started again; --fresh renders everything.
"""
import argparse
import glob
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

from jug import common, rigbase, spec
from jug.parts import eyes

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ap = argparse.ArgumentParser()
ap.add_argument("sets")
ap.add_argument("--clay", action="store_true")
ap.add_argument("--res", type=int, default=384)
ap.add_argument("--samples", type=int, default=24)
ap.add_argument("--tag", default=None)
ap.add_argument("--out", default="out/eyes/_work")
ap.add_argument("--distance", type=float, default=0.28)
ap.add_argument("--lens", type=float, default=170.0)
ap.add_argument("--view", default="front")
ap.add_argument("--only", default=None, help="comma-separated shot names to render; the rest are skipped")
ap.add_argument("--fresh", action="store_true", help="render again even if the file is newer than the code")
args = ap.parse_args(argv)

common.reset_scene()
col = common.new_collection("Jug")
common.setup_studio()
common.standin_body(col)
arm, objects = rigbase.build_rig(col, [eyes])
FACE = spec.sphere_point(spec.FACE_YAW, spec.FACE_PITCH)
BODY = tuple(spec.BODY_C)
tag = ""


# Every file a picture can depend on: this script and the whole jug package (spec, common, the parts).
SOURCES = [os.path.abspath(__file__)] + sorted(
    glob.glob(os.path.join(os.path.dirname(os.path.abspath(common.__file__)), "**", "*.py"), recursive=True))


def cam_point(view=None, target=FACE, distance=None):
    """Where common.set_camera puts the camera for this shot."""
    view = view or args.view
    az, el = (math.radians(a) for a in (common.VIEWS[view] if isinstance(view, str) else view))
    d = distance or args.distance
    return Vector(target) + d * Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))


def look_at_camera(view=None, target=FACE, distance=None):
    x, y = eyes.set_look_at(arm, cam_point(view, target, distance))
    print("LOOK AT CAMERA", view or args.view, round(x, 3), round(y, 3))


def shot(name, view=None, target=FACE, distance=None, lens=None):
    path = f"{args.out}/{tag}_{name}.png"
    if args.only and name not in args.only.split(","):
        return
    options = dict(res=args.res, samples=args.samples, view=view or args.view, target=tuple(target),
                   distance=distance or args.distance, clay=args.clay, lens=lens or args.lens)
    made_with, note = repr(sorted(options.items())), path + ".made"
    if (not args.fresh and os.path.exists(path) and os.path.exists(note) and open(note).read() == made_with
            and os.path.getmtime(path) > max(os.path.getmtime(s) for s in SOURCES)):
        print("KEPT", path)                 # same code, same options: a re-run picks up where it stopped
        return
    bpy.context.view_layer.update()
    common.render(path, **options)
    with open(note, "w") as f:
        f.write(made_with)
    print("WROTE", path)


def posed(ob):
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    return ev, [ev.matrix_world @ v.co for v in ev.data.vertices]


def egg_radius(side, p):
    m, centre, _ = eyes.eye_frame(side)
    q = m.transposed() @ (p - centre)
    return math.sqrt((q.x / eyes.AX_A) ** 2 + (q.y / eyes.AX_B) ** 2 + (q.z / eyes.AX_H) ** 2)


def report(label):
    """How far the posed pupil and lid vertices sit from the egg surface (mm; + above, - below)."""
    bpy.context.view_layer.update()
    out = []
    for side in eyes.SIDES:
        for nm in (f"Eye_Pupil.{side}", f"Eye_Lids.{side}"):
            d = [(egg_radius(side, p) - 1.0) * eyes.RHO * 1000 for p in posed(objects[nm])[1]]
            out.append(f"{nm} {min(d):+.2f}..{max(d):+.2f}")
    print("CHECK", label, " | ".join(out))


def winding(label, name, side="L"):
    """Count faces outside the egg whose front points into it (they would be culled in a real-time renderer)."""
    bpy.context.view_layer.update()
    ev, pts = posed(objects[name])
    m, centre, _ = eyes.eye_frame(side)
    bad, tot, where = 0, 0, []
    for p in ev.data.polygons:
        c = ev.matrix_world @ p.center
        if p.area < 1e-10 or egg_radius(side, c) < 1.0:
            continue
        tot += 1
        if p.normal.dot(c - centre) < 0:
            bad += 1
            q = m.transposed() @ (c - centre)
            where.append(("ink" if p.material_index else "white", round(q.x * 1000, 1), round(q.y * 1000, 1),
                          "area mm2", round(p.area * 1e6, 3)))
    print("WINDING", label, name, "wrong:", bad, "of", tot, where[:4])


def reset():
    arm.animation_data_clear()
    bpy.context.scene.frame_set(1)
    eyes.set_look(arm, 0, 0)
    eyes.set_expression(arm, "open")
    eyes.set_face(arm)


def fcurves():
    return list(arm.animation_data.action.fcurves) if arm.animation_data and arm.animation_data.action else []


def keyed(label, fn, allowed):
    """Which bones and channels one helper keys, and whether it stays inside the bones it owns."""
    reset()
    fn()
    seen = {}
    for fc in fcurves():
        seen.setdefault(fc.data_path.split('"')[1], set()).add(fc.data_path.rsplit(".", 1)[1])
    groups = {}
    for bone, props in seen.items():
        stem = bone.rsplit(".", 1)[0]
        kind = stem if stem in ("face", "eye", "eye_space", "pupil_aim", "pupil") else "lid/lash/edge"
        groups.setdefault((kind, " ".join(sorted(props))), []).append(bone)
    text = "; ".join(f"{kind} x{len(b)} [{p}]" for (kind, p), b in sorted(groups.items()))
    stray = sorted(set(seen) - set(allowed))
    print("KEYS", label, "->", text, "| OWNERSHIP", "ok" if not stray else f"VIOLATION {stray}")


def old_pupil(side, x, y, size, shut):
    """Where the single pupil bone of the first version (gaze, size and tuck on one bone) put each pupil vertex."""
    rot = Matrix.Rotation(x * eyes.LOOK_YAW, 3, "Y") @ Matrix.Rotation(-y * eyes.LOOK_PITCH, 3, "X")
    beta = 0.5
    zc = math.cos(math.asin(min(0.999, size * math.sin(beta))))
    az = (zc - 1.0) / (math.cos(beta) - 1.0)
    tuck = 1.0 + (eyes.SUNK_G - 1.0) * shut
    squash = Matrix.Diagonal(eyes.SQ)
    lin = squash @ rot @ Matrix.Diagonal((size * tuck, size * tuck, az * tuck)) @ squash.inverted()
    off = squash @ (rot @ Vector((0.0, 0.0, (1.0 - az) * eyes.RHO * (1.0 + eyes.PUPIL_LIFT) * tuck)))
    m, centre, _ = eyes.eye_frame(side)
    return [centre + m @ (lin @ (m.transposed() @ (v.co - centre)) + off)
            for v in objects[f"Eye_Pupil.{side}"].data.vertices]


def rim_visible(phi):
    """Polar angle (sphere space) at which the white meets the belly surface: the edge of what can be seen."""
    R = spec.BODY_R
    lo, hi = 0.5, 2.0
    for _ in range(30):
        mid = 0.5 * (lo + hi)
        p = eyes._egg((math.sin(mid) * math.cos(phi), math.sin(mid) * math.sin(phi), math.cos(mid)))
        outside = p.x ** 2 + p.y ** 2 + (p.z - eyes.EQ_DEPTH + R) ** 2 > R * R
        lo, hi = (mid, hi) if outside else (lo, mid)
    return 0.5 * (lo + hi)


def pupil_margin():
    """Smallest angle (degrees, sphere space) left between the visible pupil and the edge of the eye white."""
    bpy.context.view_layer.update()
    worst = 999.0
    for side in eyes.SIDES:
        m, centre, _ = eyes.eye_frame(side)
        for p in posed(objects[f"Eye_Pupil.{side}"])[1]:
            if egg_radius(side, p) < 1.0:
                continue                                    # the tucked skirt, inside the white
            q = m.transposed() @ (p - centre)
            u = Vector((q.x / eyes.AX_A, q.y / eyes.AX_B, q.z / eyes.AX_H)).normalized()
            worst = min(worst, math.degrees(rim_visible(math.atan2(u.y, u.x)) - math.acos(u.z)))
    return worst


def do_split():
    """Checks for the gaze / state split: who keys what, that nothing moved, and that blinks return home."""
    G, S, F = eyes.GAZE_BONES, eyes.STATE_BONES, ["face"]
    print("GAZE_BONES", G)
    print("STATE_BONES", len(S), S[:3], "...")
    keyed("set_face", lambda: eyes.set_face(arm, frame=1), F)
    keyed("set_look", lambda: eyes.set_look(arm, 0.3, 0.2, frame=1), G)
    keyed("set_look_at", lambda: eyes.set_look_at(arm, (0.0, -0.5, 0.2), frame=1), G)
    keyed("set_pupil", lambda: eyes.set_pupil(arm, 1.1, frame=1), S)
    keyed("set_lids", lambda: eyes.set_lids(arm, upper=0.3, frame=1), S)
    keyed("set_lids side=L", lambda: eyes.set_lids(arm, upper=0.3, side="L", frame=1), S)
    keyed("set_eye_scale", lambda: eyes.set_eye_scale(arm, 1.05, frame=1), S)
    keyed("set_expression", lambda: eyes.set_expression(arm, "sleepy", frame=1), S)
    keyed("key_expression", lambda: eyes.key_expression(arm, 1, "happy"), S)
    keyed("key_blink", lambda: eyes.key_blink(arm, 1), S)
    keyed("key_look_around blinks=False", lambda: eyes.key_look_around(arm, 1, blinks=False), G)
    keyed("key_look_around blinks=True", lambda: eyes.key_look_around(arm, 1), G + S)
    # nothing moved: the two-bone pupil lands where the one-bone pupil did
    reset()
    worst = 0.0
    for x, y, size, up, lo in ((0, 0, 1, 0, 0), (1, 0, 1, 0, 0), (-1, 0, 1, 0, 0), (0, 1, 1, 0, 0), (0, -1, 1, 0, 0),
                               (-0.6, 0.7, 0.8, 0.3, 0.1), (0.5, -0.5, 1.0, 0.87, 0.13), (0.3, 0.2, 1.3, 0, 0),
                               (0.7, 0.3, 1.12, 0.34, 0.06)):
        eyes.set_look(arm, x, y)
        eyes.set_pupil(arm, size)
        eyes.set_lids(arm, upper=up, lower=lo)
        bpy.context.view_layer.update()
        for side in eyes.SIDES:
            want = old_pupil(side, x, y, size, eyes._smooth((up + lo - 0.88) / 0.10))
            got = posed(objects[f"Eye_Pupil.{side}"])[1]
            worst = max(worst, max((a - b).length for a, b in zip(want, got)))
    print("SPLIT pupil against the one-bone formula, 9 poses: largest difference", round(worst * 1e6, 4), "micrometres")
    # the gaze range no longer shrinks for a big pupil: how close does the pupil come to the edge of the white?
    reset()
    for size in (1.0, 1.15, 1.3):
        eyes.set_pupil(arm, size)
        worst = (999.0, None)
        for k in range(8):
            x, y = math.cos(k * math.pi / 4), math.sin(k * math.pi / 4)
            eyes.set_look(arm, x, y)
            worst = min(worst, (pupil_margin(), (round(x, 2), round(y, 2))))
        eyes.set_look(arm, 0, 0, cross=1.0)
        worst = min(worst, (pupil_margin(), "crossed"))
        print("MARGIN pupil size", size, "at full gaze: at least", round(worst[0], 1), "degrees inside the white, tightest at", worst[1])
    # the two groups never write each other's bones
    reset()
    eyes.set_expression(arm, "sad")
    eyes.set_look(arm, -0.7, 0.4, cross=0.3)
    eyes.set_pupil(arm, 1.2)
    eyes.set_lids(arm, upper=0.9, lower=0.1)
    pbs = arm.pose.bones
    aim_ok = all(pbs[n].location.length < 1e-9 and (pbs[n].scale - Vector((1, 1, 1))).length < 1e-9 for n in G)
    pup_ok = all(max(abs(a) for a in pbs[f"pupil.{s}"].rotation_euler) < 1e-9 for s in eyes.SIDES)
    print("AIM bones keep location 0 and scale 1:", aim_ok, "| pupil bones keep rotation 0:", pup_ok)
    before = {n: tuple(pbs[n].rotation_euler) for n in G}
    eyes.set_expression(arm, "happy")
    eyes.key_blink(arm, 1)
    print("STATE helpers leave the gaze bones alone:", all(tuple(pbs[n].rotation_euler) == before[n] for n in G))
    reset()
    eyes.set_expression(arm, "sleepy")
    before = {n: (tuple(pbs[n].location), tuple(pbs[n].rotation_euler), tuple(pbs[n].scale)) for n in S}
    eyes.set_look(arm, 0.9, -0.3, cross=0.5)
    eyes.set_look_at(arm, (0.2, -0.6, 0.3))
    print("GAZE helpers leave the state bones alone:",
          all((tuple(pbs[n].location), tuple(pbs[n].rotation_euler), tuple(pbs[n].scale)) == before[n] for n in S))
    # a blink from every open expression comes back exactly to where it started
    for name in ("open", "sleepy", "wide", "sad", "focus"):
        reset()
        eyes.set_look(arm, 0.4, -0.2)
        eyes.set_expression(arm, name)
        bpy.context.view_layer.update()
        before = {pb.name: (pb.location.copy(), tuple(pb.rotation_euler), pb.scale.copy()) for pb in pbs}
        st0 = eyes.get_state(arm)
        end = eyes.key_blink(arm, 1)
        loop = max(abs(fc.evaluate(1) - fc.evaluate(end)) for fc in fcurves())
        bpy.context.scene.frame_set(end)
        diff = max(max((pb.location - before[pb.name][0]).length, (pb.scale - before[pb.name][2]).length,
                       max(abs(a - b) for a, b in zip(pb.rotation_euler, before[pb.name][1]))) for pb in pbs)
        st1 = eyes.get_state(arm)
        print("BLINK from", name, "| frames 1 to", end, "| first/last key difference", round(loop, 7),
              "| pose difference at the end", round(diff, 7),
              "| control difference", round(max(abs(st0[k] - st1[k]) for k in st0), 7),
              "| gaze curves", sum(1 for fc in fcurves() if "pupil_aim" in fc.data_path))
        bpy.context.scene.frame_set(3)
        report(f"blink shut from {name}")
    # look-around: gaze only, and its blink plan
    reset()
    end = eyes.key_look_around(arm, 1, seconds=5.0, seed=1, blinks=False)
    fcs = fcurves()
    print("AROUND gaze only: end frame", end, "| curves", len(fcs),
          "| bones", sorted({fc.data_path.split('"')[1] for fc in fcs}),
          "| channels", sorted({fc.data_path.rsplit(".", 1)[1] for fc in fcs}),
          "| first/last difference", round(max(abs(fc.evaluate(1) - fc.evaluate(end)) for fc in fcs), 7))
    print("AROUND blink offsets", eyes.look_around_blinks(5.0, 1), "| another seed", eyes.look_around_blinks(5.0, 2))
    reset()
    eyes.set_expression(arm, "sleepy")
    eyes.set_look(arm, 0.5, -0.2)
    eyes.key_look_around(arm, 1, seconds=5.0, seed=1, blinks=True)
    starts = sorted({int(k.co.x) for fc in fcurves() if "lash_up.L" in fc.data_path and fc.data_path.endswith("rotation_euler")
                     for k in fc.keyframe_points})
    print("AROUND with blinks, from sleepy looking aside: lid keys at frames", starts)


def do_check():
    print("AXES mm", [round(v * 1000, 3) for v in (eyes.AX_A, eyes.AX_B, eyes.AX_H)], "RHO", round(eyes.RHO * 1000, 3))
    tris = {n: sum(len(p.vertices) - 2 for p in o.data.polygons) for n, o in objects.items()}
    print("TRIS", tris, "TOTAL", sum(tris.values()))
    print("BONES", len(arm.data.bones), [b.name for b in arm.data.bones])
    for side in eyes.SIDES:
        m, centre, surf = eyes.eye_frame(side)
        me = objects[f"Eye_White.{side}"].data
        pts = [m.transposed() @ (v.co - centre) for v in me.vertices]
        c = Vector(spec.BODY_C)
        rad = [(v.co - c).length for v in me.vertices]
        print("WHITE", side, "x mm", round(min(p.x for p in pts) * 1000, 2), round(max(p.x for p in pts) * 1000, 2),
              "y mm", round(min(p.y for p in pts) * 1000, 2), round(max(p.y for p in pts) * 1000, 2),
              "min radius-R mm", round((min(rad) - spec.BODY_R) * 1000, 3),
              "bulge mm", round((max(rad) - spec.BODY_R) * 1000, 3))
        bad = sum(1 for p in me.polygons if p.normal.dot(p.center - c) * ((p.center - c).length - spec.BODY_R) < 0)
        print("WINDING white", side, "wrong:", bad, "of", len(me.polygons))
    winding("rest", "Eye_Pupil.L")
    eyes.set_lids(arm, upper=1.0)
    winding("upper closed", "Eye_Lids.L")
    eyes.set_lids(arm, lower=1.0)
    winding("lower closed", "Eye_Lids.L")
    eyes.set_lids(arm, upper=0.5, lower=0.3, tilt=0.6)
    winding("half", "Eye_Lids.L")
    eyes.set_expression(arm, "happy")
    winding("happy", "Eye_Lids.R", "R")
    eyes.set_expression(arm, "asleep")
    winding("asleep", "Eye_Lids.R", "R")
    eyes.set_expression(arm, "open")
    report("rest")
    for x, y in ((1, 0), (-1, 0), (0, 1), (0, -1), (0.7, 0.7)):
        eyes.set_look(arm, x, y)
        report(f"look {x},{y}")
    eyes.set_look(arm, 0, 0)
    for s in (0.7, 1.3):
        eyes.set_pupil(arm, s)
        report(f"pupil {s}")
    eyes.set_pupil(arm, 1.0)
    for u in (0.02, 0.1, 0.3, 0.5, 0.87, 1.0):
        eyes.set_lids(arm, upper=u, lower=1 - u)
        report(f"lids {u}/{1 - u:.2f}")
    for name in eyes.EXPRESSIONS:
        eyes.set_expression(arm, name)
        report(name)
    # the look-around clip must loop: compare every keyed channel at its first and last frame
    reset()
    end = eyes.key_look_around(arm, 1, seconds=5.0, seed=1)
    worst, n = 0.0, 0
    fcurves = arm.animation_data.action.fcurves if arm.animation_data and arm.animation_data.action else []
    for fc in fcurves:
        worst = max(worst, abs(fc.evaluate(1) - fc.evaluate(end)))
        n += 1
    print("LOOP end frame", end, "fcurves", n, "largest first/last difference", round(worst, 6))


def do_shape():
    shot("front")
    shot("quarter_r", view="quarter_r")
    shot("side", view=(-75, 6))
    eyes.set_look(arm, -0.75, 0.6)
    shot("lookup")


def do_close():
    """The two close-ups: open eyes meeting the camera."""
    look_at_camera("front")
    shot("front")
    look_at_camera("quarter_r")
    shot("quarter_r", view="quarter_r")


def do_expr():
    look_at_camera()
    for name in ("open", "happy", "asleep", "sleepy", "wide", "sad", "focus"):
        eyes.set_expression(arm, name)
        shot(name)


def do_keyexpr():
    """key_expression in and out of the two bold arcs: every frame of open -> happy, then happy -> asleep."""
    look_at_camera()
    end = eyes.key_expression(arm, 1, "happy", frames=6)
    end = eyes.key_expression(arm, end, "asleep", frames=6)
    for f in range(1, end + 1):
        bpy.context.scene.frame_set(f)
        shot(f"f{f:02d}")


def do_blink(first=1, last=99):
    look_at_camera()
    end = eyes.key_blink(arm, 1)
    for f in range(max(1, first), min(end, last) + 1):
        bpy.context.scene.frame_set(f)
        shot(f"f{f:02d}")


def do_blink_a():
    do_blink(1, 5)


def do_blink_b():
    do_blink(6, 99)


def do_closed():
    look_at_camera()
    eyes.set_expression(arm, "happy")
    shot("happy")
    eyes.set_expression(arm, "asleep")
    shot("asleep")
    eyes.set_expression(arm, "open")
    eyes.set_lids(arm, upper=0.35, lower=0.65)
    shot("meet35")
    look_at_camera("quarter_r")
    eyes.set_expression(arm, "happy")
    shot("happy_q", view="quarter_r")
    eyes.set_expression(arm, "open")
    eyes.set_lids(arm, upper=0.87, lower=0.13)
    shot("blinkshut")
    eyes.set_lids(arm, upper=0.6, lower=0.0, tilt=0.0)
    shot("up60")


def do_gaze():
    for name, (x, y, c) in dict(left=(-1, 0, 0), right=(1, 0, 0), up=(0, 1, 0), down=(0, -1, 0),
                                crossed=(0, 0, 1)).items():
        eyes.set_look(arm, x, y, cross=c)
        shot(name)


def do_lidgaze():
    """Half-closed lids while the eyes look aside: the gaze must not disturb the lids, nor the lids the gaze."""
    for name, expr, x, y in (("sleepy_left", "sleepy", -0.9, 0.0), ("sleepy_right", "sleepy", 0.9, 0.0),
                             ("focus_upright", "focus", 0.6, 0.6), ("sad_downleft", "sad", -0.6, -0.5)):
        eyes.set_expression(arm, expr)
        eyes.set_look(arm, x, y)
        shot(name)


def do_diff():
    """Pixel-compare each PNG kept in out/eyes/_work/before_split with the PNG of the same name in --out."""
    import numpy as np
    ref = "out/eyes/_work/before_split"
    for fn in sorted(os.listdir(ref)):
        pair = (os.path.join(ref, fn), os.path.join(args.out, fn))
        if not fn.endswith(".png") or not os.path.exists(pair[1]):
            continue
        px = []
        for p in pair:
            img = bpy.data.images.load(os.path.abspath(p))
            px.append(np.array(img.pixels[:], dtype=np.float32).reshape(-1, 4)[:, :3])
            bpy.data.images.remove(img)
        if px[0].shape != px[1].shape:
            print("DIFF", fn, "sizes differ")
            continue
        d = np.abs(px[0] - px[1]).max(axis=1) * 255
        print("DIFF", fn, "| largest", round(float(d.max()), 1), "of 255 | mean", round(float(d.mean()), 4),
              "| pixels off by more than 8:", int((d > 8).sum()), "of", len(d))


def do_lids():
    for name, kw in dict(up30=dict(upper=0.3), up60=dict(upper=0.6), lo40=dict(lower=0.4),
                         meet35=dict(upper=0.35, lower=0.65), meet80=dict(upper=0.8, lower=0.2),
                         sadtilt=dict(upper=0.4, tilt=1.0), stern=dict(upper=0.35, lower=0.15, tilt=-1.0),
                         closed_side=dict(upper=0.87, lower=0.13)).items():
        eyes.set_lids(arm, **kw)
        shot(name, view=(-75, 6) if name == "closed_side" else None)


def do_face():
    kw = dict(target=BODY, distance=0.5, lens=85)
    eyes.set_face(arm, yaw=0.0)
    look_at_camera(**{k: kw[k] for k in ("target", "distance")})
    shot("yaw0", **kw)
    eyes.set_face(arm, yaw=math.radians(40))
    look_at_camera(**{k: kw[k] for k in ("target", "distance")})
    shot("yaw40", **kw)
    eyes.set_face(arm, yaw=spec.FACE_YAW, pitch=math.radians(8), tilt=math.radians(-22))
    look_at_camera(**{k: kw[k] for k in ("target", "distance")})
    shot("tilt", **kw)


def do_around():
    end = eyes.key_look_around(arm, 1, seconds=5.0, seed=1)
    for f in range(1, end + 1, 10):
        bpy.context.scene.frame_set(f)
        shot(f"f{f:03d}")


for current in args.sets.split(","):
    tag = args.tag or current
    reset()
    globals()[f"do_{current}"]()
