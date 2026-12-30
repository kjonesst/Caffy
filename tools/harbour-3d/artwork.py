"""Cuts the picture into pieces and paints in what was hidden behind them.

    Blender -b --factory-startup --python artwork.py -- <build folder>

Writes one texture per piece, plus sky, water, land and sun, and `cut.json`
with each piece's crop and outline.
"""
import json, os, sys
import numpy as np
import OpenImageIO as oiio
from OpenImageIO import ImageBuf, ImageBufAlgo as A, ImageSpec

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.dont_write_bytecode = True
from pieces import P, SUN

BUILD = sys.argv[sys.argv.index("--") + 1]
ART = os.path.join(HERE, "../../marketing/instagram-01/stills/1-outside.png")
OUT = os.path.join(BUILD, "art"); os.makedirs(OUT, exist_ok=True)
W, H, PAD = 1584, 2816, 80           # the picture, and a margin around it
CW, CH = W + 2 * PAD, H + 2 * PAD
HORIZON = 945

src = ImageBuf(ART).get_pixels(oiio.FLOAT)[:, :, :3]
img = np.pad(src, ((PAD, PAD), (PAD, PAD), (0, 0)), mode="edge")
lum = img @ np.array([.3, .59, .11], np.float32)
ink = lum < .36


def save(name, a):
    a = np.ascontiguousarray(np.clip(a, 0, 1).astype(np.float32))
    b = ImageBuf(ImageSpec(a.shape[1], a.shape[0], a.shape[2], oiio.UINT8))
    b.set_pixels(b.roi, a); b.write(os.path.join(OUT, name + ".png"))


def grow(m, n):
    for i in range(n):
        o = m.copy()
        o[1:] |= m[:-1]; o[:-1] |= m[1:]; o[:, 1:] |= m[:, :-1]; o[:, :-1] |= m[:, 1:]
        if i % 2:                                # every other step also diagonals
            o[1:, 1:] |= m[:-1, :-1]; o[:-1, :-1] |= m[1:, 1:]
            o[1:, :-1] |= m[:-1, 1:]; o[:-1, 1:] |= m[1:, :-1]
        m = o
    return m


def shrink(m, n):
    return ~grow(~m, n)


def polygon(points):
    """Fills a polygon. Points on the picture's edge run out into the margin."""
    p = [(-PAD if u <= 0 else W + PAD if u >= W else u, H + PAD if v >= H else v) for u, v in points]
    xs = np.array([u + PAD for u, _ in p], float); ys = np.array([v + PAD for _, v in p], float)
    m = np.zeros((CH, CW), bool)
    x0, x1 = int(max(xs.min() - 1, 0)), int(min(xs.max() + 2, CW))
    y0, y1 = int(max(ys.min() - 1, 0)), int(min(ys.max() + 2, CH))
    gx = np.arange(x0, x1) + .5
    for y in range(y0, y1):
        yc, row = y + .5, np.zeros(x1 - x0, bool)
        for i in range(len(p)):
            ya, yb = ys[i - 1], ys[i]
            if (ya > yc) != (yb > yc):
                row ^= gx > xs[i - 1] + (yc - ya) / (yb - ya) * (xs[i] - xs[i - 1])
        m[y, x0:x1] = row
    return m


def tighten(m, out=8, inside=5):
    """Pulls a rough outline in until it meets the ink line's outer edge."""
    ys, xs = np.nonzero(m); k = out + 3
    s = np.s_[max(ys.min() - k, 0):ys.max() + k, max(xs.min() - k, 0):xs.max() + k]
    wide, core, line = grow(m[s], out), shrink(m[s], inside), ink[s]
    outside = ~wide
    for _ in range(out + inside + 4):
        outside = outside | (grow(outside, 1) & ~line & ~core)
    r = np.zeros_like(m); r[s] = ~outside
    return r


# Paper grain: random patches from a plain stretch of sky, blended together so
# no pattern repeats.
flat = src[600:760, 40:480]
flat = (flat - flat.mean(axis=1, keepdims=True)).mean(axis=2)
rng = np.random.default_rng(7)
S = 96
win = np.outer(np.hanning(S), np.hanning(S)).astype(np.float32)
grain = np.zeros((CH + 2 * S, CW + 2 * S), np.float32); weight = grain.copy() + 1e-6
for gy in range(0, CH + S, S // 2):
    for gx in range(0, CW + S, S // 2):
        y, x = rng.integers(flat.shape[0] - S), rng.integers(flat.shape[1] - S)
        q = flat[y:y + S, x:x + S]
        if rng.random() < .5: q = q[:, ::-1]
        grain[gy:gy + S, gx:gx + S] += q * win; weight[gy:gy + S, gx:gx + S] += win ** 2
grain = grain / np.sqrt(weight)
grain = grain[S // 2:S // 2 + CH, S // 2:S // 2 + CW]


def grained(h, w):
    return grain[:h, :w, None]


def fill(rgb, known):
    """Paints the unknown pixels from the known ones around them."""
    h, w = known.shape
    a = np.dstack([rgb * known[..., None], known]).astype(np.float32)
    b = ImageBuf(ImageSpec(w, h, 4, oiio.FLOAT)); b.set_pixels(b.roi, np.ascontiguousarray(a))
    p = A.fillholes_pushpull(b).get_pixels(oiio.FLOAT)
    soft = p[..., :3] / np.maximum(p[..., 3:], 1e-4) + grained(h, w)
    near, have = np.where(known[..., None], rgb, 0), known.copy()
    for _ in range(5):                          # keep the ink line crisp just outside
        n = np.zeros_like(near); c = np.zeros((h, w, 1), np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            hv = np.roll(have, (dy, dx), (0, 1))[..., None]
            n += np.roll(near, (dy, dx), (0, 1)) * hv; c += hv
        new = (~have)[..., None] & (c > 0)
        near = np.where(new, n / np.maximum(c, 1), near); have |= new[..., 0]
    return np.where(have[..., None], near, soft)


def largest(m):
    core, last = m.copy(), m
    while core.any():
        last, core = core, shrink(core, 3)
    seed = np.zeros_like(m); y, x = np.argwhere(last)[0]; seed[y, x] = True
    n = 0
    while True:
        seed = grow(seed, 1) & m
        c = int(seed.sum())
        if c == n: return seed
        n = c


def trace(m, step):
    """The outline of a mask, smoothed, as points about `step` pixels apart."""
    m = np.pad(m, 1); y, x = np.argwhere(m)[0]
    around = [(0, -1), (-1, -1), (-1, 0), (-1, 1), (0, 1), (1, 1), (1, 0), (1, -1)]
    start, d, path = (y, x), 0, []
    while True:
        path.append((x - 1 + .5, y - 1 + .5))
        for i in range(8):
            k = (d + i) % 8; ny, nx = y + around[k][0], x + around[k][1]
            if m[ny, nx]:
                y, x, d = ny, nx, (k + 5) % 8; break
        if (y, x) == start and len(path) > 8 or len(path) > 40000: break
    a = np.array(path)
    k = 5; a = sum(np.roll(a, i, 0) for i in range(-k // 2 + 1, k // 2 + 1)) / k
    return a[::step]


cut, front = {}, np.zeros((CH, CW), bool)
masks = {}
for p in P:
    rough = polygon(p["outline"]) if p["outline"] else np.logical_or.reduce(
        [polygon([q[:2] for q in f]) for f in p["faces"]])
    m = tighten(rough, 6, 6) if p["name"] == "land" else tighten(rough, 8, 2 if p.get("skirt") else 5)
    dark = p.get("key") == "dark"
    if dark: m = rough
    masks[p["name"]] = m
    ys, xs = np.nonzero(m); k = 14
    y0, y1 = max(ys.min() - k, 0), min(ys.max() + k, CH); x0, x1 = max(xs.min() - k, 0), min(xs.max() + k, CW)
    s = np.s_[y0:y1, x0:x1]
    seen = m[s] & ~front[s]
    entry = dict(box=[int(x0) - PAD, int(y0) - PAD, int(x1 - x0), int(y1 - y0)], seen=int(seen.sum()))
    if p["name"] == "land":
        v = (np.arange(y0, y1) - PAD)[:, None, None]
        stops = [1600, 2050, 2300, 2650]
        cols = np.array([[.96, .87, .75], [.95, .86, .74], [.86, .74, .56], [.60, .62, .42]])
        base = np.dstack([np.interp(v[:, 0, 0], stops, cols[:, c])[:, None].repeat(x1 - x0, 1) for c in range(3)])
        known = seen & ~grow(front[s], 3) & (v[:, :, 0] < 2150)
        rgb = np.where(known[..., None], img[s], base + grained(y1 - y0, x1 - x0))
        for pole, slope in (("pole_one", .12), ("pole_two", .15)):   # carry the quay's lines on behind the poles
            hole = grow(masks[pole][s], 4) & ~known & m[s]
            from_left = np.roll(np.where(known[..., None], img[s], rgb), (round(50 * slope), 50), (0, 1))
            rgb = np.where(hole[..., None], from_left, rgb)
    elif dark:
        # Thin lines over the water: how much darker a pixel is than the paper.
        alpha = np.clip((.80 - lum[s]) / .30, 0, 1) * m[s]
        rgb = np.where((lum[s] < .55)[..., None], img[s], np.array([.13, .11, .10]))
        save(p["name"], np.dstack([rgb, alpha]))
    else:
        rgb = fill(img[s], seen)
    if not dark:
        if p["kind"] == "card":
            a = m[s].astype(np.float32); a = (a + np.roll(a, 1, 0) + np.roll(a, -1, 0) + np.roll(a, 1, 1) + np.roll(a, -1, 1)) / 5
            save(p["name"], np.dstack([rgb, a]))
        else:
            save(p["name"], rgb)
    if p["kind"] in ("puff", "fold", "sheet", "land"):
        q = largest(shrink(m[s], 1))
        c = trace(q, 6 if p["name"] != "land" else 12)
        entry["outline"] = [[round(float(u) + x0 - PAD, 1), round(float(w) + y0 - PAD, 1)] for u, w in c]
    cut[p["name"]] = entry
    front |= m if not dark else (m & (lum < .62))

# Everything the hills, boats and land cover is painted in on the water.
yy, xx = np.mgrid[0:CH, 0:CW]; yy = yy - PAD; xx = xx - PAD
solid = grow(front, 5)
known = (yy > HORIZON + 4) & ~grow(front, 12) & ~grow(lum < .5, 4)
known &= ~((yy < 1100) & (img[..., 2] < .62))         # yellow bleeding off the sky
save("water", fill(img, known)[HORIZON + PAD - 4:])
cut["water"] = dict(box=[-PAD, HORIZON - 4, CW, CH - (HORIZON + PAD - 4)])

# The sky without sun or birds: each row's own colour plus grain, and mustard
# all the way down for the opening.
sun = ((xx - SUN["cx"]) / (SUN["rx"] + 9)) ** 2 + ((yy - SUN["cy"]) / (SUN["ry"] + 9)) ** 2 < 1
clear = (yy < HORIZON - 6) & ~solid & ~sun
sky = np.zeros_like(img)
rows = np.array([[np.median(img[y][clear[y]][:, c]) if clear[y].sum() > 60 else np.nan for c in range(3)] for y in range(CH)])
last = np.nonzero(~np.isnan(rows[:, 0]))[0].max(); rows[last + 1:] = rows[last - 12:last].mean(axis=0)
k = 9; pad = np.pad(rows, ((k, k), (0, 0)), mode="edge")
rows = np.stack([np.convolve(pad[:, c], np.ones(2 * k + 1) / (2 * k + 1), "valid") for c in range(3)], 1)
sky = np.where((clear)[..., None], img, rows[:, None, :] + grained(CH, CW))
save("sky", sky); cut["sky"] = dict(box=[-PAD, -PAD, CW, CH])

# The sun on its own.
r = 14; x0, x1 = SUN["cx"] - SUN["rx"] - r + PAD, SUN["cx"] + SUN["rx"] + r + PAD
y0, y1 = SUN["cy"] - SUN["ry"] - r + PAD, SUN["cy"] + SUN["ry"] + r + PAD
disc = (((xx - SUN["cx"]) / (SUN["rx"] - 2)) ** 2 + ((yy - SUN["cy"]) / (SUN["ry"] - 2)) ** 2 < 1)[y0:y1, x0:x1]
save("sun", fill(img[y0:y1, x0:x1], disc)); cut["sun"] = dict(box=[x0 - PAD, y0 - PAD, x1 - x0, y1 - y0])

# A picture of which piece owns each pixel, to check the cutting by eye.
rng = np.random.default_rng(3); check = img * .35
for p in reversed(P):
    m = masks[p["name"]]; edge = m & ~shrink(m, 2)
    c = rng.uniform(.3, 1, 3); check[m] = img[m] * .55 + c * .45; check[edge] = c * .9
save("check", check[PAD:-PAD, PAD:-PAD])
json.dump(cut, open(os.path.join(BUILD, "cut.json"), "w"))
print("CUT", len(cut), "pieces;", "nothing visible:", [k for k, v in cut.items() if v.get("seen") == 0])
