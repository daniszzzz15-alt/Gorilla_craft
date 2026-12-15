"""Cuts the forearms and three-fingered hands out of the gorilla (blender/gorilla.blend)
and exports them, with their bones, as models/hand_L.glb and hand_R.glb for VR."""
import bpy, bmesh, os
from mathutils import Vector as V, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "..", "blender", "gorilla.blend")
SCALE = 0.46
FINGERS = ("index", "middle", "thumb")

for side, sx in (("L", 1), ("R", -1)):
    bpy.ops.wm.open_mainfile(filepath=SRC)
    gor, rig = bpy.data.objects["Gorilla"], bpy.data.objects["GorillaRig"]
    for o in list(bpy.data.objects):
        if o not in (gor, rig):
            bpy.data.objects.remove(o)
    fingers = [b.name for b in rig.data.bones if b.name.split("_")[0] in FINGERS and b.name.endswith("." + side)]
    keep = ["forearm." + side, "hand." + side] + fingers
    groups = {g.index: g.name for g in gor.vertex_groups}

    bm = bmesh.new()
    bm.from_mesh(gor.data)
    deform = bm.verts.layers.deform.active
    drop = [v for v in bm.verts if sum(w for i, w in v[deform].items() if groups[i] in keep) < 0.5]
    bmesh.ops.delete(bm, geom=drop, context="VERTS")
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    # a full gorilla forearm would fill the view in VR: make it shorter and slimmer towards the elbow
    fore = [g.index for g in gor.vertex_groups if g.name == "forearm." + side][0]
    bone = rig.data.bones["forearm." + side]
    wrist, elbow = bone.tail_local.copy(), bone.head_local.copy()
    axis = elbow - wrist
    for v in bm.verts:
        w = v[deform].get(fore, 0.0)
        if w <= 0.0:
            continue
        t = (v.co - wrist).dot(axis) / axis.length_squared
        if t <= 0.0:
            continue
        on = wrist + axis * t
        u = min(t, 0.7)                              # clamping gives the stump a clean flat end
        slim = wrist + axis * (u * 0.66) + (v.co - on) * (0.9 - 0.34 * u)
        v.co = v.co.lerp(slim, w)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=wrist + axis * 0.4,
                           plane_no=axis.normalized(), clear_outer=True)
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    bm.to_mesh(gor.data)
    bm.free()
    for g in list(gor.vertex_groups):
        if g.name not in keep:
            gor.vertex_groups.remove(g)
    for v in gor.data.vertices:                      # renormalise what is left
        total = sum(g.weight for g in v.groups)
        for g in v.groups:
            g.weight /= total

    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    bones = rig.data.edit_bones
    for name in FINGERS:                             # tip bones tell the game where the last joint points
        last = bones["%s_%d.%s" % (name, 2 if name == "thumb" else 3, side)]
        tip = bones.new("%s_tip.%s" % (name, side))
        tip.head, tip.tail, tip.parent = last.tail, last.tail + (last.tail - last.head) * 0.5, last
        keep.append(tip.name)
    bones["forearm." + side].parent = None
    for b in list(bones):
        if b.name not in keep:
            bones.remove(b)
    bpy.ops.object.mode_set(mode="OBJECT")

    # palm centre becomes the origin (that is where the controller grip is)
    palm = V((sx * 0.87, -0.2, 0.248))
    m = Matrix.Scale(SCALE, 4) @ Matrix.Translation(-palm)
    gor.data.transform(m)
    rig.data.transform(m)
    # the rest pose goes into the UVs (x, y of Godot's axes in UV, z in UV2): the skin shader needs it,
    # because by the time it runs the vertices have already been moved by the bones
    me = gor.data
    for layer in list(me.uv_layers):
        me.uv_layers.remove(layer)
    a, b = me.uv_layers.new(name="UVMap"), me.uv_layers.new(name="UV2")
    for loop in me.loops:
        co = me.vertices[loop.vertex_index].co
        a.data[loop.index].uv = (co.x, 1.0 - co.z)      # exported v = 1 - v
        b.data[loop.index].uv = (-co.y, 0.0)
    gor.name, rig.name = "hand_" + side, "rig_" + side
    bpy.ops.object.select_all(action="DESELECT")
    gor.select_set(True)
    rig.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "..", "models", "hand_%s.glb" % side),
                              export_format="GLB", use_selection=True, export_yup=True, export_materials="NONE",
                              export_vertex_color="ACTIVE", export_animations=False, export_skins=True, export_texcoords=True)
    gor.data.calc_loop_triangles()
    print("HAND", side, "tris", len(gor.data.loop_triangles), "bones", len(rig.data.bones))
