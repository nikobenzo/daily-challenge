"""Armature assembly and the contract every part module in jug/parts/ follows.

THE PART CONTRACT
-----------------
A part module (jug/parts/body.py, eyes.py, boots.py) provides:

    def build(col) -> dict
        Create the part's mesh objects in collection `col`, in the rest pose, in character
        space (see spec.py). Return {"objects": {name: object, ...}}. Rules for every object:
          * identity object transform: all geometry lives in the mesh data in world coordinates;
          * no modifiers left on it (apply them: common.apply_modifiers);
          * materials are plain Principled BSDF with constant values (common.principled), so they
            survive export to glTF and USD. No procedural texture nodes;
          * every vertex is weighted, in vertex groups named exactly after the deform bones it
            follows, with weights that sum to 1. A rigid piece is 100 % in one group;
          * shape keys are allowed (for example water level, eyelids). Give them clear names.

    def add_bones(arm) -> None
        Called with the armature object in EDIT mode. Create the part's bones in
        arm.data.edit_bones. The core bones already exist and can be used as parents:
          "root"  at the origin on the ground (not a deform bone)
          "cog"   at spec.BODY_C: carries everything above the ground. Legs and face hang here.
          "body"  at spec.BODY_C: turns the glass shell about the belly centre. (Between cog and
                  body sits "spin", a control bone the animation uses to swing the shell about
                  the vertical. Parts never need to touch it.)
        Bones that are only controls (IK targets and so on) must set use_deform = False.
        The rest pose has no scale: keep rest bones rigid.

    def setup_pose(arm) -> None            (optional)
        Called with the armature in POSE mode after all parts added their bones: constraints,
        rotation modes, limits, custom properties, drivers.

    Control helpers, as plain functions taking the armature object, so that animation code never
    needs to know the part's bone axes. For example eyes.set_look(arm, yaw, pitch),
    eyes.set_blink(arm, amount), boots.set_foot(arm, side, location, ...). Each helper only sets
    values; a separate `key_*` helper (or a `frame=` argument) inserts keyframes.

EXPORT RULES (why the contract is strict)
-----------------------------------------
The model is exported to glTF (web, Android later) and USDZ (iPhone). Both carry: one skeleton,
skinned meshes, shape keys, Principled-style materials and keyframed animation. Neither carries
Blender constraints, drivers, modifiers, bone-parented objects or procedural materials. So:
  * meshes are skinned (vertex groups + the Armature modifier rigbase adds), never bone-parented;
  * constraints and drivers are fine as animator conveniences, but anything they do must reach
    deform bones or shape keys, because animation is baked to those on export.
"""
import bpy
from mathutils import Vector

from . import spec

CORE_BONES = ("root", "cog", "spin", "body")
BONE_LEN = 0.03
PART_BONES = {}     # filled by build_rig: {"core": [...], "body": [...], "eyes": [...], "boots": [...]}


def set_mode(ob, mode):
    """Make `ob` the only selected, active object and switch it to `mode` ('OBJECT', 'EDIT', 'POSE')."""
    if bpy.context.object is not None and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    if mode != "OBJECT":
        bpy.ops.object.mode_set(mode=mode)


def make_armature(col, name="Jug_Rig"):
    """Create the armature with the three core bones. All core bones point straight up (+Z), roll 0,
    so their local axes are: X = world X, Y = world Z (along the bone), Z = world -Y."""
    data = bpy.data.armatures.new(name)
    data.display_type = "STICK"
    arm = bpy.data.objects.new(name, data)
    arm.show_in_front = True
    col.objects.link(arm)
    set_mode(arm, "EDIT")
    eb = data.edit_bones
    c = Vector(spec.BODY_C)
    up = Vector((0, 0, BONE_LEN))

    root = eb.new("root")
    root.head, root.tail, root.use_deform = Vector((0, 0, 0)), up, False
    cog = eb.new("cog")
    cog.head, cog.tail, cog.parent, cog.use_deform = c, c + up, root, False
    # "spin" sits between cog and body: it turns the shell about the vertical, body then tips it.
    # Two bones, so the two motions can be animated (and layered) independently of each other.
    spin = eb.new("spin")
    spin.head, spin.tail, spin.parent, spin.use_deform = c, c + up * 0.6, cog, False
    body = eb.new("body")
    body.head, body.tail, body.parent, body.use_deform = c, c + up * 1.3, spin, True
    for b in (root, cog, spin, body):
        b.roll = 0.0
    set_mode(arm, "OBJECT")
    return arm


def bind(arm, ob):
    """Skin `ob` to the armature: Armature modifier plus object parenting (no bone parenting)."""
    ob.parent = arm
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return mod


def build_rig(col, parts, strict=True):
    """Build the given part modules into one rigged character.
    Returns (armature object, {object name: object}). A rig that breaks the part contract (see
    `check`) raises, so that it never reaches an export; `strict=False` only prints the problems,
    for looking at a part that is still being shaped."""
    objects = {}
    for part in parts:
        objects.update(part.build(col)["objects"])
    arm = make_armature(col)
    set_mode(arm, "EDIT")
    PART_BONES.clear()
    PART_BONES["core"] = list(CORE_BONES)
    for part in parts:
        before = {b.name for b in arm.data.edit_bones}
        part.add_bones(arm)
        PART_BONES[part.__name__.rsplit(".", 1)[-1]] = [b.name for b in arm.data.edit_bones if b.name not in before]
    set_mode(arm, "POSE")
    for pb in arm.pose.bones:
        pb.rotation_mode = "XYZ"
    for part in parts:
        if hasattr(part, "setup_pose"):
            part.setup_pose(arm)
    set_mode(arm, "OBJECT")
    for ob in objects.values():
        bind(arm, ob)
    problems = check(arm, objects)
    for p in problems:
        print("RIG CHECK:", p)
    if problems and strict:
        raise RuntimeError("the rig breaks the part contract: " + "; ".join(problems))
    return arm, objects


def check(arm, objects):
    """Return a list of contract violations (empty when everything is in order)."""
    problems = []
    deform = {b.name for b in arm.data.bones if b.use_deform}
    for name, ob in objects.items():
        if ob.type != "MESH":
            problems.append(f"{name}: not a mesh")
            continue
        if any(abs(v) > 1e-6 for v in ob.location) or any(abs(v) > 1e-6 for v in ob.rotation_euler) \
                or any(abs(v - 1) > 1e-6 for v in ob.scale):
            problems.append(f"{name}: object transform is not identity")
        extra = [m.name for m in ob.modifiers if m.type != "ARMATURE"]
        if extra:
            problems.append(f"{name}: unapplied modifiers {extra}")
        groups = {g.index: g.name for g in ob.vertex_groups}
        unknown = sorted(set(groups.values()) - deform)
        if unknown:
            problems.append(f"{name}: vertex groups without a deform bone: {unknown}")
        bad = 0
        for v in ob.data.vertices:
            total = sum(g.weight for g in v.groups if groups.get(g.group) in deform)
            if abs(total - 1.0) > 1e-3:
                bad += 1
        if bad:
            problems.append(f"{name}: {bad} of {len(ob.data.vertices)} vertices have weights that do not sum to 1")
        for slot in ob.material_slots:
            mat = slot.material
            if mat is None:
                problems.append(f"{name}: empty material slot")
            elif mat.use_nodes and any(n.type.startswith("TEX_") for n in mat.node_tree.nodes):
                problems.append(f"{name}: material {mat.name} uses texture nodes (will not export)")
    return problems


def weight_all(ob, bone_name):
    """Give every vertex of a rigid object full weight to one bone."""
    for g in list(ob.vertex_groups):
        ob.vertex_groups.remove(g)
    g = ob.vertex_groups.new(name=bone_name)
    g.add(list(range(len(ob.data.vertices))), 1.0, "REPLACE")
    return g
