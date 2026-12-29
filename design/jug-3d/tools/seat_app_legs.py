"""End the legs in the wall of the glass in the app's model file.

    python3 tools/seat_app_legs.py <Jug.usdz> [<out Jug.usdz>]

The Blender build ends each leg's hose in a ball around its hip (jug/parts/boots.py). The hip sits
in the wall of the glass, so the upper half of that ball lies inside the bowl: 6 mm of it. The
design renders hide it under a puddle that is there even at 0 % (spec.WATER_MIN_Z). The app's water
is truthful, so an empty jug has none, and the two balls showed through the empty glass as pink
bumps.

This makes the hip a ball joint whose ball belongs to the belly:

- The half ball above the hip is laid out again as a cap: all of the ball around the hip that lies
  outside the bowl, and nothing of it inside. The same points; the cap begins in the wall of the
  glass, 0.3 mm outside the bowl. It is a hair smaller than the hose (1.5 %). These points follow
  "cog", the joint the belly's ball is centred on, and no longer the hip. When the hose swings,
  the cap is the round shoulder it turns on, where the hose's own ball was when that turned with
  it.
- The hose ends on the cap's ball, all the way round, so that its end slides on the cap however
  the hip turns. Towards the middle of the jug the bowl comes lower than the hip, and the hose ran
  on into it there: every point of the hose inside the bowl goes to where the cap begins. Points
  that come to lie in one place share the joints of the lowest of them, so they stay in one place
  however the hose bends. Elsewhere the hose ends at the hip's height, as it did, drawn in by the
  same hair. The hose turns about the hip as before, and nothing of it is stretched.
- The faces that joined the two are taken away.

Standing, what the wall of the glass holds of each leg is what it held before, so a jug with water
in it looks as it did; an empty one shows that part too, and no longer the ball in the bowl.

The number of points, their order and the skeleton stay as they are. Nothing else in the file
changes.

What it does not do: in a move that swings a leg far out (a wave, a walk), the hose itself still
passes through the wall into the bowl, as it always did, and that part shows in an empty bowl.
Moving the hips out of the wall would mend that; it needs a Blender build and new moves.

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
# Where the hose ends and the cap begins: inside the wall, just outside the bowl. Nothing of a leg
# is left in the bowl, and what the wall holds of it is what it held before, so a jug with water in
# it looks as it did. (Just under the outer surface instead, BODY_R - 0.0003, the legs stop at the
# belly's outline: a cleaner empty jug, but every level loses the 2 points of leg seen in the wall,
# and in a wave the cap shows as a corner beside the hose.)
SEAT = spec.BODY_R - spec.GLASS_T + 0.0003
# The cap's radius in the hose's. The hose is drawn with flat faces, which lie up to 0.9 % inside
# its radius; the cap stays inside those where the hose still covers it.
SHRINK = 0.985
CARRIER = "root/cog"
HIPS = {"Leg_L": "root/cog/hip_L", "Leg_R": "root/cog/hip_R"}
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
    for name in HIPS.values():
        if name not in joints:
            raise SystemExit("the skeleton has no joint %s" % name)
    return joints.index(CARRIER), {leg: bind[joints.index(name)][3][:3] for leg, name in HIPS.items()}


def seat(lines, name, carrier, hip):
    """Seats one leg in `lines`. Returns what it did, or None when the leg ends in the glass's wall already."""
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
    deepest = max(spec.BODY_R - spec.GLASS_T - distance(p) for p in points)
    # The hose stands upright under its hip as the model was built: its axis and its radius are
    # those of its points.
    axis = [(min(p[i] for p in points) + max(p[i] for p in points)) / 2 for i in range(2)]
    radius = (max(p[0] for p in points) - min(p[0] for p in points)) / 2
    if (abs(radius - spec.LEG_R) > 1e-5 or abs(abs(axis[0]) - spec.HIP_X) > 1e-5 or abs(axis[1]) > 1e-5
            or abs(hip[0] - axis[0]) > 1e-5 or abs(hip[1] - axis[1]) > 1e-5 or abs(hip[2] - spec.HIP_Z) > 1e-5):
        raise SystemExit("%s is not the upright hose under its hip that was expected" % name)

    # The hose's own ball is what lies above the hip: its top, then rings of points, level by level.
    above = [at for at, p in enumerate(points) if p[2] > hip[2] + 1e-6]
    levels = sorted({round(points[at][2], 6) for at in above}, reverse=True)
    rings = [[at for at in above if round(points[at][2], 6) == level] for level in levels]
    rim = [at for at, p in enumerate(points) if abs(p[2] - hip[2]) <= 1e-6]
    round_ball = all(abs(math.dist(points[at], hip) - radius) < 1e-5 for at in above)
    if (len(rings) < 3 or len(rings[0]) != 1 or len({len(ring) for ring in rings[1:]} | {len(rim)}) != 1 or not round_ball
            or any(abs(math.hypot(points[at][0] - axis[0], points[at][1] - axis[1]) - radius) > 1e-5 for at in rim)):
        raise SystemExit("%s does not end in the ball around its hip that was expected" % name)

    # The cap: the same rings on a ball of the cap's size about the hip, from its point straight
    # away from the belly's middle round to where that ball meets the seat.
    reach = math.dist(hip, CENTRE)
    out = [(hip[i] - CENTRE[i]) / reach for i in range(3)]
    if abs(out[1]) > 1e-6:
        raise SystemExit("%s: its hip is not beside the belly's middle" % name)
    across = [out[2], 0.0, -out[0]]  # with (0, 1, 0) and `out`, the hose's own three directions turned
    cap_radius = radius * SHRINK
    edge = math.acos((SEAT ** 2 - reach ** 2 - cap_radius ** 2) / (2 * reach * cap_radius))
    cap = {}
    for row, ring in enumerate(rings):
        down = edge * row / (len(rings) - 1)
        for at in ring:
            turn = math.atan2(points[at][1] - axis[1], points[at][0] - axis[0])
            side = [math.cos(turn) * across[0], math.sin(turn), math.cos(turn) * across[2]]
            cap[at] = [single(math.cos(down) * out[i] + math.sin(down) * side[i]) for i in range(3)]
            points[at] = [single(hip[i] + cap_radius * cap[at][i]) for i in range(3)]
            indices[at * size:(at + 1) * size] = [carrier] + [0] * (size - 1)
            weights[at * size:(at + 1) * size] = [1] + [0] * (size - 1)
    # The hose ends on the cap's ball, so that its end slides on the cap however the hip turns and
    # never stands off it. Towards the middle of the jug, where the seat's ball comes lower than
    # the hip, what lies inside it goes to where the cap begins: the ring in which the cap's ball
    # and the seat's ball meet. The rest of the ring at the hip's height is drawn in onto the cap's
    # ball where it is, and the cap rises over it as the hose's own ball did.
    def where_the_cap_begins(turn):
        """The point of that ring that lies the same way round the hose as `turn`."""
        ahead = cap_radius * math.cos(edge) * out[0]
        wide = cap_radius * math.sin(edge)
        size_, lean = math.hypot(wide * across[0] * math.sin(turn), wide * math.cos(turn)), math.atan2(
            wide * math.cos(turn), wide * across[0] * math.sin(turn))
        for sign in (1, -1):
            round_ = sign * math.acos(max(-1.0, min(1.0, -ahead * math.sin(turn) / size_))) - lean
            side = [math.cos(round_) * across[0], math.sin(round_), math.cos(round_) * across[2]]
            point = [hip[i] + cap_radius * (math.cos(edge) * out[i] + math.sin(edge) * side[i]) for i in range(3)]
            if (point[0] - axis[0]) * math.cos(turn) + (point[1] - axis[1]) * math.sin(turn) > 0:
                return point
        raise SystemExit("%s: the cap's ring has no point that way round the hose" % name)

    seated, drawn_in = {}, 0
    for at, point in enumerate(points):
        if at in cap:
            continue
        away = math.hypot(point[0] - axis[0], point[1] - axis[1])
        if at in rim:
            # Drawn in first; it may then lie inside the seat's ball.
            point[0] = axis[0] + (point[0] - axis[0]) * SHRINK
            point[1] = axis[1] + (point[1] - axis[1]) * SHRINK
        if distance(point) >= SEAT:
            if at in rim:
                points[at] = [single(v) for v in point]
                drawn_in += 1
            continue
        if abs(away - radius) > 1e-5:
            raise SystemExit("%s: a point inside the glass is not on the hose's wall" % name)
        # Points one above the other come to lie in one place. They are kept together in every pose
        # by the joints of the lowest of them, the one that was nearest to that place.
        turn = math.atan2(point[1] - axis[1], point[0] - axis[0])
        seated.setdefault(round(turn, 5), []).append((point[2], at))
    for turn, stack in seated.items():
        place = [single(v) for v in where_the_cap_begins(turn)]
        lowest = min(stack)[1]
        for _, at in stack:
            points[at] = list(place)
            if at != lowest:
                indices[at * size:(at + 1) * size] = indices[lowest * size:(lowest + 1) * size]
                weights[at * size:(at + 1) * size] = weights[lowest * size:(lowest + 1) * size]
    seated = sum(len(stack) for stack in seated.values())
    # A face between the cap and the hose would be stretched whenever the hip turns: those go. The
    # cap's own faces look the way its ball does.
    kept_faces, kept_counts, kept_normals = [], [], []
    corner = 0
    for count in counts:
        face = faces[corner:corner + count]
        capped = [vertex in cap for vertex in face]
        if all(capped) or not any(capped):
            kept_faces += face
            kept_counts.append(count)
            kept_normals += [cap[vertex] if vertex in cap else normals[corner + offset] for offset, vertex in enumerate(face)]
        corner += count
    if len(counts) - len(kept_counts) != len(rim):
        raise SystemExit("%s: its ball is not joined to its hose by one row of faces" % name)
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
    return {"cap": len(cap), "seated": seated, "drawn": drawn_in, "points": len(points), "deepest": deepest, "top": high[2],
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
        carrier, hips = skeleton(lines)
        done = {name: seat(lines, name, carrier, hips[name]) for name in LEGS}
        if not any(done.values()):
            print("the legs end in the glass's wall already in %s; nothing to do" % source)
            return
        if not all(done.values()):
            raise SystemExit("one leg ends in the glass's wall and the other does not; nothing was written")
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
                raise SystemExit("%s still reaches into the bowl; nothing was written" % name)
        if not changed <= meant:
            raise SystemExit("lines other than the legs' changed (%d of them); nothing was written" % len(changed - meant))

        packed = os.path.join(work, "packed.usdz")
        run("usdzip", packed, layers[0], cwd=packing)
        run("usdchecker", packed)
        size = os.path.getsize(source)
        os.replace(packed, out)
        for name in LEGS:
            leg = done[name]
            print("%s: of %d points %d end the hose where the cap begins in the glass's wall, %d end it on the cap "
                  "at the hip's height, and %d are the cap, carried by %s; %d of %d faces taken away; it reached "
                  "%.2f mm into the bowl, its top is now %.2f mm above the floor"
                  % (name, leg["points"], leg["seated"], leg["drawn"], leg["cap"], CARRIER.split("/")[-1], leg["gone"],
                     leg["faces"], leg["deepest"] * 1000, leg["top"] * 1000))
        print("%d -> %d bytes | %s" % (size, os.path.getsize(out), out))


if __name__ == "__main__":
    main(sys.argv)
