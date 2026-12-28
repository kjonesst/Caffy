#!/usr/bin/env python3
"""Writes Caffy/Resources/CaffyBloom.json, the animated "caffy" wordmark
(`CaffyBloomWordmark.swift`, the launch screen, and the webpage).

Five pebbles, one per letter, pop in along the baseline, left to right. Each
letter blooms up out of its pebble, bottom to top, while the pebble turns to
ink and melts into the letter's foot. Then every letter hops two or three
times, each at its own rate, and comes to rest as the plain wordmark:

  0-0.4s      the pebbles land, staggered left to right
  0.2-1.0s    the letters bloom up out of them
  0.75-2.3s   the letters hop, squash and settle, each at its own pace
  2.3-2.5s    at rest

The background is transparent. The letters are ink (#1C1C1C) in the file;
the app recolours them for dark mode through the "Letter Fill" fills.

Fascinate draws "ff" as one ligature. It is split where its two f's meet, so
each f gets its own pebble and its own hops, and the halves rejoin exactly at
rest.

Geometry: the comp is the wordmark at 56 pt, 4 px per point, with room above
for the hops. The pen starts at PEN (x) on the baseline BASELINE (y), so the
app can lay the animation exactly over a SwiftUI Text of the wordmark. Keep
COMP_W, COMP_H, PEN and BASELINE in step with `CaffyBloomWordmark.swift`.

Markers:
  play   the whole animation
  still  the last frame, the wordmark at rest, shown with Reduce Motion

Outlines come from glyphs.json (see extract_glyphs.swift). Standard library
only. Run from anywhere:
    python3 tools/caffy-bloom/generate.py
"""

import json
import math
import os

FPS = 60
END = 150  # 2.5 s

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "glyphs.json")) as _file:
    GLYPHS = json.load(_file)

# Comp geometry, in pixels (4 per point). See the docstring.
PEN = 24          # left padding before the pen's start
BASELINE = 280    # baseline, from the top: ascent plus room for the hops
COMP_W = int(math.ceil(GLYPHS["width"] + 2 * PEN))
COMP_H = int(math.ceil(BASELINE + GLYPHS["descent"] + 12))

# Where the "ff" ligature splits into its two f's: the right edge of the first
# f's hook and the left edge of the second f's stem. The first f keeps its
# crossbar a few pixels past the split, inside the second f's stem, so no seam
# shows at rest.
FF_SPLIT = 395.61
FF_BAR = (-60.5, -44.0)  # the crossbar's top and bottom, with a little margin
FF_BAR_OVERLAP = 3.0


def rgb(hex_value):
    return [((hex_value >> 16) & 0xFF) / 255, ((hex_value >> 8) & 0xFF) / 255, (hex_value & 0xFF) / 255]


# Caffy design-system tokens.
INK = rgb(0x1C1C1C)
RED = rgb(0xE5533D)       # record-red
TEAL = rgb(0x7FB7A4)      # sleeve-teal
MUSTARD = rgb(0xF2B545)   # sunset-mustard

# ---------------------------------------------------------------- values


def static(value):
    return {"a": 0, "k": value}


def ease(out_x, out_y, in_x, in_y):
    return {"o": {"x": [out_x], "y": [out_y]}, "i": {"x": [in_x], "y": [in_y]}}


EASE = ease(0.42, 0, 0.58, 1)
EASE_OUT = ease(0.2, 0, 0.3, 1)
# A ball thrown up slows to its peak, then speeds up on the way down.
RISE = ease(0.33, 0.67, 0.67, 1)
FALL = ease(0.33, 0, 0.67, 0.33)
LINEAR = ease(0, 0, 1, 1)


def anim(keys, easing=EASE):
    """keys: [(frame, value)] or [(frame, value, easing)]. Each key's easing
    runs from it to the next key. Frames must ascend; a key at the same frame
    as the one before it replaces that one (the first letter starts at 0)."""
    deduped = []
    for key in keys:
        if deduped and deduped[-1][0] == key[0]:
            deduped.pop()
        deduped.append(key)
    keys = deduped
    frames = []
    for index, key in enumerate(keys):
        t, value = key[0], key[1]
        if index:
            assert t > keys[index - 1][0], "keyframes out of order at %s" % t
        frame = {"t": t, "s": value if isinstance(value, list) else [value]}
        if index < len(keys) - 1:
            frame.update(key[2] if len(key) > 2 else easing)
        frames.append(frame)
    return {"a": 1, "k": frames}


def transform(position=(0, 0), anchor=(0, 0), scale=(100, 100), opacity=100, rotation=0):
    def value(v, dims):
        if isinstance(v, dict):
            return v
        if dims == 1:
            return static(v)
        return static(list(v) + [0] * (dims - len(v)))

    return {
        "o": value(opacity, 1),
        "r": value(rotation, 1),
        "p": value(position, 3),
        "a": value(anchor, 3),
        "s": value(scale, 3),
    }


# ---------------------------------------------------------------- shapes


def fill(color, name="Fill"):
    c = color if isinstance(color, dict) else static(color + [1])
    return {"ty": "fl", "nm": name, "c": c, "o": static(100), "r": 1, "bm": 0}


def group(name, items):
    return {"ty": "gr", "nm": name, "it": items + [{
        "ty": "tr", "p": static([0, 0]), "a": static([0, 0]), "s": static([100, 100]), "r": static(0),
        "o": static(100), "sk": static(0), "sa": static(0)}]}


def shape(vertices, ins, outs, closed=True):
    return {"v": vertices, "i": ins, "o": outs, "c": closed}


def path(value, name="Path"):
    return {"ty": "sh", "nm": name, "ks": value if "a" in value else static(value)}


def contour_shape(contour):
    """One glyph contour (M, L, Q, C, Z from CoreText) as a Lottie bezier.
    Quadratics are raised to cubics."""
    vertices, ins, outs = [], [], []
    for element in contour:
        op, pts = element["op"], element["p"]
        if op in ("M", "L"):
            vertices.append(pts[0])
            ins.append([0, 0])
            outs.append([0, 0])
        elif op == "Q":
            (cx, cy), (x, y) = pts
            px, py = vertices[-1]
            outs[-1] = [(cx - px) * 2 / 3, (cy - py) * 2 / 3]
            vertices.append([x, y])
            ins.append([(cx - x) * 2 / 3, (cy - y) * 2 / 3])
            outs.append([0, 0])
        elif op == "C":
            (c1x, c1y), (c2x, c2y), (x, y) = pts
            px, py = vertices[-1]
            outs[-1] = [c1x - px, c1y - py]
            vertices.append([x, y])
            ins.append([c2x - x, c2y - y])
            outs.append([0, 0])
    # A closed contour often ends back on its start point: fold it in.
    if len(vertices) > 1 and vertices[0] == vertices[-1]:
        ins[0] = ins.pop()
        vertices.pop()
        outs.pop()
    return shape([[round(a, 2) for a in v] for v in vertices],
                 [[round(a, 2) for a in v] for v in ins],
                 [[round(a, 2) for a in v] for v in outs])


def pebble_shape(w, h, seed):
    """A flattened, slightly lopsided oval whose base sits on y = 0, centred on
    x = 0, so it scales from where it rests."""
    k = 0.5523
    lean = (seed % 3 - 1) * 0.08 * w      # the top leans a touch left or right
    belly = 0.06 * h * (1 if seed % 2 else -1)
    top = [lean, -h]
    right = [w / 2, -h * 0.45 + belly]
    bottom = [-lean * 0.3, 0]
    left = [-w / 2, -h * 0.5 - belly]
    vertices = [top, right, bottom, left]
    ins = [[-w / 2 * k, 0], [0, -h * 0.55 * k], [w / 2 * k, 0], [0, h * 0.5 * k]]
    outs = [[w / 2 * k, 0], [0, h * 0.45 * k], [-w / 2 * k, 0], [0, -h * 0.5 * k]]
    return shape(vertices, ins, outs)


# ---------------------------------------------------------------- layers


class Timeline:
    def __init__(self):
        self.layers = []  # bottom first

    def add(self, layer):
        layer["ind"] = len(self.layers) + 1
        self.layers.append(layer)
        return layer["ind"]


def shape_layer(name, items, ks):
    return {"ddd": 0, "ty": 4, "nm": name, "sr": 1, "ks": ks, "ao": 0,
            "ip": 0, "op": END + 1, "st": 0, "bm": 0, "shapes": items}


# ---------------------------------------------------------------- the letters


def letters():
    """The five letters, splitting the ff ligature. Each: char, the contours
    it draws, and its own left/right edges for the bloom mask (None = open)."""
    out = []
    for glyph in GLYPHS["glyphs"]:
        shapes_ = [contour_shape(c) for c in glyph["contours"]]
        x0, y0, x1, y1 = glyph["bounds"]
        if glyph["char"] == "f" and x1 - x0 > 160:
            out.append({"char": "f", "shapes": shapes_, "bounds": [x0, y0, FF_SPLIT, y1],
                        "clip": (None, FF_SPLIT), "tab": True})
            out.append({"char": "f", "shapes": shapes_, "bounds": [FF_SPLIT, y0, x1, y1],
                        "clip": (FF_SPLIT, None), "tab": False})
        else:
            out.append({"char": glyph["char"], "shapes": shapes_, "bounds": [x0, y0, x1, y1],
                        "clip": (None, None), "tab": False})
    assert len(out) == 5, "expected five letters, got %d" % len(out)
    return out


def mask_edges(letter):
    x0, _, x1, _ = letter["bounds"]
    left = letter["clip"][0] if letter["clip"][0] is not None else x0 - 40
    right = letter["clip"][1] if letter["clip"][1] is not None else x1 + 40
    return left, right


def mask_dome(letter):
    """How far the dome's handles pull its top edge up."""
    left, right = mask_edges(letter)
    return 0.5 * (right - left)


def mask_shape(letter, top):
    """The bloom mask at one moment: everything below a domed top edge whose
    corners are at `top`, cut to the letter's own side of the ff split. Its
    bottom stays far below, so the mask only ever trims the letter's top."""
    left, right = mask_edges(letter)
    bottom = top + 400
    dome = mask_dome(letter)

    def clamp(y):
        return max(y, top)

    vertices = [[left, bottom], [right, bottom]]
    if letter["tab"]:
        bar_top, bar_bottom = FF_BAR
        tab = right + FF_BAR_OVERLAP
        vertices += [[right, clamp(bar_bottom)], [tab, clamp(bar_bottom)],
                     [tab, clamp(bar_top)], [right, clamp(bar_top)]]
    vertices += [[right, top], [left, top]]
    ins = [[0, 0] for _ in vertices]
    outs = [[0, 0] for _ in vertices]
    # The top edge runs right to left, bowed up into a dome.
    outs[-2] = [0, -dome]
    ins[-1] = [0, -dome]
    return shape([[round(a, 2) for a in v] for v in vertices], ins, outs)


# Each letter's pace: when its pebble lands, its hops' length (frames) and
# height (px), the hops after the first shrinking by `decay`.
PEBBLES = [RED, TEAL, MUSTARD, TEAL, RED]
STAGGER = 6   # frames between pebbles
POP = 12      # a pebble's pop, before its letter starts to grow
BLOOM = 32    # the letter's growth
HOPS = [
    # first hop length, height, number of hops, decay
    (19, 40, 3, 0.72),   # c: quick and springy
    (25, 34, 2, 0.60),   # a: slower, heavier
    (21, 46, 3, 0.68),   # f
    (28, 30, 2, 0.62),   # f: the lazy one
    (17, 38, 3, 0.75),   # y: quickest
]


def squash(amount):
    """Wider and shorter by `amount` (0.1 = 10%), keeping roughly the area."""
    return [100 * (1 + amount), 100 * (1 - amount)]


def letter_motion(index, letter):
    """Position (relative y) and scale keyframes for one letter: the bloom
    grow, then its hops, ending at rest well before END."""
    start = index * STAGGER
    bloom_from, bloom_to = start + POP, start + POP + BLOOM
    length, height, count, decay = HOPS[index]

    # Fully grown, it crouches (squash) and springs off.
    takeoff = bloom_to + 5
    y = [(0, 0, LINEAR), (takeoff, 0, RISE)]
    s = [(0, [70, 70]), (bloom_from, [70, 70], EASE_OUT), (bloom_to - 6, [103, 104], EASE),
         (bloom_to, [100, 100], EASE_OUT), (takeoff, squash(0.12), EASE_OUT)]

    for hop in range(count):
        half = length / 2
        peak, land = takeoff + half, takeoff + length
        stretch = 0.09 * height / 40
        y += [(round(peak, 1), -height, FALL), (round(land, 1), 0, LINEAR)]
        s += [(round(takeoff + min(4, half * 0.4), 1), squash(-stretch), EASE),
              (round(peak, 1), [100, 100], EASE),
              (round(land - 1, 1), squash(-stretch * 0.8), EASE_OUT)]
        # On the ground for a few frames, squashed by the landing.
        contact = 3 + round(2 * height / 40)
        s.append((round(land + contact / 2, 1), squash(0.15 * height / 40), EASE))
        takeoff = land + contact
        if hop < count - 1:
            y.append((round(takeoff, 1), 0, RISE))
            s.append((round(takeoff, 1), squash(0.06 * height / 40), EASE_OUT))
        length *= decay * 1.12
        height *= decay
    # Settle: a soft overshoot back up, then rest.
    rest = takeoff + 10
    y.append((round(rest, 1), 0))
    s += [(round(takeoff + 4, 1), squash(-0.025), EASE), (round(rest, 1), [100, 100])]
    assert rest < END - 8, "letter %d is still moving at the end" % index
    return y, s


def letter_layer(index, letter):
    x0, _, x1, _ = letter["bounds"]
    centre = (x0 + x1) / 2
    start = index * STAGGER
    bloom_from, bloom_to = start + POP, start + POP + BLOOM
    ys, scales = letter_motion(index, letter)
    position = anim([(k[0], [PEN + centre, BASELINE + k[1]]) + tuple(k[2:]) for k in ys])
    _, y0, _, y1 = letter["bounds"]
    # The dome bulges up 3/4 of its handle above its corners: start with the
    # whole dome below the letter, end with the corners above it.
    hidden, shown = y1 + 0.75 * mask_dome(letter) + 4, y0 - 12
    layer = shape_layer("Letter %s %d" % (letter["char"], index + 1), [
        group("Letter", [path(s, "Outline %d" % (n + 1)) for n, s in enumerate(letter["shapes"])]
              + [fill(INK, "Letter Fill")]),
    ], transform(position=position, anchor=(centre, 0), scale=anim(scales)))
    layer["hasMask"] = True
    layer["masksProperties"] = [{
        "nm": "Bloom", "mode": "a", "inv": False, "o": static(100), "x": static(0),
        "pt": anim([
            (0, [mask_shape(letter, hidden)]),
            (bloom_from, [mask_shape(letter, hidden)], EASE_OUT),
            (bloom_to, [mask_shape(letter, shown)]),
        ]),
    }]
    return layer


def pebble_layer(index, letter):
    x0, _, x1, _ = letter["bounds"]
    centre = (x0 + x1) / 2
    width = min(96, 0.74 * (x1 - x0))
    start = index * STAGGER
    bloom_from = start + POP
    color = PEBBLES[index]
    return shape_layer("Pebble %d" % (index + 1), [
        group("Pebble", [path(pebble_shape(width, width * 0.5, index)),
                         fill(anim([(0, color + [1]), (bloom_from + 2, color + [1]),
                                    (bloom_from + 14, INK + [1])]), "Pebble Fill")]),
    ], transform(
        position=(PEN + centre, BASELINE + 2),
        scale=anim([
            (0, [0, 0]), (start, [0, 0], EASE_OUT), (start + 6, [118, 112], EASE),
            (start + 9, [94, 104], EASE), (start + POP, [100, 100]),
            (bloom_from + 4, [100, 100], EASE), (bloom_from + 18, [130, 30]),
        ]),
        opacity=anim([(0, 100), (bloom_from + 10, 100, EASE), (bloom_from + 18, 0)]),
    ))


def build():
    tl = Timeline()
    parts = letters()
    # Pebbles under the letters, so the ink grows over them.
    for index, letter in enumerate(parts):
        tl.add(pebble_layer(index, letter))
    for index, letter in enumerate(parts):
        tl.add(letter_layer(index, letter))

    return {
        "v": "5.9.0",
        "fr": FPS,
        "ip": 0,
        "op": END + 1,
        "w": COMP_W,
        "h": COMP_H,
        "nm": "CaffyBloom",
        "ddd": 0,
        "assets": [],
        # Lottie draws the first layer on top.
        "layers": list(reversed(tl.layers)),
        "markers": [
            {"tm": 0, "cm": "play", "dr": END},
            {"tm": END, "cm": "still", "dr": 0},
        ],
    }


def main():
    out = os.path.join(HERE, "..", "..", "Caffy", "Resources", "CaffyBloom.json")
    with open(out, "w") as file:
        json.dump(build(), file, separators=(",", ":"))
    print("Wrote %s (%d x %d, pen at %d, baseline at %d)"
          % (os.path.normpath(out), COMP_W, COMP_H, PEN, BASELINE))


if __name__ == "__main__":
    main()
