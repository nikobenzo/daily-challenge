"""Numbers for the lip of the jug: where the columns of the glass run and how good the quads are.

Runs outside Blender with Blender's bundled Python (numpy only):
    <python> tools/body_lipdiag.py [cols]
"""
import os
import sys
import types
from unittest import mock

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.modules.setdefault("bpy", mock.MagicMock())
_m = types.ModuleType("mathutils")
_m.Vector = _m.Matrix = mock.MagicMock()
sys.modules.setdefault("mathutils", _m)

from jug.parts import body  # noqa: E402


def quad_stats(P):
    mn = np.full(len(P), 180.0)
    mx = np.zeros(len(P))
    for i in range(4):
        a = P[:, (i + 1) % 4] - P[:, i]
        b = P[:, (i - 1) % 4] - P[:, i]
        c = (a * b).sum(1) / (np.linalg.norm(a, axis=1) * np.linalg.norm(b, axis=1))
        ang = np.degrees(np.arccos(np.clip(c, -1, 1)))
        mn = np.minimum(mn, ang)
        mx = np.maximum(mx, ang)
    e = np.stack([np.linalg.norm(P[:, (q + 1) % 4] - P[:, q], axis=1) for q in range(4)], 1)
    return mn, mx, e


def grid_quads(G):
    """Quads of a (rows, N, 3) grid that is periodic in the second index: (rows-1, N, 4, 3)."""
    Gn = np.roll(G, -1, axis=1)
    return np.stack([G[:-1], Gn[:-1], Gn[1:], G[1:]], axis=2)


def main():
    cols = int(sys.argv[1]) if len(sys.argv) > 1 else 8
    g = body.glass_arrays()
    for name in ("outer", "inner"):
        G = g[name][-(body.K_NECK + 1):]
        Q = grid_quads(G)
        mn, mx, e = quad_stats(Q.reshape(-1, 4, 3))
        mn = mn.reshape(Q.shape[:2])
        mx = mx.reshape(Q.shape[:2])
        asp = (e.max(1) / e.min(1)).reshape(Q.shape[:2])
        print("== %s skin, neck rows: corner<40: %d  >145: %d  min %.0f  max %.0f  aspect max %.1f  min edge %.2f mm"
              % (name, (mn < 40).sum(), (mx > 145).sum(), mn.min(), mx.max(), asp.max(), e.min() * 1e3))
        print("   min corner per quad (rows k = sphere..rim down the page, columns j = 0..%d across):" % (cols - 1))
        for k in range(Q.shape[0]):
            print("   k%-2d " % k + " ".join("%3.0f" % v for v in mn[k, :cols]))
        print("   plan position a,|y| and height z in mm:")
        for j in range(cols):
            print("   j%-2d " % j + " ".join("%4.1f,%4.1f,%5.1f" % (-G[k, j, 0] * 1e3, abs(G[k, j, 1]) * 1e3, G[k, j, 2] * 1e3)
                                             for k in range(G.shape[0])))


main()
