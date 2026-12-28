"""Offline study of the leg hose skinning (no Blender needed, numpy only).

Run with Blender's bundled Python:  <blender>/4.5/python/bin/python3.11 tools/boots_hose_proto.py

Compares weight profiles and aim strategies for the rubber-hose leg under linear blend skinning,
in the sagittal (y, z) plane, and prints for each test pose:
  thick   thinnest cross-section of the visible hose, as a fraction of the rest diameter
  fold    smallest centre-line bend radius divided by the hose radius (below 1 the inside folds)
  gap     smallest clearance between hose and cuff opening, in mm (negative = intersecting)
  kink    largest direction change between neighbouring rings, in degrees
Units are millimetres. y is forward-negative as in the character, z is up.
"""
import math
import os
import sys
import zlib
import struct

import numpy as np

HIP = np.array([0.0, 52.0])
ANKLE = np.array([0.0, 30.0])
R = 6.8
R_OPEN = 8.4          # cuff opening radius
LIP_Z = 39.2          # height (boot frame) where the inner lip starts to flare
TOP_Z = 40.0


def rot(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s], [s, c]])


def aim_rot(rest_dir, new_dir):
    a0 = math.atan2(rest_dir[1], rest_dir[0])
    a1 = math.atan2(new_dir[1], new_dir[0])
    d = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
    return rot(d), d


def smoothstep(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def make_weights(kind, z, e0z, mid_z=None):
    """Return (w_hip, w_mid, w_foot) for a ring at rest height z."""
    if z <= e0z:
        return 0.0, 0.0, 1.0
    if z >= HIP[1]:
        return 1.0, 0.0, 0.0
    tau = (z - e0z) / (HIP[1] - e0z)          # 0 at the cuff exit, 1 at the hip
    if kind == "linear":
        w = tau
    elif kind == "smooth":
        w = smoothstep(tau)
    elif kind == "quad":
        w = tau * tau
    elif kind == "mix":                        # eased at the foot end, nearly linear at the hip end
        w = 0.5 * smoothstep(tau) + 0.5 * tau * tau * (2 - tau)
    elif kind == "ease":                       # tau^2 (3 - tau) / 2 : zero slope at the foot, slope 1.5 at the hip
        w = tau * tau * (3 - tau) / 2
    elif kind == "bern":
        return tau * tau, 2 * tau * (1 - tau), (1 - tau) ** 2
    elif kind == "mid":
        # three bones: hip, mid, foot with smooth hat functions
        if tau >= 0.5:
            wh = smoothstep((tau - 0.5) / 0.5)
            return wh, 1 - wh, 0.0
        wm = smoothstep(tau / 0.5)
        return 0.0, wm, 1 - wm
    else:
        raise ValueError(kind)
    return w, 0.0, 1 - w


def solve(pose, kind="smooth", e0z=36.0, aim_d=0.0, nrings=40, mid_mode="half"):
    """pose: dict(dy, dz, pitch, hip_dz).  Returns ring centres, left/right edges, and frames."""
    hip = HIP + np.array([0.0, pose.get("hip_dz", 0.0)])
    Rf = rot(-pose.get("pitch", 0.0))          # pitch > 0 lifts the toe (toe is at -y): up tilts to +y
    ankle = ANKLE + np.array([pose.get("dy", 0.0), pose.get("dz", 0.0)])
    E0 = np.array([0.0, e0z])
    foot = lambda p: ankle + Rf @ (p - ANKLE)
    E = foot(E0)
    P = foot(E0 + np.array([0.0, aim_d]))      # aim point: above the cuff exit along the shaft axis
    Rh, ah = aim_rot(E0 + np.array([0.0, aim_d]) - HIP, P - hip)
    hipx = lambda p: hip + Rh @ (p - HIP)
    # mid bone: location halfway between hip and cuff exit, rotation halfway
    M0 = (HIP + E0) / 2
    af = -pose.get("pitch", 0.0)
    if mid_mode == "half":
        Rm = rot((ah + af) / 2)
        M = (hip + E) / 2
    elif mid_mode == "v3":                     # 0.75 * (point L/3 up the shaft axis) + 0.25 * hip
        Rm = rot((ah + af) / 2)
        V = foot(E0 + np.array([0.0, (HIP[1] - e0z) / 3]))
        M = 0.75 * V + 0.25 * hip
    else:                                      # "bez": middle of the quadratic Bezier hip -> P -> E
        Rm = rot((ah + af) / 2)
        M = 0.25 * hip + 0.5 * P + 0.25 * E
    midx = lambda p: M + Rm @ (p - M0)
    zs = np.linspace(27.5, HIP[1], nrings)
    out = []
    for z in zs:
        wh, wm, wf = make_weights(kind, z, e0z)
        pts = []
        for x in (-R, 0.0, R):
            p = np.array([x, z])
            pts.append(wh * hipx(p) + wm * midx(p) + wf * foot(p))
        out.append(pts)
    return dict(rings=np.array(out), zs=zs, foot=foot, Rf=Rf, ankle=ankle, hip=hip, E=E, e0z=e0z)


def metrics(sol):
    rings = sol["rings"]
    c = rings[:, 1]
    zs = sol["zs"]
    vis = zs >= 39.5                       # roughly the part that can be seen above the cuff
    # thickness perpendicular to the local centre line
    tang = np.gradient(c, axis=0)
    tang /= np.linalg.norm(tang, axis=1)[:, None] + 1e-12
    nrm = np.stack([-tang[:, 1], tang[:, 0]], axis=1)
    half_l = np.abs(np.einsum("ij,ij->i", rings[:, 0] - c, nrm))
    half_r = np.abs(np.einsum("ij,ij->i", rings[:, 2] - c, nrm))
    thick = ((half_l + half_r) / (2 * R))[vis].min()
    # bend radius of the centre line
    seg = np.diff(c, axis=0)
    seglen = np.linalg.norm(seg, axis=1)
    ang = np.arctan2(seg[:, 1], seg[:, 0])
    dang = np.abs(np.diff(np.unwrap(ang)))
    with np.errstate(divide="ignore"):
            rad = (0.5 * (seglen[1:] + seglen[:-1])) / np.maximum(dang, 1e-9)
    above = zs[1:-1] >= 40.3               # only where the hose can be seen (above the lip)
    fold = (rad[above].min()) / R
    kink = math.degrees(dang[above].max())
    exit_kink = math.degrees(dang[~above].max())
    # clearance in the cuff: express ring edges in the boot frame
    Rf, ankle = sol["Rf"], sol["ankle"]
    gap = 99.0
    for pts in rings:
        for p in (pts[0], pts[2]):
            q = Rf.T @ (p - ankle) + ANKLE
            if 30.0 <= q[1] <= TOP_Z:
                open_r = R_OPEN if q[1] <= LIP_Z else R_OPEN + 1.6 * (1 - math.sqrt(max(0.0, 1 - ((q[1] - LIP_Z) / (TOP_Z - LIP_Z)) ** 2)))
                gap = min(gap, open_r - abs(q[0]))
    stretch = np.linalg.norm(sol["ankle"] - sol["hip"]) / 22.0
    return thick, fold, gap, kink, stretch, exit_kink


POSES = {
    "rest": dict(),
    "pitch+60": dict(pitch=math.radians(60)),
    "pitch-60": dict(pitch=math.radians(-60)),
    "pitch+30": dict(pitch=math.radians(30)),
    "tiptoe": dict(pitch=math.radians(-45), dy=6, dz=14, hip_dz=16),
    "heel strike": dict(pitch=math.radians(30), dy=-26, dz=5, hip_dz=-2),
    "push off": dict(pitch=math.radians(-40), dy=24, dz=12, hip_dz=-2),
    "flat fwd 20": dict(dy=-20),
    "flat fwd 30": dict(dy=-30, hip_dz=4),
    "stretch 2.5": dict(dz=-33),
    "squash 0.6": dict(dz=8.8),
    "squash+pitch": dict(dz=8.8, pitch=math.radians(25)),
    "stretch+pitch": dict(dz=-25, pitch=math.radians(45)),
    "kick": dict(dy=-30, dz=22, pitch=math.radians(70)),
}


# ------------------------------------------------------------- tiny plotter ----
def png(path, img):
    h, w, _ = img.shape
    raw = b"".join(b"\x00" + img[y].tobytes() for y in range(h))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def line(img, a, b, col, sc, org):
    n = int(max(abs(b[0] - a[0]), abs(b[1] - a[1])) * sc) + 2
    for t in np.linspace(0, 1, n):
        p = a + (b - a) * t
        x = int(org[0] + p[0] * sc)
        y = int(org[1] - p[1] * sc)
        if 0 <= x < img.shape[1] and 0 <= y < img.shape[0]:
            img[y, x] = col


def draw(sol, size=300, sc=4.4):
    img = np.full((size, size, 3), 245, np.uint8)
    org = (size * 0.62, size * 1.02)
    rings = sol["rings"]
    for i in range(len(rings) - 1):
        for k in (0, 2):
            line(img, rings[i, k], rings[i + 1, k], (200, 40, 30), sc, org)
        line(img, rings[i, 1], rings[i + 1, 1], (240, 170, 160), sc, org)
    for i in range(0, len(rings), 3):
        line(img, rings[i, 0], rings[i, 2], (230, 120, 110), sc, org)
    foot = sol["foot"]
    # cuff walls (boot frame): inner wall, lip, outer
    for sx in (-1, 1):
        prof = [(R_OPEN, 30.0), (R_OPEN, LIP_Z), (9.0, 39.8), (10.0, 40.0), (11.2, 39.5), (11.6, 38.3), (11.6, 34.6), (9.7, 33.0), (10.2, 14.0)]
        for a, b in zip(prof[:-1], prof[1:]):
            line(img, foot(np.array([sx * a[0], a[1]])), foot(np.array([sx * b[0], b[1]])), (40, 40, 60), sc, org)
    # sole line
    line(img, foot(np.array([-34.0, 0.0])), foot(np.array([18.0, 0.0])), (40, 40, 60), sc, org)
    line(img, foot(np.array([-34.0, 0.0])), foot(np.array([-33.0, 12.0])), (40, 40, 60), sc, org)
    # belly
    c = np.array([0.0, 104.0 + sol["hip"][1] - HIP[1]])
    for a in np.linspace(-2.2, -0.94, 200):
        p = c + 58 * np.array([math.cos(a), math.sin(a)])
        x = int(org[0] + p[0] * sc); y = int(org[1] - p[1] * sc)
        if 0 <= x < size and 0 <= y < size:
            img[y, x] = (60, 90, 220)
    return img


if __name__ == "__main__":
    L36, L37, L38 = 16.0, 15.0, 14.0
    variants = [
        ("2-bone ease  e37.5 d0", dict(kind="ease", e0z=37.5, aim_d=0.0)),
        ("bern v3 e37.5 d0", dict(kind="bern", e0z=37.5, aim_d=0.0, mid_mode="v3")),
        ("bern v3 e37.5 dL/4", dict(kind="bern", e0z=37.5, aim_d=14.5 / 4, mid_mode="v3")),
    ]
    sel = sys.argv[1:] or None
    sheets = []
    for name, kw in variants:
        print(f"\n== {name}")
        print(f"{'pose':16s} {'thick':>6s} {'fold':>6s} {'gap':>6s} {'kink':>6s} {'len':>5s} {'exitk':>6s}")
        row = []
        for pname, pose in POSES.items():
            sol = solve(pose, **kw)
            t, f, g, k, s, ek = metrics(sol)
            flag = " <--" if (t < 0.8 or f < 1.0 or g < 0.0) else ""
            print(f"{pname:16s} {t:6.2f} {min(f, 99):6.2f} {g:6.2f} {k:6.1f} {s:5.2f} {ek:6.1f}{flag}")
            row.append(draw(sol))
        sheets.append(np.concatenate(row, axis=1))
    out = os.path.join(os.path.dirname(__file__), "..", "out", "boots", "proto_hose.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    png(out, np.concatenate(sheets, axis=0))
    print("WROTE", os.path.abspath(out))
