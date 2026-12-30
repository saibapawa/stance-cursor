"""Track Roadster: front-engine two-seater, long hood, cabin set back, black soft top that folds away.

Wheelbase 2.40 m (wheels at Y = +-1.20), wheel diameter 0.64 m, track 1.48 m. See Cars/track_roadster/car.json.

Soft top: a separate object named softtop whose origin is the hinge, just behind the seats on the rear
deck. The app folds it back about that hinge and squashes it into the deck; the roll hoops and the seats
stay in the body, so they show once the top is down.
"""
from mathutils import Vector

from carkit import arch_cutter, box, chamfer, cut, hull, join, mirror_x, popup, prism, reset_scene

WHEEL_Y = 1.20
WHEEL_Z = 0.32
HINGE = (0.0, -1.04, 0.80)


def rounded(sections, r):
    """Hull points for a body with rounded edges: sections are (y, z_bottom, z_top, half_width)."""
    points = []
    for y, zb, zt, w in sections:
        for s in (1, -1):
            points += [(s * w, y, zb + r), (s * (w - r), y, zb), (s * w, y, zt - r), (s * (w - r), y, zt)]
    return points


def hood_z(y):
    """Height of the top of the nose and hood at y, following the body sections below."""
    if y >= 1.95:
        return 0.62 - (y - 1.95) / 0.17 * 0.20
    return 0.75 - (y - 1.10) / 0.85 * 0.13


def lamp(name, role, corners):
    """A thin lens lying on the sloped nose; corners are (x, y) on the right side, in order.

    The lens is sampled on a grid so it bends over the crease in the nose instead of sinking into it.
    """
    (ax, ay), (bx, by), (cx, cy), (dx, dy) = corners
    points = []
    for i in range(4):
        u = i / 3
        for j in range(4):
            v = j / 3
            x = (1 - v) * ((1 - u) * ax + u * bx) + v * ((1 - u) * dx + u * cx)
            y = (1 - v) * ((1 - u) * ay + u * by) + v * ((1 - u) * dy + u * cy)
            z = hood_z(y)
            points += [(x, y, z + 0.03), (x, y, z - 0.03)]
    return hull(name, role, points)


def build():
    reset_scene()
    parts = []

    # Wedge body: low pointed nose, long flat hood, high flat rear deck.
    lower = hull("lower", "paint", rounded([
        (2.12, 0.14, 0.42, 0.66),
        (1.95, 0.07, 0.62, 0.82),
        (1.10, 0.07, 0.75, 0.87),
        (0.20, 0.07, 0.77, 0.87),
        (-1.30, 0.07, 0.80, 0.87),
        (-1.90, 0.09, 0.80, 0.84),
        (-2.04, 0.17, 0.74, 0.79),
    ], 0.08))
    for y in (WHEEL_Y, -WHEEL_Y):
        for x in (0.87, -0.87):
            cutter = arch_cutter(y, WHEEL_Z, 0.37, 0.40)
            cutter.location.x = x
            cut(lower, cutter)
    # The open cockpit: a tub cut out between the windshield and the deck.
    cut(lower, box("cockpit", "trim", -0.70, 0.70, -0.92, 0.10, 0.50, 1.20))
    parts.append(lower)

    # Inside the tub: floor, two bucket seats, and the roll hoops behind them.
    parts.append(box("tub", "trim", -0.70, 0.70, -0.92, 0.10, 0.48, 0.52))
    for x in (0.36, -0.36):
        parts.append(chamfer(box("seat", "trim", x - 0.22, x + 0.22, -0.70, -0.20, 0.52, 0.64), 0.03))
        parts.append(chamfer(prism("seat_back", "trim", (x - 0.22, x + 0.22, -0.86, -0.70, 0.60),
                                   (x - 0.20, x + 0.20, -0.92, -0.80, 0.94)), 0.03))
        parts.append(chamfer(box("hoop", "accent", x - 0.18, x + 0.18, -0.98, -0.92, 0.78, 0.94), 0.03))
    parts.append(box("dash", "trim", -0.70, 0.70, 0.02, 0.12, 0.62, 0.82))

    # Raked windshield in a painted frame.
    parts.append(prism("windshield", "glass", (-0.78, 0.78, 0.10, 0.20, 0.76), (-0.68, 0.68, -0.30, -0.22, 1.12)))
    parts.append(prism("header", "paint", (-0.69, 0.69, -0.32, -0.22, 1.10), (-0.68, 0.68, -0.31, -0.23, 1.15)))

    # A smooth hood; a nose intake and a small ducktail lip on the deck.
    parts.append(chamfer(box("intake", "trim", -0.46, 0.46, 2.04, 2.14, 0.14, 0.26), 0.02))
    parts.append(chamfer(box("lip", "accent", -0.76, 0.76, -2.02, -1.90, 0.78, 0.84), 0.02))
    parts.append(chamfer(box("bumper_rear", "trim", -0.80, 0.80, -2.08, -1.98, 0.07, 0.20), 0.02))

    # Lamps, signals, side vents and mirrors; one side then mirrored.
    side = [
        lamp("head", "light_head", [(0.34, 2.07), (0.60, 2.04), (0.70, 1.84), (0.46, 1.87)]),
        lamp("indicator_front", "light_amber", [(0.62, 1.86), (0.71, 1.83), (0.73, 1.76), (0.64, 1.79)]),
        box("tail", "light_tail", 0.30, 0.74, -2.06, -2.02, 0.60, 0.68),
        box("indicator_rear", "light_amber", 0.18, 0.30, -2.06, -2.02, 0.60, 0.68),
        box("vent", "trim", 0.865, 0.885, 0.40, 0.80, 0.40, 0.52),
        chamfer(box("mirror", "paint", 0.80, 0.94, 0.00, 0.12, 0.80, 0.88), 0.02),
    ]
    parts += side + [mirror_x(p) for p in side]
    body = join(parts, "body")

    # Soft top: fabric from the windshield header back to the deck, with a small glass rear window.
    fabric = hull("fabric", "accent", [
        (s * x, y, z) for s in (1, -1) for (x, y, z) in [
            (0.69, -0.24, 1.12), (0.70, -0.30, 1.16),
            (0.70, -0.80, 1.16), (0.72, -1.08, 0.80),
            (0.71, -0.30, 1.06), (0.71, -1.00, 0.80)]])
    window = prism("rear_window", "glass", (-0.40, 0.40, -1.05, -1.01, 0.86), (-0.36, 0.36, -0.87, -0.83, 1.10))
    popup("softtop", [fabric, window], HINGE)
    return body
