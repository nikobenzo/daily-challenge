import sys
path = sys.argv[1]
src = open(path).read()
edits = [
    ("    if not only:\n        lengths.update(clips.author_eye_clips(arm))\n",
     "    if not only:\n        eye_lengths, blink_times = clips.author_eye_clips(arm)\n        lengths.update(eye_lengths)\n"),
    ("lengths = {}\nif \"--no-anim\"", "lengths, blink_times = {}, []\nif \"--no-anim\""),
    ('common.set_camera("front", target=(0.0, 0.0, 0.094))', 'common.set_camera("front", target=(0.0, 0.0, spec.BODY_C[2] - 0.012))'),
    ('    "expressions": ["Open"] + [e.capitalize() for e in clips.EXPRESSIONS],\n'
     '    "blinkWeight": {"Open": 1.0, "Happy": 0.0, "Asleep": 0.0, "Sleepy": 0.5, "Wide": 1.0, "Sad": 0.8, "Focus": 0.8},\n',
     '    "expressions": ["Open"] + [e.capitalize() for e in clips.EXPRESSIONS],     # clips Face_<Name>\n'
     '    "blinking": [e.capitalize() for e in clips.BLINKING],                      # clips Blink_<Name>\n'),
    ('    "gazeClip": "Eyes_LookAround",\n    "blinkClip": "Eyes_Blink",\n    "layers": layers,\n'
     '    "eyeNodes": layers["eyes"],\n    "lidNodes": getattr(eyes, "LID_BONES", []),\n',
     '    "gazeClip": "Eyes_LookAround",\n    "blinkTimes": blink_times,           # seconds into the gaze clip at which to play a blink\n'
     '    "layers": layers,\n'),
]
for old, new in edits:
    if src.count(old) != 1:
        raise SystemExit("NOT UNIQUE (%d): %r" % (src.count(old), old[:70]))
    src = src.replace(old, new)
open(path, "w").write(src)
print("patched", len(edits))
