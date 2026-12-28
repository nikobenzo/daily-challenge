"""Boots and legs of the jug: chunky moulded rubber boots on short rubber-hose legs.

OBJECTS (one mesh per side, exact mirror images across X)
    Boot_L, Boot_R    upper + rolled cuff + lining, welt, lugged sole, tread panel
    Leg_L,  Leg_R     the hose, ending in a ball around the hip pivot (the only part inside the glass)

BONES (.L shown; .R is the mirror image)
    hip.L      deform, child of cog, at the hip pivot, pointing down. Aims at the boot by itself
               (Damped Track). Do not key it.
    leg.L      deform, child of hip.L: the middle of the hose. Fully driven by constraints
               (it sits between hip and boot and turns halfway). Do not key it.
    foot.L     deform, child of root, at the ankle, pointing along the toe. THE control: move and
               turn it; it stays exactly where it is put. Axes: Y = toe direction, Z = up,
               X = to the character's right. Rotation mode YXZ (turn-out, then pitch, then roll).
    toe.L      deform, child of foot.L, on the ground under the ball of the foot, pointing along
               the toe. Rotate about its X to bend the toe (0 to about +0.44 rad).

    None of the bones is ever scaled: the hose stretches because leg.L and foot.L move apart.
    The hip, leg and foot weights along the hose are the quadratic Bernstein polynomials, so its
    centre line is a smooth Bezier curve from the hip to the cuff.
    leg_ref.L  NOT deform, child of foot.L: the rest leg as carried by the boot (head at the rest
               hip pivot, tail where the hose leaves the cuff). Target of the constraints above.

HELPERS (same conventions for both sides; angles in radians, distances in metres)
    set_foot(arm, side, dx, dy, dz, pitch, turn_out, roll, toe, frame=None)
    reset_feet(arm, frame=None)
    pivot_offset(side, pitch, turn_out, roll, pivot="toe", toe=0.0) -> (dx, dy, dz)
    key_feet(arm, frame)

The geometry is generated in "boot space": millimetres, origin on the ground under the ankle,
+z up, the toe towards -y, +x to the character's left. The left boot is built there, turned out
by spec.BOOT_TOE_OUT about the ankle axis, moved under the left hip and mirrored for the right.
Everything above the "Blender" line is plain Python (no bpy), so tools/boots_offline.py can
preview the shapes without starting Blender.
"""
import math

import bpy
from mathutils import Matrix, Vector

from .. import common, rigbase, spec

# One boot-space unit in metres. The shapes below are drawn for a boot 52 units long, so a longer
# spec.BOOT_LEN scales the whole boot and hose evenly, as long as spec.BOOT_W, BOOT_H, ANKLE_Z
# and LEG_R grow by the same factor (spec.py keeps them in step). At 52 mm one unit is 1 mm.
DESIGN_LEN = 52.0
MM = spec.BOOT_LEN / DESIGN_LEN

# ---------------------------------------------------------------- measurements ----
LEN = spec.BOOT_LEN / MM                 # 52   heel to toe
WID = spec.BOOT_W / MM                   # 30   widest part of the sole
TOP = spec.BOOT_H / MM                   # 40   ground to the top of the cuff
ANKLE = spec.ANKLE_Z / MM                # 30   ankle pivot height
HIP = spec.HIP_Z / MM                    # 49.6 hip pivot height
LEG_R = spec.LEG_R / MM                  # 6.8  hose radius
TOE_OUT = spec.BOOT_TOE_OUT

# sole outline: the convex hull of a toe circle and a heel circle
HEEL_BACK = LEN * 0.346                  # ankle axis to the back of the heel (18)
R_TOE = WID / 2.0                        # 15
R_HEEL = WID * 0.40                      # 12
Y_TOE = -(LEN - HEEL_BACK - R_TOE)       # centre of the toe circle (-19)
Y_HEEL = HEEL_BACK - R_HEEL              # centre of the heel circle (+6)

# upper: three round cones, smoothly blended. Each ball is (y, z, radius), on the centre plane.
Z_HEM = 7.2                                    # where the upper meets the welt
Z_CUFF0 = TOP - 8.0                            # top of the shaft / underside of the cuff (32)
LEDGE = 1.95                                   # how far the upper sits in from the welt's edge
_ZT, _ZH = 12.6, 10.6                          # heights of the toe and heel balls


def _ball_over(y, z, footprint):
    """A ball centred at height z whose cut at the welt line has the given radius."""
    return (y, z, math.sqrt(footprint * footprint + (z - Z_HEM) ** 2))


UP_FOOT = (_ball_over(Y_TOE, _ZT, R_TOE - LEDGE), _ball_over(Y_HEEL, _ZH, R_HEEL - LEDGE))   # toe to heel
UP_SHAFT = ((4.4, 12.0, 9.0), (0.0, Z_CUFF0 + 0.7, 9.85))                                    # ankle to cuff
UP_INSTEP = ((-9.0, 13.4, 10.2), (-1.2, 23.6, 8.9))                                          # toe top to shaft front
UP_BLEND = 7.5                                 # fillet size where the cones meet

# cuff and lining
R_OPEN = LEG_R + 1.6                     # opening radius: the hose has 1.6 mm of slack
R_CUFF = 12.4                            # fattest radius of the rolled cuff
Z_LINING = 27.0                          # floor of the opening, hidden by the hose

# welt and sole
RHO_F = 0.35                             # lug faces sit this far inside the welt
Z_LUG_TOP = 4.2                          # top of the sole wall, under the groove
H_BASE = 2.2                             # lug height: the sole between the lugs is this far up
H_ARCH = 3.1                             # the arch between forefoot and heel is higher still
LUG_D = 4.0                              # how far a lug reaches in from the edge
N_LUGS = 22                              # lugs around the outline, before the arch ones are removed
LUG_FACE = 3.5                           # length of a lug face along the edge
LUG_C = 0.28                             # chamfer on the lug edges
LUG_DRAFT = 0.30                         # draft of the lug side walls
LUG_B = 0.42                             # chamfer along the bottom edge of the sole
ARCH_Y = (-4.0, 4.5)                     # lugs centred in this y range are left out (the arch)

# tread panel (the recessed middle of the sole with its bars)
Z_PAN = 2.75
Z_PAN_ARCH = 3.5
PAN_RHO = RHO_F + LUG_D + 0.55           # the panel edge hides above the channel around the lugs
BAR_DW, BAR_CB = 0.38, 0.26              # bar wall draft and top chamfer
BARS_FORE = (-26.6, -5.6, 5, 1.25)       # y from, y to, count, gap
BARS_HEEL = (5.0, 11.8, 2, 1.0)
BOW_FORE, BOW_HEEL = 1.7, 0.8            # how much the bars curve

# leg
Z_EXIT = 37.5                            # below this the hose is rigid with the boot
Z_LEG_END = 27.6                         # bottom end of the hose, inside the boot
LEG_BLEND = HIP - Z_EXIT                 # 12.06: the part of the hose that bends and stretches
AIM_FRAC = 0.75                          # hip aims at this point along leg_ref (a quarter above the cuff exit)
MID_FRAC = 2.0 / 3.0                     # leg.L sits at 0.75 * (this point of leg_ref) + 0.25 * hip

# toe bend
TOE_PIVOT = (0.0, -15.0, 0.0)            # head of the toe bone: on the ground, so a bent toe pad stays flat
# Fan centre (y, z) and the angles where the toe weight is 1 and 0. The fan is placed so that the
# whole sole in front of the pivot is rigid with the toe (the pad stays flat and never dips through
# the floor) and the sole flexes over the 9 mm behind it.
TOE_FAN = (-7.45, -9.0, 50.0, 100.0)
TOE_Z_FADE = (27.0, 32.0)                # nothing above this follows the toe: the cuff stays round

# ground contact points for pivot_offset (boot space, mm): the front edge of the toe pad, the toe
# bone's pivot, the back edge of the heel, and the ankle itself
PIVOTS = {"toe": (0.0, -(LEN - HEEL_BACK) + RHO_F + LUG_B, 0.0), "ball": TOE_PIVOT,
          "heel": (0.0, HEEL_BACK - RHO_F - LUG_B, 0.0), "ankle": (0.0, 0.0, ANKLE)}

# mesh density
NU = 48                                  # columns around the upper, cuff and welt
MU = 20                                  # rows from the welt to the cuff
NL = 24                                  # columns around the hose
NB = 14                                  # rings along the part of the hose that bends
NP_HALF = 4                              # panel strips across half the sole

# Matte rubber: a broad soft highlight, and a thin warm sheen that lifts the edges without
# washing out the red.
RUBBER = dict(roughness=0.52, specular_ior_level=0.42, sheen_weight=0.03, sheen_roughness=0.5,
              sheen_tint=(1.0, 0.5, 0.4, 1.0))
# Under the studio lights plain vermilion lifts to salmon; this much of it lands on the red of the art.
RUBBER_DEPTH = 0.6


# ------------------------------------------------------------------- small maths ----
def _smooth(t):
    t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
    return t * t * (3.0 - 2.0 * t)


def _ramp(x, a, b):
    """0 at a, 1 at b, smooth in between (a may be greater than b)."""
    return _smooth((x - a) / (b - a))


def _sd_round_cone(px, py, pz, a, b):
    """Signed distance to the hull of two balls a, b = (y, z, r) lying in the x = 0 plane."""
    ay, az, r1 = a
    by, bz, r2 = b
    bay, baz = by - ay, bz - az
    l2 = bay * bay + baz * baz
    rr = r1 - r2
    a2 = l2 - rr * rr
    il2 = 1.0 / l2
    pax, pay, paz = px, py - ay, pz - az
    y = pay * bay + paz * baz
    z = y - l2
    qx, qy, qz = pax * l2, pay * l2 - bay * y, paz * l2 - baz * y
    x2 = qx * qx + qy * qy + qz * qz
    y2 = y * y * l2
    z2 = z * z * l2
    k = math.copysign(1.0, rr) * rr * rr * x2
    if math.copysign(1.0, z) * a2 * z2 > k:
        return math.sqrt(x2 + z2) * il2 - r2
    if math.copysign(1.0, y) * a2 * y2 < k:
        return math.sqrt(x2 + y2) * il2 - r1
    return (math.sqrt(x2 * a2 * il2) + y * rr) * il2 - r1


def _smin(a, b, k):
    h = max(k - abs(a - b), 0.0) / k
    return min(a, b) - h * h * h * k / 6.0


def upper_sdf(x, y, z):
    """The boot's upper as a signed distance field: foot, shaft and instep, filleted into each other."""
    d = _smin(_sd_round_cone(x, y, z, *UP_FOOT), _sd_round_cone(x, y, z, *UP_SHAFT), UP_BLEND)
    return _smin(d, _sd_round_cone(x, y, z, *UP_INSTEP), UP_BLEND)


def _hit(ox, oy, oz, dx, dy, dz, far=60.0):
    """Distance along a ray from a point inside the upper to its surface."""
    lo, hi = 0.0, far
    for _ in range(30):
        mid = 0.5 * (lo + hi)
        if upper_sdf(ox + dx * mid, oy + dy * mid, oz + dz * mid) < 0.0:
            lo = mid
        else:
            hi = mid
    return 0.5 * (lo + hi)


def _interp(xs, ys, x):
    """Piecewise linear interpolation; xs increasing."""
    if x <= xs[0]:
        return ys[0]
    if x >= xs[-1]:
        return ys[-1]
    lo, hi = 0, len(xs) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if xs[mid] <= x:
            lo = mid
        else:
            hi = mid
    t = (x - xs[lo]) / (xs[hi] - xs[lo]) if xs[hi] > xs[lo] else 0.0
    return ys[lo] + (ys[hi] - ys[lo]) * t


# ----------------------------------------------------------------------- outline ----
class Outline:
    """The sole outline, by arc length s from the toe tip, over the +x side to the heel and back
    (anticlockwise seen from above). Offsetting it inwards by rho gives the same shape, smaller."""

    def __init__(self):
        d = Y_HEEL - Y_TOE
        self.psi = math.acos(-(R_TOE - R_HEEL) / d)
        self.a_toe = R_TOE * self.psi
        self.flank = math.sqrt(d * d - (R_TOE - R_HEEL) ** 2)
        self.a_heel = R_HEEL * (math.pi - self.psi)
        self.half = self.a_toe + self.flank + self.a_heel
        self.length = 2.0 * self.half

    def frame(self, s):
        """(x, y, nx, ny): the point at arc length s and the outward normal there."""
        s = s % self.length
        mirror = s > self.half
        if mirror:
            s = self.length - s
        if s <= self.a_toe:
            a = s / R_TOE
            nx, ny = math.sin(a), -math.cos(a)
            x, y = R_TOE * nx, Y_TOE + R_TOE * ny
        elif s <= self.a_toe + self.flank:
            nx, ny = math.sin(self.psi), -math.cos(self.psi)
            t = s - self.a_toe
            x = R_TOE * nx + t * math.cos(self.psi)
            y = Y_TOE + R_TOE * ny + t * math.sin(self.psi)
        else:
            a = self.psi + (s - self.a_toe - self.flank) / R_HEEL
            nx, ny = math.sin(a), -math.cos(a)
            x, y = R_HEEL * nx, Y_HEEL + R_HEEL * ny
        return (-x, y, -nx, ny) if mirror else (x, y, nx, ny)

    def point(self, s, rho, z):
        x, y, nx, ny = self.frame(s)
        return (x - rho * nx, y - rho * ny, z)

    def project(self, x, y):
        """(s, rho) of a point with x >= 0: arc length of the nearest outline point, and the inset."""
        a = math.atan2(x, -(y - Y_TOE))
        if a <= self.psi:
            return R_TOE * a, R_TOE - math.hypot(x, y - Y_TOE)
        a = math.atan2(x, -(y - Y_HEEL))
        if a >= self.psi:
            return self.a_toe + self.flank + R_HEEL * (a - self.psi), R_HEEL - math.hypot(x, y - Y_HEEL)
        nx, ny = math.sin(self.psi), -math.cos(self.psi)
        px, py = x - R_TOE * nx, y - (Y_TOE + R_TOE * ny)
        return self.a_toe + px * math.cos(self.psi) + py * math.sin(self.psi), -(px * nx + py * ny)

    def half_width(self, y, rho):
        """Half the width (along x) at height y of the outline inset by rho; 0 outside it."""
        rt, rh = R_TOE - rho, R_HEEL - rho
        c = math.cos(self.psi)
        y0, y1 = Y_TOE - rt * c, Y_HEEL - rh * c          # where the straight flank starts and ends
        if y <= y0:
            d = rt * rt - (y - Y_TOE) ** 2
            return math.sqrt(d) if d > 0.0 else 0.0
        if y >= y1:
            d = rh * rh - (y - Y_HEEL) ** 2
            return math.sqrt(d) if d > 0.0 else 0.0
        s = math.sin(self.psi)
        return rt * s + (rh * s - rt * s) * (y - y0) / (y1 - y0)


# ------------------------------------------------------------------ mesh builder ----
class Mesh:
    """Vertices (mm, boot space), quads/triangles, and a tag per vertex saying which shell it is in."""

    def __init__(self):
        self.verts = []
        self.faces = []
        self.tags = []

    def add_grid(self, rows, tag, closed=True, flip=False):
        """rows[k][j]: row k of a sheet, column j. Columns run anticlockwise seen from above and
        rows run "down the outside", which makes the faces look outwards. Returns vertex indices."""
        base = len(self.verts)
        nk, nj = len(rows), len(rows[0])
        for row in rows:
            self.verts.extend(row)
            self.tags.extend([tag] * nj)
        idx = [[base + k * nj + j for j in range(nj)] for k in range(nk)]
        for k in range(nk - 1):
            for j in range(nj if closed else nj - 1):
                j2 = (j + 1) % nj
                f = (idx[k][j], idx[k + 1][j], idx[k + 1][j2], idx[k][j2])
                self.faces.append(f[::-1] if flip else f)
        return idx

    def add_fan(self, centre, ring, tag, up=True):
        c = len(self.verts)
        self.verts.append(centre)
        self.tags.append(tag)
        n = len(ring)
        for j in range(n):
            a, b = ring[j], ring[(j + 1) % n]
            self.faces.append((c, a, b) if up else (c, b, a))
        return c

    def triangles(self):
        return sum(len(f) - 2 for f in self.faces)


def _mirror_columns(half):
    """Columns 0..n of the +x half (first and last on the centre line) -> the full ring."""
    full = list(half)
    for p in reversed(half[1:-1]):
        full.append((-p[0], p[1], p[2]))
    return full


# ------------------------------------------------------- upper, cuff, lining, welt ----
def _cuff_profile(r_shaft):
    """(r, z) rows of the rolled cuff, in the order "down the outside": from the lining floor up the
    opening, over the roll, down the outer face, round the bottom edge and into the fillet on the shaft."""
    r_out = R_CUFF - 0.04
    rc = 0.5 * (r_out + R_OPEN)                                # centre of the roll: a half-round top
    a = r_out - rc
    b = min(a, 2.0)
    zc = TOP - b
    rows = [(R_OPEN + 0.02, Z_LINING), (R_OPEN, zc - 1.5)]
    for deg in (180, 150, 120, 90, 60, 30, 0):
        t = math.radians(deg)
        rows.append((rc + a * math.cos(t), zc + b * math.sin(t)))
    low = Z_CUFF0 + 1.0                                        # underside of the band
    rows += [(R_CUFF, zc - 1.2), (R_CUFF, zc - 2.5), (R_CUFF - 0.1, low + 1.9), (R_CUFF - 0.42, low + 1.0),
             (R_CUFF - 0.95, low + 0.38), (R_CUFF - 1.6, low + 0.05), (r_shaft + 0.36, low - 0.08),
             (r_shaft + 0.11, low - 0.3), (r_shaft + 0.02, low - 0.62)]
    return rows


WELT_ROWS = [        # (inset from the outline, z): ledge, rounded bead, underside into the groove
    (0.92, Z_HEM - 0.08), (0.45, Z_HEM - 0.22), (0.13, Z_HEM - 0.57), (0.0, Z_HEM - 1.05),
    (0.0, Z_HEM - 1.5), (0.13, Z_HEM - 1.92), (0.47, Z_HEM - 2.2), (0.95, Z_HEM - 2.34), (1.6, Z_HEM - 2.38),
]


def _upper_columns(outline):
    """Azimuths (about the ankle axis, 0 = toe, pi/2 = +x) of the columns of the +x half.
    Spaced halfway between even angles (good on the cuff) and even steps along the welt."""
    n = 240
    phis = [math.pi * i / n for i in range(n + 1)]
    pts = []
    for phi in phis:
        dx, dy = math.sin(phi), -math.cos(phi)
        r = _hit(0.0, 0.0, Z_HEM, dx, dy, 0.0)
        pts.append((dx * r, dy * r))
    arc = [0.0]
    for i in range(n):
        arc.append(arc[-1] + math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1]))
    lam = 0.55
    u = [(1.0 - lam) * phis[i] / math.pi + lam * arc[i] / arc[-1] for i in range(n + 1)]
    half = NU // 2
    return [_interp(u, phis, j / half) for j in range(half + 1)]


def _trace_column(phi):
    """Points of the upper along one column, from the welt (row 0) to the top of the shaft."""
    dx, dy = math.sin(phi), -math.cos(phi)
    r_top = _hit(0.0, 0.0, Z_CUFF0, dx, dy, 0.0)
    th_top = math.atan2(Z_CUFF0 - Z_HEM, r_top)
    n = 120
    ths = [th_top * i / n for i in range(n + 1)]

    def at(th):
        c, s = math.cos(th), math.sin(th)
        r = _hit(0.0, 0.0, Z_HEM, dx * c, dy * c, s)
        return (dx * c * r, dy * c * r, Z_HEM + s * r)

    pts = [at(th) for th in ths]
    pts[-1] = (dx * r_top, dy * r_top, Z_CUFF0)
    seg = [math.dist(pts[i], pts[i + 1]) for i in range(n)]
    arc = [0.0]
    for d in seg:
        arc.append(arc[-1] + d)
    # extra rows where the profile turns: every radian of turning counts as 5 mm of length
    turn = [0.0] * (n + 1)
    for i in range(1, n):
        v1 = [pts[i][k] - pts[i - 1][k] for k in range(3)]
        v2 = [pts[i + 1][k] - pts[i][k] for k in range(3)]
        l1, l2 = math.hypot(*v1), math.hypot(*v2)
        if l1 > 1e-9 and l2 > 1e-9:
            turn[i] = math.acos(max(-1.0, min(1.0, sum(v1[k] * v2[k] for k in range(3)) / (l1 * l2))))
    q = [0.0]
    for i in range(n):
        q.append(q[-1] + seg[i] + 5.0 * 0.5 * (turn[i] + turn[i + 1]))
    q1 = _interp(arc, q, 0.40)                        # a tight row just above the welt
    q2 = _interp(arc, q, arc[-1] - 0.55)              # and one just under the cuff
    out = [pts[0]]
    for i in range(1, MU):
        qi = q1 + (q2 - q1) * (i - 1) / (MU - 2)
        out.append(at(_interp(q, ths, qi)))
    out.append(pts[-1])
    return out, r_top


def _shell_upper(mesh, outline):
    phis = _upper_columns(outline)
    cols = [_trace_column(phi) for phi in phis]
    rows = []
    # lining and cuff (rings about the ankle axis)
    r_shaft = sum(c[1] for c in cols) / len(cols)
    for r, z in _cuff_profile(r_shaft):
        rows.append(_mirror_columns([(math.sin(phi) * r, -math.cos(phi) * r, z) for phi in phis]))
    # upper, from the top of the shaft down to the welt
    for i in range(MU, -1, -1):
        rows.append(_mirror_columns([c[0][i] for c in cols]))
    # welt: follows the sole outline
    hem = [outline.project(c[0][0][0], c[0][0][1]) for c in cols]
    hem[0] = (0.0, hem[0][1])
    hem[-1] = (outline.half, hem[-1][1])
    rows.append(_mirror_columns([outline.point(s, rho - 0.42, Z_HEM - 0.02) for s, rho in hem]))
    for rho, z in WELT_ROWS:
        rows.append(_mirror_columns([outline.point(s, rho, z) for s, _ in hem]))
    idx = mesh.add_grid(rows, "upper")
    mesh.add_fan((0.0, 0.0, Z_LINING), idx[0], "upper", up=True)
    return dict(hem_rho=[h[1] for h in hem], r_shaft=r_shaft)


# ------------------------------------------------------------------- lugged sole ----
def _lug_rows(kind, h):
    """(inset, z) down one column of the sole wall and across the bottom. kind: L = lug,
    W = top of a lug's side wall (the lug profile, inset by the chamfer), N = between lugs."""
    f, d, b, c = RHO_F, LUG_D, LUG_B, LUG_C
    head = [(f + 0.85, Z_LUG_TOP + 0.95), (f + 0.25, Z_LUG_TOP + 0.25), (f, Z_LUG_TOP - 0.02), (f, h + 0.30)]
    tail = [(f + d + 1.1, h), (f + d + 1.5, h + 1.0)]
    if kind == "L":
        mid = [(f, h - 0.1), (f, b), (f + b, 0.0), (f + d - b, 0.0), (f + d, b), (f + d + 0.25, h - 0.1)]
    elif kind == "W":
        k = 0.41 * c
        mid = [(f + 0.04, h), (f + c, b + k), (f + b + k, c), (f + d - b - k, c), (f + d - c, b + k), (f + d + 0.2, h)]
    else:
        mid = [(f + 0.30, h), (f + 1.0, h), (f + 1.5, h), (f + d - 0.9, h), (f + d - 0.4, h), (f + d + 0.2, h)]
    return head + mid + tail


def lug_centres(outline):
    """Arc lengths of the lugs that exist (the arch ones are left out)."""
    per = outline.length / N_LUGS
    out = []
    for k in range(N_LUGS):
        x, y, nx, ny = outline.frame(k * per)
        if ARCH_Y[0] < y < ARCH_Y[1] and abs(nx) > 0.9:
            continue
        out.append(k * per)
    return out


def _shell_lugs(mesh, outline):
    per = outline.length / N_LUGS
    centres = lug_centres(outline)
    a = LUG_FACE / 2.0
    columns = []                                         # (s, kind, h)
    for i, s0 in enumerate(centres):
        gap_before = (s0 - centres[i - 1]) % outline.length
        gap_after = (centres[(i + 1) % len(centres)] - s0) % outline.length
        h0 = H_ARCH if gap_before > 1.5 * per else H_BASE
        h1 = H_ARCH if gap_after > 1.5 * per else H_BASE
        columns += [(s0 - a - LUG_C - LUG_DRAFT, "N", h0), (s0 - a - LUG_C, "W", H_BASE), (s0 - a, "L", H_BASE),
                    (s0 + a, "L", H_BASE), (s0 + a + LUG_C, "W", H_BASE), (s0 + a + LUG_C + LUG_DRAFT, "N", h1)]
    profiles = [_lug_rows(kind, h) for _, kind, h in columns]
    rows = [[outline.point(columns[j][0], profiles[j][k][0], profiles[j][k][1]) for j in range(len(columns))]
            for k in range(len(profiles[0]))]
    mesh.add_grid(rows, "lugs")


def _bar_rows():
    """(y, z of a bar top, z of the panel beside it, bow) for every row of the tread panel."""
    out = Outline()
    y_a = Y_TOE - (R_TOE - PAN_RHO)
    y_b = Y_HEEL + (R_HEEL - PAN_RHO)
    rows = [(y_a, Z_PAN, Z_PAN)]

    def bars(y0, y1, count, gap):
        w = (y1 - y0 - gap * (count - 1)) / count
        for i in range(count):
            a = y0 + i * (w + gap)
            b = a + w
            rows.extend([(a, Z_PAN, Z_PAN), (a + BAR_DW, BAR_CB, Z_PAN), (a + BAR_DW + BAR_CB, 0.0, Z_PAN),
                         (b - BAR_DW - BAR_CB, 0.0, Z_PAN), (b - BAR_DW, BAR_CB, Z_PAN), (b, Z_PAN, Z_PAN)])

    bars(*BARS_FORE)
    centres = lug_centres(out)
    per = out.length / N_LUGS
    edge = LUG_FACE / 2.0 + LUG_C
    arch = [out.frame(s)[1] for s in centres if 0 < s < out.half]
    front = max(y for y in arch if y < ARCH_Y[0]) + edge          # where the arch starts and ends
    back = min(y for y in arch if y > ARCH_Y[1]) - edge
    rows += [(front - 0.1, Z_PAN, Z_PAN), (front + LUG_DRAFT + 0.1, Z_PAN_ARCH, Z_PAN_ARCH),
             (back - LUG_DRAFT - 0.1, Z_PAN_ARCH, Z_PAN_ARCH), (back + 0.1, Z_PAN, Z_PAN)]
    bars(*BARS_HEEL)
    rows.append((y_b, Z_PAN, Z_PAN))
    return rows


def _shell_panel(mesh, outline):
    fore0, fore1 = BARS_FORE[0], BARS_FORE[1]
    heel0, heel1 = BARS_HEEL[0], BARS_HEEL[1]
    grid = []
    for y, z_bar, z_base in _bar_rows():
        w = max(outline.half_width(y, PAN_RHO), 1.3)
        e1, e2 = min(1.0, 0.30 * w), min(1.45, 0.42 * w)
        bow = (-BOW_FORE * _ramp(y, fore0 - 2.0, fore0 + 1.0) * _ramp(y, fore1 + 1.4, fore1 - 0.8)
               + BOW_HEEL * _ramp(y, heel0 - 1.2, heel0 + 0.3) * _ramp(y, heel1 + 1.2, heel1 - 0.3))
        xs = [0.0] + [(w - e2) * (i + 1) / (NP_HALF - 2) for i in range(NP_HALF - 2)] + [w - e1, w]
        zs = [z_bar] * (NP_HALF - 1) + [z_base, z_base]
        half = [(x, y + bow * (1.0 - (x / w) ** 2), z) for x, z in zip(xs, zs)]
        grid.append([(-p[0], p[1], p[2]) for p in reversed(half[1:])] + half)
    # rows run from toe to heel and columns from -x to +x, which makes the faces look down
    mesh.add_grid(grid, "panel", closed=False)


# --------------------------------------------------------------------------- leg ----
def _leg_mesh():
    mesh = Mesh()
    zs = [Z_LEG_END, 0.5 * (Z_LEG_END + Z_EXIT), Z_EXIT]
    zs += [Z_EXIT + LEG_BLEND * (i + 1) / NB for i in range(NB)]
    rings = [(LEG_R, z) for z in zs]
    for deg in (20, 40, 58, 74):                       # the ball around the hip pivot
        t = math.radians(deg)
        rings.append((LEG_R * math.cos(t), HIP + LEG_R * math.sin(t)))
    rows = [[(r * math.sin(2 * math.pi * j / NL), -r * math.cos(2 * math.pi * j / NL), z) for j in range(NL)]
            for r, z in reversed(rings)]               # top to bottom: "down the outside"
    idx = mesh.add_grid(rows, "leg")
    mesh.add_fan((0.0, 0.0, HIP + LEG_R), idx[0], "leg", up=True)
    return mesh


def leg_weights(z):
    """(hip, leg, foot) weights of a hose vertex at rest height z (mm): quadratic blend along the
    part that bends, rigid with the boot below the cuff exit and with the hip in the ball."""
    if z <= Z_EXIT:
        return 0.0, 0.0, 1.0
    if z >= HIP:
        return 1.0, 0.0, 0.0
    t = (z - Z_EXIT) / LEG_BLEND
    return t * t, 2.0 * t * (1.0 - t), (1.0 - t) * (1.0 - t)


def toe_weight(p):
    """How much a boot vertex (mm, boot space) follows the toe bone: a fan around a point under the
    ball of the foot, so the front pad of the sole is rigid, the bend spreads over the toe box and
    nothing reaches the shaft or the cuff."""
    cy, cz, a1, a0 = TOE_FAN
    ang = math.degrees(math.atan2(p[2] - cz, cy - p[1]))
    w = _smooth((a0 - ang) / (a0 - a1))
    return w * (1.0 - _ramp(p[2], TOE_Z_FADE[0], TOE_Z_FADE[1]))


# ---------------------------------------------------------------- design meshes ----
_CACHE = {}


def design_meshes():
    """{"boot": Mesh, "leg": Mesh, "info": {...}} for the left side in boot space (mm). Cached."""
    if not _CACHE:
        outline = Outline()
        boot = Mesh()
        info = _shell_upper(boot, outline)
        _shell_lugs(boot, outline)
        _shell_panel(boot, outline)
        _CACHE.update(boot=boot, leg=_leg_mesh(), info=info)
    return _CACHE


def weighted_normals(verts, faces, power=2.0):
    """Vertex normals in which big flat faces win over the chamfers around them, so that pads and
    lug faces shade flat and the chamfers carry the highlight."""
    acc = [[0.0, 0.0, 0.0] for _ in verts]
    for f in faces:
        nx = ny = nz = 0.0
        for i in range(len(f)):                         # Newell's method: area-weighted face normal
            a, b = verts[f[i]], verts[f[(i + 1) % len(f)]]
            nx += (a[1] - b[1]) * (a[2] + b[2])
            ny += (a[2] - b[2]) * (a[0] + b[0])
            nz += (a[0] - b[0]) * (a[1] + b[1])
        area = 0.5 * math.sqrt(nx * nx + ny * ny + nz * nz)
        if area < 1e-12:
            continue
        w = area ** (power - 1.0)                       # (nx, ny, nz) already carries one power of area
        for i in f:
            acc[i][0] += nx * w
            acc[i][1] += ny * w
            acc[i][2] += nz * w
    out = []
    for n in acc:
        length = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
        out.append((n[0] / length, n[1] / length, n[2] / length) if length > 1e-20 else (0.0, 0.0, 1.0))
    return out


def to_world(p, side="L"):
    """Boot space (mm) -> character space (m): turn out about the ankle axis, move under the hip, mirror."""
    c, s = math.cos(TOE_OUT), math.sin(TOE_OUT)
    x = (p[0] * c - p[1] * s) * MM + spec.HIP_X
    y = (p[0] * s + p[1] * c) * MM
    return (x if side == "L" else -x, y, p[2] * MM)


# =========================================================================== Blender ====
def _sign(side):
    return 1.0 if side == "L" else -1.0


def _make_object(name, mesh, side, col, mat):
    verts = [to_world(p, side) for p in mesh.verts]
    faces = mesh.faces if side == "L" else [f[::-1] for f in mesh.faces]
    ob = common.mesh_object(name, verts, faces, col, smooth=True)
    common.assign(ob, mat)
    return ob


def _flat_shading_normals(ob, mesh):
    """Custom normals: Blender's own everywhere, except on the sole where flat faces must win."""
    me = ob.data
    verts = [tuple(v.co) for v in me.vertices]
    faces = [tuple(p.vertices) for p in me.polygons]
    hard = weighted_normals(verts, faces)
    normals = [hard[i] if mesh.tags[i] in ("lugs", "panel") else tuple(v.normal) for i, v in enumerate(me.vertices)]
    me.normals_split_custom_set_from_vertices(normals)


def _weights(ob, groups):
    """groups: {bone name: {vertex index: weight}}; zero weights are left out."""
    for g in list(ob.vertex_groups):
        ob.vertex_groups.remove(g)
    for name, table in groups.items():
        vg = ob.vertex_groups.new(name=name)
        by_weight = {}
        for i, w in table.items():
            if w > 1e-5:
                by_weight.setdefault(round(w, 5), []).append(i)
        for w, ids in by_weight.items():
            vg.add(ids, w, "REPLACE")


def build(col):
    d = design_meshes()
    red = spec.hex_to_linear(spec.VERMILION)
    mat = common.principled("Boot_Rubber", (red[0] * RUBBER_DEPTH, red[1] * RUBBER_DEPTH, red[2] * RUBBER_DEPTH, 1.0),
                            **RUBBER)
    objects = {}
    for side in ("L", "R"):
        boot = _make_object(f"Boot_{side}", d["boot"], side, col, mat)
        _flat_shading_normals(boot, d["boot"])
        foot, toe = {}, {}
        for i, p in enumerate(d["boot"].verts):
            w = round(toe_weight(p), 4)
            toe[i], foot[i] = w, 1.0 - w
        _weights(boot, {f"foot.{side}": foot, f"toe.{side}": toe})

        leg = _make_object(f"Leg_{side}", d["leg"], side, col, mat)
        hip, mid, foot = {}, {}, {}
        for i, p in enumerate(d["leg"].verts):
            a, b, _ = leg_weights(p[2])
            a, b = round(a, 4), round(b, 4)
            hip[i], mid[i], foot[i] = a, b, 1.0 - a - b
        _weights(leg, {f"hip.{side}": hip, f"leg.{side}": mid, f"foot.{side}": foot})
        objects[boot.name] = boot
        objects[leg.name] = leg
    return {"objects": objects}


def _toe_dir(side):
    s = _sign(side)
    return Vector((s * math.sin(TOE_OUT), -math.cos(TOE_OUT), 0.0))


def add_bones(arm):
    eb = arm.data.edit_bones
    up = Vector((0.0, 0.0, 1.0))
    back = Vector((0.0, 1.0, 0.0))
    for side in ("L", "R"):
        s = _sign(side)
        hip_p = Vector((s * spec.HIP_X, 0.0, spec.HIP_Z))
        exit_p = Vector((s * spec.HIP_X, 0.0, Z_EXIT * MM))
        mid_p = (hip_p + exit_p) / 2.0
        ankle = Vector((s * spec.HIP_X, 0.0, spec.ANKLE_Z))
        fwd = _toe_dir(side)

        # the three leg bones point straight down and share one roll, so their rotations compare directly
        hip = eb.new(f"hip.{side}")
        hip.head, hip.tail, hip.parent = hip_p, mid_p, eb["cog"]
        leg = eb.new(f"leg.{side}")
        leg.head, leg.tail, leg.parent = mid_p, exit_p, hip
        foot = eb.new(f"foot.{side}")
        foot.head, foot.tail, foot.parent = ankle, ankle + fwd * 0.026, eb["root"]
        toe = eb.new(f"toe.{side}")
        pivot = Vector(to_world(TOE_PIVOT, side))
        toe.head, toe.tail, toe.parent = pivot, pivot + fwd * 0.018, foot
        ref = eb.new(f"leg_ref.{side}")
        ref.head, ref.tail, ref.parent, ref.use_deform = hip_p, exit_p, foot, False
        for b in (hip, leg, ref):
            b.align_roll(back)
            b.use_connect = False
        for b in (foot, toe):
            b.align_roll(up)
            b.use_connect = False


def setup_pose(arm):
    pb = arm.pose.bones
    for side in ("L", "R"):
        hip, leg, foot, toe, ref = (pb[f"{n}.{side}"] for n in ("hip", "leg", "foot", "toe", "leg_ref"))
        foot.rotation_mode = "YXZ"                 # turn-out (Z) outermost, then pitch (X), then roll (Y)
        toe.rotation_mode = "XYZ"
        toe.lock_location = (True, True, True)
        ref.lock_location = (True, True, True)
        ref.lock_rotation = (True, True, True)

        c = hip.constraints.new("DAMPED_TRACK")
        c.name = "Aim at boot"
        c.target, c.subtarget, c.head_tail, c.track_axis = arm, ref.name, AIM_FRAC, "TRACK_Y"

        c = leg.constraints.new("COPY_LOCATION")
        c.name = "Toward boot"
        c.target, c.subtarget, c.head_tail = arm, ref.name, MID_FRAC
        c = leg.constraints.new("COPY_LOCATION")
        c.name = "Quarter back to hip"
        c.target, c.subtarget, c.influence = arm, hip.name, 0.25
        c = leg.constraints.new("COPY_ROTATION")
        c.name = "Halfway to boot"
        c.target, c.subtarget, c.influence = arm, ref.name, 0.5


# ------------------------------------------------------------------------ helpers ----
def _key(pb, frame, loc=True, rot=True):
    if frame is None:
        return
    if loc:
        pb.keyframe_insert("location", frame=frame)
    if rot:
        pb.keyframe_insert("rotation_euler", frame=frame)


def _foot_rotation(side, pitch, turn_out, roll):
    """Rotation of the foot in the foot bone's own axes (X right, Y toe, Z up)."""
    s = _sign(side)
    return (Matrix.Rotation(s * turn_out, 3, "Z") @ Matrix.Rotation(pitch, 3, "X") @ Matrix.Rotation(s * roll, 3, "Y"))


def set_foot(arm, side, dx=0.0, dy=0.0, dz=0.0, pitch=0.0, turn_out=0.0, roll=0.0, toe=0.0, frame=None):
    """Pose one foot. side: "L" or "R". The conventions are the same for both sides.

    dx, dy, dz   displacement of the ankle from its rest position along the character's axes, in
                 metres (+x = the character's left, -y = forward, +z = up).
    pitch        > 0 lifts the toe (rotation about the ankle).
    turn_out     > 0 turns the toe further away from the midline.
    roll         > 0 tilts the sole to face outward.
    toe          > 0 bends the toe up at the ball of the foot (about 0.45 is the designed maximum).
    frame        if given, keyframes foot and toe at that frame.
    Angles in radians. The rotations combine as turn-out, then pitch, then roll."""
    foot = arm.pose.bones[f"foot.{side}"]
    toe_b = arm.pose.bones[f"toe.{side}"]
    rest = arm.data.bones[foot.name].matrix_local.to_3x3()
    foot.location = rest.transposed() @ Vector((dx, dy, dz))
    foot.rotation_mode = "YXZ"
    foot.rotation_euler = _foot_rotation(side, pitch, turn_out, roll).to_euler("YXZ")
    toe_b.rotation_mode = "XYZ"
    toe_b.rotation_euler = (toe, 0.0, 0.0)
    _key(foot, frame)
    _key(toe_b, frame, loc=False)


def pivot_offset(side, pitch=0.0, turn_out=0.0, roll=0.0, pivot="toe", toe=0.0):
    """(dx, dy, dz) to pass to set_foot so that the foot turns about a point on the sole instead of
    the ankle: "toe" (the front edge of the toe pad), "ball" (where the toe bends) or "heel" (the
    back edge of the heel). That point then stays where it is in the rest pose; add your own
    displacement on top. Pass the same `toe` bend you give set_foot: the "toe" point rides on the
    toe bone. Typical uses:
      heel strike     pitch = +a, pivot="heel"
      heel lifting    pitch = -a, toe = +a (a up to 0.44), pivot="ball": the toe pad stays flat
      pushing off     pitch = -a, toe = 0.44, pivot="toe", toe=0.44: up on the front edge of the pad"""
    s = _sign(side)

    def in_foot_axes(p):                                       # relative to the ankle, in foot bone axes
        return Vector((-s * p[0], -p[1], p[2] - ANKLE)) * MM

    local = in_foot_axes(PIVOTS[pivot])
    bent = local
    if pivot == "toe" and toe:
        head = in_foot_axes(TOE_PIVOT)
        bent = head + Matrix.Rotation(toe, 3, "X") @ (local - head)
    moved = local - _foot_rotation(side, pitch, turn_out, roll) @ bent
    c, sn = math.cos(TOE_OUT), math.sin(TOE_OUT)
    axis_x = Vector((-c, -s * sn, 0.0))                        # foot bone X, Y, Z in character space
    axis_y = Vector((s * sn, -c, 0.0))
    axis_z = Vector((0.0, 0.0, 1.0))
    world = axis_x * moved.x + axis_y * moved.y + axis_z * moved.z
    return (world.x, world.y, world.z)


def reset_feet(arm, frame=None):
    """Both feet back to the rest pose."""
    for side in ("L", "R"):
        set_foot(arm, side, frame=frame)


def key_feet(arm, frame):
    """Keyframe both feet and toes as they are now."""
    for side in ("L", "R"):
        _key(arm.pose.bones[f"foot.{side}"], frame)
        _key(arm.pose.bones[f"toe.{side}"], frame, loc=False)
