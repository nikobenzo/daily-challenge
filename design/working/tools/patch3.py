"""One-off: a shared room measurement in clips.py, and stills that follow the spec's heights."""
import sys

root = sys.argv[1]


def patch(path, edits):
    src = open(path).read()
    for old, new in edits:
        if src.count(old) != 1:
            raise SystemExit("NOT UNIQUE (%d) in %s: %r" % (src.count(old), path, old[:70]))
        src = src.replace(old, new)
    open(path, "w").write(src)
    print("patched", path, len(edits))


patch(root + "/jug/clips.py", [
    ("def author_body_clips(arm, objects, only=None):\n    global SQUAT, SIT\n    ground = Ground(arm, objects)\n"
     "    SQUAT = ground.room(Pose())\n    SIT = ground.room(sleep(0))\n"
     "    print(f\"ROOM above the boots: standing {SQUAT * 1e3:.2f} mm, sitting {SIT * 1e3:.2f} mm\")\n",
     "def measure_room(ground):\n"
     "    \"\"\"Measure SQUAT and SIT on the built model. Call once before using any body clip function.\"\"\"\n"
     "    global SQUAT, SIT\n"
     "    SQUAT = ground.room(Pose())\n    SIT = ground.room(sleep(0))\n"
     "    print(f\"ROOM above the boots: standing {SQUAT * 1e3:.2f} mm, sitting {SIT * 1e3:.2f} mm\")\n\n\n"
     "def author_body_clips(arm, objects, only=None):\n    ground = Ground(arm, objects)\n    measure_room(ground)\n"),
])

patch(root + "/tools/render_stills.py", [
    ("ground = clips.Ground(arm, objects)\nFACE = spec.sphere_point(spec.FACE_YAW, spec.FACE_PITCH)\nMID = (0.0, 0.0, 0.094)\n",
     "ground = clips.Ground(arm, objects)\nclips.measure_room(ground)\n"
     "FACE = spec.sphere_point(spec.FACE_YAW, spec.FACE_PITCH)\nCZ = spec.BODY_C[2]\nMID = (0.0, 0.0, CZ - 0.012)\n"
     "CAMERA = {v: None for v in common.VIEWS}\n"),
    ("    ground.settle(pose)\n    eyes.set_expression(arm, face)\n    eyes.set_look(arm, look[0], look[1])\n",
     "    ground.settle(pose)\n    eyes.set_look(arm, look[0], look[1])\n"
     "    if face in (\"happy\", \"asleep\"):          # closed-eye arcs are drawn where the eyes were looking\n"
     "        eyes.set_look_at(arm, clips.VIEWER)\n"
     "    eyes.set_expression(arm, face)\n"),
    ("target=(0, 0, 0.115), distance=0.70)", "target=(0, 0, CZ + 0.012), distance=0.74)"),
    ("target=(0, 0, 0.12), distance=0.72)", "target=(0, 0, CZ + 0.016), distance=0.76)"),
    ("                 target=(0, 0, 0.105), distance=0.74)", "                 target=(0, 0, CZ + 0.002), distance=0.78)"),
])
