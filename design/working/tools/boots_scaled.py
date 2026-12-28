"""Try bigger boots without touching spec.py: scale the boot measurements, then run the boots preview.

  ./bl -b -P <this file> -- PROJECT_DIR SCALE HIP_Z_MM BODY_Z_MM [boots_preview options]
"""
import os
import runpy
import sys

argv = sys.argv[sys.argv.index("--") + 1:]
project, k, hip_mm, body_mm = argv[0], float(argv[1]), float(argv[2]), float(argv[3])
sys.argv = sys.argv[:sys.argv.index("--") + 1] + argv[4:]

from jug import spec

for name in ("BOOT_LEN", "BOOT_W", "BOOT_H", "ANKLE_Z", "LEG_R"):
    setattr(spec, name, getattr(spec, name) * k)
spec.HIP_Z = hip_mm / 1000.0
spec.BODY_C = (spec.BODY_C[0], spec.BODY_C[1], body_mm / 1000.0)
print("SCALED: len %.1f w %.1f h %.1f ankle %.1f leg_r %.2f hip %.1f body_z %.1f (mm)" % (
    spec.BOOT_LEN * 1e3, spec.BOOT_W * 1e3, spec.BOOT_H * 1e3, spec.ANKLE_Z * 1e3, spec.LEG_R * 1e3,
    spec.HIP_Z * 1e3, spec.BODY_C[2] * 1e3))

runpy.run_path(os.path.join(project, "tools", "boots_preview.py"), run_name="__main__")
