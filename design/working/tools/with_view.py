"""Run another Blender script with a different view transform and exposure for common.render.

  ./bl -b -P <this file> -- SCRIPT "View Transform" EXPOSURE [the script's own arguments]
"""
import runpy
import sys

i = sys.argv.index("--")
script, transform, exposure = sys.argv[i + 1], sys.argv[i + 2], float(sys.argv[i + 3])
sys.argv = sys.argv[:i + 1] + sys.argv[i + 4:]

from jug import common

common.VIEW_TRANSFORM = transform
common.EXPOSURE = exposure
runpy.run_path(script, run_name="__main__")
