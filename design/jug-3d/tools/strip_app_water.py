"""Take the model's own water out of the app's model file.

    python3 tools/strip_app_water.py <Jug.usdz> [<out Jug.usdz>]

The Blender build gives the jug a water object: a ball segment with blend shapes for eight levels
and four waves, which the design renders use. The app does not: it cuts its water from the inside
of the glass (jug/vessel.py, the app's JugWaterMesh). Left in the file the old water is loaded,
skinned and shaped for nothing, so this takes it out: the object, its blend shapes, its material and
the blend shape weights of the rig's animation. Everything else is written back as it was read.

Run it on the file tools/export_app_assets.py wrote, before it goes to iOS/DailyChallenge/Jug.
Needs usdcat, usdzip and usdchecker, which come with Xcode; no Blender, no Python packages.
"""
import os
import re
import subprocess
import sys
import tempfile
import zipfile

WATER = "Jug_Water"


def block(lines, header):
    """The lines of the prim whose first line matches `header`: (first, one past the last)."""
    for first, line in enumerate(lines):
        if re.match(header, line):
            close = line[:len(line) - len(line.lstrip())] + "}"
            for last in range(first + 1, len(lines)):
                if lines[last].rstrip("\n") == close:
                    return first, last + 1
            raise SystemExit("the prim that starts at line %d does not end" % (first + 1))
    return None


def strip(text):
    lines = text.splitlines(keepends=True)
    removed = []
    for what, header in (("object", r'^\s*def Xform "%s"\s*(\(|$)' % WATER),
                         ("material", r'^\s*def Material "%s"\s*(\(|$)' % WATER)):
        found = block(lines, header)
        if found is None:
            continue
        first, last = found
        # The blank line before a prim goes with it.
        if first > 0 and lines[first - 1].strip() == "":
            first -= 1
        del lines[first:last]
        removed.append(what)
    kept = [line for line in lines
            if not re.match(r"^\s*(uniform token\[\] blendShapes|float\[\] blendShapeWeights) = ", line)]
    if len(kept) != len(lines):
        removed.append("animation weights")
    text = "".join(kept)
    if WATER in text or "BlendShape" in text:
        raise SystemExit("something of the water is still named in the file; nothing was written")
    return text, removed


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
        layer = os.path.join(work, layers[0])
        text_file = os.path.join(work, "all.usda")
        run("usdcat", "-o", text_file, layer)
        text, removed = strip(open(text_file, encoding="utf-8").read())
        if not removed:
            print("no water in %s; nothing to do" % source)
            return
        stripped = os.path.join(work, "stripped.usda")
        open(stripped, "w", encoding="utf-8").write(text)
        packing = os.path.join(work, "packing")
        os.mkdir(packing)
        fresh = os.path.join(packing, layers[0])
        run("usdcat", "-o", fresh, stripped)
        # What was written reads back as what was meant: no number changed on the way.
        back = os.path.join(work, "back.usda")
        run("usdcat", "-o", back, fresh)
        if open(back, encoding="utf-8").read() != text:
            raise SystemExit("the file does not read back as it was written; nothing was written")
        packed = os.path.join(work, "packed.usdz")
        run("usdzip", packed, layers[0], cwd=packing)
        run("usdchecker", packed)
        before = os.path.getsize(source)
        os.replace(packed, out)
        print("removed the water's %s | %d -> %d bytes | %s" % (", ".join(removed), before, os.path.getsize(out), out))


if __name__ == "__main__":
    main(sys.argv)
