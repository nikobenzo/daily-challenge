"""Shared measurements and names for the jug character. Everything is in metres.

Character space (Blender, Z up). The jug FACES THE VIEWER, as in the reference art:
  ground      z = 0
  forward     -Y   (the eyes look this way; Blender's front view is the brand view)
  left        +X   (the character's left; bones and objects ending .L)
  right       -X   (the character's right; bones and objects ending .R)
  spout       points to -X (screen-left in the front view)
  handle      sits on +X (screen-right in the front view)

Three things make the rig flexible, and every part must respect them:
  1. The belly is an exact sphere of radius BODY_R centred at BODY_C (below latitude
     BODY_SPHERE_MAX_LAT). The glass shell can therefore rotate about BODY_C in any
     direction (to point the spout) while the eyes, the legs and the water stay put.
  2. The eyes ride on a "face" pivot at BODY_C, so they slide over the belly and keep
     facing the viewer whatever the shell does.
  3. The legs hang from the "cog" pivot, not from the shell, for the same reason.
"""
import math

# ---- body -----------------------------------------------------------------
BODY_R = 0.058                      # belly is a sphere of this radius...
BODY_C = (0.0, 0.0, 0.110)          # ...centred here. Belly bottom is at z = 0.052.
BODY_SPHERE_MAX_LAT = math.radians(40)   # outer surface is an exact sphere below this latitude
GLASS_T = 0.0026                    # wall thickness of the glass shell
RIM_R = 0.038                       # radius of the opening at the handle side of the rim
RIM_Z = BODY_C[2] + 0.98 * BODY_R   # height of the rim at the handle side
SPOUT_TIP = (-1.22 * BODY_R, 0.0, BODY_C[2] + 1.33 * BODY_R)   # tip of the lip
HANDLE_TUBE_R = 0.0100              # radius of the handle's tube
HANDLE_REACH = 1.66 * BODY_R        # how far the outside of the loop sits from the body centre (+X)
WATER_MAX_Z = BODY_C[2] + 0.62 * BODY_R   # water surface at 100 % fill (stays inside the spherical zone)
WATER_MIN_Z = BODY_C[2] - 0.76 * BODY_R   # water surface at 0 % fill: a shallow puddle that hides the hip sockets

# ---- face (the eyes slide over the belly on a "face" pivot at BODY_C) -------
FACE_YAW = math.radians(-29)        # rest: the eye pair sits toward the spout side (-X). Positive yaw is toward +X.
FACE_PITCH = math.radians(20)       # rest: elevation of the eye pair above the belly's equator
EYE_SPACING = 0.0190                # centre-to-centre distance of the two eyes along the surface (they nearly touch)
EYE_W = 0.0185                      # eye white: width
EYE_H = 0.0241                      # eye white: height
EYE_BULGE = 0.0067                  # how far the eye white stands proud of the glass
EYE_DESIGN_W = 0.0165               # the width the eye rig was drawn at; its pupil scales from this

# ---- legs and boots -------------------------------------------------------
HIP_X = 0.020                       # hip pivots sit at (+/-HIP_X, 0, HIP_Z) ...
HIP_Z = 0.0565                      # ...about 1 mm inside the belly surface (which is at z = 0.0556 there).
                                    # The glass is see-through: only a small ball end of the leg may sit inside it.
# Boot and leg are one design scaled as a whole: keep these five in the same ratio (here 1.14 x the
# first draft of 52 x 30 x 40 mm, which read too dainty under the belly).
LEG_R = 0.007752                    # leg radius
ANKLE_Z = 0.0342                    # ankle pivot height when standing
BOOT_LEN = 0.05928                  # heel to toe. Toes point forward (-Y).
BOOT_W = 0.0342                     # widest part of the sole (along X)
BOOT_H = 0.0456                     # ground to top of the rolled cuff when standing
BOOT_TOE_OUT = math.radians(15)     # each boot turns out by this much in the rest pose

# ---- colours (sRGB hex, from the Soft 3D direction) -------------------------
INK = "#101B34"
COBALT = "#123CF0"
GLACIER = "#AACDFF"
MIST = "#E8EDF5"
VERMILION = "#ED3827"
PEARL = "#F8F9FC"
BACKDROP = "#F3F4FB"

# ---- naming (keep names unique across parts) --------------------------------
# core bones (made by rigbase): "root" (ground), "cog" (at BODY_C), "body" (at BODY_C, turns the shell)
# body part:  objects "Jug_*"            bones "lip", "drop", ...
# eyes part:  objects "Eye_*"            bones "face", "eye.L", "pupil.L", ...
# boots part: objects "Boot_*", "Leg_*"  bones "thigh.L", "shin.L", "foot.L", "toe.L", "ik_foot.L", ...


def hex_to_linear(h, alpha=1.0):
    """'#RRGGBB' (sRGB) -> (r, g, b, a) in linear, as Blender material inputs expect."""
    h = h.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2], alpha)


def sphere_point(yaw, pitch, r=BODY_R):
    """Point on the belly sphere. yaw: from forward (-Y), positive toward left (+X). pitch: up from the equator."""
    cx, cy, cz = BODY_C
    return (cx + r * math.sin(yaw) * math.cos(pitch),
            cy - r * math.cos(yaw) * math.cos(pitch),
            cz + r * math.sin(pitch))
