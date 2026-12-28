"""Dry-run tools/build_jug.py with the stand-in eyes: ./bl -b -P <this file> -- <jug-3d dir> [build args]"""
import importlib.util
import os
import runpy
import sys

here = os.path.dirname(os.path.abspath(__file__))
project = sys.argv[sys.argv.index("--") + 1]
spec_ = importlib.util.spec_from_file_location("jug.parts.eyes", os.path.join(here, "eyes_stub.py"))
stub = importlib.util.module_from_spec(spec_)
import jug.parts  # noqa: E402

sys.modules["jug.parts.eyes"] = stub
spec_.loader.exec_module(stub)
jug.parts.eyes = stub
# hand the remaining arguments to the real build script
i = sys.argv.index("--")
sys.argv = sys.argv[:i + 1] + sys.argv[i + 2:]
runpy.run_path(os.path.join(project, "tools", "build_jug.py"), run_name="__main__")
