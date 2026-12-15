"""Builds every animal of Gorilla Planet in Blender.

    python3 make_models.py [name ...]     (needs the `bpy` module, or run inside Blender)

Trees, plants and rocks are built by make_nature.py.
Bodies are sculpted from overlapping volumes, fused with a voxel remesh, smoothed and then
painted per vertex; thin parts (wings, fins, ears, legs of small creatures) are modelled directly.
Writes <name>.glb and, for the bigger ones, <name>_far.glb into ../../models, plus a browsable
../../blender/models.blend. Animals face +Y in Blender (that is -Z, "forward", in Godot).

What each vertex carries (read by shaders/animal.gdshader):
    COLOR   colour, display space
    UV      how it moves: U = 0 still, U = 1..2 leg ((U-1) = step phase, V = hip height),
            U = 2 wing (V = hinge distance from the middle)
    UV2     x = surface: 0 fur, 1 scales, 2 leathery skin, 3 glossy, 4 feathers
"""
import bpy, bmesh, math, os, random, sys
from mathutils import Vector as V, Matrix, noise

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.join(HERE, "..", "..", "models")
BLEND = os.path.join(HERE, "..", "..", "blender", "models.blend")

FUR, SCALES, LEATHER, GLOSS, FEATHER = 0.0, 1.0, 2.0, 3.0, 4.0
UP = V((0, 0, 1))


def rgb(r, g, b):
    return (r / 255.0, g / 255.0, b / 255.0)


def lerp(a, b, k):
    k = max(0.0, min(1.0, k))
    return tuple(a[i] + (b[i] - a[i]) * k for i in range(3))


def smooth01(lo, hi, x):
    t = max(0.0, min(1.0, (x - lo) / (hi - lo)))
    return t * t * (3 - 2 * t)


def mul(c, k):
    return (c[0] * k, c[1] * k, c[2] * k)


def mottle(c, co, amount=0.12, freq=14.0):
    j = 1.0 + amount * noise.noise(co * freq) + amount * 0.7 * noise.noise(co * freq * 3.3)
    return mul(c, j)


def countershade(back, belly, co, n, edge=-0.25, soft=0.3, freq=7.0):
    return lerp(belly, back, smooth01(edge - soft, edge + soft, n.z + 0.3 * noise.noise(co * freq)))


def spline(pts, radii, sub):
    """Catmull-Rom through the points, `sub` steps per segment; radii follow."""
    pts = [V(p) for p in pts]
    radii = [r if isinstance(r, (tuple, list)) else (r, r) for r in radii]
    if sub <= 1 or len(pts) < 3:
        return pts, radii
    out_p, out_r = [], []
    n = len(pts)
    for i in range(n - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, n - 1)]
        for k in range(sub):
            t = k / sub
            out_p.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                                + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
            out_r.append(tuple(radii[i][j] + (radii[i + 1][j] - radii[i][j]) * t for j in range(2)))
    out_p.append(pts[-1])
    out_r.append(radii[-1])
    return out_p, out_r


STILL = (0.0, 0.0)
def leg(phase, hip): return (1.0 + phase * 0.99, hip)
def wing(hinge=0.0): return (2.0, hinge)


EYE, BLACK, WHITE = rgb(24, 17, 12), rgb(28, 26, 27), rgb(236, 234, 228)


class Critter:
    def __init__(self, lod=0):
        self.lod = lod
        self.sculpt = bmesh.new()      # volumes to be fused
        self.segments = []             # (a, b, ra, rb, anim, part) to know what a fused vertex belongs to
        self.co, self.col, self.anim, self.surf, self.faces = [], [], [], [], []

    # ------------------------------------------------------------ volumes that get fused

    def ball(self, c, r, anim=STILL, part="body", rot=None):
        c = V(c)
        r = (r, r, r) if isinstance(r, (int, float)) else r
        m = Matrix.Translation(c)
        if rot:
            m = m @ Matrix.Rotation(math.radians(rot[1]), 4, rot[0])
        bmesh.ops.create_icosphere(self.sculpt, subdivisions=3, radius=1.0, matrix=m @ Matrix.Diagonal((*r, 1.0)))
        mean = (r[0] * r[1] * r[2]) ** (1.0 / 3.0)
        self.segments.append((c, c, mean, mean, anim, part))

    def limb(self, pts, radii, anim=STILL, part="body", seg=14):
        pts = [V(p) for p in pts]
        rings = []
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            side = d.cross(UP)
            if side.length < 0.25:
                side = d.cross(V((0, 1, 0)))
            side.normalize()
            up = side.cross(d).normalized()
            rx, rz = radii[i] if isinstance(radii[i], (tuple, list)) else (radii[i], radii[i])
            rings.append([self.sculpt.verts.new(p + side * math.cos(a) * rx + up * math.sin(a) * rz)
                          for a in (2 * math.pi * k / seg for k in range(seg))])
        for a, b in zip(rings, rings[1:]):
            for k in range(seg):
                self.sculpt.faces.new((a[k], a[(k + 1) % seg], b[(k + 1) % seg], b[k]))
        mean = lambda r: (r[0] + r[1]) * 0.5 if isinstance(r, (tuple, list)) else r
        for ring, p, q, r in ((rings[0], pts[0], pts[1], radii[0]), (rings[-1], pts[-1], pts[-2], radii[-1])):
            # rounded cap
            tip = self.sculpt.verts.new(p + (p - q).normalized() * mean(r) * 0.85)
            for k in range(seg):
                self.sculpt.faces.new((ring[k], ring[(k + 1) % seg], tip))
        for i in range(len(pts) - 1):
            self.segments.append((pts[i], pts[i + 1], mean(radii[i]), mean(radii[i + 1]), anim, part))

    def fuse(self, voxel, tris, coat, surf=FUR, smooth=3, adapt=None):
        """Remeshes the sculpt into one skin and paints it: coat(co, normal, part) -> colour.
        With adapt = the thinnest feature radius, the voxel grows until the skin has about `tris`
        triangles (never beyond what that feature needs) instead of decimating thin parts away."""
        bmesh.ops.recalc_face_normals(self.sculpt, faces=self.sculpt.faces[:])
        me = bpy.data.meshes.new("sculpt")
        self.sculpt.to_mesh(me)
        self.sculpt.free()
        ob = bpy.data.objects.new("sculpt", me)
        bpy.context.scene.collection.objects.link(ob)
        remesh = ob.modifiers.new("remesh", "REMESH")
        remesh.mode = "VOXEL"
        remesh.voxel_size = voxel
        soft = ob.modifiers.new("smooth", "SMOOTH")
        soft.factor = 0.55
        soft.iterations = smooth

        def evaluate():
            graph = bpy.context.evaluated_depsgraph_get()
            shown = ob.evaluated_get(graph)
            mesh = shown.to_mesh()
            out = ([v.co.copy() for v in mesh.vertices], [v.normal.copy() for v in mesh.vertices],
                   [list(p.vertices) for p in mesh.polygons])
            shown.to_mesh_clear()
            return out

        points, normals, polys = evaluate()
        count = sum(len(p) - 2 for p in polys)
        target = tris if self.lod == 0 else max(220, tris // 7)
        if adapt:
            limit = adapt * (1.15 if self.lod == 0 else 2.5)
            for _ in range(4):
                if count <= target * 1.2 and voxel >= limit * 0.9:
                    break
                grown = min(voxel * max(1.0, min(1.8, math.sqrt(count / target))), limit) if count > target * 1.2 else voxel
                if grown <= voxel * 1.03:
                    break
                voxel = grown
                remesh.voxel_size = voxel
                points, normals, polys = evaluate()
                count = sum(len(p) - 2 for p in polys)
        print("  fuse -> %d tris (target %d, voxel %.4f)" % (count, target, voxel))
        if count > target * 1.5:
            thin = ob.modifiers.new("decimate", "DECIMATE")
            thin.ratio = target / count
            points, normals, polys = evaluate()
        bpy.data.objects.remove(ob)
        bpy.data.meshes.remove(me)

        first = len(self.co)
        for p, n in zip(points, normals):
            best, anim, part = 1e9, STILL, "body"
            for a, b, ra, rb, an, name in self.segments:
                ab = b - a
                t = 0.0 if ab.length_squared == 0 else max(0.0, min(1.0, (p - a).dot(ab) / ab.length_squared))
                d = (p - a - ab * t).length - (ra + (rb - ra) * t)
                if d < best:
                    best, anim, part = d, an, name
            self.co.append(p)
            self.col.append(coat(p, n, part))
            self.anim.append(anim)
            self.surf.append(surf)
        for poly in polys:
            self.faces.append([first + i for i in poly])

    # ------------------------------------------------------------ parts modelled directly

    def vert(self, p, colour, anim=STILL, surf=FUR):
        p = V(p)
        self.co.append(p)
        self.col.append(colour(p) if callable(colour) else colour)
        self.anim.append(anim)
        self.surf.append(surf)
        return len(self.co) - 1

    def grid(self, rows, closed=False):
        """Faces between consecutive rows of vertex ids."""
        for a, b in zip(rows, rows[1:]):
            n = len(a)
            for k in range(n if closed else n - 1):
                quad = [a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]]
                unique = list(dict.fromkeys(quad))
                if len(unique) > 2:
                    self.faces.append(unique)

    def orb(self, c, r, colour, anim=STILL, surf=GLOSS, sub=2):
        bm = bmesh.new()
        r = (r, r, r) if isinstance(r, (int, float)) else r
        bmesh.ops.create_icosphere(bm, subdivisions=sub if self.lod == 0 else 1, radius=1.0)
        bm.verts.ensure_lookup_table()
        ids = [self.vert(V(c) + V((v.co.x * r[0], v.co.y * r[1], v.co.z * r[2])), colour, anim, surf) for v in bm.verts]
        for f in bm.faces:
            self.faces.append([ids[v.index] for v in f.verts])
        bm.free()

    def loft(self, pts, radii, colour, anim=STILL, surf=SCALES, seg=14, cap=True, sub=1):
        """A smooth tube modelled directly; colour may be colour(p, normal)."""
        pts, radii = spline(pts, radii, sub if self.lod == 0 else max(1, sub // 2))
        if self.lod:
            seg = max(3, seg // 2) if seg <= 6 else max(5, seg // 2)
        rows = []
        side = None
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if side is None:
                side = d.cross(UP)
                if side.length < 0.25:
                    side = d.cross(V((0, 1, 0)))
            else:                                   # parallel transport: the rings never twist
                side = side - d * side.dot(d)
                if side.length < 0.05:
                    side = d.cross(UP) if d.cross(UP).length > 0.05 else d.cross(V((0, 1, 0)))
            side = side.normalized()
            up = side.cross(d).normalized()
            rx, rz = radii[i] if isinstance(radii[i], (tuple, list)) else (radii[i], radii[i])
            row = []
            for k in range(seg):
                a = 2 * math.pi * k / seg
                q = p + side * math.cos(a) * rx + up * math.sin(a) * rz
                n = (side * math.cos(a) / max(rx, 1e-5) + up * math.sin(a) / max(rz, 1e-5)).normalized()
                row.append(self.vert(q, (lambda x, n=n: colour(x, n)) if callable(colour) else colour, anim, surf))
            rows.append(row)
        self.grid(rows, True)
        if cap:
            for row, p, q, r in ((rows[0], pts[0], pts[1], radii[0]), (rows[-1], pts[-1], pts[-2], radii[-1])):
                m = max(r) if isinstance(r, (tuple, list)) else r
                d = (p - q).normalized()
                t = self.vert(p + d * m * 0.7, (lambda x, d=d: colour(x, d)) if callable(colour) else colour, anim, surf)
                for k in range(len(row)):
                    self.faces.append([row[k], row[(k + 1) % len(row)], t])

    def sheet(self, lead, trail, colour, anim=STILL, surf=LEATHER, thick=0.0, across=4):
        """A fin, wing or feather fan between two edge lines; colour(u, v) with u along, v across."""
        lead, trail = [V(p) for p in lead], [V(p) for p in trail]
        if self.lod:
            across = 1
        n = (lead[-1] - lead[0]).cross(trail[len(trail) // 2] - lead[0]).normalized()
        sides = (1,) if thick == 0.0 else (1, -1)
        for side in sides:
            rows = []
            for i in range(len(lead)):
                u = i / (len(lead) - 1)
                row = []
                for j in range(across + 1):
                    v = j / across
                    t = thick * side * 0.5 * math.sin(math.pi * min(0.12 + v * 0.88, 1.0)) * (1.0 - 0.7 * u)
                    p = lead[i].lerp(trail[i], v) + n * t
                    c = colour(u, v) if callable(colour) else colour
                    row.append(self.vert(p, c, anim, surf))
                rows.append(row)
            self.grid(rows)

    def horn(self, pts, radii, colour, anim=STILL, surf=GLOSS, seg=6):
        self.loft(pts, radii, colour, anim, surf, seg)

    def build(self, name):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(p) for p in self.co], [], self.faces)
        me.update()
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bm.to_mesh(me)
        bm.free()
        me.uv_layers.new(name="UVMap")
        me.uv_layers.new(name="UV2")
        for layer, data in (("UVMap", self.anim), ("UV2", [(s, 0.0) for s in self.surf])):
            values = []
            for loop in me.loops:
                u, v = data[loop.vertex_index]
                values += [u, 1.0 - v]
            me.uv_layers[layer].uv.foreach_set("vector", values)
        col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        col.data.foreach_set("color", [x for c in self.col for x in (min(c[0], 1.0), min(c[1], 1.0), min(c[2], 1.0), 1.0)])
        me.color_attributes.active_color_index = 0
        me.color_attributes.render_color_index = 0
        for p in me.polygons:
            p.use_smooth = True
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


ALL = {}


def animal(fn):
    ALL[fn.__name__] = fn
    return fn


# =====================================================================  four-legged animals

def ear(c, base, up, width, height, outer, inner, pointed=True):
    """A cupped ear: the front is hollow and lighter."""
    base, up = V(base), V(up).normalized()
    side = up.cross(V((0, 1, 0))).normalized()
    front = side.cross(up).normalized()
    if front.y < 0:
        front, side = -front, -side
    rows = []
    steps = 5
    for i in range(steps + 1):
        t = i / steps
        w = width * ((1.0 - t ** 1.6) if pointed else math.sqrt(max(1.0 - t * t, 0.0))) * (0.85 + 0.6 * t * (1 - t))
        row = []
        for k in range(9):
            a = math.pi * (k / 8.0) * 2.0
            s, f = math.cos(a), math.sin(a)
            hollow = f > 0.3
            depth = -width * 0.18 * f if hollow else width * 0.42 * f
            p = base + up * height * t + side * s * w + front * depth * (1.0 - t * 0.7)
            row.append(c.vert(p, inner if hollow and 0 < i < steps else outer, STILL, FUR))
        rows.append(row)
    c.grid(rows)


def quadruped(c, L, H, chest, waist, hips, legr, neck, head_r, muzzle, ears, tail, coat, tris,
              nose=BLACK, paws=True, claws=True, neck_r=None, voxel=None, eye=EYE, extra=None):
    y0, y1 = -L / 2, L / 2
    c.limb([(0, y0 + hips * 0.55, H), (0, y0 + L * 0.27, H + hips * 0.04), (0, L * 0.02, H - waist * 0.02),
            (0, y1 - L * 0.24, H - chest * 0.04), (0, y1 - L * 0.04, H + chest * 0.12)],
           [(hips * 0.78, hips * 0.84), (hips * 0.96, hips), (waist * 0.9, waist * 0.98), (chest, chest * 1.1),
            (chest * 0.68, chest * 0.8)], part="body", seg=16)
    c.ball((0, y1 - L * 0.2, H - chest * 0.3), (chest * 0.8, chest * 1.05, chest * 0.9))
    hp = V((0, y1 + neck[0], H + neck[1]))
    nr = neck_r or head_r * 0.8
    c.limb([(0, y1 - chest * 0.55, H + chest * 0.22), V((0, y1, H + chest * 0.2)).lerp(hp, 0.52),
            hp - V((0, head_r * 0.35, head_r * 0.2))], [chest * 0.62, nr, nr * 0.86], part="neck")
    c.ball(hp, (head_r * 0.9, head_r * 1.02, head_r * 0.88), part="head")
    ml, mr = muzzle
    tip = hp + V((0, head_r * 0.7 + ml, -head_r * 0.3))
    c.limb([hp + V((0, head_r * 0.35, -head_r * 0.05)), hp.lerp(tip, 0.65) + V((0, 0, mr * 0.12)), tip],
           [(mr * 1.15, mr * 1.15), (mr * 0.82, mr * 0.86), (mr * 0.66, mr * 0.6)], part="muzzle")
    c.limb([hp + V((0, head_r * 0.25, -head_r * 0.48)), tip + V((0, -mr * 0.55, -mr * 0.55))],
           [mr * 0.66, mr * 0.34], part="jaw")
    for s in (-1, 1):
        c.ball(hp + V((s * head_r * 0.46, head_r * 0.12, -head_r * 0.3)), head_r * 0.4, part="cheek")
        c.ball(hp + V((s * head_r * 0.4, head_r * 0.62, head_r * 0.36)), head_r * 0.22, part="head")
    if tail:
        base = V((0, y0 + hips * 0.18, H + hips * 0.3))
        c.loft([base + V(p) for p, _ in tail], [r for _, r in tail], lambda p, n: coat(p, n, "tail"), STILL, FUR, 10, sub=3)
    legs = []
    for sx, front, phase in ((1, True, 0.0), (-1, True, 0.5), (1, False, 0.5), (-1, False, 0.0)):
        a = leg(phase, H * 0.9)
        x = sx * (chest * 0.64 if front else hips * 0.66)
        if front:
            c.ball((x * 0.7, y1 - L * 0.17, H - chest * 0.32), (chest * 0.5, chest * 0.78, chest * 0.78), a, "leg")
            pts = [(x * 0.8, y1 - L * 0.16, H - chest * 0.15), (x, y1 - L * 0.2, H * 0.56),
                   (x, y1 - L * 0.15, H * 0.2), (x, y1 - L * 0.125, legr * 1.1)]
            radii = [chest * 0.42, legr * 1.3, legr * 0.9, legr * 0.95]
        else:
            c.ball((x * 0.74, y0 + L * 0.19, H - hips * 0.22), (hips * 0.46, hips * 0.74, hips * 0.82), a, "leg")
            pts = [(x * 0.8, y0 + L * 0.18, H - hips * 0.2), (x, y0 + L * 0.245, H * 0.55),
                   (x, y0 + L * 0.075, H * 0.3), (x, y0 + L * 0.12, legr * 1.1)]
            radii = [hips * 0.45, legr * 1.45, legr * 0.95, legr * 0.95]
        c.loft(pts, radii, lambda p, n: coat(p, n, "leg"), a, FUR, 10, sub=3)
        foot = V(pts[-1])
        if paws:
            mid = V((x, foot.y + legr * 0.55, legr * 0.72))
            c.orb(mid, (legr * 1.18, legr * 1.55, legr * 0.74),
                  lambda p, m=mid: coat(p, (p - m).normalized(), "paw"), a, FUR)
        legs.append((V((x, foot.y, 0)), a))
    if extra:
        extra(c, hp)
    c.fuse(voxel or L / 46.0, tris, coat, FUR, adapt=min(mr * 0.62, head_r * 0.45))
    for foot, a in legs:
        if paws:
            if claws and c.lod == 0:
                for k in (-1, 0, 1):
                    p = V((foot.x + k * legr * 0.6, foot.y + legr * 1.9, legr * 0.55))
                    c.horn([p, p + V((0, legr * 0.5, -legr * 0.25))], [legr * 0.2, legr * 0.03], rgb(52, 44, 38), a, seg=4)
        else:
            c.loft([(foot.x, foot.y - legr * 0.1, legr * 1.4), (foot.x, foot.y + legr * 0.25, 0.01)],
                   [legr * 1.02, legr * 1.3], rgb(46, 38, 30), a, GLOSS, 8)
    c.orb(tip + V((0, mr * 0.46, mr * 0.16)), (mr * 0.46, mr * 0.34, mr * 0.34), nose)
    for s in (-1, 1):
        d = V((s * 0.64, 0.72, 0.2)).normalized()
        c.orb(hp + d * head_r * 0.93, head_r * 0.12, eye)
        if ears:
            eh, ew, outer, inner, pointed, spread = ears
            ear(c, hp + V((s * head_r * 0.52, -head_r * 0.12, head_r * 0.66)), (s * spread, -0.12, 1.0),
                ew, eh, outer, inner, pointed)
    return hp, tip


@animal
def wolf(c):
    grey, dark, light = rgb(122, 115, 105), rgb(64, 58, 54), rgb(196, 188, 174)

    def coat(co, n, part):
        col = countershade(grey, light, co, n, -0.2, 0.35)
        saddle = smooth01(0.35, 0.85, n.z + noise.noise(co * 5) * 0.4) * smooth01(0.34, -0.1, co.y)
        col = lerp(col, dark, saddle * 0.85)
        if part in ("leg", "paw"):
            col = lerp(col, rgb(166, 146, 118), smooth01(0.5, 0.15, co.z))
        if part in ("muzzle", "jaw", "cheek"):
            col = lerp(col, light, smooth01(0.3, -0.3, n.z))
        if part == "tail":
            col = lerp(col, dark, smooth01(-0.85, -1.0, co.y))
        return mottle(col, co, 0.14, 22)

    quadruped(c, 1.02, 0.66, 0.17, 0.125, 0.14, 0.038, (0.12, 0.22), 0.105, (0.13, 0.055),
              (0.12, 0.05, rgb(92, 82, 74), rgb(176, 150, 132), True, 0.28),
              [((0, 0, 0), 0.05), ((0, -0.2, -0.07), 0.085), ((0, -0.38, -0.2), 0.075), ((0, -0.5, -0.32), 0.022)],
              coat, 3200, eye=rgb(150, 106, 30))


@animal
def fox(c):
    red, white, black = rgb(176, 90, 36), rgb(228, 218, 202), rgb(44, 32, 26)

    def coat(co, n, part):
        col = countershade(red, white, co, n, -0.42, 0.22)
        if part in ("body", "neck") and co.y > 0.12 and co.z < 0.36:
            col = lerp(col, white, smooth01(0.1, -0.3, n.z))
        if part in ("leg", "paw"):
            col = lerp(red, black, smooth01(0.24, 0.14, co.z))
        if part in ("muzzle", "jaw", "cheek"):
            col = lerp(red, white, smooth01(0.25, -0.15, n.z))
        if part == "tail":
            col = lerp(col, white, smooth01(-0.66, -0.72, co.y))
        return mottle(col, co, 0.12, 30)

    quadruped(c, 0.62, 0.35, 0.095, 0.068, 0.08, 0.02, (0.075, 0.13), 0.066, (0.09, 0.03),
              (0.105, 0.038, rgb(70, 44, 30), rgb(214, 190, 170), True, 0.3),
              [((0, 0, 0), 0.03), ((0, -0.13, -0.03), 0.075), ((0, -0.27, -0.06), 0.085), ((0, -0.4, -0.05), 0.05),
               ((0, -0.48, -0.03), 0.012)], coat, 2800, voxel=0.0095, eye=rgb(164, 112, 24))


@animal
def tiger(c):
    orange, white, black = rgb(196, 112, 34), rgb(232, 224, 208), rgb(30, 22, 18)

    def coat(co, n, part):
        col = countershade(orange, white, co, n, -0.45, 0.2)
        if part in ("muzzle", "jaw", "cheek"):
            col = lerp(orange, white, smooth01(0.3, -0.1, n.z))
        warp = noise.noise(co * 4.2) * 1.9 + noise.noise(co * 11) * 0.5
        if part in ("body", "neck", "tail"):
            stripe = math.sin(co.y * 33 + warp * 2.1 + abs(co.z - 0.7) * 5.0)
        elif part == "leg":
            stripe = math.sin(co.z * 46 + warp * 2.0) - 0.15
        else:
            stripe = math.sin(co.z * 70 + abs(co.x) * 60 + warp * 3.0) - 0.35
        if part not in ("muzzle", "jaw", "paw") and n.z > -0.55:
            col = lerp(col, black, smooth01(0.55, 0.8, stripe))
        return mottle(col, co, 0.1, 16)

    quadruped(c, 1.5, 0.74, 0.25, 0.2, 0.22, 0.072, (0.12, 0.17), 0.165, (0.09, 0.095),
              (0.085, 0.066, rgb(56, 36, 24), rgb(226, 214, 196), False, 0.45),
              [((0, 0, 0), 0.065), ((0, -0.32, -0.13), 0.052), ((0, -0.6, -0.2), 0.045), ((0, -0.82, -0.07), 0.04),
               ((0, -0.93, 0.08), 0.032)], coat, 5000, nose=rgb(150, 82, 76), neck_r=0.15, eye=rgb(176, 132, 30))


@animal
def bear(c):
    cream = rgb(224, 219, 202)

    def coat(co, n, part):
        col = countershade(cream, rgb(206, 196, 170), co, n, -0.3, 0.4)
        if part in ("muzzle", "jaw"):
            col = lerp(col, rgb(196, 188, 172), 0.6)
        return mottle(col, co, 0.07, 12)

    quadruped(c, 1.55, 0.82, 0.36, 0.33, 0.37, 0.12, (0.24, 0.1), 0.17, (0.14, 0.09),
              (0.085, 0.064, cream, rgb(150, 128, 112), False, 0.5),
              [((0, 0, 0), 0.07), ((0, -0.1, -0.04), 0.045)], coat, 4600, neck_r=0.2)


def antlers(c, hp):
    horn = rgb(150, 124, 92)
    tip_c = rgb(206, 190, 160)
    for s in (-1, 1):
        a = hp + V((s * 0.042, -0.015, 0.08))
        b = a + V((s * 0.1, -0.1, 0.16))
        d = b + V((s * 0.1, -0.02, 0.17))
        e = d + V((s * 0.02, 0.09, 0.13))
        c.horn([a, b, d, e], [0.021, 0.016, 0.012, 0.004], horn)
        c.horn([a.lerp(b, 0.25), a.lerp(b, 0.25) + V((s * 0.02, 0.13, 0.07))], [0.013, 0.003], tip_c)
        c.horn([b, b + V((s * 0.01, 0.1, 0.12))], [0.012, 0.003], tip_c)
        c.horn([d, d + V((s * 0.09, -0.06, 0.1))], [0.01, 0.003], tip_c)


@animal
def deer(c):
    brown, belly, white = rgb(140, 96, 58), rgb(196, 170, 134), rgb(226, 218, 202)

    def coat(co, n, part):
        col = countershade(brown, belly, co, n, -0.4, 0.28)
        if part in ("body", "tail") and co.y < -0.3 and n.y < -0.2:
            col = lerp(col, white, smooth01(0.35, 0.6, -n.y) * smooth01(0.82, 0.9, co.z))
        if part in ("body", "neck"):
            col = lerp(col, mul(brown, 0.62), smooth01(0.7, 0.95, n.z))
        if part in ("leg", "paw"):
            col = lerp(col, rgb(104, 76, 52), smooth01(0.6, 0.3, co.z))
        if part in ("muzzle", "jaw"):
            col = lerp(mul(brown, 0.9), white, smooth01(0.1, -0.35, n.z))
        return mottle(col, co, 0.1, 24)

    hp, tip = quadruped(c, 1.02, 0.95, 0.165, 0.125, 0.15, 0.027, (0.14, 0.42), 0.078, (0.13, 0.038),
                        (0.14, 0.045, rgb(126, 90, 60), rgb(208, 184, 160), True, 0.75),
                        [((0, 0, 0), 0.045), ((0, -0.08, 0.02), 0.035), ((0, -0.12, -0.03), 0.012)], coat, 3600,
                        paws=False, neck_r=0.072, voxel=0.015)
    antlers(c, hp)


@animal
def camel(c):
    sand, pale, dark = rgb(172, 130, 82), rgb(200, 168, 122), rgb(112, 80, 50)

    def coat(co, n, part):
        col = countershade(sand, pale, co, n, -0.35, 0.35)
        col = lerp(col, dark, smooth01(0.55, 0.95, n.z + noise.noise(co * 6) * 0.4) * 0.6)
        if part in ("leg", "paw"):
            col = lerp(col, pale, smooth01(0.7, 0.3, co.z))
        return mottle(col, co, 0.13, 18)

    def humps(cr, hp):
        cr.ball((0, 0.08, 1.56), (0.2, 0.28, 0.27), part="body")
        cr.ball((0, -0.3, 1.54), (0.19, 0.24, 0.25), part="body")

    quadruped(c, 1.4, 1.3, 0.27, 0.23, 0.23, 0.05, (0.46, 0.64), 0.115, (0.2, 0.06),
              (0.085, 0.032, sand, rgb(150, 118, 96), True, 0.6),
              [((0, 0, 0), 0.032), ((0, -0.08, -0.3), 0.018), ((0, -0.09, -0.48), 0.032)], coat, 4200,
              claws=False, neck_r=0.1, voxel=0.024, extra=humps)


@animal
def rabbit(c):
    fur, belly = rgb(138, 118, 98), rgb(222, 214, 202)

    def coat(co, n, part):
        col = countershade(fur, belly, co, n, -0.35, 0.3, 20)
        if part == "tail":
            col = lerp(col, WHITE, smooth01(0.2, -0.2, -n.z))
        return mottle(col, co, 0.18, 55)

    quadruped(c, 0.3, 0.19, 0.082, 0.075, 0.095, 0.017, (0.035, 0.1), 0.06, (0.018, 0.026),
              (0.14, 0.028, rgb(128, 106, 90), rgb(206, 166, 154), True, 0.3),
              [((0, 0, 0), 0.02), ((0, -0.04, 0.0), 0.042)], coat, 2200, nose=rgb(170, 108, 106), claws=False,
              voxel=0.006)


@animal
def squirrel(c):
    fur, belly = rgb(150, 82, 40), rgb(224, 204, 174)

    def coat(co, n, part):
        col = countershade(fur, belly, co, n, -0.3, 0.25, 30)
        if part == "tail":
            col = lerp(rgb(128, 66, 32), rgb(186, 122, 72), 0.5 + noise.noise(co * 24))
        return mottle(col, co, 0.16, 70)

    quadruped(c, 0.23, 0.14, 0.05, 0.042, 0.052, 0.0105, (0.028, 0.072), 0.041, (0.016, 0.017),
              (0.045, 0.016, rgb(140, 76, 40), rgb(200, 150, 130), True, 0.35),
              [((0, 0, 0), 0.022), ((0, -0.1, 0.035), 0.05), ((0, -0.13, 0.15), 0.064), ((0, -0.08, 0.26), 0.052),
               ((0, -0.01, 0.3), 0.022)], coat, 2400, claws=False, voxel=0.0048)


# =====================================================================  small ground animals

@animal
def frog(c):
    green, dark, belly = rgb(96, 128, 40), rgb(44, 66, 24), rgb(214, 204, 132)

    def coat(co, n, part):
        col = countershade(green, belly, co, n, -0.3, 0.2, 30)
        if n.z > -0.1:
            col = lerp(col, dark, smooth01(0.18, 0.36, noise.noise(co * 34)))
        return mottle(col, co, 0.12, 60)

    c.ball((0, -0.01, 0.07), (0.072, 0.11, 0.05), rot=("X", 20))
    c.ball((0, 0.085, 0.102), (0.066, 0.062, 0.038), part="head")
    for s in (-1, 1):
        c.ball((s * 0.042, 0.092, 0.132), 0.024, part="head")
        a = leg(0.0, 0.09)
        c.limb([(s * 0.045, -0.07, 0.062), (s * 0.13, 0.0, 0.052), (s * 0.105, -0.09, 0.018), (s * 0.15, -0.045, 0.008)],
               [0.036, 0.022, 0.012, 0.008], a, "leg", 8)
        c.limb([(s * 0.046, 0.055, 0.06), (s * 0.08, 0.075, 0.035), (s * 0.075, 0.12, 0.009)],
               [0.019, 0.013, 0.008], leg(0.5, 0.07), "leg", 8)
    c.fuse(0.0058, 1800, coat, LEATHER, 2)
    for s in (-1, 1):
        for k in (-1, 0, 1):
            c.horn([(s * 0.15, -0.045, 0.008), (s * 0.15 + k * 0.025 + s * 0.018, -0.008 + 0.006 * abs(k), 0.005)],
                   [0.006, 0.003], rgb(120, 148, 56), leg(0.0, 0.09), LEATHER, 4)
            c.horn([(s * 0.075, 0.12, 0.009), (s * 0.075 + k * 0.016, 0.145, 0.005)], [0.005, 0.0025],
                   rgb(120, 148, 56), leg(0.5, 0.07), LEATHER, 4)
        c.orb((s * 0.052, 0.098, 0.14), 0.0165, rgb(168, 130, 30))
        c.orb((s * 0.064, 0.105, 0.141), (0.006, 0.008, 0.006), EYE)


@animal
def turtle(c):
    skin, pale = rgb(98, 112, 62), rgb(170, 164, 112)

    def coat(co, n, part):
        col = countershade(skin, pale, co, n, -0.2, 0.3, 20)
        return mottle(lerp(col, rgb(56, 68, 40), smooth01(0.2, 0.45, noise.noise(co * 40))), co, 0.12, 50)

    c.ball((0, 0, 0.1), (0.2, 0.27, 0.075))
    c.limb([(0, 0.22, 0.11), (0, 0.33, 0.15), (0, 0.4, 0.165)], [0.052, 0.04, 0.042], part="neck")
    c.ball((0, 0.44, 0.175), (0.052, 0.074, 0.045), part="head")
    for sx, sy, ph in ((1, 0.19, 0.0), (-1, 0.19, 0.5), (1, -0.21, 0.5), (-1, -0.21, 0.0)):
        c.limb([(sx * 0.17, sy, 0.1), (sx * 0.3, sy + 0.035, 0.05), (sx * 0.39, sy - 0.01, 0.014)],
               [0.05, (0.055, 0.026), (0.028, 0.01)], leg(ph, 0.15), "leg", 10)
    c.limb([(0, -0.27, 0.09), (0, -0.4, 0.06)], [0.034, 0.008], part="tail")
    c.fuse(0.011, 1800, coat, SCALES, 2)
    for s in (-1, 1):
        c.orb((s * 0.043, 0.475, 0.192), 0.0105, EYE)
    # the shell: a domed back split into scutes
    scutes = [V((0, y, 0)) for y in (-0.22, -0.11, 0.02, 0.15, 0.25)]
    scutes += [V((s * 0.17, y, 0)) for s in (-1, 1) for y in (-0.16, -0.01, 0.15)]
    rings, seg = (10, 40) if c.lod == 0 else (3, 10)

    def shell_colour(p):
        d = sorted((V((p.x, p.y, 0)) - s).length for s in scutes)
        edge = smooth01(0.028, 0.006, d[1] - d[0])
        base = lerp(rgb(92, 96, 48), rgb(136, 118, 58), 0.5 + noise.noise(p * 21) + smooth01(0.06, 0.0, d[0]) * 0.4)
        return lerp(base, rgb(48, 46, 30), edge)

    rows = []
    for i in range(rings + 1):
        a = i / rings * math.pi / 2
        row = []
        for k in range(seg):
            t = 2 * math.pi * k / seg
            r = math.cos(a)
            d = sorted((V((0.275 * r * math.cos(t), 0.34 * r * math.sin(t), 0)) - s).length for s in scutes)
            lift = 0.008 * smooth01(0.0, 0.05, d[1] - d[0])
            p = V((0.275 * r * math.cos(t), 0.34 * r * math.sin(t), 0.12 + 0.135 * math.sin(a) ** 0.8 + lift))
            row.append(c.vert(p, shell_colour, STILL, SCALES))
        rows.append(row)
    c.grid(rows, True)
    rows = []
    for r, z, col in ((1.0, 0.12, rgb(84, 80, 46)), (1.035, 0.108, rgb(132, 116, 70)), (0.92, 0.088, rgb(188, 170, 116)),
                      (0.05, 0.075, rgb(188, 170, 116))):
        rows.append([c.vert((0.275 * r * math.cos(2 * math.pi * k / seg), 0.34 * r * math.sin(2 * math.pi * k / seg), z),
                            col, STILL, LEATHER) for k in range(seg)])
    c.grid(rows, True)


@animal
def crab(c):
    red, dark, pale = rgb(162, 66, 34), rgb(96, 40, 26), rgb(208, 160, 112)

    def shell(p):
        col = lerp(pale, red, smooth01(0.05, 0.09, p.z))
        return mottle(lerp(col, dark, smooth01(0.1, 0.4, noise.noise(p * 26))), p, 0.18, 70)

    rings, seg = (12, 28) if c.lod == 0 else (4, 10)
    rows = []
    for i in range(rings + 1):
        a = -math.pi / 2 + i / rings * math.pi
        row = []
        for k in range(seg):
            t = 2 * math.pi * k / seg
            r = math.cos(a)
            spike = 1.0 + 0.09 * max(0.0, math.sin(t * 9)) * (1 if abs(a) < 0.3 else 0) * (math.sin(t) > 0)
            bump = 1.0 + 0.08 * noise.noise(V((math.cos(t) * r, math.sin(t) * r, a)) * 4)
            z = 0.085 + math.sin(a) * (0.05 if a > 0 else 0.028) * bump
            row.append(c.vert((0.15 * r * math.cos(t) * spike, 0.105 * r * math.sin(t) * spike, z), shell, STILL, GLOSS))
        rows.append(row)
    c.grid(rows, True)
    for s in (-1, 1):
        c.horn([(s * 0.035, 0.085, 0.11), (s * 0.045, 0.108, 0.155)], [0.008, 0.007], red, seg=6)
        c.orb((s * 0.046, 0.11, 0.163), 0.014, EYE)
        for i, y in enumerate((0.04, -0.015, -0.068)):
            a = leg((i % 2) * 0.5 + (0.25 if s > 0 else 0), 0.11)
            c.horn([(s * 0.12, y, 0.082), (s * 0.19, y * 1.25, 0.125), (s * 0.245, y * 1.55, 0.085),
                    (s * 0.272, y * 1.75, 0.004)], [0.019, 0.015, 0.012, 0.003],
                   lambda p, n: shell(p), a, GLOSS, 7)
        c.horn([(s * 0.1, 0.065, 0.078), (s * 0.19, 0.11, 0.105), (s * 0.19, 0.17, 0.105)], [0.02, 0.023, 0.02],
               lambda p, n: shell(p), seg=8)
        c.orb((s * 0.19, 0.212, 0.108), (0.04, 0.056, 0.028), red, sub=3)
        c.horn([(s * 0.215, 0.24, 0.12), (s * 0.2, 0.29, 0.124), (s * 0.175, 0.315, 0.12)], [0.019, 0.011, 0.002],
               lerp(red, pale, 0.4), seg=6)
        c.horn([(s * 0.172, 0.245, 0.098), (s * 0.16, 0.29, 0.096), (s * 0.17, 0.31, 0.104)], [0.014, 0.008, 0.002],
               lerp(red, pale, 0.4), seg=6)


@animal
def penguin(c):
    black, white, gold = rgb(30, 34, 46), rgb(228, 226, 218), rgb(226, 156, 40)

    def coat(co, n, part):
        front = smooth01(0.28, 0.55, n.y + noise.noise(co * 9) * 0.1)
        col = lerp(black, white, front * smooth01(0.6, 0.55, co.z))
        if part in ("body", "neck") and n.y > 0.2:
            col = lerp(col, gold, smooth01(0.08, 0.0, abs(co.z - 0.555)) * 0.8)
        side = V((abs(co.x) - 0.062, co.y - 0.045, co.z - 0.645)).length
        col = lerp(col, white, smooth01(0.055, 0.035, side))
        return mottle(col, co, 0.08, 40)

    c.limb([(0, -0.01, 0.12), (0, 0.0, 0.24), (0, 0.0, 0.4), (0, 0.008, 0.54)], [0.115, 0.17, 0.138, 0.082], part="body", seg=18)
    c.ball((0, 0.02, 0.635), (0.088, 0.095, 0.085), part="head")
    c.limb([(0, -0.08, 0.14), (0, -0.19, 0.03)], [0.06, 0.012], part="tail")
    c.fuse(0.0125, 2600, coat, FEATHER)
    for s in (-1, 1):
        c.sheet([(s * 0.145, 0.035, 0.47), (s * 0.205, 0.035, 0.36), (s * 0.235, 0.015, 0.26), (s * 0.228, -0.015, 0.185)],
                [(s * 0.135, -0.065, 0.46), (s * 0.19, -0.075, 0.35), (s * 0.222, -0.055, 0.25), (s * 0.226, -0.022, 0.182)],
                lambda u, v: lerp(black, rgb(60, 66, 82), v * 0.7), wing(0.14), FEATHER, 0.024)
        for k in (-1, 0, 1):
            c.horn([(s * 0.07, 0.04, 0.022), (s * 0.07 + k * 0.032, 0.15 - abs(k) * 0.012, 0.012)], [0.022, 0.009],
                   rgb(206, 124, 38), leg(0.0 if s > 0 else 0.5, 0.14), LEATHER, 6)
        c.orb((s * 0.058, 0.098, 0.655), 0.0115, EYE)
    c.horn([(0, 0.095, 0.632), (0, 0.16, 0.622), (0, 0.205, 0.606)], [0.027, 0.015, 0.003], rgb(44, 38, 40), seg=8)
    c.horn([(0, 0.096, 0.612), (0, 0.18, 0.6)], [0.015, 0.003], gold, seg=6)


@animal
def snake(c):
    tan, dark, belly = rgb(176, 142, 90), rgb(96, 64, 40), rgb(212, 196, 150)

    def skin(p, n):
        if n.z < -0.45:
            return belly
        wave = math.sin(p.y * 44) - abs(p.x) * 26
        col = lerp(tan, dark, smooth01(0.05, 0.45, wave))
        col = lerp(col, rgb(214, 190, 138), smooth01(0.7, 0.95, -math.sin(p.y * 44)) * smooth01(0.3, 0.8, n.z))
        return mottle(col, p, 0.14, 60)

    count = 56 if c.lod == 0 else 18
    ys = [-0.76 + 1.41 * i / (count - 1) for i in range(count)]
    radii = []
    for y in ys:
        t = (y + 0.76) / 1.41
        r = 0.006 + 0.044 * smooth01(0.0, 0.45, t)
        r *= 1.0 - 0.34 * smooth01(0.86, 0.97, t)
        radii.append((r, r * 0.86))
    c.loft([(0, y, r[1]) for y, r in zip(ys, radii)], radii, skin, STILL, SCALES, 14)
    c.loft([(0, 0.645, 0.036), (0, 0.685, 0.041), (0, 0.735, 0.038), (0, 0.785, 0.031)],
           [(0.03, 0.027), (0.049, 0.03), (0.035, 0.022), (0.012, 0.01)], skin, STILL, SCALES, 14)
    for s in (-1, 1):
        c.orb((s * 0.034, 0.722, 0.055), 0.0085, rgb(176, 132, 34))
        c.orb((s * 0.041, 0.724, 0.056), (0.002, 0.003, 0.007), EYE)
        c.horn([(0, 0.8, 0.028), (0, 0.85, 0.024), (s * 0.02, 0.89, 0.028)], [0.003, 0.0025, 0.0008], rgb(130, 30, 48), seg=3)


# =====================================================================  the sea

def fish_body(c, L, h, w, colour, fin_colour, profile=None, dorsal=True, seg=16):
    ys = [-0.5, -0.43, -0.34, -0.22, -0.08, 0.08, 0.22, 0.34, 0.43, 0.48]
    hs = profile or [0.17, 0.2, 0.42, 0.72, 0.95, 1.0, 0.9, 0.7, 0.45, 0.2]
    if c.lod:
        ys, hs = ys[::2] + [ys[-1]], hs[::2] + [hs[-1]]
    c.loft([(0, y * L, 0) for y in ys], [(w * min(k * 1.05, 1.0), h * k) for k in hs], colour, STILL, SCALES, seg)

    def rays(u, v):
        return mul(fin_colour, 0.82 + 0.34 * abs(math.sin(u * 17.0)) - 0.1 * v)

    y = -0.47 * L
    n = 7 if c.lod == 0 else 3
    lead, trail = [], []
    for i in range(n):                                # forked tail
        t = i / (n - 1) * 2 - 1
        lead.append((0, y, t * h * 0.16))
        trail.append((0, y - L * (0.12 + 0.17 * abs(t)), t * h * 1.12))
    c.sheet(lead, trail, rays, STILL, LEATHER)
    if dorsal:
        c.sheet([(0, 0.2 * L, h * 0.86), (0, 0.06 * L, h * 1.55), (0, -0.1 * L, h * 1.3), (0, -0.24 * L, h * 0.72)],
                [(0, 0.12 * L, h * 0.8), (0, 0.02 * L, h * 0.82), (0, -0.1 * L, h * 0.75), (0, -0.22 * L, h * 0.6)],
                rays, STILL, LEATHER, across=2)
        c.sheet([(0, -0.14 * L, -h * 0.8), (0, -0.24 * L, -h * 1.18), (0, -0.33 * L, -h * 0.7)],
                [(0, -0.12 * L, -h * 0.72), (0, -0.2 * L, -h * 0.68), (0, -0.3 * L, -h * 0.45)], rays, STILL, LEATHER, across=2)
    for s in (-1, 1):
        c.sheet([(s * w * 0.9, 0.16 * L, -h * 0.2), (s * (w + 0.1 * L), 0.07 * L, -h * 0.4), (s * (w + 0.15 * L), -0.04 * L, -h * 0.62)],
                [(s * w * 0.85, 0.08 * L, -h * 0.4), (s * (w + 0.05 * L), 0.0, -h * 0.6), (s * (w + 0.12 * L), -0.07 * L, -h * 0.68)],
                rays, STILL, LEATHER, across=2)


def fish_eyes(c, L, h, w, y=0.33, iris=rgb(196, 172, 110)):
    for s in (-1, 1):
        x = s * w * 0.78
        c.orb((x, y * L, h * 0.18), (w * 0.24, h * 0.17, h * 0.17), iris)
        c.orb((x + s * w * 0.2, y * L + h * 0.02, h * 0.18), (w * 0.12, h * 0.09, h * 0.09), EYE)


@animal
def fish_blue(c):
    def col(p, n):
        base = countershade(rgb(34, 82, 134), rgb(198, 214, 218), p, n, 0.05, 0.45, 30)
        base = lerp(base, rgb(88, 170, 190), smooth01(0.02, 0.0, abs(p.z - 0.008)) * 0.7)
        return mottle(base, p, 0.1, 80)

    fish_body(c, 0.34, 0.062, 0.028, col, rgb(52, 92, 132))
    fish_eyes(c, 0.34, 0.062, 0.028)


@animal
def fish_clown(c):
    def col(p, n):
        orange = rgb(210, 98, 26)
        band = min(abs(p.y - 0.062), abs(p.y + 0.02) * 1.15, abs(p.y + 0.105) * 1.4)
        base = lerp(orange, rgb(232, 232, 224), smooth01(0.02, 0.013, band))
        base = lerp(base, BLACK, smooth01(0.008, 0.002, abs(band - 0.023)) * 0.85)
        return mottle(base, p, 0.08, 90)

    fish_body(c, 0.27, 0.068, 0.033, col, rgb(196, 92, 28), seg=18)
    fish_eyes(c, 0.27, 0.068, 0.033)


@animal
def fish_gold(c):
    def col(p, n):
        base = countershade(rgb(196, 144, 30), rgb(236, 212, 128), p, n, -0.1, 0.4, 30)
        base = lerp(base, rgb(70, 62, 36), smooth01(0.6, 0.9, math.sin(p.y * 110)) * smooth01(0.1, 0.7, n.z) * 0.5)
        return mottle(base, p, 0.1, 80)

    fish_body(c, 0.26, 0.082, 0.022, col, rgb(190, 130, 34))
    fish_eyes(c, 0.26, 0.082, 0.022)


@animal
def shark(c):
    back, belly = rgb(92, 104, 116), rgb(214, 218, 216)

    def col(p, n):
        base = countershade(back, belly, p, n, -0.18, 0.12, 4)
        if 0.36 < p.y < 0.62 and abs(n.z) < 0.55 and math.sin(p.y * 68) > 0.86:
            base = mul(base, 0.5)
        if p.y > 0.66 and -0.13 < p.z < -0.08 and n.z < -0.1:
            base = rgb(58, 34, 34)
        return mottle(base, p, 0.07, 12)

    ys = [-1.2, -1.02, -0.8, -0.5, -0.15, 0.2, 0.55, 0.82, 1.02, 1.17]
    rs = [(0.035, 0.05), (0.055, 0.07), (0.1, 0.12), (0.17, 0.21), (0.23, 0.28), (0.25, 0.29),
          (0.23, 0.25), (0.18, 0.18), (0.11, 0.1), (0.04, 0.035)]
    c.loft([(0, y, 0) for y in ys], rs, col, STILL, LEATHER, 22)
    fin = lambda u, v: mul(back, 0.86 + 0.1 * v)
    c.sheet([(0, 0.22, 0.25), (0, 0.02, 0.6), (0, -0.14, 0.72)], [(0, -0.3, 0.24), (0, -0.2, 0.42), (0, -0.17, 0.7)],
            fin, STILL, LEATHER, 0.05)
    c.sheet([(0, -0.66, 0.13), (0, -0.76, 0.24)], [(0, -0.84, 0.1), (0, -0.82, 0.2)], fin, STILL, LEATHER, 0.02, 2)
    c.sheet([(0, -1.14, 0.03), (0, -1.36, 0.36), (0, -1.6, 0.6)], [(0, -1.32, 0.0), (0, -1.44, 0.22), (0, -1.58, 0.56)],
            fin, STILL, LEATHER, 0.04)
    c.sheet([(0, -1.14, -0.03), (0, -1.3, -0.2), (0, -1.45, -0.32)], [(0, -1.32, 0.0), (0, -1.38, -0.12), (0, -1.43, -0.3)],
            fin, STILL, LEATHER, 0.03)
    for s in (-1, 1):
        c.sheet([(s * 0.2, 0.42, -0.14), (s * 0.55, 0.14, -0.25), (s * 0.84, -0.18, -0.36)],
                [(s * 0.2, 0.06, -0.16), (s * 0.48, -0.06, -0.24), (s * 0.82, -0.2, -0.36)], fin, STILL, LEATHER, 0.04)
        c.orb((s * 0.11, 0.94, 0.02), 0.022, EYE)


@animal
def whale(c):
    back, belly = rgb(54, 74, 98), rgb(176, 190, 196)

    def col(p, n):
        base = countershade(back, belly, p, n, -0.3, 0.18, 2.5)
        if n.z < -0.35 and p.y > -0.2:
            base = mul(base, 0.82 + 0.18 * smooth01(-0.4, 0.4, math.sin(math.atan2(p.x, -p.z) * 34)))
        base = lerp(base, rgb(206, 208, 196), smooth01(0.42, 0.6, noise.noise(p * 5.0)) * smooth01(1.3, 2.0, p.y))
        return mottle(base, p, 0.1, 3)

    ys = [-2.45, -2.1, -1.7, -1.1, -0.35, 0.45, 1.15, 1.75, 2.2, 2.52, 2.66]
    rs = [(0.11, 0.1), (0.2, 0.2), (0.38, 0.4), (0.7, 0.7), (0.98, 0.93), (1.06, 0.98), (1.0, 0.9),
          (0.86, 0.72), (0.65, 0.5), (0.38, 0.28), (0.12, 0.09)]
    c.loft([(0, y, 0) for y in ys], rs, col, STILL, LEATHER, 30)
    fin = lambda u, v: mul(back, 0.9 + 0.2 * v)
    for s in (-1, 1):
        c.sheet([(0, -2.36, 0.02), (s * 0.55, -2.62, 0.02), (s * 1.3, -3.08, 0.0)],
                [(0, -2.74, 0.02), (s * 0.5, -2.9, 0.02), (s * 1.26, -3.1, 0.0)], fin, STILL, LEATHER, 0.14)
        c.sheet([(s * 0.95, 1.05, -0.38), (s * 1.6, 0.6, -0.66), (s * 2.25, -0.1, -0.9)],
                [(s * 0.96, 0.42, -0.45), (s * 1.45, 0.14, -0.64), (s * 2.18, -0.22, -0.9)], fin, STILL, LEATHER, 0.12)
        c.orb((s * 0.82, 1.92, -0.12), 0.055, EYE)
    c.sheet([(0, -1.0, 0.72), (0, -1.28, 0.9), (0, -1.5, 0.86)], [(0, -1.5, 0.52), (0, -1.55, 0.62), (0, -1.55, 0.84)],
            fin, STILL, LEATHER, 0.05, 2)


@animal
def jellyfish(c):
    pale, pink, deep = rgb(206, 192, 224), rgb(182, 126, 170), rgb(120, 82, 140)
    seg = 36 if c.lod == 0 else 12
    profile = [(0.02, 0.215), (0.08, 0.205), (0.14, 0.17), (0.18, 0.12), (0.205, 0.06), (0.21, 0.01), (0.19, -0.005),
               (0.14, 0.02), (0.08, 0.06), (0.02, 0.08)]
    rows = []
    for i, (r, z) in enumerate(profile):
        row = []
        for k in range(seg):
            a = 2 * math.pi * k / seg
            edge = 1.0 + (0.045 * math.cos(a * 12) if 4 <= i <= 6 else 0.0)
            vein = smooth01(0.8, 1.0, math.cos(a * 16))
            col = lerp(pale, pink, smooth01(0.1, 0.2, r) + vein * 0.6)
            if i >= 6:
                col = deep
            row.append(c.vert((r * edge * math.cos(a), r * edge * math.sin(a), z), col, STILL, GLOSS))
        rows.append(row)
    c.grid(rows, True)
    for i in range(14 if c.lod == 0 else 6):
        a = 2 * math.pi * i / 14
        x, y = math.cos(a) * 0.185, math.sin(a) * 0.185
        c.horn([(x, y, 0.005), (x * 1.12, y * 1.12, -0.17), (x * 0.86, y * 0.86, -0.36), (x * 1.05, y * 1.05, -0.56),
                (x * 0.95, y * 0.95, -0.72)], [0.0065, 0.005, 0.004, 0.003, 0.001], lerp(pink, pale, 0.4), seg=4)
    for i in range(4):
        a = 2 * math.pi * i / 4 + 0.4
        x, y = math.cos(a) * 0.045, math.sin(a) * 0.045
        lead = [(x, y, 0.06), (x * 1.8, y * 1.8, -0.1), (x * 1.2, y * 1.2, -0.26), (x * 2.0, y * 2.0, -0.42)]
        trail = [(x * 0.2, y * 0.2, 0.06), (x * 0.7, y * 0.7, -0.11), (x * 0.5, y * 0.5, -0.27), (x * 1.7, y * 1.7, -0.43)]
        c.sheet(lead, trail, lambda u, v: lerp(pink, pale, u), STILL, GLOSS, across=2)


# =====================================================================  birds

def bird(c, L, span, body, head, wing_top, wing_tip, tail_col, beak, hooked, tris):
    def coat(co, n, part):
        col = body(co, n) if callable(body) else body
        if part in ("head", "neck"):
            col = lerp(col, head, smooth01(L * 0.22, L * 0.34, co.y))
        return mottle(col, co, 0.1, 26)

    c.limb([(0, -L * 0.42, 0.0), (0, -L * 0.2, -L * 0.015), (0, L * 0.06, -L * 0.01), (0, L * 0.26, L * 0.04)],
           [(L * 0.06, L * 0.045), (L * 0.135, L * 0.14), (L * 0.15, L * 0.155), (L * 0.09, L * 0.095)], part="body")
    c.limb([(0, L * 0.2, L * 0.04), (0, L * 0.4, L * 0.1)], [L * 0.09, L * 0.068], part="neck")
    c.ball((0, L * 0.45, L * 0.115), (L * 0.084, L * 0.1, L * 0.08), part="head")
    c.fuse(L / 46.0, tris, coat, FEATHER, 2)
    hinge = L * 0.12
    stations = [0.0, 0.14, 0.3, 0.46, 0.62]
    sweep = [(0.19, -0.2), (0.21, -0.22), (0.2, -0.22), (0.17, -0.2), (0.12, -0.19)]
    for s in (-1, 1):
        lead = [(s * (L * 0.1 + span * u), L * a, L * 0.04 + span * 0.05 * math.sin(u * 3.0)) for u, (a, _) in zip(stations, sweep)]
        trail = [(s * (L * 0.1 + span * u), L * (b - (0.035 if i % 2 else 0.0)), L * 0.025 + span * 0.04 * math.sin(u * 3.0))
                 for i, (u, (_, b)) in enumerate(zip(stations, sweep))]
        c.sheet(lead, trail, lambda u, v: mul(lerp(wing_top, mul(wing_top, 0.62), v), 0.9 + 0.2 * abs(math.sin(u * 23))),
                wing(hinge), FEATHER)
        x0 = L * 0.1 + span * 0.62
        for k in range(6):                                   # flight feathers spread at the tip
            a = L * (0.12 - 0.062 * k)
            end = (s * (x0 + span * (0.38 - 0.032 * k)), a - L * (0.02 + 0.052 * k), L * 0.035)
            c.sheet([(s * (x0 - 0.01), a, L * 0.038), (s * (x0 + span * 0.18), a - L * 0.012 * k, L * 0.036), end],
                    [(s * (x0 - 0.01), a - L * 0.065, L * 0.033), (s * (x0 + span * 0.18), a - L * (0.07 + 0.02 * k), L * 0.032), end],
                    lambda u, v: lerp(wing_top, wing_tip, u * 1.4), wing(hinge), FEATHER, across=2)
    for k in range(7):
        t = (k - 3) / 3.0
        end = (t * L * 0.22, -L * (0.74 - 0.05 * abs(t)), L * 0.005 - abs(t) * 0.004)
        c.sheet([(t * L * 0.02 - L * 0.028, -L * 0.34, L * 0.01), (end[0] - L * 0.04, end[1] + L * 0.04, end[2]), end],
                [(t * L * 0.02 + L * 0.028, -L * 0.34, L * 0.01), (end[0] + L * 0.04, end[1] + L * 0.04, end[2]), end],
                lambda u, v: tail_col, STILL, FEATHER, across=1)
    for s in (-1, 1):
        c.orb((s * L * 0.066, L * 0.505, L * 0.135), L * 0.019, rgb(206, 160, 40) if hooked else EYE)
        if hooked:
            c.orb((s * L * 0.08, L * 0.512, L * 0.136), L * 0.008, EYE)
    top = [(0, L * 0.52, L * 0.12), (0, L * 0.6, L * 0.115), (0, L * 0.655, L * 0.09)]
    if hooked:
        top.append((0, L * 0.665, L * 0.04))
    c.horn(top, [L * 0.04, L * 0.03, L * 0.018, L * 0.003][:len(top)], beak, seg=8)
    c.horn([(0, L * 0.52, L * 0.09), (0, L * 0.62, L * 0.078)], [L * 0.024, L * 0.006], mul(beak, 0.85), seg=6)


@animal
def seagull(c):
    bird(c, 0.45, 0.52, rgb(224, 224, 218), rgb(232, 230, 222), rgb(142, 152, 166), rgb(34, 34, 40),
         rgb(228, 228, 222), rgb(210, 156, 40), False, 1400)


@animal
def eagle(c):
    def body(co, n):
        return lerp(rgb(72, 48, 30), rgb(112, 78, 46), 0.4 + noise.noise(co * 22))

    bird(c, 0.72, 0.86, body, rgb(226, 220, 204), rgb(74, 50, 32), rgb(30, 22, 18), rgb(224, 218, 202),
         rgb(214, 158, 36), True, 2000)


# =====================================================================  insects

def flat_wing(c, centre, outline, colour, anim, rings=4, surf=GLOSS, droop=0.0):
    """A thin wing as a fan of rings from `centre` to the outline; colour(r, angle_index)."""
    centre = V(centre)
    pts = [V(p) for p in outline]
    if c.lod:
        rings = 1
    rows = []
    for i in range(rings + 1):
        r = i / rings
        row = []
        for k, p in enumerate(pts):
            q = centre.lerp(p, max(r, 0.02))
            q.z -= droop * r * r
            row.append(c.vert(q, colour(r, k), anim, surf))
        rows.append(row)
    c.grid(rows, True)


def outline_of(points, steps=4):
    """A smooth closed outline through a few points."""
    pts = [V(p) for p in points]
    n = len(pts)
    out = []
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for k in range(steps):
            t = k / steps
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
    return out


@animal
def butterfly(c):
    # the pale parts of the wings are tinted per insect by the game
    body = rgb(34, 28, 24)
    c.loft([(0, -0.06, 0), (0, -0.04, 0), (0, -0.01, 0), (0, 0.012, 0), (0, 0.03, 0.002), (0, 0.042, 0.002)],
           [0.003, 0.0085, 0.008, 0.006, 0.011, 0.008], body, STILL, FUR, 8)
    c.orb((0, 0.054, 0.004), 0.011, body, surf=FUR)
    for s in (-1, 1):
        c.orb((s * 0.009, 0.059, 0.008), 0.0055, EYE)
        c.horn([(s * 0.004, 0.062, 0.012), (s * 0.022, 0.09, 0.032), (s * 0.034, 0.112, 0.036)], [0.0012, 0.001, 0.0022], body, seg=4)

        def paint(r, k, s=s):
            vein = 1.0 if k % 5 == 0 else 0.0
            col = lerp((0.95, 0.93, 0.88), (0.72, 0.66, 0.58), smooth01(0.0, 0.5, 0.5 - r))
            col = lerp(col, rgb(30, 22, 18), max(smooth01(0.7, 0.84, r), vein * smooth01(0.2, 0.9, r) * 0.8))
            if 0.82 < r < 0.95 and k % 3 == 0:
                col = rgb(232, 226, 210)
            return col

        front = outline_of([(s * 0.008, 0.038, 0), (s * 0.075, 0.108, 0), (s * 0.155, 0.12, 0), (s * 0.15, 0.062, 0),
                            (s * 0.1, 0.012, 0), (s * 0.008, 0.008, 0)])
        flat_wing(c, (s * 0.01, 0.022, 0.001), front, paint, wing(0.008), 4)
        back = outline_of([(s * 0.008, 0.004, 0), (s * 0.085, -0.006, 0), (s * 0.108, -0.05, 0), (s * 0.07, -0.092, 0),
                           (s * 0.024, -0.075, 0), (s * 0.007, -0.02, 0)])
        flat_wing(c, (s * 0.01, -0.008, -0.001), back, paint, wing(0.008), 4)
        for i, y in enumerate((0.03, 0.018)):
            c.horn([(s * 0.006, y, -0.004), (s * 0.02, y + 0.012 - i * 0.03, -0.018), (s * 0.03, y + 0.022 - i * 0.05, -0.03)],
                   [0.0016, 0.0014, 0.001], body, seg=3)


def insect_legs(c, x, ys, colour, radius, spread, drop, hip):
    for s in (-1, 1):
        for i, y in enumerate(ys):
            c.horn([(s * x, y, hip), (s * (x + spread * 0.55), y * 1.5, hip + drop * 0.35),
                    (s * (x + spread), y * 2.0, hip - drop)], [radius, radius * 0.8, radius * 0.45], colour,
                   leg(((i + (s > 0)) % 2) * 0.5, hip), GLOSS, 4)


@animal
def bee(c):
    black, gold = rgb(34, 26, 18), rgb(204, 148, 28)
    stripes = lambda p, n: mottle(lerp(gold, black, smooth01(0.15, 0.5, math.sin(p.y * 155 + 1.0))), p, 0.2, 260)
    c.loft([(0, -0.062, -0.006), (0, -0.05, -0.004), (0, -0.032, -0.001), (0, -0.012, 0), (0, 0.004, 0)],
           [0.006, 0.022, 0.031, 0.026, 0.01], stripes, STILL, FUR, 14)
    c.orb((0, 0.022, 0.003), (0.024, 0.024, 0.022), lambda p: mottle(rgb(150, 110, 36), p, 0.35, 300), surf=FUR, sub=3)
    c.orb((0, 0.05, 0.001), (0.018, 0.015, 0.016), black, surf=FUR)
    for s in (-1, 1):
        c.orb((s * 0.014, 0.055, 0.003), (0.007, 0.009, 0.011), EYE)
        c.horn([(s * 0.006, 0.062, 0.01), (s * 0.016, 0.082, 0.018), (s * 0.022, 0.092, 0.006)], [0.0016, 0.0014, 0.001], black, seg=3)
        membrane = lambda r, k: lerp(rgb(184, 190, 196), rgb(92, 84, 70), 0.85 if k % 6 == 0 else r * 0.25)
        flat_wing(c, (s * 0.016, 0.016, 0.026), outline_of([(s * 0.012, 0.022, 0.024), (s * 0.055, 0.036, 0.046),
                  (s * 0.092, 0.014, 0.052), (s * 0.06, -0.008, 0.044), (s * 0.014, 0.004, 0.026)]), membrane, wing(0.012), 3)
    c.horn([(0, -0.062, -0.007), (0, -0.08, -0.012)], [0.004, 0.0006], black, seg=4)
    insect_legs(c, 0.012, (0.028, 0.012, -0.002), black, 0.0024, 0.03, 0.026, -0.008)


@animal
def dragonfly(c):
    teal, dark = rgb(36, 128, 124), rgb(20, 40, 44)
    rings = lambda p, n: lerp(teal, dark, smooth01(0.55, 0.9, math.sin(p.y * 190)) + smooth01(0.3, 0.8, n.z) * 0.2)
    count = 16 if c.lod == 0 else 6
    ys = [-0.165 + 0.175 * i / (count - 1) for i in range(count)]
    c.loft([(0, y, 0) for y in ys], [0.0052 + 0.0028 * smooth01(-0.03, 0.01, y) + 0.0012 * abs(math.sin(y * 190)) for y in ys],
           rings, STILL, GLOSS, 9)
    c.orb((0, 0.032, 0.003), (0.019, 0.028, 0.019), lambda p: mottle(rgb(62, 104, 74), p, 0.3, 200), sub=3)
    c.orb((0, 0.068, 0.002), (0.018, 0.014, 0.014), dark)
    for s in (-1, 1):
        c.orb((s * 0.015, 0.076, 0.008), 0.0135, rgb(92, 56, 40), sub=3)
        membrane = lambda r, k: lerp(rgb(186, 204, 208), rgb(46, 52, 52), 0.9 if k % 4 == 0 or r > 0.92 else 0.0)
        for y, sweep in ((0.042, 0.014), (0.012, -0.012)):
            flat_wing(c, (s * 0.07, y + sweep * 0.5, 0.02), outline_of([(s * 0.012, y + 0.006, 0.018),
                      (s * 0.07, y + sweep * 0.6 + 0.018, 0.022), (s * 0.155, y + sweep * 1.6 + 0.008, 0.022),
                      (s * 0.15, y + sweep * 1.6 - 0.012, 0.021), (s * 0.07, y + sweep * 0.5 - 0.016, 0.02),
                      (s * 0.012, y - 0.008, 0.018)], 4), membrane, wing(0.012), 3)
    insect_legs(c, 0.01, (0.05, 0.036, 0.022), dark, 0.002, 0.026, 0.028, -0.008)


@animal
def ladybug(c):
    red, black = rgb(168, 34, 22), rgb(24, 18, 16)
    spots = [(0.02, 0.012), (0.024, -0.021), (0.007, -0.036)]
    rings, seg = (12, 32) if c.lod == 0 else (4, 10)
    rows = []
    for i in range(rings + 1):
        a = i / rings * math.pi / 2
        row = []
        for k in range(seg):
            t = 2 * math.pi * k / seg
            r = math.cos(a)
            p = V((0.04 * r * math.cos(t), 0.048 * r * math.sin(t) - 0.004, 0.014 + 0.028 * math.sin(a)))
            col = red
            if any(V((abs(p.x) - x, p.y - y, 0)).length < 0.0085 for x, y in spots):
                col = black
            if abs(p.x) < 0.0022 or p.y > 0.028:
                col = black
            if p.y > 0.028 and abs(p.x) > 0.014 and p.y < 0.04:
                col = rgb(220, 214, 200)
            row.append(c.vert(p, col, STILL, GLOSS))
        rows.append(row)
    c.grid(rows, True)
    c.orb((0, -0.004, 0.015), (0.038, 0.046, 0.008), black)
    c.orb((0, 0.048, 0.018), (0.016, 0.014, 0.012), black)
    for s in (-1, 1):
        c.horn([(s * 0.006, 0.06, 0.022), (s * 0.016, 0.074, 0.028)], [0.0016, 0.0022], black, seg=3)
    insect_legs(c, 0.028, (0.022, 0.0, -0.022), black, 0.0042, 0.026, 0.014, 0.016)


@animal
def ant(c):
    red = lambda p: mottle(rgb(112, 46, 24), p, 0.25, 220)
    c.orb((0, -0.036, 0.029), (0.019, 0.029, 0.018), lambda p: mottle(rgb(58, 28, 18), p, 0.25, 200), sub=3)
    c.orb((0, -0.008, 0.026), (0.005, 0.007, 0.006), red)
    c.orb((0, 0.009, 0.028), (0.01, 0.018, 0.01), red)
    c.orb((0, 0.037, 0.031), (0.016, 0.017, 0.013), red, sub=3)
    for s in (-1, 1):
        c.orb((s * 0.0135, 0.042, 0.034), 0.0042, EYE)
        c.horn([(s * 0.006, 0.05, 0.035), (s * 0.02, 0.066, 0.052), (s * 0.04, 0.084, 0.034)], [0.0022, 0.0019, 0.0015], rgb(96, 40, 22), seg=4)
        c.horn([(s * 0.006, 0.052, 0.028), (s * 0.008, 0.064, 0.025), (s * 0.001, 0.069, 0.024)], [0.0028, 0.002, 0.0008], rgb(70, 30, 18), seg=4)
    insect_legs(c, 0.008, (0.018, 0.004, -0.01), rgb(92, 38, 20), 0.0032, 0.044, 0.024, 0.025)


# =====================================================================

HAS_FAR = ["butterfly", "bee", "dragonfly", "ladybug", "ant", "wolf", "fox", "tiger", "bear", "deer", "camel", "rabbit", "squirrel", "penguin", "turtle", "crab",
           "frog", "snake", "shark", "whale", "seagull", "eagle", "fish_blue", "fish_clown", "fish_gold", "jellyfish"]


def make(name, lod):
    random.seed(sum(map(ord, name)))
    c = Critter(lod)
    ALL[name](c)
    full = name + ("_far" if lod else "")
    ob = c.build(full)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(MODELS, full + ".glb"), export_format="GLB", use_selection=True,
        export_yup=True, export_materials="NONE", export_vertex_color="ACTIVE",
        export_animations=False, export_normals=True, export_texcoords=True)
    ob.data.calc_loop_triangles()
    print("MODEL %-18s %5d tris" % (full, len(ob.data.loop_triangles)))
    return ob


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(MODELS, exist_ok=True)
    os.makedirs(os.path.dirname(BLEND), exist_ok=True)
    wanted = sys.argv[1:] or list(ALL)
    kept = []
    for name in wanted:
        kept.append(make(name, 0))
        if name in HAS_FAR:
            bpy.data.objects.remove(make(name, 1))
    if not sys.argv[1:]:
        mat = bpy.data.materials.new("VertexColor")
        mat.use_nodes = True
        nt = mat.node_tree
        a = nt.nodes.new("ShaderNodeVertexColor")
        a.layer_name = "Col"
        nt.links.new(a.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
        for i, ob in enumerate(kept):
            ob.data.materials.append(mat)
            ob.location = ((i % 6) * 6.0, -(i // 6) * 6.0, 0)
        bpy.ops.wm.save_as_mainfile(filepath=BLEND, compress=True)
