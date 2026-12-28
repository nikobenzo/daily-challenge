"""The jug's eyes: two enamel half-eggs on the belly, with pupils and eyelids. BONES ONLY, no shape keys.

HOW IT WORKS
------------
Each eye white is half of an ellipsoid (semi-axes A across, B up, H outward) whose centre sits
EQ_DEPTH under the belly surface, so its widest outline ("equator") lies just inside the glass.

Pupils and lids must slide over that ellipsoid. An ellipsoid is a squashed sphere, so every moving
piece is posed in "sphere space" and squashed back:

    face          pivot at the body centre: slides the eye pair over the belly (rotation only)
      eye.L         rigid, carries the eye white. Scale it a little for squash and stretch.
        eye_space.L   holds a CONSTANT pose scale S (the squash). Never animated.
          pupil_aim.L   GAZE. Rotation only; its location stays 0 and its scale stays 1, always.
            pupil.L       size and tuck: scale = S^-1 * size, location along its own axis. Never rotated.
          lid_up_1..4.L, lash_up.L, edge_up.L     rotation = lid angle and tilt, scale = S^-1 * radius
          lid_lo_1..4.L, lash_lo.L, edge_lo.L

A piece's matrix is S * R * S^-1: a rotation on the sphere, mapped exactly onto the egg. With every
bone at rest the product is the identity, and it is also the identity in the default pose
(S on the parent, S^-1 on the children), so the rest pose IS the open eye. Only pose scale is used.

WHO OWNS WHICH BONE (so clips can be layered per bone in a real-time player)
    GAZE_BONES    pupil_aim.L, pupil_aim.R: rotation_euler only. Written and keyed only by set_look,
                  set_look_at and the gaze of key_look_around.
    STATE_BONES   eye.*, eye_space.*, pupil.* and every lid, lash and edge bone. Written and keyed only by
                  set_pupil, set_lids, set_eye_scale, set_expression, key_expression, key_blink
                  (and the blinks of key_look_around, when asked for).
    face          set_face only.
The gaze does not depend on the state and the state does not depend on the live gaze, so a gaze clip
is valid over every expression. One thing a player must respect: the squash S on eye_space and the
S^-1 on pupil.* are POSE values held by the state clips. A gaze clip played with no state clip under
it (state bones at rest) turns the pupil about the centre without the squash, and it leaves the egg.

A lid is a fan of bands. Each band is a copy of half the equator bound to one bone; rotating the
bone about the eye's horizontal axis sweeps the band over the dome, exactly on the surface. At rest
the bands sit folded just under the white's surface at the rim (hidden inside the opaque white).
The ink lash line is the strip between the last two bands (lash_*, edge_*). Because a band may
also shrink and shift along its axis (still exactly on the egg), the lash line can leave the lid
edge and become a short bold arc: "n" on the raised lower lid (happy), "u" on the lowered upper
lid (asleep), as in ref/done.jpg and ref/poses.jpg.

The bold arc is drawn where the pupil was looking when the lids were last set (set_lids, set_expression
and key_expression note the gaze at the moment they are called), so aim the gaze at the camera
(set_look_at) before a happy or asleep pose and the arc reads centred. Moving the gaze afterwards does
not move the arc.

A fully shut eye (upper + lower >= about 0.98) needs no cover: the pupil tucks just under the white,
the white bands sink into it, and the eye white itself is the smooth closed lid. Only the lash line
stays on top.

Use the helpers; they compute and (with frame=) key the bones they own. See set_face, set_look,
set_look_at, set_pupil, set_lids, set_eye_scale, set_expression, key_blink, key_look_around,
look_around_blinks, key_expression. The control values live in arm["jug_eyes"]; get_state(arm) returns
a copy, eye_bones() lists the bones, CHANNELS the channels keyed on each kind of bone.
"""
import math
import random

import bpy
from mathutils import Euler, Matrix, Vector

from .. import common, rigbase, spec

# ------------------------------------------------------------------ design ----
SINK = 0.00045            # the eye white's back sits this far under the glass surface
EQ_DEPTH = 0.00100        # ellipsoid centre below the belly surface (along the eye's normal)
_EYE_K = spec.EYE_W / getattr(spec, "EYE_DESIGN_W", spec.EYE_W)   # the pupil grows with the eye white
PUPIL_W = 0.0084 * _EYE_K  # pupil width / height at size 1.0
PUPIL_H = 0.0098 * _EYE_K
PUPIL_LIFT = 0.006        # pupil decal floats above the white by this fraction of the radius (~0.05 mm)
LOOK_YAW = math.radians(45)     # gaze at x = +/-1 (angle on the eye's sphere). The range is the same for every
LOOK_PITCH = math.radians(42)   # gaze at y = +/-1      pupil size: a pupil of 1.3 still ends inside the white.
CROSS = 0.55                    # set_look(cross=1) turns each eye inward by this much of LOOK_YAW
N_COVER = 4               # white bands per lid (plus a lash band and an edge band)
LASH_W = {"up": 0.00080, "lo": 0.00055}   # width of the ink line on the leading edge
LID_LIFT = 0.012          # bands ride above the white by at least this fraction of the radius (~0.1 mm)
REST_G = 0.972            # folded bands rest at this fraction of the radius (inside the white)
REST_STEP = math.radians(1.3)   # ...fanned out by this angle per band, so the rest mesh has real normals
TILT_MAX = math.radians(18)     # lid line slant at tilt = +/-1
ARC = {                   # the bold closed-eye arcs: (radius, stroke width, swing) on the unit sphere
    "up": (0.57, 0.165, math.radians(172)),   # asleep "u", low on the eye
    "lo": (0.56, 0.250, math.radians(169)),   # happy "n", high on the eye
}
ARC_FOLLOW = math.radians(32)   # the bold arc sits where the pupil was looking, up to this angle off the eye's axis
INK_SPAN = math.radians(34)     # the lash line is full width this far in from each corner (it rounds off before)
SUNK_G = 0.975            # where the pupil and the white lid bands hide when the eye is shut (inside the white)
SIDES = ("L", "R")

EXPRESSIONS = {           # upper, lower, tilt, arc, pupil size, eye scale
    "open":   dict(upper=0.00, lower=0.00, tilt=0.0, arc=0.0, pupil=1.00, scale=1.00),
    "happy":  dict(upper=0.00, lower=1.00, tilt=0.0, arc=1.0, pupil=1.00, scale=1.00),
    "asleep": dict(upper=1.00, lower=0.00, tilt=0.0, arc=-1.0, pupil=1.00, scale=1.00),
    "sleepy": dict(upper=0.46, lower=0.10, tilt=0.15, arc=0.0, pupil=0.95, scale=1.00),
    "wide":   dict(upper=0.00, lower=0.00, tilt=0.0, arc=0.0, pupil=0.78, scale=1.07),
    "sad":    dict(upper=0.34, lower=0.00, tilt=0.85, arc=0.0, pupil=1.12, scale=1.00),
    "focus":  dict(upper=0.24, lower=0.20, tilt=-0.45, arc=0.0, pupil=0.90, scale=1.00),
}
DEFAULT_STATE = dict(look_x=0.0, look_y=0.0, cross=0.0, pupil=1.0, arc_x=0.0, arc_y=0.0,
                     upper_L=0.0, lower_L=0.0, tilt_L=0.0, arc_L=0.0, scale_L=1.0,
                     upper_R=0.0, lower_R=0.0, tilt_R=0.0, arc_R=0.0, scale_R=1.0,
                     face_yaw=spec.FACE_YAW, face_pitch=spec.FACE_PITCH, face_tilt=0.0)


# ---------------------------------------------------------------- geometry ----
def _solve_ellipsoid():
    """Semi-axes (A, B, H) so the white measures EYE_W x EYE_H where it meets the glass and
    stands EYE_BULGE proud of it."""
    R = spec.BODY_R
    H = spec.EYE_BULGE + EQ_DEPTH

    def semi(half):
        zc = math.sqrt(R * R - half * half) - R + EQ_DEPTH    # rim height above the equator plane
        return half / math.sqrt(1.0 - (zc / H) ** 2)
    return semi(spec.EYE_W / 2), semi(spec.EYE_H / 2), H


AX_A, AX_B, AX_H = _solve_ellipsoid()
RHO = (AX_A * AX_B * AX_H) ** (1.0 / 3.0)        # radius of the "sphere space" sphere
SQ = (AX_A / RHO, AX_B / RHO, AX_H / RHO)        # the squash S, in eye axes (x right, y up, z out)


def _frame(yaw, pitch):
    """Unit vectors of the tangent frame on the belly: t (toward +X), u (up), n (outward)."""
    n = Vector((math.sin(yaw) * math.cos(pitch), -math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
    t = Vector((math.cos(yaw), math.sin(yaw), 0.0))
    u = n.cross(t)
    return t, u, n


def _face_matrix(yaw, pitch, tilt=0.0):
    t, u, n = _frame(yaw, pitch)
    m = Matrix((t, u, n)).transposed()            # columns t, u, n
    return m @ Matrix.Rotation(tilt, 3, "Z")


def eye_frame(side):
    """Rest frame of one eye: (matrix eye axes -> world, centre of the ellipsoid, point on the belly)."""
    half = 0.5 * spec.EYE_SPACING / spec.BODY_R
    ang = half if side == "L" else -half
    m = _face_matrix(spec.FACE_YAW, spec.FACE_PITCH) @ Matrix.Rotation(ang, 3, "Y")
    n = m.col[2]
    surface = Vector(spec.BODY_C) + spec.BODY_R * n
    return m, surface - EQ_DEPTH * n, surface


def _egg(p, g=1.0):
    """Unit-sphere point -> eye-local metres on the ellipsoid scaled by g."""
    return Vector((AX_A * p[0] * g, AX_B * p[1] * g, AX_H * p[2] * g))


def _rim_polar(phi):
    """Polar angle (from the eye's outward axis) at which the ellipsoid meets the sunk belly sphere."""
    R = spec.BODY_R
    lo, hi = 1.0, 2.0
    for _ in range(40):
        mid = 0.5 * (lo + hi)
        p = _egg((math.sin(mid) * math.cos(phi), math.sin(mid) * math.sin(phi), math.cos(mid)))
        inside = p.x ** 2 + p.y ** 2 + (p.z - EQ_DEPTH + R) ** 2 < (R - SINK) ** 2
        lo, hi = (lo, mid) if inside else (mid, hi)
    return 0.5 * (lo + hi)


def _disc_grid(n, rings):
    """Pole-free quad grid of the unit disc (a square core plus rings). Returns (points, quads, rim loop)."""
    core = 0.44
    pts, quads, idx = [], [], {}
    for j in range(n + 1):
        for i in range(n + 1):
            a, b = 2.0 * i / n - 1.0, 2.0 * j / n - 1.0
            k = 0.62                                   # rounds the square so the rings stay even
            idx[(i, j)] = len(pts)
            pts.append((core * a * math.sqrt(1 - k * b * b / 2), core * b * math.sqrt(1 - k * a * a / 2)))
    for j in range(n):
        for i in range(n):
            quads.append((idx[(i, j)], idx[(i + 1, j)], idx[(i + 1, j + 1)], idx[(i, j + 1)]))
    per = [(i, 0) for i in range(n)] + [(n, j) for j in range(n)] + \
          [(n - i, n) for i in range(n)] + [(0, n - j) for j in range(n)]
    loop = [idx[k] for k in per]
    count = len(loop)
    for r in range(1, rings + 1):
        f = r / rings
        f = f ** 0.9
        new = []
        for q, base in enumerate(per):
            ang = math.radians(-135.0) + 2 * math.pi * q / count
            bx, by = pts[idx[base]]
            new.append(len(pts))
            pts.append((bx + (math.cos(ang) - bx) * f, by + (math.sin(ang) - by) * f))
        for q in range(count):
            q2 = (q + 1) % count
            quads.append((loop[q2], loop[q], new[q], new[q2]))
        loop = new
    return pts, quads, loop


def _mesh(name, verts, faces, col, mats, normals=None):
    ob = common.mesh_object(name, verts, faces, col, smooth=True)
    for m in mats:
        ob.data.materials.append(m)
    if normals is not None:                     # exact surface normals: no shading trace of the topology
        ob.data.normals_split_custom_set_from_vertices([tuple(n) for n in normals])
    return ob


def _egg_normal(m, p):
    """World normal of the ellipsoid at unit-sphere point p."""
    return (m @ Vector((p[0] / AX_A, p[1] / AX_B, p[2] / AX_H))).normalized()


def _build_white(side, col, mat):
    m, centre, _ = eye_frame(side)
    pts, quads, rim = _disc_grid(12, 9)
    verts, normals = [], []
    for (px, py) in pts:
        r, phi = math.hypot(px, py), math.atan2(py, px)
        psi = min(r, 1.0) * _rim_polar(phi)
        p = (math.sin(psi) * math.cos(phi), math.sin(psi) * math.sin(phi), math.cos(psi))
        verts.append(centre + m @ _egg(p))
        normals.append(_egg_normal(m, p))
    faces = list(quads)
    # back: a cap on the sunk belly sphere, with its own rim vertices so the edge stays crisp
    c = Vector(spec.BODY_C)
    rim_pts = [verts[i] for i in rim]
    mid = sum(rim_pts, Vector()) / len(rim_pts)
    loops = []
    for f in (0.0, 0.4, 0.75):
        loop = []
        for p in rim_pts:
            q = p.lerp(mid, f)
            loop.append(len(verts))
            verts.append(c + (q - c).normalized() * (spec.BODY_R - SINK))
            normals.append(-(q - c).normalized())
        loops.append(loop)
    k = len(rim)
    for a, b in zip(loops, loops[1:]):
        for q in range(k):
            q2 = (q + 1) % k
            faces.append((a[q2], a[q], b[q], b[q2]))
    cen = len(verts)
    verts.append(c + (mid - c).normalized() * (spec.BODY_R - SINK))
    normals.append(-(mid - c).normalized())
    for q in range(k):
        faces.append((loops[-1][(q + 1) % k], loops[-1][q], cen))
    ob = _mesh(f"Eye_White.{side}", verts, faces, col, [mat], normals)
    rigbase.weight_all(ob, f"eye.{side}")
    return ob


def _build_pupil(side, col, mat):
    m, centre, _ = eye_frame(side)
    bx, by = math.asin(PUPIL_W / 2 / AX_A), math.asin(PUPIL_H / 2 / AX_B)
    seg, fr = 36, (0.0, 0.3, 0.55, 0.78, 0.93, 1.0, 1.06)
    verts, faces, rings, normals = [], [], [], []
    for ri, f in enumerate(fr):
        g = 1.0 + PUPIL_LIFT if f <= 1.0 else 1.0 - 0.008      # the last ring tucks into the white
        if f == 0.0:
            verts.append(centre + m @ _egg((0, 0, 1), g))
            normals.append(_egg_normal(m, (0, 0, 1)))
            rings.append([0])
            continue
        ring = []
        for s in range(seg):
            phi = 2 * math.pi * s / seg
            beta = bx * by / math.hypot(by * math.cos(phi), bx * math.sin(phi))
            psi = f * beta
            ring.append(len(verts))
            p = (math.sin(psi) * math.cos(phi), math.sin(psi) * math.sin(phi), math.cos(psi))
            verts.append(centre + m @ _egg(p, g))
            normals.append(_egg_normal(m, p))
        rings.append(ring)
    for s in range(seg):
        faces.append((0, rings[1][s], rings[1][(s + 1) % seg]))
    for a, b in zip(rings[1:], rings[2:]):
        for s in range(seg):
            s2 = (s + 1) % seg
            faces.append((a[s], b[s], b[s2], a[s2]))
    ob = _mesh(f"Eye_Pupil.{side}", verts, faces, col, [mat], normals)
    rigbase.weight_all(ob, f"pupil.{side}")
    return ob


def _lid_bones(which, side):
    return [f"lid_{which}_{j}.{side}" for j in range(1, N_COVER + 1)] + [f"lash_{which}.{side}", f"edge_{which}.{side}"]


def _rot_x(p, a):
    c, s = math.cos(a), math.sin(a)
    return (p[0], p[1] * c - p[2] * s, p[1] * s + p[2] * c)


def _build_lids(side, col, white, ink):
    """Both lids of one eye, folded at the rim. Row 0 is fixed to the eye; every other row has its own bone."""
    m, centre, _ = eye_frame(side)
    cols = 26
    verts, faces, mat_idx, groups = [], [], [], {}
    first = next(i for i in range(cols + 1) if math.pi * i / cols > INK_SPAN)      # first full-width ink column

    def ink_width(i):
        """Width of the lash line at a column: full in the middle, rounding off to a point at each end."""
        d = max(first - i, i - (cols - first), 0)
        return (1.0, 0.62, 0.0)[d] if d <= 2 else None

    for which, sgn in (("up", 1.0), ("lo", -1.0)):
        names = [f"eye.{side}"] + _lid_bones(which, side)
        lash_r, edge_r = len(names) - 2, len(names) - 1
        rows = []
        for r, bone in enumerate(names):
            row = []
            for i in range(cols + 1):
                alpha = math.pi * i / cols
                # The line's two edges are the lash band and the edge band. Toward its ends they close up on
                # the middle of the line (weights shared between the two bones); beyond, there is no line and
                # the edge vertex simply rides the lash bone.
                w = ink_width(i)
                rr, f = r, 0.0
                if r == lash_r and w is not None:
                    f = (1.0 - w) / 2
                elif r == edge_r:
                    rr, f = lash_r, (0.0 if w is None else (1.0 + w) / 2)
                e = (math.cos(alpha), sgn * math.sin(alpha), 0.0)
                p = _rot_x(e, sgn * REST_STEP * (rr + f))
                g = 1.0 if rr == 0 else REST_G
                row.append(len(verts))
                verts.append(centre + m @ _egg(p, g))
                if f < 1.0:
                    groups.setdefault(names[rr], []).append((row[-1], 1.0 - f))
                if f > 0.0:
                    groups.setdefault(names[rr + 1], []).append((row[-1], f))
            rows.append(row)
        for r in range(len(rows) - 1):
            for i in range(cols):
                a, b = rows[r], rows[r + 1]
                quad = (a[i], a[i + 1], b[i + 1], b[i]) if sgn > 0 else (a[i + 1], a[i], b[i], b[i + 1])
                faces.append(quad)
                mat_idx.append(1 if r == len(rows) - 2 else 0)
    ob = _mesh(f"Eye_Lids.{side}", verts, faces, col, [white, ink])
    for poly, mi in zip(ob.data.polygons, mat_idx):
        poly.material_index = mi
    for bone, pairs in groups.items():
        vg = ob.vertex_groups.new(name=bone)
        for idx, weight in pairs:
            vg.add([idx], weight, "REPLACE")
    return ob


def build(col):
    white = common.principled("Eye_Enamel", "#F6F1E6", roughness=0.30, coat_weight=1.0, coat_roughness=0.08,
                              specular_ior_level=0.5)
    ink = common.principled("Eye_Ink", spec.INK, roughness=0.42, coat_weight=0.12, coat_roughness=0.20,
                            specular_ior_level=0.35)
    objects = {}
    for side in SIDES:
        for ob in (_build_white(side, col, white), _build_pupil(side, col, ink), _build_lids(side, col, white, ink)):
            objects[ob.name] = ob
    return {"objects": objects}


# ------------------------------------------------------------------- bones ----
def add_bones(arm):
    eb = arm.data.edit_bones
    face = eb.new("face")
    face.head = Vector(spec.BODY_C)
    face.tail = face.head + Vector((0, 0, rigbase.BONE_LEN * 0.8))
    face.roll = 0.0
    face.parent = eb["cog"]
    for side in SIDES:
        m, centre, surface = eye_frame(side)
        n, u = m.col[2].copy(), m.col[1].copy()

        def bone(name, head, length, parent):
            b = eb.new(name)
            b.head = head
            b.tail = head + n * length
            b.align_roll(u)                 # local axes: X = -t (screen-left), Y = n (out of the eye), Z = u (up)
            b.parent = parent
            b.use_connect = False
            b.use_deform = True
            return b
        eye = bone(f"eye.{side}", surface, 0.012, face)
        space = bone(f"eye_space.{side}", centre, 0.010, eye)
        aim = bone(f"pupil_aim.{side}", centre, 0.0095, space)
        bone(f"pupil.{side}", centre, 0.009, aim)
        for which in ("up", "lo"):
            for k, name in enumerate(_lid_bones(which, side)):
                bone(name, centre, 0.008 - 0.0007 * k, space)


def setup_pose(arm):
    for pb in arm.pose.bones:
        if pb.name == "face" or pb.name.rsplit(".", 1)[0] in _EYE_BONE_STEMS:
            pb.rotation_mode = "XYZ"
    if "jug_eyes" not in arm:
        arm["jug_eyes"] = dict(DEFAULT_STATE)
    for k, v in DEFAULT_STATE.items():
        if k not in arm["jug_eyes"]:
            arm["jug_eyes"][k] = v
    _apply(arm)


_EYE_BONE_STEMS = {"eye", "eye_space", "pupil_aim", "pupil", "lash_up", "edge_up", "lash_lo", "edge_lo"} | \
                  {f"lid_{w}_{j}" for w in ("up", "lo") for j in range(1, N_COVER + 1)}


# -------------------------------------------------------------- pose maths ----
def _to_bone(rot_eye):
    """3x3 rotation in eye axes (x right, y up, z out) -> the same rotation in bone axes (X=-x, Y=z, Z=y)."""
    q = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))
    return q.transposed() @ rot_eye @ q


def _set(pb, rot_eye, scale_eye, loc_eye=(0.0, 0.0, 0.0)):
    """Pose a child of eye_space: world = S * [T * R * diag(scale)] * S^-1 about the ellipsoid centre."""
    pb.rotation_euler = _to_bone(rot_eye).to_euler("XYZ", pb.rotation_euler)
    pb.scale = (scale_eye[0] / SQ[0], scale_eye[2] / SQ[2], scale_eye[1] / SQ[1])
    pb.location = (-loc_eye[0], loc_eye[2], loc_eye[1])


def _smooth(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def _lid_rows(which, closure, arc, shut=0.0):
    """Angle, radius and circle size of each band of one lid: [cover 1..N, lash, edge].
    shut (0..1) is how completely the two lids together close the eye. A shut eye needs no cover at all:
    the pupil tucks under the white, the white bands sink into it, and the eye white itself is the lid,
    perfectly smooth. Only the lash line stays on top."""
    u = max(0.0, min(1.0, closure))
    grow = _smooth(u / 0.045)                       # the first few percent unfold the lid out of the rim
    th_edge = math.acos(1.0 - 2.0 * u)
    band = min(LASH_W[which] / RHO, 0.5 * th_edge)
    th_lash = th_edge - band
    step = th_lash / (N_COVER + 1)
    lift = (1.0 / math.cos(step / 2) - 1.0) + LID_LIFT + (0.006 if which == "up" else 0.0)

    def taper(th):                                   # no lift where the lid meets either rim
        return _smooth(th / 0.30) * _smooth((math.pi - th) / 0.22)
    rows = []
    for j in range(1, N_COVER + 1):
        th = th_lash * j / (N_COVER + 1)
        g = 1.0 + lift * taper(th)
        rows.append((th, g + (SUNK_G - g) * shut, 1.0))
    top = LID_LIFT + (0.006 if which == "up" else 0.0)       # the lash band is one rigid curve: no sag to allow for
    g = 1.0 + (lift + 0.004) * taper(th_lash)
    rows.append((th_lash, g + (1.0 + top * taper(th_lash) - g) * shut, 1.0))
    # the tip of the lip dips into the white; on a shut eye the two tips meet on the surface as one line
    rows.append((th_edge, 0.997 + 0.009 * shut * taper(th_edge), 1.0))
    if arc < 0.0:                                    # the other lid is drawing its bold arc on a shut eye:
        hide = _smooth(-arc / 0.15) * shut           # this lid's line ducks under the white, so one line shows
        for k in (N_COVER, N_COVER + 1):
            th, gg, _ = rows[k]
            rows[k] = (th, gg + (SUNK_G - gg) * hide, 1.0)
    a = max(0.0, min(1.0, arc))
    if a > 0.0:
        rad, width, swing = ARC[which]
        g = 1.0 + top + 0.006
        # lash band on the inner circle, edge band on the outer one: the strip keeps facing outward
        # ...and the last white band waits under the lash band, so no white strip crosses the ink
        for k, sig, gk in ((N_COVER - 1, rad - width / 2, SUNK_G), (N_COVER, rad - width / 2, g),
                           (N_COVER + 1, rad + width / 2, g)):
            th, gg, _ = rows[k]
            rows[k] = (th + (swing - th) * a, gg + (gk - gg) * a, 1.0 + (sig - 1.0) * a)
    out = []
    for k, (th, g, sig) in enumerate(rows):
        th0 = REST_STEP * (k + 1)
        out.append((th0 + (th - th0) * grow, REST_G + (g - REST_G) * grow, 1.0 + (sig - 1.0) * grow, th0))
    return out, grow


def _on_circle(x, y):
    r = math.hypot(x, y)
    return (x / r, y / r) if r > 1.0 else (x, y)


def _apply_face(arm):
    """FACE: rotate the pivot from the rest placement to the requested one."""
    st = arm["jug_eyes"]
    pb = arm.pose.bones["face"]
    delta = _face_matrix(st["face_yaw"], st["face_pitch"], st["face_tilt"]) @ \
        _face_matrix(spec.FACE_YAW, spec.FACE_PITCH).transposed()
    q = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))          # the bone's axes are X, Z, -Y of the world
    pb.rotation_euler = (q.transposed() @ delta @ q).to_euler("XYZ", pb.rotation_euler)


def _apply_gaze(arm, sides=SIDES):
    """GAZE: the pupil_aim bones, rotation only. Depends on nothing but look_x, look_y and cross."""
    st = arm["jug_eyes"]
    for side in sides:
        x, y = _on_circle(st["look_x"] + (-1.0 if side == "L" else 1.0) * CROSS * st["cross"], st["look_y"])
        rot = Matrix.Rotation(x * LOOK_YAW, 3, "Y") @ Matrix.Rotation(-y * LOOK_PITCH, 3, "X")
        pb = arm.pose.bones[f"pupil_aim.{side}"]
        pb.rotation_euler = _to_bone(rot).to_euler("XYZ", pb.rotation_euler)


def _apply_state(arm, sides=SIDES):
    """STATE: eye scale, the squash, pupil size and tuck, and every lid band. Never reads the live gaze."""
    st = arm["jug_eyes"]
    pbs = arm.pose.bones
    size = max(0.6, min(1.4, st["pupil"]))
    for side in sides:
        sc = st[f"scale_{side}"]
        pbs[f"eye.{side}"].scale = (sc, sc, sc)
        pbs[f"eye_space.{side}"].scale = (SQ[0], SQ[2], SQ[1])
        # ---- pupil: a cap rescaled so it stays on the sphere (scale, plus a shift along its own axis)
        beta = 0.5
        zc = math.cos(math.asin(min(0.999, size * math.sin(beta))))
        az = (zc - 1.0) / (math.cos(beta) - 1.0)
        shut = _smooth((st[f"upper_{side}"] + st[f"lower_{side}"] - 0.88) / 0.10)
        tuck = 1.0 + (SUNK_G - 1.0) * shut                   # a shut eye hides its pupil just under the white
        pb = pbs[f"pupil.{side}"]
        pb.location = (0.0, (1.0 - az) * RHO * (1.0 + PUPIL_LIFT) * tuck, 0.0)
        pb.scale = (size * tuck / SQ[0], az * tuck / SQ[2], size * tuck / SQ[1])
        # ---- lids
        tilt = st[f"tilt_{side}"] * TILT_MAX * (-1.0 if side == "L" else 1.0)
        arc = st[f"arc_{side}"]
        x, y = _on_circle(st["arc_x"], st["arc_y"])          # the gaze noted when the lids were last set
        for which, sgn, closure, a in (("up", 1.0, st[f"upper_{side}"], -arc), ("lo", -1.0, st[f"lower_{side}"], arc)):
            rows, grow = _lid_rows(which, closure, a, shut)
            roll = Matrix.Rotation(tilt * grow, 3, "Z")
            # a bold arc faces where the eye was looking, so it reads centred from the camera it looked at
            fx, fy = x * LOOK_YAW, y * LOOK_PITCH
            f = max(0.0, min(1.0, a)) * grow * min(1.0, ARC_FOLLOW / max(1e-6, math.hypot(fx, fy)))
            follow = Matrix.Rotation(fx * f, 3, "Y") @ Matrix.Rotation(-fy * f, 3, "X")
            for k, (name, (th, g, sig, th0)) in enumerate(zip(_lid_bones(which, side), rows)):
                swing = roll @ Matrix.Rotation(sgn * th, 3, "X")
                if k >= N_COVER - 1:
                    swing = follow @ swing
                rot = swing @ Matrix.Rotation(-sgn * th0, 3, "X")
                c = g * sig / REST_G
                off = swing @ Vector((0.0, 0.0, -g * math.sqrt(max(0.0, 1.0 - sig * sig)) * RHO))
                _set(pbs[name], rot, (c, c, c), off)


def _apply(arm):
    """Write the whole stored control state to every eye bone."""
    _apply_face(arm)
    _apply_gaze(arm)
    _apply_state(arm)


def _sides(side):
    return SIDES if side in ("both", None) else (side.upper().replace("LEFT", "L").replace("RIGHT", "R")[-1],)


def eye_bones(side="both", parts=("face", "eye", "aim", "pupil", "lids")):
    """Names of the bones the helpers drive, for layering clips.
    parts: "face" the pivot, "eye" eye.* and eye_space.*, "aim" pupil_aim.* (the gaze), "pupil" pupil.*
    (size and tuck), "lids" every lid, lash and edge bone."""
    out = ["face"] if "face" in parts else []
    for s in _sides(side):
        if "eye" in parts:
            out += [f"eye.{s}", f"eye_space.{s}"]
        if "aim" in parts:
            out += [f"pupil_aim.{s}"]
        if "pupil" in parts:
            out += [f"pupil.{s}"]
        if "lids" in parts:
            out += _lid_bones("up", s) + _lid_bones("lo", s)
    return out


GAZE_BONES = eye_bones("both", ("aim",))                     # rotation_euler only
STATE_BONES = eye_bones("both", ("eye", "pupil", "lids"))    # see CHANNELS
STATE = ("eye", "pupil", "lids")
# The channels keyed on each kind of bone. Every lid, lash and edge bone: location, rotation_euler, scale.
CHANNELS = {"face": ("rotation_euler",), "pupil_aim": ("rotation_euler",), "eye": ("scale",),
            "eye_space": ("scale",), "pupil": ("location", "scale")}
LID_CHANNELS = ("location", "rotation_euler", "scale")


def _key(arm, frame, parts, side="both"):
    """Keyframe the channels of the given parts (see eye_bones and CHANNELS)."""
    if frame is None:
        return
    for name in eye_bones(side, parts):
        pb = arm.pose.bones[name]
        for path in CHANNELS.get(name.rsplit(".", 1)[0], LID_CHANNELS):
            pb.keyframe_insert(path, frame=frame)


def get_state(arm):
    """The current control values (a plain dict copy)."""
    return {k: arm["jug_eyes"][k] for k in DEFAULT_STATE}


def _update(arm, values, frame, parts, side="both"):
    """Store control values, write the bones of the named parts and key them. Gaze and state never mix:
    parts ("aim",) touches only the pupil_aim bones, the state parts never touch them."""
    st = arm["jug_eyes"]
    for k, v in values.items():
        st[k] = float(v)
    if "face" in parts:
        _apply_face(arm)
    if "aim" in parts:
        _apply_gaze(arm)
    if set(parts) & set(STATE):
        _apply_state(arm)
    _key(arm, frame, parts, side)


def _arc_aim(arm):
    """Note the gaze: a bold arc set from now on is drawn where the pupils are looking at this moment."""
    st = arm["jug_eyes"]
    return dict(arc_x=st["look_x"], arc_y=st["look_y"])


# ----------------------------------------------------------------- helpers ----
def set_face(arm, yaw=spec.FACE_YAW, pitch=spec.FACE_PITCH, tilt=0.0, frame=None):
    """Slide the eye pair over the belly. yaw: from the front toward the character's left (radians);
    pitch: above the equator; tilt: roll of the pair about its own normal (positive lifts the left eye)."""
    _update(arm, dict(face_yaw=yaw, face_pitch=pitch, face_tilt=tilt), frame, ("face",))


def set_look(arm, x, y, cross=0.0, frame=None):
    """Gaze. x, y in -1..1: x > 0 looks toward the character's left (screen-right), y > 0 looks up.
    Values outside the unit circle are pulled back onto it. cross 0..1 turns both eyes inward.
    Writes and keys only pupil_aim.L and pupil_aim.R (rotation_euler); the same for every expression."""
    _update(arm, dict(look_x=x, look_y=y, cross=cross), frame, ("aim",))


def look_values(arm, point):
    """The (x, y) for set_look that centres the pupils in the eyes as seen from a world-space point,
    e.g. the camera position. Takes the current face placement and body pose into account."""
    st = arm["jug_eyes"]
    bpy.context.view_layer.update()
    par = arm.pose.bones["face"].parent
    moved = arm.matrix_world @ par.matrix @ par.bone.matrix_local.inverted()      # rest placement -> now
    face = _face_matrix(st["face_yaw"], st["face_pitch"], st["face_tilt"])
    centre = Vector(spec.BODY_C) + (spec.BODY_R - EQ_DEPTH) * face.col[2]
    v = face.transposed() @ (moved.inverted() @ Vector(point) - centre)           # in eye axes: x right, y up, z out
    d = Vector((v.x / AX_A, v.y / AX_B, v.z / AX_H)).normalized()                # the same direction in sphere space
    x = math.atan2(d.x, d.z) / LOOK_YAW
    y = math.asin(max(-1.0, min(1.0, d.y))) / LOOK_PITCH
    r = math.hypot(x, y)
    return (x / r, y / r) if r > 1.0 else (x, y)


def set_look_at(arm, point, cross=0.0, frame=None):
    """Gaze toward a world-space point (see look_values). Returns the (x, y) it set."""
    x, y = look_values(arm, point)
    set_look(arm, x, y, cross=cross, frame=frame)
    return x, y


def set_pupil(arm, size=1.0, frame=None):
    """Pupil size, about 0.7 (pin) to 1.3 (wide). Keys pupil.* (location, scale) and the eye / eye_space scale."""
    _update(arm, dict(pupil=size), frame, ("eye", "pupil"))


def set_lids(arm, upper=0.0, lower=0.0, side="both", tilt=0.0, frame=None, arc=0.0):
    """Lids: 0 open, 1 fully closed; any pair summing to 1 closes the eye with the lash line where they meet.
    tilt -1..1 slants the lids (positive: outer corners down, sad; negative: inner corners down, stern).
    arc bends the lash line into the bold closed-eye arc: +1 the "n" of a happy eye (use with lower=1),
    -1 the "u" of a sleeping eye (use with upper=1). The arc is drawn where the pupils look at this moment.
    Keys every state bone of the side: the lid bones, pupil.* (it tucks away when the eye shuts) and the
    eye / eye_space scale."""
    vals = _arc_aim(arm)
    for s in _sides(side):
        vals.update({f"upper_{s}": upper, f"lower_{s}": lower, f"tilt_{s}": tilt, f"arc_{s}": arc})
    _update(arm, vals, frame, STATE, side)


def set_eye_scale(arm, scale=1.0, side="both", frame=None):
    """Squash and stretch: scales a whole eye about its seat on the belly. Keep within 0.9 to 1.1.
    Keys the eye / eye_space scale."""
    _update(arm, {f"scale_{s}": scale for s in _sides(side)}, frame, ("eye",), side)


def _expression_values(arm, name, side="both"):
    e = EXPRESSIONS[name]
    vals = dict(pupil=e["pupil"], **_arc_aim(arm))
    for s in _sides(side):
        vals.update({f"upper_{s}": e["upper"], f"lower_{s}": e["lower"], f"tilt_{s}": e["tilt"],
                     f"arc_{s}": e["arc"], f"scale_{s}": e["scale"]})
    return vals


def set_expression(arm, name, frame=None):
    """One of: open, happy, asleep, sleepy, wide, sad, focus. Sets lids, pupil size and eye scale, not the gaze.
    Keys every state bone (STATE_BONES), never the gaze bones."""
    _update(arm, _expression_values(arm, name), frame, STATE)


# ------------------------------------------------------------------ motion ----
def _ease(t):
    return t * t * (3 - 2 * t)


def _blend(a, b, t, late=0.0):
    """Blend two states. The arc channels start late and finish early so the bold arc only shows on a closed lid."""
    out = dict(a)
    for k in b:
        tt = t
        if k in ("arc_L", "arc_R"):
            rising = abs(b[k]) > abs(a.get(k, 0.0))
            tt = _smooth((t - 0.55) / 0.45) if rising else _smooth(t / 0.45)
        out[k] = a.get(k, 0.0) + (b[k] - a.get(k, 0.0)) * tt
    return out


def key_expression(arm, frame, name, frames=6):
    """Eased move from the current state into an expression, keyed on every frame. Returns the end frame.
    Keys every state bone (STATE_BONES), never the gaze bones."""
    start = get_state(arm)
    target = _expression_values(arm, name)
    start = {k: start[k] for k in target}                    # the state channels only: the gaze is not ours
    if not any(abs(start[f"arc_{s}"]) > 1e-6 for s in SIDES):
        start.update(arc_x=target["arc_x"], arc_y=target["arc_y"])       # no arc yet: it forms where the eyes look now
    elif not any(abs(target[f"arc_{s}"]) > 1e-6 for s in SIDES):
        target.update(arc_x=start["arc_x"], arc_y=start["arc_y"])        # the arc leaves from where it was
    _update(arm, {}, frame, STATE)
    for i in range(1, frames + 1):
        _update(arm, _blend(start, target, _ease(i / frames)), frame + i, STATE)
    return frame + frames


BLINK = (0.0, 0.55, 1.0, 1.0, 0.86, 0.60, 0.32, 0.12, 0.0)     # close in 2 frames, hold 1, open in 5


def _blink_values(base, b):
    """The lid values b (0..1) of the way into a blink from a base state: the upper lid comes down to
    meet the lower lid, which rises a little."""
    vals = {}
    for s in SIDES:
        up, lo = base[f"upper_{s}"], base[f"lower_{s}"]
        lo_shut = max(lo, 0.13)
        vals[f"lower_{s}"] = lo + (lo_shut - lo) * b
        vals[f"upper_{s}"] = up + max(0.0, (1.0 - lo_shut) - up) * b
    return vals


def key_blink(arm, frame, strength=1.0):
    """A natural blink from the current state and back, keyed on every frame: shut in 2 frames, held for 1,
    opened over 5 with an ease. Works from any expression that is not already shut (open, sleepy, wide, sad,
    focus keep their slant, pupil size and eye scale) and ends exactly on the state it started from.
    Returns the end frame. Keys every state bone (STATE_BONES), never the gaze bones."""
    base = get_state(arm)
    for i, b in enumerate(BLINK):
        _update(arm, _blink_values(base, b * strength), frame + i, STATE)
    return frame + len(BLINK) - 1


def _look_plan(seconds=5.0, seed=1):
    """The idle-gaze plan. It depends on nothing but (seconds, seed), so a player can schedule the blinks
    apart from the gaze. Returns ({frame offset: (dx, dy) away from the home gaze},
    [frame offsets at which a blink starts], length in frames)."""
    rng = random.Random(seed)
    end = int(round(seconds * 30))
    home = (0.0, 0.0)
    if end < 24:
        return {0: home, end: home}, [], end
    # fixation plan: (start frame, target)
    plan, f, cur = [], 0, home
    while True:
        f += rng.choice((10, 14, 18, 24, 30, 38, 48))
        if f > end - 16:
            break
        big = rng.random() < 0.45
        r = rng.uniform(0.45, 0.85) if big else rng.uniform(0.12, 0.32)
        a = rng.uniform(0, 2 * math.pi)
        tgt = (max(-0.9, min(0.9, cur[0] * (0.2 if big else 0.8) + r * math.cos(a))),
               max(-0.7, min(0.7, cur[1] * (0.2 if big else 0.8) + 0.7 * r * math.sin(a))))
        plan.append((f, tgt))
        cur = tgt
    plan.append((end - 8, home))
    gaze, blinks, cur, last_blink = {}, [], home, -40
    marks = [0] + [p[0] for p in plan] + [end]
    for k, (f0, tgt) in enumerate(plan):
        shift = math.hypot(tgt[0] - cur[0], tgt[1] - cur[1])
        if f0 - last_blink > 24 and f0 + len(BLINK) + 2 < end and rng.random() < min(0.95, 0.25 + 1.1 * shift):
            blinks.append(f0 - 1)
            last_blink = f0
        gaze[f0] = cur
        gaze[f0 + 1] = (cur[0] + 0.72 * (tgt[0] - cur[0]), cur[1] + 0.72 * (tgt[1] - cur[1]))
        over = 0.04 * shift
        gaze[f0 + 2] = (tgt[0] + over * (tgt[0] - cur[0]), tgt[1] + over * (tgt[1] - cur[1]))
        gaze[f0 + 4] = tgt
        nxt = marks[k + 2]
        g = f0 + 4
        while True:                                   # micro-movements during the fixation
            g += rng.choice((7, 9, 12, 15))
            if g > nxt - 3:
                break
            gaze[g] = (tgt[0] + rng.uniform(-0.035, 0.035), tgt[1] + rng.uniform(-0.03, 0.03))
        gaze[nxt] = tgt if nxt < end else home
        cur = tgt
    gaze[0] = home
    gaze[end] = home
    return gaze, blinks, end


def look_around_blinks(seconds=5.0, seed=1):
    """Frame offsets (from the clip's first frame) at which key_look_around(seconds, seed) starts a blink.
    With key_look_around(..., blinks=False) a player fires its own blink clip at these moments."""
    return list(_look_plan(seconds, seed)[1])


def key_look_around(arm, frame, seconds=5.0, seed=1, blinks=True):
    """Idle gaze that loops: fixations of varied length, 2-frame saccades with a slight overshoot, small
    drifts while fixating, around the gaze the eyes have now. First and last frames match. Returns the end frame.
    blinks=False keys ONLY the gaze bones (pupil_aim.*, rotation_euler): a clip that can play over any
    expression. blinks=True also keys a blink (every state bone) at each offset of look_around_blinks,
    which favour the larger gaze shifts."""
    gaze, starts, length = _look_plan(seconds, seed)
    base = get_state(arm)
    for off in sorted(gaze):
        _update(arm, dict(look_x=base["look_x"] + gaze[off][0], look_y=base["look_y"] + gaze[off][1]),
                frame + off, ("aim",))
    end = frame + length
    if blinks:
        _update(arm, {}, frame, STATE)
        for b0 in starts:
            key_blink(arm, frame + b0)
        _update(arm, {}, end, STATE)
    return end
