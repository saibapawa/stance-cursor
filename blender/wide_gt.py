"""Wide GT: wide-body coupe, big fender flares, slammed, lots of camber, thin full-width light bar.

Wheelbase 2.65 m (wheels at Y = +-1.325), wheel diameter 0.66 m, track 1.62 m plus 0.06 m poke.
See Cars/wide_gt/car.json.
"""
from carkit import arch_cutter, box, chamfer, cut, hull, join, mirror_x, reset_scene

WHEEL_Y = 1.325
WHEEL_Z = 0.33


def rounded(sections, r):
    points = []
    for y, zb, zt, w in sections:
        for s in (1, -1):
            points += [(s * w, y, zb + r), (s * (w - r), y, zb), (s * w, y, zt - r), (s * (w - r), y, zt)]
    return points


def flare(y):
    """A bolted-on fender flare on the right side, with its arch cut out."""
    f = chamfer(box("flare", "paint", 0.84, 1.03, y - 0.46, y + 0.46, 0.10, 0.62), 0.05)
    cutter = arch_cutter(y, WHEEL_Z, 0.39, 0.50)
    cutter.location.x = 0.98
    return cut(f, cutter)


def build():
    reset_scene()
    parts = []

    lower = hull("lower", "paint", rounded([
        (2.30, 0.06, 0.32, 0.80),
        (2.10, 0.04, 0.48, 0.90),
        (1.00, 0.04, 0.56, 0.90),
        (-1.60, 0.04, 0.68, 0.90),
        (-2.10, 0.06, 0.68, 0.88),
        (-2.20, 0.10, 0.64, 0.84),
    ], 0.07))
    for y in (WHEEL_Y, -WHEEL_Y):
        for x in (0.90, -0.90):
            cutter = arch_cutter(y, WHEEL_Z, 0.39, 0.30)
            cutter.location.x = x
            cut(lower, cutter)
    parts.append(lower)

    # Low fastback canopy and roof skin.
    parts.append(hull("cabin", "glass", [
        (s * x, y, z) for s in (1, -1) for (x, y, z) in [
            (0.84, 0.70, 0.56), (0.84, -1.70, 0.66), (0.72, 0.25, 0.92), (0.62, -0.10, 1.06),
            (0.62, -0.85, 1.06), (0.74, -1.62, 0.76)]]))
    parts.append(hull("roof", "paint", [
        (s * x, y, z) for s in (1, -1) for (x, y, z) in [
            (0.64, -0.05, 1.03), (0.64, -0.92, 1.03), (0.60, -0.10, 1.10), (0.60, -0.86, 1.10)]]))

    # GT wing on two uprights, splitter and diffuser.
    parts.append(chamfer(box("wing", "accent", -0.92, 0.92, -2.00, -1.68, 0.98, 1.04), 0.015))
    parts.append(chamfer(box("splitter", "trim", -0.98, 0.98, 2.04, 2.38, 0.04, 0.10), 0.015))
    parts.append(chamfer(box("diffuser", "trim", -0.84, 0.84, -2.28, -2.06, 0.06, 0.22), 0.015))

    # The signature: thin full-width light bars front and back.
    parts.append(box("light_bar", "light_head", -0.80, 0.80, 2.15, 2.25, 0.38, 0.43))
    parts.append(box("tail_bar", "light_tail", -0.80, 0.80, -2.25, -2.17, 0.54, 0.59))

    side = [
        flare(WHEEL_Y),
        flare(-WHEEL_Y),
        box("upright", "accent", 0.52, 0.56, -1.90, -1.76, 0.66, 0.99),
        box("indicator_front", "light_amber", 0.80, 0.90, 2.04, 2.14, 0.36, 0.42),
        box("indicator_rear", "light_amber", 0.80, 0.88, -2.20, -2.12, 0.50, 0.56),
        chamfer(box("mirror", "accent", 0.84, 0.98, 0.44, 0.56, 0.62, 0.71), 0.02),
    ]
    parts += side + [mirror_x(p) for p in side]
    return join(parts, "body")
