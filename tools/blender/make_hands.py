"""Cuts the arms (shoulder to fingertips) out of the gorilla (blender/gorilla.blend), makes them
longer and slimmer, and exports them with their bones as models/arm_L.glb and arm_R.glb for VR.
The origin of each model is the palm, where the controller grip is."""
import bpy, bmesh, math, os
from mathutils import Vector as V, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "..", "blender", "gorilla.blend")
SCALE = 0.46
STRETCH = 1.8          # the arms are longer than the gorilla's, so that they reach as far as a hand may go
SLIM_UPPER, SLIM_FORE = 0.86, 0.8
DOME = 0.2              # how much of the upper arm is rounded off at the shoulder
CUT = 0.55              # where the arm is cut off, as a fraction of the upper arm from the joint (the armpit is ragged)
FINGERS = ("index", "middle", "thumb")

for side, sx in (("L", 1), ("R", -1)):
    bpy.ops.wm.open_mainfile(filepath=SRC)
    gor, rig = bpy.data.objects["Gorilla"], bpy.data.objects["GorillaRig"]
    for o in list(bpy.data.objects):
        if o not in (gor, rig):
            bpy.data.objects.remove(o)
    fingers = [b.name for b in rig.data.bones if b.name.split("_")[0] in FINGERS and b.name.endswith("." + side)]
    keep = ["upper_arm." + side, "forearm." + side, "hand." + side] + fingers
    groups = {g.index: g.name for g in gor.vertex_groups}
    arm_ids = {n: g.index for g in gor.vertex_groups for n in (g.name,) if n in keep}

    bm = bmesh.new()
    bm.from_mesh(gor.data)
    deform = bm.verts.layers.deform.active
    drop = [v for v in bm.verts if sum(w for i, w in v[deform].items() if groups[i] in keep) < 0.5]
    bmesh.ops.delete(bm, geom=drop, context="VERTS")

    up_bone, fo_bone, ha_bone = (rig.data.bones[n + "." + side] for n in ("upper_arm", "forearm", "hand"))
    S, E, W = up_bone.head_local.copy(), fo_bone.head_local.copy(), ha_bone.head_local.copy()
    u_u, u_f = (E - S).normalized(), (W - E).normalized()
    len_u, len_f = (E - S).length, (W - E).length
    # the armpit of the gorilla is a ragged opening: cut the arm where it is a clean tube and grow
    # a new upper end from that ring, running up to the shoulder joint and closing in a dome
    cut = S + u_u * len_u * CUT
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=cut, plane_no=u_u, clear_inner=True)
    ring = [e for e in bm.edges if e.is_boundary]
    centre = sum((v.co for e in ring for v in e.verts), V()) / (2 * len(ring))
    steps = 8
    dome_from = 4
    prev_f = 1.0
    centre_now = centre.copy()
    for i in range(1, steps + 1):
        ext = bmesh.ops.extrude_edge_only(bm, edges=ring)
        new_verts = [g for g in ext["geom"] if isinstance(g, bmesh.types.BMVert)]
        ring = [g for g in ext["geom"] if isinstance(g, bmesh.types.BMEdge) and g.is_boundary]
        f = 1.0 if i <= dome_from else math.sqrt(max(0.0, 1.0 - ((i - dome_from) / (steps - dome_from)) ** 2))
        step_len = (centre - S).dot(u_u) / steps
        for v in new_verts:
            v.co = centre_now - u_u * step_len + (v.co - centre_now) * (f / prev_f if prev_f > 1e-6 else 0.0)
        centre_now = centre_now - u_u * step_len
        prev_f = f

    def about_axis(p, origin, axis, k):
        along = (p - origin).dot(axis)
        on = origin + axis * along
        return on + (p - on) * k

    id_u, id_f = arm_ids["upper_arm." + side], arm_ids["forearm." + side]
    shift = None
    for v in bm.verts:
        w = v[deform]
        wu, wf = w.get(id_u, 0.0), w.get(id_f, 0.0)
        wh = max(0.0, 1.0 - wu - wf)
        p = v.co.copy()
        # slimmer than a real gorilla arm (it is right in front of your eyes), tapering to the wrist
        t_f = max(0.0, min(1.0, (p - E).dot(u_f) / len_f))
        pu = about_axis(p, S, u_u, SLIM_UPPER)
        pf = about_axis(p, E, u_f, SLIM_FORE * (1.0 - 0.18 * t_f))
        p = p + (pu - p) * wu + (pf - p) * wf
        # longer arms: stretch along the bones, the hand just moves along
        E2 = S + (E - S) * STRETCH
        W2 = E2 + (W - E) * STRETCH
        tu = S + (p - S) + u_u * ((p - S).dot(u_u) * (STRETCH - 1.0))
        tf = E2 + (p - E) + u_f * ((p - E).dot(u_f) * (STRETCH - 1.0))
        th = p + (W2 - W)
        total = wu + wf + wh
        v.co = (tu * wu + tf * wf + th * wh) / total
    E2 = S + (E - S) * STRETCH
    W2 = E2 + (W - E) * STRETCH
    # the open ring at the shoulder has shrunk to a point: weld it shut
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-6, edges=bm.edges[:])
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
    # the bones follow the longer arm
    delta = W2 - W
    moved = [bones["hand." + side]] + [bones[n] for n in fingers] + [bones[n] for n in keep if n.endswith("_tip." + side)]
    for b in moved:
        b.head += delta
        b.tail += delta
    bones["upper_arm." + side].tail = E2
    bones["forearm." + side].head = E2
    bones["forearm." + side].tail = W2
    bones["upper_arm." + side].parent = None
    for b in list(bones):
        if b.name not in keep:
            bones.remove(b)
    bpy.ops.object.mode_set(mode="OBJECT")

    # palm centre becomes the origin (that is where the controller grip is)
    palm = V((sx * 0.87, -0.2, 0.248)) + delta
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
    gor.name, rig.name = "arm_" + side, "rig_" + side
    bpy.ops.object.select_all(action="DESELECT")
    gor.select_set(True)
    rig.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "..", "models", "arm_%s.glb" % side),
                              export_format="GLB", use_selection=True, export_yup=True, export_materials="NONE",
                              export_vertex_color="ACTIVE", export_animations=False, export_skins=True, export_texcoords=True)
    gor.data.calc_loop_triangles()
    print("HAND", side, "tris", len(gor.data.loop_triangles), "bones", len(rig.data.bones))
