"""Rotary Coupe: long low nose, short tail, smooth curves, pop-up headlights.

Wheelbase 2.43 m (wheels at Y = +-1.215), wheel diameter 0.62 m. See Cars/rotary_coupe/car.json.

Pop-ups: the app swings each popup_L / popup_R object up by 0.9 rad about its origin (the hinge at the
rear top edge), lifting the front edge. The lamp sits on the pod's front face, tilted 0.9 rad down and
forward, so it is hidden under the hood when shut and faces straight ahead when open.
"""
import math

from mathutils import Matrix, Vector

from carkit import arch_cutter, box, chamfer, cut, disc, hull, join, mirror_x, popup, prism, reset_scene

WHEEL_Y = 1.215
WHEEL_Z = 0.31
POPUP_ANGLE = 0.9


def rounded(sections, r):
    """Hull points for a body with rounded edges: sections are (y, z_bottom, z_top, half_width)."""
    points = []
    for y, zb, zt, w in sections:
        for s in (1, -1):
            points += [(s * w, y, zb + r), (s * (w - r), y, zb), (s * w, y, zt - r), (s * (w - r), y, zt)]
    return points


def pod(x0, x1, hinge_y, hinge_z, length=0.30, depth=0.12):
    """One pop-up pod in world space; returns its parts and the hinge point."""
    back = depth * math.tan(POPUP_ANGLE)
    lid = prism("pod", "paint", (x0, x1, hinge_y, hinge_y + length - back, hinge_z - depth),
                (x0, x1, hinge_y, hinge_y + length, hinge_z))
    # The lamp faces forward-down at rest: built facing +Y, tipped down by the pop-up angle.
    face_mid = Vector(((x0 + x1) / 2, hinge_y + length - back / 2, hinge_z - depth / 2))
    normal = Matrix.Rotation(-POPUP_ANGLE, 3, "X") @ Vector((0, 1, 0))
    lamp = disc("pod_lamp", "light_head", Vector((0, 0, 0)), min(depth / math.cos(POPUP_ANGLE), x1 - x0) * 0.36, 0.02, axis="Y", segments=8)
    lamp.data.transform(Matrix.Translation(face_mid + normal * 0.01) @ Matrix.Rotation(-POPUP_ANGLE, 4, "X"))
    return [lid, lamp], (0.0, hinge_y, hinge_z)


def build():
    reset_scene()
    parts = []

    lower = hull("lower", "paint", rounded([
        (2.25, 0.12, 0.36, 0.74),
        (2.05, 0.06, 0.48, 0.84),
        (1.20, 0.06, 0.60, 0.86),
        (0.50, 0.06, 0.68, 0.86),
        (-1.40, 0.06, 0.76, 0.86),
        (-1.95, 0.08, 0.76, 0.82),
        (-2.05, 0.16, 0.70, 0.78),
    ], 0.08))
    for y in (WHEEL_Y, -WHEEL_Y):
        for x in (0.86, -0.86):
            cutter = arch_cutter(y, WHEEL_Z, 0.39, 0.40)
            cutter.location.x = x
            cut(lower, cutter)
    parts.append(lower)

    # A low bubble canopy set well back, then a thin roof skin.
    parts.append(hull("cabin", "glass", [
        (s * x, y, z) for s in (1, -1) for (x, y, z) in [
            (0.78, 0.62, 0.66), (0.78, -1.40, 0.72), (0.70, 0.25, 0.98), (0.70, -1.22, 1.00),
            (0.58, -0.05, 1.14), (0.58, -0.95, 1.14)]]))
    parts.append(hull("roof", "paint", [
        (s * x, y, z) for s in (1, -1) for (x, y, z) in [
            (0.60, 0.02, 1.10), (0.60, -1.00, 1.10), (0.55, -0.05, 1.18), (0.55, -0.94, 1.18)]]))
    parts.append(chamfer(box("ducktail", "accent", -0.74, 0.74, -2.08, -1.88, 0.74, 0.82), 0.02))

    # Nose intake, rear lamps, signals and mirrors; one side then mirrored.
    parts.append(chamfer(box("intake", "trim", -0.50, 0.50, 2.16, 2.27, 0.13, 0.27), 0.02))
    parts.append(chamfer(box("bumper_rear", "trim", -0.80, 0.80, -2.10, -1.96, 0.06, 0.20), 0.02))
    side = [
        box("tail", "light_tail", 0.32, 0.76, -2.10, -2.03, 0.50, 0.62),
        box("indicator_rear", "light_amber", 0.20, 0.32, -2.10, -2.03, 0.50, 0.62),
        box("indicator_front", "light_amber", 0.54, 0.72, 2.16, 2.25, 0.26, 0.33),
        chamfer(box("mirror", "accent", 0.78, 0.92, 0.36, 0.48, 0.70, 0.79), 0.02),
    ]
    parts += side + [mirror_x(p) for p in side]
    body = join(parts, "body")

    for name, (x0, x1) in (("popup_L", (-0.78, -0.42)), ("popup_R", (0.42, 0.78))):
        pod_parts, hinge = pod(x0, x1, 1.52, 0.58)
        popup(name, pod_parts, ((x0 + x1) / 2, hinge[1], hinge[2]))
    return body
