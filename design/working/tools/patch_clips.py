"""One-off: make the body clips respect the measured room above the boots and scale foot moves with the boot."""
import sys

path = sys.argv[1]
src = open(path).read()
edits = [
    ("# --------------------------------------------------------------------------- body clips\n",
     "# --------------------------------------------------------------------------- body clips\n"
     "# Measured on the built model by author_body_clips before any clip is written (Ground.room):\n"
     "SQUAT = 0.0065                  # how far the standing jug can sink before its belly rests on the cuffs\n"
     "SIT = 0.0080                    # the same with the feet as in sleep()\n"
     "K = spec.BOOT_LEN / 0.052       # the foot moves below were drawn for a 52 mm boot\n\n\n"),
    ("def walk(f, n=24, stride=0.024, lift=0.011):", "def walk(f, n=24, stride=0.024 * K, lift=0.011 * K):"),
    ("        p.z = -0.011 * crouch\n        p.lean = 4.0 * crouch", "        p.z = -SQUAT * crouch\n        p.lean = 4.0 * crouch"),
    ("        p.z = -0.012 * hit * squash", "        p.z = -SQUAT * hit * squash"),
    ("        p.z = -0.012 * crouch\n        p.lean = 3.0 * crouch", "        p.z = -SQUAT * crouch\n        p.lean = 3.0 * crouch"),
    ("spread=0.019, sole_out=52.0", "spread=0.019 * K, sole_out=52.0"),
    ("        p.z = -0.011 * hit * ring(t, 2.4, 6.0) + 0.007 * hop", "        p.z = -SQUAT * hit * ring(t, 2.4, 6.0) + 0.007 * hop"),
    ("    p.R.dx = -0.013 * go\n    p.R.dz = 0.017 * go", "    p.R.dx = -0.013 * K * go\n    p.R.dz = 0.017 * K * go"),
    ("        foot.dx = sign * 0.010 * free", "        foot.dx = sign * 0.010 * K * free"),
    ("    p.z = -0.010 * hit * spring", "    p.z = -0.9 * SQUAT * hit * spring"),
    ("    p.z = -0.0095 + 0.0016 * breath", "    p.z = -SIT + 0.0016 * breath                      # resting on its boots at the bottom of each breath"),
    ("        foot.dy = -0.012\n        foot.dx = sign * 0.005", "        foot.dy = -0.012 * K\n        foot.dx = sign * 0.005 * K"),
    ("    p.z = -0.005 - 0.002 * sigh", "    p.z = -(0.7 + 0.25 * sigh) * SQUAT"),
    ("def author_body_clips(arm, objects, only=None):\n    ground = Ground(arm, objects)\n",
     "def author_body_clips(arm, objects, only=None):\n    global SQUAT, SIT\n    ground = Ground(arm, objects)\n"
     "    SQUAT = ground.room(Pose())\n    SIT = ground.room(sleep(0))\n"
     "    print(f\"ROOM above the boots: standing {SQUAT * 1e3:.2f} mm, sitting {SIT * 1e3:.2f} mm\")\n"),
    ("        with clipkit.Clip(arm, name) as clip:\n            for f in range(0, frames + 1):\n",
     "        ground.lifted = 0.0\n        with clipkit.Clip(arm, name) as clip:\n            for f in range(0, frames + 1):\n"),
    ("                clip.key(f, bones)\n        made[name] = frames\n",
     "                clip.key(f, bones)\n        if ground.lifted > 0.0002:\n"
     "            print(f\"LIFTED {name}: the belly was raised off the boots by up to {ground.lifted * 1e3:.1f} mm\")\n"
     "        made[name] = frames\n"),
]
for old, new in edits:
    if src.count(old) != 1:
        raise SystemExit("NOT UNIQUE (%d): %r" % (src.count(old), old[:60]))
    src = src.replace(old, new)
open(path, "w").write(src)
print("patched", len(edits))
