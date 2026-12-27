"""Shape helpers for building Stance Cursor car bodies in Blender.

Conventions (the app checks these when it loads a car):
- meters, front of the car toward +Y, ground at Z = 0, the middle of the wheelbase at Y = 0
- every face uses one of the role materials in ROLES
- pop-up lamps are separate objects named popup_L / popup_R with their origin on the hinge
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector

ROLES = ["paint", "accent", "glass", "trim", "light_head", "light_tail", "light_amber"]

# Colors are only for looking at the model in Blender; the app takes paint colors from car.json.
PREVIEW_COLORS = {
    "paint": (0.75, 0.08, 0.12),
    "accent": (0.05, 0.05, 0.05),
    "glass": (0.10, 0.16, 0.22),
    "trim": (0.03, 0.03, 0.03),
    "light_head": (1.0, 0.96, 0.85),
    "light_tail": (0.85, 0.02, 0.02),
    "light_amber": (1.0, 0.64, 0.10),
}


def reset_scene():
    """Remove every object and orphaned mesh, keep nothing but the role materials."""
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh)
    for role in ROLES:
        material(role)


def material(role):
    if role not in ROLES:
        raise ValueError(f"{role} is not a role material")
    mat = bpy.data.materials.get(role) or bpy.data.materials.new(role)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    color = (*PREVIEW_COLORS[role], 1.0)
    bsdf.inputs["Base Color"].default_value = color
    if role.startswith("light"):
        bsdf.inputs["Emission Color"].default_value = color
        bsdf.inputs["Emission Strength"].default_value = 2.0
    mat.diffuse_color = color
    return mat


def _object(name, role, bm):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material(role))
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def prism(name, role, bottom, top):
    """A six-sided block from two rectangles: (x0, x1, y0, y1, z) for the bottom and the top.

    Different bottom and top rectangles give wedges and tapered cabins.
    """
    bm = bmesh.new()
    bx0, bx1, by0, by1, bz = bottom
    tx0, tx1, ty0, ty1, tz = top
    v = [
        bm.verts.new((bx0, by0, bz)), bm.verts.new((bx1, by0, bz)),
        bm.verts.new((bx1, by1, bz)), bm.verts.new((bx0, by1, bz)),
        bm.verts.new((tx0, ty0, tz)), bm.verts.new((tx1, ty0, tz)),
        bm.verts.new((tx1, ty1, tz)), bm.verts.new((tx0, ty1, tz)),
    ]
    for face in [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]:
        bm.faces.new([v[i] for i in face])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _object(name, role, bm)


def box(name, role, x0, x1, y0, y1, z0, z1):
    return prism(name, role, (x0, x1, y0, y1, z0), (x0, x1, y0, y1, z1))


def hull(name, role, points):
    """The convex hull of a list of (x, y, z) points: for rounded, sculpted panels."""
    bm = bmesh.new()
    verts = [bm.verts.new(p) for p in points]
    result = bmesh.ops.convex_hull(bm, input=verts)
    loose = {v for v in result["geom_interior"] + result["geom_unused"] if isinstance(v, bmesh.types.BMVert)}
    if loose:
        bmesh.ops.delete(bm, geom=list(loose), context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _object(name, role, bm)


def disc(name, role, center, radius, depth, axis="Y", segments=8):
    """A short cylinder, e.g. a round lamp. axis is the direction it faces."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius, depth=depth)
    turn = {"X": Matrix.Rotation(math.pi / 2, 4, "Y"), "Y": Matrix.Rotation(math.pi / 2, 4, "X"), "Z": Matrix.Identity(4)}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ turn, verts=bm.verts)
    return _object(name, role, bm)


def chamfer(obj, width, segments=1):
    """Bevel every edge a little so a block reads as a toy, not a crate."""
    mod = obj.modifiers.new("chamfer", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    _apply(obj, mod)
    return obj


def cut(obj, cutter):
    """Subtract cutter from obj (wheel arches), then delete the cutter."""
    mod = obj.modifiers.new("cut", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = cutter
    mod.solver = "EXACT"
    _apply(obj, mod)
    bpy.data.objects.remove(cutter, do_unlink=True)
    return obj


def arch_cutter(y, z, radius, width):
    """A cylinder across the car (along X) for cutting a wheel arch."""
    return disc("arch_cutter", "trim", Vector((0, y, z)), radius, width, axis="X", segments=12)


def _apply(obj, mod):
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def mirror_x(obj):
    """A copy of obj mirrored left to right (for side parts)."""
    copy = obj.copy()
    copy.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(copy)
    copy.data.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
    copy.data.flip_normals()
    copy.name = obj.name + "_mirror"
    return copy


def join(objs, name):
    """Join objects into one mesh, keeping each part's material."""
    target = objs[0]
    with bpy.context.temp_override(active_object=target, selected_editable_objects=objs):
        bpy.ops.object.join()
    target.name = name
    target.data.name = name
    for poly in target.data.polygons:
        poly.use_smooth = False
    return target


def popup(name, parts, hinge):
    """Join pop-up lamp parts into one object whose origin is the hinge point."""
    obj = join(parts, name)
    hinge = Vector(hinge)
    obj.data.transform(Matrix.Translation(-hinge))
    obj.location = hinge
    return obj
