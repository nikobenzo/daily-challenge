"""Small toolkit for authoring animation clips on the jug rig and exporting them.

HOW CLIPS ARE STORED
--------------------
One clip = one Blender Action named after the clip, stashed on an NLA track of the same name.
A clip that moves bones lives on the armature; a clip that moves shape keys lives on that mesh's
shape-key block. Clips are authored from frame 0 at FPS frames per second.

LAYERS (why clips only key some bones)
--------------------------------------
The export (see export_glb) writes a channel only for a bone a clip actually keys. Clips are
therefore layers that can play at the same time without fighting:
    body clips    key every bone in the body layer (so every body clip defines the whole body)
    eye clips     key only eye bones (gaze, lids, pupils)
    control clips key only what one slider moves, and are scrubbed rather than played
A game engine can play a body clip and still drive the eyes from code, because the body clip has
no channels for the eye joints.
"""
import bpy

FPS = 30
CHANNELS = ("location", "rotation_euler", "scale")


def setup_scene():
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.render.fps_base = 1.0
    scene.frame_start = 0


REST_KEYS = {}      # shape-key block name -> {key name: resting value}, filled by remember_rest


def remember_rest(objects):
    """Record the shape key values the parts were built with (for example the default water level):
    that is the rest state every clip returns to, and what the exported model shows untouched."""
    for ob in objects:
        keys = ob.data.shape_keys
        if keys:
            REST_KEYS[keys.name] = {kb.name: kb.value for kb in keys.key_blocks[1:]}


def reset_keys(keys):
    rest = REST_KEYS.get(keys.name, {})
    for kb in keys.key_blocks[1:]:
        kb.value = rest.get(kb.name, 0.0)


def reset_pose(arm, shape_objects=()):
    """Back to the rest pose: every pose bone to identity, every shape key to its resting value."""
    for pb in arm.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)
    for ob in shape_objects:
        if ob.data.shape_keys:
            reset_keys(ob.data.shape_keys)


class Clip:
    """Context manager: everything keyed inside lands in one action, stashed on an NLA track.

        with Clip(arm, "Jump") as clip:
            for f in range(0, 37):
                pose_for(f)
                clip.key(f, BODY_BONES)
    """

    def __init__(self, owner, name, shape_objects=(), interpolation="LINEAR"):
        self.owner = owner            # armature object, or a mesh's shape-key block (bpy.types.Key)
        self.name = name
        self.shape_objects = shape_objects
        self.interpolation = interpolation   # LINEAR for clips keyed on every frame, BEZIER for sparse keys
        self.last = 0

    def __enter__(self):
        self.owner.animation_data_create()
        self.action = bpy.data.actions.new(self.name)
        self.action.use_fake_user = True
        self.owner.animation_data.action = self.action
        return self

    def key(self, frame, bones, channels=CHANNELS):
        """Key the current pose of the named bones at `frame`."""
        for name in bones:
            pb = self.owner.pose.bones[name]
            for ch in channels:
                pb.keyframe_insert(ch, frame=frame)
        self.last = max(self.last, frame)

    def key_shapes(self, frame, names=None):
        """Key shape key values (owner must be a shape-key block)."""
        for kb in self.owner.key_blocks[1:]:
            if names is None or kb.name in names:
                kb.keyframe_insert("value", frame=frame)
        self.last = max(self.last, frame)

    def __exit__(self, exc_type, exc, tb):
        ad = self.owner.animation_data
        if exc_type is None:
            self.last = max(self.last, int(self.action.frame_range[1]))
            if self.interpolation:      # None keeps the easing the keys were authored with
                set_interpolation(self.action, self.interpolation)
            track = ad.nla_tracks.new()
            track.name = self.name
            track.strips.new(self.name, 0, self.action)
            track.mute = True
        ad.action = None
        if isinstance(self.owner, bpy.types.Object):
            reset_pose(self.owner, self.shape_objects)
        else:
            reset_keys(self.owner)
        return False


def fcurves_of(action):
    """All F-curves of an action, for both the layered (4.4+) and the legacy layout."""
    if hasattr(action, "layers") and len(action.layers):
        out = []
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    out.extend(bag.fcurves)
        return out
    return list(action.fcurves)


def set_interpolation(action, kind="LINEAR"):
    for fc in fcurves_of(action):
        for kp in fc.keyframe_points:
            kp.interpolation = kind


def strip_resting(action, tolerance=1e-6):
    """Remove F-curves that never leave the rest value (0, or 1 for scale and quaternion w), so a
    clip that keyed a whole layer ends up with channels only for what it really moves."""
    removed = 0
    if hasattr(action, "layers") and len(action.layers):
        bags = [bag for layer in action.layers for strip in layer.strips for bag in strip.channelbags]
    else:
        bags = [action]
    for bag in bags:
        for fc in list(bag.fcurves):
            rest = 1.0 if (fc.data_path.endswith("scale") or
                           (fc.data_path.endswith("rotation_quaternion") and fc.array_index == 0)) else 0.0
            if all(abs(kp.co[1] - rest) <= tolerance for kp in fc.keyframe_points):
                bag.fcurves.remove(fc)
                removed += 1
    return removed


def keyed_bones(action):
    """Names of the pose bones an action keys."""
    names = set()
    for fc in fcurves_of(action):
        if fc.data_path.startswith('pose.bones["'):
            names.add(fc.data_path.split('"')[1])
    return sorted(names)


def export_glb(path, selected_only=False):
    """Write the scene as a GLB with one glTF animation per clip.

    ACTIONS mode with "keep channels" off writes a channel only for bones a clip keys (a keyed but
    unchanging channel is kept as two keys). Control bones are exported as joints (def_bones off),
    otherwise the exporter bakes cog/root motion into every child and the layers collapse."""
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=selected_only,
        export_animations=True, export_animation_mode="ACTIONS",
        export_def_bones=False,
        export_optimize_animation_size=True,
        export_optimize_animation_keep_anim_armature=False,
        export_anim_slide_to_zero=True,
        export_morph=True, export_morph_normal=True,
        export_skins=True, export_all_influences=False,
        export_apply=False, export_yup=True,
        export_cameras=False, export_lights=False,
        export_materials="EXPORT")
