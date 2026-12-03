"""Trial (sw-him9): wrap local paintings onto the claude3d soldier, so painted details stay put in every frame.

  blender -b --factory-startup -P skin3d.py -- views DIR                 pictures to paint (body: 4 sides in a spread pose; gun: 3 sides)
  blender -b --factory-startup -P skin3d.py -- render DIR BODY GUN OUT [--all]   BODY/GUN: painted picture sets in DIR/out

Each surface is cut into small triangles. Every point takes its colour from the paintings that see it (checked by rays, facing sides count most,
outline pixels are left out); unseen points copy the nearest seen point of the same part. skin_paint.py does the painting.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector, kdtree  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

import claude3d as c3  # noqa: E402

BODY = [("south", 0, 15), ("east", 90, 15), ("north", 180, 15), ("west", 270, 15)]
GUN = [("left", 90, 0), ("right", 270, 0), ("top", 90, 89.9)]
B_SCALE, B_MID, G_SCALE, G_MID = 2.15, .98, 1.5, 0.0
H, VIS = .0065, c3.hexc("5fb7d6")


def spread_pose(m):
    """The rest pose, with legs and arms spread so the paintings see more."""
    j = {k: v.copy() for k, v in m.rest.items()}
    for s, n in ((1, "L"), (-1, "R")):
        j["k" + n], j["a" + n] = c3.ik(j["h" + n], c3.V(.27 * s, .02, .1), .45, .45, c3.V(.15 * s, -1, 0))
        j["t" + n] = j["a" + n] + c3.V(.03 * s, -.17, -.06)
        j["e" + n] = j["s" + n] + c3.unit(c3.V(.23 * s, 0, -.17)) * .297
        j["w" + n] = j["e" + n] + c3.unit(c3.V(.22 * s, -.03, -.15)) * .259
        j["f" + n] = j["w" + n] + c3.unit(c3.V(.08 * s, -.02, -.06)) * .105
    return j


def spread_mesh(m):
    real, j = m.joints, spread_pose(m)
    m.joints = lambda a, t: j
    data = m.mesh(0)
    m.joints = real
    return data


def labels(m):
    """Item number of every face, and the numbers of the gun items (same order as Model.mesh)."""
    out, gun = [0] * len(m.sf), set()
    for i, (b, s, _) in enumerate(m.rigids):
        out += [i + 1] * len(s[1])
        if b == "gun":
            gun.add(i + 1)
    return out, gun


def view(p, yaw, pitch, scale, mid):
    a, q = math.radians(yaw), math.radians(pitch)
    R = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]])
    w = p @ R.T - np.array([0, 0, mid])
    up, to = np.array([0, math.sin(q), math.cos(q)]), np.array([0, -math.cos(q), math.sin(q)])
    return np.stack([w[:, 0] / scale + .5, w @ up / scale + .5], 1), R.T @ to


class Tess:
    """Cuts every face into small triangles; attr() spreads any per-vertex value over the new points."""

    def __init__(self, v, F, S, lab):
        tris, tl, ts = [], [], []
        for f, lb, s in zip(F, lab, S):
            for k in range(1, len(f) - 1):
                tris.append((f[0], f[k], f[k + 1]))
                tl.append(lb)
                ts.append(s)
        self.tri, tl, self.ts = np.array(tris), np.array(tl), np.array(ts)
        a = v[self.tri]
        n = np.clip(np.ceil(np.linalg.norm(a - np.roll(a, 1, 1), axis=2).max(1) / H), 1, 60).astype(int)
        T, B, faces, off = [], [], [], 0
        for k in np.unique(n):
            ids = np.where(n == k)[0]
            g = [(i, j) for i in range(k + 1) for j in range(k + 1 - i)]
            at = {x: q for q, x in enumerate(g)}
            f = []
            for i, j in g:
                if i + j < k:
                    f.append((at[i, j], at[i + 1, j], at[i, j + 1]))
                if i + j < k - 1:
                    f.append((at[i + 1, j], at[i + 1, j + 1], at[i, j + 1]))
            bary = np.array([(k - i - j, i, j) for i, j in g]) / k
            T.append(np.repeat(ids, len(g)))
            B.append(np.tile(bary, (len(ids), 1)))
            faces.append((np.array(f)[None] + (np.arange(len(ids)) * len(g))[:, None, None] + off).reshape(-1, 3))
            off += len(ids) * len(g)
        self.T, self.B, self.f = np.concatenate(T), np.vstack(B), np.vstack(faces)
        self.lab = tl[self.T]

    def attr(self, x):
        return (x[self.tri[self.T]] * self.B[:, :, None]).sum(1)

    def normals(self, v):
        a = v[self.tri]
        fn = np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0])
        vn = np.zeros_like(v)
        for k in range(3):
            np.add.at(vn, self.tri[:, k], fn)
        n = np.where(self.ts[self.T][:, None], self.attr(vn), fn[self.T])
        return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12)


def camera(sc, cam, pitch, scale, mid):
    q = math.radians(pitch)
    cam.data.ortho_scale = scale
    cam.location = (0, -20 * math.cos(q), mid + 20 * math.sin(q))
    cam.rotation_euler = (math.pi / 2 - q, 0, 0)


def subset(data, keep):
    v, F, c, S = data
    F2 = [f for f, k in zip(F, keep) if k]
    used = sorted({i for f in F2 for i in f})
    at = {x: k for k, x in enumerate(used)}
    return v[used], [[at[i] for i in f] for f in F2], c[used], [s for s, k in zip(S, keep) if k]


def ramp_of(mat, cols):
    for e, x in zip(next(n for n in mat.node_tree.nodes if n.type == "VALTORGB").color_ramp.elements, cols):
        e.color = tuple(x) + (1,)


def new_root(sc):
    root = bpy.data.objects.new("root", None)
    sc.collection.objects.link(root)
    return root


def views(out):
    sc, cam, mat, ink = c3.setup()
    sc.render.resolution_x = sc.render.resolution_y = 1024
    for o in list(sc.collection.objects):  # weak light from the camera: the paintings should hold little light and shadow
        if o.type == "LIGHT":
            o.data.use_shadow = False
            o.data.energy = 3.0 if o.data.energy > 1 else 0
            o.rotation_euler = (math.radians(60), 0, math.radians(-12))
    ramp_of(mat, [(x, x, x) for x in (.62, .72, .84, .95, 1.0)])
    root = new_root(sc)
    m = c3.Human("move")
    m.skin()
    data = spread_mesh(m)
    lab, gun = labels(m)
    for kind, vs, scale, mid in (("body", BODY, B_SCALE, B_MID), ("gun", GUN, G_SCALE, G_MID)):
        obs = c3.objects(sc, mat, ink, subset(data, [(x in gun) == (kind == "gun") for x in lab]), scale / 1024 * 1.6, root)
        for nm, yaw, pitch in vs:
            camera(sc, cam, pitch, scale, mid)
            root.rotation_euler = (0, 0, math.radians(yaw))
            sc.render.filepath = str(out / "in" / f"{kind}_{nm}.png")
            bpy.ops.render.render(write_still=True)
        for o in obs:
            bpy.data.objects.remove(o)


def load(f):
    im = bpy.data.images.load(str(f))
    im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    a = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(h, w, 4)


def erode(m, n):
    for _ in range(n):
        m = m & np.roll(m, 1, 0) & np.roll(m, -1, 0) & np.roll(m, 1, 1) & np.roll(m, -1, 1)
    return m


def sample(im, uv):
    h, w = im.shape[:2]
    x, y = np.clip(uv[:, 0] * w - .5, 0, w - 1.01), np.clip(uv[:, 1] * h - .5, 0, h - 1.01)
    i, j = x.astype(int), y.astype(int)
    fx, fy = (x - i)[:, None], (y - j)[:, None]
    return (im[j, i] * (1 - fx) + im[j, i + 1] * fx) * (1 - fy) + (im[j + 1, i] * (1 - fx) + im[j + 1, i + 1] * fx) * fy


def bake(d, m, body, gun_set):
    data = spread_mesh(m)
    v, F, c, S = data
    lab, gun = labels(m)
    ts = Tess(v, F, S, lab)
    p, n, base = ts.attr(v), ts.normals(v), ts.attr(c)
    isgun = np.isin(ts.lab, list(gun))
    col, wsum = np.zeros_like(p), np.zeros(len(p))
    for kind, vs, scale, mid, name in (("body", BODY, B_SCALE, B_MID, body), ("gun", GUN, G_SCALE, G_MID, gun_set)):
        sel = np.where(isgun == (kind == "gun"))[0]
        sv, sF, _, _ = subset(data, [(x in gun) == (kind == "gun") for x in lab])
        tree = BVHTree.FromPolygons(sv.tolist(), sF)
        for nm, yaw, pitch in vs:
            rgb = load(d / "out" / f"{name}_{nm}.png")[..., :3]
            uv, to = view(p[sel], yaw, pitch, scale, mid)
            own = load(d / "in" / f"{kind}_{nm}.png")[..., 3] > .5
            solid = own & ~((rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])) > .16)
            face = n[sel] @ to
            ids = np.where((sample(erode(solid, 5)[..., None].astype(float), uv)[:, 0] > .99) & (face > .12))[0]
            tv = Vector(to)
            see = np.array([tree.ray_cast(Vector(q) + tv * .006, tv)[0] is None for q in (p[sel[ids]] + n[sel[ids]] * .003).tolist()], bool)
            ids = ids[see]
            got, want = sample(rgb, uv[ids]), base[sel[ids]]
            lg, lw = got.mean(1), want.mean(1)
            far = np.abs((got - lg[:, None]) - (want - lw[:, None])).max(1)  # paint meant for a neighbouring part: other hue, or outline black
            w = face[ids] ** 5 * np.exp(-(far / .16) ** 2) * np.where(lg < .4 * lw, .001, 1)
            ids, got, w = ids[w > 1e-3], got[w > 1e-3], w[w > 1e-3]
            col[sel[ids]] += got * w[:, None]
            wsum[sel[ids]] += w
    seen = wsum > 0
    col[seen] /= wsum[seen][:, None]
    print("DONE bake: seen", round(float(seen.mean()), 3), "points", len(p), flush=True)
    for L in np.unique(ts.lab):  # unseen points copy the nearest seen point of their part
        a, b = np.where((ts.lab == L) & seen)[0], np.where((ts.lab == L) & ~seen)[0]
        if not len(b):
            continue
        if len(a) < 12:
            col[b] = base[b]
            continue
        kd = kdtree.KDTree(len(a))
        for k, q in enumerate(p[a].tolist()):
            kd.insert(q, k)
        kd.balance()
        col[b] = col[a[[kd.find(q)[1] for q in p[b].tolist()]]]
    lum = col @ np.array([.3, .59, .11])
    for L in np.unique(ts.lab):  # team mark and visor keep their own colour, with the painted light and dark
        s = ts.lab == L
        for k in (c3.TEAM, VIS):
            if L > 0 and np.abs(base[s][0] - k).max() < .01:
                col[s] = k * np.clip(lum[s] / max(np.median(lum[s]), .05), .55, 1.35)[:, None]
    return ts, np.clip(col, 0, 1)


def put(sc, root, mat, p, f, col, no):
    me = bpy.data.meshes.new("p")
    f = np.asarray(f)
    me.vertices.add(len(p))
    me.vertices.foreach_set("co", p.ravel().astype(np.float32))
    me.loops.add(f.size)
    me.loops.foreach_set("vertex_index", f.ravel().astype(np.int32))
    me.polygons.add(len(f))
    me.polygons.foreach_set("loop_start", np.arange(0, f.size, 3, dtype=np.int32))
    me.update(calc_edges=True)
    a = me.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    a.data.foreach_set("color", np.hstack([c3.lin(col), np.ones((len(col), 1))]).astype(np.float32).ravel())
    a = me.attributes.new("nor", "FLOAT_VECTOR", "POINT")
    a.data.foreach_set("vector", no.ravel().astype(np.float32))
    me.materials.append(mat)
    ob = bpy.data.objects.new("p", me)
    sc.collection.objects.link(ob)
    ob.parent = root
    return ob


def render(d, body, gun, out, full):
    sc, cam, mat, ink = c3.setup()
    nt = mat.node_tree
    at, tr = nt.nodes.new("ShaderNodeAttribute"), nt.nodes.new("ShaderNodeVectorTransform")
    at.attribute_name, tr.vector_type, tr.convert_from, tr.convert_to = "nor", "NORMAL", "OBJECT", "WORLD"
    nt.links.new(at.outputs["Vector"], tr.inputs[0])
    nt.links.new(tr.outputs[0], next(x for x in nt.nodes if x.type == "BSDF_DIFFUSE").inputs["Normal"])
    ramp_of(mat, ((.36, .34, .46), (.52, .5, .6), (.78, .76, .8), (1.05, 1.05, 1.02), (1.22, 1.2, 1.12)))
    root = new_root(sc)
    m = c3.Human("move")
    m.skin()
    ts, col = bake(d, m, body, gun)
    nf = len(labels(m)[0])
    for anim, num in (c3.FRAMES if full else {"move": 8}).items():
        m.anim = anim
        for i in range(num):
            data = m.mesh(i / num)
            hull = c3.objects(sc, mat, ink, data, c3.Human.scale / c3.SIZE * 3.2, root)
            bpy.data.objects.remove(hull[0])
            v, F = data[:2]
            obs = [hull[1], put(sc, root, mat, ts.attr(v), ts.f, col, ts.normals(v))]
            if len(F) > nf:  # muzzle flash: no painting
                fl = subset(data, [q >= nf for q in range(len(F))])
                tris = [(f[0], f[k], f[k + 1]) for f in fl[1] for k in range(1, len(f) - 1)]
                obs.append(put(sc, root, mat, fl[0], tris, fl[2], np.tile((0., 0., 1.), (len(fl[0]), 1))))
            camera(sc, cam, c3.PITCH, c3.Human.scale, c3.Human.mid)
            for k, fc in enumerate(c3.FACINGS):
                if not full and fc not in ("south", "east", "northeast"):
                    continue
                root.rotation_euler = (0, 0, math.radians(45 * k))
                sc.render.filepath = str(out / "raw" / "human" / f"{anim}_{i}_{fc}.png")
                bpy.ops.render.render(write_still=True)
            for o in obs:
                bpy.data.objects.remove(o)
    print("DONE", flush=True)


av = sys.argv[sys.argv.index("--") + 1:]
if av[0] == "views":
    views(Path(av[1]))
    print("DONE")
else:
    render(Path(av[1]), av[2], av[3], Path(av[4]), "--all" in av)
