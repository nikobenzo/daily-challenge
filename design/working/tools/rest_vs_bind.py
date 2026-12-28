"""Compares a USD skeleton's rest pose (joint-local) with its bind pose (skeleton space).

Run inside Blender for its bundled pxr:  ./bl -b -P rest_vs_bind.py -- file.usdz
Prints, per joint, how far the chained rest pose puts the joint from where the bind pose has it.
"""
import sys

from pxr import Gf, Usd, UsdSkel

path = sys.argv[sys.argv.index("--") + 1]
stage = Usd.Stage.Open(path)
for prim in stage.Traverse():
    if not prim.IsA(UsdSkel.Skeleton):
        continue
    skel = UsdSkel.Skeleton(prim)
    joints = [str(j) for j in skel.GetJointsAttr().Get()]
    rest = skel.GetRestTransformsAttr().Get()
    bind = skel.GetBindTransformsAttr().Get()
    topo = UsdSkel.Topology(skel.GetJointsAttr().Get())
    world = []
    rows = []
    for i, name in enumerate(joints):
        parent = topo.GetParent(i)
        m = Gf.Matrix4d(rest[i]) if parent < 0 else Gf.Matrix4d(rest[i]) * world[parent]
        world.append(m)
        d = (m.ExtractTranslation() - Gf.Matrix4d(bind[i]).ExtractTranslation()).GetLength()
        ra = m.ExtractRotation()
        rb = Gf.Matrix4d(bind[i]).ExtractRotation()
        angle = (ra * rb.GetInverse()).GetAngle()
        rows.append((d, angle, name.split("/")[-1]))
    print("RESTBIND", prim.GetPath(), "joints", len(joints))
    for d, angle, name in sorted(rows, reverse=True)[:14]:
        print("RESTBIND   %-16s %.2f mm  %.2f deg" % (name, d * 1000.0, angle))
    print("RESTBIND worst %.3f mm, worst angle %.3f deg" % (max(r[0] for r in rows) * 1000.0, max(r[1] for r in rows)))
    anim = UsdSkel.BindingAPI(prim).GetAnimationSourceRel().GetTargets()
    print("RESTBIND animation source", anim)
