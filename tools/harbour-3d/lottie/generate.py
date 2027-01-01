#!/usr/bin/env python3
"""Writes the harbour's Lottie animations next to this file: rings spreading
from things afloat, glints on the water, and the splash as the icon surfaces.
All at 60 fps on a transparent background.

    python3 tools/harbour-3d/lottie/generate.py
"""
import json, math, os, random

HERE = os.path.dirname(os.path.abspath(__file__))
CREAM, TEAL, INK = [1, .965, .88], [.42, .64, .58], [.16, .14, .13]


def still(v): return {"a": 0, "k": v}


def moving(keys, ease=(.33, 0, .3, 1)):
    k = []
    for i, (t, v) in enumerate(keys):
        s = v if isinstance(v, list) else [v]
        e = {"t": t, "s": s}
        if i < len(keys) - 1:
            e["o"] = {"x": [ease[0]] * len(s), "y": [ease[1]] * len(s)}; e["i"] = {"x": [ease[2]] * len(s), "y": [ease[3]] * len(s)}
        k.append(e)
    return {"a": 1, "k": k}


def layer(name, shapes, n, start=0, end=None, pos=(0, 0), scale=None, opacity=None):
    return {"ddd": 0, "ty": 4, "nm": name, "sr": 1, "ip": start, "op": end or n, "st": 0, "bm": 0, "shapes": shapes,
            "ks": {"o": opacity or still(100), "r": still(0), "p": still([*pos, 0]), "a": still([0, 0, 0]), "s": scale or still([100, 100, 100])}}


def stroke(c, w, o=None): return {"ty": "st", "nm": "Stroke", "c": still([*c, 1]), "o": o or still(100), "w": w if isinstance(w, dict) else still(w), "lc": 2, "lj": 2}


def group(name, items):
    return {"ty": "gr", "nm": name, "it": items + [{"ty": "tr", "p": still([0, 0]), "a": still([0, 0]), "s": still([100, 100]), "r": still(0), "o": still(100)}]}


def path(pts, closed=False):
    """A soft curve through some points."""
    n = len(pts); i, o = [], []
    for k in range(n):
        a = pts[(k - 1) % n] if closed or k else pts[k]; b = pts[(k + 1) % n] if closed or k < n - 1 else pts[k]
        t = [(b[0] - a[0]) / 6, (b[1] - a[1]) / 6]; o.append(t); i.append([-t[0], -t[1]])
    return {"ty": "sh", "nm": "Path", "ks": still({"c": closed, "v": [list(p) for p in pts], "i": i, "o": o})}


def write(name, w, h, n, layers):
    for k, l in enumerate(layers): l["ind"] = k + 1
    doc = {"v": "5.9.0", "fr": 60, "ip": 0, "op": n, "w": w, "h": h, "nm": name, "ddd": 0, "assets": [], "layers": layers}
    json.dump(doc, open(os.path.join(HERE, name + ".json"), "w"), separators=(",", ":"))
    print(name, w, h, n)


def ripples():
    """Broken, hand-drawn rings spreading outwards. Loops every 4 seconds."""
    rnd, n, layers = random.Random(5), 240, []
    for ring in range(4):
        arcs = []
        a = rnd.uniform(0, 1)
        while a < 2 * math.pi - .25:
            span = rnd.uniform(.45, 1.25); end = min(a + span, 2 * math.pi - .1)
            pts = [(100 * (1 + rnd.uniform(-.007, .007)) * math.cos(q), 100 * (1 + rnd.uniform(-.007, .007)) * math.sin(q))
                   for q in [a + (end - a) * i / 7 for i in range(8)]]
            arcs.append((pts, CREAM if rnd.random() < .62 else TEAL)); a = end + rnd.uniform(.12, .4)
        for part in (0, 1):                      # the second part carries the loop round
            t0 = ring * n / 4 - part * n
            if t0 + n <= 0 or t0 >= n: continue
            shapes = [group("Arc", [path(p), stroke(c, 2.4)]) for p, c in arcs]
            layers.append(layer(f"Ring {ring + 1}.{part + 1}", shapes, n, 0, n, (256, 256),
                                moving([(t0, [118, 118, 100]), (t0 + n, [246, 246, 100])], (.2, .1, .7, .9)),
                                moving([(t0, 0), (t0 + n * .15, 95), (t0 + n * .6, 60), (t0 + n, 0)], (.4, .2, .6, .8))))
    write("ripples", 512, 512, n, layers)


def glints():
    """Short brush strokes of light that draw themselves on and off. 6 s loop."""
    rnd, n, layers = random.Random(11), 360, []
    for k in range(64):
        x, y = rnd.uniform(60, 964), rnd.uniform(30, 994)
        w, dur = rnd.uniform(28, 120), rnd.randint(80, 150); t0 = rnd.randint(0, n - 1)
        pts = [(-w / 2, 0), (-w / 6, rnd.uniform(-2, 2)), (w / 6, rnd.uniform(-2, 2)), (w / 2, 0)]
        c = CREAM if rnd.random() < .72 else TEAL
        for start in (t0, t0 - n):
            if start + dur <= 0: continue
            trim = {"ty": "tm", "nm": "Draw", "m": 1, "o": still(0),
                    "s": moving([(start + dur * .45, 0), (start + dur, 100)], (.4, 0, .6, 1)),
                    "e": moving([(start, 0), (start + dur * .55, 100)], (.4, 0, .6, 1))}
            layers.append(layer(f"Glint {k + 1}", [group("Stroke", [path(pts), stroke(c, rnd.uniform(4, 7)), trim])], n, max(start, 0), min(start + dur, n), (x, y)))
    write("glints", 1024, 1024, n, layers)


def splash():
    """Drops thrown up and falling back, once, over 1 second."""
    rnd, n, layers = random.Random(2), 60, []
    for k in range(20):
        side = -1 if k % 2 else 1
        x0 = 512 + side * rnd.uniform(215, 300); reach = side * rnd.uniform(10, 150); top = rnd.uniform(90, 300)
        r = rnd.uniform(5, 12); t0 = rnd.uniform(0, 9); dur = rnd.uniform(34, 50); steps = 10
        keys = [(round(t0 + dur * i / steps, 2), [x0 + reach * i / steps, 420 - top * 4 * (i / steps) * (1 - i / steps), 0]) for i in range(steps + 1)]
        l = layer(f"Drop {k + 1}", [group("Drop", [{"ty": "el", "nm": "Drop", "p": still([0, 0]), "s": still([r * 1.7, r * 2.1]), "d": 1},
                                                   {"ty": "fl", "nm": "Fill", "c": still([*(CREAM if k % 3 else TEAL), 1]), "o": still(100), "r": 1}, stroke(INK, 3)])], n, int(t0), min(n, int(t0 + dur)))
        l["ks"]["p"] = moving(keys, (.33, .33, .67, .67))
        l["ks"]["s"] = moving([(t0, [40, 40, 100]), (t0 + 8, [100, 100, 100]), (t0 + dur, [55, 55, 100])])
        layers.append(l)
    write("splash", 1024, 448, n, layers)


ripples(); glints(); splash()
