"""Run another Blender script with trial measurements, without touching jug/spec.py.

  ./bl -b -P <this file> -- SCRIPT BOOT_SCALE HIP_Z_MM BODY_Z_MM [the script's own arguments]
"""
import runpy
import sys

i = sys.argv.index("--")
script, k, hip_mm, body_mm = sys.argv[i + 1], float(sys.argv[i + 2]), float(sys.argv[i + 3]), float(sys.argv[i + 4])
sys.argv = sys.argv[:i + 1] + sys.argv[i + 5:]

import math

from jug import spec

for name in ("BOOT_LEN", "BOOT_W", "BOOT_H", "ANKLE_Z", "LEG_R"):
    setattr(spec, name, getattr(spec, name) * k)
spec.HIP_Z = hip_mm / 1000.0
dz = body_mm / 1000.0 - spec.BODY_C[2]
spec.BODY_C = (spec.BODY_C[0], spec.BODY_C[1], spec.BODY_C[2] + dz)
spec.RIM_Z += dz
spec.SPOUT_TIP = (spec.SPOUT_TIP[0], spec.SPOUT_TIP[1], spec.SPOUT_TIP[2] + dz)
spec.WATER_MAX_Z += dz
spec.WATER_MIN_Z += dz
spec.sphere_point.__defaults__ = (spec.BODY_R,)
print("TRIAL SPEC: boot %.1f x %.1f x %.1f mm, ankle %.1f, leg r %.2f, hip %.1f, body centre %.1f" % (
    spec.BOOT_LEN * 1e3, spec.BOOT_W * 1e3, spec.BOOT_H * 1e3, spec.ANKLE_Z * 1e3, spec.LEG_R * 1e3,
    spec.HIP_Z * 1e3, spec.BODY_C[2] * 1e3))

runpy.run_path(script, run_name="__main__")
