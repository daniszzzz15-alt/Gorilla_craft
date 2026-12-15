"""Builds the trees, plants and rocks of Gorilla Planet in Blender.

    python3 make_nature.py          (needs the `bpy` module, or run inside Blender)

Writes GLBs into ../../models and a browsable ../../blender/nature.blend.

What each vertex carries (read by shaders/veg.gdshader and shaders/rock.gdshader):
    COLOR   tint and baked occlusion, display space
    UV      plants: bark tiling or a place in the foliage atlas
    UV2     plants: x = how much the wind moves it, y = kind (0 plain colour, 1 bark, 2 leaf card)
            rocks:  x = moss, y = snow
    NORMAL  custom: leaf cards are lit like the rounded crown they belong to, not like flat cards
"""
import bpy, bmesh, math, os, random
from mathutils import Vector as V, Matrix, noise

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.join(HERE, "..", "..", "models")
BLEND = os.path.join(HERE, "..", "..", "blender", "nature.blend")

PLAIN, BARK, LEAF = 0.0, 1.0, 2.0
UP = V((0, 0, 1))
GOLDEN = 2.39996323

# the same layout as ATLAS in make_textures.py
ATLAS = {"oak": (0, 0), "pine": (1, 0), "jungle": (2, 0), "palm": (3, 0),
         "bush": (0, 1), "snowpine": (1, 1), "fern": (2, 1), "weed": (3, 1),
         "poppy": (0, 2), "bellflower": (1, 2), "twig": (2, 2), "reed": (3, 2),
         "oakfar": (0, 3), "pinefar": (1, 3), "junglefar": (2, 3), "snowfar": (3, 3)}


def rgb(r, g, b):
    return (r / 255.0, g / 255.0, b / 255.0)


def mul(c, k):
    return (min(c[0] * k, 1.0), min(c[1] * k, 1.0), min(c[2] * k, 1.0))


def tile_uv(tile, u, v):
    """u, v in 0..1 inside the tile; v = 0 is the tip, v = 1 the stalk."""
    cx, cy = ATLAS[tile]
    pad = 0.006
    return (0.25 * (cx + pad + u * (1 - 2 * pad)), 0.25 * (cy + pad + v * (1 - 2 * pad)))


class Mesh3:
    def __init__(self):
        self.p, self.n, self.c, self.uv, self.uv2, self.f = [], [], [], [], [], []

    def vert(self, p, n, c, uv=(0.0, 0.0), uv2=(0.0, 0.0)):
        self.p.append(V(p))
        self.n.append(V(n).normalized())
        self.c.append(c)
        self.uv.append(uv)
        self.uv2.append(uv2)
        return len(self.p) - 1

    def tri(self, a, b, c):
        face = (self.p[b] - self.p[a]).cross(self.p[c] - self.p[a])
        if face.length < 1e-10:
            return
        if face.dot(self.n[a] + self.n[b] + self.n[c]) < 0:
            b, c = c, b
        self.f.append((a, b, c))

    def quad(self, a, b, c, d):
        self.tri(a, b, c)
        self.tri(a, c, d)

    # ------------------------------------------------------------ solid shapes

    def tube(self, pts, radii, seg, colour, kind=BARK, sway=0.0, shape=None, cap=True, rings=None):
        """Rings lofted along a path. colour and sway may be functions of the position;
        shape(angle, t) scales the radius (ribs, root flare)."""
        pts = [V(p) for p in pts]
        if rings:                                   # smooth the path (Catmull-Rom) into more rings
            fine, fr = [], []
            last = len(pts) - 1
            for i in range(rings + 1):
                s = i / rings * last
                k = min(int(s), last - 1)
                t = s - k
                p0, p1 = pts[max(k - 1, 0)], pts[k]
                p2, p3 = pts[k + 1], pts[min(k + 2, last)]
                fine.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                                   + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
                fr.append(radii[k] + (radii[k + 1] - radii[k]) * t)
            pts, radii = fine, fr
        around = max(1, round(2 * math.pi * radii[len(radii) // 3] / 0.7))
        length = 0.0
        side = None
        rows = []
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if side is None:
                side = d.orthogonal().normalized()
            side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            if i:
                length += (p - pts[i - 1]).length
            row = []
            for k in range(seg + 1):
                a = 2 * math.pi * (k % seg) / seg
                out = side * math.cos(a) + up * math.sin(a)
                r = radii[i] * (shape(a, i / (len(pts) - 1)) if shape else 1.0)
                q = p + out * r
                c = colour(q, a) if callable(colour) else colour
                s = sway(q) if callable(sway) else sway
                row.append(self.vert(q, out, c, (k / seg * around, length / 1.3), (s, kind)))
            rows.append(row)
        for a, b in zip(rows, rows[1:]):
            for k in range(seg):
                self.quad(a[k], a[k + 1], b[k + 1], b[k])
        if cap:
            p, q = pts[-1], pts[-2]
            d = (p - q).normalized()
            tip = p + d * radii[-1] * 0.8
            c = colour(tip, 0.0) if callable(colour) else colour
            s = sway(tip) if callable(sway) else sway
            t = self.vert(tip, d, c, (0.5, length / 1.3), (s, kind))
            for k in range(seg):
                self.tri(rows[-1][k], rows[-1][k + 1], t)

    def ball(self, centre, radius, colour, sub=2, squash=1.0):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
        bm.verts.ensure_lookup_table()
        ids = []
        for v in bm.verts:
            d = v.co.normalized()
            ids.append(self.vert(V(centre) + V((d.x, d.y, d.z * squash)) * radius, d, colour, (0, 0), (0.0, PLAIN)))
        for f in bm.faces:
            self.tri(*[ids[v.index] for v in f.verts])
        bm.free()

    # ------------------------------------------------------------ leaf cards

    def card(self, centre, right, up, w, h, tile, normal, colour, sway, fold=0.0):
        """A rectangle of foliage around `centre`. fold > 0 adds a centre line lifted like a midrib."""
        centre, right, up = V(centre), V(right).normalized(), V(up).normalized()
        face = right.cross(up).normalized()
        columns = (0.0, 0.5, 1.0) if fold else (0.0, 1.0)
        rows = []
        for v in (1.0, 0.0):
            row = []
            for u in columns:
                p = centre + right * ((u - 0.5) * w) + up * ((0.5 - v) * h)
                if fold:
                    p += face * (fold * w * (1.0 - abs(u - 0.5) * 2.0))
                n = normal(p) if callable(normal) else normal
                c = colour(p) if callable(colour) else colour
                row.append(self.vert(p, n, c, tile_uv(tile, u, v), (sway, LEAF)))
            rows.append(row)
        for k in range(len(columns) - 1):
            self.quad(rows[0][k], rows[0][k + 1], rows[1][k + 1], rows[1][k])

    def frond(self, path, widths, tile, normal, colour, sway, droop_edges=0.0, segments=6):
        """A long leaf along path(t), t = 0 at the stalk."""
        rows = []
        for i in range(segments + 1):
            t = i / segments
            p = path(t)
            d = (path(min(t + 0.04, 1.0)) - path(max(t - 0.04, 0.0))).normalized()
            side = d.cross(UP)
            if side.length < 0.05:
                side = d.cross(V((1, 0, 0)))
            side.normalize()
            w = widths(t)
            row = []
            for u in (0.0, 0.5, 1.0):
                q = p + side * ((u - 0.5) * w) - UP * (droop_edges * w * abs(u - 0.5) * 2.0)
                n = normal(q) if callable(normal) else normal
                c = colour(q) if callable(colour) else colour
                row.append(self.vert(q, n, c, tile_uv(tile, u, 1.0 - t), (sway * (0.25 + 0.75 * t), LEAF)))
            rows.append(row)
        for a, b in zip(rows, rows[1:]):
            for k in range(2):
                self.quad(a[k], a[k + 1], b[k + 1], b[k])

    # ------------------------------------------------------------ into Blender

    def build(self, name):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(p) for p in self.p], [], self.f)
        me.update()
        me.uv_layers.new(name="UVMap")
        me.uv_layers.new(name="UV2")
        for layer, data in (("UVMap", self.uv), ("UV2", self.uv2)):
            values = []
            for loop in me.loops:
                u, v = data[loop.vertex_index]
                values += [u, 1.0 - v]              # glTF flips v on the way out
            me.uv_layers[layer].uv.foreach_set("vector", values)
        col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        col.data.foreach_set("color", [x for c in self.c for x in (c[0], c[1], c[2], 1.0)])
        me.color_attributes.active_color_index = 0
        me.color_attributes.render_color_index = 0
        for p in me.polygons:
            p.use_smooth = True
        me.normals_split_custom_set_from_vertices([tuple(n) for n in self.n])
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


BUILT = []


def export(mesh, name):
    ob = mesh.build(name)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(MODELS, name + ".glb"), export_format="GLB", use_selection=True,
        export_yup=True, export_materials="NONE", export_vertex_color="ACTIVE",
        export_animations=False, export_normals=True, export_texcoords=True)
    BUILT.append((ob, len(mesh.f)))


def jitter(k=0.1):
    """A small random colour shift, the same for a whole card."""
    f = 1.0 - random.random() * k
    warm = (random.random() - 0.5) * k
    return (f + warm * 0.6, f, f - warm * 0.6)


def crown_light(centre, rh, rv, base, lift=0.35, floor=0.42):
    """normal and colour functions for leaf cards of a crown: rounded lighting, dark inside."""
    centre = V(centre)

    def normal(p):
        d = p - centre
        n = V((d.x / rh, d.y / rh, d.z / rv))
        if n.length < 0.05:
            n = UP.copy()
        return (n.normalized() + UP * lift).normalized()

    def colour(p):
        d = p - centre
        k = min(math.sqrt((d.x / rh) ** 2 + (d.y / rh) ** 2 + (d.z / rv) ** 2), 1.0)
        ao = floor + (1.0 - floor) * k
        ao *= 0.8 + 0.2 * max(0.0, min(1.0, d.z / rv + 0.6))
        return (min(base[0] * ao, 1.0), min(base[1] * ao, 1.0), min(base[2] * ao, 1.0))

    return normal, colour


def cluster(m, centre, radius, count, size, tile, crown, tint=0.14, flat=0.75):
    """A ball of leaf cards facing all ways, mostly outwards from the crown."""
    centre = V(centre)
    mid, rh, rv = crown
    for _ in range(count):
        offset = V((random.gauss(0, 1), random.gauss(0, 1), random.gauss(0, 1) * flat)).normalized()
        p = centre + offset * radius * random.random() ** 0.5
        outward = (p - V(mid)).normalized()
        face = (outward + V((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-0.4, 1.0))) * 0.8).normalized()
        right = face.orthogonal().normalized()
        right.rotate(Matrix.Rotation(random.uniform(0, 6.283), 3, face))
        up = face.cross(right)
        base = jitter(tint)
        normal, colour = crown_light(mid, rh, rv, base)
        s = size * random.uniform(0.8, 1.2)
        m.card(p, right, up, s, s, tile, normal, colour, 1.0, fold=0.1)


BARK_OAK, BARK_PINE, BARK_JUNGLE = rgb(176, 148, 122), rgb(156, 118, 94), rgb(168, 154, 128)


def bark_colour(base, top, floor=-0.3):
    """Darker near the ground and up inside the crown."""
    def fn(q, a):
        k = 0.62 + 0.38 * max(0.0, min(1.0, (q.z - floor) / 1.2))
        if q.z > top:
            k *= 0.78
        return mul(base, k)
    return fn


def bend(start, direction, length, lift, wiggle=0.12):
    """Points of a branch that starts outwards and turns upwards."""
    start, direction = V(start), V(direction).normalized()
    side = direction.cross(UP).normalized()
    pts = []
    for i in range(4):
        t = i / 3.0
        p = start + direction * length * t + UP * lift * t * t
        p += side * math.sin(t * 3.0 + start.z * 7.0) * wiggle * t
        pts.append(p)
    return pts


# =====================================================================  trees

def oak(m, lod):
    crown = ((0.0, 0.0, 5.7), 3.1, 2.2)
    colour = bark_colour(BARK_OAK, 4.4)
    seg = (10, 6, 4)[lod]
    trunk = [(0, 0, -0.7), (0.0, 0.0, 0.25), (0.06, 0.03, 1.5), (-0.08, 0.06, 2.8), (0.0, -0.05, 3.9), (0.1, 0.0, 5.3)]
    flare = lambda a, t: 1.0 + max(0.0, 0.16 - t) * 3.2 * (0.55 + 0.45 * math.cos(a * 5.0))
    m.tube(trunk, [0.5, 0.42, 0.33, 0.29, 0.22, 0.1], seg, colour, shape=flare, rings=(14, 7, 4)[lod])
    tips = []
    for i in range(7):
        a = i * GOLDEN + 0.3
        z = 2.35 + i * 0.36
        reach = 2.7 - 0.18 * i + random.uniform(-0.25, 0.35)
        d = (math.cos(a), math.sin(a), 0.42 + i * 0.07)
        pts = bend((0.0, 0.0, z), d, reach, 0.85)
        if lod < 2:
            m.tube(pts, [0.17 - i * 0.008, 0.11, 0.075, 0.035], (7, 4)[lod], colour, sway=0.12, rings=(7, 3)[lod])
        tips.append(pts[-1])
        for k in (1, 2):
            a2 = a + (1.05 if k == 1 else -1.0) + random.uniform(-0.25, 0.25)
            sub = bend(pts[k], (math.cos(a2), math.sin(a2), 0.35 + random.random() * 0.4), reach * 0.45, 0.45, 0.07)
            if lod == 0:
                m.tube(sub, [0.07, 0.05, 0.035, 0.015], 5, colour, sway=0.25)
            tips.append(sub[-1])
    tips += [V((0.1, 0.0, 6.7)), V((-0.9, 0.5, 6.3)), V((0.9, -0.7, 6.0)), V((0.2, 1.0, 5.7)), V((-0.4, -1.0, 5.9))]
    if lod == 0:
        for t in tips:
            cluster(m, t, 0.72, 10, 0.98, "oak", crown)
    elif lod == 1:
        for t in tips:
            cluster(m, t, 0.5, 3, 1.65, "oakfar", crown)
    else:
        for t in tips[::2]:
            cluster(m, t, 0.35, 2, 2.3, "oakfar", crown)


def pine(m, lod, snow=False):
    tile = "snowpine" if snow else "pine"
    height = 9.6
    colour = bark_colour(BARK_PINE, 5.0)
    m.tube([(0, 0, -0.6), (0.0, 0.0, 0.3), (0.02, 0.01, 4.0), (0.0, 0.0, height - 0.3)],
           [0.42, 0.29, 0.17, 0.02], (9, 5, 4)[lod], colour, rings=(10, 5, 3)[lod])
    base = (0.93, 0.97, 0.98) if snow else (1.0, 1.0, 1.0)
    if lod == 2:
        normal_c = crown_light((0, 0, 4.5), 2.4, 5.0, base, 0.5, 0.6)
        for k in range(3):
            a = k * math.pi / 3
            m.card((0, 0, 5.45), (math.cos(a), math.sin(a), 0), UP, 4.9, 8.4, "snowfar" if snow else "pinefar",
                   normal_c[0], normal_c[1], 0.4)
        return
    whorls, spokes = (15, 6) if lod == 0 else (8, 5)
    for i in range(whorls):
        t = i / (whorls - 1)
        z = 1.55 + t * (height - 2.4)
        length = 2.45 * (1.0 - t) ** 0.8 + 0.6
        for k in range(spokes):
            a = 2 * math.pi * k / spokes + i * GOLDEN + random.uniform(-0.25, 0.25)
            droop = -0.42 + 0.55 * t + random.uniform(-0.08, 0.08)
            d = V((math.cos(a), math.sin(a), droop)).normalized()
            right = d.cross(UP).normalized()
            start = V((0, 0, z + random.uniform(-0.18, 0.18)))
            ln = length * random.uniform(0.82, 1.14)
            tint = jitter(0.16)
            tint = (tint[0] * base[0], tint[1] * base[1], tint[2] * base[2])

            def normal(p):
                out = V((p.x, p.y, 0.0))
                return (out.normalized() * 0.8 + UP * (0.95 if snow else 0.65)).normalized()

            def shade(p, tint=tint, ln=ln):
                ao = 0.5 + 0.5 * min(math.hypot(p.x, p.y) / max(ln * 0.85, 0.1), 1.0)
                return (min(tint[0] * ao, 1.0), min(tint[1] * ao, 1.0), min(tint[2] * ao, 1.0))

            wide = ln * (0.74 if lod == 0 else 0.95)
            m.card(start + d * ln * 0.5, right, d, wide, ln * 1.02, tile, normal, shade, 0.6, fold=0.17)
    for k in range(3):
        a = k * math.pi / 3 + 0.4
        normal_c = crown_light((0, 0, height - 1.3), 0.8, 1.6, base, 0.5, 0.7)
        m.card((0, 0, height - 0.55), (math.cos(a), math.sin(a), 0), UP, 0.95, 1.7, tile, normal_c[0], normal_c[1], 0.6)


def palm(m, lod):
    trunk = [(0, 0, -0.6), (0.16, 0.0, 1.3), (0.45, 0.02, 3.0), (0.9, 0.0, 4.6), (1.4, 0.0, 5.9)]
    ring = lambda q, a: mul(rgb(178, 150, 118), (0.72 + 0.28 * ((q.z * 4.2) % 1.0)) * (0.7 + 0.3 * min(1.0, q.z + 0.3)))
    bumps = lambda a, t: 1.0 + 0.1 * ((t * 24.0) % 1.0) + max(0.0, 0.1 - t) * 2.5
    m.tube(trunk, [0.27, 0.2, 0.17, 0.15, 0.13], (10, 6, 4)[lod], ring, shape=bumps, rings=(48, 8, 4)[lod], cap=False)
    top = V((1.42, 0.0, 5.95))
    count = (13, 9, 6)[lod]
    for i in range(count):
        a = 2 * math.pi * i / count + random.uniform(-0.2, 0.2)
        d = V((math.cos(a), math.sin(a), 0))
        rise = 1.5 - 2.3 * ((i * 0.618) % 1.0) * 0.55 + random.uniform(-0.15, 0.15)
        length = random.uniform(2.7, 3.4)
        path = lambda t, d=d, rise=rise, length=length: top + d * length * t + UP * (rise * t - 1.9 * t * t)
        normal_c = crown_light(top - UP * 0.6, 2.8, 1.6, jitter(0.2), 0.55, 0.55)
        m.frond(path, lambda t: 1.25 * (1.0 - 0.25 * t), "palm", normal_c[0], normal_c[1], 1.0, 0.2,
                (8, 4, 3)[lod])
    if lod < 2:
        m.ball(top + V((0, 0, -0.05)), 0.24, rgb(96, 90, 48), 2)
        for a in (0.5, 2.5, 4.4, 5.6):
            m.ball(top + V((math.cos(a) * 0.23, math.sin(a) * 0.23, -0.3)), 0.17, rgb(108, 82, 44), 2 - lod, 1.2)


def jungle(m, lod):
    crown = ((0.0, 0.0, 10.4), 4.6, 2.0)
    colour = bark_colour(BARK_JUNGLE, 8.6)
    trunk = [(0, 0, -0.8), (0.0, 0.0, 0.4), (0.18, 0.08, 3.0), (0.05, -0.05, 6.0), (-0.1, 0.0, 9.0)]
    ribs = lambda a, t: 1.0 + max(0.0, 0.34 - t) * 3.4 * max(0.0, math.cos(a * 5.0)) ** 6
    m.tube(trunk, [0.66, 0.52, 0.4, 0.33, 0.2], (30, 8, 4)[lod], colour, shape=ribs, rings=(18, 6, 4)[lod])
    tips = []
    for i in range(6):
        a = i * GOLDEN + 1.0
        z = 6.9 + i * 0.36
        d = (math.cos(a), math.sin(a), 0.3 + 0.08 * i)
        reach = 3.6 - i * 0.2 + random.uniform(-0.3, 0.3)
        pts = bend((0, 0, z), d, reach, 1.5, 0.2)
        if lod < 2:
            m.tube(pts, [0.24, 0.16, 0.1, 0.05], (8, 4)[lod], colour, sway=0.1, rings=(7, 3)[lod])
        tips.append(pts[-1])
        for k in (1, 2):
            a2 = a + (1.1 if k == 1 else -1.1)
            sub = bend(pts[k], (math.cos(a2), math.sin(a2), 0.45), reach * 0.45, 0.6, 0.08)
            if lod == 0:
                m.tube(sub, [0.09, 0.06, 0.045, 0.02], 5, colour, sway=0.2)
            tips.append(sub[-1])
        if lod == 0 and i % 2 == 0:             # a hanging liana
            x = pts[2]
            vine = [x, x + V((0.1, 0.05, -1.8)), x + V((-0.08, 0.1, -3.6)), x + V((0.05, 0.0, -5.3))]
            green = rgb(74, 84, 40)
            m.tube(vine, [0.035, 0.03, 0.028, 0.018], 4, green, PLAIN, lambda q, z0=x.z: (z0 - q.z) * 0.22, rings=10)
            normal_c = crown_light((x.x, x.y, x.z - 2.6), 0.6, 3.0, jitter(0.1), 0.3, 0.7)
            for k in range(16):                 # small leaves alternate along the vine
                t = (k + 0.5) / 16 * 3.0
                seg = min(int(t), 2)
                on = vine[seg].lerp(vine[seg + 1], t - seg)
                a3 = k * 2.4 + random.uniform(-0.4, 0.4)
                out = V((math.cos(a3), math.sin(a3), 0.0))
                m.card(on + out * 0.14 + V((0, 0, -0.04)), (out.x, out.y, -0.25), (0.2, -0.2, 1),
                       random.uniform(0.22, 0.32), random.uniform(0.28, 0.4), "jungle", normal_c[0], normal_c[1], 1.3)
    tips += [V((0, 0, 11.0)), V((1.6, 1.0, 10.8)), V((-1.5, -0.9, 10.7)), V((0.4, -1.8, 10.3)), V((-0.8, 1.7, 10.5))]
    if lod == 0:
        for t in tips:
            cluster(m, t, 1.0, 8, 1.55, "jungle", crown, flat=0.45)
    elif lod == 1:
        for t in tips:
            cluster(m, t, 0.7, 3, 2.3, "junglefar", crown, flat=0.45)
    else:
        for t in tips[::2]:
            cluster(m, t, 0.5, 2, 3.2, "junglefar", crown, flat=0.4)
    if lod == 0:
        for k in range(6):                      # moss and epiphytes on the trunk
            a = k * GOLDEN
            z = 1.0 + k * 0.85
            normal_c = crown_light((0, 0, z), 0.7, 0.7, jitter(0.2), 0.4, 0.75)
            out = V((math.cos(a), math.sin(a), 0))
            m.card(out * 0.55 + UP * z, out.cross(UP), UP * 0.8 + out * 0.5, 0.6, 0.6, "bush",
                   normal_c[0], normal_c[1], 0.5, fold=0.2)


# =====================================================================  small plants

def bush(m, far=False):
    crown = ((0.0, 0.0, 0.3), 0.85, 0.68)
    if far:
        for c, r, n in (((0, 0, 0.45), 0.4, 9), ((0.4, 0.1, 0.28), 0.28, 4), ((-0.35, -0.2, 0.28), 0.28, 4)):
            cluster(m, c, r, n, 0.62, "bush", crown)
        return
    for a in range(6):
        d = V((math.cos(a * 1.05), math.sin(a * 1.05), 0))
        m.tube([(0, 0, -0.1), d * 0.18 + UP * 0.28, d * 0.45 + UP * 0.55], [0.045, 0.025, 0.008], 4,
               mul(BARK_OAK, 0.75), sway=0.2)
    for c, r, n in (((0, 0, 0.5), 0.45, 34), ((0.45, 0.15, 0.3), 0.3, 16), ((-0.4, -0.2, 0.3), 0.32, 16),
                    ((0.0, 0.42, 0.28), 0.28, 12), ((0.1, -0.45, 0.28), 0.28, 12)):
        cluster(m, c, r, n, 0.36, "bush", crown)


def fern(m):
    for i in range(10):
        a = i * GOLDEN
        d = V((math.cos(a), math.sin(a), 0))
        length = random.uniform(0.62, 0.98)
        rise = random.uniform(0.75, 1.3)
        path = lambda t, d=d, length=length, rise=rise: d * length * t + UP * (rise * t - 0.95 * t * t - 0.02)
        normal_c = crown_light((0, 0, -0.1), 1.0, 0.7, jitter(0.2), 0.5, 0.5)
        m.frond(path, lambda t: 0.44 * (1.0 - 0.3 * t), "fern", normal_c[0], normal_c[1], 0.7, -0.12, 5)


def dead_bush(m):
    normal_c = crown_light((0, 0, 0.2), 0.7, 0.7, rgb(216, 196, 164), 0.4, 0.7)
    for k in range(5):
        a = k * math.pi / 5
        m.card((0, 0, 0.36), (math.cos(a), math.sin(a), 0), (random.uniform(-0.15, 0.15), random.uniform(-0.15, 0.15), 1),
               0.85, 0.78, "twig", normal_c[0], normal_c[1], 0.3)


def cactus(m, lod=0):
    seg, rings = (36, 14) if lod == 0 else (12, 5)
    ribs = (lambda a, t: 1.0 + 0.11 * abs(math.sin(a * 6.0)) ** 0.6) if lod == 0 else None
    green = rgb(84, 112, 66)

    def colour(q, a):
        ridge = abs(math.sin(a * 6.0))
        k = 0.74 + 0.34 * ridge
        if lod == 0 and ridge > 0.96 and (q.z * 9.0) % 1.0 < 0.3:
            return rgb(196, 186, 146)                  # tufts of spines
        return mul(green, k * (0.8 + 0.2 * min(1.0, q.z)))

    m.tube([(0, 0, -0.4), (0, 0, 0.4), (0.02, 0, 1.6), (0, 0, 2.55), (0, 0, 2.85)],
           [0.24, 0.27, 0.27, 0.23, 0.1], seg, colour, PLAIN, shape=ribs, rings=rings)
    m.tube([(0.14, 0, 1.15), (0.6, 0, 1.22), (0.7, 0, 1.6), (0.71, 0, 2.05), (0.71, 0, 2.2)],
           [0.14, 0.15, 0.15, 0.13, 0.06], seg, colour, PLAIN, shape=ribs, rings=rings)
    m.tube([(-0.14, 0, 0.75), (-0.55, 0, 0.82), (-0.64, 0, 1.15), (-0.65, 0, 1.55), (-0.65, 0, 1.68)],
           [0.12, 0.13, 0.13, 0.11, 0.05], seg, colour, PLAIN, shape=ribs, rings=rings)
    if lod == 0:
        for p in ((0, 0, 2.93), (0.71, 0, 2.26)):
            for k in range(7):
                a = k * 0.9
                m.ball(V(p) + V((math.cos(a) * 0.05, math.sin(a) * 0.05, 0)), 0.035, rgb(214, 190, 176), 1, 0.7)
            m.ball(V(p) + UP * 0.025, 0.03, rgb(216, 170, 60), 1)


def seaweed(m):
    for k in range(7):
        a = k * GOLDEN
        r = 0.04 + 0.035 * k
        base = V((math.cos(a) * r, math.sin(a) * r, -0.05))
        h = random.uniform(0.8, 1.7)
        lean = V((random.uniform(-0.2, 0.2), random.uniform(-0.2, 0.2), 0))
        path = lambda t, base=base, h=h, lean=lean, k=k: (base + UP * h * t + lean * t * t
                                                          + V((math.sin(t * 7.0 + k) * 0.07 * t, 0, 0)))
        normal_c = crown_light((0, 0, -0.5), 1.0, 2.0, jitter(0.2), 0.4, 0.75)
        m.frond(path, lambda t: 0.24 * (1.0 - 0.4 * t), "weed", normal_c[0], normal_c[1], 1.6, 0.0, 6)


def flower(m, tile):
    for k in range(5):
        o = V((random.uniform(-0.2, 0.2), random.uniform(-0.2, 0.2), -0.02))
        h = random.uniform(0.18, 0.34)
        lean = V((random.uniform(-0.05, 0.05), random.uniform(-0.05, 0.05), 0))
        top = o + UP * h + lean
        m.tube([o, o + UP * h * 0.6 + lean * 0.3, top], [0.008, 0.006, 0.005], 3, rgb(82, 108, 46), PLAIN,
               lambda q: q.z * 0.7, cap=False)
        a = random.uniform(0, 6.28)
        right = V((math.cos(a), math.sin(a), random.uniform(-0.25, 0.25))).normalized()
        forward = UP.cross(right).normalized() + UP * random.uniform(-0.3, 0.3)
        size = random.uniform(0.09, 0.13)
        m.card(top, right, forward, size, size, tile, UP, (1.0, 1.0, 1.0), h * 0.7)
        for j in range(2):                                         # leaves at the foot
            a2 = random.uniform(0, 6.28)
            d = V((math.cos(a2), math.sin(a2), 0.5)).normalized()
            m.card(o + d * 0.06, d.cross(UP), d, 0.07, 0.14, "reed", UP, (0.9, 1.0, 0.9), 0.1)


def reeds(m):
    normal_c = crown_light((0, 0, -0.3), 0.8, 1.6, (1.0, 1.0, 1.0), 0.6, 0.6)
    for k in range(6):
        a = k * GOLDEN
        o = V((math.cos(a) * 0.09 * k ** 0.5, math.sin(a) * 0.09 * k ** 0.5, 0))
        h = random.uniform(0.7, 1.15)
        m.card(o + UP * (h * 0.5 - 0.03), (math.cos(a + 1.2), math.sin(a + 1.2), 0),
               (random.uniform(-0.1, 0.1), random.uniform(-0.1, 0.1), 1), h * 0.6, h, "reed",
               normal_c[0], normal_c[1], 0.5)


def mushroom(m):
    for ox, oy, s in ((0, 0, 1.0), (0.19, 0.09, 0.62), (-0.12, 0.16, 0.45)):
        o = V((ox, oy, 0))
        m.tube([o - UP * 0.05, o + UP * 0.09 * s, o + UP * 0.19 * s], [0.042 * s, 0.031 * s, 0.028 * s], 10,
               lambda q, a: mul(rgb(218, 204, 176), 0.6 + min(q.z * 3.0, 0.4)), PLAIN)
        seg = 18
        profile = [(0.02, 0.165, 0.55), (0.09, 0.158, 0.7), (0.155, 0.188, 0.92), (0.12, 0.228, 1.0), (0.06, 0.256, 1.05)]
        rows = []
        for i, (r, z, k) in enumerate(profile):
            base = rgb(206, 192, 160) if i < 2 else rgb(148, 76, 44)
            row = []
            for j in range(seg):
                a = 2 * math.pi * j / seg
                n = V((math.cos(a) * r, math.sin(a) * r, (z - 0.19) * 2.2)).normalized()
                row.append(m.vert(o + V((math.cos(a) * r * s, math.sin(a) * r * s, z * s)), n, mul(base, k), (0, 0), (0, PLAIN)))
            rows.append(row)
        for a, b in zip(rows, rows[1:]):
            for j in range(seg):
                m.quad(a[j], a[(j + 1) % seg], b[(j + 1) % seg], b[j])
        tip = m.vert(o + UP * 0.265 * s, UP, rgb(160, 90, 52), (0, 0), (0, PLAIN))
        for j in range(seg):
            m.tri(rows[-1][j], rows[-1][(j + 1) % seg], tip)


def coral(m, base, tip):
    def branch(p, d, length, r, depth):
        mid = p + d * length * 0.55 + V((random.uniform(-0.04, 0.04), random.uniform(-0.04, 0.04), 0.02))
        q = p + d * length
        m.tube([p, mid, q], [r, r * 0.85, r * 0.72], 5, lambda x, a: mul(base if x.z < 0.45 else tip, 0.6 + min(x.z, 0.45)),
               PLAIN, lambda x: x.z * 0.12, rings=3, cap=True)
        if depth:
            for _ in range(3):
                nd = (d + V((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(0.1, 0.7)))).normalized()
                branch(q, nd, length * 0.74, r * 0.68, depth - 1)
    for k in range(3):
        a = k * 2.1
        branch(V((math.cos(a) * 0.12, math.sin(a) * 0.12, -0.1)), V((math.cos(a) * 0.3, math.sin(a) * 0.3, 1)).normalized(),
               0.28 + 0.06 * k, 0.07, 2)


def grass_clump(m, far=False):
    """Opaque blades; UV2.x is the height along a blade, so the shader can bend the tips."""
    blades = 5 if far else 14
    for i in range(blades):
        a = i * GOLDEN
        r = 0.035 + 0.23 * math.sqrt((i + 0.5) / blades)
        base = V((math.cos(a) * r, math.sin(a) * r, -0.02))
        h = random.uniform(0.10, 0.27)
        out = V((math.cos(a + random.uniform(-0.8, 0.8)), math.sin(a + random.uniform(-0.8, 0.8)), 0))
        lean = out * random.uniform(0.03, 0.12)
        side = out.cross(UP).normalized() * (0.03 if far else random.uniform(0.012, 0.021))
        low = (0.5, 0.52, 0.45)
        mid = (0.78, 0.8, 0.68)
        top = (1.0, 0.98, 0.72) if i % 4 else (1.0, 0.9, 0.62)
        normal = (UP * 1.6 + out * 0.5).normalized()
        bl = m.vert(base - side, normal, low, (0, 0), (0.0, PLAIN))
        br = m.vert(base + side, normal, low, (0, 0), (0.0, PLAIN))
        tip = m.vert(base + UP * h + lean, normal, top, (0, 0), (1.0, PLAIN))
        if far:
            m.tri(bl, br, tip)
        else:
            centre = base + UP * h * 0.6 + lean * 0.4
            ml = m.vert(centre - side * 0.7, normal, mid, (0, 0), (0.6, PLAIN))
            mr = m.vert(centre + side * 0.7, normal, mid, (0, 0), (0.6, PLAIN))
            m.quad(bl, br, mr, ml)
            m.tri(ml, mr, tip)


# =====================================================================  rocks

def fbm(p, octaves=4):
    total, amp, f = 0.0, 0.5, 1.0
    for _ in range(octaves):
        total += noise.noise(p * f) * amp
        amp *= 0.5
        f *= 2.1
    return total


def rock(m, centre, radii, sub, seed, moss=0.0, snow=0.0, cuts=9, rough=0.55):
    rng = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    planes = []
    for _ in range(cuts):
        n = V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 0.8))).normalized()
        planes.append((n, rng.uniform(0.62, 0.9)))
    off = V((seed * 3.1, seed * 1.7, seed * 5.3))
    for v in bm.verts:
        d = v.co.normalized()
        p = d * (1.0 + rough * fbm(d * 1.4 + off))
        for n, limit in planes:                  # flat broken faces
            over = p.dot(n) - limit
            if over > 0:
                p -= n * over * 0.92
        p *= 1.0 + 0.12 * fbm(p * 4.0 + off) + 0.04 * fbm(p * 11.0 + off, 2)
        p = V((p.x * radii[0], p.y * radii[1], p.z * radii[2]))
        if p.z < -radii[2] * 0.45:
            p.z = -radii[2] * 0.45 + (p.z + radii[2] * 0.45) * 0.25
        v.co = p + V(centre)
    bm.normal_update()
    bm.faces.ensure_lookup_table()
    made = {}
    for f in bm.faces:
        ids = []
        for v in f.verts:
            # smooth across gentle bends, keep broken edges sharp
            n = V((0, 0, 0))
            for g in v.link_faces:
                if g.normal.dot(f.normal) > 0.72:
                    n += g.normal * g.calc_area()
            n.normalize()
            key = (v.index, round(n.x, 2), round(n.y, 2), round(n.z, 2))
            if key not in made:
                h = (v.co.z - centre[2]) / radii[2]
                ao = 0.55 + 0.45 * max(0.0, min(1.0, h * 0.9 + 0.55))
                cavity = 1.0 + 0.5 * min(0.0, (v.co - V(centre)).normalized().dot(n) - 0.8)
                k = max(0.3, ao * cavity)
                made[key] = m.vert(v.co, n, (k, k, k), (0, 0), (moss, snow))
            ids.append(made[key])
        m.tri(*ids)
    bm.free()


def boulder(m, lod):
    rock(m, (0, 0, 0.85), (1.55, 1.3, 1.4), 5 if lod == 0 else 2, 11, moss=0.8)


def rock_a(m, lod=0):
    rock(m, (0, 0, 0.24), (0.66, 0.54, 0.5), 4 if lod == 0 else 2, 3, moss=0.35)


def rock_b(m, lod=0):
    rock(m, (0, 0, 0.13), (0.8, 0.6, 0.34), 4 if lod == 0 else 2, 8, moss=0.75)
    rock(m, (0.66, 0.34, 0.08), (0.3, 0.32, 0.24), 3 if lod == 0 else 1, 2, moss=0.3)
    if lod == 0:
        rock(m, (-0.55, -0.42, 0.04), (0.17, 0.16, 0.13), 2, 5)


def rock_snow(m, lod=0):
    rock(m, (0, 0, 0.3), (0.84, 0.68, 0.58), 4 if lod == 0 else 2, 5, snow=1.0)


# =====================================================================

def make(name, fn, *args):
    random.seed(sum(map(ord, name.replace("_mid", "").replace("_far", ""))))
    m = Mesh3()
    fn(m, *args)
    export(m, name)


def library():
    x = 0.0
    for ob, _ in BUILT:
        if ob.name.endswith(("_mid", "_far")) and ob.name != "grass_clump_far":
            bpy.data.objects.remove(ob)
            continue
        w = max(ob.dimensions.x, ob.dimensions.y)
        ob.location = (x + w / 2, 0, 0)
        x += w + 0.8
    bpy.ops.wm.save_as_mainfile(filepath=BLEND, compress=True)


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(MODELS, exist_ok=True)
    os.makedirs(os.path.dirname(BLEND), exist_ok=True)
    for lod, suffix in enumerate(("", "_mid", "_far")):
        make("tree_oak" + suffix, oak, lod)
        make("tree_pine" + suffix, pine, lod)
        make("tree_snow" + suffix, pine, lod, True)
        make("tree_palm" + suffix, palm, lod)
        make("tree_jungle" + suffix, jungle, lod)
    make("boulder", boulder, 0)
    make("boulder_far", boulder, 1)
    make("cactus", cactus, 0)
    make("cactus_far", cactus, 1)
    for lod, suffix in enumerate(("", "_far")):
        make("rock_a" + suffix, rock_a, lod)
        make("rock_b" + suffix, rock_b, lod)
        make("rock_snow" + suffix, rock_snow, lod)
    make("grass_clump", grass_clump)
    make("grass_clump_far", grass_clump, True)
    make("bush", bush)
    make("bush_far", bush, True)
    make("fern", fern)
    make("dead_bush", dead_bush)
    make("seaweed", seaweed)
    make("flower_red", flower, "poppy")
    make("flower_blue", flower, "bellflower")
    make("reeds", reeds)
    make("mushroom", mushroom)
    make("coral_pink", coral, rgb(168, 82, 98), rgb(226, 154, 160))
    make("coral_orange", coral, rgb(176, 102, 52), rgb(228, 178, 96))
    for ob, tris in BUILT:
        print("NATURE %-18s %6d tris" % (ob.name, tris))
    library()
