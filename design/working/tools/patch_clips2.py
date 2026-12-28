"""One-off: move my clips file to the eye part's two bone groups (gaze, face state)."""
import sys

path = sys.argv[1]
src = open(path).read()

a = src.index("def layers():")
b = src.index("def author_body_clips(")
src = src[:a] + '''def layers():
    """Bone names per layer. No bone is in two layers, so clips of different layers never fight.
      body   the core, the glass, the water, the legs, and "face" (where the eye pair sits on the belly)
      gaze   the pupils' aim bones: rotation only
      face   eyelids, pupil size and eye squash (the eye part's "state" bones)"""
    parts = rigbase.PART_BONES
    body_bones = list(parts["core"]) + parts.get("body", []) + parts.get("boots", []) + ["face"]
    return {"body": body_bones, "gaze": list(eyes.GAZE_BONES), "face": list(eyes.STATE_BONES)}


''' + src[b:]

a = src.index("# --------------------------------------------------------------------------- eye clips")
b = src.index("# --------------------------------------------------------------------------- control clips")
src = src[:a] + '''# --------------------------------------------------------------------------- eye clips
EXPRESSIONS = ("happy", "asleep", "sleepy", "wide", "sad", "focus")
BLINKING = ("open", "sleepy", "wide", "sad", "focus")      # expressions whose eyes are open enough to blink
VIEWER = (0.0, -0.75, 0.13)     # where the brand camera sits: closed-eye arcs are drawn to read from here


def eyes_home(arm):
    """Eyes open, looking straight out, the pair in its resting place (the eye part keeps its own state)."""
    eyes.set_face(arm)
    eyes.set_look(arm, 0.0, 0.0)
    eyes.set_expression(arm, "open")


def author_eye_clips(arm, look_seconds=6.0, seed=3):
    """Eye clips, built from the eye part's own motion helpers (which insert their own keys).

    gaze layer   Eyes_LookAround   idle gaze with its small movements, loops. No blinks in it: the
                                   moments it wants one are returned for the manifest.
    face layer   Face_Open         the open eye, one frame
                 Face_<Name>       from open (frame 0) into an expression (last frame). A player
                                   holds the last frame, and plays it backwards to open the eyes.
                 Blink_<Name>      one blink starting and ending on that expression
    Returns (frames per clip, blink start times in seconds within Eyes_LookAround).
    """
    made = {}
    eyes_home(arm)
    with clipkit.Clip(arm, "Eyes_LookAround", interpolation=None):
        made["Eyes_LookAround"] = eyes.key_look_around(arm, 0, seconds=look_seconds, seed=seed, blinks=False)
    blink_times = [round(f / FPS, 3) for f in eyes.look_around_blinks(look_seconds, seed)]
    eyes_home(arm)
    with clipkit.Clip(arm, "Face_Open", interpolation=None):
        eyes.set_expression(arm, "open", frame=0)
        eyes.set_expression(arm, "open", frame=1)
        made["Face_Open"] = 1
    for name in EXPRESSIONS:
        clip_name = "Face_" + name.capitalize()
        eyes_home(arm)
        eyes.set_look_at(arm, VIEWER)
        with clipkit.Clip(arm, clip_name, interpolation=None):
            made[clip_name] = eyes.key_expression(arm, 0, name, frames=6)
    for name in BLINKING:
        clip_name = "Blink_" + name.capitalize()
        eyes_home(arm)
        with clipkit.Clip(arm, clip_name, interpolation=None):
            eyes.set_expression(arm, name)
            made[clip_name] = eyes.key_blink(arm, 0)
    eyes_home(arm)
    return made, blink_times


''' + src[b:]

old = '''    gaze_bones = lay["eyes"] + ["face"]
    for control, axis in (("LookX", 0), ("LookY", 1)):
        with clipkit.Clip(arm, CONTROLS[control][0]) as clip:
            for f in range(0, n + 1):
                v = value(control, f)
                x, y = (v, 0.0) if axis == 0 else (0.0, v)
                eyes.set_look(arm, x, y)
                eyes.set_face(arm, yaw=spec.FACE_YAW + D(LOOK_FACE_YAW * x), pitch=spec.FACE_PITCH + D(LOOK_FACE_PITCH * y))
                clip.key(f, gaze_bones)
            clipkit.strip_resting(clip.action)
'''
new = '''    gaze_bones = lay["gaze"] + ["face"]          # the pupils turn, and the eye pair slides a little the same way
    eyes_home(arm)
    for control, axis in (("LookX", 0), ("LookY", 1)):
        with clipkit.Clip(arm, CONTROLS[control][0]) as clip:
            for f in range(0, n + 1):
                v = value(control, f)
                x, y = (v, 0.0) if axis == 0 else (0.0, v)
                eyes.set_look(arm, x, y)
                eyes.set_face(arm, yaw=spec.FACE_YAW + D(LOOK_FACE_YAW * x), pitch=spec.FACE_PITCH + D(LOOK_FACE_PITCH * y))
                clip.key(f, gaze_bones, channels=("rotation_euler",))
        eyes_home(arm)
'''
if src.count(old) != 1:
    raise SystemExit("control block not found")
src = src.replace(old, new)
open(path, "w").write(src)
print("patched")
