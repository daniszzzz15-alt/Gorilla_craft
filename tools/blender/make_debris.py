"""Pebbles and the pieces things break into: rock shards, soil clods, logs and sticks.

    python3 make_debris.py          (needs the `bpy` module)

Writes GLBs into ../../models. Everything is centred on its own origin (the game moves them as
physical bodies). Rocks and clods are read by shaders/rock.gdshader, logs and sticks by
shaders/veg.gdshader, so the vertex layout is the one described in make_nature.py.
"""
import bpy, bmesh, math, os, random, sys
from mathutils import Vector as V

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_nature as nat
from make_nature import Mesh3, rock, rgb, mul, export, BARK, PLAIN

nat.MODELS = os.path.join(HERE, "..", "..", "models")

BARK_OAK = rgb(112, 86, 62)
WOOD_LIGHT = rgb(196, 160, 112)
WOOD_RING = rgb(150, 112, 72)


def tinted_rock(m, tint, **kw):
    start = len(m.c)
    rock(m, **kw)
    for i in range(start, len(m.c)):
        c = m.c[i]
        m.c[i] = (c[0] * tint[0], c[1] * tint[1], c[2] * tint[2])


def pebble(m, seed, flat):
    # smooth, rounded, a little different in colour from one to the next
    r = random.Random(seed)
    tint = (0.92 + r.random() * 0.12, 0.9 + r.random() * 0.1, 0.84 + r.random() * 0.12)
    tinted_rock(m, tint, centre=(0, 0, 0), radii=(0.052, 0.04 + 0.01 * r.random(), 0.04 * flat), sub=2, seed=seed,
                cuts=3, rough=0.22)


def shard(m, seed, size):
    # a broken-off lump: angular faces, darker inside
    tinted_rock(m, (0.95, 0.93, 0.9), centre=(0, 0, 0), radii=(0.17 * size, 0.13 * size, 0.11 * size), sub=2, seed=seed,
                cuts=12, rough=0.35)


def clod(m):
    tinted_rock(m, (0.5, 0.34, 0.24), centre=(0, 0, 0), radii=(0.085, 0.07, 0.06), sub=2, seed=21, cuts=4, rough=0.5)


def log(m):
    """Along Z (Y in the game), 1 m long, 0.25 m radius, with flat sawn ends showing the rings."""
    seg, rings = 14, 5
    rows = []
    for i in range(rings + 1):
        z = -0.5 + i / rings
        row = []
        for k in range(seg + 1):
            a = 2 * math.pi * (k % seg) / seg
            r = 0.25 * (1.0 + 0.07 * math.sin(a * 5 + z * 3.0) + 0.04 * math.sin(a * 9 - z * 5.0))
            if i in (0, rings):
                r *= 0.985
            p = V((math.cos(a) * r, math.sin(a) * r, z))
            n = V((math.cos(a), math.sin(a), 0.0))
            shade = 0.82 + 0.09 * math.sin(a * 3 + 1.0) + 0.1 * (i % 2)
            row.append(m.vert(p, n, mul(BARK_OAK, shade), (k / seg * 2.0, (z + 0.5) / 1.3), (0.0, BARK)))
        rows.append(row)
    for a, b in zip(rows, rows[1:]):
        for k in range(seg):
            m.quad(a[k], a[k + 1], b[k + 1], b[k])
    for sign in (-1, 1):
        z = 0.5 * sign
        centre = m.vert(V((0, 0, z)), V((0, 0, sign)), WOOD_RING, (0, 0), (0.0, PLAIN))
        ring_a, ring_b = [], []
        for k in range(seg + 1):
            a = 2 * math.pi * (k % seg) / seg
            for radius, store, col in ((0.2, ring_a, WOOD_LIGHT), (0.245, ring_b, WOOD_RING)):
                store.append(m.vert(V((math.cos(a) * radius, math.sin(a) * radius, z)), V((0, 0, sign)), col, (0, 0), (0.0, PLAIN)))
        for k in range(seg):
            m.tri(centre, ring_a[k], ring_a[k + 1])
            m.quad(ring_a[k], ring_b[k], ring_b[k + 1], ring_a[k + 1])


def stick(m):
    """A bent branch with a side twig, about 1 m long along Z."""
    main = [(0.0, 0.0, -0.5), (0.02, 0.0, -0.25), (-0.015, 0.02, 0.1), (0.03, 0.0, 0.5)]
    m.tube(main, [0.034, 0.03, 0.026, 0.012], 7, mul(BARK_OAK, 0.85), kind=BARK, rings=8)
    twig = [(-0.01, 0.01, 0.0), (0.12, 0.05, 0.14), (0.22, 0.07, 0.3)]
    m.tube(twig, [0.016, 0.013, 0.006], 5, mul(BARK_OAK, 0.8), kind=BARK, rings=4)


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for name, fn, args in (
        ("pebble_a", pebble, (3, 0.85)), ("pebble_b", pebble, (7, 0.7)), ("pebble_c", pebble, (12, 1.0)),
        ("shard_a", shard, (31, 1.0)), ("shard_b", shard, (47, 1.0)), ("shard_c", shard, (59, 1.0)),
        ("shard_soil", clod, ()), ("log", log, ()), ("stick", stick, ()),
    ):
        random.seed(sum(map(ord, name)))
        m = Mesh3()
        fn(m, *args)
        export(m, name)
    for ob, tris in nat.BUILT:
        print("DEBRIS %-12s %5d tris" % (ob.name, tris))
