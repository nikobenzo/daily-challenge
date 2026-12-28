"""The glass body of the jug: Jug_Glass, Jug_Handle, Jug_Water and Jug_Drop.

Follows the part contract in jug/rigbase.py. All geometry is generated analytically with numpy
(no modifiers, no booleans), so every number below can be tuned and rebuilt in a second.

OBJECTS
  Jug_Glass   closed shell with real wall thickness: outer skin, rounded rim, inner skin.
              The outer skin is an exact sphere (BODY_R about BODY_C) below BODY_SPHERE_MAX_LAT.
  Jug_Handle  closed cobalt loop on +X whose two feet flare into the glass and end inside its wall.
  Jug_Water   closed water body that sits inside the glass wall, with shape keys (see set_fill).
  Jug_Drop    cobalt drop hanging from the tip of the lip.

BONES (added by this part)
  lip    child of body.  Head at the root of the spout, tail at spec.SPOUT_TIP. Smooth weights.
  drop   child of lip, at the tip, pointing down. Does not inherit rotation or scale, so the drop
         keeps hanging straight down from the tip whatever the shell and the lip do.
  water  child of cog (not body), at BODY_C, pointing up. The water stays level while the shell turns.

CONTROL HELPERS (all take frame=None; pass a frame number to insert keyframes)
  set_fill(fill, slosh=0, ripple=0)                 water level 0..1 and the two waves (shape keys)
  set_shell(arm, tip_up=0, toward_viewer=0, twist=0)   turn the shell about BODY_C (radians)
  set_lip(arm, up=0, side=0)                        flex the pouring lip (radians, about +/-0.45 max)
  set_drop(arm, stretch=1, swing=0, fall=0, size=1) the drop: length, pendulum swing, metres fallen, size (0 hides it)
  set_water(arm, tilt_spout=0, tilt_viewer=0)       tilt the whole water body (exact at any fill)
  settle_water(arm, fill=None)                      keep the water inside a strongly tipped shell
  max_level_fill(tilt)                              highest fill that stays level-and-inside at a tilt

Azimuth convention used inside this file: phi = 0 points to the spout (-X), phi = 90 deg to the
viewer (-Y), phi = 180 deg to the handle (+X).
"""
import math

import numpy as np

import bpy
from mathutils import Matrix, Vector

from .. import common, rigbase, spec

GLASS, HANDLE, WATER, DROP = "Jug_Glass", "Jug_Handle", "Jug_Water", "Jug_Drop"

# =============================================================== parameters ====
C = np.array(spec.BODY_C, dtype=float)
R = spec.BODY_R
T = spec.GLASS_T
LAT_MAX = spec.BODY_SPHERE_MAX_LAT
TIP = np.array(spec.SPOUT_TIP, dtype=float)
TIP_R = -spec.SPOUT_TIP[0]              # horizontal reach of the lip tip
TIP_Z = spec.SPOUT_TIP[2]
ZUP = np.array([0.0, 0.0, 1.0])

# ---- glass shell --------------------------------------------------------------
N_SEG = 72                              # columns around (must be a multiple of 8)
GRADE = 0.30                            # columns are 30 % denser at the spout, 30 % sparser at the handle
LAT_PATCH = math.radians(-50.0)         # below this latitude the sphere is closed by a quad patch
N_LAT = 18                              # 5 degree strips between LAT_PATCH and BODY_SPHERE_MAX_LAT
K_NECK = 10                             # strips between the sphere and the rim
RIM_ARC = (45.0, 90.0, 135.0)           # extra rings that round the rim (90 = the rim's apex)

BEAK_TIP_R = 0.0036                     # plan-view radius of the tip of the lip
BEAK_BASE_R = 0.0190                    # plan-view half width of the beak where it leaves the neck
BEAK_BASE_A = 0.0240                    # ...and how far from the axis that is
BEAK_BLEND = 0.0160                     # size of the ogee between the round rim and the beak
RIM_TILT = 0.33                         # share of the rim's rise that is a plain tilt of the whole rim
RIM_TILT_POW = 1.5
RIM_RISE_POW = 2.0                      # how early the flanks of the beak rise (higher = earlier)
FLARE_BACK = math.radians(28.0)         # how far the rim leans outward (from vertical) around the opening
FLARE_TIP = math.radians(68.0)          # ...and along the keel at the very tip
FLARE_LEN = 0.008
KA = (0.38, 0.17)                       # profile handle at the sphere, fraction of the chord: (back, keel)
KB = (0.33, 0.48)                       # profile handle at the rim: (back, keel)
TIP_THIN = 0.42                         # the wall thins by this share toward the tip of the lip
THIN_FROM = 0.046                       # ...starting at this distance from the axis
TIP_DENS = 1.4                          # extra column density at the tip of the lip
TIP_DENS_LEN = 0.008
FLANK_SPARSE = 0.50                     # the long flanks of the beak get fewer columns (keeps the columns from skewing)
TIP_FAN = 1.0                           # columns ending at the tip of the beak run this much wider than their rim point...
TIP_FAN_LEN = 0.016                     # ...within this distance of the tip, measured along the rim
RELAX_FROM = 0.040                      # the inner skin of the lip is relaxed beyond this distance from the axis
RELAX_ITERS = 12
TROUGH_FROM = 0.0455                  # the lip is shaped into a U-shaped trough beyond this distance from the axis...
TROUGH_FULL = 0.0540                    # ...fully so from here on
TROUGH_WALL = math.radians(22.0)        # how far the walls of the trough lean outward at the rim

LIP_HEAD = np.array([-0.0360, 0.0, 0.1530])     # "lip" bone: head (root of the spout); tail is SPOUT_TIP
LIP_RAMP = 0.75                         # lip weights reach 1 at this fraction of the bone

# ---- handle -------------------------------------------------------------------
N_HANDLE = 24                           # segments around the tube (multiple of 8)
HANDLE_RING = 0.0044                    # spacing of the rings along the tube
HANDLE_TOP_Z = 0.1472                   # height of the top foot's centre on the neck
HANDLE_TOP_DIR = math.radians(22.0)     # the tube leaves the neck rising by this much
HANDLE_APEX_X = 0.0625                  # where the centreline is highest
HANDLE_TOP = 1.07                       # top of the loop, in BODY_R above BODY_C (from ref/icon.jpg)
HANDLE_RIGHT_Z = 0.1255                 # height of the outermost point of the loop
HANDLE_BOT = (0.0692, 0.0893)           # lowest point of the centreline (x, z)
HANDLE_BOT_LAT = math.radians(-13.5)    # latitude of the lower foot's centre on the belly
HANDLE_BOT_DIR = math.radians(10.0)     # the tube enters the belly rising by this much
FOOT_LEN = 0.0090                       # the flare starts this far (along the tube) before the glass
FILLET = 0.0050                         # how far the foot spreads over the glass
FILLET_TOP = 0.0010                     # ...on the side of the top foot that faces the rim
FOOT_SINK = 0.00035                     # the foot's edge ends this deep inside the glass wall
FOOT_DIVE = 0.20                        # slope at which the foot's skin dives into the glass
FOOT_CAP = 0.0012                       # depth of the cap that closes each foot (inside the wall)
FOOT_T = (0.34, 0.58, 0.78, 0.92, 1.0)

# ---- water --------------------------------------------------------------------
RW = R - 0.65 * T                       # the water sits inside the glass wall (wall is R-T .. R)
N_WATER = 48
W_LAT_BOT = math.radians(-62.0)         # below this the water never moves
W_WALL = tuple(np.linspace(0.0, 1.0, 13)[1:-1]) + (0.985, 1.0)   # wall rings, fraction of the way to the waterline
W_RHO = (0.975, 0.86, 0.72)             # surface rings (fraction of the waterline radius)
W_PATCH = 0.58                          # the middle of the surface is a quad patch of this radius
FILL_STEPS = 8
FILL_KEYS = tuple("Fill_%03d" % int(100.0 * (k + 1) / FILL_STEPS) for k in range(FILL_STEPS))
SLOSH_AMP = 0.0060                      # rise of the waterline at the spout for Wave_Slosh = 1
RIPPLE_AMP = 0.0062                    # largest rise of the waterline for Wave_Ripple = 1
WAVE_MAX = 0.0075                       # largest travel of the waterline that the waves may add up to
WAVE_KEYS = ("Wave_Slosh", "Wave_Slosh_Lean", "Wave_Ripple", "Wave_Ripple_Lean")
DEFAULT_FILL = 0.79
GLASS_TINT = "#E6EEFF"                  # frosted pale blue; the thick edges come out darker and bluer on their own
#                                         (paler than a single wall wants: the eye sees through two of them)

# ---- drop ---------------------------------------------------------------------
DROP_TOP = TIP + np.array([-0.0010, 0.0, -0.0006])     # the point the drop hangs from
DROP_H = 0.0262
DROP_R = 0.0077
DROP_POW = 1.15
N_DROP = 24
DROP_ROWS = 9

_CACHE = {}


# ================================================================ small maths ====
def _unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def _smooth(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def _er(phi):
    """Horizontal unit vector at azimuth phi (0 = spout, 90 deg = viewer, 180 deg = handle)."""
    phi = np.asarray(phi, dtype=float)
    return np.stack([-np.cos(phi), -np.sin(phi), np.zeros_like(phi)], axis=-1)


def _bezier(P, t):
    """Cubic Bezier. P: four arrays (M, 3). t: (K,). Returns (K, M, 3)."""
    t = np.asarray(t, dtype=float).reshape(-1, 1, 1)
    s = 1.0 - t
    return s ** 3 * P[0] + 3 * s * s * t * P[1] + 3 * s * t * t * P[2] + t ** 3 * P[3]


def _sphere(radius, lat, phi):
    lat = np.asarray(lat, dtype=float)
    return C + radius * (np.cos(lat)[..., None] * _er(phi) + np.sin(lat)[..., None] * ZUP)


class _Mesh:
    """Collects vertices, faces and one float per vertex (used for the lip weights)."""

    def __init__(self):
        self.v, self.w, self.f, self.n = [], [], [], 0

    def add(self, pts, w=0.0):
        pts = np.asarray(pts, dtype=float).reshape(-1, 3)
        idx = np.arange(self.n, self.n + len(pts))
        self.v.append(pts)
        self.w.append(np.broadcast_to(np.asarray(w, dtype=float), (len(pts),)).copy())
        self.n += len(pts)
        return idx

    def strip(self, r0, r1):
        """Quads between two closed rings of equal length."""
        for j in range(len(r0)):
            k = (j + 1) % len(r0)
            self.f.append((int(r0[j]), int(r0[k]), int(r1[k]), int(r1[j])))

    def faces(self, faces):
        self.f.extend(tuple(int(i) for i in f) for f in faces)

    def verts(self):
        return np.concatenate(self.v)

    def weights(self):
        return np.concatenate(self.w)


def disc_patch(n, rings=1, angles=None, r_inner=0.72, roundness=0.5, relax=6):
    """All-quad disc: an n x n grid in the middle and `rings` rings of 4n quads around it.

    Returns (pts, quads, bnd): unit-disc coordinates (V, 2), index quads, and the 4n boundary
    vertices ordered by angle (bnd[k] sits at angles[k], default 2 pi k / 4n). Used for the bottom
    of the sphere, the water surface, the feet of the handle and the bottom of the drop, so that
    no pole (a fan of thin triangles) is needed anywhere."""
    assert n % 2 == 0
    m = 4 * n
    ang = 2.0 * np.pi * np.arange(m) / m if angles is None else np.asarray(angles, dtype=float)
    shift = 5 * m // 8                                   # loop vertex 0 is the grid corner at 225 degrees
    loop_ij = ([(i, 0) for i in range(n)] + [(n, j) for j in range(n)]
               + [(i, n) for i in range(n, 0, -1)] + [(0, j) for j in range(n, 0, -1)])
    col = np.array([(k + shift) % m for k in range(m)])
    circ = np.stack([np.cos(ang), np.sin(ang)], axis=1)[col]
    square = np.array([(2.0 * i / n - 1.0, 2.0 * j / n - 1.0) for i, j in loop_ij]) * 0.78
    loop = r_inner * ((1.0 - roundness) * square + roundness * circ)

    idx = np.arange(n + 1)
    bottom, right = loop[idx], loop[n + idx]
    top, left = loop[3 * n - idx], loop[(4 * n - idx) % m]
    u = (idx / n)[None, :, None]
    v = (idx / n)[:, None, None]
    grid = ((1 - v) * bottom[None] + v * top[None] + (1 - u) * left[:, None] + u * right[:, None]
            - ((1 - u) * (1 - v) * bottom[0] + u * (1 - v) * bottom[n] + (1 - u) * v * top[0] + u * v * top[n]))
    pts = [grid.reshape(-1, 2)]
    quads = []
    for j in range(n):
        for i in range(n):
            a = j * (n + 1) + i
            quads.append((a, a + 1, a + n + 2, a + n + 1))
    inner = np.array([j * (n + 1) + i for i, j in loop_ij])
    base = (n + 1) ** 2
    for r in range(1, rings + 1):
        f = r / rings
        pts.append((1.0 - f) * loop + f * circ)
        outer = base + (r - 1) * m + np.arange(m)
        for k in range(m):
            k1 = (k + 1) % m
            quads.append((int(inner[k]), int(outer[k]), int(outer[k1]), int(inner[k1])))
        inner = outer
    pts = np.concatenate(pts)
    bnd = np.empty(m, dtype=int)
    bnd[col] = inner

    # a few rounds of smoothing even out the cells; the boundary ring stays put
    quads_a = np.array(quads)
    e0 = np.concatenate([quads_a[:, i] for i in range(4)])
    e1 = np.concatenate([quads_a[:, (i + 1) % 4] for i in range(4)])
    free = np.ones(len(pts), dtype=bool)
    free[bnd] = False
    for _ in range(relax):
        acc = np.zeros_like(pts)
        cnt = np.zeros(len(pts))
        np.add.at(acc, e0, pts[e1])
        np.add.at(acc, e1, pts[e0])
        np.add.at(cnt, e0, 1.0)
        np.add.at(cnt, e1, 1.0)
        avg = acc / cnt[:, None]
        pts[free] = 0.5 * pts[free] + 0.5 * avg[free]
    return pts, quads, bnd


def _polar_cap(p2, radius, colat_max):
    """Map a unit disc onto the bottom of a sphere of `radius` about BODY_C, out to colat_max from the south pole."""
    q = np.hypot(p2[:, 0], p2[:, 1])
    th = np.arctan2(p2[:, 1], p2[:, 0])
    g = q * colat_max
    return C + radius * (np.sin(g)[:, None] * _er(th) - np.cos(g)[:, None] * ZUP)


# =================================================================== the rim ====
def _plan_sd(a, b):
    """Signed distance of the rim's outline seen from above: a round opening smoothly joined to a
    tapering beak. `a` runs toward the spout, `b` sideways."""
    d_disc = np.hypot(a, b) - spec.RIM_R
    h = (TIP_R - BEAK_TIP_R) - BEAK_BASE_A
    px, py = np.abs(b), a - BEAK_BASE_A
    bb = (BEAK_BASE_R - BEAK_TIP_R) / h
    aa = math.sqrt(1.0 - bb * bb)
    k = -bb * px + aa * py
    d_beak = np.where(k < 0.0, np.hypot(px, py) - BEAK_BASE_R,
                      np.where(k > aa * h, np.hypot(px, py - h) - BEAK_TIP_R, aa * px + bb * py - BEAK_BASE_R))
    hh = np.maximum(BEAK_BLEND - np.abs(d_disc - d_beak), 0.0) / BEAK_BLEND
    return np.minimum(d_disc, d_beak) - hh * hh * BEAK_BLEND * 0.25


def _rim():
    """The rim's apex curve (the very top of the rounded rim), sampled densely on the viewer's half
    from the tip (s = 0) to the handle side, with its arc length and the column density along it."""
    r = _CACHE.get("rim")
    if r is not None:
        return r
    q = np.linspace(0.0, 1.0, 4001)
    psi = np.pi * q ** 2.2
    lo = np.full_like(psi, spec.RIM_R * 0.8)
    hi = np.full_like(psi, TIP_R + 0.002)
    for _ in range(60):
        mid = 0.5 * (lo + hi)
        inside = _plan_sd(mid * np.cos(psi), mid * np.sin(psi)) < 0.0
        lo = np.where(inside, mid, lo)
        hi = np.where(inside, hi, mid)
    rho = 0.5 * (lo + hi)
    sh = np.clip((rho - spec.RIM_R) / (TIP_R - spec.RIM_R), 0.0, 1.0)      # 0 on the round rim, 1 at the tip
    z = spec.RIM_Z + (TIP_Z - spec.RIM_Z) * (RIM_TILT * (0.5 + 0.5 * np.cos(psi)) ** RIM_TILT_POW
                                             + (1.0 - RIM_TILT) * (1.0 - (1.0 - sh) ** RIM_RISE_POW))
    pts = np.stack([-rho * np.cos(psi), -rho * np.sin(psi), z], axis=1)
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
    # column density: the same grading as the columns on the sphere, plus extra columns at the tip
    u_tab = np.linspace(0.0, np.pi, 2001)
    u_of_psi = np.interp(psi, u_tab - GRADE * np.sin(u_tab), u_tab)
    w = ((1.0 + TIP_DENS * np.exp(-(s / TIP_DENS_LEN) ** 2)) * (1.0 - FLANK_SPARSE * np.sin(np.pi * sh) ** 0.7)
         / (1.0 - GRADE * np.cos(u_of_psi)))
    W = np.concatenate([[0.0], np.cumsum(0.5 * (w[1:] + w[:-1]) * np.diff(s))])
    r = _CACHE["rim"] = dict(s=s, pts=pts, psi=psi, sh=sh, W=W, half=s[-1])
    return r


def _rim_point(sv):
    """Point of the rim's apex curve at signed arc length sv (positive on the viewer's side)."""
    r = _rim()
    sv = np.asarray(sv, dtype=float)
    a = np.abs(sv)
    sg = np.where(sv < 0.0, -1.0, 1.0)
    over = a > r["half"]
    a = np.where(over, 2.0 * r["half"] - a, a)
    sg = np.where(over, -sg, sg)
    p = np.stack([np.interp(a, r["s"], r["pts"][:, 0]), np.interp(a, r["s"], r["pts"][:, 1]) * sg,
                  np.interp(a, r["s"], r["pts"][:, 2])], axis=-1)
    return p, np.interp(a, r["s"], r["sh"])


def _wall_thickness(r_xy):
    return T * (1.0 - TIP_THIN * _smooth((r_xy - THIN_FROM) / (TIP_R - THIN_FROM)))


def _neck(u):
    """Everything about the neck and lip for columns at parameter u (0 = spout, pi = handle).

    Each column is a cubic Bezier from the sphere (latitude BODY_SPHERE_MAX_LAT, leaving it
    tangentially) to the outer shoulder of the rim."""
    u = np.asarray(u, dtype=float)
    uu = (u + np.pi) % (2.0 * np.pi) - np.pi
    phi = uu - GRADE * np.sin(uu)
    r = _rim()
    s = np.interp(np.abs(uu) / np.pi * r["W"][-1], r["W"], r["s"]) * np.sign(uu)
    apex, sh = _rim_point(s)
    d = 1.0e-4
    tau = _unit(_rim_point(s + d)[0] - _rim_point(s - d)[0])
    er = _er(phi)
    A = C + R * (math.cos(LAT_MAX) * er + math.sin(LAT_MAX) * ZUP)
    T0 = -math.sin(LAT_MAX) * er + math.cos(LAT_MAX) * ZUP
    m = _unit(np.stack([tau[..., 1], -tau[..., 0], np.zeros_like(tau[..., 0])], axis=-1))   # outward, horizontal
    beta = FLARE_BACK + (FLARE_TIP - FLARE_BACK) * np.exp(-(s / FLARE_LEN) ** 2)
    T1 = np.sin(beta)[..., None] * m + np.cos(beta)[..., None] * ZUP
    n = _unit(np.cross(tau, T1))                 # outward normal of the wall at the rim
    up = _unit(np.cross(n, tau))                 # direction of the wall at the rim, square to the rim
    t = _wall_thickness(np.hypot(apex[..., 0], apex[..., 1]))
    O = apex - 0.5 * t[..., None] * up           # centre of the rim's rounding
    B = O + 0.5 * t[..., None] * n               # outer shoulder
    span = B - A
    chord = np.linalg.norm(span, axis=-1)
    arrive = _unit(span - (span * n).sum(axis=-1)[..., None] * n)    # along the column, within the wall at the rim
    mix = sh ** 0.7
    ka = KA[0] + (KA[1] - KA[0]) * mix
    kb = KB[0] + (KB[1] - KB[0]) * mix
    P2 = B - (kb * chord)[..., None] * arrive
    # The walls around the tip of the beak all lean toward the keel, so the columns that end there would
    # bunch up on the mid-plane half-way along the beak. Keep them fanned out instead.
    fan = np.exp(-(s / TIP_FAN_LEN) ** 2)
    P2[..., 1] = (1.0 - fan) * P2[..., 1] + fan * TIP_FAN * B[..., 1]
    bez = [A, A + (ka * chord)[..., None] * T0, P2, B]
    return dict(phi=phi, s=s, sh=sh, apex=apex, tau=tau, n=n, up=up, t=t, O=O, B=B, A=A, bez=bez)


def _trough(outer):
    """Give the lip a U-shaped channel. The Bezier columns alone make a V-shaped hull; here the
    lip becomes a trough whose depth runs from the keel (column 0) up to the rim at each station
    along the spout, with a rounded bottom and walls that lean TROUGH_WALL from vertical.
    Fades in between TROUGH_FROM and TROUGH_FULL (distance from the axis), so the neck is untouched."""
    dense = _neck(np.linspace(0.0, 0.5 * np.pi, 400))["B"]                  # outer shoulder of the rim, tip first
    a_rim, w_rim, z_rim = -dense[::-1, 0], np.abs(dense[::-1, 1]), dense[::-1, 2]
    keel = _bezier(_neck(np.array([0.0]))["bez"], np.linspace(0.0, 1.0, 400))[:, 0, :]
    i0 = int(np.argmin(-keel[:, 0]))                                         # the waist of the keel
    a = -outer[..., 0]
    zk = np.interp(a, -keel[i0:, 0], keel[i0:, 2])
    w = np.maximum(np.interp(a, a_rim, w_rim), 1e-6)
    depth = np.maximum(np.interp(a, a_rim, z_rim) - zk, 0.0)
    q = np.clip(np.abs(outer[..., 1]) / w, 0.0, 1.0)
    p = np.clip(w / (np.maximum(depth, 1e-6) * math.tan(TROUGH_WALL)), 1.3, 3.0)
    mix = _smooth((a - TROUGH_FROM) / (TROUGH_FULL - TROUGH_FROM))
    out = outer.copy()
    out[..., 2] = (1.0 - mix) * outer[..., 2] + mix * (zk + depth * q ** p)
    out[0] = outer[0]
    return out


def _grid_normals(G, periodic):
    """Outward normals of a grid of points G[row, column] whose rows run upward."""
    d_col = np.gradient(G, axis=0)
    if periodic:
        d_row = np.roll(G, -1, axis=1) - np.roll(G, 1, axis=1)
    else:
        d_row = np.gradient(G, axis=1)
    return _unit(np.cross(d_row, d_col))


# ================================================================ glass shell ====
def _relax(G, weight, iters, step=0.5):
    """Even out the quads of a (rows, n, 3) grid, periodic in n, by sliding its vertices within the surface.
    The first and the last row stay where they are; `weight` (rows, n) says where to relax at all."""
    G = G.copy()
    for _ in range(iters):
        nrm = _grid_normals(G, periodic=True)[1:-1]
        d = 0.25 * (np.roll(G, 1, axis=1)[1:-1] + np.roll(G, -1, axis=1)[1:-1] + G[:-2] + G[2:]) - G[1:-1]
        d -= (d * nrm).sum(axis=-1)[..., None] * nrm
        G[1:-1] += step * weight[1:-1, :, None] * d
    return G


def glass_arrays():
    """Vertices, quads and lip weights of the glass shell, plus the bookkeeping the tests use."""
    g = _CACHE.get("glass")
    if g is not None:
        return g
    n = N_SEG
    u = 2.0 * np.pi * np.arange(n) / n
    phi = u - GRADE * np.sin(u)
    lats = LAT_PATCH + (LAT_MAX - LAT_PATCH) * np.arange(N_LAT + 1) / N_LAT
    nk = _neck(u)
    ts = np.arange(K_NECK + 1) / K_NECK
    outer = _trough(_bezier(nk["bez"], ts))                         # (K+1, n, 3); row 0 lies on the sphere
    for _ in range(3):                                              # seat the rim so that its apex is the designed curve
        nrm = _grid_normals(outer, periodic=True)
        nrm[0] = _unit(outer[0] - C)
        rim_n = nrm[-1]                                             # the rim is rounded square to the finished wall
        rim_up = _unit(np.cross(rim_n, nk["tau"]))
        rim_o = outer[-1] - 0.5 * nk["t"][:, None] * rim_n
        outer[-1] += nk["apex"] - (rim_o + 0.5 * nk["t"][:, None] * rim_up)
    rim_o = nk["apex"] - 0.5 * nk["t"][:, None] * rim_up
    outer[-1] = rim_o + 0.5 * nk["t"][:, None] * rim_n
    thick = _wall_thickness(np.hypot(outer[..., 0], outer[..., 1]))
    thick[-1] = nk["t"]
    inner = outer - thick[..., None] * nrm
    # offsetting into the hollow of the trough crowds the columns of the inner skin: spread them again
    inner = _relax(inner, _smooth((-inner[..., 0] - RELAX_FROM) / 0.008), RELAX_ITERS)

    # lip weights: a smooth ramp along the "lip" bone, zero on the whole sphere
    axis = TIP - LIP_HEAD
    length = float(np.linalg.norm(axis))
    axis = axis / length

    def lip_w(pts, k):
        along = ((pts - LIP_HEAD) @ axis) / length
        return _smooth(along / LIP_RAMP) * _smooth(min(1.0, k / 2.0))

    mesh = _Mesh()
    p2, pquads, pbnd = disc_patch(n // 4, 2, phi)
    colat = math.pi / 2 + LAT_PATCH
    cap_o = mesh.add(_polar_cap(p2, R, colat))
    mesh.faces(cap_o[np.array(pquads)])
    rows = [cap_o[pbnd]]
    for i in range(1, N_LAT + 1):
        rows.append(mesh.add(_sphere(R, np.full(n, lats[i]), phi)))
    for k in range(1, K_NECK + 1):
        rows.append(mesh.add(outer[k], lip_w(outer[k], k)))
    w_rim = lip_w(nk["apex"], K_NECK)
    rim_rows = {}
    for deg in RIM_ARC:
        a = math.radians(deg)
        pts = rim_o + 0.5 * nk["t"][:, None] * (math.cos(a) * rim_n + math.sin(a) * rim_up)
        rim_rows[deg] = mesh.add(pts, w_rim)
        rows.append(rim_rows[deg])
    for k in range(K_NECK, 0, -1):
        rows.append(mesh.add(inner[k], lip_w(outer[k], k)))
    for i in range(N_LAT, 0, -1):
        rows.append(mesh.add(_sphere(R - T, np.full(n, lats[i]), phi)))
    cap_i = mesh.add(_polar_cap(p2, R - T, colat))
    rows.append(cap_i[pbnd])
    for a, b in zip(rows[:-1], rows[1:]):
        mesh.strip(a, b)
    mesh.faces(cap_i[np.array(pquads)])

    n_cap = len(pquads)
    n_outer = n_cap + (N_LAT + K_NECK) * n
    n_rim = (len(RIM_ARC) + 1) * n
    g = _CACHE["glass"] = dict(
        verts=mesh.verts(), faces=mesh.f, lip=mesh.weights(), phi=phi, lats=lats, outer=outer, inner=inner,
        neck=nk, rows=rows, apex_row=rim_rows[90.0],
        outer_faces=(0, n_outer), rim_faces=(n_outer, n_outer + n_rim), inner_faces=(n_outer + n_rim, len(mesh.f)))
    return g


# ===================================================================== handle ====
class _Surf:
    """The outer skin of the glass around the handle, as a dense cloud of points with normals.
    Nearest-sample look-ups give a signed distance, a projection and a ray cast: all the feet need."""

    def __init__(self, P, N):
        self.P, self.N = P, N
        self.P2 = (P * P).sum(axis=1)

    def nearest(self, Q):
        out = np.empty(len(Q), dtype=int)
        for i in range(0, len(Q), 256):
            q = Q[i:i + 256]
            out[i:i + 256] = np.argmin(self.P2[None, :] - 2.0 * (q @ self.P.T), axis=1)
        return out

    def sd(self, Q):
        Q = np.asarray(Q, dtype=float)
        flat = Q.reshape(-1, 3)
        i = self.nearest(flat)
        return ((flat - self.P[i]) * self.N[i]).sum(axis=1).reshape(Q.shape[:-1])

    def project(self, Q):
        """Closest points on the skin and the skin's normals there."""
        Q = np.array(Q, dtype=float).reshape(-1, 3)
        for _ in range(3):
            i = self.nearest(Q)
            Q = Q - ((Q - self.P[i]) * self.N[i]).sum(axis=1)[:, None] * self.N[i]
        return Q, self.N[self.nearest(Q)]

    def raycast(self, O, D, tmax=0.045, step=0.0005):
        """Distance along direction D (one unit vector) from each origin O to the skin."""
        O = np.asarray(O, dtype=float).reshape(-1, 3)
        ts = np.arange(0.0, tmax, step)
        inside = self.sd(O[:, None, :] + ts[None, :, None] * D[None, None, :]) < 0.0
        first = np.argmax(inside, axis=1)
        if not inside.any(axis=1).all():
            raise RuntimeError("handle: a foot ray missed the glass")
        hi = ts[first]
        lo = ts[np.maximum(first - 1, 0)]
        for _ in range(18):
            mid = 0.5 * (lo + hi)
            ins = self.sd(O + mid[:, None] * D[None, :]) < 0.0
            hi = np.where(ins, mid, hi)
            lo = np.where(ins, lo, mid)
        return 0.5 * (lo + hi)


def _handle_surf():
    u = np.pi + np.linspace(-0.62, 0.62, 101)
    phi = u - GRADE * np.sin(u)
    lats = np.radians(np.arange(-45.0, 40.01, 1.0))
    P = [_sphere(R, lats[:-1, None] + 0 * phi[None, :], phi[None, :] + 0 * lats[:-1, None]).reshape(-1, 3)]
    N = [_unit(P[0] - C)]
    nk = _neck(u)
    G = _bezier(nk["bez"], np.linspace(0.0, 1.0, 41))
    Gn = _grid_normals(G, periodic=False)
    Gn[0] = _unit(G[0] - C)
    P.append(G.reshape(-1, 3))
    N.append(Gn.reshape(-1, 3))
    return _Surf(np.concatenate(P), np.concatenate(N))


def _resample(line, h):
    d = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    s = np.linspace(0.0, d[-1], int(round(d[-1] / h)) + 1)
    return np.stack([np.interp(s, d, line[:, i]) for i in range(3)], axis=1)


def _handle_centreline(surf):
    """The centre of the tube: a smooth loop in the XZ plane from inside the neck to inside the belly."""
    r = spec.HANDLE_TUBE_R
    c_top = surf.project(np.array([[0.040, 0.0, HANDLE_TOP_Z]]))[0][0]
    c_top[1] = 0.0
    d_top = np.array([math.cos(HANDLE_TOP_DIR), 0.0, math.sin(HANDLE_TOP_DIR)])
    c_bot = C + R * np.array([math.cos(HANDLE_BOT_LAT), 0.0, math.sin(HANDLE_BOT_LAT)])
    d_bot = np.array([math.cos(HANDLE_BOT_DIR), 0.0, -math.sin(HANDLE_BOT_DIR)])
    apex = np.array([HANDLE_APEX_X, 0.0, C[2] + HANDLE_TOP * R - r])
    right = np.array([spec.HANDLE_REACH - r, 0.0, HANDLE_RIGHT_Z])
    low = np.array([HANDLE_BOT[0], 0.0, HANDLE_BOT[1]])
    ex = np.array([1.0, 0.0, 0.0])
    k = 0.5523
    t = np.linspace(0.0, 1.0, 120)

    def bez(p0, p1, p2, p3):
        return _bezier([p0[None], p1[None], p2[None], p3[None]], t)[:, 0, :]

    def seg(p0, p1):
        return p0[None] + t[:, None] * (p1 - p0)[None]

    parts = [seg(c_top - 0.016 * d_top, c_top),
             bez(c_top, c_top + 0.011 * d_top, apex - 0.009 * ex, apex),
             bez(apex, apex + k * (right[0] - apex[0]) * ex, right + k * (apex[2] - right[2]) * ZUP, right),
             bez(right, right - k * (right[2] - low[2]) * ZUP, low + k * (right[0] - low[0]) * ex, low),
             bez(low, low - 0.005 * ex, c_bot + 0.005 * d_bot, c_bot),
             seg(c_bot, c_bot - 0.016 * d_bot)]
    line = np.concatenate([p[(0 if i == 0 else 1):] for i, p in enumerate(parts)])
    line = _resample(line, 0.0005)
    for _ in range(40):                                   # soften the joints between the pieces
        line[1:-1] = 0.25 * line[:-2] + 0.5 * line[1:-1] + 0.25 * line[2:]
    return _resample(line, 0.0005)


def _foot(surf, Qc, Q, a_in, fillet):
    """One foot of the handle: rows that carry the tube's last ring Q (centre Qc, heading a_in into
    the body) out over the glass in a fillet, and a cap that closes the foot inside the glass wall."""
    m = len(Q)
    tH = surf.raycast(Q, a_in)
    H = Q + tH[:, None] * a_in                             # where the plain tube would cut the glass
    c0 = Qc + surf.raycast(Qc[None], a_in)[0] * a_in
    nH = surf.project(H)[1]
    rad = H - c0
    u = _unit(rad - (rad * nH).sum(axis=1)[:, None] * nH)  # away from the foot's centre, along the glass
    f = fillet(u)
    F, nF = surf.project(H + f[:, None] * u)
    u2 = _unit(u - (u * nF).sum(axis=1)[:, None] * nF)
    dive = _unit(u2 - FOOT_DIVE * nF)
    F = F - FOOT_SINK * nF
    P1 = Q + np.maximum(tH - 0.45 * f, 0.3 * tH)[:, None] * a_in
    P2 = F - (0.55 * f)[:, None] * dive
    rows = _bezier([Q, P1, P2, F], FOOT_T)

    p2, quads, bnd = disc_patch(m // 4, 1, None, r_inner=0.62)
    q = np.hypot(p2[:, 0], p2[:, 1])
    x = (np.arctan2(p2[:, 1], p2[:, 0]) % (2.0 * np.pi)) / (2.0 * np.pi) * m
    i0 = np.floor(x).astype(int) % m
    fr = (x - np.floor(x))[:, None]
    ring = F[i0] * (1.0 - fr) + F[(i0 + 1) % m] * fr
    centre = F.mean(axis=0)
    cap, cap_n = surf.project(centre + q[:, None] * (ring - centre))
    cap = cap - (FOOT_SINK + (FOOT_CAP - FOOT_SINK) * (1.0 - q * q))[:, None] * cap_n
    cap[bnd] = F
    return rows, cap, quads, bnd


def handle_arrays():
    h = _CACHE.get("handle")
    if h is not None:
        return h
    r = spec.HANDLE_TUBE_R
    surf = _handle_surf()
    line = _handle_centreline(surf)
    step = 0.0005
    sd = surf.sd(line)
    outside = np.nonzero(sd > 0.0)[0]
    i0, i1 = outside[0], outside[-1]
    s_top = (i0 - 1 + sd[i0 - 1] / (sd[i0 - 1] - sd[i0])) * step        # where the centreline leaves the glass
    s_bot = (i1 + sd[i1] / (sd[i1] - sd[i1 + 1])) * step                # ...and enters it again
    s0, s1 = s_top + FOOT_LEN, s_bot - FOOT_LEN
    n_rings = int(round((s1 - s0) / HANDLE_RING)) + 1
    sr = np.linspace(s0, s1, n_rings)
    arc = np.arange(len(line)) * step
    tang = _unit(np.gradient(line, axis=0))
    cen = np.stack([np.interp(sr, arc, line[:, i]) for i in range(3)], axis=1)
    tg = _unit(np.stack([np.interp(sr, arc, tang[:, i]) for i in range(3)], axis=1))
    e1 = np.stack([-tg[:, 2], np.zeros(n_rings), tg[:, 0]], axis=1)       # in the plane of the loop
    e2 = np.array([0.0, 1.0, 0.0])
    th = 2.0 * np.pi * np.arange(N_HANDLE) / N_HANDLE
    rings = cen[:, None, :] + r * (np.cos(th)[None, :, None] * e1[:, None, :] + np.sin(th)[None, :, None] * e2)

    def fillet_top(u):
        return FILLET_TOP + (FILLET - FILLET_TOP) * (1.0 - _smooth((u[:, 2] - 0.15) / 0.7))

    def fillet_bot(u):
        return np.full(len(u), FILLET)

    top_rows, top_cap, cap_quads, cap_bnd = _foot(surf, cen[0], rings[0], -tg[0], fillet_top)
    bot_rows, bot_cap, _, _ = _foot(surf, cen[-1], rings[-1], tg[-1], fillet_bot)

    mesh = _Mesh()
    cq = np.array(cap_quads)
    cap_a = mesh.add(top_cap)
    mesh.faces(cap_a[cq])
    rows = [cap_a[cap_bnd]]
    for row in top_rows[-2::-1]:                           # from just above the footprint back to the tube
        rows.append(mesh.add(row))
    for ring in rings:
        rows.append(mesh.add(ring))
    for row in bot_rows[:-1]:
        rows.append(mesh.add(row))
    cap_b = mesh.add(bot_cap)
    rows.append(cap_b[cap_bnd])
    for a, b in zip(rows[:-1], rows[1:]):
        mesh.strip(a, b)
    mesh.faces(cap_b[cq])
    h = _CACHE["handle"] = dict(verts=mesh.verts(), faces=mesh.f, line=line, centres=cen,
                                top_foot=top_rows[-1], bot_foot=bot_rows[-1], reach=float(rings[..., 0].max()))
    return h


# ====================================================================== water ====
def water_level(fill):
    """Height of the water surface for fill 0..1."""
    return spec.WATER_MIN_Z + min(max(float(fill), 0.0), 1.0) * (spec.WATER_MAX_Z - spec.WATER_MIN_Z)


def water_lat(fill):
    """Latitude (on the belly sphere) of the waterline for fill 0..1."""
    return math.asin((water_level(fill) - C[2]) / RW)


def _ripple(theta, rho):
    """Shape of Wave_Ripple: the lazy S of the brand art along the waterline seen from the front (a little
    high at the spout, lowest under the eyes, a crest toward the handle). Harmonic, so it flattens toward
    the middle of the surface."""
    return (-0.17 * rho * np.cos(theta) + 1.05 * rho ** 2 * np.cos(2.0 * theta + math.radians(61.6))) / 1.12


def _water_topology():
    w = _CACHE.get("water_topo")
    if w is not None:
        return w
    n = N_WATER
    th = 2.0 * np.pi * np.arange(n) / n
    p2, quads, bnd = disc_patch(n // 4, 1, None, r_inner=0.66)
    pq = np.hypot(p2[:, 0], p2[:, 1])
    pth = np.arctan2(p2[:, 1], p2[:, 0])
    pquads = np.array(quads)
    mesh = _Mesh()
    kind, par, ang = [], [], []          # kind 0: fixed bottom, 1: wall (par = share of the way up), 2: surface (par = radius)

    def add(k, p, a):
        idx = mesh.add(np.zeros((len(a), 3)))
        kind.append(np.full(len(a), k))
        par.append(np.broadcast_to(np.asarray(p, dtype=float), (len(a),)).copy())
        ang.append(np.asarray(a, dtype=float))
        return idx

    bottom = add(0, pq, pth)
    mesh.faces(bottom[pquads])
    rows = [bottom[bnd]]
    for g in W_WALL:
        rows.append(add(1, g, th))
    contact = rows[-1]
    for rho in W_RHO:
        rows.append(add(2, rho, th))
    top = add(2, W_PATCH * pq, pth)
    rows.append(top[bnd])
    for a, b in zip(rows[:-1], rows[1:]):
        mesh.strip(a, b)
    mesh.faces(top[pquads])
    w = _CACHE["water_topo"] = dict(faces=mesh.f, kind=np.concatenate(kind), par=np.concatenate(par),
                                    ang=np.concatenate(ang), contact=contact, count=mesh.n)
    return w


def water_positions(fill, slosh=0.0, ripple=0.0):
    """Exact water shape for a fill and two wave amounts: the wall lies on the sphere of radius RW,
    the waterline is at water_level(fill) plus the waves. The shape keys are built from this."""
    w = _water_topology()
    kind, par, th = w["kind"], w["par"], w["ang"]
    zw = water_level(fill)
    out = np.zeros((w["count"], 3))
    b = kind == 0
    out[b] = _polar_cap(np.stack([par[b] * np.cos(th[b]), par[b] * np.sin(th[b])], axis=1), RW, math.pi / 2 + W_LAT_BOT)
    lat_c = np.arcsin(np.clip((zw + slosh * SLOSH_AMP * np.cos(th) + ripple * RIPPLE_AMP * _ripple(th, 1.0) - C[2]) / RW,
                              -0.999, 0.999))                    # latitude of the waterline at each vertex's azimuth
    m = kind == 1
    out[m] = _sphere(RW, W_LAT_BOT + par[m] * (lat_c[m] - W_LAT_BOT), th[m])
    s = kind == 2
    rho = par[s]
    out[s] = C + (rho * RW * np.cos(lat_c[s]))[:, None] * _er(th[s])
    out[s, 2] = zw + slosh * SLOSH_AMP * rho * np.cos(th[s]) + ripple * RIPPLE_AMP * _ripple(th[s], rho)
    return out


def water_keys():
    """Shape key coordinates: {'Basis': ..., 'Fill_012': ..., ..., 'Wave_Slosh': ..., ...}.

    Fill: the basis is fill 0 and there is a key every 12.5 %; neighbouring keys are cross-faded.
    Waves: the waterline has to slide along the sphere, and the direction of that slide depends on
    the fill. Each wave is therefore two keys: Wave_X moves the waterline straight up and down
    (exact when it is at the equator) and Wave_X_Lean leans that motion in or out. fill_weights()
    sets Wave_X_Lean = Wave_X * tan(latitude of the waterline)."""
    k = _CACHE.get("water_keys")
    if k is not None:
        return k
    basis = water_positions(0.0)
    keys = {"Basis": basis}
    for i, name in enumerate(FILL_KEYS):
        keys[name] = water_positions((i + 1) / FILL_STEPS)
    fills = np.linspace(0.0, 1.0, 21)
    tau = np.array([math.tan(water_lat(f)) for f in fills])
    det = len(fills) * (tau ** 2).sum() - tau.sum() ** 2
    eps = 0.2
    for name, args in (("Wave_Slosh", (eps, 0.0)), ("Wave_Ripple", (0.0, eps))):
        E = np.stack([(water_positions(f, *args) - water_positions(f, -args[0], -args[1])) / (2.0 * eps) for f in fills])
        s0, s1 = E.sum(axis=0), (tau[:, None, None] * E).sum(axis=0)
        keys[name] = basis + ((tau ** 2).sum() * s0 - tau.sum() * s1) / det
        keys[name + "_Lean"] = basis + (len(fills) * s1 - tau.sum() * s0) / det
    _CACHE["water_keys"] = keys
    return keys


def fill_weights(fill, slosh=0.0, ripple=0.0):
    """Shape key values for a water level and two wave amounts. Returns {key name: value}."""
    f = min(max(float(fill), 0.0), 1.0)
    x = f * FILL_STEPS
    k = min(int(x), FILL_STEPS - 1)
    t = x - k
    w = {name: 0.0 for name in FILL_KEYS + WAVE_KEYS}
    if k >= 1:
        w[FILL_KEYS[k - 1]] = 1.0 - t
    w[FILL_KEYS[k]] = t
    gain = wave_gain(f, slosh, ripple)
    lean = math.tan(water_lat(f))
    w["Wave_Slosh"] = slosh * gain
    w["Wave_Slosh_Lean"] = slosh * gain * lean
    w["Wave_Ripple"] = ripple * gain
    w["Wave_Ripple_Lean"] = ripple * gain * lean
    return w


def wave_gain(fill, slosh, ripple):
    """Waves are scaled down when they would not fit: in a nearly empty jug (the waterline may not
    drop into the fixed bottom of the water), in a brim-full one (the waterline may not climb off
    the spherical part of the glass, into the neck) and when both waves together exceed WAVE_MAX."""
    amp = abs(slosh) * SLOSH_AMP + abs(ripple) * RIPPLE_AMP
    if amp <= 0.0:
        return 1.0
    room = 0.5 * (water_level(fill) - (C[2] + RW * math.sin(W_LAT_BOT)))
    head =C[2] + RW * math.sin(LAT_MAX - math.radians(1.0)) - water_level(fill)
    return max(0.0, min(1.0, room / amp, head / amp, WAVE_MAX / amp))


def water_blend(fill, slosh=0.0, ripple=0.0):
    """What the shape keys produce for these values (for tests): basis + sum of weighted deltas."""
    keys = water_keys()
    out = keys["Basis"].copy()
    for name, value in fill_weights(fill, slosh, ripple).items():
        out += value * (keys[name] - keys["Basis"])
    return out


# ======================================================================= drop ====
def drop_arrays():
    d = _CACHE.get("drop")
    if d is not None:
        return d
    tt = np.linspace(0.0, math.pi, 2001)
    norm = float((np.sin(tt) * np.sin(tt / 2.0) ** DROP_POW).max())

    def profile(t):
        return DROP_R * np.sin(t) * np.sin(t / 2.0) ** DROP_POW / norm, -DROP_H * (1.0 - np.cos(t)) / 2.0

    th = 2.0 * np.pi * np.arange(N_DROP) / N_DROP
    t_cap = 0.80 * math.pi
    mesh = _Mesh()
    apex = mesh.add(DROP_TOP[None])
    rows = []
    for t in np.linspace(0.0, t_cap, DROP_ROWS + 1)[1:-1]:
        rad, z = profile(t)
        rows.append(mesh.add(DROP_TOP + rad * _er(th) + z * ZUP))
    p2, quads, bnd = disc_patch(N_DROP // 4, 1, None, r_inner=0.62)
    q = np.hypot(p2[:, 0], p2[:, 1])
    rad, z = profile(math.pi - q * (math.pi - t_cap))
    cap = mesh.add(DROP_TOP + rad[:, None] * _er(np.arctan2(p2[:, 1], p2[:, 0])) + z[:, None] * ZUP)
    rows.append(cap[bnd])
    for j in range(N_DROP):
        mesh.f.append((int(apex[0]), int(rows[0][j]), int(rows[0][(j + 1) % N_DROP])))
    for a, b in zip(rows[:-1], rows[1:]):
        mesh.strip(a, b)
    mesh.faces(cap[np.array(quads)])
    d = _CACHE["drop"] = dict(verts=mesh.verts(), faces=mesh.f)
    return d


# ================================================================== materials ====
def materials():
    """Plain Principled BSDF materials with constant values, so they export to glTF and USD."""
    cobalt = spec.hex_to_linear(spec.COBALT)

    def dim(k):
        return (cobalt[0] * k, cobalt[1] * k, cobalt[2] * k, 1.0)

    # The studio lights lift a pure-cobalt surface to about twice display white in blue, and the view
    # transform then bleaches it to periwinkle. So the lit cobalt parts carry a darker base colour that
    # the lights bring up to the brand cobalt, and a little glow so they never go black inside the glass.
    # No light reaches the water through the glass (caustics are off): it shows by its glow alone, and its
    # base colour only matters where the open top lets the lights in. A low IOR keeps the white studio
    # from hazing the glass over the water.
    glass = common.principled("Jug_Glass", GLASS_TINT, roughness=0.36, ior=1.25, transmission_weight=1.0)
    # (the feet of the handle end inside the glass wall and show through it: more glow than base colour,
    # or they read as dark blots)
    handle = common.principled("Jug_Cobalt", dim(0.26), roughness=0.30, coat_weight=0.4, coat_roughness=0.08,
                               emission_color=dim(0.78), emission_strength=0.42)
    # (a glossy water wall mirrors the big studio lights as hard-edged patches right under the glass: keep it satin)
    # (glow 0.45: enough to read as deep cobalt against the pale glass, as in the art, without lighting the
    # inside of the empty glass blue)
    water = common.principled("Jug_Water", dim(0.18), roughness=0.50, emission_color=dim(0.78), emission_strength=0.45)
    drop = common.principled("Jug_Drop", dim(0.38), roughness=0.06, coat_weight=1.0, coat_roughness=0.03,
                             emission_color=dim(0.78), emission_strength=0.35)
    return dict(glass=glass, handle=handle, water=water, drop=drop)


# ====================================================================== build ====
def _recalc_normals(ob):
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()


def _make(name, verts, faces, col, mat):
    ob = common.mesh_object(name, np.asarray(verts).tolist(), faces, col)
    _recalc_normals(ob)
    common.assign(ob, mat)
    return ob


def build(col):
    mats = materials()

    g = glass_arrays()
    glass = _make(GLASS, g["verts"], g["faces"], col, mats["glass"])
    body_g = glass.vertex_groups.new(name="body")
    lip_g = glass.vertex_groups.new(name="lip")
    lip = g["lip"]
    body_g.add([int(i) for i in np.nonzero(lip <= 1e-6)[0]], 1.0, "REPLACE")
    for i in np.nonzero(lip > 1e-6)[0]:
        w = float(min(lip[i], 1.0))
        lip_g.add([int(i)], w, "REPLACE")
        if w < 1.0 - 1e-6:
            body_g.add([int(i)], 1.0 - w, "REPLACE")

    h = handle_arrays()
    handle = _make(HANDLE, h["verts"], h["faces"], col, mats["handle"])
    rigbase.weight_all(handle, "body")

    keys = water_keys()
    water = _make(WATER, keys["Basis"], _water_topology()["faces"], col, mats["water"])
    rigbase.weight_all(water, "water")
    water.shape_key_add(name="Basis", from_mix=False)
    for name in FILL_KEYS + WAVE_KEYS:
        kb = water.shape_key_add(name=name, from_mix=False)
        kb.data.foreach_set("co", keys[name].astype(np.float32).ravel())
        if name.startswith("Wave"):
            kb.slider_min, kb.slider_max = -2.0, 2.0
        kb.value = 0.0
    water.data.update()

    d = drop_arrays()
    drop = _make(DROP, d["verts"], d["faces"], col, mats["drop"])
    rigbase.weight_all(drop, "drop")

    set_fill(DEFAULT_FILL)
    return {"objects": {ob.name: ob for ob in (glass, handle, water, drop)}}


def add_bones(arm):
    eb = arm.data.edit_bones
    viewer = Vector((0.0, -1.0, 0.0))

    lip = eb.new("lip")
    lip.head, lip.tail = Vector(LIP_HEAD), Vector(TIP)
    lip.parent, lip.use_connect = eb["body"], False
    lip.align_roll(viewer)                 # local Z = toward the viewer, local X = up and back, square to the lip

    drop = eb.new("drop")
    drop.head, drop.tail = Vector(DROP_TOP), Vector(DROP_TOP) + Vector((0.0, 0.0, -0.020))
    drop.parent, drop.use_connect = lip, False
    drop.use_inherit_rotation = False      # the drop hangs straight down whatever the lip does
    drop.inherit_scale = "NONE"
    drop.align_roll(viewer)                # local Y = down, local Z = toward the viewer, local X = -X

    water = eb.new("water")
    water.head, water.tail = Vector(C), Vector(C) + Vector((0.0, 0.0, 0.024))
    water.parent, water.use_connect = eb["cog"], False
    water.roll = 0.0                       # like cog: local X = X, local Y = up, local Z = toward the viewer


def setup_pose(arm):
    pb = arm.pose.bones
    pb["body"].rotation_mode = "XZY"       # see set_shell: one Euler channel per control
    pb["lip"].rotation_mode = "XYZ"
    pb["drop"].rotation_mode = "XYZ"
    pb["water"].rotation_mode = "XYZ"


# ============================================================ control helpers ====
def _key(target, paths, frame):
    if frame is not None:
        for path in paths:
            target.keyframe_insert(data_path=path, frame=frame)


def set_fill(fill, slosh=0.0, ripple=0.0, frame=None):
    """Water level: fill 0 (a puddle) .. 1 (full). slosh and ripple are the two waves, each about -1..1:
    slosh > 0 raises the water at the spout and lowers it at the handle; ripple is the lazy S of the
    brand art (ripple < 0 mirrors it). Sets the values of all twelve shape keys.

    The keys are cross-faded piecewise, so when the level changes over time call this on every frame
    (with frame=...) rather than keying only the two ends."""
    ob = bpy.data.objects[WATER]
    blocks = ob.data.shape_keys.key_blocks
    for name, value in fill_weights(fill, slosh, ripple).items():
        blocks[name].value = value
        _key(blocks[name], ("value",), frame)
    ob["fill"], ob["slosh"], ob["ripple"] = float(fill), float(slosh), float(ripple)


def set_shell(arm, tip_up=0.0, toward_viewer=0.0, twist=0.0, frame=None):
    """Turn the glass shell (with handle, lip and drop) about BODY_C. Angles in radians.

    The spout is aimed like a compass needle: tip_up is its elevation (> 0 raises the spout, in the
    screen plane when toward_viewer is 0) and toward_viewer its bearing (> 0 swings the spout toward
    the camera, -Y). twist rolls the shell about its own spout axis (> 0 leans the opening toward
    the viewer). Eyes, legs and water do not follow: they hang from cog."""
    pb = arm.pose.bones["body"]
    pb.rotation_mode = "XZY"               # twist (X) first, then tip (Z), then bearing (Y)
    pb.rotation_euler = (twist, toward_viewer, -tip_up)
    _key(pb, ("rotation_euler",), frame)


def set_lip(arm, up=0.0, side=0.0, frame=None):
    """Flex the pouring lip. up > 0 curls the tip upward, side > 0 swings it toward the viewer.
    Radians; the weights are made for about +/-25 degrees (0.44)."""
    pb = arm.pose.bones["lip"]
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = (side, 0.0, -up)
    _key(pb, ("rotation_euler",), frame)


def set_drop(arm, stretch=1.0, swing=0.0, fall=0.0, size=1.0, frame=None):
    """The drop under the lip. stretch scales its length (volume is kept), swing is a pendulum angle
    in the screen plane (radians, > 0 swings the drop's bottom away from the body, to -X) and fall
    is how many metres it has dropped below the lip (straight down in the world, whatever the shell
    does; negative values lift it above the tip). size scales the whole drop about the point it
    hangs from: 0 hides it (a drop always hangs down, so hide it while the spout points up), and
    0 -> 1 lets a new drop swell at the tip."""
    pb = arm.pose.bones["drop"]
    pb.rotation_mode = "XYZ"
    side = size / math.sqrt(max(stretch, 1e-4))
    pb.scale = (side, size * stretch, side)
    pb.rotation_euler = (0.0, 0.0, -swing)
    pb.location = (0.0, fall, 0.0)
    _key(pb, ("scale", "rotation_euler", "location"), frame)


def set_water(arm, tilt_spout=0.0, tilt_viewer=0.0, frame=None):
    """Tilt the whole water body about BODY_C (radians). tilt_spout > 0 raises the water at the spout,
    tilt_viewer > 0 raises it on the viewer's side. Exact at any fill (the water is a ball segment),
    so this is the tool for big sloshes; the Wave_Slosh shape key is for small ones."""
    pb = arm.pose.bones["water"]
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = (-tilt_viewer, 0.0, -tilt_spout)
    _key(pb, ("rotation_euler",), frame)


def max_level_fill(tilt, margin=math.radians(2.0)):
    """Highest fill at which level water still lies entirely on the spherical part of a shell whose
    opening axis leans `tilt` radians from vertical (for set_shell: acos(cos(tip_up) * cos(twist)))."""
    lat = LAT_MAX - margin - abs(tilt)
    z = C[2] + RW * math.sin(max(lat, -math.pi / 2))
    return min(max((z - spec.WATER_MIN_Z) / (spec.WATER_MAX_Z - spec.WATER_MIN_Z), 0.0), 1.0)


def settle_water(arm, fill=None, margin=math.radians(2.0), frame=None):
    """Keep the water inside a tipped shell. Level water only fits while its waterline stays on the
    spherical part of the shell (see max_level_fill). Beyond that this leans the water bone with the
    shell by the smallest angle that brings the waterline back onto the sphere, as the concept art
    does in its tipped poses. Call it after set_shell and set_fill. Returns the lean in radians."""
    if fill is None:
        fill = bpy.data.objects[WATER].get("fill", DEFAULT_FILL)
    bpy.context.view_layer.update()
    pb = arm.pose.bones
    rest = arm.data.bones["water"].matrix_local
    up = (pb["cog"].matrix.to_3x3() @ arm.data.bones["cog"].matrix_local.to_3x3().inverted()) @ Vector((0.0, 0.0, 1.0))
    axis = (pb["body"].matrix.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()     # the shell's opening axis
    tilt = up.angle(axis)
    allowed = max(LAT_MAX - margin - water_lat(fill), 0.0)
    lean = max(tilt - allowed, 0.0)
    rot = Matrix.Rotation(lean, 3, up.cross(axis).normalized()) if lean > 1e-6 else Matrix.Identity(3)
    base = pb["cog"].matrix.to_3x3() @ arm.data.bones["cog"].matrix_local.to_3x3().inverted() @ rest.to_3x3()
    m = (rot @ base).to_4x4()
    m.translation = pb["water"].matrix.translation
    pb["water"].matrix = m
    _key(pb["water"], ("rotation_euler",), frame)
    return lean
