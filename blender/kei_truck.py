"""Kei Truck: tiny cab-over box with a flat bed, tall skinny tires, single round lamps.

Wheelbase 1.90 m (wheels at Y = +-0.95), wheel diameter 0.55 m, track 1.30 m. See Cars/kei_truck/car.json.
The front wheels sit under the cab.
"""
from mathutils import Vector

from carkit import arch_cutter, box, chamfer, cut, disc, join, mirror_x, prism, reset_scene

WHEEL_Y = 0.95
WHEEL_Z = 0.275


def arches(obj, ys, radius=0.33):
    for y in ys:
        for x in (0.76, -0.76):
            cutter = arch_cutter(y, WHEEL_Z, radius, 0.40)
            cutter.location.x = x
            cut(obj, cutter)
    return obj


def build():
    reset_scene()
    parts = []

    # Cab: a tall box with an almost upright windshield.
    cab = chamfer(prism("cab", "paint", (-0.74, 0.74, 0.46, 1.70, 0.22), (-0.74, 0.74, 0.46, 1.66, 0.92)), 0.05)
    parts.append(arches(cab, [WHEEL_Y]))
    parts.append(prism("glass", "glass", (-0.72, 0.72, 0.50, 1.64, 0.92), (-0.68, 0.68, 0.52, 1.48, 1.38)))
    parts.append(chamfer(prism("roof", "paint", (-0.71, 0.71, 0.48, 1.52, 1.36), (-0.69, 0.69, 0.50, 1.48, 1.45)), 0.02))
    parts.append(box("pillar", "paint", -0.73, 0.73, 0.50, 0.62, 0.92, 1.37))

    # Flat bed: floor, low drop sides, tailgate and a cab guard.
    floor = chamfer(box("bed_floor", "paint", -0.74, 0.74, -1.70, 0.46, 0.40, 0.52), 0.02)
    parts.append(arches(floor, [-WHEEL_Y]))
    parts.append(box("tailgate", "paint", -0.74, 0.74, -1.70, -1.64, 0.52, 0.80))
    parts.append(box("guard", "trim", -0.70, 0.70, 0.40, 0.46, 0.52, 1.12))
    frame = box("frame", "trim", -0.50, 0.50, -1.50, 0.40, 0.20, 0.40)
    parts.append(arches(frame, [-WHEEL_Y], radius=0.31))
    parts.append(chamfer(box("bumper_front", "trim", -0.76, 0.76, 1.64, 1.80, 0.08, 0.30), 0.03))
    parts.append(chamfer(box("bumper_rear", "trim", -0.74, 0.74, -1.78, -1.64, 0.08, 0.26), 0.02))
    parts.append(box("grille", "trim", -0.36, 0.36, 1.68, 1.72, 0.42, 0.62))

    side = [
        box("bed_side", "paint", 0.68, 0.74, -1.64, 0.40, 0.52, 0.80),
        disc("lamp", "light_head", Vector((0.55, 1.715, 0.53)), 0.11, 0.05, axis="Y", segments=10),
        box("indicator_front", "light_amber", 0.48, 0.66, 1.68, 1.73, 0.32, 0.39),
        box("tail", "light_tail", 0.52, 0.70, -1.75, -1.70, 0.44, 0.56),
        box("indicator_rear", "light_amber", 0.52, 0.70, -1.75, -1.70, 0.36, 0.44),
        chamfer(box("mirror", "accent", 0.74, 0.88, 1.48, 1.58, 1.00, 1.12), 0.02),
    ]
    parts += side + [mirror_x(p) for p in side]
    return join(parts, "body")
