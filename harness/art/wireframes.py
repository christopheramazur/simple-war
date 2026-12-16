"""Draws the seed wireframes: small 3D figures seen from eight sides, saved as harness/art/wireframes/<body>/<anim>/<frame>_<facing>.png.

  wireframes.py [body ...] [--out DIR]     run by `hx art wireframe draw`; needs Pillow only

Only the bodies in BODIES are drawn; folders you add by hand are never touched. Coordinates are in metres:
x = the figure's left, y = up, z = the way it faces. All frames of a body share one scale and one ground line.
A body is a function (anim, frame number) -> parts; a part is ("limb", p, q, r1, r2, tone) or ("box", centre, size, tone, tilt).
"""

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).parent / "wireframes"
SIZE, SS, MARGIN, PITCH = 512, 2, 44, 18  # output pixels, supersampling, empty border, camera tilt in degrees
GREEN, INK = (52, 222, 64), (15, 12, 15)
# turn of the figure about the vertical, 0 = facing the viewer
FACINGS = {"south": 0, "southeast": 45, "east": 90, "northeast": 135, "north": 180, "northwest": 225, "west": 270, "southwest": 315}
MARK = -1  # tone of the face or front marker


def view(p, yaw):
    x, y, z = p
    t = math.radians(yaw)
    # facing east (yaw 90) points +z at screen right
    sx = -x * -math.cos(t) + z * math.sin(t)
    d = -x * math.sin(t) + z * math.cos(t)
    c = math.radians(PITCH)
    return sx, y * math.cos(c) - d * math.sin(c), d * math.cos(c) + y * math.sin(c)


def add(a, b):
    return tuple(i + j for i, j in zip(a, b))


def lerp(a, b, t):
    return tuple(i + (j - i) * t for i, j in zip(a, b))


def ik(a, b, l1, l2, bend):
    """The middle joint of a two-part limb from a to b, bent toward `bend`. Too far to reach: straight."""
    d = [j - i for i, j in zip(a, b)]
    n = max(1e-6, math.sqrt(sum(v * v for v in d)))
    u = [v / n for v in d]
    m = min(n, l1 + l2 - 1e-6)
    along = max(-l1, min(l1, (l1 * l1 - l2 * l2 + m * m) / (2 * m)))
    side = math.sqrt(max(0, l1 * l1 - along * along))
    k = sum(x * y for x, y in zip(bend, u))
    perp = [x - k * y for x, y in zip(bend, u)]
    pn = max(1e-6, math.sqrt(sum(v * v for v in perp)))
    return tuple(a[i] + u[i] * along + perp[i] / pn * side for i in range(3))


def limb(p, q, r1, r2=None, tone=170):
    return ("limb", p, q, r1, r1 if r2 is None else r2, tone)


def two(a, b, l1, l2, bend, r, tone):
    k = ik(a, b, l1, l2, bend)
    return [limb(a, k, r, r * .85, tone), limb(k, b, r * .85, r * .65, tone)]


def ball(p, r, tone=170):
    return limb(p, p, r, r, tone)


def box(c, size, tone=170, tilt=0):
    return ("box", c, size, tone, tilt)


# foot path over a four-frame step: front contact, planted middle, back contact, lifted swing
STEP_Z, STEP_Y = (1, 0, -1, .3), (0, 0, .06, 1)


def step(i, offset, reach, lift):
    k = (i + offset) % 4
    return STEP_Z[k] * reach, STEP_Y[k] * lift


def human(anim, i):
    bob, lean, p = 0, 0, []
    feet = {1: (0, .06), -1: (0, -.06)}
    hands = {1: (.2, 1.0, .22), -1: (-.2, 1.0, .22)}
    if anim == "move":
        bob = (-.04, .0, -.04, .0)[i]
        lean = .06
        feet = {1: step(i, 0, .34, .2), -1: step(i, 2, .34, .2)}
        feet = {s: (y, z) for s, (z, y) in feet.items()}
        hands = {s: (s * .26, 1.02, .12 - feet[s][1] * .7) for s in (1, -1)}
    if anim == "attack":  # 1_ready: braced, arms up; 2_strike: both arms out front
        bob, feet = -.06, {1: (0, .24), -1: (0, -.26)}
        hands = [{1: (.12, 1.28, .3), -1: (-.2, 1.2, .16)}, {1: (.07, 1.36, .62), -1: (-.07, 1.34, .56)}][i]
        lean = (-.02, .1)[i]
    hip, chest, head = (0, .95 + bob, 0), (0, 1.38 + bob, lean), (0, 1.68 + bob, lean + .03)
    p += [limb(hip, chest, .16, .2, 165), limb(chest, (0, 1.56 + bob, lean), .07, .07, 150), ball(head, .14, 190),
          ball(add(head, (0, -.01, .1)), .075, MARK), limb((.13, .95 + bob, 0), (-.13, .95 + bob, 0), .12, .12, 150),
          limb((.2, 1.43 + bob, lean), (-.2, 1.43 + bob, lean), .11, .11, 175)]
    for s in (1, -1):
        y, z = feet[s]
        foot = (s * .13, .09 + y, z)
        p += two((s * .12, .93 + bob, 0), foot, .45, .45, (0, 0, 1), .105, 160 if s > 0 else 125)
        p.append(limb(add(foot, (0, -.02, -.03)), add(foot, (0, -.03, .16)), .075, .06, 120))
        p += two((s * .25, 1.43 + bob, lean), add(hands[s], (0, bob, 0)), .32, .32, (s * .5, -1, -.5), .075, 165 if s > 0 else 130)
        p.append(ball(add(hands[s], (0, bob, 0)), .07, 185))
    return p


def quadruped(anim, i):
    back, front, head_y, head_z, jaw = .82, .86, 1.08, .95, 0
    legs = {(s, e): (0, 0) for s in (1, -1) for e in (1, -1)}
    if anim == "move":
        legs = {(s, e): step(i, 0 if s * e > 0 else 2, .26, .2) for s in (1, -1) for e in (1, -1)}
        back += (-.02, .02, -.02, .02)[i]
    if anim == "attack":  # 1_crouch, 2_lunge
        back, front, head_y, head_z, jaw = [(.78, .62, .82, .9, .04), (.8, 1.0, 1.16, 1.15, .13)][i]
        legs = [{(s, e): (-.08, 0) for s in (1, -1) for e in (1, -1)},
                {(s, e): ((.36, .3) if e > 0 else (-.22, 0)) for s in (1, -1) for e in (1, -1)}][i]
    rear, shoulder = (0, back, -.55), (0, front, .45)
    head = (0, head_y, head_z)
    p = [limb(rear, shoulder, .25, .29, 165), limb(shoulder, head, .2, .15, 165), ball(head, .19, 185),
         limb(head, add(head, (0, -.06, .27)), .13, .085, 190), ball(add(head, (0, -.04, .34)), .06, MARK),
         limb(add(head, (0, -.12 - jaw, .04)), add(head, (0, -.15 - jaw * 1.6, .25)), .06, .05, 140),
         limb(rear, (0, back + .12, -.9), .09, .06, 150), limb((0, back + .12, -.9), (0, back - .1, -1.18), .06, .03, 150)]
    for (s, e), (z, y) in legs.items():
        top = (s * .19, (front if e > 0 else back) - .06, .42 if e > 0 else -.5)
        foot = (s * .22, .08 + y, top[2] + z)
        p += two(top, foot, .42, .42, (0, 0, -1 if e > 0 else 1), .13 if e < 0 else .115, 160 if s > 0 else 120)
        p.append(limb(foot, add(foot, (0, -.01, .1)), .08, .07, 115))
    for s in (1, -1):
        p.append(limb(add(head, (s * .1, .12, -.04)), add(head, (s * .16, .28, -.08)), .06, .02, 150))
    return p


def biped(anim, i):
    bob, pitch, jaw = 0, .3, .02
    feet = {1: (0, .1), -1: (0, -.1)}
    arms = {1: (.36, .95, .55), -1: (-.36, .95, .55)}
    if anim == "move":
        bob = (-.05, .02, -.05, .02)[i]
        feet = {s: (y, z) for s, (z, y) in {1: step(i, 0, .42, .28), -1: step(i, 2, .42, .28)}.items()}
    if anim == "attack":  # 1_rear, 2_strike
        feet = {1: (0, .3), -1: (0, -.25)}
        pitch, jaw = [(.05, .05), (.6, .14)][i]
        arms = [{1: (.55, 1.75, .25), -1: (-.55, 1.75, .25)}, {1: (.25, .95, 1.0), -1: (-.25, .95, 1.0)}][i]
    hip = (0, 1.0 + bob, 0)
    chest = (0, 1.5 + bob - pitch * .25, pitch)
    head = add(chest, (0, .3 - pitch * .15, .2 + pitch * .2))
    p = [limb(hip, chest, .27, .33, 165), limb(chest, head, .2, .17, 160), ball(head, .22, 185),
         limb(head, add(head, (0, -.06, .25)), .15, .1, 190), ball(add(head, (0, -.03, .32)), .065, MARK),
         limb(add(head, (0, -.15 - jaw, .04)), add(head, (0, -.18 - jaw * 1.5, .24)), .07, .06, 140),
         limb(hip, (0, .75 + bob, -.5), .19, .12, 150), limb((0, .75 + bob, -.5), (0, .6 + bob, -.95), .12, .04, 150)]
    for s in (1, -1):
        y, z = feet[s]
        ankle = (s * .25, .3 + y, z - .12)
        p += two((s * .2, .98 + bob, 0), ankle, .48, .46, (0, 0, 1), .17, 160 if s > 0 else 120)
        toe = (s * .25, .09 + y, z + .06)
        p += [limb(ankle, toe, .09, .09, 130), limb(toe, add(toe, (0, -.01, .2)), .09, .06, 115)]
        p += two((s * .3, 1.5 + bob - pitch * .25, pitch + .02), add(arms[s], (0, bob, 0)), .36, .36, (s, -.6, -.5), .1, 165 if s > 0 else 130)
        for c in (-.06, .06):
            h = add(arms[s], (0, bob, 0))
            p.append(limb(h, add(h, (c, -.04, .14)), .045, .015, 190))
    return p


def insect(anim, i):
    rise, jaw = 0, .1
    if anim == "attack":  # 1_rear, 2_bite
        rise, jaw = [(.35, .22), (.02, .03)][i]
    th, hd = (0, .55 + rise * .5, .1), (0, .6 + rise, .55 + (.18 if anim == "attack" and i else 0))
    p = [limb((0, .6, -.45), (0, .55, -.95), .34, .2, 155), limb((0, .55, -.2), th, .2, .24, 170), limb(th, hd, .14, .14, 150), ball(hd, .22, 185),
         ball(add(hd, (.11, .07, .13)), .075, MARK), ball(add(hd, (-.11, .07, .13)), .075, MARK)]
    for s in (1, -1):
        p += [limb(add(hd, (s * .1, -.08, .16)), add(hd, (s * (.12 + jaw), -.12, .36)), .06, .04, 140),
              limb(add(hd, (s * (.12 + jaw), -.12, .36)), add(hd, (s * jaw * .4, -.14, .52)), .045, .015, 140),
              limb(add(hd, (s * .07, .17, .06)), add(hd, (s * .2, .42, .3)), .03, .015, 140)]
        for n, z0 in enumerate((.28, .02, -.24)):
            dz, dy = (0, 0)
            if anim == "move":
                dz, dy = step(i, 0 if (n % 2 == 0) == (s > 0) else 2, .16, .16)
            up = rise if anim == "attack" and n == 0 else 0
            root = (s * .16, .5 + rise * .4 * (n == 0), z0)
            tip = (s * (.78 - up * .4), .04 + dy + up * 1.3, z0 + (.32, 0, -.36)[n] + dz + up * .6)
            p += two(root, tip, .5, .62, (0, 1, 0), .075, 165 if s > 0 else 120)
    return p


def bird(anim, i):
    fly = anim in ("move", "attack")
    y = .74 if fly else .55
    flap = 0
    if anim == "move":
        flap = (.75, .05, -.6, .05)[i]
    if anim == "attack":  # 1_dive, 2_talons
        y, flap = [(.85, .5), (.78, .7)][i]
    dive = -.16 if anim == "attack" and i == 0 else (.22 if anim == "attack" else (.02 if fly else .2))
    chest, rump = (0, y + dive * .5, .14), (0, y - dive * .5, -.2)
    head = add(chest, (0, .2 + max(0, dive) * .3, .22))
    p = [limb(rump, chest, .15, .21, 165), limb(chest, head, .13, .12, 165), ball(head, .14, 185),
         limb(add(head, (0, -.02, .1)), add(head, (0, -.07, .28)), .055, .012, MARK)]
    for s in (-.1, 0, .1):
        p.append(limb(rump, (s * 1.4, rump[1] - .06 - (0 if fly else .1), -.62), .06, .05, 140))
    for s in (1, -1):
        if fly:
            el = (s * .34, chest[1] + .08 + flap * .35, .1)
            tip = (s * .66, chest[1] + .08 + flap * .5, -.06)
            p += [limb(add(chest, (s * .13, .06, 0)), el, .08, .07, 160 if s > 0 else 130), limb(el, tip, .07, .03, 160 if s > 0 else 130)]
            for k in range(5):
                a = lerp(add(chest, (s * .15, .04, 0)), el, k / 4)
                b = lerp(el, tip, k / 4)
                p += [limb(a, add(a, (s * .03, -.02, -.32)), .05, .03, 135), limb(b, add(b, (s * .06, -.02, -.28 + k * .03)), .05, .02, 125)]
        else:
            p.append(limb(add(chest, (s * .18, .04, -.02)), (s * .16, rump[1] - .04, -.48), .11, .04, 150 if s > 0 else 125))
        hip = (s * .09, rump[1] - .08, -.04)
        reach = anim == "attack" and i == 1
        foot = (s * .11, y - .52, .34) if reach else ((s * .1, y - .25, -.3) if fly else (s * .1, .05, .02))
        p += two(hip, foot, .26, .3, (0, 0, -1), .06, 140)
        for c in (-.07, 0, .07):
            p.append(limb(foot, add(foot, (c, -.03 if fly else -.01, .13)), .035, .02, 120))
    return p


def tank(anim, i):
    pitch = {"move": (2, -2), "attack": (0, -5)}.get(anim, (0,))[i % 2 if anim != "idle" else 0]
    recoil = .35 if anim == "attack" and i == 1 else 0
    raise_gun = .1 if anim == "attack" else .04
    p = [box((0, .72, 0), (1.5, .42, 3.0), 165, pitch), box((0, .86, 1.2), (1.3, .2, .62), 185, pitch + 14),
         box((0, 1.18, -.15), (1.15, .44, 1.35), 180, pitch), box((0, 1.16, .52), (.5, .3, .3), 150, pitch),
         limb((0, 1.18, .6 - recoil), (0, 1.18 + raise_gun, 2.3 - recoil), .085, .075, 130),
         limb((0, 1.18 + raise_gun, 2.14 - recoil), (0, 1.18 + raise_gun, 2.34 - recoil), .12, .12, MARK),
         limb((.28, 1.42, -.35), (.28, 1.5, -.35), .2, .2, 140), box((0, .85, -1.42), (1.1, .3, .25), 120, pitch)]
    for s in (1, -1):
        p.append(box((s * .93, .45, 0), (.4, .74, 3.3), 110 if s < 0 else 125))
        for k in range(5):
            z = -1.2 + k * .6
            p.append(limb((s * 1.13, .36, z), (s * 1.15, .36, z), .25, .25, 90))
            a = math.radians(k * 20 + (45 if anim == "move" and i else 0))
            p.append(limb((s * 1.17, .36, z), (s * 1.17, .36 + .2 * math.cos(a), z + .2 * math.sin(a)), .03, .03, 60))
    return p


STEPS = ["1_contact", "2_pass", "3_contact", "4_pass"]
BODIES = {
    "human": (human, {"idle": ["stand"], "move": STEPS, "attack": ["1_ready", "2_strike"]}),
    "quadruped_beast": (quadruped, {"idle": ["stand"], "move": STEPS, "attack": ["1_crouch", "2_lunge"]}),
    "biped_beast": (biped, {"idle": ["stand"], "move": STEPS, "attack": ["1_rear", "2_strike"]}),
    "insect_beast": (insect, {"idle": ["stand"], "move": STEPS, "attack": ["1_rear", "2_bite"]}),
    "bird": (bird, {"idle": ["stand"], "move": ["1_up", "2_glide", "3_down", "4_glide"], "attack": ["1_dive", "2_talons"]}),
    "tank": (tank, {"idle": ["stand"], "move": ["1_roll", "2_roll"], "attack": ["1_aim", "2_recoil"]}),
}

# Bodies written by `hx do wireframe-body` (sw-vh75.9): art/wireframes/_bodies/<name>.py defines ANIMS and
# body(anim, i). hx.body_author checks each file before it is written (helpers and plain arithmetic only), and
# it runs here with the drawing helpers and a few safe builtins only.
_SAFE = {k: __builtins__[k] if isinstance(__builtins__, dict) else getattr(__builtins__, k)
         for k in ("range", "len", "abs", "min", "max", "round", "enumerate", "zip", "list", "dict", "tuple", "float",
                   "int", "sum", "sorted", "reversed")}
for _f in sorted((OUT / "_bodies").glob("*.py")) if (OUT / "_bodies").is_dir() else []:
    _ns = {"__builtins__": _SAFE, "math": math, "limb": limb, "two": two, "ball": ball, "box": box, "step": step,
           "add": add, "lerp": lerp, "ik": ik, "MARK": MARK, "STEPS": STEPS}
    exec(compile(_f.read_text(encoding="utf-8"), str(_f), "exec"), _ns)
    BODIES[_f.stem] = (_ns["body"], _ns["ANIMS"])

FACES = [((0, 1, 3, 2), (-1, 0, 0)), ((4, 6, 7, 5), (1, 0, 0)), ((0, 4, 5, 1), (0, -1, 0)), ((2, 3, 7, 6), (0, 1, 0)), ((0, 2, 6, 4), (0, 0, -1)), ((1, 5, 7, 3), (0, 0, 1))]


def shade(tone, depth, light=1.0):
    if tone == MARK:
        return 45, 48, 58
    v = max(25, min(235, (tone + depth * 22) * light))
    return int(v), int(v), int(min(255, v * 1.04))


def corners(part):
    _, c, size, _, tilt = part
    t = math.radians(tilt)
    out = []
    for dx in (-.5, .5):
        for dy in (-.5, .5):
            for dz in (-.5, .5):
                x, y, z = dx * size[0], dy * size[1], dz * size[2]
                out.append((c[0] + x, c[1] + y * math.cos(t) + z * math.sin(t), c[2] + z * math.cos(t) - y * math.sin(t)))
    return out


def extent(parts, yaw):
    pts = []
    for p in parts:
        if p[0] == "limb":
            for q, r in ((p[1], p[3]), (p[2], p[4])):
                x, y, _ = view(q, yaw)
                pts += [(x - r, y - r), (x + r, y + r)]
        else:
            pts += [view(q, yaw)[:2] for q in corners(p)]
    return pts


def fit(fn, anims):
    """One scale and one ground line for every frame and facing of a body."""
    pts = [q for a, frames in anims.items() for i in range(len(frames)) for yaw in FACINGS.values() for q in extent(fn(a, i), yaw)]
    xs, ys = [q[0] for q in pts], [q[1] for q in pts]
    half = max(abs(min(xs)), abs(max(xs)))
    scale = (SIZE - 2 * MARGIN) / max(2 * half, max(ys) - min(ys))
    return scale, SIZE / 2 + scale * (max(ys) + min(ys)) / 2


def render(parts, yaw, scale, base):
    n = SIZE * SS
    im = Image.new("RGB", (n, n), GREEN)
    d = ImageDraw.Draw(im)
    k, line = scale * SS, 5 * SS

    def scr(v):
        return n / 2 + v[0] * k, base * SS - v[1] * k

    items = []
    for p in parts:
        if p[0] == "limb":
            a, b = view(p[1], yaw), view(p[2], yaw)
            # a face marker sits on the surface; nudge it forward so it is hidden only from behind
            items.append(((a[2] + b[2]) / 2 + (.03 if p[5] == MARK else 0), "limb", a, b, p[3] * k, p[4] * k, p[5]))
        else:
            cs = [view(q, yaw) for q in corners(p)]
            mid = view(p[1], yaw)[2]
            items.append((mid, "box", cs, p[3]))
    for it in sorted(items, key=lambda i: i[0]):
        if it[1] == "limb":
            _, _, a, b, r1, r2, tone = it
            pa, pb = scr(a), scr(b)
            steps = max(2, int(math.dist(pa, pb) / 3))
            col = shade(tone, (a[2] + b[2]) / 2)
            for grow, c in ((line, INK), (0, col)):
                for s in range(steps + 1):
                    t = s / steps
                    x, y, r = pa[0] + (pb[0] - pa[0]) * t, pa[1] + (pb[1] - pa[1]) * t, r1 + (r2 - r1) * t + grow
                    d.ellipse([x - r, y - r, x + r, y + r], fill=c)
        else:
            _, _, cs, tone = it
            seen = []
            for idx, nrm in FACES:
                q = [scr(cs[i]) for i in idx]
                area = sum(q[i][0] * q[(i + 1) % 4][1] - q[(i + 1) % 4][0] * q[i][1] for i in range(4))
                depth = sum(cs[i][2] for i in idx) / 4
                seen.append((depth, q, nrm, area))
            for depth, q, nrm, _ in sorted(seen, key=lambda s: s[0]):
                light = 1.18 if nrm[1] > 0 else (.8 if nrm[0] else 1.0)
                d.polygon(q, fill=shade(tone, depth * .4, light))
                d.line(q + [q[0]], fill=INK, width=line, joint="curve")
    return im.resize((SIZE, SIZE), Image.LANCZOS).quantize(48, dither=Image.Dither.NONE)


def draw(name, out):
    fn, anims = BODIES[name]
    scale, base = fit(fn, anims)
    n = 0
    for anim, frames in anims.items():
        folder = out / name / anim
        folder.mkdir(parents=True, exist_ok=True)
        for i, frame in enumerate(frames):
            for facing, yaw in FACINGS.items():
                render(fn(anim, i), yaw, scale, base).save(folder / f"{frame}_{facing}.png", optimize=True)
                n += 1
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("bodies", nargs="*")
    ap.add_argument("--out", type=Path, default=OUT)
    o = ap.parse_args()
    for b in o.bodies or BODIES:
        if b not in BODIES:
            raise SystemExit(f"{b} is not a built-in body: {', '.join(BODIES)}")
        print(b, draw(b, o.out), "images")


if __name__ == "__main__":
    main()
