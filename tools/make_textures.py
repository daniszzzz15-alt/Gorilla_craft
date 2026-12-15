"""Paints every texture of Gorilla Planet from code (numpy + Pillow), so nothing is downloaded.

    python3 make_textures.py [name ...]     writes PNGs into ../textures

All tiling textures are periodic by construction (spectral noise, wrapped cell noise).
"""
import math, os, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "textures")


# ------------------------------------------------------------------ periodic noise

def fnoise(n, beta=2.0, seed=0, lo=1.0, hi=None, stretch=(1.0, 1.0)):
    """Fractal noise with a 1/f^beta spectrum, tileable, scaled to 0..1."""
    rng = np.random.default_rng(seed)
    fx = np.fft.fftfreq(n) * n * stretch[0]
    fy = np.fft.fftfreq(n) * n * stretch[1]
    f = np.sqrt(fx[None, :] ** 2 + fy[:, None] ** 2)
    amp = np.where(f >= lo, 1.0 / np.maximum(f, 1.0) ** (beta / 2.0 + 0.5), 0.0)
    if hi:
        amp = amp * np.exp(-(f / hi) ** 2)
    phase = rng.uniform(0, 2 * np.pi, (n, n))
    a = np.real(np.fft.ifft2(amp * np.exp(1j * phase)))
    a -= a.mean()
    a /= a.std() * 3.0 + 1e-9
    return np.clip(a + 0.5, 0.0, 1.0)


def cells(n, count, seed=0, warp=0.0):
    """Wrapped Worley noise: distance to the nearest and second nearest point, and the cell id."""
    rng = np.random.default_rng(seed)
    pts = rng.uniform(0, n, (count, 2))
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    if warp:
        xx = xx + (fnoise(n, 2.2, seed + 1) - 0.5) * warp
        yy = yy + (fnoise(n, 2.2, seed + 2) - 0.5) * warp
    f1 = np.full((n, n), 1e9, np.float32)
    f2 = np.full((n, n), 1e9, np.float32)
    ident = np.zeros((n, n), np.int32)
    for k, (px, py) in enumerate(pts):
        dx = np.abs(xx - px) % n
        dx = np.minimum(dx, n - dx)
        dy = np.abs(yy - py) % n
        dy = np.minimum(dy, n - dy)
        d = np.sqrt(dx * dx + dy * dy)
        nearer = d < f1
        f2 = np.where(nearer, f1, np.minimum(f2, d))
        ident = np.where(nearer, k, ident)
        f1 = np.where(nearer, d, f1)
    unit = n / math.sqrt(count)
    return f1 / unit, f2 / unit, ident


def normalise(a, mean=0.5, contrast=1.0):
    a = a.astype(np.float32)
    a = (a - a.mean()) / (a.std() + 1e-6)
    return np.clip(mean + a * 0.17 * contrast, 0.0, 1.0)


def save(name, arr, mode=None):
    os.makedirs(OUT, exist_ok=True)
    a = (np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(a, mode).save(os.path.join(OUT, name + ".png"), optimize=True)
    print("TEX", name, a.shape)


class Torus:
    """A canvas whose strokes wrap around the edges, drawn at 2x and reduced for smooth lines."""

    def __init__(self, n, fill, mode="L"):
        self.n = n * 2
        self.img = Image.new(mode, (self.n, self.n), fill)
        self.d = ImageDraw.Draw(self.img)

    def _wraps(self, pts):
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        ox = [0] + ([self.n] if min(xs) < 0 else []) + ([-self.n] if max(xs) >= self.n else [])
        oy = [0] + ([self.n] if min(ys) < 0 else []) + ([-self.n] if max(ys) >= self.n else [])
        for dx in ox:
            for dy in oy:
                yield [(x + dx, y + dy) for x, y in pts]

    def polygon(self, pts, fill):
        for p in self._wraps(pts):
            self.d.polygon(p, fill=fill)

    def line(self, pts, fill, width):
        for p in self._wraps(pts):
            self.d.line(p, fill=fill, width=width)

    def array(self):
        return np.asarray(self.img.resize((self.n // 2, self.n // 2), Image.LANCZOS)).astype(np.float32) / 255.0


def leaf_outline(x, y, angle, length, width, tip=1.0, steps=7):
    ca, sa = math.cos(angle), math.sin(angle)
    left, right = [], []
    for i in range(steps + 1):
        t = i / steps
        w = math.sin(math.pi * min(t ** 0.8, 1.0)) ** 0.9 * width * 0.5 * (1.0 - 0.25 * t * tip)
        px, py = x + ca * length * t, y + sa * length * t
        left.append((px - sa * w, py + ca * w))
        right.append((px + sa * w, py - ca * w))
    return left + right[::-1]


# ------------------------------------------------------------------ ground

def grass_detail(n=1024, seed=10):
    rng = random.Random(seed)
    base = fnoise(n, 1.6, seed)
    c = Torus(n, 70)
    for i in range(15000):
        x, y = rng.uniform(0, 2 * n), rng.uniform(0, 2 * n)
        a = rng.uniform(0, 6.283)
        ln = rng.uniform(18, 52)
        bend = rng.uniform(-0.5, 0.5)
        mx, my = x + math.cos(a) * ln * 0.55, y + math.sin(a) * ln * 0.55
        ex, ey = mx + math.cos(a + bend) * ln * 0.45, my + math.sin(a + bend) * ln * 0.45
        shade = int(rng.uniform(55, 175) + 60 * (i / 15000.0))
        c.line([(x + 4, y + 5), (mx + 4, my + 5)], 40, 4)       # shadow under the blade
        c.line([(x, y), (mx, my)], shade, 4)
        c.line([(mx, my), (ex, ey)], min(shade + 35, 255), 2)
    return normalise(c.array() * 0.85 + base * 0.25, contrast=1.15)


def sand_detail(n=1024, seed=20):
    yy, xx = np.mgrid[0:n, 0:n] / n
    warp = fnoise(n, 3.0, seed) * 1.6
    ripple = np.sin(2 * np.pi * (11 * xx + 4 * yy + warp))
    ripple = np.where(ripple > 0, ripple ** 0.7, -(-ripple) ** 1.4)
    grain = fnoise(n, 0.2, seed + 1)
    soft = fnoise(n, 2.0, seed + 2)
    f1, _, _ = cells(n // 2, 420, seed + 3)
    pebbles = np.clip(1.0 - f1 * 5.0, 0, 1)
    pebbles = np.asarray(Image.fromarray((pebbles * 255).astype(np.uint8)).resize((n, n), Image.BILINEAR)) / 255.0
    return normalise(ripple * 0.16 + grain * 0.7 + soft * 0.5 - pebbles * 0.35, contrast=0.85)


def rock_height(n, seed):
    f1, f2, ident = cells(n, 46, seed, warp=n * 0.12)
    crack = np.clip((f2 - f1) * 5.0, 0, 1)
    plates = np.random.default_rng(seed).uniform(0, 1, 46)[ident]
    g1, g2, _ = cells(n, 400, seed + 5, warp=n * 0.05)
    small = np.clip((g2 - g1) * 3.0, 0, 1)
    return crack * 0.45 + plates * 0.16 + small * 0.12 + fnoise(n, 2.2, seed + 7) * 0.65 + fnoise(n, 0.8, seed + 8) * 0.2


def emboss(h, k=6.0):
    return (h - np.roll(np.roll(h, 2, 0), 2, 1)) * k


def rock_detail(n=1024, seed=30):
    h = rock_height(n, seed)
    return normalise(h + emboss(h, 2.2), contrast=1.2)


def snow_detail(n=1024, seed=40):
    lumps = fnoise(n, 3.0, seed)
    grain = fnoise(n, 0.1, seed + 1)
    spark = np.where(np.random.default_rng(seed).uniform(0, 1, (n, n)) > 0.996, 0.5, 0.0)
    return normalise(lumps * 0.8 + emboss(lumps, 3.0) + grain * 0.18 + spark, contrast=0.6)


def ground():
    save("ground_detail", np.dstack([grass_detail(), sand_detail(), rock_detail(), snow_detail()]), "RGBA")


def litter(n=1024, seed=50):
    """Forest floor: fallen leaves and twigs over dark soil (colour)."""
    rng = random.Random(seed)
    c = Torus(n, (62, 48, 34), "RGB")
    for i in range(900):
        x, y = rng.uniform(0, 2 * n), rng.uniform(0, 2 * n)
        a = rng.uniform(0, 6.283)
        ln = rng.uniform(30, 90)
        col = rng.choice([(96, 72, 44), (118, 90, 52), (82, 64, 40), (104, 96, 50), (70, 56, 38), (134, 104, 60)])
        k = rng.uniform(0.75, 1.15)
        c.polygon(leaf_outline(x + 6, y + 8, a, ln, ln * 0.55), (38, 29, 22))
        c.polygon(leaf_outline(x, y, a, ln, ln * 0.55), tuple(int(v * k) for v in col))
        c.line([(x, y), (x + math.cos(a) * ln * 0.9, y + math.sin(a) * ln * 0.9)],
               tuple(int(v * k * 0.72) for v in col), 2)
        if i % 6 == 0:
            tx, ty = rng.uniform(0, 2 * n), rng.uniform(0, 2 * n)
            ta = rng.uniform(0, 6.283)
            pts = [(tx, ty)]
            for _ in range(4):
                ta += rng.uniform(-0.45, 0.45)
                pts.append((pts[-1][0] + math.cos(ta) * 34, pts[-1][1] + math.sin(ta) * 34))
            c.line([(px + 5, py + 6) for px, py in pts], (32, 24, 18), 7)
            c.line(pts, (92, 76, 56), 5)
    a = c.array()
    a *= (0.8 + fnoise(n, 2.0, seed + 1) * 0.4)[..., None]
    save("litter", a, "RGB")


# ------------------------------------------------------------------ bark, rock, water, sky

def bark(seed=60):
    n = 512
    streak = fnoise(n, 1.8, seed, stretch=(1.0, 6.0))        # long vertical furrows
    f1, f2, _ = cells(n, 90, seed + 1, warp=60)
    fissure = np.clip((f2 - f1) * 3.0, 0, 1)
    fissure = np.asarray(Image.fromarray((fissure * 255).astype(np.uint8)).resize((n, n // 3)), np.float32) / 255.0
    fissure = np.tile(fissure, (3, 1))
    fissure = np.asarray(Image.fromarray((fissure[:n] * 255).astype(np.uint8)).resize((n, n))) / 255.0
    h = streak * 0.75 + fissure * 0.45 + fnoise(n, 0.7, seed + 2) * 0.25
    h = normalise(h + emboss(h, 2.0), contrast=1.25)
    moss = np.clip((fnoise(n, 2.6, seed + 3) - 0.6) * 4.0, 0, 1)
    col = np.dstack([h * 1.02, h * 0.98, h * 0.93])
    col = col * (1 - moss[..., None] * 0.55) + np.dstack([h * 0.75, h * 1.0, h * 0.55]) * moss[..., None] * 0.55
    save("bark", col, "RGB")


def rock(seed=70):
    n = 1024
    h = rock_height(n, seed)
    lum = normalise(h + emboss(h, 2.5), contrast=1.15)
    tint = fnoise(n, 2.8, seed + 1)
    warm = np.clip((tint - 0.5) * 2.0, -1, 1)
    col = np.dstack([lum * (1 + warm * 0.07), lum, lum * (1 - warm * 0.08)])
    lichen = np.clip((fnoise(n, 1.7, seed + 2) - 0.66) * 6.0, 0, 1)[..., None]
    col = col * (1 - lichen * 0.5) + np.dstack([lum * 1.25, lum * 1.28, lum * 0.95]) * lichen * 0.5
    save("rock", col, "RGB")


def water_normal(seed=80):
    n = 512
    h = fnoise(n, 2.2, seed, lo=3.0, hi=60.0) * 0.8 + fnoise(n, 1.4, seed + 1, lo=12.0, hi=90.0) * 0.3
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 9.0
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 9.0
    nz = 1.0 / np.sqrt(dx * dx + dy * dy + 1.0)
    save("water_normal", np.dstack([-dx * nz * 0.5 + 0.5, -dy * nz * 0.5 + 0.5, nz * 0.5 + 0.5]), "RGB")


def clouds(seed=90):
    n = 1024
    big = fnoise(n, 2.6, seed, lo=2.0)
    mid = fnoise(n, 2.0, seed + 1, lo=8.0)
    fine = fnoise(n, 1.5, seed + 2, lo=28.0)
    cumulus = np.clip(big * 0.75 + mid * 0.35 + fine * 0.14 - 0.12, 0, 1)
    wisps = fnoise(n, 1.8, seed + 3, stretch=(1.0, 4.0))
    save("clouds", np.dstack([cumulus, wisps, fine]), "RGB")


def caustics(seed=100):
    n = 256
    a1, a2, _ = cells(n, 34, seed, warp=26)
    b1, b2, _ = cells(n, 52, seed + 1, warp=18)
    c = (np.clip(1.0 - (a2 - a1) * 2.6, 0, 1) ** 3) * 0.75 + (np.clip(1.0 - (b2 - b1) * 2.6, 0, 1) ** 3) * 0.5
    save("caustics", np.clip(c, 0, 1), "L")


def skin():
    """R: fur strands (stretched along v), G: scales, B: leathery wrinkles. Mean 0.5."""
    n = 512
    fur = normalise(fnoise(n, 0.6, 110, stretch=(1.0, 7.0), lo=3) * 0.8 + fnoise(n, 1.8, 111) * 0.35, contrast=1.1)
    rows, cols = 20, 14
    yy, xx = np.mgrid[0:n, 0:n] / n
    r = np.floor(yy * rows)
    u = (xx * cols + 0.5 * (r % 2)) % 1.0 - 0.5
    v = (yy * rows) % 1.0
    d = np.sqrt((u * 1.5) ** 2 + (v - 0.2) ** 2)
    scales = normalise(np.clip(1.15 - d, 0, 1) + fnoise(n, 1.0, 112) * 0.25, contrast=1.0)
    f1, f2, _ = cells(n, 900, 113, warp=14)
    wrinkle = normalise(np.clip((f2 - f1) * 2.5, 0, 1) * 0.7 + fnoise(n, 1.4, 114) * 0.5, contrast=1.0)
    save("skin", np.dstack([fur, scales, wrinkle]), "RGB")


# ------------------------------------------------------------------ foliage atlas

TILE = 512
# name -> (column, row) in a 4 x 4 atlas
ATLAS = {"oak": (0, 0), "pine": (1, 0), "jungle": (2, 0), "palm": (3, 0),
         "bush": (0, 1), "snowpine": (1, 1), "fern": (2, 1), "weed": (3, 1),
         "poppy": (0, 2), "bellflower": (1, 2), "twig": (2, 2), "reed": (3, 2),
         "oakfar": (0, 3), "pinefar": (1, 3), "junglefar": (2, 3), "snowfar": (3, 3)}


class Card:
    """One atlas tile, drawn at 2x. (0.5, 1.0) is where the twig joins the branch."""

    def __init__(self, seed):
        self.s = TILE * 2
        self.img = Image.new("RGBA", (self.s, self.s), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)
        self.rng = random.Random(seed)

    def leaf(self, x, y, angle, length, width, colour, vein=True, tip=1.0):
        s = self.s
        x, y, length, width = x * s, y * s, length * s, width * s
        self.d.polygon(leaf_outline(x, y, angle, length, width, tip, 9), fill=colour + (255,))
        ca, sa = math.cos(angle), math.sin(angle)
        # one half a touch darker: a folded blade
        half = leaf_outline(x, y, angle, length, width, tip, 9)[:10] + [(x + ca * length, y + sa * length), (x, y)]
        self.d.polygon(half, fill=tuple(int(v * 0.86) for v in colour) + (255,))
        if vein:
            vc = tuple(min(int(v * 1.3) + 8, 255) for v in colour) + (255,)
            self.d.line([(x, y), (x + ca * length * 0.88, y + sa * length * 0.88)], fill=vc, width=3)
            for k in (0.3, 0.5, 0.68):
                bx, by = x + ca * length * k, y + sa * length * k
                for side in (-1, 1):
                    a = angle + side * 0.9
                    self.d.line([(bx, by), (bx + math.cos(a) * width * 0.33, by + math.sin(a) * width * 0.33)],
                                fill=vc, width=2)

    def stem(self, pts, colour, width):
        self.d.line([(x * self.s, y * self.s) for x, y in pts], fill=colour + (255,), width=width, joint="curve")

    def vary(self, colour, k=0.16):
        f = 1.0 + self.rng.uniform(-k, k)
        warm = self.rng.uniform(-10, 14)
        return (int(max(0, min(255, colour[0] * f + warm))), int(max(0, min(255, colour[1] * f))),
                int(max(0, min(255, colour[2] * f - warm * 0.4))))

    def done(self):
        return self.img.resize((TILE, TILE), Image.LANCZOS)


def cluster(seed, palette, count, length, width, radius=0.46, centre=(0.5, 0.5)):
    """A roundish spray of leaves on a few twigs; back leaves darker than front ones."""
    c = Card(seed)
    rng = c.rng
    cx, cy = centre
    for i in range(7):
        a = -math.pi / 2 + (i - 3) * 0.45 + rng.uniform(-0.2, 0.2)
        ex, ey = cx + math.cos(a) * radius * 0.75, cy + math.sin(a) * radius * 0.75
        c.stem([(0.5, 0.99), ((0.5 + ex) / 2 + rng.uniform(-0.05, 0.05), (0.99 + ey) / 2), (ex, ey)], (74, 58, 40), 7)
    for i in range(count):
        depth = i / count
        r = math.sqrt(rng.random()) * radius * (0.92 if depth > 0.5 else 1.0)
        a = rng.uniform(0, 6.283)
        x, y = cx + math.cos(a) * r, cy + math.sin(a) * r * 0.95
        dirn = a + rng.uniform(-0.8, 0.8)
        ln = length * rng.uniform(0.75, 1.2)
        x -= math.cos(dirn) * ln * 0.5
        y -= math.sin(dirn) * ln * 0.5
        base = palette[rng.randrange(len(palette))]
        shade = 0.55 + 0.55 * depth + (0.5 - y) * 0.22
        c.leaf(x, y, dirn, ln, width * rng.uniform(0.8, 1.15), c.vary(tuple(int(v * shade) for v in base)))
    return c.done()


def pine_branch(seed, snow=False):
    c = Card(seed)
    rng = c.rng
    s = c.s
    laid = []

    def twig(x0, y0, x1, y1, ln):
        laid.append((x0, y0, x1, y1))
        c.stem([(x0, y0), (x1, y1)], (78, 60, 44), 9)
        a = math.atan2(y1 - y0, x1 - x0)
        steps = int(math.hypot(x1 - x0, y1 - y0) / 0.007)
        for k in range(steps):
            t = k / steps
            px, py = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            for side in (-1, 1):
                na = a + side * rng.uniform(0.55, 1.15)
                length = ln * (1.0 - 0.45 * t) * rng.uniform(0.7, 1.15)
                base = rng.choice([(44, 74, 48), (58, 92, 56), (36, 62, 44), (72, 104, 58)])
                col = c.vary(tuple(int(v * (0.75 + 0.45 * t)) for v in base), 0.12)
                c.d.line([(px * s, py * s), ((px + math.cos(na) * length) * s, (py + math.sin(na) * length) * s)],
                         fill=col + (255,), width=5)

    twig(0.5, 0.99, 0.5, 0.06, 0.13)
    for i, t in enumerate([0.14, 0.3, 0.46, 0.62, 0.76]):
        y = 0.99 - 0.93 * t
        span = 0.44 * (1.0 - t * 0.65)
        for side in (-1, 1):
            twig(0.5, y + rng.uniform(-0.02, 0.02), 0.5 + side * span, y - 0.12 - rng.uniform(0, 0.06), 0.085)
    if snow:
        for x0, y0, x1, y1 in laid:
            length = math.hypot(x1 - x0, y1 - y0)
            for k in range(int(length / 0.014)):
                t = k * 0.014 / length
                x, y = x0 + (x1 - x0) * t + rng.uniform(-0.008, 0.008), y0 + (y1 - y0) * t + rng.uniform(-0.01, 0.006)
                r = rng.uniform(0.012, 0.026) * s * (1.0 - 0.5 * t)
                g = rng.randint(214, 240)
                c.d.ellipse([x * s - r, y * s - r * 0.55 + 6, x * s + r, y * s + r * 0.55 + 6], fill=(g - 46, g - 30, g - 6, 255))
                c.d.ellipse([x * s - r, y * s - r * 0.6, x * s + r, y * s + r * 0.45], fill=(g - 4, g, g + 8, 255))
    return c.done()


def palm_frond(seed=5):
    """Vertical frond: rib along u = 0.5 from bottom (v=1) to tip (v=0)."""
    c = Card(seed)
    rng = c.rng
    for i in range(62):
        t = i / 62.0
        y = 0.97 - 0.9 * t
        reach = 0.5 * math.sin(math.pi * (0.12 + 0.86 * t)) ** 0.7
        for side in (-1, 1):
            a = -math.pi / 2 + side * (1.25 - 0.75 * t) + rng.uniform(-0.07, 0.07)
            base = rng.choice([(86, 118, 42), (106, 134, 50), (70, 104, 38)])
            c.leaf(0.5, y, a, reach * rng.uniform(0.85, 1.08), 0.032, c.vary(base, 0.12), vein=False, tip=1.6)
    c.stem([(0.5, 0.99), (0.5, 0.5), (0.5, 0.05)], (150, 134, 70), 13)
    return c.done()


def fern_frond(seed=6):
    c = Card(seed)
    rng = c.rng
    for i in range(19):
        t = i / 19.0
        y = 0.95 - 0.9 * t
        reach = 0.46 * math.sin(math.pi * (0.18 + 0.8 * t)) ** 0.8
        for side in (-1, 1):
            a = -math.pi / 2 + side * (1.42 - 0.45 * t)
            ex = 0.5 + math.cos(a) * reach
            ey = y + math.sin(a) * reach - 0.02
            col = c.vary((62, 104, 36), 0.18)
            steps = 11
            for k in range(steps):
                u = k / steps
                px, py = 0.5 + (ex - 0.5) * u, y + (ey - y) * u + 0.035 * u * u
                for s2 in (-1, 1):
                    c.leaf(px, py, a + s2 * 0.85, 0.075 * (1.0 - u * 0.75), 0.03 * (1.0 - u * 0.5), col, vein=False)
            c.stem([(0.5, y), (0.5 + (ex - 0.5) * 0.8, y + (ey - y) * 0.8 + 0.02)], (84, 98, 40), 4)
    c.stem([(0.5, 0.99), (0.5, 0.05)], (90, 88, 40), 9)
    return c.done()


def strands(seed, palette, blades=26, width=0.036, wavy=0.05, leaves=False):
    """Grass, reeds or water weed: long blades rising from the bottom edge."""
    c = Card(seed)
    rng = c.rng
    for i in range(blades):
        x0 = 0.5 + rng.uniform(-0.2, 0.2)
        h = rng.uniform(0.5, 0.96)
        lean = rng.uniform(-0.32, 0.32)
        ph = rng.uniform(0, 6.28)
        col = c.vary(palette[rng.randrange(len(palette))], 0.16)
        w = width * rng.uniform(0.7, 1.2)
        left, right = [], []
        for k in range(13):
            t = k / 12.0
            x = x0 + lean * t * t + math.sin(t * 7.0 + ph) * wavy * t
            y = 0.99 - h * t
            half = w * 0.5 * (1.0 - t ** 2.2)
            left.append(((x - half) * c.s, y * c.s))
            right.append(((x + half) * c.s, y * c.s))
        c.d.polygon(left + right[::-1], fill=col + (255,))
        c.d.line([((a[0] + b[0]) / 2, a[1]) for a, b in zip(left, right)],
                 fill=tuple(min(int(v * 1.25), 255) for v in col) + (255,), width=2)
    return c.done()


def flower(seed, petal, heart, count, length, width):
    c = Card(seed)
    for k in range(count):
        a = 6.283 * k / count + c.rng.uniform(-0.1, 0.1)
        c.leaf(0.5, 0.5, a, length, width, c.vary(petal, 0.1), tip=0.2)
    for k in range(70):
        a, r = c.rng.uniform(0, 6.283), math.sqrt(c.rng.random()) * 0.11
        x, y, rr = (0.5 + math.cos(a) * r) * c.s, (0.5 + math.sin(a) * r) * c.s, 0.017 * c.s
        c.d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=c.vary(heart, 0.2) + (255,))
    return c.done()


def twigs(seed=9):
    c = Card(seed)
    rng = c.rng

    def grow(x, y, a, ln, w, depth):
        ex, ey = x + math.cos(a) * ln, y + math.sin(a) * ln
        c.stem([(x, y), (ex, ey)], c.vary((104, 88, 66), 0.2), max(int(w), 3))
        if depth:
            for _ in range(3):
                t = rng.uniform(0.35, 1.0)
                grow(x + (ex - x) * t, y + (ey - y) * t, a + rng.uniform(-1.0, 1.0), ln * 0.68, w * 0.62, depth - 1)

    for i in range(4):
        grow(0.5, 0.99, -math.pi / 2 + (i - 1.5) * 0.4, 0.3, 18, 3)
    return c.done()


def bleed(tile):
    """Fills transparent texels with the colour around them so mip-maps get no dark rims."""
    a = np.asarray(tile).astype(np.float32) / 255.0
    rgb, al = a[..., :3], a[..., 3:]
    out = rgb * al
    weight = al.copy()
    for radius in (2, 6, 18, 60):
        def blur(x):
            chans = [np.asarray(Image.fromarray((np.clip(x[..., i], 0, 1) * 255).astype(np.uint8))
                                .filter(ImageFilter.BoxBlur(radius)), np.float32) / 255.0 for i in range(x.shape[2])]
            return np.dstack(chans)
        br, bw = blur(rgb * al), blur(al)
        fill = br / np.maximum(bw, 1.0 / 255.0)
        need = (weight < 0.01) & (bw > 1.5 / 255.0)
        out = np.where(need, fill, out)
        weight = np.where(need, 1.0, weight)
    solid = (al > 0.01)
    mean = (rgb * al).sum((0, 1)) / max(al.sum(), 1.0)
    col = np.where(solid, rgb, np.where(weight > 0.01, out, mean))
    return Image.fromarray((np.clip(np.dstack([col, al]), 0, 1) * 255).astype(np.uint8), "RGBA")


def foliage():
    oak = [(72, 104, 38), (92, 122, 42), (60, 90, 34), (108, 128, 46)]
    jungle = [(34, 92, 38), (52, 116, 42), (28, 76, 36), (76, 128, 44)]
    bush = [(66, 96, 42), (84, 110, 46), (54, 82, 40)]
    tiles = {
        "oak": cluster(1, oak, 260, 0.11, 0.062),
        "pine": pine_branch(2),
        "jungle": cluster(3, jungle, 110, 0.21, 0.098),
        "palm": palm_frond(),
        "bush": cluster(4, bush, 340, 0.082, 0.044, 0.47, (0.5, 0.52)),
        "snowpine": pine_branch(7, True),
        "fern": fern_frond(),
        "weed": strands(8, [(58, 98, 52), (84, 112, 48), (46, 82, 58)], 14, 0.075, 0.07),
        "poppy": flower(11, (176, 44, 30), (44, 30, 22), 6, 0.45, 0.34),
        "bellflower": flower(12, (112, 118, 196), (214, 178, 60), 7, 0.44, 0.2),
        "twig": twigs(),
        "reed": strands(13, [(96, 124, 48), (124, 140, 62), (78, 106, 40), (150, 148, 80)], 34, 0.03, 0.012),
        # denser, simpler sprays for trees seen from afar
        "oakfar": cluster(21, oak, 420, 0.1, 0.066, 0.48),
        "pinefar": pine_branch(22),
        "junglefar": cluster(23, jungle, 210, 0.17, 0.09, 0.48),
        "snowfar": pine_branch(24, True),
    }
    atlas = Image.new("RGBA", (TILE * 4, TILE * 4), (0, 0, 0, 0))
    for name, (cx, cy) in ATLAS.items():
        atlas.paste(bleed(tiles[name]), (cx * TILE, cy * TILE))
    os.makedirs(OUT, exist_ok=True)
    atlas.save(os.path.join(OUT, "foliage.png"), optimize=True)
    print("TEX foliage", atlas.size)


def shadows():
    """Shapes stamped into the shadow map: a solid soft disc and a leafy crown with sun flecks."""
    def disc(n, holes):
        yy, xx = (np.mgrid[0:n, 0:n] + 0.5) / n * 2.0 - 1.0
        r = np.sqrt(xx * xx + yy * yy)
        if holes:
            r = r + (fnoise(n, 1.8, 120, lo=2.0) - 0.5) * 0.55
        t = np.clip((0.98 - r) / 0.45, 0, 1)
        a = t * t * (3 - 2 * t)
        if holes:
            flecks = np.clip((fnoise(n, 1.0, 121, lo=9.0, hi=40.0) - 0.55) * 4.0, 0, 1)
            a = a * (1.0 - 0.75 * flecks)
        return np.dstack([np.ones((n, n))] * 3 + [a])
    save("shadow_soft", disc(128, False), "RGBA")
    save("shadow_leaf", disc(256, True), "RGBA")


ALL = {"shadows": shadows, "ground": ground, "litter": litter, "bark": bark, "rock": rock, "water_normal": water_normal,
       "clouds": clouds, "caustics": caustics, "skin": skin, "foliage": foliage}

if __name__ == "__main__":
    for job in sys.argv[1:] or ALL:
        ALL[job]()
