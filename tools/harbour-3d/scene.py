"""Builds the harbour in 3D: solids with the picture projected onto them.

The camera is level, 10 units above the water, with a shifted lens, so the
picture's upright walls stay upright. A pixel (u, v) at distance d is the point
x = (u - 792) d / F, z = 10 - (v - 945) d / F. Every solid is made of such
points, and its material looks the pixel up again from where the point was at
rest. So the drawing lines up from the camera and moves with the solid.
"""
import json, math, os, sys
import bpy, bmesh
import numpy as np
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.dont_write_bytecode = True
from pieces import P, BY_NAME, SUN

W, H, F, CU, HORIZON, EYE = 1584, 2816, 3000.0, 792.0, 945.0, 10.0
LAND = 0.25                       # height of the quay above the water
ICON = dict(d=44.2, size=7.78, thick=1.0)
HINGE = 30.5                      # the water's near edge, hidden under the quay
SKY, SUN_D = 24000.0, 12000.0


def at(u, v, d):
    return Vector(((u - CU) * d / F, d, EYE - (v - HORIZON) * d / F))


def ground(v, h=0.0):
    """How far away the ground is at row v."""
    return (EYE - h) * F / (v - HORIZON)


class Harbour:
    def __init__(self, build):
        self.build = build
        self.cut = json.load(open(os.path.join(build, "cut.json")))
        self.obj = {}
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.scene = bpy.context.scene
        self.camera(); self.lights(); self.sky(); self.water()
        for p in P: self.piece(p)
        self.icon()

    # ------------------------------------------------------------ materials
    def image(self, name):
        im = bpy.data.images.load(os.path.join(self.build, "art", name + ".png"), check_existing=True)
        return im

    def projected(self, mat, name):
        """Nodes giving the picture's colour for the point's place at rest."""
        n, l = mat.node_tree.nodes, mat.node_tree.links
        bx, by, bw, bh = self.cut[name]["box"]

        def math_(op, a, b):
            m = n.new("ShaderNodeMath"); m.operation = op
            for i, s in enumerate((a, b)):
                if isinstance(s, (int, float)): m.inputs[i].default_value = s
                else: l.new(s, m.inputs[i])
            return m.outputs[0]
        a = n.new("ShaderNodeAttribute"); a.attribute_name = "rest"
        s = n.new("ShaderNodeSeparateXYZ"); l.new(a.outputs["Vector"], s.inputs[0])
        # rest holds (x, height below the eye, distance)
        pu = math_("MULTIPLY", math_("DIVIDE", s.outputs[0], s.outputs[2]), F / bw)
        pv = math_("MULTIPLY", math_("DIVIDE", s.outputs[1], s.outputs[2]), -F / bh)
        c = n.new("ShaderNodeCombineXYZ")
        l.new(math_("ADD", pu, (CU - bx) / bw), c.inputs[0])
        l.new(math_("ADD", pv, 1 - (HORIZON - by) / bh), c.inputs[1])
        t = n.new("ShaderNodeTexImage"); t.image = self.image(name); t.extension = "EXTEND"
        l.new(c.outputs[0], t.inputs[0])
        return t

    def paper(self, name):
        """Matte painted paper, lit by the scene."""
        mat = bpy.data.materials.new(name); mat.use_nodes = True
        n, l = mat.node_tree.nodes, mat.node_tree.links
        b = n["Principled BSDF"]; b.inputs["Roughness"].default_value = .85
        b.inputs["Specular IOR Level"].default_value = .12
        t = self.projected(mat, name)
        l.new(t.outputs["Color"], b.inputs["Base Color"])
        if BY_NAME.get(name, {}).get("kind") == "card": l.new(t.outputs["Alpha"], b.inputs["Alpha"])
        return mat

    def mesh(self, name, verts, faces, mats, smooth=False, origin=None, rest=None):
        me = bpy.data.meshes.new(name)
        o = Vector(origin) if origin is not None else Vector((0, 0, 0))
        me.from_pydata([Vector(v) - o for v in verts], [], faces)
        a = me.attributes.new("rest", "FLOAT_VECTOR", "POINT")
        for i, v in enumerate(rest or verts): a.data[i].vector = (v[0], EYE - v[2], v[1])
        for m in mats: me.materials.append(m)
        if smooth: me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        me.update()
        ob = bpy.data.objects.new(name, me); ob.location = o
        self.scene.collection.objects.link(ob); self.obj[name] = ob
        return ob

    # --------------------------------------------------------------- shapes
    def filled(self, pts, step):
        """Triangles filling an outline, with points inside for the relief."""
        a = np.array(pts); n = len(a)
        lo, hi = a.min(0), a.max(0)
        gx, gy = np.meshgrid(np.arange(lo[0], hi[0], step), np.arange(lo[1], hi[1], step))
        gx[1::2] += step / 2
        g = np.stack([gx.ravel(), gy.ravel()], 1)
        inside = np.zeros(len(g), bool)
        for i in range(n):
            (xa, ya), (xb, yb) = a[i - 1], a[i]
            if ya == yb: continue
            hit = (ya > g[:, 1]) != (yb > g[:, 1])
            inside ^= hit & (g[:, 0] < xa + (g[:, 1] - ya) / (yb - ya) * (xb - xa))
        g = g[inside]
        dist = self.edge_distance(g, a); g = g[dist > step * .55]
        v = [Vector(p) for p in np.vstack([a, g])]
        out = delaunay_2d_cdt(v, [], [list(range(n))], 1, 1e-4)
        q = np.array([tuple(x) for x in out[0]])
        d = self.edge_distance(q, a); d[d < .6] = 0
        return q, [tuple(f) for f in out[2]], d

    @staticmethod
    def edge_distance(g, a):
        best = np.full(len(g), 1e9)
        for i in range(len(a)):
            p, q = a[i - 1], a[i]; e = q - p; t = np.clip(((g - p) @ e) / max(e @ e, 1e-9), 0, 1)
            best = np.minimum(best, np.hypot(*(g - p - t[:, None] * e).T))
        return best

    def waterline(self, name):
        """For each column of a hill, the lowest row of its outline."""
        a = np.array([(-80 if u <= 0 else W + 80 if u >= W else u, v) for u, v in BY_NAME[name]["outline"]], float)
        us = np.arange(-80, W + 81)
        low = np.full(len(us), np.nan)
        for i in range(len(a)):
            (ua, va), (ub, vb) = a[i - 1], a[i]
            if ua > ub: ua, va, ub, vb = ub, vb, ua, va
            i0, i1 = int(math.ceil(ua)) + 80, int(math.floor(ub)) + 80
            for j in range(max(i0, 0), min(i1, len(us) - 1) + 1):
                v = va if ub == ua else va + (us[j] - ua) / (ub - ua) * (vb - va)
                low[j] = np.nanmax([low[j], v])
        ok = ~np.isnan(low); low = np.interp(us, us[ok], low[ok])
        k = np.hanning(61); k /= k.sum()        # soften the steps between ledges
        return us, np.convolve(np.pad(low, 30, mode="edge"), k, "valid")

    def hill_depth(self, p, q, dist):
        us, low = self.waterline(p["name"])
        vb = np.interp(q[:, 0], us, low); d0 = F * EYE / (np.maximum(vb, p.get("floor", p["base"] - 70)) - HORIZON)
        t = np.clip(dist / p["r"], 0, 1); dome = np.sqrt(1 - (1 - t) ** 2)
        return d0 * (1 + (p["lean"] * np.maximum(vb - q[:, 1], 0) - p["amount"] * dome) / F)

    def piece(self, p):
        name, kind = p["name"], p["kind"]
        mat = self.paper(name)
        if kind == "house":
            verts, faces = [], []
            for f in p["faces"]:
                k = len(verts)
                # A plane is a straight line in 1/distance, so fit one: no creases.
                A = np.array([(u, v, 1) for u, v, _ in f], float)
                b = np.array([1 / (p["d"] * (1 + push / F)) for _, _, push in f])
                fit = np.linalg.lstsq(A / (1000, 1000, 1), b, rcond=None)[0] / (1000, 1000, 1)
                verts += [at(u, v, 1 / float(fit @ (u, v, 1))) for u, v, _ in f]
                faces.append(tuple(range(k, k + len(f))))
            base = max((q for f in p["faces"] for q in f), key=lambda q: q[1])
            ob = self.mesh(name, verts, faces, [mat], origin=at(base[0], base[1], p["d"]))
            m = ob.modifiers.new("thick", "SOLIDIFY"); m.thickness = .06; m.offset = -1
            return ob
        if kind == "card":
            us = [q[0] for q in p["outline"]]; vs = [q[1] for q in p["outline"]]
            u0, u1, v0, v1 = max(min(us) - 6, -80), min(max(us) + 6, W + 80), min(vs) - 6, max(vs) + 6
            if min(us) <= 0: u0 = -80
            cols, d = 24, p["d"]
            grid = [(u0 + (u1 - u0) * i / cols, v) for v in np.linspace(v0, v1, 9) for i in range(cols + 1)]
            verts = [at(u, v, d) for u, v in grid]; c = cols + 1
            faces = [(j * c + i, j * c + i + 1, (j + 1) * c + i + 1, (j + 1) * c + i) for j in range(8) for i in range(cols)]
            return self.mesh(name, verts, faces, [mat], origin=at((u0 + u1) / 2, v1, d))
        pts = self.cut[name]["outline"]
        if kind == "land":
            q, tris, _ = self.filled(pts, 90)
            q[:, 1] = np.maximum(q[:, 1], 1500)
            # Flat behind the houses; under them it falls away, so it buries nothing.
            verts = [at(u, v, ground(v, LAND) if v < 2080 else ground(2080, LAND) - (v - 2080) / 816 * 4) for u, v in q]
            n = len(verts); edge = self.border(tris)
            verts += [v - Vector((0, 0, 4)) for v in verts]
            faces = tris + [(a, b, b + n, a + n) for a, b in edge]
            return self.mesh(name, verts, faces, [mat])
        size = max(np.ptp([q[0] for q in pts]), np.ptp([q[1] for q in pts]))
        step = float(np.clip(size / 34, 6, 22))
        q, tris, dist = self.filled(pts, step)
        lowest = q[np.argmax(q[:, 1])]
        if kind == "puff":
            if p.get("skirt"):
                d = self.hill_depth(p, q, dist)
            else:
                t = np.clip(dist / p["r"], 0, 1); dome = np.sqrt(1 - (1 - t) ** 2)
                d = p["d"] * (1 - p["amount"] * dome / F)
        elif kind == "fold":
            d0 = p["d"]
            if p.get("on"):                     # sits on a hill
                h = BY_NAME[p["on"]]; hp = np.array(self.cut[p["on"]]["outline"])
                e = np.array(p["outline"], float); d0 = self.hill_depth(h, e, self.edge_distance(e, hp)).min() - .5
            p["d"] = d0
            d = d0 * (1 + (np.abs(q[:, 0] - p["uc"]) * .8 + np.maximum(p["ev"] - q[:, 1], 0) * 1.6) / F)
        else:
            d = p["d"] * (1 + p["lean"] * (lowest[1] - q[:, 1]) / F)
        verts = [at(u, v, k) for (u, v), k in zip(q, d)]
        n = len(verts); edge = self.border(tris); faces = list(tris); mats = [mat]
        if p.get("skirt"):
            # Bare rock below the waterline, down to where the bay's floor would be.
            us, low = self.waterline(name)
            wet = [(a, b) for a, b in edge if min(q[a][1] - np.interp(q[a][0], us, low), q[b][1] - np.interp(q[b][0], us, low)) > -14]
            deep = 2.2 * float(np.max(d)) * .1 + 6
            verts += [v - Vector((0, 0, deep)) for v in verts]
            faces += [(a, b, b + n, a + n) for a, b in wet]
            mats.append(self.rock(float(np.min(d))))
            ob = self.mesh(name, verts, faces, mats, True, origin=(verts[0][0], float(np.min(d)), 0))
            for f in ob.data.polygons[len(tris):]: f.material_index = 1
            return ob
        # Close the back, so it is solid and casts a full shadow.
        back = p["d"] * (1 + (.5 * p.get("amount", 20) if kind == "puff" else 14) / F)
        thick = [at(u, v, max(back, k + .02) if kind == "puff" else k * (1 + 14 / F)) for (u, v), k in zip(q, d)]
        verts += thick
        faces += [tuple(i + n for i in reversed(f)) for f in tris] + [(b, a, a + n, b + n) for a, b in edge]
        return self.mesh(name, verts, faces, mats, kind == "puff", origin=at((q[:, 0].min() + q[:, 0].max()) / 2, lowest[1], p["d"]))

    @staticmethod
    def border(tris):
        seen = {}
        for t in tris:
            for i in range(len(t)): seen[(t[i], t[(i + 1) % len(t)])] = 1
        return [(a, b) for a, b in seen if (b, a) not in seen]

    def rock(self, d):
        """Cracked stone, drawn in ink. Its blocks look the same size at any distance."""
        m = bpy.data.materials.new("rock"); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links
        b = n["Principled BSDF"]; b.inputs["Roughness"].default_value = .9; b.inputs["Specular IOR Level"].default_value = .1
        k = F / d / 95
        g = n.new("ShaderNodeNewGeometry"); mp = n.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (k, k, k * .42)
        ns = n.new("ShaderNodeTexNoise"); ns.inputs["Scale"].default_value = 1.6; ns.inputs["Detail"].default_value = 3
        sc = n.new("ShaderNodeVectorMath"); sc.operation = "SCALE"; sc.inputs["Scale"].default_value = .5
        ad = n.new("ShaderNodeVectorMath"); ad.operation = "ADD"
        l.new(g.outputs["Position"], mp.inputs[0]); l.new(mp.outputs[0], ns.inputs[0]); l.new(ns.outputs["Color"], sc.inputs[0])
        l.new(mp.outputs[0], ad.inputs[0]); l.new(sc.outputs[0], ad.inputs[1])
        cell = n.new("ShaderNodeTexVoronoi"); edge = n.new("ShaderNodeTexVoronoi"); edge.feature = "DISTANCE_TO_EDGE"
        for x in (cell, edge): x.inputs["Scale"].default_value = 1; l.new(ad.outputs[0], x.inputs["Vector"])
        sp = n.new("ShaderNodeSeparateColor"); l.new(cell.outputs["Color"], sp.inputs[0])
        r = n.new("ShaderNodeValToRGB"); e = r.color_ramp.elements
        e[0].color = (.70, .38, .22, 1); e[1].color = (.90, .58, .38, 1); l.new(sp.outputs[0], r.inputs[0])
        ln = n.new("ShaderNodeMapRange"); ln.inputs[1].default_value = .012; ln.inputs[2].default_value = .035; l.new(edge.outputs["Distance"], ln.inputs[0])
        mx = n.new("ShaderNodeMix"); mx.data_type = "RGBA"; mx.inputs[6].default_value = (.035, .025, .02, 1)
        l.new(ln.outputs[0], mx.inputs[0]); l.new(r.outputs[0], mx.inputs[7]); l.new(mx.outputs[2], b.inputs["Base Color"])
        return m

    # ------------------------------------------------------- sky, sun, water
    def glow(self, name, color_from, strength, alpha=None):
        m = bpy.data.materials.new(name); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links
        n.remove(n["Principled BSDF"]); out = n["Material Output"]
        e = n.new("ShaderNodeEmission"); e.inputs[1].default_value = strength; e.name = "glow"
        if isinstance(color_from, tuple): e.inputs[0].default_value = color_from
        else: l.new(self.projected(m, color_from).outputs["Color"], e.inputs[0])
        l.new(e.outputs[0], out.inputs[0])
        return m, e, out

    def sky(self):
        d = SKY; c = [(-400, -400), (W + 400, -400), (W + 400, H + 400), (-400, H + 400)]
        m, _, _ = self.glow("sky", "sky", 1.0)
        ob = self.mesh("sky", [at(u, v, d) for u, v in c], [(0, 1, 2, 3)], [m])
        ob.visible_diffuse = False; ob.visible_shadow = False
        # the sun: a shallow dome, glowing
        cx, cy, rx, ry = SUN["cx"], SUN["cy"], SUN["rx"] - 1, SUN["ry"] - 1
        verts, faces, rings, seg = [at(cx, cy, SUN_D * .985)], [], 8, 96
        for r in range(1, rings + 1):
            k = r / rings
            verts += [at(cx + rx * k * math.cos(2 * math.pi * i / seg), cy + ry * k * math.sin(2 * math.pi * i / seg), SUN_D * (1 - .015 * math.sqrt(1 - k * k))) for i in range(seg)]
        for i in range(seg):
            faces.append((0, 1 + i, 1 + (i + 1) % seg))
            for r in range(rings - 1):
                a, b = 1 + r * seg, 1 + (r + 1) * seg
                faces.append((a + i, b + i, b + (i + 1) % seg, a + (i + 1) % seg))
        m, self.sun_glow, _ = self.glow("sun", "sun", 1.0)
        ob = self.mesh("sun", verts, faces, [m], origin=at(cx, cy, SUN_D)); ob.visible_diffuse = False; ob.visible_shadow = False
        # its halo
        R = 1150; d = SUN_D * 1.05
        m, e, out = self.glow("halo", (1.0, .50, .16, 1), 0.0); n, l = m.node_tree.nodes, m.node_tree.links
        self.halo_glow = e
        tc = n.new("ShaderNodeTexCoord"); ln = n.new("ShaderNodeVectorMath"); ln.operation = "LENGTH"
        sc = n.new("ShaderNodeVectorMath"); sc.operation = "SCALE"; sc.inputs["Scale"].default_value = F / (R * d)
        l.new(tc.outputs["Object"], sc.inputs[0]); l.new(sc.outputs[0], ln.inputs[0])
        r = n.new("ShaderNodeValToRGB"); el = r.color_ramp.elements; r.color_ramp.interpolation = "EASE"
        el[0].position, el[0].color = .12, (1, 1, 1, 1); el[1].position, el[1].color = 1, (0, 0, 0, 1)
        x = el.new(.42); x.color = (.22, .22, .22, 1)
        l.new(ln.outputs["Value"], r.inputs[0])
        t = n.new("ShaderNodeBsdfTransparent"); s = n.new("ShaderNodeAddShader"); em = n.new("ShaderNodeMath"); em.operation = "MULTIPLY"
        v = n.new("ShaderNodeValue"); v.name = "halo"; v.outputs[0].default_value = .35; self.halo = v
        l.new(r.outputs[0], em.inputs[0]); l.new(v.outputs[0], em.inputs[1]); l.new(em.outputs[0], e.inputs[1])
        l.new(e.outputs[0], s.inputs[0]); l.new(t.outputs[0], s.inputs[1]); l.new(s.outputs[0], out.inputs[0])
        ob = self.mesh("halo", [at(cx + a * R, cy + b * R, d) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [(0, 1, 2, 3)], [m], origin=at(cx, cy, d))
        ob.visible_diffuse = False; ob.visible_shadow = False

    def water(self):
        ds = np.geomspace(HINGE, 18000, 40); verts = [(s * k * .5, k, 0) for k in ds for s in (-1, 1)]
        faces = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(len(ds) - 1)]
        m = bpy.data.materials.new("water"); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links
        n.remove(n["Principled BSDF"]); out = n["Material Output"]
        t = self.projected(m, "water")
        df = n.new("ShaderNodeBsdfDiffuse")
        tint = n.new("ShaderNodeMix"); tint.data_type = "RGBA"; tint.blend_type = "MULTIPLY"; tint.inputs[0].default_value = 1
        tint.inputs[7].default_value = (.62, .86, .84, 1)     # cooler than the cream icon, once the sun is on it
        l.new(t.outputs[0], tint.inputs[6]); l.new(tint.outputs[2], df.inputs[0])
        gl = n.new("ShaderNodeBsdfAnisotropic") if hasattr(bpy.types, "ShaderNodeBsdfAnisotropic") else n.new("ShaderNodeBsdfGlossy")
        gl.inputs["Roughness"].default_value = .16
        # moving ripples, fading out with distance
        g = n.new("ShaderNodeNewGeometry"); mp = n.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (.55, 1.5, 1)
        ns = n.new("ShaderNodeTexNoise"); ns.noise_dimensions = "4D"; ns.inputs["Scale"].default_value = .8; ns.inputs["Detail"].default_value = 3
        self.wave_time = ns.inputs["W"]
        cd = n.new("ShaderNodeCameraData"); fd = n.new("ShaderNodeMapRange")
        for i, v in ((1, 30), (2, 260), (3, .55), (4, .04)): fd.inputs[i].default_value = v
        bp = n.new("ShaderNodeBump"); bp.inputs["Distance"].default_value = .22
        l.new(g.outputs["Position"], mp.inputs[0]); l.new(mp.outputs[0], ns.inputs[0]); l.new(ns.outputs["Fac"], bp.inputs["Height"])
        l.new(cd.outputs["View Distance"], fd.inputs[0]); l.new(fd.outputs[0], bp.inputs["Strength"]); l.new(bp.outputs[0], gl.inputs["Normal"])
        fr = n.new("ShaderNodeFresnel"); fr.inputs[0].default_value = 1.33; l.new(bp.outputs[0], fr.inputs["Normal"])
        mr = n.new("ShaderNodeMapRange")
        for i, v in ((1, 0), (2, .7), (3, .20), (4, .46)): mr.inputs[i].default_value = v
        mx = n.new("ShaderNodeMixShader"); l.new(fr.outputs[0], mr.inputs[0]); l.new(mr.outputs[0], mx.inputs[0])
        l.new(df.outputs[0], mx.inputs[1]); l.new(gl.outputs[0], mx.inputs[2]); l.new(mx.outputs[0], out.inputs[0])
        ob = self.mesh("water", verts, faces, [m], origin=(0, HINGE, 0))
        ob.visible_shadow = ob.visible_diffuse = False    # or the cliffs darken the moment it appears

    # ------------------------------------------------------------- app icon
    def icon(self):
        s, th = ICON["size"], ICON["thick"]; a = s / 2; bm = bmesh.new()
        pts = []
        for i in range(160):
            w = 2 * math.pi * i / 160; c, z = math.cos(w), math.sin(w); e = 2 / 5
            pts.append((a * math.copysign(abs(c) ** e, c), a * math.copysign(abs(z) ** e, z)))
        # front face, a rounded rim, straight sides, back
        rims = [(0, .0), (.012, .035), (.045, .09), (.10, .14), (.10, th - .1), (.03, th)]
        rings = []
        for inset, y in [(.16, 0), (.10, .005), (.05, .03), (.015, .08), (0, .16), (0, th - .16), (.05, th - .03), (.16, th)]:
            k = (a - inset) / a; rings.append([bm.verts.new((x * k, y, z * k)) for x, z in pts])
        N = len(pts)
        bm.faces.new(list(reversed(rings[0]))); bm.faces.new(rings[-1])
        for r0, r1 in zip(rings, rings[1:]):
            for i in range(N): bm.faces.new((r0[i], r0[(i + 1) % N], r1[(i + 1) % N], r1[i]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new("icon"); bm.to_mesh(me); bm.free()
        uv = me.uv_layers.new(name="UV")
        for lp in me.loops:
            v = me.vertices[lp.vertex_index].co; uv.data[lp.index].uv = (v.x / s + .5, v.z / s + .5)
        me.polygons.foreach_set("use_smooth", [len(f.vertices) == 4 for f in me.polygons])
        m = bpy.data.materials.new("icon"); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links
        b = n["Principled BSDF"]; b.inputs["Roughness"].default_value = .42; b.inputs["Specular IOR Level"].default_value = .35
        t = n.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(os.path.join(HERE, "../../Caffy/Assets.xcassets/AppIcon.appiconset/AppIcon.png")); t.extension = "EXTEND"
        l.new(t.outputs[0], b.inputs["Base Color"]); me.materials.append(m)
        ob = bpy.data.objects.new("icon", me); d = ICON["d"]; ob.location = at(CU, H / 2, d)
        self.scene.collection.objects.link(ob); self.obj["icon"] = ob

    # ----------------------------------------------------- camera and lights
    def camera(self):
        c = bpy.data.cameras.new("camera"); c.sensor_fit = "VERTICAL"; c.sensor_height = 24; c.lens = 24 * F / H
        c.shift_y = -(H / 2 - HORIZON) / H; c.clip_start = .1; c.clip_end = 60000
        ob = bpy.data.objects.new("camera", c); ob.location = (0, 0, EYE); ob.rotation_euler = (math.pi / 2, 0, 0)
        self.scene.collection.objects.link(ob); self.scene.camera = ob; self.cam = ob

    def lamp(self, name, towards_sun, color, strength, soft):
        s = bpy.data.lights.new(name, "SUN"); s.color = color; s.energy = strength; s.angle = math.radians(soft)
        ob = bpy.data.objects.new(name, s); ob.rotation_euler = Vector(towards_sun).to_track_quat("Z", "Y").to_euler()
        self.scene.collection.objects.link(ob); return ob

    def lights(self):
        self.key = self.lamp("sunlight", (.80, -.34, .46), (1.0, .66, .36), 4.3, 2.0)
        self.rim = self.lamp("sunlight behind", (.30, .86, .30), (1.0, .45, .16), 1.4, 3)
        w = bpy.data.worlds.new("ambient"); w.use_nodes = True; self.scene.world = w
        self.ambient = w.node_tree.nodes["Background"]
        self.ambient.inputs[0].default_value = (.86, .80, .90, 1); self.ambient.inputs[1].default_value = .60

    def quality(self, width, samples, engine="CYCLES"):
        s = self.scene; r = s.render; r.engine = engine
        r.resolution_x, r.resolution_y, r.resolution_percentage = width, width * 16 // 9, 100
        s.view_settings.view_transform = "Standard"; s.view_settings.look = "None"
        r.image_settings.file_format = "PNG"; r.image_settings.color_depth = "8"; r.use_persistent_data = False   # reusing data between frames dropped the whole scene on some
        if engine == "CYCLES":
            import addon_utils; addon_utils.enable("cycles")
            pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
            for d in pr.devices: d.use = d.type == "METAL"
            c = s.cycles; c.device = "GPU"; c.samples = samples; c.use_adaptive_sampling = True; c.adaptive_threshold = .02
            c.use_denoising = True; c.denoiser = "OPENIMAGEDENOISE"; c.denoising_use_gpu = True
            c.max_bounces = 4; c.diffuse_bounces = 2; c.glossy_bounces = 2; c.transparent_max_bounces = 12; c.caustics_reflective = False
            c.sample_clamp_indirect = 4
