"""Comparison experiment (sw-rtqe): sprites drawn by code. Each subject is a 3D figure described here, posed by functions, rendered by Blender.

  blender -b --factory-startup -P claude3d.py -- OUT [subject ...] [--test]

Units are metres; the figure faces -y, +x is its left, z is up. Geometry is written in the rest pose and tied to bones; a pose function gives
the joints at time t (0..1), so nothing changes between frames or facings except the pose. claude3d_post.py turns the renders into sprites.
"""

import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise

FACINGS = ["south", "southeast", "east", "northeast", "north", "northwest", "west", "southwest"]
FRAMES = {"idle": 4, "move": 8, "attack": 6}
SIZE, PITCH = 768, 18
tau = math.tau


def V(*a):
    return np.array(a, float)


def unit(a):
    return a / (np.linalg.norm(a) + 1e-9)


def sn(t):
    return math.sin(tau * t)


def ik(a, target, l1, l2, pole):
    d = target - a
    n = min(np.linalg.norm(d), (l1 + l2) * .999)
    u = unit(d)
    x = (l1 * l1 - l2 * l2 + n * n) / (2 * n)
    h = math.sqrt(max(0, l1 * l1 - x * x))
    p = pole - u * float(pole @ u)
    return a + u * x + unit(p) * h, a + u * n


def step(p, stride, lift, duty=.5):
    p %= 1
    if p < duty:
        return V(0, -stride + 2 * stride * p / duty, 0)
    q = (p - duty) / (1 - duty)
    return V(0, stride * math.cos(math.pi * q), lift * math.sin(math.pi * q))


def rotz(a, deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return V(a[0] * c - a[1] * s, a[0] * s + a[1] * c, a[2])


def frame(a, b, side=None):
    d = unit(b - a)
    if side is None:
        return None
    s = unit(side - d * float(side @ d))
    return np.column_stack([s, d, np.cross(s, d)])


def min_rot(d0, d1):
    return np.array(Vector(d0).rotation_difference(Vector(d1)).to_matrix())


# --- shapes: (verts, faces, smooth)
def from_bm(bm, smooth):
    bm.verts.index_update()
    out = (np.array([v.co[:] for v in bm.verts]), [[v.index for v in f.verts] for f in bm.faces], smooth)
    bm.free()
    return out


def ell(c, r, rot=None, seg=3):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=seg, radius=1)
    v, f, _ = from_bm(bm, True)
    v = v * np.array(r if np.ndim(r) else (r, r, r))
    if rot is not None:
        v = v @ np.array(Matrix.Rotation(math.radians(rot[1]), 3, rot[0])).T
    return v + c, f, True


def cap(p, q, r1, r2):
    bm = bmesh.new()
    for c, r in ((p, r1), (q, r2)):
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=max(r, .004), matrix=Matrix.Translation(Vector(c)))
    h = bmesh.ops.convex_hull(bm, input=bm.verts)
    bmesh.ops.delete(bm, geom=list({g for g in h["geom_interior"] if isinstance(g, bmesh.types.BMVert)}), context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return from_bm(bm, True)


def cyl(p, q, r1, r2=None, n=20):
    p, q = np.array(p, float), np.array(q, float)
    bm = bmesh.new()
    d = q - p
    m = Matrix.Translation(Vector((p + q) / 2)) @ Vector((0, 0, 1)).rotation_difference(Vector(d)).to_matrix().to_4x4()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=r1, radius2=r1 if r2 is None else r2, depth=np.linalg.norm(d), matrix=m)
    return from_bm(bm, False)


def box(c, s, bevel=.02, rot=None, taper=(1, 1), shift=(0, 0)):
    """taper: how wide the top is in x and y compared with the bottom; shift: how far the top is moved."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        top = v.co.z > 0
        v.co.x *= s[0] * (taper[0] if top else 1)
        v.co.y *= s[1] * (taper[1] if top else 1)
        v.co.z *= s[2]
        if top:
            v.co.x += shift[0]
            v.co.y += shift[1]
    if bevel:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(bevel, min(s) * .4), segments=1, affect="EDGES")
    v, f, _ = from_bm(bm, False)
    for axis, deg in (rot or []):
        v = v @ np.array(Matrix.Rotation(math.radians(deg), 3, axis)).T
    return v + np.array(c, float), f, False


def plate(points, thick):
    """A thin flat shape through the given points (a fan), thickened along its normal."""
    p = np.array(points, float)
    n = unit(np.cross(p[1] - p[0], p[2] - p[0])) * thick / 2
    k = len(p)
    f = [list(range(k)), [2 * k - 1 - i for i in range(k)]] + [[i, i + k, (i + 1) % k + k, (i + 1) % k][::-1] for i in range(k)]
    return np.vstack([p + n, p - n]), f, False


# --- model base
class Model:
    scale, mid, voxel, smooth, skin_k = 2.4, .95, .022, 6, .05
    bump = 0.0

    def __init__(self, anim):
        self.anim, self.blobs, self.rigids = anim, [], []
        self.rest = self.joints("rest", 0)
        self.bones = self.make_bones()
        self.build()

    def blob(self, bone, shape, col, smear=0):
        self.blobs.append((bone, shape, np.array(col, float)))

    def rigid(self, bone, shape, col):
        self.rigids.append((bone, shape, np.array(col, float)))

    def extra(self, anim, t):
        return []

    def color(self, p, n, c, bone):
        return c

    def xf(self, name, j):
        b = self.bones[name]
        r = self.rest
        a0, b0, a1, b1 = r[b[0]], r[b[1]], j[b[0]], j[b[1]]
        if len(b) == 3:
            R = frame(a1, b1, j[b[2]]) @ frame(a0, b0, r[b[2]]).T
        else:
            R = min_rot(b0 - a0, b1 - a1)
        return R, a1 - R @ a0

    def skin(self):
        """Blend the blobs into one skin, colour each point, and work out how much each bone moves it."""
        if not self.blobs:
            self.sv = None
            return
        vs, fs, off = [], [], 0
        for _, (v, f, _s), _c in self.blobs:
            vs.append(v)
            fs += [[i + off for i in q] for q in f]
            off += len(v)
        me = bpy.data.meshes.new("s")
        me.from_pydata(np.vstack(vs).tolist(), [], fs)
        ob = bpy.data.objects.new("s", me)
        bpy.context.collection.objects.link(ob)
        m = ob.modifiers.new("r", "REMESH")
        m.mode, m.voxel_size = "VOXEL", self.voxel
        m = ob.modifiers.new("m", "SMOOTH")
        m.factor, m.iterations = .5, self.smooth
        ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
        e = ev.to_mesh()
        n = len(e.vertices)
        co, no = np.empty(n * 3), np.empty(n * 3)
        e.vertices.foreach_get("co", co)
        e.vertices.foreach_get("normal", no)
        co, no = co.reshape(-1, 3), no.reshape(-1, 3)
        self.sf = [list(p.vertices) for p in e.polygons]
        bpy.data.objects.remove(ob)
        names = sorted({b for b, _, _ in self.blobs})
        dist = np.full((n, len(self.blobs)), 9.)
        for k, (_, (v, _f, _s), _c) in enumerate(self.blobs):
            for i in range(0, n, 2000):
                dist[i:i + 2000, k] = np.sqrt(((co[i:i + 2000, None] - v[None]) ** 2).sum(2)).min(1)
        w = np.stack([dist[:, [k for k, b in enumerate(self.blobs) if b[0] == nm]].min(1) for nm in names], 1)
        w = np.exp(-(w - w.min(1, keepdims=True)) / self.skin_k)
        self.sw, self.sn_ = w / w.sum(1, keepdims=True), names
        best = dist.argmin(1)
        cols = np.array([self.color(co[i], no[i], self.blobs[best[i]][2], self.blobs[best[i]][0]) for i in range(n)])
        if self.bump:
            for i in range(n):
                d = noise.voronoi(Vector(co[i]) * self.bump_scale)[0]
                co[i] += no[i] * self.bump * (d[1] - d[0] - .25)
        self.sv, self.sc = co, cols

    def mesh(self, t):
        j = self.joints(self.anim, t)
        V_, F, C, S, off = [], [], [], [], 0
        if self.sv is not None:
            out = np.zeros_like(self.sv)
            for k, nm in enumerate(self.sn_):
                R, o = self.xf(nm, j)
                out += self.sw[:, k:k + 1] * (self.sv @ R.T + o)
            V_.append(out)
            C.append(self.sc)
            F += self.sf
            S += [True] * len(self.sf)
            off = len(out)
        cache = {}
        items = [(b, s, c) for b, s, c in self.rigids] + [(None, s, np.array(c, float)) for s, c in self.extra(self.anim, t)]
        for b, (v, f, s), c in items:
            if b:
                R, o = cache.setdefault(b, self.xf(b, j))
                v = v @ R.T + o
            V_.append(v)
            C.append(np.tile(c, (len(v), 1)))
            F += [[i + off for i in q] for q in f]
            S += [s] * len(f)
            off += len(v)
        return np.vstack(V_), F, np.vstack(C), S


def spots(p, c, dark, freq, cut):
    d = noise.noise(Vector(p) * freq)
    return dark if d > cut else c


# --- colours (display values 0..1)
def hexc(h):
    return V(*[int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


GUN, STEEL, BOOT, TEAM = hexc("2f333a"), hexc("6d7480"), hexc("3a2f2a"), hexc("d9772b")


class Human(Model):
    scale, mid, voxel = 2.75, .98, .016

    def joints(self, a, t):
        rest = a == "rest"
        mv = a == "move"
        bob = .022 * math.cos(2 * tau * t) if mv else (.008 * sn(t) if a == "idle" else 0)
        tw = 9 * sn(t + .25) if mv else 0
        rec = max(0, 1 - abs(t * 6 - 3) / 1.2) if a == "attack" else 0
        up = [0, .5, 1, 1, 1, .5][round(t * 6) % 6] if a == "attack" else 0
        crouch = -.05 * up
        hip = V(0, .02, .98 + bob + crouch)
        j = {"hip": hip, "waist": hip + V(0, 0, .16), "neck": hip + V(0, -.04 - .05 * up + .03 * rec, .53 + (.006 * sn(t) if a == "idle" else 0))}
        j["top"] = j["neck"] + V(0, -.03 - .03 * up, .28)
        j["SP"] = rotz(V(1, 0, 0), -tw * .6)
        j["SC"] = rotz(V(1, 0, 0), tw - 14 * up)
        j["SH"] = V(1, 0, 0)
        hl = .92 + crouch
        for s, n in ((1, "L"), (-1, "R")):
            h = hip + .1 * s * j["SP"]
            if mv:
                f = step(t + (0 if s > 0 else .5), .3, .13)
            elif rest:
                f = V(.06 * s, 0, 0)
            else:
                f = V(.07 * s, (-.12 if s > 0 else .1) * (1 + up), 0)
            an = V(.1 * s, .02, .1) + f
            roll = 0
            if mv:
                p = (t + (0 if s > 0 else .5)) % 1
                roll = .10 if .42 < p < .8 else (-.05 if p > .9 or p < .05 else 0)
            an[2] += max(0, roll) * .5
            k, an = ik(h, an, .45, .45, V(.15 * s, -1, 0))
            j["h" + n], j["k" + n], j["a" + n], j["t" + n] = h, k, an, an + V(.03 * s, -.17, -.06 - roll * .6)
            j["s" + n] = j["neck"] + V(0, 0, -.06) + .235 * s * j["SC"]
        if rest:
            for s, n in ((1, "L"), (-1, "R")):
                j["e" + n] = j["s" + n] + V(.16 * s, 0, -.25)
                j["w" + n] = j["e" + n] + V(.13 * s, -.04, -.22)
                j["f" + n] = j["w" + n] + V(.05 * s, -.02, -.09)
            j["g0"], j["g1"] = V(0, 0, 0), V(0, -1, 0)
        else:
            low0, low1 = j["neck"] + V(-.13, -.24, -.30), V(.62, -.62, -.28)
            hi0, hi1 = j["neck"] + V(-.15, -.27 + .05 * rec, .0), V(.03, -1, .02 + .07 * rec)
            g0 = low0 * (1 - up) + hi0 * up
            gd = unit(unit(low1) * (1 - up) + unit(hi1) * up)
            if mv:
                gd = rotz(gd, tw)
            j["g0"], j["g1"] = g0, g0 + gd
            for n, w, pole in (("R", g0 + V(0, .02, -.03), V(-.9, .5, -.8)), ("L", g0 + gd * .33 + V(0, 0, -.02), V(.9, .1, -1))):
                e, w = ik(j["s" + n], w, .29, .27, pole)
                j["e" + n], j["w" + n], j["f" + n] = e, w, w + gd * .07 + V(0, 0, .02)
        j["SG"] = V(0, 0, 1)
        return j

    def make_bones(self):
        b = {"pel": ("hip", "waist", "SP"), "chest": ("waist", "neck", "SC"), "head": ("neck", "top", "SH"), "gun": ("g0", "g1", "SG")}
        for n in "LR":
            b |= {"th" + n: ("h" + n, "k" + n), "sh" + n: ("k" + n, "a" + n), "ft" + n: ("a" + n, "t" + n), "ua" + n: ("s" + n, "e" + n),
                  "fa" + n: ("e" + n, "w" + n), "ha" + n: ("w" + n, "f" + n)}
        return b

    def color(self, p, n, c, bone):
        if bone[:2] in ("th", "sh", "ua", "fa", "pe") or bone == "chest":
            return spots(p, c, c * .78, 9, .12)
        return c

    def build(self):
        cloth, armor, arm2, web, skin = hexc("7c7a4a"), hexc("566043"), hexc("454d38"), hexc("8d7b52"), hexc("2c2d30")
        r = self.rest
        self.blob("pel", ell(r["hip"] + V(0, 0, .03), (.165, .125, .13)), cloth)
        self.blob("chest", cap(r["waist"], r["neck"] + V(0, 0, -.14), .135, .165), cloth)
        self.blob("chest", ell(r["neck"] + V(0, .0, -.1), (.22, .125, .1)), cloth)
        for s, n in ((1, "L"), (-1, "R")):
            q = {k: r[k + n] for k in "hkatsewf"}
            self.blob("th" + n, cap(q["h"], q["k"], .112, .08), cloth)
            self.blob("sh" + n, cap(q["k"], q["a"] + V(0, 0, .1), .082, .072), cloth)
            self.blob("ua" + n, cap(q["s"], q["e"], .075, .062), cloth)
            self.blob("fa" + n, cap(q["e"], q["w"], .064, .05), cloth)
            self.rigid("ha" + n, cap(q["w"], q["f"], .05, .042), skin)
            self.rigid("sh" + n, cap(q["a"] + V(0, 0, .17), q["a"], .086, .07), BOOT)
            self.rigid("ft" + n, cap(q["a"] + V(0, .02, -.03), q["t"] + V(0, 0, .015), .068, .052), BOOT)
            self.rigid("ft" + n, box((q["a"] + q["t"]) / 2 + V(0, .015, -.055), (.125, .29, .035), .012), hexc("1e1b1b"))
            self.rigid("sh" + n, ell(q["k"] + V(0, -.04, 0), (.08, .075, .095)), arm2)
            self.rigid("sh" + n, cap(q["k"] * .8 + q["a"] * .2 + V(0, -.035, 0), q["k"] * .4 + q["a"] * .6 + V(0, -.03, 0), .066, .058), armor)
            self.rigid("ua" + n, ell(q["s"] + V(.035 * s, 0, -.01), (.1, .105, .11)), armor)
            self.rigid("ua" + n, box(q["s"] + V(.1 * s, 0, -.07), (.03, .12, .1), .01, [("Y", 32 * -s)]), TEAM if s > 0 else arm2)
            self.rigid("fa" + n, cap(q["e"] * .75 + q["w"] * .25, q["e"] * .25 + q["w"] * .75, .074, .062), arm2)
            self.rigid("th" + n, box(q["h"] + V(.11 * s, 0, -.2), (.07, .15, .17), .02), web)
        n, w, h = r["neck"], r["waist"], r["hip"]
        self.rigid("chest", box(n + V(0, -.115, -.2), (.34, .12, .26), .035, taper=(.9, .8)), armor)
        self.rigid("chest", box(n + V(0, -.17, -.14), (.2, .03, .1), .01), arm2)
        self.rigid("chest", box(n + V(0, -.105, -.385), (.26, .1, .09), .025), arm2)
        self.rigid("chest", box(n + V(0, .1, -.2), (.34, .1, .3), .03), armor)
        self.rigid("chest", box(n + V(0, .21, -.22), (.3, .16, .36), .04, taper=(.92, .85)), arm2)
        self.rigid("chest", box(n + V(0, .3, -.28), (.22, .06, .16), .02), web)
        self.rigid("chest", cyl(n + V(0, .2, 0) + V(-.19, 0, 0), n + V(.19, .2, 0), .065), web)
        self.rigid("chest", cyl(n + V(-.12, .24, 0), n + V(-.12, .24, .36), .008, .004, 6), GUN)
        for s in (1, -1):
            self.rigid("chest", box(n + V(.13 * s, -.02, -.0), (.06, .26, .05), .015), web)
        self.rigid("pel", box(h + V(0, 0, .1), (.35, .27, .06), .02), BOOT)
        for x in (-.12, 0, .12):
            self.rigid("pel", box(h + V(x, -.15, .06), (.09, .06, .12), .015), web)
        for s in (1, -1):
            self.rigid("pel", box(h + V(.19 * s, .02, .05), (.06, .12, .14), .015), web)
        c = n + V(0, -.02, .17)
        self.rigid("head", cap(n + V(0, 0, -.02), n + V(0, -.01, .08), .07, .07), skin)
        self.rigid("head", ell(c + V(0, 0, .03), (.135, .155, .14)), armor)
        self.rigid("head", box(c + V(0, .0, .035), (.285, .3, .05), .02), arm2)
        self.rigid("head", ell(c + V(0, -.055, -.02), (.112, .115, .085)), hexc("5fb7d6"))
        self.rigid("head", box(c + V(0, -.1, -.09), (.14, .13, .08), .03, taper=(1.1, 1)), arm2)
        for s in (1, -1):
            self.rigid("head", cyl(c + V(.11 * s, 0, -.03), c + V(.16 * s, 0, -.03), .055), arm2)
            self.rigid("head", cyl(c + V(.05 * s, -.15, -.1), c + V(.07 * s, -.2, -.11), .028), GUN)
        self.rigid("head", box(c + V(0, .02, .175), (.05, .2, .02), .005), TEAM)
        # rifle along -y from the grip
        g = lambda *a, col=GUN: self.rigid("gun", box(V(*a[:3]), a[3:6], .01), col)
        g(0, -.1, .03, .055, .34, .09)
        g(0, .2, .01, .05, .24, .1)
        g(0, -.36, .035, .06, .22, .07, col=hexc("454b54"))
        g(0, 0, -.06, .04, .05, .12)
        self.rigid("gun", box(V(0, -.17, -.09), (.04, .07, .16), .01, [("X", 12)]), hexc("454b54"))
        g(0, -.1, .1, .04, .16, .045, col=hexc("454b54"))
        self.rigid("gun", cyl((0, -.46, .04), (0, -.66, .04), .016), GUN)
        self.rigid("gun", cyl((0, -.64, .04), (0, -.71, .04), .025), GUN)
        self.rigid("gun", cyl((0, -.02, .105), (0, -.19, .105), .026), hexc("5fb7d6") * .6)

    def extra(self, a, t):
        if a == "attack" and round(t * 6) == 3:
            j = self.joints(a, t)
            d = unit(j["g1"] - j["g0"])
            m = j["g0"] + d * .74 + V(0, 0, .04)
            return flash(m, d, .12)
        return []


def flash(m, d, r):
    out = [(ell(m + d * r * .7, r * .42, seg=2), hexc("fff3b0")), (cap(m, m + d * r * 2.2, r * .3, .01), hexc("ffc845"))]
    side = unit(np.cross(d, V(0, 0, 1)))
    for k in range(5):
        q = unit(side * math.cos(tau * k / 5) + np.cross(side, d) * math.sin(tau * k / 5) + d * .5)
        out.append((cap(m, m + q * r * 1.3, r * .2, .008), hexc("ff9a2e")))
    return out


class Tank(Model):
    scale, mid = 6.9, 1.15
    L, WR = 1.75, .27

    def joints(self, a, t):
        rec = {2: .32, 3: .2, 4: .1}.get(round(t * 6), 0) if a == "attack" else 0
        rock = -.035 * rec / .32 if rec else 0
        bob = .012 * sn(2 * t) if a == "move" else 0
        tip = .015 * sn(t) if a == "move" else rock
        o = V(0, rec * .1, bob)
        return {"o": o, "f": o + V(0, -1, tip), "S": V(1, 0, 0), "b0": o + V(0, rec, 0), "b1": o + V(0, rec - 1, tip)}

    def make_bones(self):
        return {"hull": ("o", "f", "S"), "gun": ("b0", "b1", "S")}

    def build(self):
        tan, tan2, dark, rub = hexc("c9a266"), hexc("ad8650"), hexc("7a5f3c"), hexc("3b3836")
        R = lambda *a, b="hull", col=tan, bev=.03, **k: self.rigid(b, box(V(*a[:3]), a[3:6], bev, **k), col)
        R(0, .05, .62, 1.5, 3.3, .42, col=tan2)
        R(0, .12, .94, 2.3, 3.05, .3, taper=(.82, .9), bev=.04)
        R(0, -1.52, .78, 2.0, .62, .4, rot=[("X", -32)], taper=(.95, .9))
        for s in (1, -1):
            R(1.0 * s, 0, .86, .62, 3.75, .09, col=tan2)
            for k in range(4):
                R(1.27 * s, -1.1 + k * .74, .74, .07, .68, .26, col=tan if k % 2 else tan2, bev=.015)
            R(1.0 * s, 1.0, .99, .42, .9, .2, col=tan2)
            R(1.0 * s, -.5, .97, .4, .6, .14, col=dark)
            self.rigid("hull", cyl((.78 * s, -1.75, .9), (.78 * s, -1.84, .9), .09), hexc("fff1c4"))
            R(.8 * s, 1.72, .86, .24, .06, .1, col=hexc("a83a2a"), bev=.01)
        for k in range(6):
            R(0, 1.02 + k * .11, 1.1, 1.25, .05, .03, col=dark, bev=.005)
        R(0, 1.78, .72, 1.2, .1, .26, col=dark)
        for s in (1, -1):
            self.rigid("hull", cyl((.4 * s, 1.75, .8), (.4 * s, 1.92, .8), .09), rub)
        # turret
        self.rigid("hull", cyl((0, -.05, 1.06), (0, -.05, 1.16), .78, n=28), dark)
        R(0, .02, 1.37, 1.75, 1.75, .44, taper=(.72, .7), shift=(0, .1), bev=.05)
        R(0, -.78, 1.36, .95, .5, .36, taper=(.9, .6), shift=(0, .1), bev=.05)
        R(0, .98, 1.42, 1.25, .55, .3, col=tan2)
        for k in (-.4, 0, .4):
            R(k, 1.2, 1.42, .34, .2, .22, col=dark)
        for s in (1, -1):
            R(.72 * s, .1, 1.4, .18, .8, .24, col=tan2, rot=[("Y", 22 * -s)])
            for k in range(3):
                self.rigid("hull", cyl((.74 * s, -.45 + k * .13, 1.45), (.86 * s, -.55 + k * .13, 1.55), .05), rub)
        self.rigid("hull", cyl((.32, .1, 1.58), (.32, .1, 1.7), .27), tan2)
        self.rigid("hull", cyl((.32, .1, 1.7), (.32, .1, 1.73), .22), dark)
        self.rigid("hull", cyl((-.35, .15, 1.58), (-.35, .15, 1.64), .25), tan2)
        R(-.38, -.35, 1.68, .22, .24, .2, col=tan2)
        R(-.38, -.475, 1.69, .15, .02, .1, col=hexc("5fb7d6"), bev=0)
        R(.32, -.14, 1.8, .07, .4, .08, col=GUN)
        self.rigid("hull", cyl((.32, -.3, 1.82), (.32, -.72, 1.82), .022), GUN)
        self.rigid("hull", cyl((-.55, .85, 1.55), (-.55, .9, 2.35), .014, .006, 6), GUN)
        for s in (1, -1):
            R(.67 * s, .5, 1.5, .03, .34, .16, col=TEAM, bev=.005, rot=[("Y", 22 * -s)])
        self.rigid("gun", cyl((0, -.9, 1.36), (0, -1.15, 1.36), .2, .15), dark)
        self.rigid("gun", cyl((0, -1.1, 1.36), (0, -2.65, 1.36), .085, .075), tan)
        self.rigid("gun", cyl((0, -1.65, 1.36), (0, -2.0, 1.36), .12), tan2)
        self.rigid("gun", cyl((0, -2.55, 1.36), (0, -2.8, 1.36), .115), dark)

    def extra(self, a, t):
        out, rub, met, tan2 = [], hexc("3b3836"), hexc("55504a"), hexc("ad8650")
        L, r = 1.45, .33
        per = 4 * L + tau * r
        n = 40
        roll = t * per / n * 2 if a == "move" else 0
        for s in (1, -1):
            x = 1.0 * s
            for k in range(n):
                d = (k * per / n + roll) % per
                if d < 2 * L:
                    c, ang = V(x, -L + d, r - .3 + .3 - r), 0
                    c = V(x, -L + d, .04)
                elif d < 2 * L + math.pi * r:
                    q = (d - 2 * L) / r
                    c, ang = V(x, L + r * math.sin(q), .04 + r - r * math.cos(q)), q
                elif d < 4 * L + math.pi * r:
                    c, ang = V(x, L - (d - 2 * L - math.pi * r), .04 + 2 * r), math.pi
                else:
                    q = (d - 4 * L - math.pi * r) / r
                    c, ang = V(x, -L - r * math.sin(q), .04 + r + r * math.cos(q)), math.pi + q
                out.append((box(c, (.5, .125, .08), .012, [("X", math.degrees(ang))]), rub if k % 2 else met))
            for k in range(7):
                y = -L + k * 2 * L / 6
                rr = .2 if k in (0, 6) else .24
                z = .04 + r if k in (0, 6) else .32
                turn = -roll / rr
                out.append((cyl((x - .22 * s, y, z), (x + .24 * s, y, z), rr, n=18), tan2))
                out.append((cyl((x + .24 * s, y, z), (x + .27 * s, y, z), .09, n=10), met))
                for b in range(5):
                    q = turn + tau * b / 5
                    out.append((cyl((x + .2 * s, y + .6 * rr * math.cos(q), z + .6 * rr * math.sin(q)), (x + .26 * s, y + .6 * rr * math.cos(q), z + .6 * rr * math.sin(q)), .03, n=6), rub))
        if a == "attack" and round(t * 6) == 2:
            out += flash(V(0, -2.75, 1.36), V(0, -1, 0), .26)
        return out


class Quad(Model):
    scale, mid, voxel, smooth, bump, bump_scale = 3.3, .75, .022, 8, .02, 17

    def joints(self, a, t):
        mv, at = a == "move", a == "attack"
        lunge = {0: 0, 1: -.5, 2: .6, 3: 1, 4: .7, 5: .3}[round(t * 6) % 6] if at else 0
        bob = .02 * sn(2 * t) if mv else (.008 * sn(t) if a == "idle" else 0)
        sway = .03 * sn(t) if mv else 0
        dy = -.16 * lunge
        j = {"sh": V(sway, -.5 + dy, 1.0 + bob - .04 * lunge), "mid": V(0, 0 + dy * .8, .98 + bob * .5), "hip": V(-sway, .5 + dy * .5, .95 - bob)}
        j["nk"] = j["sh"] + V(0, -.26 - .04 * lunge, .04 + .0 * lunge)
        hd = .05 * sn(2 * t + .2) if mv else .015 * sn(t + .2)
        j["hd"] = j["nk"] + V(.0, -.16, -.02 + hd * .4 - .05 * lunge)
        j["sn"] = j["hd"] + V(0, -.3, -.12 + .12 * max(0, lunge))
        op = max(0, lunge) * .24
        j["jw"] = j["hd"] + V(0, -.27, -.2 - op)
        tw = .16 * sn(t + .3)
        j["t1"] = j["hip"] + V(tw * .3, .3, -.06)
        j["t2"] = j["t1"] + V(tw, .3, -.2)
        j["t3"] = j["t2"] + V(tw * 1.4, .28, -.05)
        j["S"] = V(1, 0, 0)
        for s, n in ((1, "L"), (-1, "R")):
            for e, y, base, ph in (("F", -.5, "sh", .25), ("B", .52, "hip", 0)):
                h = j[base] + V(.21 * s, 0, -.12)
                p = t + ph + (0 if s > 0 else .5)
                f = step(p, .2, .13, .6) if mv else V(0, 0, 0)
                if at and e == "F":
                    f = V(0, -.22 * lunge if s > 0 else -.08 * lunge, .12 if s > 0 and round(t * 6) in (2,) else 0)
                foot = V(.25 * s, y - (.04 if e == "F" else -.06), .1) + f
                k, ft = ik(h, foot, .42, .42, V(.12 * s, 1 if e == "F" else -1, 0))
                j["h" + e + n], j["k" + e + n], j["a" + e + n], j["t" + e + n] = h, k, ft, ft + V(.01 * s, -.15, -.055)
        return j

    def make_bones(self):
        b = {"b1": ("sh", "mid", "S"), "b2": ("mid", "hip", "S"), "nk": ("sh", "nk", "S"), "hd": ("nk", "hd", "S"), "sn": ("hd", "sn", "S"), "jw": ("hd", "jw", "S"),
             "ta": ("hip", "t1"), "tb": ("t1", "t2"), "tc": ("t2", "t3")}
        for n in "LR":
            for e in "FB":
                b |= {"u" + e + n: ("h" + e + n, "k" + e + n), "l" + e + n: ("k" + e + n, "a" + e + n), "p" + e + n: ("a" + e + n, "t" + e + n)}
        return b

    def color(self, p, n, c, bone):
        if bone in ("b1", "b2", "nk", "hd", "ta", "tb", "tc", "sn", "uFL", "uFR", "uBL", "uBR"):
            stripe = math.sin(p[1] * 21 + 2.2 * noise.noise(Vector(p) * 5)) > .35
            if stripe and p[2] > .86 - .12 * abs(math.sin(p[1] * 10)) and bone not in ("sn",):
                return hexc("5a2c1c")
            if n[2] < -.45:
                return hexc("cfa274")
        return c * (1 + .08 * noise.noise(Vector(p) * 12))

    def build(self):
        hide, horn, nail = hexc("a8532e"), hexc("e6d3ab"), hexc("2d2320")
        r = self.rest
        self.blob("b1", ell(r["sh"] + V(0, .1, -.06), (.3, .38, .33)), hide)
        self.blob("b1", ell(r["sh"] + V(0, .05, .16), (.2, .28, .17)), hide)
        self.blob("b2", cap(r["mid"] + V(0, 0, -.06), r["hip"] + V(0, 0, -.06), .26, .26), hide)
        self.blob("b2", ell(r["hip"] + V(0, 0, -.06), (.28, .28, .28)), hide)
        self.blob("nk", cap(r["sh"] + V(0, -.05, 0), r["nk"], .25, .2), hide)
        self.blob("hd", ell(r["hd"] + V(0, .02, .02), (.19, .2, .17)), hide)
        self.blob("sn", cap(r["hd"] + V(0, -.04, -.03), r["sn"] + V(0, .05, .03), .15, .1), hide)
        self.rigid("jw", cap(r["hd"] + V(0, -.02, -.1), r["jw"] + V(0, .06, .02), .12, .075), hexc("cfa274"))
        self.rigid("jw", ell(r["jw"] + V(0, .1, .06), (.07, .13, .03)), hexc("a43b3b"))
        for a, b, x, y in (("hip", "t1", .2, .14), ("t1", "t2", .14, .09), ("t2", "t3", .09, .03)):
            self.blob({"hip": "ta", "t1": "tb", "t2": "tc"}[a], cap(r[a], r[b], x, y), hide)
        for s, n in ((1, "L"), (-1, "R")):
            for e in "FB":
                h, k, a, t = (r[q + e + n] for q in "hkat")
                big = .17 if e == "F" else .185
                self.blob("u" + e + n, cap(h, k, big, .115), hide)
                self.blob("l" + e + n, cap(k, a, .115, .085), hide)
                self.blob("p" + e + n, cap(a + V(0, 0, -.02), t + V(0, .03, .015), .095, .07), hide * .85)
                for d in (-.06, 0, .06):
                    self.rigid("p" + e + n, cap(t + V(d, .02, .0), t + V(d * 1.25, -.075, -.035), .03, .006), nail)
            self.rigid("hd", ell(r["hd"] + V(.135 * s, -.09, .06), .04), hexc("ffd23f"))
            self.rigid("hd", ell(r["hd"] + V(.16 * s, -.117, .06), .018), hexc("1a1210"))
            self.rigid("hd", cap(r["hd"] + V(.07 * s, -.13, .13), r["hd"] + V(.14 * s, -.03, .1), .02, .026), hide * .7)
            self.rigid("hd", cap(r["hd"] + V(.12 * s, .1, .1), r["hd"] + V(.2 * s, .2, .17), .05, .012), hide * .8)
            self.rigid("sn", cap(r["sn"] + V(.075 * s, .06, -.02), r["sn"] + V(.085 * s, .03, -.14), .028, .005), horn)
            self.rigid("sn", cap(r["sn"] + V(.1 * s, .18, -.06), r["sn"] + V(.1 * s, .17, -.13), .022, .005), horn)
            self.rigid("jw", cap(r["jw"] + V(.065 * s, .05, .05), r["jw"] + V(.075 * s, .02, .13), .022, .005), horn)
            self.rigid("sn", ell(r["sn"] + V(.045 * s, -.045, .06), .022), nail)
        self.rigid("sn", ell(r["sn"] + V(0, -.03, .035), (.07, .04, .05)), hexc("3a2a25"))
        for k in range(8):
            y = -.6 + k * .16
            z = (1.28 if y < -.2 else 1.28 - (y + .2) * .13) - .04 - (.1 if k == 0 else 0)
            self.rigid("b1" if y < 0 else "b2", plate([(0, y - .08, z - .1), (0, y + .1, z - .1), (0, y + .12, z + .1 - .008 * k)], .035), hexc("4a2418"))


class Biped(Model):
    scale, mid, voxel, smooth, bump, bump_scale = 2.9, .98, .022, 7, .022, 15

    def joints(self, a, t):
        mv, at, rest = a == "move", a == "attack", a == "rest"
        k6 = round(t * 6) % 6
        sw = {0: 0, 1: -1, 2: -.6, 3: 1, 4: .8, 5: .3}[k6] if at else 0
        bob = .03 * math.cos(2 * tau * t) if mv else (.012 * sn(t) if a == "idle" else 0)
        tw = (12 * sn(t + .25) if mv else 0) + 22 * sw
        ln = max(0, sw)
        hip = V(0, .12 - .06 * ln, .92 + bob - .05 * ln)
        j = {"hip": hip, "mid": hip + V(0, -.12, .3), "ch": hip + V(0, -.26 - .1 * ln, .62 - .06 * ln)}
        j["nk"] = j["ch"] + V(0, -.16, .14)
        j["hd"] = j["nk"] + V(0, -.14, .12)
        j["sn"] = j["hd"] + V(0, -.26, -.06)
        j["jw"] = j["hd"] + V(0, -.22, -.15 - .13 * (ln + (.6 if at and k6 == 1 else 0)))
        j["SP"], j["SC"], j["S"] = rotz(V(1, 0, 0), -tw * .4), rotz(V(1, 0, 0), tw), V(1, 0, 0)
        tl = .14 * sn(t + .3) if not rest else 0
        j["t1"] = hip + V(tl * .4 - .1 * sw, .34, -.16)
        j["t2"] = j["t1"] + V(tl, .32, -.2)
        j["t3"] = j["t2"] + V(tl * 1.5, .3, -.06)
        for s, n in ((1, "L"), (-1, "R")):
            h = hip + .2 * s * j["SP"] + V(0, 0, -.02)
            f = step(t + (0 if s > 0 else .5), .26, .16, .58) if mv else V(.03 * s, (-.1 if s > 0 else .12) * (0 if rest else 1), 0)
            if at and not rest:
                f = V(.04 * s, -.18 - .1 * ln if s > 0 else .18, 0)
            k, an = ik(h, V(.25 * s, .1, .14) + f, .44, .44, V(.3 * s, -1, 0))
            j["h" + n], j["k" + n], j["a" + n], j["f" + n] = h, k, an, an + V(.03 * s, -.22, -.08)
            sh = j["ch"] + .31 * s * j["SC"] + V(0, 0, .04)
            if rest:
                hand = sh + V(.35 * s, -.1, -.6)
            else:
                hand = sh + V(.16 * s, -.3, -.5) + (V(0, .2 * s * sn(t), 0) if mv else V(0, 0, .012 * sn(t)))
                if at and s < 0:
                    hand = {0: hand, 1: sh + V(-.6, -.15, .02), 2: sh + V(-.55, -.38, .12), 3: sh + V(.3, -.65, -.25), 4: sh + V(.35, -.5, -.4), 5: sh + V(.1, -.4, -.45)}[k6]
                elif at:
                    hand = sh + V(.2, -.2, -.45)
            e, w = ik(sh, hand, .38, .38, V(.9 * s, .7, -.3))
            j["s" + n], j["e" + n], j["w" + n], j["c" + n] = sh, e, w, w + unit(w - e) * .06 + V(-.05 * s, -.1, -.05)
        return j

    def make_bones(self):
        b = {"pe": ("hip", "mid", "SP"), "ch": ("mid", "ch", "SC"), "nk": ("ch", "nk", "SC"), "hd": ("nk", "hd", "S"), "sn": ("hd", "sn", "S"), "jw": ("hd", "jw", "S"),
             "ta": ("hip", "t1"), "tb": ("t1", "t2"), "tc": ("t2", "t3")}
        for n in "LR":
            b |= {"th" + n: ("h" + n, "k" + n), "sh" + n: ("k" + n, "a" + n), "ft" + n: ("a" + n, "f" + n), "ua" + n: ("s" + n, "e" + n), "fa" + n: ("e" + n, "w" + n), "ha" + n: ("w" + n, "c" + n)}
        return b

    def color(self, p, n, c, bone):
        tan = hexc("c9b079")
        if bone in ("pe", "ch", "nk", "jw") and n[1] < -.42 and abs(p[0]) < .2 + .03 * math.sin(p[2] * 40):
            return tan * (.86 if math.sin(p[2] * 62) > .6 else 1)
        if bone in ("ta", "tb", "tc") and n[2] < -.55:
            return tan
        return spots(p, c * (1 + .1 * noise.noise(Vector(p) * 14)), c * .72, 7, .22)

    def build(self):
        g, horn, plate_c, nail = hexc("5f8a3d"), hexc("e6d9b0"), hexc("b9b7a4"), hexc("e6d9b0")
        r = self.rest
        self.blob("pe", ell(r["hip"] + V(0, 0, .04), (.27, .25, .24)), g)
        self.blob("pe", cap(r["hip"], r["mid"], .25, .27), g)
        self.blob("ch", cap(r["mid"], r["ch"] + V(0, 0, -.08), .27, .28), g)
        self.blob("ch", ell(r["ch"] + V(0, .02, 0), (.38, .24, .2)), g)
        self.blob("nk", cap(r["ch"], r["nk"], .21, .17), g)
        self.blob("hd", ell(r["hd"] + V(0, .02, .02), (.17, .18, .16)), g)
        self.blob("sn", cap(r["hd"] + V(0, -.05, -.01), r["sn"] + V(0, .06, .01), .135, .105), g)
        self.rigid("jw", cap(r["hd"] + V(0, -.02, -.09), r["jw"] + V(0, .05, .02), .12, .085), hexc("c9b079"))
        self.rigid("jw", ell(r["jw"] + V(0, .08, .075), (.07, .12, .03)), hexc("a43b3b"))
        for a, b, x, y, nm in (("hip", "t1", .24, .17, "ta"), ("t1", "t2", .17, .11, "tb"), ("t2", "t3", .11, .03, "tc")):
            self.blob(nm, cap(r[a] + (V(0, .08, 0) if a == "hip" else 0), r[b], x, y), g)
        for s, n in ((1, "L"), (-1, "R")):
            h, k, a, f, sh, e, w, c = (r[q + n] for q in "hkafsewc")
            self.blob("th" + n, cap(h, k, .2, .13), g)
            self.blob("sh" + n, cap(k, a, .13, .095), g)
            self.blob("ft" + n, cap(a + V(0, .03, -.04), f + V(0, .04, .02), .11, .085), g * .85)
            self.blob("ua" + n, cap(sh, e, .165, .115), g)
            self.blob("fa" + n, cap(e, w, .125, .095), g)
            self.blob("ha" + n, ell((w + c) / 2, .1), g * .85)
            for d in (-.065, 0, .065):
                self.rigid("ft" + n, cap(f + V(d, .02, .0), f + V(d * 1.3, -.1, -.035), .04, .006), nail)
                x = unit(np.cross(c - w, V(0, 1, 0)))
                dd = unit(c - w)
                self.rigid("ha" + n, cap(c + x * d, c + x * d * 1.3 + dd * .16 + V(-.04 * s, -.03, 0), .036, .005), nail)
            self.rigid("hd", ell(r["hd"] + V(.12 * s, -.1, .05), .036), hexc("ffb52e"))
            self.rigid("hd", ell(r["hd"] + V(.135 * s, -.128, .05), .016), hexc("15100c"))
            self.rigid("hd", cap(r["hd"] + V(.05 * s, -.15, .1), r["hd"] + V(.16 * s, -.03, .115), .038, .045), g * .7)
            self.rigid("hd", cap(r["hd"] + V(.11 * s, .1, .1), r["hd"] + V(.16 * s, .24, .2), .05, .008), plate_c)
            self.rigid("sn", ell(r["sn"] + V(.05 * s, -.02, .075), .02), hexc("1c2413"))
            for q, (dx, dy) in enumerate(((.085, .03), (.1, .11), (.105, .19))):
                self.rigid("sn", cap(r["sn"] + V(dx * s, dy, -.05), r["sn"] + V(dx * s, dy - .01, -.12 + .012 * q), .02, .004), horn)
            self.rigid("jw", cap(r["jw"] + V(.07 * s, .04, .05), r["jw"] + V(.075 * s, .02, .12), .02, .004), horn)
        # back plates in two rows, then one down the tail
        path = [("nk", "nk", .17), ("ch", "ch", .25), ("ch", "mid", .3), ("pe", "hip", .28)]
        pts = [r["nk"] + V(0, .16, .07), r["ch"] + V(0, .2, .12), r["ch"] + V(0, .29, -.1), r["mid"] + V(0, .31, 0), r["hip"] + V(0, .3, .14), r["t1"] + V(0, .02, .16), r["t2"] + V(0, 0, .11)]
        for p, b, h in zip(pts, ["nk", "ch", "ch", "pe", "pe", "ta", "tb"], [.14, .2, .22, .2, .17, .14, .1]):
            for s in ((1, -1) if b in ("ch", "pe", "nk") else (0,)):
                o = p + V(.1 * s, 0, 0)
                up = V(.3 * s, .75, .65)
                al = unit(np.cross(up, V(1, 0, 0))) * h * .55
                self.rigid(b, plate([o - al - unit(up) * .1, o + al - unit(up) * .1, o + al * .7 + unit(up) * h * .6, o + unit(up) * h, o - al * .8 + unit(up) * h * .4], .05), plate_c)


class Insect(Model):
    scale, mid = 2.9, .55

    def joints(self, a, t):
        mv, at = a == "move", a == "attack"
        k6 = round(t * 6) % 6
        ln = {0: 0, 1: -.7, 2: .7, 3: 1, 4: .6, 5: .2}[k6] if at else 0
        bob = .015 * sn(2 * t) if mv else .012 * sn(t) * (a == "idle")
        d = V(.015 * sn(t) if mv else 0, -.2 * ln, bob + .05 * ln)
        j = {"th": V(0, 0, .62) + d, "hd": V(0, -.42, .62) + d + V(0, 0, .04 * ln), "ab": V(0, .4, .68) + d, "ae": V(0, 1.05, .62 + .02 * sn(t) * (a != "rest") + .22 * ln) + d * .7}
        j["hn"] = j["hd"] + V(0, -.28, -.04)
        j["S"] = V(1, 0, 0)
        op = {0: 0, 1: 1, 2: 1.2, 3: -.4, 4: -.2, 5: 0}[k6] if at else .15 * sn(t) * (a == "idle")
        for s, n in ((1, "L"), (-1, "R")):
            j["m" + n] = j["hd"] + V(.12 * s, -.2, -.07)
            j["n" + n] = j["m" + n] + unit(V((.25 + .5 * op) * s, -1, -.05)) * .3
            j["p" + n] = j["hd"] + V(.07 * s, -.14, .13)
            j["q" + n] = j["p" + n] + V(.2 * s + .03 * sn(t) * (a != "rest"), -.22, .3)
            for i, (y, fy) in enumerate(((-.2, -.62), (.02, .04), (.2, .68))):
                h = j["th"] + V(.2 * s, y, -.06)
                ph = t + (.5 if (i + (s > 0)) % 2 else 0)
                f = step(ph, .16, .16, .5) if mv else V(0, 0, 0)
                if at and i == 0:
                    f = V(-.1 * s, -.3 * max(0, ln), .34 * max(0, ln))
                foot = V((.78 if i != 1 else .9) * s, fy, 0) + f
                k = h + V(.3 * s, (fy - y) * .38, .28) + f * .35 + V(0, 0, 0)
                u = unit(k - h) * .44
                k = h + u
                v = k + unit(foot + V(-.12 * s, 0, .3) - k) * .3
                j[f"h{i}{n}"], j[f"k{i}{n}"], j[f"v{i}{n}"], j[f"f{i}{n}"] = h, k, v, foot
        return j

    def make_bones(self):
        b = {"th": ("th", "hd", "S"), "hd": ("hd", "hn", "S"), "ab": ("ab", "ae", "S")}
        for n in "LR":
            b |= {"m" + n: ("m" + n, "n" + n), "an" + n: ("p" + n, "q" + n)}
            for i in range(3):
                b |= {f"u{i}{n}": (f"h{i}{n}", f"k{i}{n}"), f"l{i}{n}": (f"k{i}{n}", f"v{i}{n}"), f"t{i}{n}": (f"v{i}{n}", f"f{i}{n}")}
        return b

    def xf(self, name, j):
        R, o = super().xf(name, j)
        if name[0] == "t" and name != "th":  # the shin stretches a little so the foot stays planted
            b, r = self.bones[name], self.rest
            d0 = r[b[1]] - r[b[0]]
            k = np.linalg.norm(j[b[1]] - j[b[0]]) / np.linalg.norm(d0)
            u = unit(d0)
            St = np.eye(3) + (k - 1) * np.outer(u, u)
            R = R @ St
            o = j[b[0]] - R @ r[b[0]]
        return R, o

    def build(self):
        red, dark, amb, belly = hexc("8f2430"), hexc("551722"), hexc("e8a13a"), hexc("d4803a")
        r = self.rest
        self.rigid("th", ell(r["th"], (.25, .34, .2)), red)
        self.rigid("th", ell(r["th"] + V(0, -.12, .07), (.24, .24, .17)), dark)
        self.rigid("th", ell(r["th"] + V(0, .14, .06), (.22, .2, .17)), red * 1.12)
        for s in (1, -1):
            for y in (-.25, -.05, .15):
                self.rigid("th", cap(r["th"] + V(.1 * s, y, .16), r["th"] + V(.17 * s, y + .12, .32), .05, .006), amb)
        self.rigid("th", cap(r["th"] + V(0, .3, 0), r["ab"], .1, .1), dark)
        for k in range(7):
            q = k / 6
            c = r["ab"] * (1 - q) + r["ae"] * q + V(0, 0, .12 * math.sin(math.pi * q) - .03 * q)
            w = .14 + .25 * math.sin(math.pi * (q * .8 + .12))
            if k == 6:
                w = .16
            self.rigid("ab", ell(c, (w, .15, w * .86)), (red, dark)[k % 2] if k % 2 == 0 else belly)
        self.rigid("ab", cap(r["ae"] + V(0, .06, 0), r["ae"] + V(0, .26, -.08), .07, .005), amb)
        h = r["hd"]
        self.rigid("hd", ell(h + V(0, -.02, 0), (.2, .22, .165)), red)
        self.rigid("hd", ell(h + V(0, -.14, .0), (.13, .14, .1)), dark)
        self.rigid("hd", cap(h + V(0, -.02, .12), h + V(0, -.14, .26), .05, .006), amb)
        for s, n in ((1, "L"), (-1, "R")):
            self.rigid("hd", ell(h + V(.15 * s, -.1, .06), (.075, .1, .085)), hexc("2b5f4a"))
            self.rigid("hd", ell(h + V(.185 * s, -.14, .09), (.03, .035, .03)), hexc("b9f0a0"))
            m, e = r["m" + n], r["n" + n]
            mid = (m + e) / 2 + V(.09 * s, 0, 0)
            e2 = e + V(-.12 * s, -.02, 0)
            self.rigid("m" + n, cap(m, mid, .06, .052), amb)
            self.rigid("m" + n, cap(mid, e2, .052, .008), amb)
            self.rigid("m" + n, cap(mid, mid + V(-.09 * s, -.04, 0), .035, .006), amb)
            self.rigid("an" + n, cap(r["p" + n], r["p" + n] * .4 + r["q" + n] * .6 + V(0, 0, .04), .022, .016), dark)
            self.rigid("an" + n, cap(r["p" + n] * .4 + r["q" + n] * .6 + V(0, 0, .04), r["q" + n] + V(0, -.1, 0), .016, .008), dark)
            for i in range(3):
                a, k, v, f = (r[f"{q}{i}{n}"] for q in "hkvf")
                self.rigid(f"u{i}{n}", ell(a, .09), dark)
                self.rigid(f"u{i}{n}", cap(a, k, .075, .06), red)
                self.rigid(f"l{i}{n}", ell(k, .072), dark)
                self.rigid(f"l{i}{n}", cap(k, v, .055, .045), red)
                self.rigid(f"l{i}{n}", cap((k + v) / 2, (k + v) / 2 + V(.11 * s, 0, .05), .025, .004), amb)
                self.rigid(f"t{i}{n}", ell(v, .052), dark)
                self.rigid(f"t{i}{n}", cap(v, f + V(0, 0, .02), .042, .012), dark)


class Bird(Model):
    scale, mid, voxel, smooth = 2.8, .85, .018, 6

    def joints(self, a, t):
        fly = self.anim in ("move", "attack")
        at = a == "attack"
        k6 = round(t * 6) % 6
        dv = {0: 0, 1: .3, 2: .8, 3: 1, 4: .7, 5: .3}[k6] if at else 0
        br = .008 * sn(t) if a == "idle" else 0
        if fly:
            z = .95 + (.06 * math.cos(tau * t + .6) if a == "move" else 0) - .12 * dv
            b, ch = V(0, .3, z), V(0, -.1 - .1 * dv, z + .05 + .22 * dv)
            nk = ch + V(0, -.2, .1)
        else:
            b, ch = V(0, .18, .62), V(0, -.08, .88 + br)
            nk = ch + V(0, -.1, .22)
        j = {"b": b, "ch": ch, "nk": nk, "hd": nk + V(0, -.1, .08), "S": V(1, 0, 0)}
        if a == "idle":
            j["S2"] = rotz(V(1, 0, 0), [0, 12, 0, -12][round(t * 4) % 4])
        else:
            j["S2"] = V(1, 0, 0)
        j["bk"] = j["hd"] + rotz(V(0, -.2, -.05 if not fly else -.1), 0)
        j["ta"] = b + (V(0, .6, -.02 + .1 * dv) if fly else V(0, .45, -.28))
        fl = sn(t) if a == "move" else (.9 - 1.3 * dv if at else 0)
        for s, n in ((1, "L"), (-1, "R")):
            sh = ch + V(.16 * s, .05, .06)
            a1 = fl * 38 + 8
            a2 = a1 * .75 + (-22 * math.cos(tau * t) if a == "move" else -8)
            if a == "rest":
                a1 = a2 = 0
            c1, s1, c2, s2 = math.cos(math.radians(a1)), math.sin(math.radians(a1)), math.cos(math.radians(a2)), math.sin(math.radians(a2))
            e = sh + V(.34 * c1 * s, -.06, .34 * s1)
            j["s" + n], j["e" + n], j["w" + n] = sh, e, e + V(.5 * c2 * s, .06, .5 * s2)
            if fly:
                f = b + V(.1 * s, -.02 - .42 * dv, -.16)
                j["h" + n], j["k" + n] = f, f + V(.02 * s, .1 - .28 * dv, -.14 - .02 * dv)
                j["a" + n] = j["k" + n] + V(0, .12 - .28 * dv, -.12 + .0 * dv)
                j["f" + n] = j["a" + n] + V(0, .02 - .12 * dv, -.1 + .04 * dv)
            else:
                h = b + V(.12 * s, -.06, -.08)
                j["h" + n], j["k" + n], j["a" + n] = h, V(.14 * s, .06, .34), V(.14 * s, -.02, .07)
                j["f" + n] = V(.14 * s, -.12, .035)
        return j

    def make_bones(self):
        b = {"bd": ("b", "ch", "S"), "nk": ("ch", "nk", "S"), "hd": ("nk", "hd", "S2"), "ta": ("b", "ta", "S")}
        for n in "LR":
            b |= {"wi" + n: ("s" + n, "e" + n), "wo" + n: ("e" + n, "w" + n), "th" + n: ("h" + n, "k" + n), "sh" + n: ("k" + n, "a" + n), "ft" + n: ("a" + n, "f" + n)}
        return b

    def color(self, p, n, c, bone):
        ch = self.rest["ch"]
        if bone in ("bd", "nk") and n[1] < -.3 or (bone == "bd" and n[2] < -.5):
            row = math.sin(p[2] * 70 + 2 * math.cos(p[0] * 50))
            return hexc("2f7f84") if row < .3 else hexc("1d5a62")
        if bone in ("thL", "thR"):
            return hexc("2f7f84") * (.85 if math.sin(p[2] * 80) > .4 else 1)
        return c * (.82 if math.sin((p[2] - p[1]) * 75 + 2 * math.cos(p[0] * 55)) > .55 else 1)

    def build(self):
        teal, deep, org, bk, leg = hexc("1f6a72"), hexc("12434d"), hexc("e07a2c"), hexc("f0b23a"), hexc("e6a233")
        fly = self.anim in ("move", "attack")
        r = self.rest
        b, ch, nk, hd = r["b"], r["ch"], r["nk"], r["hd"]
        self.blob("bd", cap(b, ch, .17, .22), teal)
        self.blob("nk", cap(ch + V(0, -.02, .05), nk, .18, .12), teal)
        self.rigid("hd", ell(hd + V(0, .02, 0), (.125, .15, .125)), hexc("2a7c82"))
        self.rigid("hd", cap(hd + V(0, -.1, .0), hd + V(0, -.2, -.01), .065, .045), bk)
        self.rigid("hd", cap(hd + V(0, -.2, -.01), hd + V(0, -.23, -.1), .045, .008), hexc("b87320"))
        self.rigid("hd", cap(hd + V(0, -.1, -.05), hd + V(0, -.17, -.065), .045, .025), hexc("c98a2a"))
        for k in range(3):
            self.rigid("hd", cap(hd + V(0, .06, .07 - .02 * k), hd + V(0, .23 - .02 * k, .15 - .09 * k), .05, .008), org if k == 0 else teal)
        for s in (1, -1):
            self.rigid("hd", ell(hd + V(.095 * s, -.075, .03), .034), hexc("ffcf40"))
            self.rigid("hd", ell(hd + V(.112 * s, -.092, .03), .017), hexc("100d0b"))
            self.rigid("hd", cap(hd + V(.05 * s, -.12, .07), hd + V(.12 * s, -.03, .075), .02, .028), deep)
        for i in range(-3, 4):
            tip = r["ta"] + V(i * (.075 if fly else .04), -.03 * abs(i), 0)
            base = b + V(i * .025, .08, 0)
            x = V(.05, 0, 0)
            z = V(0, 0, -.006 * abs(i))
            m = base * .15 + tip * .85
            self.rigid("ta", plate([base - x * .5 + z, base + x * .5 + z, m + x * 1.1 + z, tip + z, m - x * 1.1 + z], .03), org if abs(i) == 3 else (deep if i % 2 else teal))
            self.rigid("ta", plate([m - x * 1.12 + z, m + x * 1.12 + z, tip + z * 1.02 + V(0, .02, 0)], .04), org)
        for s, n in ((1, "L"), (-1, "R")):
            S, e, w = r["s" + n], r["e" + n], r["w" + n]
            if fly:
                self.rigid("wi" + n, cap(S, e, .08, .06), teal)
                self.rigid("wo" + n, cap(e, w, .06, .03), teal)
                rows = [("wi" + n, S, e, 5, .42, .36), ("wo" + n, e, w, 7, .45, .42)]
                for bone, p, q, cnt, l0, l1 in rows:
                    for k in range(cnt):
                        u = (k + .5) / cnt
                        o = p * (1 - u) + q * u
                        out = (.0 if bone[1] == "i" else .18 + .62 * u)
                        d = unit(V(out * s, 1, 0)) * (l0 * (1 - u) + l1 * u)
                        x = unit(V(d[1], -d[0], 0)) * .06
                        z = V(0, 0, .004 * (k % 2))
                        self.rigid(bone, plate([o - x * .8 + z, o + x * .8 + z, o + d * .85 + x + z, o + d + z, o + d * .85 - x + z], .022), deep if k % 2 else teal)
                        self.rigid(bone, plate([o + d * .82 - x * 1.03 + z, o + d * .82 + x * 1.03 + z, o + d * 1.01 + z], .03), org)
                        dd = d * .42
                        self.rigid(bone, plate([o - x + V(0, 0, .02), o + x + V(0, 0, .02), o + dd + x * .9 + V(0, 0, .02), o + dd * 1.15 + V(0, 0, .02), o + dd - x * .9 + V(0, 0, .02)], .03), hexc("2f7f84"))
            else:
                top, tip = ch + V(.19 * s, .02, .06), b + V(.13 * s, .36, -.14)
                self.rigid("bd", ell(top * .62 + tip * .38, (.075, .3, .15), ("X", -52 + 15)), teal)
                self.rigid("bd", ell(top + V(.01 * s, .03, 0), (.075, .13, .13)), hexc("2f7f84"))
                for k in range(6):
                    o = top * (1 - k * .07) + tip * k * .07 + V(.045 * s, .03 + .012 * k, -.03 - .022 * k)
                    q = tip + V(.015 * s - .01 * k * s, -.035 * k + .05, -.02 - .03 * k)
                    al = unit(q - o)
                    x = unit(np.cross(al, V(1, 0, 0))) * .04
                    m = o * .18 + q * .82
                    self.rigid("bd", plate([o - x * .6, o + x * .6, m + x, q, m - x], .03), deep if k % 2 else teal)
                    self.rigid("bd", plate([m - x * 1.05, m + x * 1.05, q + al * .02], .04), org)
            h, k, a, f = (r[q + n] for q in "hkaf")
            self.blob("th" + n, cap(h, k, .11, .06), teal)
            self.rigid("sh" + n, cap(k, a, .036, .032), leg)
            fw = unit(f - a)
            fw = unit(V(0, -1, -.3)) if not fly else fw
            for d in (-35, 0, 35, 180):
                q = rotz(fw, d) if not fly else unit(fw + V(math.sin(math.radians(d)) * .6, .25 if d == 180 else 0, 0))
                ln = .13 if d != 180 else .08
                tip = a + q * ln
                if not fly:
                    tip[2] = .03
                self.rigid("ft" + n, cap(a, tip, .03, .022), leg)
                cl = tip + q * .06 + V(0, 0, -.025)
                self.rigid("ft" + n, cap(tip, cl, .022, .004), hexc("2b2420"))


MODELS = {"human": Human, "tank": Tank, "quadruped_beast": Quad, "biped_beast": Biped, "insect_beast": Insect, "bird": Bird}


# --- Blender scene
def lin(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.eevee.taa_render_samples = 4
    sc.render.filter_size = 0
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = SIZE
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.color_mode = "RGBA"
    sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = 0
    for rot, e in (((math.radians(48), 0, math.radians(-38)), 3.1), ((math.radians(60), 0, math.radians(70)), .55)):
        l = bpy.data.lights.new("sun", "SUN")
        l.energy, l.angle = e, 0
        l.use_shadow = e > 1
        o = bpy.data.objects.new("sun", l)
        o.rotation_euler = rot
        sc.collection.objects.link(o)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    sc.collection.objects.link(cam)
    sc.camera = cam
    m = bpy.data.materials.new("toon")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    dif, s2r, ramp, at, mix, em, out = N("ShaderNodeBsdfDiffuse"), N("ShaderNodeShaderToRGB"), N("ShaderNodeValToRGB"), N("ShaderNodeAttribute"), N("ShaderNodeMix"), N("ShaderNodeEmission"), N("ShaderNodeOutputMaterial")
    dif.inputs[0].default_value = (1, 1, 1, 1)
    at.attribute_name = "col"
    mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
    mix.inputs[0].default_value = 1
    ramp.color_ramp.interpolation = "CONSTANT"
    el = ramp.color_ramp.elements
    el[0].position, el[0].color = 0, (.26, .24, .36, 1)
    el[1].position, el[1].color = .16, (.42, .39, .5, 1)
    for p, c in ((.42, (.68, .66, .7, 1)), (.66, (1, 1, .97, 1)), (.93, (1.32, 1.3, 1.2, 1))):
        e = el.new(p)
        e.color = c
    nt.links.new(dif.outputs[0], s2r.inputs[0])
    nt.links.new(s2r.outputs[0], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], mix.inputs[6])
    nt.links.new(at.outputs["Color"], mix.inputs[7])
    nt.links.new(mix.outputs[2], em.inputs[0])
    nt.links.new(em.outputs[0], out.inputs[0])
    k = bpy.data.materials.new("ink")
    k.use_nodes = True
    k.use_backface_culling = True
    nt = k.node_tree
    nt.nodes.clear()
    em, out = nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeOutputMaterial")
    em.inputs[0].default_value = (.008, .006, .010, 1)
    nt.links.new(em.outputs[0], out.inputs[0])
    return sc, cam, m, k


def objects(sc, mat, ink, data, line, root):
    v, f, c, s = data
    me = bpy.data.meshes.new("m")
    me.from_pydata(v.tolist(), [], f)
    me.polygons.foreach_set("use_smooth", s)
    a = me.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    a.data.foreach_set("color", np.hstack([lin(c), np.ones((len(c), 1))]).astype(np.float32).ravel())
    me.materials.append(mat)
    ob = bpy.data.objects.new("m", me)
    no = np.empty(len(v) * 3)
    me.vertices.foreach_get("normal", no)
    h = bpy.data.meshes.new("h")
    h.from_pydata((v + no.reshape(-1, 3) * line).tolist(), [], [q[::-1] for q in f])
    h.materials.append(ink)
    ho = bpy.data.objects.new("h", h)
    ho.visible_shadow = False
    for o in (ob, ho):
        sc.collection.objects.link(o)
        o.parent = root
    return ob, ho


def main():
    av = sys.argv[sys.argv.index("--") + 1:]
    test = "--test" in av
    av = [a for a in av if not a.startswith("--")]
    out = Path(av[0])
    sc, cam, mat, ink = setup()
    for name in av[1:] or MODELS:
        M = MODELS[name]
        cam.data.ortho_scale = M.scale
        p = math.radians(PITCH)
        cam.location = (0, -20 * math.cos(p), M.mid + 20 * math.sin(p))
        cam.rotation_euler = (math.pi / 2 - p, 0, 0)
        root = bpy.data.objects.new("root", None)
        sc.collection.objects.link(root)
        for anim, n in FRAMES.items():
            m = M(anim)
            m.skin()
            for i in ({"idle": [0], "move": [1, 5], "attack": [1, 3]}[anim] if test else range(n)):
                obs = objects(sc, mat, ink, m.mesh(i / n), M.scale / SIZE * 3.2, root)
                for k, fc in enumerate(FACINGS):
                    if test and (fc not in ("southeast", "east", "north", "south") if anim == "idle" else fc not in ("southeast", "west")):
                        continue
                    root.rotation_euler = (0, 0, math.radians(45 * k))
                    f = out / "raw" / name / f"{anim}_{i}_{fc}.png"
                    sc.render.filepath = str(f)
                    bpy.ops.render.render(write_still=True)
                for o in obs:
                    d = o.data
                    bpy.data.objects.remove(o)
                    bpy.data.meshes.remove(d)
        print("DONE", name, flush=True)


if __name__ == "__main__":
    main()
