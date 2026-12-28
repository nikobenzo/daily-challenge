"""One-off: blink film strip and a rippled hero in the stills tool."""
import sys

path = sys.argv[1]
src = open(path).read()
edits = [
    ('def shot(name, clip=None, frame=0, face="open", look=(0.0, 0.0), fill=body.DEFAULT_FILL, tip=0.0, swing=0.0,\n'
     '         view="front", target=MID, distance=0.62, res=None, samples=None, aspect=1.0):',
     'def shot(name, clip=None, frame=0, face="open", look=(0.0, 0.0), fill=body.DEFAULT_FILL, tip=0.0, swing=0.0,\n'
     '         view="front", target=MID, distance=0.62, res=None, samples=None, aspect=1.0, lids=None, ripple=0.0):'),
    ('    eyes.set_expression(arm, face)\n    body.set_fill(fill)\n',
     '    eyes.set_expression(arm, face)\n'
     '    if lids:                                 # (upper, lower): a moment of a blink\n'
     '        eyes.set_lids(arm, upper=lids[0], lower=lids[1])\n'
     '    body.set_fill(fill, ripple=ripple)\n'),
    ('    shot("hero", look=(-0.25, 0.3), res=max(RES, 640), samples=max(SAMPLES, 40))',
     '    shot("hero", look=(-0.25, 0.3), res=max(RES, 800), samples=max(SAMPLES, 48), ripple=HERO_RIPPLE)'),
    ('if "fill" in sets:',
     'if "blink" in sets:\n'
     '    # the moments of eyes.key_blink: the upper lid drops, the lower one rises a little to meet it\n'
     '    for i, b in enumerate((0.0, 0.55, 1.0, 0.60, 0.12)):\n'
     '        shot("blink_%d" % i, lids=((1.0 - 0.13) * b, 0.13 * b), target=FACE, distance=0.30, res=min(RES, 384))\n'
     'if "fill" in sets:'),
    ('MID = (0.0, 0.0, CZ - 0.012)\n', 'MID = (0.0, 0.0, CZ - 0.012)\nHERO_RIPPLE = float(opt("--ripple", 0.0))\n'),
]
for old, new in edits:
    if src.count(old) != 1:
        raise SystemExit("NOT UNIQUE (%d): %r" % (src.count(old), old[:70]))
    src = src.replace(old, new)
open(path, "w").write(src)
print("patched", len(edits))
