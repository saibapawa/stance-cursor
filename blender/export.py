"""Check a car model against the Stance Cursor conventions, then export body.usdz.

Run inside Blender after building a car:
    import export; export.export_car("hot_hatch")
It refuses to export (and says why in plain words) when:
- a face uses a material that is not one of the role names
- the triangle count is outside 300-1500
- anything sits below the ground (Z < 0), or the lowest point is more than 0.1 m up
- the headlights are not at the front (+Y)
- a pop-up object is not named popup_L / popup_R, or a soft top is not named softtop
"""
import os

import bpy

from carkit import ROLES

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
MIN_TRIANGLES, MAX_TRIANGLES = 300, 1500


def car_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH" and not o.hide_get()]


def problems():
    bpy.context.view_layer.update()  # objects moved by a script keep stale world matrices until this
    found = []
    objs = car_objects()
    names = {o.name for o in objs}
    if "body" not in names:
        found.append("There is no object named body.")
    for o in objs:
        if o.name not in ("body", "popup_L", "popup_R", "softtop"):
            found.append(f"The object {o.name} should be named body, popup_L, popup_R or softtop.")
    triangles = 0
    head_y = []
    lowest = None
    for o in objs:
        world = o.matrix_world
        mesh = o.data
        for poly in mesh.polygons:
            triangles += len(poly.vertices) - 2
            mat = o.material_slots[poly.material_index].material if o.material_slots else None
            role = mat.name if mat else None
            if role not in ROLES:
                found.append(f"{o.name} has a face with the material {role!r}; use one of {', '.join(ROLES)}.")
                break
            if role == "light_head":
                head_y.append((world @ poly.center).y)
        for v in mesh.vertices:
            z = (world @ v.co).z
            lowest = z if lowest is None else min(lowest, z)
    if not MIN_TRIANGLES <= triangles <= MAX_TRIANGLES:
        found.append(f"The car has {triangles} triangles; keep it between {MIN_TRIANGLES} and {MAX_TRIANGLES}.")
    if lowest is not None and lowest < -0.001:
        found.append(f"Part of the car is {-lowest:.3f} m below the ground; nothing may go under Z = 0.")
    elif lowest is not None and lowest > 0.1001:
        found.append(f"The lowest point is {lowest:.3f} m up; the app needs it at most 0.1 m above the ground "
                     "(a bumper, skirt or mud flap reaching down is enough).")
    if not head_y:
        found.append("There are no light_head faces, so the headlights can't flash.")
    elif sum(head_y) / len(head_y) <= 0:
        found.append("The headlights are at the back; the front of the car must face +Y.")
    return found, triangles


def _forget_folders():
    """Clears the folder each file browser last showed, so a saved file carries no home folder path.

    The path sits in a fixed-size buffer, so it is written over before being emptied.
    """
    for screen in bpy.data.screens:
        for area in screen.areas:
            for space in area.spaces:
                if space.type == "FILE_BROWSER" and space.params:
                    space.params.directory = b"/" + b"_" * 60
                    space.params.directory = b""


def export_car(car_id):
    found, triangles = problems()
    if found:
        raise RuntimeError("Not exported:\n- " + "\n- ".join(found))
    folder = os.path.join(ROOT, "Cars", car_id)
    os.makedirs(folder, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in car_objects():
        o.select_set(True)
    bpy.ops.wm.usd_export(
        filepath=os.path.join(folder, "body.usdz"),
        selected_objects_only=True,
        export_materials=True,
        export_uvmaps=False,
        export_animation=False,
        export_lights=False,
        export_cameras=False,
        convert_orientation=False,
        triangulate_meshes=True,
        convert_world_material=False,
    )
    os.makedirs(HERE, exist_ok=True)
    _forget_folders()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, f"{car_id}.blend"), copy=True)
    return f"Exported {car_id}: {triangles} triangles."
