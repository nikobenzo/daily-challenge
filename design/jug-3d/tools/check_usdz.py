"""Pre-flight check of the iPhone file, using the USD library that ships inside Blender.

Run:  bl -b -P check_usdz.py -- <file.usdz>

Prints Pixar's own compliance report with the Apple (ARKit) rules switched on, then the plain
facts an iPhone loader depends on: units, up axis, skeleton, animation, blend shapes, materials.
Ends with exit code 1 when the report has errors or failed checks (warnings do not count).
"""
import sys

from pxr import Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils

path = sys.argv[sys.argv.index("--") + 1]

checker = UsdUtils.ComplianceChecker(arkit=True, skipARKitRootLayerCheck=False,
                                     rootPackageOnly=False, skipVariants=False, verbose=False)
checker.CheckCompliance(path)
errors = list(checker.GetErrors())
failed = list(checker.GetFailedChecks())
warnings = list(checker.GetWarnings())
print("USDCHECK errors:", len(errors))
for line in errors:
    print("  ERROR", line)
print("USDCHECK failed checks:", len(failed))
for line in failed:
    print("  FAILED", line)
print("USDCHECK warnings:", len(warnings))
for line in warnings[:40]:
    print("  WARN", line)

stage = Usd.Stage.Open(path)
default = stage.GetDefaultPrim()
print("FACT default prim:", default.GetPath() if default else None)
print("FACT up axis:", UsdGeom.GetStageUpAxis(stage), "| metres per unit:", UsdGeom.GetStageMetersPerUnit(stage))
print("FACT time codes:", stage.GetStartTimeCode(), "to", stage.GetEndTimeCode(),
      "| per second:", stage.GetTimeCodesPerSecond())

counts = {}
for prim in stage.Traverse():
    counts[prim.GetTypeName()] = counts.get(prim.GetTypeName(), 0) + 1
print("FACT prim types:", dict(sorted(counts.items())))

for prim in stage.Traverse():
    if prim.IsA(UsdSkel.Skeleton):
        joints = UsdSkel.Skeleton(prim).GetJointsAttr().Get() or []
        print("FACT skeleton:", prim.GetPath(), "joints", len(joints))
    if prim.IsA(UsdSkel.Animation):
        anim = UsdSkel.Animation(prim)
        joints = anim.GetJointsAttr().Get() or []
        shapes = anim.GetBlendShapesAttr().Get() or []
        rot = anim.GetRotationsAttr().GetTimeSamples()
        weights = anim.GetBlendShapeWeightsAttr().GetTimeSamples()
        print("FACT animation:", prim.GetPath(), "joints", len(joints), "rotation samples", len(rot),
              "| blend shapes", list(shapes), "weight samples", len(weights))
    if prim.IsA(UsdSkel.BlendShape):
        print("FACT blend shape:", prim.GetPath())
    if prim.IsA(UsdGeom.Mesh):
        mesh = UsdGeom.Mesh(prim)
        faces = mesh.GetFaceVertexCountsAttr().Get() or []
        binding = UsdSkel.BindingAPI(prim)
        skel = binding.GetSkeletonRel().GetTargets()
        targets = binding.GetBlendShapeTargetsRel().GetTargets()
        mat = UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0]
        print("FACT mesh:", prim.GetName(), "faces", len(faces), "| skeleton", bool(skel) or "inherited/none",
              "| blend targets", len(targets), "| material", mat.GetPrim().GetName() if mat else None)
    if prim.IsA(UsdShade.Shader):
        shader = UsdShade.Shader(prim)
        ident = shader.GetIdAttr().Get()
        if ident == "UsdPreviewSurface":
            vals = {}
            for name in ("diffuseColor", "opacity", "opacityThreshold", "roughness", "metallic", "ior",
                         "emissiveColor", "clearcoat"):
                inp = shader.GetInput(name)
                if inp and inp.Get() is not None:
                    v = inp.Get()
                    vals[name] = tuple(round(c, 3) for c in v) if hasattr(v, "__len__") else round(v, 3)
            print("FACT material:", prim.GetParent().GetName(), vals)
        else:
            print("FACT shader:", prim.GetPath(), ident)

# The facts above are printed either way; a file that breaks the rules fails the command.
if errors or failed:
    raise SystemExit(1)
