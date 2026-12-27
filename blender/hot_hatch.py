"""Hot Hatch: short, boxy, tall glasshouse, stubby wing, twin small round lamps per side.

Wheelbase 2.40 m (wheels at Y = +-1.20), wheel diameter 0.64 m, track 1.48 m. See Cars/hot_hatch/car.json.
"""
from mathutils import Vector

from carkit import arch_cutter, box, chamfer, cut, disc, join, mirror_x, prism, reset_scene

WHEEL_Y = 1.20
WHEEL_Z = 0.32


def build():
    reset_scene()
    parts = []

    # Lower body: a near-vertical nose and tail, the hood barely sloping.
    lower = prism("lower", "paint", (-0.86, 0.86, -1.70, 1.80, 0.08), (-0.84, 0.84, -1.70, 1.72, 0.82))
    chamfer(lower, 0.06)
    for y in (WHEEL_Y, -WHEEL_Y):
        for x in (0.86, -0.86):
            cutter = arch_cutter(y, WHEEL_Z, 0.41, 0.40)
            cutter.location.x = x
            cut(lower, cutter)
    parts.append(lower)

    # Tall glasshouse, tapering in toward a flat roof; the hatch is almost upright.
    parts.append(prism("cabin", "glass", (-0.80, 0.80, -1.60, 0.92, 0.82), (-0.68, 0.68, -1.50, 0.22, 1.40)))
    parts.append(prism("b_pillar", "paint", (-0.815, 0.815, -0.40, -0.26, 0.82), (-0.695, 0.695, -0.44, -0.30, 1.40)))
    parts.append(chamfer(prism("roof", "paint", (-0.70, 0.70, -1.54, 0.28, 1.38), (-0.66, 0.66, -1.52, 0.18, 1.47)), 0.03))

    # Stubby wing over the hatch.
    parts.append(chamfer(box("wing", "accent", -0.62, 0.62, -1.66, -1.44, 1.47, 1.53), 0.02))

    # Bumpers and grille.
    parts.append(chamfer(box("bumper_front", "trim", -0.87, 0.87, 1.68, 1.86, 0.08, 0.34), 0.03))
    parts.append(chamfer(box("bumper_rear", "trim", -0.87, 0.87, -1.86, -1.66, 0.08, 0.34), 0.03))
    parts.append(box("grille", "trim", -0.30, 0.30, 1.78, 1.82, 0.46, 0.66))

    # One side's lamps and mirror, then mirrored to the other side.
    side = []
    for x in (0.64, 0.44):
        side.append(disc("lamp", "light_head", Vector((x, 1.805, 0.64)), 0.075, 0.06, axis="Y", segments=8))
    side.append(box("indicator_front", "light_amber", 0.72, 0.84, 1.78, 1.82, 0.44, 0.52))
    side.append(box("tail", "light_tail", 0.60, 0.84, -1.74, -1.69, 0.60, 0.78))
    side.append(box("indicator_rear", "light_amber", 0.68, 0.84, -1.74, -1.69, 0.50, 0.58))
    side.append(chamfer(box("mirror", "accent", 0.80, 0.96, 0.70, 0.84, 0.86, 0.97), 0.02))
    parts += side + [mirror_x(p) for p in side]

    return join(parts, "body")
