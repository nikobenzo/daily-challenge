"""End the legs at the glass in the app's model file.

    python3 tools/seat_app_legs.py <Jug.usdz> [<out Jug.usdz>]

The Blender build ends each leg's hose in a ball around its hip (jug/parts/boots.py). The hip sits
in the wall of the glass, so most of that ball lies inside the bowl: 6 mm of it. The design renders
hide it under a puddle that is there even at 0 % (spec.WATER_MIN_Z). The app's water is truthful, so
an empty jug has none, and the two balls showed through the empty glass as pink bumps.

This ends each hose at the glass instead, as a hose cut off where it meets the belly:

- Every point of a leg that lies inside a ball 0.3 mm under the belly's outer surface, or within
  1.5 mm of that ball, is put on the hose's own wall, straight below or above where it was, where
  that wall meets that ball: in the wall of the glass.
- Those points follow "cog" from then on, the joint the belly's ball is centred on, and no longer
  their hip. So the hose's end stays on the glass however the hip turns, and the rest of the hose
  turns about the hip as before. The 1.5 mm are there so that the first ring of the hose that still
  turns is not so close to the glass that the idle loop's few degrees fold a face over.
- The faces that lie wholly between such points are taken away. They closed the hose's end; seen
  from the app's camera, which looks down on the hips through the glass, they showed as a pink band.

The points, their order and the skeleton stay as they are. Nothing else in the file changes.

What it does not do: in a move that swings a leg far out (a wave, a walk), the hose itself still
passes through the wall, as it always did, and that part shows in an empty bowl. Moving the hips
out of the wall would mend that; it needs a Blender build and new moves.

Run it on the file tools/export_app_assets.py wrote, after tools/strip_app_water.py and before the
file goes to iOS/DailyChallenge/Jug. Run again on a seated file it changes nothing.
Needs usdcat, usdzip and usdchecker, which come with Xcode; no Blender, no Python packages.
"""
import json
import math
import os
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

from jug import spec  # noqa: E402

LEGS = ("Leg_L", "Leg_R")
CENTRE = spec.BODY_C
# Where the hose ends: inside the wall, just under the outer surface, so that no light shows
# between the hose and the glass and next to nothing of the hose is seen through the glass.
SEAT = spec.BODY_R - 0.0003
# Points this close to that ball go onto it too (see above).
GRIP = 0.0015
CARRIER = "root/cog"
BELLY = "root/cog/spin/body"

POINTS = "point3f[] points"
INDICES = "int[] primvars:skel:jointIndices"
WEIGHTS = "float[] primvars:skel:jointWeights"
NORMALS = "normal3f[] normals"
EXTENT = "float3[] extent"
FACES = "int[] faceVertexIndices"
COUNTS = "int[] faceVertexCounts"
EDITED = (POINTS, INDICES, WEIGHTS, NORMALS, EXTENT, FACES, COUNTS)


def single(value):
    """The number as the file keeps it: 32 bits."""
    return struct.unpack("<f", struct.pack("<f", value))[0]


def block(lines, header):
    """The lines of the prim whose first line matches `header`: (first, one past the last)."""
    for first, line in enumerate(lines):
        if re.match(header, line):
            close = line[:len(line) - len(line.lstrip())] + "}"
            for last in range(first + 1, len(lines)):
                if lines[last].rstrip("\n") == close:
                    return first, last + 1
            raise SystemExit("the prim that starts at line %d does not end" % (first + 1))
    raise SystemExit("nothing in the file matches %s" % header)


def find(lines, first, last, key):
    """The line that sets `key`, and its value as nested lists."""
    for at in range(first, last):
        text = lines[at].strip()
        if text.startswith(key + " = "):
            value = text[len(key) + 3:]
            if value.endswith(" ("):
                value = value[:-2]
            return at, json.loads(value.replace("(", "[").replace(")", "]"))
    raise SystemExit("no %s between lines %d and %d" % (key, first + 1, last))


def put(lines, at, key, text):
    old = lines[at]
    indent = old[:len(old) - len(old.lstrip())]
    tail = " (\n" if old.rstrip("\n").endswith(" (") else "\n"
    lines[at] = "%s%s = %s%s" % (indent, key, text, tail)


def number(value):
    return "%.9g" % value


def tuples(rows):
    return "[" + ", ".join("(" + ", ".join(number(v) for v in row) + ")" for row in rows) + "]"


def flat(values, form):
    return "[" + ", ".join(form(v) for v in values) + "]"


def distance(point):
    return math.sqrt(sum((point[i] - CENTRE[i]) ** 2 for i in range(3)))


def skeleton(lines):
    first, last = block(lines, r'^\s*def Skeleton "')
    for at in range(first, last):
        text = lines[at].strip()
        if text.startswith("uniform token[] joints = "):
            joints = json.loads(text[len("uniform token[] joints = "):])
            break
    else:
        raise SystemExit("the skeleton names no joints")
    _, bind = find(lines, first, last, "uniform matrix4d[] bindTransforms")
    for name in (CARRIER, BELLY):
        if name not in joints:
            raise SystemExit("the skeleton has no joint %s" % name)
        # A matrix for row vectors: the last row is where the joint stands as the model was built.
        stands = bind[joints.index(name)][3][:3]
        if max(abs(stands[i] - CENTRE[i]) for i in range(3)) > 1e-6:
            raise SystemExit("%s does not stand at the middle of the belly; the legs were left alone" % name)
    return joints.index(CARRIER)


def seat(lines, name, carrier):
    """Seats one leg in `lines`. Returns what it did, or None when the leg ends at the glass already."""
    outer_first, outer_last = block(lines, r'^\s*def Xform "%s"\s*$' % name)
    if any("xformOp" in line for line in lines[outer_first:outer_last]):
        raise SystemExit("%s is moved by its own transform; its points are not where they are drawn" % name)
    first, last = block(lines, r'^\s*def Mesh "%s"\s*(\(|$)' % name)
    if not any("primvars:skel:geomBindTransform = ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) )" in line
               for line in lines[first:last]):
        raise SystemExit("%s is not bound to the skeleton as it lies" % name)
    points_at, points = find(lines, first, last, POINTS)
    indices_at, indices = find(lines, first, last, INDICES)
    weights_at, weights = find(lines, first, last, WEIGHTS)
    normals_at, normals = find(lines, first, last, NORMALS)
    extent_at, _ = find(lines, first, last, EXTENT)
    faces_at, faces = find(lines, first, last, FACES)
    counts_at, counts = find(lines, first, last, COUNTS)
    size = len(indices) // len(points)
    if size * len(points) != len(indices) or len(weights) != len(indices) or size < 1:
        raise SystemExit("%s: the joints of its points do not add up" % name)
    if len(normals) != len(faces) or sum(counts) != len(faces):
        raise SystemExit("%s: one normal for each corner of each face was expected" % name)

    if not any(distance(p) < SEAT - 1e-7 for p in points):
        return None
    inside = [distance(p) < SEAT + GRIP for p in points]
    deepest = max(spec.BODY_R - spec.GLASS_T - distance(p) for p in points)
    # The hose stands upright as the model was built: its axis and its radius are those of its points.
    axis = [(min(p[i] for p in points) + max(p[i] for p in points)) / 2 for i in range(2)]
    radius = (max(p[0] for p in points) - min(p[0] for p in points)) / 2
    if abs(radius - spec.LEG_R) > 1e-5 or abs(abs(axis[0]) - spec.HIP_X) > 1e-5 or abs(axis[1]) > 1e-5:
        raise SystemExit("%s is not the upright hose under its hip that was expected" % name)
    outward = {}
    for at, point in enumerate(points):
        if not inside[at]:
            continue
        away = math.hypot(point[0] - axis[0], point[1] - axis[1])
        if away > 1e-6:
            # Onto the hose's wall, the same way round the hose.
            outward[at] = [(point[0] - axis[0]) / away, (point[1] - axis[1]) / away, 0.0]
            point[0] = single(axis[0] + outward[at][0] * radius)
            point[1] = single(axis[1] + outward[at][1] * radius)
        reach = SEAT ** 2 - (point[0] - CENTRE[0]) ** 2 - (point[1] - CENTRE[1]) ** 2
        if reach <= 0:
            raise SystemExit("%s: a point inside the glass is not above its wall" % name)
        point[2] = single(CENTRE[2] - math.sqrt(reach))
        indices[at * size:(at + 1) * size] = [carrier] + [0] * (size - 1)
        weights[at * size:(at + 1) * size] = [1] + [0] * (size - 1)
    # The faces between seated points only are the hose's closed end: they go. A face that still
    # reaches the free hose stays, and where it ends on the glass it faces the way the hose's wall does.
    kept_faces, kept_counts, kept_normals = [], [], []
    corner = 0
    for count in counts:
        face = faces[corner:corner + count]
        if not all(inside[v] for v in face):
            kept_faces += face
            kept_counts.append(count)
            for offset, vertex in enumerate(face):
                normal = outward.get(vertex) if inside[vertex] else None
                kept_normals.append([single(v) for v in normal] if normal else normals[corner + offset])
        corner += count
    used = set(kept_faces)
    low = [min(points[v][i] for v in used) for i in range(3)]
    high = [max(points[v][i] for v in used) for i in range(3)]

    put(lines, points_at, POINTS, tuples(points))
    put(lines, indices_at, INDICES, flat(indices, lambda v: "%d" % v))
    put(lines, weights_at, WEIGHTS, flat(weights, number))
    put(lines, normals_at, NORMALS, tuples(kept_normals))
    put(lines, extent_at, EXTENT, tuples([low, high]))
    put(lines, faces_at, FACES, flat(kept_faces, lambda v: "%d" % v))
    put(lines, counts_at, COUNTS, flat(kept_counts, lambda v: "%d" % v))
    return {"seated": sum(inside), "points": len(points), "deepest": deepest, "top": high[2],
            "faces": len(counts), "gone": len(counts) - len(kept_counts),
            "values": {POINTS: points, INDICES: indices, WEIGHTS: weights, NORMALS: kept_normals, EXTENT: [low, high],
                       FACES: kept_faces, COUNTS: kept_counts}}


def same(written, read):
    """Two values of the file are the same numbers once both are kept in 32 bits."""
    if isinstance(written, list):
        return isinstance(read, list) and len(written) == len(read) and all(same(a, b) for a, b in zip(written, read))
    return single(written) == single(read)


def run(*command, cwd=None):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit("%s failed:\n%s%s" % (command[0], result.stdout, result.stderr))
    return result.stdout


def main(argv):
    if len(argv) not in (2, 3):
        raise SystemExit(__doc__)
    source = os.path.abspath(argv[1])
    out = os.path.abspath(argv[2] if len(argv) == 3 else argv[1])
    with tempfile.TemporaryDirectory() as work:
        with zipfile.ZipFile(source) as archive:
            names = archive.namelist()
            layers = [name for name in names if name.endswith((".usdc", ".usd", ".usda"))]
            if len(layers) != 1 or len(names) != 1:
                raise SystemExit("expected one layer and nothing else in %s, found %s" % (source, names))
            archive.extractall(work)
        text_file = os.path.join(work, "all.usda")
        run("usdcat", "-o", text_file, os.path.join(work, layers[0]))
        before = open(text_file, encoding="utf-8").read().splitlines(keepends=True)
        lines = list(before)
        carrier = skeleton(lines)
        done = {name: seat(lines, name, carrier) for name in LEGS}
        if not any(done.values()):
            print("the legs end at the glass already in %s; nothing to do" % source)
            return
        if not all(done.values()):
            raise SystemExit("one leg ends at the glass and the other does not; nothing was written")
        seated = os.path.join(work, "seated.usda")
        open(seated, "w", encoding="utf-8").write("".join(lines))
        packing = os.path.join(work, "packing")
        os.mkdir(packing)
        fresh = os.path.join(packing, layers[0])
        run("usdcat", "-o", fresh, seated)

        # What was written reads back as what was meant: the legs' new numbers, and every other line
        # of the file as it was.
        back_file = os.path.join(work, "back.usda")
        run("usdcat", "-o", back_file, fresh)
        back = open(back_file, encoding="utf-8").read().splitlines(keepends=True)
        if len(back) != len(before):
            raise SystemExit("the file does not read back line for line; nothing was written")
        changed = {at for at in range(len(before)) if back[at] != before[at]}
        meant = set()
        for name in LEGS:
            first, last = block(back, r'^\s*def Mesh "%s"\s*(\(|$)' % name)
            for key in EDITED:
                at, value = find(back, first, last, key)
                meant.add(at)
                if not same(done[name]["values"][key], value):
                    raise SystemExit("%s of %s does not read back as it was written; nothing was written" % (key, name))
            _, points = find(back, first, last, POINTS)
            _, faces = find(back, first, last, FACES)
            if min(distance(points[v]) for v in set(faces)) < SEAT - 1e-6:
                raise SystemExit("%s still reaches into the glass; nothing was written" % name)
        if not changed <= meant:
            raise SystemExit("lines other than the legs' changed (%d of them); nothing was written" % len(changed - meant))

        packed = os.path.join(work, "packed.usdz")
        run("usdzip", packed, layers[0], cwd=packing)
        run("usdchecker", packed)
        size = os.path.getsize(source)
        os.replace(packed, out)
        for name in LEGS:
            leg = done[name]
            print("%s: %d of %d points seated in the glass's wall and carried by %s, %d of %d faces taken away; it "
                  "reached %.2f mm into the bowl, its top is now %.2f mm above the floor"
                  % (name, leg["seated"], leg["points"], CARRIER.split("/")[-1], leg["gone"], leg["faces"],
                     leg["deepest"] * 1000, leg["top"] * 1000))
        print("%d -> %d bytes | %s" % (size, os.path.getsize(out), out))


if __name__ == "__main__":
    main(sys.argv)
