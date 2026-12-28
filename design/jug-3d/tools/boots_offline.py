"""Preview the boot and leg meshes without Blender: a small numpy z-buffer renderer.

  <blender>/4.5/python/bin/python3.11 tools/boots_offline.py [views] [--wire] [--size N]

Imports the plain-Python geometry from jug/parts/boots.py (bpy is stubbed out), prints
measurements and triangle counts, and writes out/boots/offline_<view>.png. Back faces are drawn
blue, so a flipped face is easy to spot. Use it to judge shape and topology; use Blender for the
real renders.
"""
import math
import os
import struct
import sys
import types
import zlib

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, ROOT)
for name in ("bpy", "mathutils"):
    sys.modules.setdefault(name, types.ModuleType(name))
sys.modules["mathutils"].Vector = object
sys.modules["mathutils"].Matrix = object

from jug.parts import boots  # noqa: E402


def png(path, img):
    h, w, _ = img.shape
    raw = b"".join(b"\x00" + img[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def view_matrix(az, el):
    """Rows: screen right, screen up, towards the camera. az/el as in common.VIEWS (degrees)."""
    az, el = math.radians(az), math.radians(el)
    d = np.array([math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)])
    up = np.array([0.0, 0.0, 1.0]) if abs(el) < math.radians(85) else np.array([0.0, 1.0, 0.0])
    right = np.cross(up, d)
    right /= np.linalg.norm(right)
    return np.stack([right, np.cross(d, right), d])


def vertex_normals(verts, tris):
    n = np.zeros_like(verts)
    fn = np.cross(verts[tris[:, 1]] - verts[tris[:, 0]], verts[tris[:, 2]] - verts[tris[:, 0]])
    for k in range(3):
        np.add.at(n, tris[:, k], fn)
    return n / (np.linalg.norm(n, axis=1)[:, None] + 1e-20)


def render(verts, tris, normals, R, size=520, scale=8.0, centre=(0, -8, 18), wire=None, ss=2):
    W = H = size * ss
    sc = scale * ss
    v = (verts - np.array(centre)) @ R.T
    nv = normals @ R.T
    sx = W / 2 + v[:, 0] * sc
    sy = H / 2 - v[:, 1] * sc
    zbuf = np.full((H, W), -1e9)
    img = np.full((H, W, 3), 0.953)
    light = np.array([-0.45, 0.62, 0.64])
    light /= np.linalg.norm(light)
    half = light + np.array([0, 0, 1.0])
    half /= np.linalg.norm(half)
    base = np.array([0.93, 0.22, 0.15])
    order = np.arange(len(tris))
    for t in order:
        i0, i1, i2 = tris[t]
        x0, y0, x1, y1, x2, y2 = sx[i0], sy[i0], sx[i1], sy[i1], sx[i2], sy[i2]
        minx, maxx = int(max(0, math.floor(min(x0, x1, x2)))), int(min(W - 1, math.ceil(max(x0, x1, x2))))
        miny, maxy = int(max(0, math.floor(min(y0, y1, y2)))), int(min(H - 1, math.ceil(max(y0, y1, y2))))
        if minx > maxx or miny > maxy:
            continue
        area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(area) < 1e-9:
            continue
        xs = np.arange(minx, maxx + 1) + 0.5
        ys = np.arange(miny, maxy + 1) + 0.5
        X, Y = np.meshgrid(xs, ys)
        w0 = ((x1 - X) * (y2 - Y) - (x2 - X) * (y1 - Y)) / area
        w1 = ((x2 - X) * (y0 - Y) - (x0 - X) * (y2 - Y)) / area
        w2 = 1.0 - w0 - w1
        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        if not inside.any():
            continue
        z = w0 * v[i0, 2] + w1 * v[i1, 2] + w2 * v[i2, 2]
        sub = zbuf[miny:maxy + 1, minx:maxx + 1]
        hit = inside & (z > sub)
        if not hit.any():
            continue
        sub[hit] = z[hit]
        front = area < 0          # screen y is flipped, so anticlockwise triangles have negative area
        if front:
            n = (w0[..., None] * nv[i0] + w1[..., None] * nv[i1] + w2[..., None] * nv[i2])
            n /= np.linalg.norm(n, axis=2)[..., None] + 1e-20
            diff = np.clip(n @ light, 0, 1)
            spec = np.clip(n @ half, 0, 1) ** 40
            col = base * (0.30 + 0.72 * diff)[..., None] + 0.22 * spec[..., None]
        else:
            col = np.broadcast_to(np.array([0.15, 0.25, 0.75]), w0.shape + (3,))
        img[miny:maxy + 1, minx:maxx + 1][hit] = col[hit]
    if wire is not None:
        for a, b in wire:
            if v[a, 2] + v[b, 2] < 0 and False:
                continue
            n = int(max(abs(sx[b] - sx[a]), abs(sy[b] - sy[a]))) + 2
            ts = np.linspace(0, 1, n)
            px = (sx[a] + (sx[b] - sx[a]) * ts).astype(int)
            py = (sy[a] + (sy[b] - sy[a]) * ts).astype(int)
            pz = v[a, 2] + (v[b, 2] - v[a, 2]) * ts
            ok = (px >= 0) & (px < W) & (py >= 0) & (py < H)
            px, py, pz = px[ok], py[ok], pz[ok]
            vis = pz >= zbuf[py, px] - 0.05
            img[py[vis], px[vis]] = img[py[vis], px[vis]] * 0.35
    img = img.reshape(size, ss, size, ss, 3).mean(axis=(1, 3))
    return (np.clip(img, 0, 1) * 255).astype(np.uint8)


def triangulate(faces):
    tris = []
    for f in faces:
        for i in range(1, len(f) - 1):
            tris.append((f[0], f[i], f[i + 1]))
    return np.array(tris, dtype=np.int64)


VIEWS = {
    "side": (90, 6), "side_in": (-90, 6), "front": (0, 8), "back": (180, 8), "quarter": (40, 14),
    "quarter_b": (140, 14), "top": (0, 80), "under": (0, -89), "under_q": (35, -35), "low": (60, 2),
}

if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    wire_on = "--wire" in sys.argv
    size = int(sys.argv[sys.argv.index("--size") + 1]) if "--size" in sys.argv else 520
    names = args[0].split(",") if args else ["side", "quarter", "front", "quarter_b", "top", "under_q"]

    d = boots.design_meshes()
    boot, leg, info = d["boot"], d["leg"], d["info"]
    bv = np.array(boot.verts)
    print("BOOT verts", len(boot.verts), "tris", boot.triangles(), " LEG verts", len(leg.verts), "tris", leg.triangles(),
          " -> both sides", 2 * (boot.triangles() + leg.triangles()))
    for tag in ("upper", "lugs", "panel"):
        ids = {i for i, t in enumerate(boot.tags) if t == tag}
        print(f"  {tag:6s} tris", sum(len(f) - 2 for f in boot.faces if f[0] in ids))
    print("  bounds x %.2f..%.2f  y %.2f..%.2f  z %.3f..%.2f" % (bv[:, 0].min(), bv[:, 0].max(), bv[:, 1].min(),
                                                                 bv[:, 1].max(), bv[:, 2].min(), bv[:, 2].max()))
    print("  length %.2f (spec %.1f)  width %.2f (spec %.1f)  height %.2f (spec %.1f)" % (
        bv[:, 1].max() - bv[:, 1].min(), boots.LEN, bv[:, 0].max() - bv[:, 0].min(), boots.WID, bv[:, 2].max(), boots.TOP))
    print("  welt ledge width (hem inset) %.2f..%.2f   shaft radius %.2f" % (min(info["hem_rho"]), max(info["hem_rho"]), info["r_shaft"]))
    print("  vertices on the ground (z == 0):", int((bv[:, 2] == 0.0).sum()), " below:", int((bv[:, 2] < 0).sum()))
    tw = np.array([boots.toe_weight(p) for p in boot.verts])
    print("  toe weight: %d rigid foot, %d rigid toe, %d blended" % ((tw < 1e-4).sum(), (tw > 0.9999).sum(), ((tw >= 1e-4) & (tw <= 0.9999)).sum()))

    # one mesh for the preview: boot + leg
    verts = np.array(boot.verts + leg.verts)
    faces = list(boot.faces) + [tuple(i + len(boot.verts) for i in f) for f in leg.faces]
    tris = triangulate(faces)
    smooth = vertex_normals(verts, tris)
    hard = np.array(boots.weighted_normals(boot.verts + leg.verts, faces))
    tags = boot.tags + leg.tags
    normals = np.array([hard[i] if tags[i] in ("lugs", "panel") else smooth[i] for i in range(len(verts))])
    wire = None
    if wire_on:
        edges = set()
        for f in faces:
            for i in range(len(f)):
                a, b = f[i], f[(i + 1) % len(f)]
                edges.add((min(a, b), max(a, b)))
        wire = sorted(edges)
    out_dir = os.path.join(ROOT, "out", "boots")
    os.makedirs(out_dir, exist_ok=True)
    for name in names:
        az, el = VIEWS[name]
        centre = (0, -8, 20) if "under" not in name else (0, -8, 4)
        img = render(verts, tris, normals, view_matrix(az, el), size=size, scale=size / 66.0, centre=centre, wire=wire)
        path = os.path.join(out_dir, f"offline_{name}{'_wire' if wire_on else ''}.png")
        png(path, img)
        print("WROTE", path)
