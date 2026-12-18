#!/usr/bin/env python3
"""Writes Caffy/Resources/RecordSleeveLaunch.json, the Lottie animation on the
launch screen (`CaffyLaunch.swift`).

The app icon comes to life, drawn in the icon's own 1024 x 1024 space:

  0-0.45s     the black record slides out of the teal sleeve, up and to the
              right, overshooting a touch; the sleeve gives way to the left
  0.45-1.05s  the record spins one full turn while the sleeve's dashed circle
              draws itself on, dash by dash
  1.05-1.4s   the record settles with a small wobble and comes to rest, as in
              the icon (the app pops the "caffy" wordmark in here)

The paper is not drawn: the app paints it, then fades it away with the art.

Markers:
  play   frames 0-84, the whole animation
  still  frame 84, the finished icon, shown instead with Reduce Motion

Standard library only. Run from anywhere:
    python3 tools/record-sleeve/generate.py
"""

import json
import math
import os

W, H, FPS = 1024, 1024, 60
END = 84  # 1.4 s

# Timing, in frames.
SLIDE = (4, 24, 30)      # leaves, overshoots, settles in place
SPIN = (27, 60)          # one full turn
SETTLE = (60, 72, END)   # overshoot back, then rest
DASHES = (27, 63)        # the dashed circle draws on


def rgb(hex_value):
    return [((hex_value >> 16) & 0xFF) / 255, ((hex_value >> 8) & 0xFF) / 255, (hex_value & 0xFF) / 255]


# Caffy design-system tokens.
INK = rgb(0x1C1C1C)            # ink, line
PAPER = rgb(0xEFE4CF)          # paper: grooves, the label ring
CARD = rgb(0xFBF7EE)           # card: polaroid frame, inner sleeve
RED = rgb(0xE5533D)            # record-red
TEAL = rgb(0x7FB7A4)           # sleeve-teal
MUSTARD = rgb(0xF2B545)        # sunset-mustard
SOFT = rgb(0x5C564C)           # ink-soft, for the inner sleeve's pencil line
TAPE = rgb(0xE4E6E1)
TAPE_EDGE = rgb(0xA9B0AA)

OUTLINE = 22  # the icon's marker stroke

# ---------------------------------------------------------------- values


def static(value):
    return {"a": 0, "k": value}


def ease(out_x, in_x):
    return {"o": {"x": [out_x], "y": [0]}, "i": {"x": [in_x], "y": [1]}}


EASE = ease(0.42, 0.58)
EASE_OUT = ease(0.2, 0.3)
EASE_IN_OUT_STRONG = ease(0.55, 0.25)


def anim(keys, easing=EASE):
    """keys: [(frame, value)] or [(frame, value, easing)]. Each key's easing
    runs from it to the next key."""
    frames = []
    for index, key in enumerate(keys):
        t, value = key[0], key[1]
        value = value if isinstance(value, list) else [value]
        frame = {"t": t, "s": value}
        if index < len(keys) - 1:
            frame.update(key[2] if len(key) > 2 else easing)
        frames.append(frame)
    return {"a": 1, "k": frames}


def transform(position=(0, 0), anchor=(0, 0), scale=100, opacity=100, rotation=0):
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
        "s": value([scale, scale], 3),
    }


# ---------------------------------------------------------------- shapes


def fill(color, opacity=100, name="Fill"):
    return {"ty": "fl", "nm": name, "c": static(color + [1]), "o": static(opacity), "r": 1, "bm": 0}


def stroke(color, width, opacity=100, name="Stroke"):
    # Round caps and joins, like a marker.
    return {"ty": "st", "nm": name, "c": static(color + [1]), "o": static(opacity), "w": static(width),
            "lc": 2, "lj": 2, "ml": 4, "bm": 0}


def trim(end, name="Draw"):
    return {"ty": "tm", "nm": name, "s": static(0), "e": end, "o": static(0), "m": 1}


def group(name, items, offset=(0, 0)):
    """offset nudges the whole group, for the icon's slightly off-register fills."""
    return {"ty": "gr", "nm": name, "it": items + [{
        "ty": "tr", "p": static(list(offset)), "a": static([0, 0]), "s": static([100, 100]), "r": static(0),
        "o": static(100), "sk": static(0), "sa": static(0)}]}


def bezier(vertices, ins, outs, closed):
    return {"ty": "sh", "nm": "Path", "ks": static({"v": vertices, "i": ins, "o": outs, "c": closed})}


def wobbly_quad(corners, bow=5):
    """A four-sided shape whose sides bow out a little, alternately, so it
    looks drawn by hand rather than ruled."""
    vertices, ins, outs = [], [], []
    n = len(corners)
    for j in range(n):
        vertices.append(list(corners[j]))
        ins.append([0, 0])
        outs.append([0, 0])
    for j in range(n):
        a, b = corners[j], corners[(j + 1) % n]
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        # Outward normal for a clockwise (screen) polygon.
        nx, ny = dy / length, -dx / length
        side = bow if j % 2 == 0 else -bow * 0.6
        outs[j] = [dx / 3 + nx * side, dy / 3 + ny * side]
        ins[(j + 1) % n] = [-dx / 3 + nx * side, -dy / 3 + ny * side]
    return bezier(vertices, ins, outs, True)


def line(points):
    zeros = [[0, 0] for _ in points]
    return bezier([list(p) for p in points], zeros, zeros, False)


def arc(cx, cy, r, start_deg, end_deg, closed=False):
    """An arc, clockwise on screen (y down) from start to end, as cubic
    beziers of at most 90 degrees each."""
    sweep = end_deg - start_deg
    pieces = max(1, int(math.ceil(abs(sweep) / 90)))
    step = math.radians(sweep / pieces)
    k = 4 / 3 * math.tan(step / 4)
    vertices, ins, outs = [], [], []
    for j in range(pieces + 1):
        a = math.radians(start_deg) + step * j
        x, y = cx + r * math.cos(a), cy + r * math.sin(a)
        # Tangent along the direction of travel.
        tx, ty = -math.sin(a) * r * k, math.cos(a) * r * k
        vertices.append([x, y])
        ins.append([-tx, -ty])
        outs.append([tx, ty])
    if closed:
        vertices.pop()
        ins[0] = ins.pop()
        outs.pop()
    return bezier(vertices, ins, outs, closed)


def circle(cx, cy, r):
    return {"ty": "el", "nm": "Circle", "d": 1, "p": static([cx, cy]), "s": static([r * 2, r * 2])}


def wave(x0, y0, x1, y1, humps=2, amplitude=12):
    """A hand-drawn squiggle from (x0, y0) to (x1, y1)."""
    segments = humps * 2
    vertices, ins, outs = [], [], []
    for j in range(segments + 1):
        f = j / segments
        vertices.append([x0 + (x1 - x0) * f, y0 + (y1 - y0) * f])
    span = (x1 - x0) / segments
    for j in range(segments + 1):
        # Alternate up and down humps by tilting each vertex's handles.
        lift = -amplitude if j % 2 == 0 else amplitude
        ins.append([-span / 2, lift])
        outs.append([span / 2, -lift])
    return bezier(vertices, ins, outs, False)


# ---------------------------------------------------------------- layers


class Timeline:
    def __init__(self):
        self.layers = []  # bottom first

    def add(self, layer):
        layer["ind"] = len(self.layers) + 1
        self.layers.append(layer)
        return layer["ind"]


def base_layer(kind, name, ks, parent=None):
    layer = {"ddd": 0, "ty": kind, "nm": name, "sr": 1, "ks": ks, "ao": 0,
             "ip": 0, "op": END + 1, "st": 0, "bm": 0}
    if parent is not None:
        layer["parent"] = parent
    return layer


def shapes(tl, name, items, ks=None, parent=None):
    layer = base_layer(4, name, ks or transform(), parent)
    layer["shapes"] = items
    return tl.add(layer)


# ---------------------------------------------------------------- the art

# Where the record rests, as in the icon, and where it starts: tucked
# inside the sleeve, which itself starts nudged right so the pair is centred.
RECORD_REST = (745, 345)
RECORD_RADIUS = 255
RIG_START = (120, -40)
RECORD_START = (410 + RIG_START[0], 600 + RIG_START[1])
OVERSHOOT = (762, 330)

SLEEVE = [(82, 372), (630, 312), (712, 850), (160, 915)]
INNER_SLEEVE = [(118, 262), (500, 238), (505, 372), (118, 380)]
POLAROID = [(198, 425), (512, 418), (522, 788), (206, 792)]
PHOTO = [(232, 455), (486, 452), (490, 690), (230, 688)]
TAPE_QUAD = [(288, 405), (412, 388), (420, 432), (298, 452)]

DASH_CENTRE = (450, 560)
DASH_RADIUS = 178
DASH_COUNT = 14
DASH_SWEEP = 15  # degrees of each dash; the rest of its slot is gap


def record_items():
    """The record, centred on (0, 0) so it spins about its middle."""
    grooves = [
        (195, 200, 250, 10),
        (150, 212, 244, 10),
        (200, 300, 332, 12),
        (198, 12, 45, 12),
    ]
    items = [group("Disc", [circle(0, 0, RECORD_RADIUS), fill(INK)])]
    for index, (r, a0, a1, width) in enumerate(grooves):
        items.append(group("Groove %d" % (index + 1), [arc(0, 0, r, a0, a1), stroke(PAPER, width)]))
    items += [
        # Red label, printed a little off the cream ring, like the icon.
        group("Label", [circle(0, 0, 80), fill(RED)], offset=(10, 12)),
        group("Label ring", [circle(0, 0, 86), stroke(PAPER, 11)]),
        group("Label wiggle", [wave(-42, 40, 34, 40, humps=2, amplitude=9), stroke(INK, 8)]),
        group("Hole", [circle(-8, 0, 16), fill(PAPER)]),
    ]
    # Lottie draws the first item on top.
    return list(reversed(items))


def sleeve_items():
    items = [
        # The teal sits a touch right of its outline, as printed in the icon.
        group("Teal", [wobbly_quad(SLEEVE), fill(TEAL)], offset=(10, 0)),
        group("Outline", [wobbly_quad(SLEEVE), stroke(INK, OUTLINE)]),
        group("Shine 1", [line([(128, 448), (176, 398)]), stroke(CARD, 9, opacity=55)]),
        group("Shine 2", [line([(150, 474), (192, 428)]), stroke(CARD, 9, opacity=55)]),
        group("Wiggle 1", [wave(562, 792, 680, 776, humps=2, amplitude=9), stroke(INK, 9)]),
        group("Wiggle 2", [wave(600, 826, 656, 820, humps=1, amplitude=7), stroke(INK, 9)]),
    ]
    return list(reversed(items))


def inner_sleeve_items():
    items = [
        group("Paper", [wobbly_quad(INNER_SLEEVE, bow=3), fill(CARD)]),
        group("Outline", [wobbly_quad(INNER_SLEEVE, bow=3), stroke(INK, OUTLINE)]),
        group("Pencil line", [line([(185, 298), (378, 290)]), stroke(SOFT, 10, opacity=40)]),
    ]
    return list(reversed(items))


def dash_items():
    """One group per dash, each drawn on in turn, clockwise from the top."""
    start, end = DASHES
    slot = 360 / DASH_COUNT
    per_dash = (end - start) / DASH_COUNT
    draw = 5  # frames for one dash to draw
    items = []
    for index in range(DASH_COUNT):
        a0 = -90 + slot * index
        t0 = round(start + per_dash * index)
        t1 = min(t0 + draw, end)
        items.append(group("Dash %d" % (index + 1), [
            arc(DASH_CENTRE[0], DASH_CENTRE[1], DASH_RADIUS, a0, a0 + DASH_SWEEP),
            trim(anim([(0, 0), (t0, 0), (t1, 100)])),
            stroke(CARD, 12, opacity=50),
        ]))
    return items


def polaroid_items():
    sun_c, sun_r = (360, 636), 66
    items = [
        group("Frame", [wobbly_quad(POLAROID, bow=4), fill(CARD)]),
        group("Frame outline", [wobbly_quad(POLAROID, bow=4), stroke(INK, OUTLINE)]),
        group("Sunset", [wobbly_quad(PHOTO, bow=3), fill(MUSTARD)], offset=(8, 6)),
        group("Sun", [arc(sun_c[0], sun_c[1], sun_r, 180, 360), fill(RED)], offset=(8, 8)),
        group("Sun outline", [arc(sun_c[0], sun_c[1], sun_r, 180, 360), stroke(INK, 18)]),
        group("Horizon", [line([(234, 640), (488, 634)]), stroke(INK, 18)]),
        group("Photo outline", [wobbly_quad(PHOTO, bow=3), stroke(INK, 20)]),
        group("Caption wiggle", [wave(240, 735, 364, 731, humps=2, amplitude=9), stroke(INK, 9)]),
        group("Tape", [wobbly_quad(TAPE_QUAD, bow=2), fill(TAPE, opacity=82), stroke(TAPE_EDGE, 4, opacity=60)]),
    ]
    return list(reversed(items))


def build():
    tl = Timeline()
    leave, overshoot, land = SLIDE

    # The record: slides out, spins once, settles.
    tl.add(dict(base_layer(4, "Record", transform(
        position=anim([
            (0, list(RECORD_START), EASE),
            (leave, list(RECORD_START), EASE_OUT),
            (overshoot, list(OVERSHOOT), EASE),
            (land, list(RECORD_REST)),
        ]),
        rotation=anim([
            (0, 0, EASE),
            (SPIN[0], 0, EASE_IN_OUT_STRONG),
            (SPIN[1], 370, EASE),
            (SETTLE[1], 357, EASE),
            (SETTLE[2], 360),
        ]),
    )), shapes=record_items()))

    # Everything else moves together, nudged left as the record pulls free.
    rig = tl.add(base_layer(3, "Sleeve rig", transform(position=anim([
        (0, list(RIG_START), EASE),
        (leave, list(RIG_START), EASE_OUT),
        (land, [0, 0]),
    ]))))
    shapes(tl, "InnerSleeve", inner_sleeve_items(), parent=rig)
    shapes(tl, "Sleeve", sleeve_items(), parent=rig)
    shapes(tl, "DashedCircle", dash_items(), parent=rig)
    shapes(tl, "Polaroid", polaroid_items(), parent=rig)

    return {
        "v": "5.9.0",
        "fr": FPS,
        "ip": 0,
        "op": END + 1,
        "w": W,
        "h": H,
        "nm": "RecordSleeveLaunch",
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
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, "..", "..", "Caffy", "Resources", "RecordSleeveLaunch.json")
    with open(out, "w") as file:
        json.dump(build(), file, separators=(",", ":"))
    print("Wrote", os.path.normpath(out))


if __name__ == "__main__":
    main()
