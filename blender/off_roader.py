"""Off-Roader: lifted, boxy, chunky tires, roof rack, round lamps plus a roof light bar.

Wheelbase 2.60 m (wheels at Y = +-1.30), wheel diameter 0.80 m, track 1.62 m. See Cars/off_roader/car.json.
The body is lifted well off the ground; mud flaps reach down to Z = 0.08 so the app sees the car
standing on the ground.
"""
from mathutils import Vector

from carkit import arch_cutter, box, chamfer, cut, disc, join, mirror_x, prism, reset_scene

WHEEL_Y = 1.30
WHEEL_Z = 0.40


def build():
    reset_scene()
    parts = []

    lower = chamfer(box("lower", "paint", -0.93, 0.93, -2.10, 2.15, 0.50, 1.15), 0.06)
    for y in (WHEEL_Y, -WHEEL_Y):
        for x in (0.93, -0.93):
            cutter = arch_cutter(y, WHEEL_Z, 0.50, 0.44)
            cutter.location.x = x
            cut(lower, cutter)
    parts.append(lower)

    # Upright glasshouse, pillars and a flat roof.
    parts.append(prism("glass", "glass", (-0.90, 0.90, -2.00, 0.95, 1.15), (-0.84, 0.84, -1.98, 0.70, 1.74)))
    parts.append(prism("b_pillar", "paint", (-0.905, 0.905, -0.42, -0.30, 1.15), (-0.845, 0.845, -0.42, -0.30, 1.74)))
    parts.append(prism("c_pillar", "paint", (-0.905, 0.905, -1.36, -1.22, 1.15), (-0.845, 0.845, -1.36, -1.22, 1.74)))
    parts.append(chamfer(box("roof", "paint", -0.88, 0.88, -2.02, 0.74, 1.72, 1.82), 0.03))

    # Roof rack with a light bar across its front.
    parts.append(box("rack_front", "trim", -0.76, 0.76, 0.40, 0.48, 1.82, 1.90))
    parts.append(box("rack_rear", "trim", -0.76, 0.76, -1.66, -1.58, 1.82, 1.90))
    parts.append(box("rack_mid", "trim", -0.76, 0.76, -0.66, -0.60, 1.82, 1.88))
    parts.append(box("roof_lights", "light_head", -0.56, 0.56, 0.48, 0.58, 1.86, 1.96))

    # Chunky bumpers, grille and a spare wheel on the tailgate.
    parts.append(chamfer(box("bumper_front", "trim", -0.95, 0.95, 2.08, 2.32, 0.36, 0.58), 0.03))
    parts.append(chamfer(box("bumper_rear", "trim", -0.95, 0.95, -2.30, -2.06, 0.36, 0.56), 0.03))
    parts.append(box("grille", "trim", -0.44, 0.44, 2.13, 2.19, 0.70, 1.02))
    parts.append(disc("spare", "trim", Vector((0, -2.20, 1.00)), 0.36, 0.18, axis="Y", segments=12))

    side = [
        box("rail", "trim", 0.70, 0.76, -1.66, 0.48, 1.82, 1.90),
        disc("lamp", "light_head", Vector((0.66, 2.175, 0.88)), 0.12, 0.05, axis="Y", segments=10),
        box("indicator_front", "light_amber", 0.62, 0.86, 2.13, 2.19, 0.64, 0.72),
        box("tail", "light_tail", 0.74, 0.90, -2.15, -2.09, 0.80, 1.06),
        box("indicator_rear", "light_amber", 0.74, 0.90, -2.15, -2.09, 0.70, 0.80),
        box("step", "trim", 0.90, 1.02, -0.70, 0.70, 0.42, 0.48),
        box("flap_front", "trim", 0.62, 0.88, 0.70, 0.74, 0.08, 0.52),
        box("flap_rear", "trim", 0.62, 0.88, -1.90, -1.86, 0.08, 0.52),
        chamfer(box("mirror", "accent", 0.90, 1.06, 0.80, 0.94, 1.18, 1.32), 0.02),
    ]
    parts += side + [mirror_x(p) for p in side]
    return join(parts, "body")
