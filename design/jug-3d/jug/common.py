"""Shared Blender helpers: scene reset, materials, studio lighting, cameras and preview renders.

Written for Blender 4.5 LTS. Import inside Blender:  from jug import common, spec
"""
import math
import os

import bpy
from mathutils import Vector

from . import spec


# ---------------------------------------------------------------- scene ----
def reset_scene():
    """Empty file, metric units, Cycles on CPU."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.fps = 30
    return scene


def new_collection(name, parent=None):
    col = bpy.data.collections.new(name)
    (parent or bpy.context.scene.collection).children.link(col)
    return col


def mesh_object(name, verts, faces, col, smooth=True, edges=()):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], list(edges), [tuple(f) for f in faces])
    me.update()
    ob = bpy.data.objects.new(name, me)
    col.objects.link(ob)
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    return ob


def subsurf(ob, levels=2, render_levels=None):
    m = ob.modifiers.new("Subdivision", "SUBSURF")
    m.levels = levels
    m.render_levels = render_levels if render_levels is not None else levels
    return m


def apply_modifiers(ob):
    """Bake the object's modifier stack into its mesh (needed before export or shape keys)."""
    bpy.context.view_layer.objects.active = ob
    for o in bpy.context.view_layer.objects:
        o.select_set(o is ob)
    for m in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


# ------------------------------------------------------------ materials ----
def principled(name, color=spec.PEARL, **inputs):
    """Principled BSDF material. `color` is an sRGB hex string or a linear RGBA tuple.

    Extra keyword arguments set node inputs by name with spaces replaced by underscores, e.g.
      roughness=0.3, metallic=0.0, ior=1.45, transmission_weight=1.0, coat_weight=0.5,
      coat_roughness=0.05, subsurface_weight=0.2, emission_strength=0.0, alpha=1.0,
      specular_ior_level=0.5, sheen_weight=0.0
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = spec.hex_to_linear(color) if isinstance(color, str) else color
    lookup = {k.lower().replace(" ", "_"): k for k in bsdf.inputs.keys()}
    for key, value in inputs.items():
        socket = lookup.get(key.lower())
        if socket is None:
            raise KeyError(f"Principled BSDF has no input {key!r}. Available: {sorted(lookup)}")
        bsdf.inputs[socket].default_value = value
    return mat


def assign(ob, mat):
    ob.data.materials.clear()
    ob.data.materials.append(mat)


# ------------------------------------------------------------- lighting ----
def setup_studio(ground=True, backdrop=spec.BACKDROP):
    """Soft product-shot lighting on a pale ground, matching the reference renders.

    Key light from the upper left of the brand view, a large soft fill, and a rim light.
    Returns the collection holding the lights and ground so a caller can remove it.
    """
    scene = bpy.context.scene
    col = new_collection("Studio")

    world = bpy.data.worlds.new("StudioWorld")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = spec.hex_to_linear(backdrop)
    bg.inputs["Strength"].default_value = 0.85
    scene.world = world

    def area(name, loc, size, power, color=(1, 1, 1)):
        data = bpy.data.lights.new(name, "AREA")
        data.shape = "DISK"
        data.size = size
        data.energy = power
        data.color = color
        ob = bpy.data.objects.new(name, data)
        ob.location = loc
        col.objects.link(ob)
        aim(ob, Vector(spec.BODY_C))
        return ob

    # The brand camera sits in front (-Y). The key comes from the upper left of that view.
    area("Key", (-0.38, -0.45, 0.62), 0.55, 8.3)
    area("Fill", (0.55, -0.50, 0.22), 0.90, 2.75, (0.93, 0.96, 1.0))
    area("Rim", (0.35, 0.50, 0.45), 0.40, 5.5)
    area("Top", (0.0, -0.05, 0.80), 0.80, 2.3)

    if ground:
        bpy.ops.mesh.primitive_plane_add(size=6.0, location=(0, 0, 0))
        plane = bpy.context.active_object
        plane.name = "Studio_Ground"
        for c in list(plane.users_collection):
            c.objects.unlink(plane)
        col.objects.link(plane)
        assign(plane, principled("Studio_Ground", backdrop, roughness=0.9, specular_ior_level=0.1))
        # The ground only catches shadows; render() lays the result over a flat backdrop colour,
        # so there is no horizon line.
        plane.is_shadow_catcher = True
    scene["jug_backdrop"] = backdrop
    return col


def _composite_over_backdrop(scene, backdrop):
    """Film is rendered transparent; this lays it over a flat colour in the compositor."""
    scene.use_nodes = True
    tree = scene.node_tree
    tree.nodes.clear()
    layers = tree.nodes.new("CompositorNodeRLayers")
    over = tree.nodes.new("CompositorNodeAlphaOver")
    out = tree.nodes.new("CompositorNodeComposite")
    over.inputs[1].default_value = spec.hex_to_linear(backdrop)
    tree.links.new(layers.outputs["Image"], over.inputs[2])
    tree.links.new(over.outputs["Image"], out.inputs["Image"])


def aim(ob, target):
    direction = Vector(target) - ob.location
    ob.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


# -------------------------------------------------------------- cameras ----
# azimuth: degrees from the character's front (-Y) toward its left (+X). elevation: degrees above horizon.
VIEWS = {
    "front": (0, 8),            # the brand view: spout to screen-left, handle to screen-right
    "front_level": (0, 0),
    "quarter_r": (-40, 12),     # from the character's right: the spout comes toward the camera
    "quarter_l": (40, 12),      # from the character's left: the handle comes toward the camera
    "side_r": (-90, 8),         # looking straight down the spout
    "side_l": (90, 8),
    "back": (180, 10),
    "top": (0, 78),
    "under": (0, -40),
}


def set_camera(view="front", target=None, distance=0.62, lens=85.0, ortho=False, ortho_scale=0.26):
    """Create (or move) the scene camera. `view` is a key of VIEWS or an (azimuth, elevation) pair."""
    scene = bpy.context.scene
    az, el = VIEWS[view] if isinstance(view, str) else view
    az, el = math.radians(az), math.radians(el)
    target = Vector(target) if target is not None else Vector((0.0, 0.0, 0.092))
    cam = scene.camera
    if cam is None:
        data = bpy.data.cameras.new("Camera")
        cam = bpy.data.objects.new("Camera", data)
        scene.collection.objects.link(cam)
        scene.camera = cam
    cam.data.lens = lens
    cam.data.clip_start = 0.01
    cam.data.clip_end = 20.0
    cam.data.type = "ORTHO" if ortho else "PERSP"
    cam.data.ortho_scale = ortho_scale
    cam.location = target + distance * Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))
    aim(cam, target)
    return cam


# --------------------------------------------------------------- render ----
VIEW_TRANSFORM = "Khronos PBR Neutral"      # how scene light becomes screen colour; a caller may change these two
EXPOSURE = 0.0


def render(path, res=512, samples=32, view="front", target=None, distance=0.62, lens=85.0,
           ortho=False, ortho_scale=0.26, transparent=False, aspect=1.0, clay=False):
    """Render one still with Cycles on CPU. Keep previews at res <= 512 and samples <= 32:
    this machine has 2 cores, and every Blender process waits its turn.

    clay=True renders everything in one matte grey material: about three times faster, and the
    right way to judge shape, topology and shading before spending time on materials."""
    scene = bpy.context.scene
    if clay:
        mat = bpy.data.materials.get("Clay_Override") or principled("Clay_Override", "#B9BDC6", roughness=0.65)
        bpy.context.view_layer.material_override = mat
        samples = min(samples, 12)
    else:
        bpy.context.view_layer.material_override = None
    set_camera(view, target, distance, lens, ortho, ortho_scale)
    r = scene.render
    r.engine = "CYCLES"
    r.resolution_x = int(res * aspect)
    r.resolution_y = int(res)
    r.resolution_percentage = 100
    r.film_transparent = True
    if transparent:
        scene.use_nodes = False
    else:
        _composite_over_backdrop(scene, scene.get("jug_backdrop", spec.BACKDROP))
    r.image_settings.file_format = "PNG"
    r.image_settings.color_mode = "RGBA" if transparent else "RGB"
    r.filepath = os.path.abspath(path)
    c = scene.cycles
    c.device = "CPU"
    c.samples = samples
    c.use_adaptive_sampling = True
    c.adaptive_threshold = 0.03
    c.use_denoising = True
    c.max_bounces = 10
    c.transmission_bounces = 10
    c.glossy_bounces = 4
    c.diffuse_bounces = 3
    c.transparent_max_bounces = 10
    c.caustics_reflective = False
    c.caustics_refractive = False
    try:
        scene.view_settings.view_transform = VIEW_TRANSFORM
    except TypeError:
        scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = EXPOSURE
    os.makedirs(os.path.dirname(r.filepath), exist_ok=True)
    bpy.ops.render.render(write_still=True)
    return r.filepath


def render_views(prefix, views=("front", "quarter_r", "quarter_l", "back"), **kw):
    """Render several views to <prefix>_<view>.png and return the paths."""
    return [render(f"{prefix}_{v}.png", view=v, **kw) for v in views]


def standin_body(col):
    """A plain frosted sphere with a blue lower half, standing in for the real jug body.
    For previews of the eyes or the boots on their own. Not part of the character."""
    bpy.ops.mesh.primitive_uv_sphere_add(radius=spec.BODY_R, location=spec.BODY_C, segments=64, ring_count=32)
    glass = bpy.context.active_object
    glass.name = "Standin_Glass"
    bpy.ops.object.shade_smooth()
    sol = glass.modifiers.new("Solidify", "SOLIDIFY")
    sol.thickness = spec.GLASS_T
    sol.offset = -1
    assign(glass, principled("Standin_Glass", "#DCE9FF", roughness=0.30, ior=1.45, transmission_weight=1.0))
    bpy.ops.mesh.primitive_uv_sphere_add(radius=spec.BODY_R - spec.GLASS_T * 0.6, location=spec.BODY_C,
                                         segments=64, ring_count=32)
    water = bpy.context.active_object
    water.name = "Standin_Water"
    bpy.ops.object.shade_smooth()
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.bisect(plane_co=(0, 0, spec.BODY_C[2] + 0.012), plane_no=(0, 0, 1), clear_outer=True, use_fill=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    assign(water, principled("Standin_Water", spec.COBALT, roughness=0.15, emission_strength=0.6,
                             emission_color=spec.hex_to_linear(spec.COBALT)))
    for ob in (glass, water):
        for c in list(ob.users_collection):
            c.objects.unlink(ob)
        col.objects.link(ob)
    return glass, water
