"""The jug's animation clips.

Every body clip is a function of the frame number that returns a Pose (plain numbers in world
terms: metres and degrees). apply() turns a Pose into bone values through the parts' helpers, so
nothing here knows a bone axis except for the three core bones made by rigbase.

Layers (see clipkit): body clips key BODY bones only, eye clips key EYE bones only, control clips
key what one slider moves. The eyes are deliberately not part of body clips: an app plays a body
clip and chooses the expression separately (each clip suggests one in MANIFEST_CLIPS).
"""
import math
from dataclasses import dataclass, field, replace

import bpy
import numpy as np
from mathutils import Matrix, Vector

from . import clipkit, rigbase, spec
from .parts import body, boots, eyes

FPS = clipkit.FPS
D = math.radians


# --------------------------------------------------------------------------- pose
@dataclass
class Foot:
    dx: float = 0.0          # metres, world axes, from the standing position
    dy: float = 0.0          # (forward, toward the viewer, is -y)
    dz: float = 0.0
    pitch: float = 0.0       # degrees, + lifts the toe
    turn_out: float = 0.0    # degrees, + turns the toe away from the midline
    roll: float = 0.0        # degrees, + tilts the sole to face outward
    toe: float = 0.0         # degrees, + bends the toe up
    plant: bool = True       # True: the solver puts the lowest point of the boot exactly on the ground


@dataclass
class Pose:
    # centre of gravity: carries the shell, the water, the face and the hips
    x: float = 0.0           # metres; +x is the jug's left (screen-right), +y away from the viewer, +z up
    y: float = 0.0
    z: float = 0.0
    lean: float = 0.0        # degrees, + tips the top toward the viewer
    roll: float = 0.0        # degrees, + tips the top toward the handle side (screen-right)
    turn: float = 0.0        # degrees, + turns the whole jug to face screen-right
    # glass shell, relative to the centre of gravity (the eyes do not follow these)
    tip: float = 0.0         # degrees, + raises the spout
    swing: float = 0.0       # degrees, + swings the spout toward the viewer (a full turn is 360)
    lip_up: float = 0.0      # degrees
    lip_side: float = 0.0
    # the drop at the lip
    drop_stretch: float = 1.0
    drop_swing: float = 0.0  # degrees
    drop_fall: float = 0.0   # metres
    drop_size: float = 1.0   # 0 hides the drop (after it lands; a new one then grows at the lip)
    # water. It stays level in the world when the jug leans (apply() cancels the lean); these add
    # slosh on top: tilt of the surface, and a small rise or fall of the whole body of water.
    # Keep tilts under about 6 degrees: more can push a full jug's water through the neck.
    water_tip: float = 0.0   # degrees, + raises the surface on the spout side
    water_lean: float = 0.0  # degrees, + raises the surface on the viewer's side
    water_z: float = 0.0     # metres
    # the eye pair sliding over the belly, as offsets from its resting place
    face_yaw: float = 0.0    # degrees, + toward screen-right
    face_pitch: float = 0.0  # degrees, + up
    face_tilt: float = 0.0
    L: Foot = field(default_factory=Foot)
    R: Foot = field(default_factory=Foot)


def _local(arm, bone, world_rot):
    """A world-space rotation matrix expressed in a bone's rest frame."""
    rest = arm.data.bones[bone].matrix_local.to_3x3()
    return rest.inverted() @ world_rot @ rest


def _set_rot(pb, m):
    pb.rotation_euler = m.to_euler(pb.rotation_mode, pb.rotation_euler)


# Clips do not know how full the jug is, so the water is kept inside the glass for a jug this full.
# Fuller than this, a strongly tipped shell can cut the waterline (see water_in_shell).
DESIGN_FILL = 0.85
WATER_SLACK = math.radians(3.0)     # the water sits inside the wall thickness, which forgives this much


def water_in_shell(level, shell_axis, fill=DESIGN_FILL):
    """Level water only fits while its waterline stays on the spherical part of the shell. Past
    that, lean the water toward the shell's axis by the excess, so it never cuts through the neck.
    `level` is the wanted world orientation of the water, `shell_axis` the shell's opening axis."""
    normal = level @ Vector((0.0, 0.0, 1.0))
    excess = normal.angle(shell_axis) - (body.LAT_MAX + WATER_SLACK - body.water_lat(fill))
    if excess <= 1e-6:
        return level
    return Matrix.Rotation(excess, 3, normal.cross(shell_axis).normalized()) @ level


def apply(arm, p, water=True):
    """Put the rig into Pose p (no keyframes)."""
    pb = arm.pose.bones
    # cog: its rest frame is X = world X, Y = world Z, Z = world -Y (rigbase.make_armature)
    pb["cog"].location = (p.x, p.z, -p.y)
    tilt = Matrix.Rotation(D(p.roll), 3, "Y") @ Matrix.Rotation(D(p.lean), 3, "X")
    _set_rot(pb["cog"], _local(arm, "cog", Matrix.Rotation(D(p.turn), 3, "Z") @ tilt))
    # shell: "spin" swings it about the vertical, "body" then tips it in the plane of spout and handle
    swing, tip = Matrix.Rotation(D(p.swing), 3, "Z"), Matrix.Rotation(D(p.tip), 3, "Y")
    _set_rot(pb["spin"], _local(arm, "spin", swing))
    _set_rot(pb["body"], _local(arm, "body", tip))
    body.set_lip(arm, up=D(p.lip_up), side=D(p.lip_side))
    body.set_drop(arm, stretch=p.drop_stretch, swing=D(p.drop_swing), fall=p.drop_fall)
    pb["drop"].scale = [s * max(p.drop_size, 0.001) for s in pb["drop"].scale]
    if water:
        # the surface stays level in the world while the jug leans (undo the lean), plus the slosh.
        # The slosh is given relative to the jug's heading (toward the spout, toward the side that
        # faces the viewer), so the cog's `turn` carries its direction round with the jug; the shell
        # axis below is in that same frame. Level water looks the same under any turn, and the moves
        # turn the jug by 5 degrees at most, which shifts a slosh by less than half a degree.
        slosh = Matrix.Rotation(D(p.water_tip), 3, "Y") @ Matrix.Rotation(D(-p.water_lean), 3, "X")
        level = water_in_shell(slosh, tilt @ swing @ tip @ Vector((0.0, 0.0, 1.0)))
        _set_rot(pb["water"], _local(arm, "water", tilt.inverted() @ level))
        rest = arm.data.bones["water"].matrix_local.to_3x3()
        pb["water"].location = rest.inverted() @ Vector((0.0, 0.0, p.water_z))
    eyes.set_face(arm, yaw=spec.FACE_YAW + D(p.face_yaw), pitch=spec.FACE_PITCH + D(p.face_pitch), tilt=D(p.face_tilt))
    for side, f in (("L", p.L), ("R", p.R)):
        boots.set_foot(arm, side, dx=f.dx, dy=f.dy, dz=f.dz, pitch=D(f.pitch), turn_out=D(f.turn_out),
                       roll=D(f.roll), toe=D(f.toe))


# --------------------------------------------------------------------------- ground contact
class Ground:
    """Keeps boots out of the floor. After a pose is applied it measures the lowest point of each
    boot on the evaluated (skinned) mesh and lifts the foot, or for a planted foot drops it, so
    that point sits exactly on z = 0."""

    BELLY_GAP = 0.0004      # the belly stops this far above the rubber

    def __init__(self, arm, objects):
        self.arm = arm
        self.sets = {"L": [], "R": []}
        self.boots = [ob for ob in objects.values() if ob.name.startswith("Boot")]
        self.lifted = 0.0       # largest belly correction since it was last read (metres), for the build log
        for ob in objects.values():
            if not ob.name.startswith("Boot"):
                continue
            groups = {g.index: g.name for g in ob.vertex_groups}
            for side in "LR":
                idx = [v.index for v in ob.data.vertices
                       if sum(g.weight for g in v.groups if groups[g.group] in (f"foot.{side}", f"toe.{side}")) > 0.6]
                if idx:
                    self.sets[side].append((ob, np.array(idx)))

    def lowest(self):
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        out = {}
        for side, items in self.sets.items():
            low = 1e9
            for ob, idx in items:
                ev = ob.evaluated_get(dg)
                me = ev.to_mesh()
                co = np.empty(len(me.vertices) * 3)
                me.vertices.foreach_get("co", co)
                low = min(low, float(co[2::3][idx].min()))
                ev.to_mesh_clear()
            out[side] = low
        return out

    def belly_rise(self, p):
        """How far the body must rise for the belly to clear the boots (0 if it already does). The
        belly is a sphere about the centre of gravity, so only where that centre is matters, not
        how the jug leans or where the spout points. The hoses are meant to enter it: boots only."""
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        c = np.array(spec.BODY_C) + np.array((p.x, p.y, p.z))
        r = spec.BODY_R + self.BELLY_GAP
        rise = 0.0
        for ob in self.boots:
            ev = ob.evaluated_get(dg)
            me = ev.to_mesh()
            co = np.empty(len(me.vertices) * 3)
            me.vertices.foreach_get("co", co)
            ev.to_mesh_clear()
            d = co.reshape(-1, 3) @ np.array(ob.matrix_world.to_3x3()).T + np.array(ob.matrix_world.translation) - c
            h2 = d[:, 0] ** 2 + d[:, 1] ** 2
            inside = (h2 + d[:, 2] ** 2 < r * r) & (d[:, 2] < 0.0)
            if inside.any():
                rise = max(rise, float((np.sqrt(r * r - h2[inside]) + d[inside, 2]).max()))
        return rise

    def room(self, p, probe=0.04):
        """How far the body can sink below its resting height, with the feet as in p, before the
        belly rests on the boots (metres)."""
        q = replace(p, z=-probe, L=replace(p.L), R=replace(p.R))
        self._feet(q)
        apply(self.arm, q)
        return probe - self.belly_rise(q)

    DROP_FLOOR = 0.006      # the falling drop stops with its centre this far above the ground

    def _feet(self, p):
        apply(self.arm, p)
        low = self.lowest()
        for side, f in (("L", p.L), ("R", p.R)):
            if f.plant or low[side] < 0.0:
                f.dz -= low[side]

    def settle(self, p):
        """Apply p, then correct each foot's height, keep the belly out of the boots and stop a
        falling drop at the floor. Returns the corrected pose."""
        self._feet(p)
        apply(self.arm, p)
        rise = self.belly_rise(p)
        if rise > 0.0:
            p.z += rise
            self.lifted = max(self.lifted, rise)
            apply(self.arm, p)
        if p.drop_fall > 0.0:
            # how far below the floor the drop has got: it splats and is gone within 3 cm of overshoot
            under = self.DROP_FLOOR - self.arm.pose.bones["drop"].head.z
            if under > 0.0:
                p.drop_fall -= under
                p.drop_size *= clamp(1.0 - under / 0.03)
                p.drop_stretch = 0.6
        apply(self.arm, p)
        return p


# --------------------------------------------------------------------------- small maths
def clamp(v, a=0.0, b=1.0):
    return max(a, min(b, v))


def span(f, a, b):
    """0 before frame a, 1 after frame b, linear in between."""
    return clamp((f - a) / float(b - a))


def ease(t):
    t = clamp(t)
    return t * t * (3 - 2 * t)


def ease_in(t):
    t = clamp(t)
    return t * t


def ease_out(t):
    t = clamp(t)
    return 1 - (1 - t) * (1 - t)


def bump(t):
    """0 -> 1 -> 0 over t in 0..1."""
    return math.sin(math.pi * clamp(t))


def wave(f, period, phase=0.0):
    return math.sin(2 * math.pi * (f / period) + phase)


def ring(t, cycles, damping):
    """A damped wobble that starts at 1 and dies away: for settles after a landing."""
    t = max(t, 0.0)
    return math.exp(-damping * t) * math.cos(2 * math.pi * cycles * t)


# --------------------------------------------------------------------------- body clips
# Measured on the built model by author_body_clips before any clip is written (Ground.room):
SQUAT = 0.0065                  # how far the standing jug can sink before its belly rests on the cuffs
SIT = 0.0080                    # the same with the feet as in sleep()
K = spec.BOOT_LEN / 0.052       # the foot moves below were drawn for a 52 mm boot


def idle(f, n=120):
    p = Pose()
    p.z = 0.0011 * wave(f, n / 2)                       # two slow breaths
    p.x = 0.0016 * wave(f, n)
    p.roll = 1.1 * wave(f, n, 0.4)
    p.lean = 0.6 * wave(f, n / 2, 1.0)
    p.tip = 1.2 * wave(f, n, -0.9)                      # the shell trails the sway
    p.swing = 1.6 * wave(f, n, 1.3)
    p.water_tip = -1.4 * wave(f, n, -1.5)
    p.water_lean = 0.8 * wave(f, n / 2, 0.3)
    p.drop_swing = 5.0 * wave(f, n, -2.0)
    p.drop_stretch = 1.0 + 0.05 * wave(f, n / 2, 0.8)
    # one small double toe tap with the left foot late in the loop
    tap = bump(span(f, 74, 80)) + bump(span(f, 82, 88))
    p.L.toe = 16 * tap
    p.L.pitch = 3 * tap
    return p


def walk(f, n=24, stride=0.024 * K, lift=0.008 * K):
    """A waddle on the spot, facing the viewer: the planted foot slides back as on a treadmill."""
    p = Pose()
    u = (f % n) / n
    for side, phase, foot in (("L", 0.0, p.L), ("R", 0.5, p.R)):
        v = (u + phase) % 1.0
        if v < 0.5:                                     # stance: front to back
            s = v / 0.5
            foot.dy = -stride / 2 + stride * s
            foot.pitch = 18 * (1 - span(s, 0.0, 0.22)) - 24 * ease_in(span(s, 0.62, 1.0))
            foot.toe = max(0.0, -foot.pitch) * 0.9      # the toe stays flat while the heel peels up
            foot.plant = True
        else:                                           # swing: back to front, through the air
            s = (v - 0.5) / 0.5
            foot.dy = stride / 2 - stride * ease(s)
            foot.dz = lift * bump(s)
            foot.dx = (1 if side == "L" else -1) * 0.003 * bump(s)     # swings round the belly, not through it
            foot.pitch = -24 + 42 * ease(span(s, 0.0, 0.8))
            foot.toe = 20 * (1 - span(s, 0.0, 0.3))
            foot.plant = False
        foot.turn_out = 3.0
    left_stance = math.sin(2 * math.pi * u)             # +1 in the middle of the left foot's stance
    p.x = 0.0042 * left_stance
    p.roll = 3.2 * left_stance
    p.turn = -4.0 * math.cos(2 * math.pi * u)
    p.z = -0.0012 + 0.0040 * abs(math.sin(2 * math.pi * u))     # highest as the free foot passes under the belly
    p.lean = 2.5
    p.tip = 2.6 * wave(f, n / 2, 0.6)
    p.swing = 3.5 * math.cos(2 * math.pi * u)
    p.water_tip = -3.2 * left_stance
    p.water_lean = 1.6 * wave(f, n / 2, -0.4)
    p.water_z = 0.0006 * wave(f, n / 2, 2.2)
    p.drop_swing = 14 * wave(f, n / 2, -1.2)
    p.drop_stretch = 1.0 + 0.10 * wave(f, n / 2, 0.2)
    p.face_tilt = -1.5 * left_stance
    return p


PUSH_PITCH, PUSH_TOE = -23.0, 21.0      # the foot at the moment of push-off: heel up, toe flat


def _air(p, cog_z, f, takeoff, landing, tuck=0.006, spread=0.0, sole_out=0.0, toes=-28.0):
    """Feet during a jump: they trail the body at take-off, tuck at the top, reach for the ground."""
    s = span(f, takeoff, landing)
    air = bump(s)
    for sign, foot in ((1, p.L), (-1, p.R)):
        foot.plant = False
        follow = ease_out(span(f, takeoff, takeoff + 4))            # legs stretch before the feet leave
        foot.dz = max(0.0, cog_z * follow + tuck * air - 0.004 * (1 - follow))
        foot.dx = sign * spread * air
        foot.roll = sole_out * air
        # leaves the ground off the toes (the push-off pose), points them in the air, flexes to land flat
        push = 1 - ease(span(s, 0.0, 0.3))
        foot.pitch = PUSH_PITCH * push + toes * air * (1 - push) + 7 * bump(span(s, 0.72, 1.0))
        foot.toe = PUSH_TOE * push
    return p


def jump(f, n=42, height=0.046):
    p = Pose()
    up, down = 10, 27                                   # take-off and landing frames
    crouch = ease(span(f, 0, 7)) * (1 - span(f, 7, up))
    if f <= up:
        p.z = -SQUAT * crouch
        p.lean = 4.0 * crouch
        p.tip = -5.0 * crouch
        heel = ease_in(span(f, 7, up))
        for foot in (p.L, p.R):
            foot.pitch = PUSH_PITCH * heel
            foot.toe = PUSH_TOE * heel
        p.water_z = -0.0015 * crouch
        p.drop_stretch = 1.0 + 0.25 * crouch
    elif f < down:
        s = (f - up) / float(down - up)
        p.z = height * 4 * s * (1 - s)
        p.lean = -3.0 * bump(s)
        p.tip = 9.0 * math.sin(math.pi * s) - 4.0 * span(s, 0.7, 1.0)
        p.swing = 6.0 * bump(s)
        p.water_z = 0.003 * bump(s)
        p.water_tip = 5.0 * math.sin(2 * math.pi * s)
        p.drop_stretch = 1.0 + 0.5 * (1 - s) * (1 - s) - 0.15 * bump(s)
        p.drop_swing = -18 * math.sin(2 * math.pi * s)
        p.face_pitch = 3.0 * bump(s)
        _air(p, p.z, f, up, down)
    else:
        t = (f - down) / float(n - down)
        squash = ring(t, 2.2, 5.5)
        hit = ease_out(span(f, down, down + 3))
        p.z = -SQUAT * hit * squash
        p.lean = 5.0 * hit * squash
        p.tip = -9.0 * ring(t, 2.0, 4.5) * hit
        p.water_z = -0.003 * ring(t, 2.6, 4.0) * hit
        p.water_tip = 6.0 * ring(t, 2.4, 3.5) * math.sin(2 * math.pi * 1.2 * t)
        p.drop_stretch = 1.0 + 0.45 * ring(t, 2.5, 4.0) * hit
        p.drop_swing = 20 * ring(t, 2.0, 3.5) * math.sin(2 * math.pi * t)
        p.L.turn_out = p.R.turn_out = 4.0 * hit * (1 - t)
    return p


def cheer(f, n=64, height=0.052):
    """Goal reached: a jump with the shell spinning once under the eyes, legs kicked out in a star."""
    p = Pose()
    up, down = 9, 31
    crouch = ease(span(f, 0, 6)) * (1 - span(f, 6, up))
    spin = 360.0 * ease(span(f, up - 2, down + 3))
    if f <= up:
        p.z = -SQUAT * crouch
        p.lean = 3.0 * crouch
        heel = ease_in(span(f, 6, up))
        for foot in (p.L, p.R):
            foot.pitch = PUSH_PITCH * heel
            foot.toe = PUSH_TOE * heel
    elif f < down:
        s = (f - up) / float(down - up)
        p.z = height * 4 * s * (1 - s)
        p.roll = 5.0 * math.sin(2 * math.pi * s)
        p.water_z = 0.003 * bump(s)
        p.water_tip = 5.0 * math.sin(3 * math.pi * s)
        p.face_pitch = 4.0 * bump(s)
        _air(p, p.z, f, up, down, tuck=0.004, spread=0.019 * K, sole_out=52.0, toes=-8.0)
    else:
        t = (f - down) / float(n - down)
        hit = ease_out(span(f, down, down + 3))
        hop = bump(span(f, down + 9, down + 19))        # one small extra bounce of joy
        p.z = -SQUAT * hit * ring(t, 2.4, 6.0) + 0.007 * hop
        p.lean = 3.5 * hit * ring(t, 2.2, 5.0)
        p.roll = -4.0 * hop
        p.water_z = -0.003 * ring(t, 2.6, 4.0) * hit
        p.water_tip = 6.0 * ring(t, 2.2, 3.0) * math.sin(2 * math.pi * 1.5 * t)
        if hop > 0.05:
            for foot in (p.L, p.R):
                foot.plant = False
                foot.dz = 0.004 * hop
    p.swing = spin
    p.tip = 10.0 * bump(span(f, up, down)) - 6.0 * ring(span(f, down, n), 2.0, 4.5) * span(f, down, down + 3)
    p.drop_swing = 30 * bump(span(f, up, down + 6)) * math.sin(f * 0.9)
    p.drop_stretch = 1.0 + 0.5 * bump(span(f, up - 2, down))
    return p


def hello(f, n=60):
    """A greeting without arms: lean onto the left foot, lift the right one out to the side and wag it."""
    p = Pose()
    go = ease(span(f, 0, 10)) * (1 - ease(span(f, 46, 58)))
    wag = math.sin(2 * math.pi * span(f, 12, 46) * 3.0) * go
    p.x = 0.0065 * go
    p.roll = 6.0 * go + 1.2 * wag
    p.z = 0.002 * go + 0.0012 * abs(wag)
    p.tip = 16.0 * go + 3.0 * wag                       # spout up: chin up, hello
    p.swing = 14.0 * go
    p.water_tip = -4.0 * go + 3.0 * wag
    p.face_pitch = 4.0 * go
    p.face_tilt = 5.0 * go
    p.drop_swing = 18 * wag
    p.R.plant = go < 0.02
    p.R.dx = -0.018 * K * go
    p.R.dz = 0.017 * K * go
    p.R.roll = 34.0 * go
    p.R.turn_out = 10.0 * go + 26.0 * wag
    p.R.pitch = -8.0 * go
    p.L.turn_out = 4.0 * go
    return p


def dance(f, n=32):
    """A side-to-side bounce: weight swaps feet on the beat, the free foot taps its heel out."""
    p = Pose()
    u = (f % n) / n
    beat = math.sin(2 * math.pi * u)                    # +1 on the left foot, -1 on the right
    bounce = abs(math.sin(2 * math.pi * u))
    p.x = 0.006 * beat
    p.z = -0.004 + 0.007 * bounce
    p.roll = 6.0 * beat
    p.turn = 5.0 * math.cos(2 * math.pi * u)
    p.swing = 22.0 * math.sin(2 * math.pi * u - 0.5)    # the spout whips after the hips
    p.tip = 7.0 * bounce
    p.water_tip = -5.5 * math.sin(2 * math.pi * u - 0.9)
    p.water_z = 0.0012 * math.sin(4 * math.pi * u - 0.8)
    p.drop_swing = 30 * math.sin(2 * math.pi * u - 1.4)
    p.drop_stretch = 1.0 + 0.18 * bounce
    p.face_tilt = -4.0 * beat
    p.face_yaw = 3.0 * beat
    for sign, foot in ((1, p.L), (-1, p.R)):
        free = clamp(-sign * beat)                      # 1 when this foot carries no weight
        foot.plant = free < 0.15
        foot.dx = sign * 0.010 * K * free
        foot.dz = 0.006 * bump(free)
        foot.pitch = 26.0 * free                        # heel down, toe up
        foot.turn_out = 14.0 * free
    return p


def pour(f, n=78):
    """Tips the spout down until the drop lets go, watches it fall, then stands up as a new one forms."""
    p = Pose()
    go = ease(span(f, 0, 16)) * (1 - ease(span(f, 52, 72)))
    p.roll = -9.0 * go
    p.x = -0.004 * go
    p.tip = -34.0 * go
    p.lip_up = -10.0 * go
    p.water_tip = 3.0 * wave(f, 26) * go
    p.face_yaw = -9.0 * go
    p.face_pitch = -5.0 * go
    p.L.toe = 14.0 * go                                 # up on the toes of the far foot
    p.L.pitch = -14.0 * go
    release, regrow = 30, 50
    swell = ease(span(f, 8, release))
    if f < release:                                     # the drop hangs heavier and heavier
        p.drop_stretch = 1.0 + 0.9 * swell
        p.drop_swing = 8.0 * go * wave(f, 20)
    elif f < regrow:                                    # it lets go: a slow, toy-like gravity.
        t = (f - release) / FPS                         # Ground.settle stops it at the floor and hides it.
        p.drop_fall = 0.5 * 3.2 * t * t
        p.drop_stretch = 1.9 - 0.6 * span(f, release, release + 3) + 0.4 * span(f, release + 3, regrow)
    else:                                               # the next drop grows at the lip
        grow = ease(span(f, regrow, 72))
        p.drop_size = grow
        p.drop_stretch = 0.6 + 0.4 * grow
    return p


def boing(f, n=34):
    """A tap on the glass: squash, spring back, wobble."""
    p = Pose()
    t = f / float(n)
    hit = ease_out(span(f, 0, 3))
    spring = ring(t, 3.0, 5.0)
    p.z = -0.9 * SQUAT * hit * spring
    p.lean = -4.0 * hit * ring(t, 2.5, 4.5)
    p.roll = 2.5 * hit * ring(t, 3.5, 5.0) * math.sin(2 * math.pi * 2 * t)
    p.tip = 8.0 * hit * ring(t, 2.6, 3.8) * math.cos(2 * math.pi * 0.5 * t + 1.0)
    p.swing = 5.0 * hit * ring(t, 2.2, 3.5)
    p.water_z = -0.0035 * hit * ring(t, 3.4, 3.6)
    p.water_tip = 6.0 * hit * ring(t, 2.8, 3.0) * math.sin(2 * math.pi * 1.7 * t)
    p.water_lean = 5.0 * hit * ring(t, 2.4, 3.2)
    p.drop_stretch = 1.0 + 0.5 * hit * ring(t, 3.2, 3.5)
    p.drop_swing = 22 * hit * ring(t, 2.0, 3.0) * math.sin(2 * math.pi * 1.5 * t)
    p.face_pitch = 2.5 * hit * ring(t, 3.0, 5.0)
    return p


def sleep(f, n=150):
    """Dozing on its feet: sunk onto its boots, leaning to one side, slow breath, the spout drooping."""
    p = Pose()
    breath = 0.5 - 0.5 * math.cos(2 * math.pi * f / n)
    p.z = -SIT + 0.0018 * breath                      # resting on its boots at the bottom of each breath
    p.x = 0.003
    p.lean = 3.0 - 1.0 * breath
    p.roll = 8.0 + 1.0 * breath
    p.tip = -10.0 - 2.0 * breath
    p.swing = -6.0
    p.water_tip = 0.8 * wave(f, n, 1.0)
    p.face_pitch = -5.0
    p.face_tilt = 5.0
    p.drop_stretch = 1.0 + 0.25 * breath
    for sign, foot in ((1, p.L), (-1, p.R)):
        foot.dx = sign * 0.004 * K
        foot.turn_out = 9.0
    return p


def thirsty(f, n=120):
    """Running low: slumped, pigeon-toed, a slow sad sway and one sigh per loop."""
    p = Pose()
    sigh = bump(span(f, 60, 100))
    p.z = -(0.7 + 0.25 * sigh) * SQUAT
    p.lean = 7.0 + 2.0 * sigh
    p.roll = -2.0 + 1.6 * wave(f, n)
    p.x = 0.001 * wave(f, n)
    p.tip = -13.0 - 3.0 * sigh
    p.swing = 8.0
    p.water_tip = 1.5 * wave(f, n, -1.0)
    p.face_pitch = -7.0 - 2.0 * sigh
    p.face_tilt = -3.0
    p.drop_stretch = 1.0 + 0.12 * sigh
    p.drop_swing = 4.0 * wave(f, n, 0.5)
    for foot in (p.L, p.R):
        foot.turn_out = -17.0                           # toes together; more and the big toes overlap
    return p


# name: (function, frames, loop)
BODY_CLIPS = {
    "Idle": (idle, 120, True),
    "Walk": (walk, 24, True),
    "Dance": (dance, 32, True),
    "Jump": (jump, 42, False),
    "Hello": (hello, 60, False),
    "Cheer": (cheer, 64, False),
    "Pour": (pour, 78, False),
    "Boing": (boing, 34, False),
    "Sleep": (sleep, 150, True),
    "Thirsty": (thirsty, 120, True),
}

# What the viewer (and the app) needs to know about each body clip.
MANIFEST_CLIPS = {
    "Idle": {"label": "Idle", "loop": True},
    "Walk": {"label": "Walk", "loop": True},
    "Dance": {"label": "Dance", "loop": True, "face": "Happy"},
    "Jump": {"label": "Jump", "loop": False, "then": "Idle", "face": "Wide"},
    "Hello": {"label": "Hello", "loop": False, "then": "Idle", "face": "Happy"},
    "Cheer": {"label": "Cheer", "loop": False, "then": "Idle", "face": "Happy"},
    "Pour": {"label": "Pour a drop", "loop": False, "then": "Idle", "face": "Focus"},
    "Boing": {"label": "Tap", "loop": False, "then": "Idle", "face": "Wide"},
    "Sleep": {"label": "Sleep", "loop": True, "face": "Asleep"},
    "Thirsty": {"label": "Thirsty", "loop": True, "face": "Sad"},
}


def layers():
    """Bone names per layer. No bone is in two layers, so clips of different layers never fight.
      body   the core, the glass, the water, the legs, and "face" (where the eye pair sits on the belly)
      gaze   the pupils' aim bones: rotation only
      face   eyelids, pupil size and eye squash (the eye part's "state" bones)"""
    parts = rigbase.PART_BONES
    body_bones = list(parts["core"]) + parts.get("body", []) + parts.get("boots", []) + ["face"]
    return {"body": body_bones, "gaze": list(eyes.GAZE_BONES), "face": list(eyes.STATE_BONES)}


def measure_room(ground):
    """Measure SQUAT and SIT on the built model. Call once before using any body clip function."""
    global SQUAT, SIT
    SQUAT = ground.room(Pose())
    SIT = ground.room(sleep(0))
    print(f"ROOM above the boots: standing {SQUAT * 1e3:.2f} mm, sitting {SIT * 1e3:.2f} mm")


def author_body_clips(arm, objects, only=None):
    ground = Ground(arm, objects)
    measure_room(ground)
    bones = layers()["body"]
    made = {}
    for name, (fn, frames, loop) in BODY_CLIPS.items():
        if only and name not in only:
            continue
        ground.lifted = 0.0
        with clipkit.Clip(arm, name) as clip:
            for f in range(0, frames + 1):
                # frame `frames` repeats frame 0 in a loop, and is the settled rest in a one-shot
                ground.settle(fn(f % frames if loop else f, frames))
                clip.key(f, bones)
        if ground.lifted > 0.0002:
            print(f"LIFTED {name}: the belly was raised off the boots by up to {ground.lifted * 1e3:.1f} mm")
        made[name] = frames
    return made


# --------------------------------------------------------------------------- eye clips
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


# --------------------------------------------------------------------------- control clips
# A control clip is a ruler: frame number = slider position. It is scrubbed, never played, and a
# player adds its difference from the rest pose on top of whatever else is playing.
CONTROL_FRAMES = 40
CONTROLS = {
    # id: (clip, min, max, default, unit)
    "LookX": ("Ctl_LookX", -1.0, 1.0, 0.0, ""),
    "LookY": ("Ctl_LookY", -1.0, 1.0, 0.0, ""),
    "Swing": ("Ctl_Swing", -180.0, 180.0, 0.0, "deg"),
    "TipUp": ("Ctl_Tip", -35.0, 45.0, 0.0, "deg"),
    "Fill": ("Ctl_Fill", 0.0, 1.0, body.DEFAULT_FILL, "ml"),
}
LOOK_FACE_YAW = 7.0      # degrees the whole eye pair slides toward where it looks
LOOK_FACE_PITCH = 5.0


def author_control_clips(arm, objects):
    lay = layers()
    n = CONTROL_FRAMES

    def value(control, f):
        _, lo, hi, _, _ = CONTROLS[control]
        return lo + (hi - lo) * f / n

    gaze_bones = lay["gaze"] + ["face"]          # the pupils turn, and the eye pair slides a little the same way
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

    with clipkit.Clip(arm, CONTROLS["Swing"][0]) as clip:
        for f in range(0, n + 1):
            apply(arm, Pose(swing=value("Swing", f)))
            clip.key(f, ["spin"], channels=("rotation_euler",))
    with clipkit.Clip(arm, CONTROLS["TipUp"][0]) as clip:
        for f in range(0, n + 1):
            apply(arm, Pose(tip=value("TipUp", f)))     # also leans the water when the tip is steep
            clip.key(f, ["body", "water"], channels=("rotation_euler",))

    water = objects["Jug_Water"]
    with clipkit.Clip(water.data.shape_keys, CONTROLS["Fill"][0]) as clip:
        for f in range(0, n + 1):
            body.set_fill(value("Fill", f))
            clip.key_shapes(f)
    return {c[0]: n for c in CONTROLS.values()}


def manifest_controls():
    return {cid: {"clip": clip, "min": lo, "max": hi, "default": default, "unit": unit}
            for cid, (clip, lo, hi, default, unit) in CONTROLS.items()}


# --------------------------------------------------------------------------- self-check
def check_axes(arm):
    """Catch a sign mistake before it is baked into every clip: pose, measure, compare."""
    problems = []

    def tail_of(bone):
        bpy.context.view_layer.update()
        pb = arm.pose.bones[bone]
        return pb.tail - pb.head

    def spout_dir():
        bpy.context.view_layer.update()
        m = arm.pose.bones["body"].matrix.to_3x3() @ arm.data.bones["body"].matrix_local.to_3x3().inverted()
        return m @ Vector((-1.0, 0.0, 0.0))

    tests = [
        ("lean tips the top toward the viewer", Pose(lean=20), lambda: tail_of("cog").y < -0.005),
        ("roll tips the top toward the handle", Pose(roll=20), lambda: tail_of("cog").x > 0.005),
        ("z lifts the body", Pose(z=0.01), lambda: abs(arm.pose.bones["cog"].head.z - spec.BODY_C[2] - 0.01) < 1e-5),
        ("y moves the body away from the viewer", Pose(y=0.01), lambda: abs(arm.pose.bones["cog"].head.y - 0.01) < 1e-5),
        ("tip raises the spout", Pose(tip=30), lambda: spout_dir().z > 0.4),
        ("swing brings the spout toward the viewer", Pose(swing=30), lambda: spout_dir().y < -0.4),
        ("turn faces the jug screen-right", Pose(turn=30),
         lambda: (arm.pose.bones["cog"].matrix.to_3x3() @ arm.data.bones["cog"].matrix_local.to_3x3().inverted() @ Vector((0, -1, 0))).x > 0.4),
        ("the water stays level when the jug leans", Pose(lean=15, roll=10), lambda: tail_of("water").normalized().z > 0.9999
         if abs(arm.data.bones["water"].matrix_local.to_3x3().col[1].z) > 0.99 else True),
    ]
    for label, pose, ok in tests:
        apply(arm, pose)
        bpy.context.view_layer.update()
        if not ok():
            problems.append(label)
    apply(arm, Pose())
    return problems
