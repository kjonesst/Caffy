"""Moves the harbour: five seconds of building up, then fifteen of living.

    Blender -b --factory-startup --python animate.py -- <build folder> <what> ...

      save <file.blend>                          pack everything into one scene file
      render <folder> <width> <samples> <frames> frames as 1-1200, or 1-300/15 for every 15th
"""
import math, os, random, shutil, sys, time
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.dont_write_bytecode = True
import scene as S
from scene import at, F, H, HORIZON, EYE, ICON, SUN, SUN_D
from pieces import P

FPS, LENGTH, BUILT = 60, 20.0, 5.0
WATER, SUNRISE, SURFACE = (2.7, 3.7), (3.65, 4.55), 3.62
TAU = 2 * math.pi


def smooth(x): x = min(max(x, 0), 1); return x * x * (3 - 2 * x)
def out(x): return 1 - (1 - min(max(x, 0), 1)) ** 3
def part(t, a, b): return min(max((t - a) / (b - a), 0), 1)


def rise(x, over=1.15):
    """0 to 1, going a little past before settling."""
    x = min(max(x, 0), 1) - 1
    return 1 + (over + 1) * x ** 3 + over * x ** 2


def frame(t): return t * FPS + 1


def keys(thing, path, fn, times, index=-1):
    for t in times:
        setattr(thing, path, fn(t)); thing.keyframe_insert(path, frame=frame(t), index=index)


def every(a, b, step):
    n = max(1, round((b - a) / step)); return [a + (b - a) * i / n for i in range(n + 1)]


class Film(S.Harbour):
    def __init__(self, build):
        super().__init__(build)
        s = self.scene; s.render.fps = FPS; s.frame_start, s.frame_end = 1, int(LENGTH * FPS)
        self.rnd = random.Random(4)
        self.lottie(); self.pieces(); self.tide(); self.boats(); self.float_icon()
        self.sunrise(); self.birds(); self.drift(); self.entrances()

    def entrances(self):
        """Nothing is there before its moment."""
        start = {p["name"]: p["t"] for p in P}
        start |= dict(water=WATER[0], sun=SUNRISE[0], halo=SUNRISE[0], icon=SURFACE)
        for name, t in start.items():
            ob = self.obj[name]
            for f, hidden in ((1, True), (math.ceil(frame(t)), False)):
                ob.hide_render = hidden; ob.keyframe_insert("hide_render", frame=f)

        first = int(frame(SURFACE + .14))        # the splash has pictures for one second only
        for f, hidden in ((1, True), (first, False), (first + 60, True)):
            self.obj["splash"].hide_render = hidden; self.obj["splash"].keyframe_insert("hide_render", frame=f)

    # ------------------------------------------------------------ build-up
    def pieces(self):
        tops = {}
        for p in P:
            pts = p["outline"] or [q for f in p["faces"] for q in f]; tops[p["name"]] = min(q[1] for q in pts)
        for p in P:
            g = p["group"]
            if g in ("boat1", "boat2", "boat3", "bird"): continue
            ob, home, t0, dur = self.obj[p["name"]], self.obj[p["name"]].location.copy(), p["t"], p["dur"]
            if g == "right_hill": drop = (1960 - 937) / F * 69
            elif g == "hill": drop = (1960 - tops[p["name"]]) / F * float(ob.location.y) * 1.06
            elif p["name"] == "land": drop = 20
            else: drop = (2840 - tops[p["name"]]) / F * p["d"]
            over = .55 if g in ("hill", "right_hill", "ground") else 1.0
            times = [0] + every(t0, t0 + dur, 1 / 30)
            keys(ob, "location", lambda t: home + Vector((0, 0, -drop * (1 - rise(part(t, t0, t0 + dur), over)))), times)
            if g == "tree":                      # leaves and grass move in the breeze
                a = math.radians(1.5 if p["name"] == "grass" else .55); ph = self.rnd.uniform(0, TAU); n = self.rnd.choice((4, 5, 6))
                live = lambda t: (0, a * smooth(part(t, t0 + dur, t0 + dur + 1.5)) * (math.sin(ph + TAU * n * t / 15) + .35 * math.sin(2.3 * ph + TAU * (2 * n + 1) * t / 15)), 0)
                keys(ob, "rotation_euler", live, every(t0 + dur, LENGTH, .15))

    def tide(self):
        """The water swings up from behind the quay until it lies level."""
        w = self.obj["water"]; a, b = WATER

        def tilt(t):
            s = out(part(t, a, b)) * .55 + smooth(part(t, a, b)) * .45
            return (-math.atan((2120 - HORIZON) * (1 - s) / F), math.radians(2.2) * (1 - s) * math.sin(9 * (t - a)), 0)
        keys(w, "rotation_euler", tilt, [0] + every(a, b, 1 / 60))
        self.wave_time.default_value = 0; self.wave_time.keyframe_insert("default_value", frame=1)
        self.wave_time.default_value = LENGTH * .42; self.wave_time.keyframe_insert("default_value", frame=frame(LENGTH))
        self.linear(self.wave_time.id_data)

    @staticmethod
    def linear(owner):
        act = owner.animation_data.action
        for layer in act.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for c in bag.fcurves:
                        for k in c.keyframe_points: k.interpolation = "LINEAR"

    def boats(self):
        """They wait low behind the quay until the water lifts them."""
        for name, parts, low, side, lift, ph in (("boat1", ("boat_one", "boat_one_top"), 1.75, -.38, 3.22, .4),
                                                 ("boat2", ("boat_two", "boat_two_top"), 2.5, .15, 3.18, 2.1),
                                                 ("boat3", ("boat_three", "boat_three_top"), 0, 0, 3.4, 4.0)):
            e = bpy.data.objects.new(name, None); self.scene.collection.objects.link(e); home = self.obj[parts[0]].location.copy(); e.location = home
            bpy.context.view_layer.update()
            for q in parts:
                o = self.obj[q]; o.parent = e; o.matrix_parent_inverse = e.matrix_world.inverted()
            self.obj[name] = e; t0 = S.BY_NAME[parts[0]]["t"]; amp = .35 if name == "boat3" else 1.0

            def place(t):
                up = -9 * (1 - rise(part(t, t0, t0 + .7), .6)) - low * (1 - rise(part(t, lift, lift + .75), 1.3))
                live = smooth(part(t, lift + .3, lift + 1.4)) * amp
                return home + Vector((side + live * .10 * math.sin(TAU * 2 * t / 15 + ph), 0, up + live * (.075 * math.sin(TAU * 4 * t / 15 + ph) + .03 * math.sin(TAU * 7 * t / 15))))

            def roll(t):
                live = smooth(part(t, lift + .2, lift + 1.2)) * amp
                jolt = math.sin(7 * (t - lift)) * math.exp(-2.2 * max(t - lift, 0)) * (t > lift)
                return (0, math.radians(1.5) * live * math.sin(TAU * 3 * t / 15 + ph) + math.radians(3.2) * amp * jolt, 0)
            times = [0] + every(t0, 5, 1 / 30) + every(5.1, LENGTH, .1)
            keys(e, "location", place, times); keys(e, "rotation_euler", roll, times)

    # -------------------------------------------------------- the app icon
    def float_icon(self):
        ob, home, t0 = self.obj["icon"], self.obj["icon"].location.copy(), SURFACE

        def height(t):
            x = t - t0
            if x < 0: return -9.6
            up = -9.6 * (1 - out(x / .42)) if x < .42 else 0
            # shoots clear of the water, drops back, sinks, and settles
            swing = 1.15 * math.sin(TAU * max(x - .18, 0) / 1.15) * math.exp(-1.75 * max(x - .18, 0))
            return up + swing + smooth(part(x, .9, 2.2)) * (.13 * math.sin(TAU * 4 * t / 15 + 2.6) + .04 * math.sin(TAU * 7 * t / 15))

        def turn(t):
            x = max(t - t0, 0); live = smooth(part(x, .5, 2)); jolt = math.sin(6.5 * x) * math.exp(-1.7 * x)
            return (math.radians(-2.2 + live * 1.3 * math.sin(TAU * 3 * t / 15) + 5 * jolt),
                    math.radians(live * 1.7 * math.sin(TAU * 2 * t / 15 + .8) + 4 * jolt),
                    math.radians(7 + live * 3 * math.sin(TAU * t / 15 + 1.2) - 16 * (1 - out(x / .9))))
        times = [0] + every(t0, 6, 1 / 60) + every(6.1, LENGTH, .1)
        keys(ob, "location", lambda t: home + Vector((0, 0, height(t))), times); keys(ob, "rotation_euler", turn, times)

    # ------------------------------------------------------- sun and lights
    def sunrise(self):
        a, b = SUNRISE; sun, halo = self.obj["sun"], self.obj["halo"]
        hs, hh = sun.location.copy(), halo.location.copy(); fall = (HORIZON + 235 - SUN["cy"]) / F
        up = lambda t: rise(part(t, a, b), .5)
        times = [0] + every(a, b, 1 / 60)
        keys(sun, "location", lambda t: hs - Vector((0, 0, fall * SUN_D * (1 - up(t)))), times)
        keys(halo, "location", lambda t: hh - Vector((0, 0, fall * SUN_D * 1.05 * (1 - up(t)))), times)
        shine = lambda t: smooth(part(t, a + .12, b))
        late = lambda t: smooth(part(t, 6, LENGTH))

        def drive(socket, fn, ts):
            for t in ts: socket.default_value = fn(t); socket.keyframe_insert("default_value", frame=frame(t))
        ts = [0] + every(a, b, 1 / 30) + every(b + .5, LENGTH, .5)
        drive(self.halo.outputs[0], lambda t: .36 * shine(t) * (1 + .07 * math.sin(TAU * 5 * t / 15)), ts)
        drive(self.ambient.inputs[1], lambda t: .80 - .20 * shine(t), ts)
        mix = lambda p, q, k: tuple(x + (y - x) * k for x, y in zip(p, q))
        drive(self.ambient.inputs[0], lambda t: (*mix((1.0, .93, .84), mix((.86, .80, .90), (.88, .78, .87), late(t)), shine(t)), 1), ts)
        for lamp, full, face in ((self.key, 4.3, (.80, -.34)), (self.rim, 1.5, (.30, .86))):
            keys(lamp.data, "energy", lambda t: full * shine(t), ts)
            # the light climbs with the sun, then sinks and warms towards sunset
            keys(lamp, "rotation_euler", lambda t: Vector((*face, .10 + .36 * shine(t) - .08 * late(t))).to_track_quat("Z", "Y").to_euler(), ts)
        keys(self.key.data, "color", lambda t: mix(mix((1, .42, .14), (1, .66, .36), shine(t)), (1, .62, .32), late(t)), ts)
        for o in self.shine: drive(o, lambda t: shine(t), ts)

    # --------------------------------------------------------------- birds
    def birds(self):
        for i, name in enumerate(("bird_one", "bird_two", "bird_three")):
            p, ob = S.BY_NAME[name], self.obj[name]; home = ob.location.copy(); d = p["d"]; t0, dur = p["t"], .75
            start = at(SUN["cx"], SUN["cy"] + 30, d); ph = i * 2.0
            # wings bend down from the body
            ob.shape_key_add(name="Basis"); k = ob.shape_key_add(name="Flap"); k.slider_min = -1
            cx = (p["uc"] - S.CU) * d / F - home.x; span = max(abs(v.co.x - cx) for v in ob.data.vertices)
            for v, q in zip(ob.data.vertices, k.data):
                x = (v.co.x - cx) / span; q.co = v.co + Vector((-.16 * x * abs(x) * span, 0, -1.05 * abs(x) ** 1.35 * span))
            times = [0] + every(t0, 5.6, 1 / 60) + every(5.65, LENGTH, .05)

            def where(t):
                s = out((t - t0) / dur); live = smooth(part(t, t0 + dur, t0 + dur + 2.5))
                arc = Vector((0, 0, math.sin(math.pi * s) * 3.2)); u = TAU * (t - BUILT) / 15
                glide = Vector((math.sin(u + ph) - math.sin(ph), 0, .42 * (math.sin(2 * u + ph) - math.sin(ph)))) * (3.6 - .5 * i)
                return start.lerp(home, s) + arc + glide * live

            def flap(t):
                effort = max(1 - part(t, t0 + dur, t0 + dur + 1.2), .5 + .5 * math.sin(TAU * 3 * t / 15 + ph * 1.7)) ** 1.4
                return effort * (.42 + .5 * math.sin(TAU * 2.6 * t + ph))
            keys(ob, "location", where, times); keys(k, "value", flap, times)
            grow = lambda t: (max(.02, out((t - t0) / (dur * .8))),) * 3
            keys(ob, "scale", grow, [0] + every(t0, t0 + dur, 1 / 30))
            keys(ob, "rotation_euler", lambda t: (0, math.radians(7) * math.sin(TAU * 2 * t / 15 + ph) * smooth(part(t, 5, 7)), 0), every(0, LENGTH, .25))

    # -------------------------------------------------------------- camera
    def drift(self):
        """Never sideways by more than the move forward hides at the edges."""
        def eye(t):
            if t < BUILT: s = 1 - smooth(t / BUILT); return (0, .75 * s, EYE)
            q = (t - BUILT) / (LENGTH - BUILT); s = math.sin(math.pi * q) ** 2
            return (.19 * s * math.sin(TAU * q), .8 * s, EYE)
        keys(self.cam, "location", eye, every(0, LENGTH, .1))

    # ----------------------------------------------- Lottie on the water
    def lottie(self):
        self.shine = []

        def sheet(name, folder, corners, count, start=1, loop=True, glow=0.0, tint=(1, 1, 1)):
            me = bpy.data.meshes.new(name); me.from_pydata(corners, [], [(0, 1, 2, 3)])
            uv = me.uv_layers.new(name="UV")
            for l, c in zip(uv.data, ((0, 0), (1, 0), (1, 1), (0, 1))): l.uv = c
            m = bpy.data.materials.new(name); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; b = n["Principled BSDF"]
            t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.join(self.build, "lottie", folder, "0001.png")); t.image.source = "SEQUENCE"; t.extension = "CLIP"
            u = t.image_user; u.frame_duration = count; u.frame_start = start; u.use_cyclic = loop; u.use_auto_refresh = True
            k = n.new("ShaderNodeValue"); k.outputs[0].default_value = 0; q = n.new("ShaderNodeMath"); q.operation = "MULTIPLY"
            l.new(t.outputs["Alpha"], q.inputs[0]); l.new(k.outputs[0], q.inputs[1]); l.new(q.outputs[0], b.inputs["Alpha"])
            l.new(t.outputs["Color"], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = .8
            if glow:
                b.inputs["Emission Color"].default_value = (*tint, 1); b.inputs["Emission Strength"].default_value = glow
            me.materials.append(m); ob = bpy.data.objects.new(name, me); self.scene.collection.objects.link(ob); ob.visible_shadow = False; self.obj[name] = ob
            return k.outputs[0]

        def show(socket, t0, t1, v=1.0):
            for t, x in ((0, 0), (t0, 0), (t1, v)): socket.default_value = x; socket.keyframe_insert("default_value", frame=frame(t))

        def flat(x, y, w, h, z): return [(x - w, y - h, z), (x + w, y - h, z), (x + w, y + h, z), (x - w, y + h, z)]
        d = ICON["d"]
        show(sheet("rings icon", "ripples", flat(0, d + .4, 9.6, 5.4, .03), 240, 31), SURFACE + .25, SURFACE + .8)
        for i, n in enumerate(("boat_one", "boat_two")):
            o = self.obj[n].location; show(sheet("rings " + n, "ripples", flat(o.x + (-.38, .15)[i], o.y + .1, 4.9, 2.4, .025), 240, 91 + 60 * i), 3.6, 4.4, .8)
        for name, y0, y1, k, start in (("glints near", 34, 66, .32, 1), ("glints far", 66, 190, .30, 141)):
            show(sheet(name, "glints", [(-y0 * k, y0, .02), (y0 * k, y0, .02), (y1 * k, y1, .02), (-y1 * k, y1, .02)], 360, start), 3.7, 4.6, .75)
        # the sun's path on the water, straight below it
        c = (SUN["cx"] - S.CU) / F
        for name, y0, y1, k, start in (("path near", 37, 66, .05, 61), ("path far", 80, 420, .045, 221)):
            self.shine.append(sheet(name, "glints", [(y0 * (c - k), y0, .04), (y0 * (c + k), y0, .04), (y1 * (c + k), y1, .04), (y1 * (c - k), y1, .04)], 360, start, True, .75, (1.0, .62, .26)))
        first = int(frame(SURFACE + .14)); w, z = 7.6, -.1
        show(sheet("splash", "splash", [(-w, d - 1.0, z - w * 2 * 28 / 1024), (w, d - 1.0, z - w * 2 * 28 / 1024), (w, d - 1.0, z + w * 2 * 420 / 1024), (-w, d - 1.0, z + w * 2 * 420 / 1024)], 60, first, False), SURFACE + .12, SURFACE + .14)
        k = self.obj["splash"].data.materials[0].node_tree.nodes["Value"].outputs[0]
        for t, x in ((SURFACE + 1.05, 1), (SURFACE + 1.12, 0)): k.default_value = x; k.keyframe_insert("default_value", frame=frame(t))


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:]
    t = time.time(); film = Film(a[0]); s = film.scene; print("BUILT in", round(time.time() - t, 1), "s", flush=True)
    if a[1] == "save":
        film.quality(1080, 64); s.render.filepath = "//frames/"; s.frame_set(int(frame(8)))
        # Blender can't pack image sequences, so the Lottie frames go in a folder beside the scene.
        bpy.context.preferences.filepaths.save_version = 0
        blend = os.path.abspath(a[2]); beside = os.path.join(os.path.dirname(blend), "lottie-frames")
        for im in bpy.data.images:
            if im.source != "SEQUENCE": continue
            name = os.path.basename(os.path.dirname(im.filepath))
            shutil.copytree(os.path.dirname(im.filepath), os.path.join(beside, name), dirs_exist_ok=True)
            im.filepath = os.path.join(beside, name, "0001.png")
        for im in bpy.data.images:
            if im.source == "FILE": im.pack()
        bpy.ops.wm.save_as_mainfile(filepath=blend, compress=True); bpy.ops.file.make_paths_relative(); bpy.ops.wm.save_mainfile(compress=True)
    else:
        folder, width, samples, spec = a[2], int(a[3]), int(a[4]), a[5]
        os.makedirs(folder, exist_ok=True); film.quality(width, samples)
        span, _, step = spec.partition("/"); f0, _, f1 = span.partition("-")
        for f in range(int(f0), int(f1 or f0) + 1, int(step or 1)):
            path = os.path.join(folder, f"{f:04d}.png")
            if os.path.exists(path): continue                # carry on where it stopped
            t = time.time(); s.frame_set(f); s.render.filepath = path + ".part.png"; bpy.ops.render.render(write_still=True)
            os.replace(path + ".part.png", path); print("FRAME", f, round(time.time() - t, 2), "s", flush=True)
