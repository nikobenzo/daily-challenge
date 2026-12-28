"""Checks of the body's numpy geometry that need no Blender (bpy is stubbed).

  <blender>/4.5/python/bin/python3.11 tools/body_geomtest.py

Prints sizes, extents and fit errors of jug/parts/body.py. Used while tuning; the checks that need
the rig are in tools/body_check.py.
"""
import math
import os
import sys
import types
from unittest import mock

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.modules.setdefault("bpy", mock.MagicMock())
mu = types.ModuleType("mathutils")
mu.Vector = mu.Matrix = mock.MagicMock()
sys.modules.setdefault("mathutils", mu)

from jug import spec  # noqa: E402
from jug.parts import body  # noqa: E402

mm = 1000.0
C = body.C


def tris(faces):
    return sum(len(f) - 2 for f in faces)


def quality(verts, faces, name):
    """Worst corner angles and edge ratios of the quads."""
    q = np.array([f for f in faces if len(f) == 4])
    P = verts[q]
    worst_lo, worst_hi, ratio = 180.0, 0.0, 0.0
    e = [np.linalg.norm(P[:, (i + 1) % 4] - P[:, i], axis=1) for i in range(4)]
    for i in range(4):
        a = P[:, (i + 1) % 4] - P[:, i]
        b = P[:, (i - 1) % 4] - P[:, i]
        ang = np.degrees(np.arccos(np.clip((a * b).sum(1) / (np.linalg.norm(a, axis=1) * np.linalg.norm(b, axis=1) + 1e-30), -1, 1)))
        worst_lo, worst_hi = min(worst_lo, ang.min()), max(worst_hi, ang.max())
    emax, emin = np.max(e, axis=0), np.min(e, axis=0)
    ratio = (emax / np.maximum(emin, 1e-12))
    print(f"  {name}: quad corners {worst_lo:.0f}..{worst_hi:.0f} deg, edge {min(x.min() for x in e) * mm:.2f}..{max(x.max() for x in e) * mm:.2f} mm,"
          f" aspect median {np.median(ratio):.1f} max {ratio.max():.1f}")


print("== glass")
g = body.glass_arrays()
V = g["verts"]
print("  verts", len(V), "tris", tris(g["faces"]), "nan", int(np.isnan(V).sum()))
print("  extent x %.2f..%.2f  y %.2f..%.2f  z %.2f..%.2f mm" % (V[:, 0].min() * mm, V[:, 0].max() * mm, V[:, 1].min() * mm,
                                                                 V[:, 1].max() * mm, V[:, 2].min() * mm, V[:, 2].max() * mm))
tipv = V[np.argmin(V[:, 0])]
print("  tip vertex", np.round(tipv * mm, 2), "spec tip", np.round(np.array(spec.SPOUT_TIP) * mm, 2))
apex = V[g["apex_row"]]
back = apex[body.N_SEG // 2]
print("  rim apex at handle side", np.round(back * mm, 2), "spec", round(spec.RIM_R * mm, 2), round(spec.RIM_Z * mm, 2))
print("  symmetry: max |y(j)+y(N-j)| %.2e" % np.abs(V[g["apex_row"]][1:, 1] + V[g["apex_row"]][1:][::-1, 1]).max())
# exact sphere below the limit latitude
rad = np.linalg.norm(V - C, axis=1)
lat = np.arcsin((V[:, 2] - C[2]) / rad)
low = lat <= body.LAT_MAX + 1e-9
outer_like = rad > body.R - 0.5 * body.T
err_o = np.abs(rad[low & outer_like] - body.R).max()
print("  outer skin below 40 deg: max |r-R| = %.2e m  (verts %d)" % (err_o, int((low & outer_like).sum())))
print("  lip weight on verts with lat<=40deg: max %.3g ; lip weights>0: %d verts, max %.3f" % (
    g["lip"][low].max(), int((g["lip"] > 0).sum()), g["lip"].max()))
# neck stays outside the sphere
outer = g["outer"]
ro = np.linalg.norm(outer - C, axis=2)
print("  neck outer rows: min r-R = %.3f mm (must be >= 0)" % ((ro.min() - body.R) * mm))
# wall thickness actually achieved (distance inner vertex to nearest outer vertex is a rough check)
th = np.linalg.norm(outer - g["inner"], axis=2)
print("  wall thickness neck %.2f..%.2f mm" % (th.min() * mm, th.max() * mm))
# skew of the columns
nk = g["neck"]
psi = np.arctan2(-nk["apex"][:, 1], -nk["apex"][:, 0])
skew = np.degrees((psi - g["phi"] + np.pi) % (2 * np.pi) - np.pi)
print("  column skew (rim azimuth - sphere azimuth): max %.1f deg at column %d" % (np.abs(skew).max(), int(np.argmax(np.abs(skew)))))
rim_edge = np.linalg.norm(np.roll(apex, -1, axis=0) - apex, axis=1)
print("  rim edge length %.2f..%.2f mm ; first columns (tip):" % (rim_edge.min() * mm, rim_edge.max() * mm),
      np.round(rim_edge[:8] * mm, 2))
print("  rim apex xyz for columns 0..14 (mm):")
for j in range(0, 15):
    print("    j=%2d phi=%6.1f  x=%7.2f y=%7.2f z=%7.2f  t=%.2f  sh=%.2f" % (
        j, math.degrees(g["phi"][j]), apex[j, 0] * mm, apex[j, 1] * mm, apex[j, 2] * mm, nk["t"][j] * mm, nk["sh"][j]))
print("  keel profile (column 0) outer r,z ; inner r,z:")
for k in range(body.K_NECK + 1):
    print("    k=%2d  %6.2f %7.2f   %6.2f %7.2f" % (k, -outer[k, 0, 0] * mm, outer[k, 0, 2] * mm, -g["inner"][k, 0, 0] * mm, g["inner"][k, 0, 2] * mm))
print("  back profile (handle side) outer r,z:")
h2 = body.N_SEG // 2
print("    " + "  ".join("%.2f,%.2f" % (outer[k, h2, 0] * mm, outer[k, h2, 2] * mm) for k in range(body.K_NECK + 1)))
quality(V, g["faces"], "glass")
# inner skin must not fold: inner rows keep their order across the channel (y of inner at k for small j has same sign as outer)
inn = g["inner"]
fold = (np.sign(inn[:, 1:h2, 1]) != np.sign(outer[:, 1:h2, 1])) & (np.abs(outer[:, 1:h2, 1]) > 1e-6)
print("  inner skin crosses the mid-plane (fold) at %d vertices" % int(fold.sum()))

print("== handle")
h = body.handle_arrays()
H = h["verts"]
print("  verts", len(H), "tris", tris(h["faces"]), "nan", int(np.isnan(H).sum()))
print("  extent x %.2f..%.2f  y %.2f..%.2f  z %.2f..%.2f mm ; reach %.2f (spec %.2f)" % (
    H[:, 0].min() * mm, H[:, 0].max() * mm, H[:, 1].min() * mm, H[:, 1].max() * mm, H[:, 2].min() * mm, H[:, 2].max() * mm,
    h["reach"] * mm, spec.HANDLE_REACH * mm))
print("  top foot z %.2f..%.2f (rim apex %.2f) ; bottom foot z %.2f..%.2f" % (
    h["top_foot"][:, 2].min() * mm, h["top_foot"][:, 2].max() * mm, spec.RIM_Z * mm,
    h["bot_foot"][:, 2].min() * mm, h["bot_foot"][:, 2].max() * mm))
print("  top foot |y| max %.2f ; bottom foot |y| max %.2f" % (np.abs(h["top_foot"][:, 1]).max() * mm, np.abs(h["bot_foot"][:, 1]).max() * mm))
rr = np.linalg.norm(H - C, axis=1)
print("  handle verts inside inner sphere radius (R-T): %d  (min r = %.2f mm, R-T = %.2f)" % (
    int((rr < body.R - body.T).sum()), rr.min() * mm, (body.R - body.T) * mm))
quality(H, h["faces"], "handle")

print("== water")
topo = body._water_topology()
keys = body.water_keys()
print("  verts", topo["count"], "tris", tris(topo["faces"]), "keys", len(keys))
wall = topo["kind"] == 1
allw = topo["kind"] <= 1
worst = {}
for fill in np.linspace(0, 1, 41):
    for sl, rp in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1)):
        P = body.water_blend(fill, sl, rp)
        e = np.linalg.norm(P[allw] - C, axis=1) - body.RW
        key = (sl, rp)
        lo, hi = worst.get(key, (0.0, 0.0))
        worst[key] = (min(lo, e.min()), max(hi, e.max()))
print("  wall radial error of the blended keys over all fills (mm, - = air gap side, + = toward outer skin):")
print("    room: %.2f mm inward before an air gap, %.2f mm outward before poke-through" % ((body.RW - (body.R - body.T)) * mm, (body.R - body.RW) * mm))
for key, (lo, hi) in worst.items():
    print("    slosh %+d ripple %+d : %+.3f .. %+.3f" % (key[0], key[1], lo * mm, hi * mm))
# waterline height error versus the exact shape
con = topo["contact"]
worst_z = 0.0
for fill in np.linspace(0, 1, 41):
    for sl, rp in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        gain = body.wave_gain(fill, sl, rp)
        worst_z = max(worst_z, np.abs(body.water_blend(fill, sl, rp)[con, 2] - body.water_positions(fill, sl * gain, rp * gain)[con, 2]).max())
print("  waterline height error vs exact shape: %.3f mm" % (worst_z * mm))
for fill in (0.0, 0.4, 0.79, 1.0):
    P = body.water_blend(fill)
    print("  fill %.2f: surface z %.2f (want %.2f), waterline radius %.2f mm, lat %.1f deg" % (
        fill, P[con, 2].mean() * mm, body.water_level(fill) * mm, np.hypot(P[con, 0], P[con, 1]).mean() * mm, math.degrees(body.water_lat(fill))))
# wall rings keep their order (no fold) under waves
bad = 0
for fill in np.linspace(0, 1, 21):
    for sl, rp in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1)):
        P = body.water_blend(fill, sl, rp)
        z = P[wall, 2].reshape(len(body.W_WALL), body.N_WATER)
        bad += int((np.diff(z, axis=0) <= 0).sum())
print("  wall rings out of order under waves: %d" % bad)
quality(body.water_blend(0.79), topo["faces"], "water@0.79")
quality(body.water_blend(0.0), topo["faces"], "water@0.00")

print("== drop")
d = body.drop_arrays()
D = d["verts"]
print("  verts", len(D), "tris", tris(d["faces"]), " z %.2f..%.2f  r max %.2f mm" % (
    D[:, 2].min() * mm, D[:, 2].max() * mm, np.hypot(D[:, 0] - body.DROP_TOP[0], D[:, 1]).max() * mm))

total = tris(g["faces"]) + tris(h["faces"]) + tris(topo["faces"]) + tris(d["faces"])
print("== total triangles", total, "(budget 25000)")
print("== level-water limit: tilt 50 deg -> max fill %.2f ; tilt 30 -> %.2f ; tilt 20 -> %.2f ; tilt 0 -> %.2f" % (
    body.max_level_fill(math.radians(50)), body.max_level_fill(math.radians(30)), body.max_level_fill(math.radians(20)), body.max_level_fill(0.0)))
