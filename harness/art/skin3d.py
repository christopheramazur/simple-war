"""Wraps paintings onto a claude3d model, so painted details stay put in every frame. Engine: skin.py (hx art skin).

  blender -b --factory-startup -P skin3d.py -- views DIR     pictures to paint, in DIR/in
  blender -b --factory-startup -P skin3d.py -- map DIR       which bone, base colour and place every pixel of those pictures shows, in DIR/map
  blender -b --factory-startup -P skin3d.py -- render DIR    every frame and facing, from the paintings in DIR/out

DIR/job.json names the subject and its settings (skins.toml). Each surface is cut into small triangles. Every point takes its colour from the
paintings that see it (checked by rays, facing sides count most). Outline pixels, and colours unlike the rest of the same material, are left out.
Unseen points copy the nearest seen point of the same part. Moving extras (tank tracks) get one painted colour per material.
"""

import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector, kdtree  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

import claude3d as c3  # noqa: E402

SIDES = [("south", 0, 15), ("east", 90, 15), ("north", 180, 15), ("west", 270, 15)]
TOP, PART = ("top", 90, 72), [("east", 90, 0), ("west", 270, 0)]


def groups(job):
    """(kind, views, scale, mid): the body first, then parts painted by themselves."""
    out = [("body", SIDES + [TOP] * job.get("top", False), job["scale"], job["mid"])]
    return out + [(k, PART, v["scale"], v["mid"]) for k, v in job.items() if isinstance(v, dict)]


def spread_pose(m):
    """The rest pose; a human's legs and arms are spread so the paintings see more."""
    j = {k: v.copy() for k, v in m.rest.items()}
    if not isinstance(m, c3.Human):
        return j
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


def labels(m, job):
    """Part number of every face (0 is the blended skin, below 0 are moving extras, one number per colour), and {part kind: numbers}."""
    out, kinds = [0] * (len(m.sf) if m.sv is not None else 0), {k: set() for k, v in job.items() if isinstance(v, dict)}
    for i, (b, s, _) in enumerate(m.rigids):
        out += [i + 1] * len(s[1])
        if b in kinds:
            kinds[b].add(i + 1)
    seen = {}
    for s, c in m.extra("move", 0):
        out += [seen.setdefault(tuple(np.round(c, 3)), -1 - len(seen))] * len(s[1])
    return out, kinds


def member(lab, kinds, kind):
    if kind == "body":
        return [not any(x in k for k in kinds.values()) for x in lab]
    return [x in kinds[kind] for x in lab]


def view(p, yaw, pitch, scale, mid):
    a, q = math.radians(yaw), math.radians(pitch)
    R = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]])
    w = p @ R.T - np.array([0, 0, mid])
    up, to = np.array([0, math.sin(q), math.cos(q)]), np.array([0, -math.cos(q), math.sin(q)])
    return np.stack([w[:, 0] / scale + .5, w @ up / scale + .5], 1), R.T @ to


class Tess:
    """Cuts every face into small triangles; attr() spreads any per-vertex value over the new points."""

    def __init__(self, v, F, S, lab, h):
        tris, tl, ts = [], [], []
        for f, lb, s in zip(F, lab, S):
            for k in range(1, len(f) - 1):
                tris.append((f[0], f[k], f[k + 1]))
                tl.append(lb)
                ts.append(s)
        self.tri, tl, self.ts = np.array(tris), np.array(tl), np.array(ts)
        a = v[self.tri]
        n = np.clip(np.ceil(np.linalg.norm(a - np.roll(a, 1, 1), axis=2).max(1) / h), 1, 60).astype(int)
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


def views(out, job):
    sc, cam, mat, ink = c3.setup()
    sc.render.resolution_x = sc.render.resolution_y = 1024
    for o in list(sc.collection.objects):  # weak light from the camera: the paintings should hold little light and shadow
        if o.type == "LIGHT":
            o.data.use_shadow = False
            o.data.energy = 3.0 if o.data.energy > 1 else 0
            o.rotation_euler = (math.radians(60), 0, math.radians(-12))
    ramp_of(mat, [(x, x, x) for x in (.62, .72, .84, .95, 1.0)])
    root = new_root(sc)
    m = c3.MODELS[job["subject"]]("move")
    m.skin()
    data = spread_mesh(m)
    lab, kinds = labels(m, job)
    for kind, vs, scale, mid in groups(job):
        obs = c3.objects(sc, mat, ink, subset(data, member(lab, kinds, kind)), scale / 1024 * 1.6, root)
        for nm, yaw, pitch in vs:
            camera(sc, cam, pitch, scale, mid)
            root.rotation_euler = (0, 0, math.radians(yaw))
            sc.render.filepath = str(out / "in" / f"{kind}_{nm}.png")
            bpy.ops.render.render(write_still=True)
        for o in obs:
            bpy.data.objects.remove(o)


def pixel_map(out, job, size=512):
    """DIR/map/<kind>_<view>.npz: bone and base (numbers into map/names.json, 255 is background) and xyz on the model, top row first."""
    c3.setup()
    m = c3.MODELS[job["subject"]]("move")
    m.skin()
    data = spread_mesh(m)
    lab, kinds = labels(m, job)
    of_face = [m.sn_[k] for k in (m.sw[[f[0] for f in m.sf]].argmax(1) if m.sv is not None else [])]
    for b, s, _ in m.rigids:
        of_face += [b] * len(s[1])
    of_face += ["extra"] * (len(lab) - len(of_face))
    bones = sorted(set(of_face))
    F, c = data[1], data[2]
    base = ["".join(f"{round(x * 255):02x}" for x in np.clip(c[f[0]], 0, 1)) if lab[i] else "skin" for i, f in enumerate(F)]
    cols = sorted(set(base))
    (out / "map").mkdir(exist_ok=True)
    (out / "map" / "names.json").write_text(json.dumps({"bones": bones, "base": cols}), encoding="utf-8")
    g = (np.arange(size) + .5) / size - .5
    for kind, vs, scale, mid in groups(job):
        ids = [i for i, k in enumerate(member(lab, kinds, kind)) if k]
        sv, sF, _, _ = subset(data, member(lab, kinds, kind))
        tree = BVHTree.FromPolygons(sv.tolist(), sF)
        for nm, yaw, pitch in vs:
            a, q = math.radians(yaw), math.radians(pitch)
            R = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]])
            up, to = np.array([0, math.sin(q), math.cos(q)]), np.array([0, -math.cos(q), math.sin(q)])
            bone, bs = np.full((size, size), 255, np.uint8), np.full((size, size), 255, np.uint8)
            xyz, d = np.zeros((size, size, 3), np.float32), Vector(-(R.T @ to))
            for r in range(size):
                w = np.outer(g * scale, [1, 0, 0]) - g[r] * scale * up + 10 * to + np.array([0, 0, mid])
                for x, o in enumerate((w @ R).tolist()):
                    hit, _, k, _ = tree.ray_cast(Vector(o), d)
                    if hit is not None:
                        bone[r, x], bs[r, x], xyz[r, x] = bones.index(of_face[ids[k]]), cols.index(base[ids[k]]), hit
            np.savez_compressed(out / "map" / f"{kind}_{nm}.npz", bone=bone, base=bs, xyz=xyz)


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


def soften(rgb, ok):
    """Average over 5x5 solid pixels: the surface points are further apart than the painting's pixels."""
    def box(a):
        return sum(np.roll(np.roll(a, i, 0), j, 1) for i in range(-2, 3) for j in range(-2, 3))
    w = box(ok[..., None].astype(np.float32))
    return np.where(w > 0, box(rgb * ok[..., None]) / np.maximum(w, 1), rgb)


def look(d, p, n, lab_of, data, lab, kinds, job):
    """Every (point, painted colour, weight) the paintings give."""
    shots = []
    for kind, vs, scale, mid in groups(job):
        keep = member(lab, kinds, kind)
        sel = np.where(np.isin(lab_of, [x for x, k in zip(lab, keep) if k]))[0]
        sv, sF, _, _ = subset(data, keep)
        tree = BVHTree.FromPolygons(sv.tolist(), sF)
        for nm, yaw, pitch in vs:
            rgb = load(d / "out" / f"{kind}_{nm}.png")[..., :3]
            uv, to = view(p[sel], yaw, pitch, scale, mid)
            own = load(d / "in" / f"{kind}_{nm}.png")[..., 3] > .5
            edge = np.concatenate([rgb[:24].reshape(-1, 3), rgb[-24:].reshape(-1, 3)])
            solid = own & (np.abs(rgb - np.median(edge, 0)).max(2) > .2)  # unlike the background, which the painter may tint
            face = n[sel] @ to
            ids = np.where((sample(erode(solid, 5)[..., None].astype(float), uv)[:, 0] > .99) & (face > .12))[0]
            tv, off = Vector(to), scale * .003
            see = np.array([tree.ray_cast(Vector(q) + tv * off, tv)[0] is None for q in (p[sel[ids]] + n[sel[ids]] * off * .5).tolist()], bool)
            ids = ids[see]
            shots.append((sel[ids], sample(soften(rgb, solid), uv[ids]), face[ids] ** 5))
    return np.concatenate([x[0] for x in shots]), np.vstack([x[1] for x in shots]), np.concatenate([x[2] for x in shots])


def bake(d, m, job):
    data = spread_mesh(m)
    v, F, c, S = data
    lab, kinds = labels(m, job)
    ts = Tess(v, F, S, lab, type(m).scale * .0024)
    p, n, base = ts.attr(v), ts.normals(v), ts.attr(c)
    mats, mat_of = np.unique(np.round(base * 6).astype(int), axis=0, return_inverse=True)
    mat_of = mat_of.ravel()
    at, got, w = look(d, p, n, ts.lab, data, lab, kinds, job)
    lum = got.mean(1)
    for k in range(len(mats)):  # paint meant for a neighbouring part: other hue than the same material elsewhere, or outline black
        s = np.where(mat_of[at] == k)[0]
        if len(s) < 30:
            continue
        mid = np.median(got[s], 0)
        far = np.abs((got[s] - lum[s, None]) - (mid - mid.mean())).max(1)
        w[s] *= np.where((far > .26) | (lum[s] < .4 * mid.mean()), 0, np.exp(-(far / .2) ** 2))
    ok = w > 1e-3
    col, wsum = np.zeros_like(p), np.zeros(len(p))
    np.add.at(col, at[ok], got[ok] * w[ok, None])
    np.add.at(wsum, at[ok], w[ok])
    seen = wsum > 0
    col[seen] /= wsum[seen][:, None]
    print("BAKE", round(float(seen.mean()), 3), "of", len(p), "points painted", flush=True)
    for L in np.unique(ts.lab):
        a, b = np.where((ts.lab == L) & seen)[0], np.where((ts.lab == L) & ~seen)[0]
        if not len(b):
            continue
        if len(a) < 12:
            same = np.where(seen & (mat_of == mat_of[b[0]]))[0]
            col[b] = np.median(col[same], 0) if len(same) else base[b]
        elif L > -1:
            kd = kdtree.KDTree(len(a))
            for k, q in enumerate(p[a].tolist()):
                kd.insert(q, k)
            kd.balance()
            col[b] = col[a[[kd.find(q)[1] for q in p[b].tolist()]]]
        else:  # moving extras: one colour, or a jump would show when the walk repeats
            col[ts.lab == L] = np.median(col[a], 0)
    lum = col @ np.array([.3, .59, .11])
    for L in np.unique(ts.lab[ts.lab > 0]):
        s = ts.lab == L
        for k in map(c3.hexc, job.get("keep", [])):
            if np.abs(base[s][0] - k).max() < .01:
                col[s] = k * np.clip(lum[s] / max(np.median(lum[s]), .05), .6, 1.25)[:, None]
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


def render(d, job):
    sc, cam, mat, ink = c3.setup()
    nt = mat.node_tree
    at, tr = nt.nodes.new("ShaderNodeAttribute"), nt.nodes.new("ShaderNodeVectorTransform")
    at.attribute_name, tr.vector_type, tr.convert_from, tr.convert_to = "nor", "NORMAL", "OBJECT", "WORLD"
    nt.links.new(at.outputs["Vector"], tr.inputs[0])
    nt.links.new(tr.outputs[0], next(x for x in nt.nodes if x.type == "BSDF_DIFFUSE").inputs["Normal"])
    ramp_of(mat, ((.5, .48, .58), (.66, .64, .72), (.94, .92, .94), (1.16, 1.15, 1.12), (1.3, 1.28, 1.2)))
    root = new_root(sc)
    M = c3.MODELS[job["subject"]]
    m = M("move")
    m.skin()
    nf = len(labels(m, job)[0])
    ts, col = bake(d, m, job)
    for anim, num in c3.FRAMES.items():
        m.anim = anim
        for i in range(num):
            data = m.mesh(i / num)
            hull = c3.objects(sc, mat, ink, data, M.scale / c3.SIZE * 3.2, root)
            bpy.data.objects.remove(hull[0])
            v, F = data[:2]
            obs = [hull[1], put(sc, root, mat, ts.attr(v), ts.f, col, ts.normals(v))]
            if len(F) > nf:  # muzzle flash: no painting
                fl = subset(data, [q >= nf for q in range(len(F))])
                tris = [(f[0], f[k], f[k + 1]) for f in fl[1] for k in range(1, len(f) - 1)]
                obs.append(put(sc, root, mat, fl[0], tris, fl[2], np.tile((0., 0., 1.), (len(fl[0]), 1))))
            camera(sc, cam, c3.PITCH, M.scale, M.mid)
            for k, fc in enumerate(c3.FACINGS):
                root.rotation_euler = (0, 0, math.radians(45 * k))
                sc.render.filepath = str(d / "raw" / job["subject"] / f"{anim}_{i}_{fc}.png")
                bpy.ops.render.render(write_still=True)
            for o in obs:
                bpy.data.objects.remove(o)


def layers(d, job):
    """The body and every part painted by itself (the gun) as separate frames, so a game can swap weapons and wargear.

    raw/<subject>.body holds the body alone; raw/<subject>.<part> holds the part alone, with the body as a holdout: pixels of the
    part behind the body are cut away, so drawing the part over the body gives the same picture as one render of both.
    Muzzle flashes go with the gun. Same camera, frames and facings as render, so the layers stack pixel for pixel.
    """
    sc, cam, mat, ink = c3.setup()
    nt = mat.node_tree
    at, tr = nt.nodes.new("ShaderNodeAttribute"), nt.nodes.new("ShaderNodeVectorTransform")
    at.attribute_name, tr.vector_type, tr.convert_from, tr.convert_to = "nor", "NORMAL", "OBJECT", "WORLD"
    nt.links.new(at.outputs["Vector"], tr.inputs[0])
    nt.links.new(tr.outputs[0], next(x for x in nt.nodes if x.type == "BSDF_DIFFUSE").inputs["Normal"])
    ramp_of(mat, ((.5, .48, .58), (.66, .64, .72), (.94, .92, .94), (1.16, 1.15, 1.12), (1.3, 1.28, 1.2)))
    root = new_root(sc)
    M = c3.MODELS[job["subject"]]
    m = M("move")
    m.skin()
    lab, kinds = labels(m, job)
    nf = len(lab)
    parts = [k for k in kinds if kinds[k]]
    ts, col = bake(d, m, job)
    tri_lab = ts.lab[ts.f[:, 0]]
    tri_of = {k: np.isin(tri_lab, list(kinds[k])) for k in parts}
    tri_of["body"] = ~np.any([tri_of[k] for k in parts], axis=0) if parts else np.ones(len(ts.f), bool)
    face_of = {k: member(lab, kinds, k) for k in ["body"] + parts}
    flash_to = "gun" if "gun" in parts else "body"
    for anim, num in c3.FRAMES.items():
        m.anim = anim
        for i in range(num):
            data = m.mesh(i / num)
            v, F = data[:2]
            camera(sc, cam, c3.PITCH, M.scale, M.mid)
            obs = {}
            for k in ["body"] + parts:
                keep = face_of[k] + [k == flash_to] * (len(F) - nf)
                if not any(keep):
                    continue
                hull = c3.objects(sc, mat, ink, subset(data, keep), M.scale / c3.SIZE * 3.2, root)
                bpy.data.objects.remove(hull[0])
                obs[k] = [hull[1], put(sc, root, mat, ts.attr(v), ts.f[tri_of[k]], col, ts.normals(v))]
                if k == flash_to and len(F) > nf:  # muzzle flash: no painting
                    fl = subset(data, [q >= nf for q in range(len(F))])
                    tris = [(f[0], f[j], f[j + 1]) for f in fl[1] for j in range(1, len(f) - 1)]
                    obs[k].append(put(sc, root, mat, fl[0], tris, fl[2], np.tile((0., 0., 1.), (len(fl[0]), 1))))
            for k in obs:
                for o, kk in ((o, kk) for kk in obs for o in obs[kk]):
                    o.hide_render = kk != k and not (kk == "body" and k != "body")
                    o.is_holdout = kk != k
                for fk, fc in enumerate(c3.FACINGS):
                    root.rotation_euler = (0, 0, math.radians(45 * fk))
                    sc.render.filepath = str(d / "raw" / f"{job['subject']}.{k}" / f"{anim}_{i}_{fc}.png")
                    bpy.ops.render.render(write_still=True)
            for o in (o for k in obs for o in obs[k]):
                bpy.data.objects.remove(o)


av = sys.argv[sys.argv.index("--") + 1:]
folder = Path(av[1])
settings = json.loads((folder / "job.json").read_text(encoding="utf-8"))
{"views": views, "map": pixel_map, "render": render, "layers": layers}[av[0]](folder, settings)
print("DONE", flush=True)
