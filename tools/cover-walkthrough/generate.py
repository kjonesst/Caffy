#!/usr/bin/env python3
"""Writes Caffy/Resources/CoverWalkthrough.json, the Lottie animation in the
cover guide that shows how to set a playlist's cover in Apple Music.

It acts out the steps from a screen recording of the real flow, simplified
and in Caffy's colours:

  step1      playlist -> tap ... -> menu -> tap Edit
  step2      edit sheet -> tap the cover -> menu -> tap Choose Photo
  step3      picker -> tap Collections -> swipe the albums -> tap Caffinated
  step4      Caffinated grid -> tap the photo -> preview -> Choose -> tick
  noAlbum    (no Caffinated album) picker on Photos -> tap the photo
  step4Choose  the end of step4, from the preview: used after noAlbum

The app (CoverWalkthrough.swift) plays one marker at a time, and replaces:
  - the image asset "cover" with the era's photo,
  - text layers named "PlaylistTitle" and "AlbumTitle",
  - fills named "AccentFill" with the era's tape colour,
  - fonts "CaffyDisplay" / "CaffyDisplayBold" with Bricolage Grotesque.

Standard library only. Run from anywhere:
    python3 tools/cover-walkthrough/generate.py
"""

import json
import os

W, H, FPS = 300, 600, 60

# Markers: name -> (start frame, duration in frames).
MARKERS = {
    "step1": (0, 180),
    "step2": (180, 180),
    "step3": (360, 180),
    "step4": (540, 240),
    "step4Choose": (610, 170),
    "noAlbum": (780, 180),
}
# A still frame for each step, shown instead when Reduce Motion is on.
KEY_FRAMES = {"step1Key": 128, "step2Key": 302, "step3Key": 508, "step4Key": 762, "noAlbumKey": 900}
TOTAL = 960


def rgb(hex_value):
    return [((hex_value >> 16) & 0xFF) / 255, ((hex_value >> 8) & 0xFF) / 255, (hex_value & 0xFF) / 255]


CREAM = rgb(0xFFF7EA)
PAPER = rgb(0xF3E9D8)
WHITE = rgb(0xFFFFFF)
INK = rgb(0x2E1C12)
SOFT_INK = rgb(0x6A5644)
HAIRLINE = rgb(0xEADCC6)
TILE = rgb(0xE4D6C0)
GREY = rgb(0xEFEAE2)
BLACK = rgb(0x120B07)
# Replaced at runtime with the era's tape colour.
ACCENT = rgb(0xF4CD82)
TILE_SHADES = [rgb(c) for c in (0xD9C7AC, 0xC9B79C, 0xE2D3BB, 0xBFAE95, 0xD3BFA2, 0xCDBBA0, 0xE0CFB4, 0xC4B196)]

# ---------------------------------------------------------------- values


def static(value):
    return {"a": 0, "k": value}


EASE = {"i": {"x": [0.42], "y": [1]}, "o": {"x": [0.58], "y": [0]}}
EASE_OUT = {"i": {"x": [0.2], "y": [1]}, "o": {"x": [0.3], "y": [0]}}
LINEAR = {"i": {"x": [1], "y": [1]}, "o": {"x": [0], "y": [0]}}


def anim(keys, ease=EASE):
    """keys: [(frame, value)], value a number or list. Eases between keys."""
    frames = []
    for index, (t, value) in enumerate(keys):
        value = value if isinstance(value, list) else [value]
        frame = {"t": t, "s": value}
        if index < len(keys) - 1:
            frame.update(ease)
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
        "s": value(scale if not isinstance(scale, (int, float)) else [scale, scale], 3),
    }


def visible_between(start, end, fade=8):
    """Opacity 0 -> 100 at start, 100 -> 0 at end."""
    keys = [(start, 0), (start + fade, 100)]
    if end is not None:
        keys += [(end - fade, 100), (end, 0)]
    return anim(keys)


# ---------------------------------------------------------------- layers


# Precomps, by id. Lottie doesn't pass a parent's opacity on to its
# children, so anything that fades as a whole is a precomp.
ASSETS = []


class Timeline:
    def __init__(self):
        self.layers = []  # bottom first
        self.next_index = 1

    def add(self, layer):
        layer["ind"] = self.next_index
        self.next_index += 1
        self.layers.append(layer)
        return layer["ind"]


def precomp(tl, name, ip, op, build_children, ks=None):
    """A group of layers that moves, scales and fades together. Its own
    timeline runs on the same frames as the main one."""
    inner = Timeline()
    build_children(inner)
    asset_id = "comp_%d" % len(ASSETS)
    ASSETS.append({"id": asset_id, "layers": list(reversed(inner.layers))})
    layer = base_layer(0, name, ip, op, ks or transform())
    layer.update({"refId": asset_id, "w": W, "h": H})
    return tl.add(layer)


def base_layer(kind, name, ip, op, ks, parent=None):
    layer = {"ddd": 0, "ty": kind, "nm": name, "sr": 1, "ks": ks, "ao": 0, "ip": ip, "op": op, "st": 0, "bm": 0}
    if parent is not None:
        layer["parent"] = parent
    return layer


def fill(color, name="Fill", opacity=100):
    return {"ty": "fl", "nm": name, "c": static(color + [1]), "o": static(opacity), "r": 1, "bm": 0}


def stroke(color, width, name="Stroke", opacity=100):
    return {"ty": "st", "nm": name, "c": static(color + [1]), "o": static(opacity), "w": static(width),
            "lc": 2, "lj": 2, "ml": 4, "bm": 0}


def group(name, items):
    return {"ty": "gr", "nm": name, "it": items + [{
        "ty": "tr", "p": static([0, 0]), "a": static([0, 0]), "s": static([100, 100]), "r": static(0),
        "o": static(100), "sk": static(0), "sa": static(0)}]}


def rect_item(x, y, w, h, r=0):
    return {"ty": "rc", "nm": "Rect", "d": 1, "p": static([x, y]), "s": static([w, h]), "r": static(r)}


def ellipse_item(x, y, d):
    return {"ty": "el", "nm": "Ellipse", "d": 1, "p": static([x, y]), "s": static([d, d])}


def path_item(points, closed=False):
    zeros = [[0, 0] for _ in points]
    return {"ty": "sh", "nm": "Path", "ks": static({"i": zeros, "o": zeros, "v": points, "c": closed})}


def shapes(tl, name, ip, op, items, ks=None, parent=None):
    layer = base_layer(4, name, ip, op, ks or transform(), parent)
    layer["shapes"] = items
    return tl.add(layer)


def box(tl, name, ip, op, x, y, w, h, color, r=0, ks=None, parent=None, accent=False):
    return shapes(tl, name, ip, op, [group(name, [rect_item(x, y, w, h, r),
                                                  fill(color, "AccentFill" if accent else "Fill")])], ks, parent)


def text(tl, name, ip, op, value, x, y, size, color, bold=False, justify=2, ks=None, parent=None):
    layer = base_layer(5, name, ip, op, ks or transform(position=(x, y)), parent)
    layer["t"] = {
        "d": {"k": [{"s": {"s": size, "f": "CaffyDisplayBold" if bold else "CaffyDisplay", "t": value, "j": justify,
                           "tr": 0, "lh": size * 1.2, "ls": 0, "fc": color}, "t": 0}]},
        "p": {}, "m": {"g": 1, "a": static([0, 0])}, "a": [],
    }
    return tl.add(layer)


def null(tl, name, ip, op, ks):
    return tl.add(base_layer(3, name, ip, op, ks))


def photo(tl, name, ip, op, x, y, size, ks=None, parent=None):
    scale = size / 300 * 100
    layer = base_layer(2, name, ip, op, ks or transform(position=(x, y), anchor=(150, 150), scale=scale), parent)
    layer["refId"] = "cover"
    return tl.add(layer)


def placed(x, y, opacity=100):
    return transform(position=(x, y), opacity=opacity)


# ---------------------------------------------------------------- pieces
# Every piece draws into a timeline `tl`, in the 300 x 600 screen's space.


def song_rows(tl, ip, op, top, with_circle=False):
    for row in range(3):
        y = top + row * 44
        if with_circle:
            shapes(tl, "Row circle", ip, op, [group("c", [ellipse_item(26, y, 16), stroke(SOFT_INK, 1.5)])])
        x0 = 56 if with_circle else 24
        box(tl, "Row art", ip, op, x0 + 16, y, 32, 32, TILE_SHADES[row], r=3)
        box(tl, "Row title", ip, op, x0 + 90, y - 6, 100, 7, SOFT_INK, r=3.5)
        box(tl, "Row artist", ip, op, x0 + 75, y + 7, 70, 6, HAIRLINE, r=3)


def playlist_screen(tl, ip, op, with_photo, ks):
    """The playlist page: back, ..., cover, title, Play, songs."""
    def children(c):
        box(c, "Playlist bg", ip, op, 150, 300, W, H, PAPER)
        shapes(c, "Back", ip, op, [group("b", [ellipse_item(32, 44, 30), fill(WHITE)])])
        shapes(c, "Back chevron", ip, op, [group("c", [path_item([[35, 36], [28, 44], [35, 52]]), stroke(INK, 2.2)])])
        box(c, "More pill", ip, op, 262, 44, 46, 30, WHITE, r=15)
        for dot in range(3):
            shapes(c, "More dot", ip, op, [group("d", [ellipse_item(252 + dot * 10, 44, 4.5), fill(INK)])])
        box(c, "Cover", ip, op, 150, 180, 170, 170, TILE, r=10)
        if with_photo:
            photo(c, "Cover photo", ip, op, 150, 180, 170)
        else:
            shapes(c, "Note", ip, op, [group("n", [ellipse_item(140, 196, 18), fill(SOFT_INK)]),
                                        group("s", [rect_item(148, 176, 4, 42), fill(SOFT_INK)])])
        text(c, "PlaylistTitle", ip, op, "Your era", 150, 300, 19, INK, bold=True)
        text(c, "Byline", ip, op, "Caffy", 150, 322, 13, SOFT_INK)
        box(c, "Play", ip, op, 150, 360, 110, 34, INK, r=17)
        # A drawn triangle: the \u25B6 character can draw as an emoji.
        shapes(c, "Play glyph", ip, op, [group("p", [path_item([[118, 354], [128, 360], [118, 366]], closed=True),
                                                     fill(CREAM)])])
        text(c, "Play label", ip, op, "Play", 158, 365, 14, CREAM, bold=True)
        song_rows(c, ip, op, 420)
    return precomp(tl, "Playlist", ip, op, children, ks)


def edit_screen(tl, ip, op, with_photo, ks):
    """Apple Music's edit sheet, simplified: close, tick, cover, title."""
    def children(c):
        box(c, "Edit bg", ip, op, 150, 310, W, 620, WHITE, r=22)
        shapes(c, "Close", ip, op, [group("c", [ellipse_item(32, 44, 30), fill(GREY)])])
        shapes(c, "Close x", ip, op, [group("x", [path_item([[27, 39], [37, 49]]), path_item([[37, 39], [27, 49]]),
                                                  stroke(INK, 2)])])
        shapes(c, "Done", ip, op, [group("d", [ellipse_item(268, 44, 30), fill(ACCENT, "AccentFill")])])
        shapes(c, "Done tick", ip, op, [group("t", [path_item([[261, 44], [266, 50], [276, 38]]), stroke(INK, 2.4)])])
        box(c, "Edit cover", ip, op, 150, 170, 150, 150, GREY, r=10)
        if with_photo:
            photo(c, "Edit cover photo", ip, op, 150, 170, 150)
        shapes(c, "Photo button", ip, op, [group("p", [ellipse_item(150, 170, 44), fill(INK)])])
        shapes(c, "Photo glyph", ip, op, [
            group("g", [rect_item(150, 170, 20, 15, 3), stroke(WHITE, 1.8)]),
            group("m", [path_item([[142, 176], [148, 169], [152, 173], [155, 170], [159, 176]]), stroke(WHITE, 1.5)])])
        text(c, "PlaylistTitle", ip, op, "Your era", 150, 282, 17, INK, bold=True)
        box(c, "Line", ip, op, 150, 298, 252, 1, HAIRLINE)
        box(c, "Description 1", ip, op, 140, 318, 230, 7, HAIRLINE, r=3.5)
        box(c, "Description 2", ip, op, 105, 334, 160, 7, HAIRLINE, r=3.5)
        song_rows(c, ip, op, 400, with_circle=True)
    return precomp(tl, "Edit", ip, op, children, ks)


def menu(tl, name, ip, op, x, y, rows, highlight, highlight_at, anchor):
    """A menu that pops out of `anchor`; row `highlight` lights up at `highlight_at`."""
    width, row_height = 170, 34
    height = row_height * len(rows) + 12
    top = y - height / 2

    def children(c):
        box(c, name + " shadow", ip, op, x, y + 4, width + 4, height + 4, rgb(0x000000), r=16,
            ks=transform(opacity=10))
        box(c, name + " card", ip, op, x, y, width, height, WHITE, r=14)
        for index, label in enumerate(rows):
            row_y = top + 6 + row_height * index + row_height / 2
            if index == highlight:
                box(c, name + " highlight", ip, op, x, row_y, width - 12, row_height - 4, ACCENT, r=8, accent=True,
                    ks=transform(opacity=anim([(highlight_at, 0), (highlight_at + 6, 100)])))
            text(c, name + " " + label, ip, op, label, x - width / 2 + 18, row_y + 5, 14, INK,
                 bold=index == highlight, justify=0)

    scale = anim([(ip, [60, 60]), (ip + 14, [104, 104]), (ip + 20, [100, 100])], EASE_OUT)
    opacity = anim([(ip, 0), (ip + 10, 100), (op - 8, 100), (op, 0)])
    return precomp(tl, name, ip, op, children, transform(position=anchor, anchor=anchor, scale=scale, opacity=opacity))


def grid(tl, ip, op, top, columns, rows, size, photo_at=None, start_shade=0):
    """A grid of photo tiles; `photo_at` is the era's photo. Returns the centres."""
    gap = 2
    left = (W - (columns * size + (columns - 1) * gap)) / 2
    centres = []
    for row in range(rows):
        for column in range(columns):
            index = row * columns + column
            x = left + column * (size + gap) + size / 2
            y = top + row * (size + gap) + size / 2
            centres.append((x, y))
            if index == photo_at:
                photo(tl, "Grid photo", ip, op, x, y, size)
            else:
                box(tl, "Tile", ip, op, x, y, size, size, TILE_SHADES[(index + start_shade) % len(TILE_SHADES)])
    return centres


def grid_centres(top, columns, rows, size):
    gap = 2
    left = (W - (columns * size + (columns - 1) * gap)) / 2
    return [(left + column * (size + gap) + size / 2, top + row * (size + gap) + size / 2)
            for row in range(rows) for column in range(columns)]


def check_badge(tl, ip, op, x, y, appear):
    ks = transform(position=(x, y),
                   scale=anim([(appear, [0, 0]), (appear + 8, [120, 120]), (appear + 12, [100, 100])]))
    shapes(tl, "Check", ip, op, [group("t", [path_item([[-7, 0], [-2, 5], [7, -5]]), stroke(INK, 3)]),
                                 group("c", [ellipse_item(0, 0, 30), fill(ACCENT, "AccentFill"), stroke(WHITE, 2.5)])],
           ks=ks)


def picker_header(tl, ip, op, collections_at=None):
    """The picker's close button and its Photos | Collections switch."""
    shapes(tl, "Picker close", ip, op, [group("c", [ellipse_item(32, 84, 30), fill(GREY)])])
    shapes(tl, "Picker close x", ip, op, [group("x", [path_item([[27, 79], [37, 89]]), path_item([[37, 79], [27, 89]]),
                                                      stroke(INK, 2)])])
    box(tl, "Switch", ip, op, 168, 84, 172, 34, GREY, r=17)
    if collections_at is None:
        position = [125, 84]
    else:
        position = anim([(collections_at, [125, 84]), (collections_at + 14, [211, 84])])
    box(tl, "Switch knob", ip, op, 0, 0, 84, 28, WHITE, r=14, ks=transform(position=position))
    text(tl, "Photos", ip, op, "Photos", 125, 89, 13, INK)
    text(tl, "Collections", ip, op, "Collections", 211, 89, 13, INK)


# ---------------------------------------------------------------- finger


class Finger:
    """One finger for the whole animation: it moves, presses, and fades."""

    def __init__(self):
        self.position = []
        self.scale = []
        self.opacity = []
        self.presses = []

    def appear(self, t, x, y):
        self.opacity += [(t, 0), (t + 10, 100)]
        self.position.append((t, [x, y]))

    def move(self, start, end, x, y):
        self.position += [(start, self.position[-1][1]), (end, [x, y])]

    def press(self, t):
        self.scale += [(t, [100, 100]), (t + 5, [82, 82]), (t + 11, [100, 100])]
        self.presses.append((t, self.position[-1][1]))

    def leave(self, t):
        self.opacity += [(t, 100), (t + 8, 0)]
        # Stay put while fading; it moves to its next spot unseen.
        self.position.append((t + 8, self.position[-1][1]))

    def build(self, tl):
        def tidy(keys):
            out = []
            for key in sorted(keys, key=lambda k: k[0]):
                if out and out[-1][0] == key[0]:
                    out[-1] = key
                else:
                    out.append(key)
            return out

        for t, (x, y) in self.presses:
            ks = transform(position=(x, y), scale=anim([(t, [40, 40]), (t + 18, [170, 170])], EASE_OUT),
                           opacity=anim([(t, 0), (t + 3, 90), (t + 18, 0)]))
            shapes(tl, "Ripple", t, t + 19, [group("r", [ellipse_item(0, 0, 30), stroke(ACCENT, 3, "AccentStroke")])],
                   ks=ks)
        ks = transform(position=anim(tidy(self.position)), scale=anim(tidy(self.scale)),
                       opacity=anim(tidy(self.opacity)))
        shapes(tl, "Finger", 0, TOTAL, [group("f", [ellipse_item(0, 0, 30), stroke(WHITE, 2.5),
                                                    fill(INK, opacity=38)])], ks=ks)


# ---------------------------------------------------------------- scenes


def build():
    ASSETS.clear()
    tl = Timeline()
    finger = Finger()

    # Step 1: the playlist, then ... and Edit. (0-180)
    playlist_screen(tl, 0, 180, with_photo=False, ks=transform(opacity=anim([(150, 100), (178, 55)])))
    finger.appear(4, 190, 300)
    finger.move(20, 52, 262, 44)
    finger.press(56)
    menu(tl, "More menu", 66, 148, 205, 150, ["Pin Playlist", "Add to Playlist", "Edit", "Sort By", "Play Next"],
         highlight=2, highlight_at=122, anchor=(285, 60))
    finger.move(84, 112, 170, 150)
    finger.press(118)
    finger.leave(138)
    # The edit sheet rises from the bottom.
    edit_screen(tl, 146, 640, with_photo=False,
                ks=transform(position=anim([(146, [0, 600]), (178, [0, 0])], EASE_OUT)))
    # The edit sheet stays behind the picker and the album, dimmed, as sheets stack.
    box(tl, "Dim", 320, 640, 150, 300, W, H, BLACK, ks=transform(opacity=anim([(320, 0), (354, 30)])))

    # Step 2: tap the cover, then Choose Photo. (180-360)
    finger.appear(184, 150, 420)
    finger.move(200, 230, 150, 170)
    finger.press(234)
    menu(tl, "Photo menu", 246, 330, 150, 255, ["Take Photo", "Choose Photo", "Choose File"],
         highlight=1, highlight_at=300, anchor=(150, 200))
    finger.move(262, 292, 150, 255)
    finger.press(296)
    finger.leave(316)

    # Step 3: the picker, Collections, the albums, then Caffinated. (360-540)
    def picker(c):
        box(c, "Picker bg", 320, 560, 150, 330, W, 600, WHITE, r=22)
        picker_header(c, 320, 560, collections_at=412)
        precomp(c, "Photos grid", 320, 440, lambda g: grid(g, 320, 440, 118, 3, 5, 96),
                transform(opacity=anim([(414, 100), (428, 0)])))

        def collections(a):
            text(a, "Albums", 420, 560, "Albums ›", 24, 150, 18, INK, bold=True, justify=0)
            strip = null(a, "Album strip", 420, 560, transform(position=anim([(444, [0, 0]), (478, [-180, 0])])))
            names = ["Recents", "Favourites", "Screenshots", "Selfies", "Caffinated"]
            for index, name in enumerate(names):
                x = 60 + index * 90
                if name == "Caffinated":
                    box(a, "Caffinated ring", 420, 560, x, 210, 90, 90, ACCENT, r=12, accent=True, parent=strip,
                        ks=transform(opacity=anim([(502, 0), (508, 100)])))
                    photo(a, "Album photo", 420, 560, x, 210, 80, parent=strip)
                    text(a, "AlbumTitle", 420, 560, "Caffinated", x, 270, 12, INK, parent=strip)
                else:
                    box(a, "Album tile", 420, 560, x, 210, 80, 80, TILE_SHADES[index + 2], r=10, parent=strip)
                    text(a, "Album name", 420, 560, name, x, 270, 12, INK, parent=strip)
            text(a, "Shared", 420, 560, "Shared Albums ›", 24, 330, 18, INK, bold=True, justify=0)
            box(a, "Shared tile", 420, 560, 60, 390, 80, 80, TILE_SHADES[6], r=10)

        precomp(c, "Collections", 420, 560, collections, transform(opacity=anim([(420, 0), (436, 100)])))

    precomp(tl, "Picker", 320, 560, picker, transform(position=anim([(320, [0, 600]), (354, [0, 0])], EASE_OUT)))
    finger.appear(362, 160, 430)
    finger.move(378, 404, 211, 84)
    finger.press(408)
    finger.move(436, 446, 250, 210)
    finger.move(446, 478, 90, 210)
    finger.move(484, 498, 240, 210)
    finger.press(502)
    finger.leave(518)

    # Step 4: the Caffinated grid, the photo, Choose, then the tick. (540-780)
    album_centres = grid_centres(118, 3, 4, 96)
    photo_x, photo_y = album_centres[3]

    def album(c):
        box(c, "Album bg", 516, 640, 150, 330, W, 600, WHITE, r=22)
        shapes(c, "Album back", 516, 640, [group("b", [path_item([[36, 76], [28, 84], [36, 92]]), stroke(INK, 2.2)])])
        text(c, "AlbumTitle", 516, 640, "Caffinated", 150, 90, 15, INK, bold=True)
        grid(c, 516, 640, 118, 3, 4, 96, photo_at=3)
        check_badge(c, 594, 640, photo_x + 34, photo_y + 34, 596)

    precomp(tl, "Album", 516, 640, album, transform(position=anim([(516, [300, 0]), (540, [0, 0])], EASE_OUT)))
    finger.appear(544, 200, 470)
    finger.move(560, 590, photo_x, photo_y)
    finger.press(594)
    finger.leave(606)

    # The preview: the photo on black, with Choose.
    def preview(c):
        box(c, "Preview bg", 606, 700, 150, 300, W, H, BLACK)
        photo(c, "Preview photo", 606, 700, 150, 300, 280)
        text(c, "Cancel", 606, 700, "Cancel", 24, 566, 15, CREAM, justify=0)
        text(c, "Choose", 606, 700, "Choose", 276, 566, 15, CREAM, bold=True, justify=1)

    precomp(tl, "Preview", 606, 700, preview, transform(opacity=anim([(606, 0), (622, 100), (686, 100), (700, 0)])))
    finger.appear(628, 150, 450)
    finger.move(636, 660, 250, 560)
    finger.press(664)
    finger.leave(676)

    # The edit sheet again, now with the photo; then the tick.
    edit_screen(tl, 684, 750, with_photo=True,
                ks=transform(opacity=anim([(684, 0), (698, 100), (738, 100), (750, 0)])))
    finger.appear(700, 200, 300)
    finger.move(704, 722, 268, 44)
    finger.press(726)
    finger.leave(738)

    # Done: the playlist with its new cover, and a little sparkle.
    playlist_screen(tl, 736, 780, with_photo=True, ks=transform(opacity=anim([(736, 0), (750, 100)])))
    for index, (dx, dy) in enumerate([(-96, -96), (96, -96), (-96, 96), (96, 96)]):
        start = 752 + index * 2
        ks = transform(position=(150 + dx, 180 + dy),
                       scale=anim([(start, [0, 0]), (start + 10, [120, 120]), (start + 22, [0, 0])]))
        shapes(tl, "Sparkle", start, start + 24, [group("s", [
            path_item([[0, -9], [0, 9]]), path_item([[-9, 0], [9, 0]]), stroke(ACCENT, 3, "AccentStroke")])], ks=ks)

    # No album: the picker on Photos, and the photo picked from the grid. (780-960)
    plain_centres = grid_centres(118, 3, 5, 96)
    pick_x, pick_y = plain_centres[7]

    def plain_picker(c):
        box(c, "Picker bg", 780, 960, 150, 330, W, 600, WHITE, r=22)
        picker_header(c, 780, 960)
        grid(c, 780, 960, 118, 3, 5, 96, photo_at=7, start_shade=3)
        box(c, "Photo ring", 780, 960, pick_x, pick_y, 102, 102, ACCENT, accent=True,
            ks=transform(opacity=anim([(820, 0), (840, 100), (860, 40), (880, 100)])))
        # Above its ring.
        photo(c, "Picked photo", 780, 960, pick_x, pick_y, 94)
        check_badge(c, 900, 960, pick_x + 34, pick_y + 34, 902)

    edit_screen(tl, 780, 960, with_photo=False, ks=transform())
    box(tl, "Dim", 780, 960, 150, 300, W, H, BLACK, ks=transform(opacity=anim([(780, 0), (810, 30)])))
    precomp(tl, "Picker no album", 780, 960, plain_picker,
            transform(position=anim([(780, [0, 600]), (810, [0, 0])], EASE_OUT)))
    finger.appear(814, 230, 520)
    finger.move(840, 880, pick_x, pick_y)
    finger.press(900)
    finger.leave(930)

    finger.build(tl)

    markers = [{"tm": start, "cm": name, "dr": duration} for name, (start, duration) in MARKERS.items()]
    markers += [{"tm": frame, "cm": name, "dr": 0} for name, frame in KEY_FRAMES.items()]

    return {
        "v": "5.9.0",
        "fr": FPS,
        "ip": 0,
        "op": TOTAL,
        "w": W,
        "h": H,
        "nm": "CoverWalkthrough",
        "ddd": 0,
        "assets": [{"id": "cover", "w": 300, "h": 300, "u": "", "p": "cover.png", "e": 0}] + ASSETS,
        "fonts": {"list": [
            {"fName": "CaffyDisplay", "fFamily": "Bricolage Grotesque", "fStyle": "Medium", "ascent": 75},
            {"fName": "CaffyDisplayBold", "fFamily": "Bricolage Grotesque", "fStyle": "Bold", "ascent": 75},
        ]},
        # Lottie draws the first layer on top.
        "layers": list(reversed(tl.layers)),
        "markers": sorted(markers, key=lambda m: m["tm"]),
    }


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, "..", "..", "Caffy", "Resources", "CoverWalkthrough.json")
    with open(out, "w") as file:
        json.dump(build(), file, separators=(",", ":"))
    print("Wrote", os.path.normpath(out))


if __name__ == "__main__":
    main()
