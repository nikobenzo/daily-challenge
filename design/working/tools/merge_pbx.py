"""Carry the lines a regeneration added into the committed Xcode project.

    python3 merge_pbx.py <before.pbxproj> <after.pbxproj> <committed.pbxproj>

before/after are the same project generated here without and with the new files, so their difference is
exactly what the new files add. The committed project was generated on another machine and names a few
shared files by other ids, so the additions are placed by the neighbouring line instead of by line number.
Refuses to write unless every addition finds exactly one place.
"""
import difflib
import sys

before = open(sys.argv[1]).read().split("\n")
after = open(sys.argv[2]).read().split("\n")
target = open(sys.argv[3]).read().split("\n")

ops = difflib.SequenceMatcher(None, before, after, autojunk=False).get_opcodes()
inserts = []
for tag, i1, i2, j1, j2 in ops:
    if tag == "equal":
        continue
    if tag != "insert":
        sys.exit(f"not purely additive: {tag} at before {i1}:{i2}")
    inserts.append((i1, after[j1:j2]))


def place(index):
    """Where in the committed file the lines before[index:] begin: by the line above, else the line below."""
    above, below = before[index - 1], before[index]
    if target.count(above) == 1 and target[target.index(above) + 1] == below:
        return target.index(above) + 1
    # ids differ nearby: accept a unique neighbour on either side
    if target.count(above) == 1:
        return target.index(above) + 1
    if target.count(below) == 1:
        return target.index(below)
    sys.exit(f"no unique place for the addition after: {above!r}")


placed = sorted(((place(i), lines) for i, lines in inserts), key=lambda p: p[0], reverse=True)
for at, lines in placed:
    target[at:at] = lines
open(sys.argv[3], "w").write("\n".join(target))
print("merged", sum(len(lines) for _, lines in placed), "lines in", len(placed), "places")
