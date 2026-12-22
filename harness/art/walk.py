"""Art engine behind `hx art` (harness/src/hx/commands/art.py). Runs on an outside Python that has numpy and Pillow.

  walk.py new NAME --from BASE --text "outfit" [--tries N]   outfit edit of a soldier, same body and stance
  walk.py walk NAME [--tries N] [--rounds N]                 sketch -> ComfyUI redraws the legs -> code ranks -> Bonsai flags damage
  walk.py join NAME [pose=seed ...]                          build the final frames and GIF; no GPU
  walk.py sketch NAME                                        draw the pose sketches only; no GPU

The caller (hx art) has already stopped the normal Bonsai server. Settings come from harness/config/art.toml.
One template so far: the trooper body (POSES, KEEP, hips). Another body shape needs its own numbers.
"""

import argparse
import base64
import io
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time
import tomllib
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

CFG = tomllib.loads((Path(__file__).parents[1] / "config" / "art.toml").read_text(encoding="utf-8"))
# The GPU servers are profiles in config/llm.toml (sw-vh75.7), shared with hx llm and the lease broker; `hx art` holds
# the GPU lease while these engines start and stop them.
PROFILES = tomllib.loads((Path(__file__).parents[1] / "config" / "llm.toml").read_text(encoding="utf-8"))["profile"]
CFG["comfy"], CFG["vision"] = PROFILES["comfy"], PROFILES["vision"]
ROOT = Path(CFG["root"])
COMFY_DIR = ROOT / "comfy"
COMFY = f"http://127.0.0.1:{CFG['comfy']['port']}"
VISION = f"http://127.0.0.1:{CFG['vision']['port']}"
T0 = time.time()
INK = (15, 12, 15)
GREEN_TOL = 90

# Trooper template. Each leg is (thigh, shin, foot turn) in degrees; + is forward (right). Pose = (near leg, far leg).
HIP_NEAR, HIP_FAR, HIP_Y, THIGH, SHIN = 490, 560, 610, 135, 130
FRONT, BACK, PLANTED, LIFTED = (27, 8, 0), (-20, -50, 28), (-10, -10, 0), (48, -5, 0)
POSES = {"contactA": (FRONT, BACK), "passA": (PLANTED, LIFTED), "contactB": (BACK, FRONT), "passB": (LIFTED, PLANTED)}
PLANT = {"contactA": 2, "passA": 2, "contactB": 1, "passB": 1}  # which leg carries the weight: 2 near, 1 far
# parts of the original kept on top of the new legs: upper body, crotch plate, rifle and hands, pouches
KEEP = [[(0, 0), (1023, 0), (1023, 572), (0, 572)], [(440, 560), (600, 560), (590, 580), (530, 650), (505, 650), (455, 580)],
        [(575, 530), (820, 530), (820, 640), (575, 600)], [(355, 560), (452, 560), (420, 640), (355, 640)],
        [(590, 570), (640, 585), (700, 660), (620, 650)]]
GROUND, SHIN_ROW, FPS = 236, 200, 7

PROMPT = ("Edit image 1: the legs are a rough sketch. Redraw both legs as finished armored legs using the armor design of the leg in image 2: "
          "grey straps, layered thigh plate, chunky knee pad, shin plate with scratches and shading, heavy boot with dark sole. "
          "Detailed pixel art matching the upper body. Keep exactly the pose, position and size from image 1. The near leg in front is brightly lit. "
          "The far leg behind it is the same armor in deep shadow, much darker. Exactly two legs, joined to the hips under the belt. "
          "Upper body unchanged. Flat solid bright green background, no shadow, no ground.")
OUTFIT = ("Edit image 1: give this soldier different gear, keeping exactly the same pose, body proportions, position, rifle and pixel art style. "
          "{} Flat solid bright green background, no shadow.")
QUESTION = """This is the lower half of a pixel art soldier sprite. Do not judge the pose. Answer one-line JSON with quoted yes or no:
{"legs_joined_to_body":"","no_holes_or_missing_parts":"","clean_finished_drawing":"","problem":"one short sentence or none"}"""
ASKED = ("legs_joined_to_body", "no_holes_or_missing_parts", "clean_finished_drawing")


def char_dir(name):
    return ROOT / "chars" / name


def say(*a):
    print(f"[{time.time() - T0:5.0f}s]", *a, flush=True)


def save_json(path, data):
    Path(path).write_text(json.dumps(data, indent=1), encoding="utf-8", newline="\n")


# ---------------- servers ----------------

def answers(url):
    try:
        urllib.request.urlopen(url, timeout=2).read()
        return True
    except OSError:
        return False


def start(cmd, url, log):
    if answers(url):
        raise SystemExit(f"something is already running at {url}; stop it first")
    env = dict(os.environ, PYTHONIOENCODING="utf-8")
    with open(log, "w") as out:
        p = subprocess.Popen(cmd, stdout=out, stderr=subprocess.STDOUT, env=env, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    for _ in range(150):
        if answers(url):
            return p
        if p.poll() is not None:
            break
        time.sleep(1)
    kill(p)
    raise SystemExit(f"server did not start, see {log}")


def kill(p):
    subprocess.run(["taskkill", "/F", "/T", "/PID", str(p.pid)], capture_output=True)
    time.sleep(4)


def profile_cmd(name):
    """The launch command of a config/llm.toml profile: {key} from its keys and {art_root}; "{args}" expands to its args
    (the same rule as hx.gpu.build_cmd, which this Python can't import)."""
    p = CFG[name]
    keys = {k: v for k, v in p.items() if not isinstance(v, (dict, list))} | {"art_root": CFG["root"]}
    return [str(a) for s in p["cmd"] for a in (p.get("args", []) if s == "{args}" else [s.format_map(keys)])]


def start_comfy():
    c = CFG["comfy"]
    return start(profile_cmd("comfy"), f"{COMFY}{c.get('health', '/system_stats')}", ROOT / "comfy.log")


def start_vision():
    return start(profile_cmd("vision"), VISION + "/health", ROOT / "vision.log")


def post(url, data, timeout=300):
    r = urllib.request.Request(url, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"})
    return json.loads(urllib.request.urlopen(r, timeout=timeout).read())


# ---------------- image jobs ----------------

def graph(name, seed, prompt, refs, mask=None, size=256, colors=32, lora=0.5, steps=4):
    """Klein edit of refs[0] (more refs are extra reference images); mask limits the change to its white area."""
    g = {"u": ("UNETLoader", {"unet_name": "flux-2-klein-4b.safetensors", "weight_dtype": "default"}),
         "c": ("CLIPLoader", {"clip_name": "qwen_3_4b.safetensors", "type": "flux2", "device": "default"}),
         "v": ("VAELoader", {"vae_name": "flux2-vae.safetensors"}),
         "p": ("CLIPTextEncode", {"text": prompt, "clip": ["c", 0]}),
         "n": ("ConditioningZeroOut", {"conditioning": ["p", 0]}),
         "l": ("LoraLoaderModelOnly", {"model": ["u", 0], "lora_name": "spritekiln_klein_pixel_art.safetensors", "strength_model": lora})}
    pos, neg = ["p", 0], ["n", 0]
    for i, ref in enumerate(refs):
        file = f"hxart_{name}_{i}.png"
        shutil.copy(ref, COMFY_DIR / "input" / file)
        g[f"i{i}"] = ("LoadImage", {"image": file})
        g[f"e{i}"] = ("VAEEncode", {"pixels": [f"i{i}", 0], "vae": ["v", 0]})
        g[f"rp{i}"] = ("ReferenceLatent", {"conditioning": pos, "latent": [f"e{i}", 0]})
        g[f"rn{i}"] = ("ReferenceLatent", {"conditioning": neg, "latent": [f"e{i}", 0]})
        pos, neg = [f"rp{i}", 0], [f"rn{i}", 0]
    latent, image = ["el", 0], ["d", 0]
    if mask:
        file = f"hxart_{name}_mask.png"
        shutil.copy(mask, COMFY_DIR / "input" / file)
        g["mi"] = ("LoadImage", {"image": file})
        g["mm"] = ("ImageToMask", {"image": ["mi", 0], "channel": "red"})
        g["nm"] = ("SetLatentNoiseMask", {"samples": ["e0", 0], "mask": ["mm", 0]})
        # the original pixels go back outside the mask, with a hard edge
        g["cm"] = ("ImageCompositeMasked", {"destination": ["i0", 0], "source": ["d", 0], "x": 0, "y": 0, "resize_source": False, "mask": ["mm", 0]})
        latent, image = ["nm", 0], ["cm", 0]
    else:
        g["el"] = ("EmptyFlux2LatentImage", {"width": 1024, "height": 1024, "batch_size": 1})
    g.update({
        "rs": ("RandomNoise", {"noise_seed": seed}),
        "gd": ("CFGGuider", {"model": ["l", 0], "positive": pos, "negative": neg, "cfg": 1.0}),
        "ks": ("KSamplerSelect", {"sampler_name": "euler"}),
        "sc": ("Flux2Scheduler", {"steps": steps, "width": 1024, "height": 1024}),
        "sa": ("SamplerCustomAdvanced", {"noise": ["rs", 0], "guider": ["gd", 0], "sampler": ["ks", 0], "sigmas": ["sc", 0], "latent_image": latent}),
        "d": ("VAEDecode", {"samples": ["sa", 0], "vae": ["v", 0]}),
        "raw": ("SaveImage", {"images": image, "filename_prefix": f"hxart/{name}_raw"}),
        "bm": ("LoadBackgroundRemovalModel", {"bg_removal_name": "birefnet.safetensors"}),
        "br": ("RemoveBackground", {"bg_removal_model": ["bm", 0], "image": image}),
        "k": ("SK_BackgroundRemove", {"image": image, "mode": "mask_and_key", "remove_shadow": True, "tolerance": 0.08, "mask_threshold": 0.5,
                                      "enabled": True, "foreground_mask": ["br", 0]}),
        "pp": ("SK_PixelPerfect", {"image": ["k", 0], "mode": "fixed_size", "width": size, "height": size, "scale": 16, "method": "dominant", "pre_colors": 96}),
        "pl": ("SK_Palette", {"image": ["pp", 0], "source": "auto", "colors": colors, "preset": "PICO-8", "dither": "none", "dither_strength": 0.5, "shared_palette": True}),
        "cl": ("SK_Cleanup", {"image": ["pl", 0], "speck_size": 2, "max_contrast": 0.12, "outline": "none", "outline_color": "#140c1c",
                              "outline_diagonal": False, "darken": 0.45}),
        "o": ("SK_SavePixelArt", {"images": ["cl", 0], "filename_prefix": f"hxart/{name}", "upscale": 2, "as_animation": False, "fps": 8.0, "sheet_columns": 0})})
    return {k: {"class_type": c, "inputs": i} for k, (c, i) in g.items()}


def run_job(g, dest, seed, limit=900):
    """Run one graph; copies the 256 px sprite and the 1024 px picture next to dest. Returns the sprite path, or None."""
    t = time.time()
    pid = post(COMFY + "/prompt", {"prompt": g})["prompt_id"]
    while True:
        if time.time() - t > limit:
            say("ERROR timed out", dest.name)
            return None
        h = json.loads(urllib.request.urlopen(COMFY + "/history/" + pid, timeout=30).read()).get(pid)
        if h:
            break
        time.sleep(1)
    err = [m[1].get("exception_message") for m in h["status"]["messages"] if m[0] == "execution_error"]
    if err:
        say("ERROR", dest.name, err)
        return None
    files = [i["filename"] for o in h["outputs"].values() for i in o.get("images", []) if i.get("type") == "output"]
    out = COMFY_DIR / "output" / "hxart"
    sprite = next((f.replace("_x2.png", ".png") for f in files if f.endswith("_x2.png")), None)
    dest.parent.mkdir(parents=True, exist_ok=True)
    if sprite:
        shutil.copy(out / sprite, dest)
    shutil.copy(out / next(f for f in files if "_raw_" in f), dest.with_name(dest.stem + "_raw.png"))
    save_json(dest.with_suffix(".json"), {"seed": seed, "graph": g})
    return dest


# ---------------- template geometry ----------------

def point(p, length, angle):
    return p[0] + length * math.sin(math.radians(angle)), p[1] + length * math.cos(math.radians(angle))


def ankle(hip, leg):
    return point(point((hip, HIP_Y), THIGH, leg[0]), SHIN, leg[1])


def toe(hip, leg):
    """Front end of the sole: the last part of the foot to leave the ground."""
    x, y = ankle(hip, leg)
    t = math.radians(leg[2])
    return x + 92 * math.cos(t) - 62 * math.sin(t), y + 92 * math.sin(t) + 62 * math.cos(t)


def drops():
    """Rows to lower each pose so the weight-bearing foot is on the ground line; this is the body bob."""
    sole = {n: toe(HIP_NEAR if PLANT[n] == 2 else HIP_FAR, POSES[n][0 if PLANT[n] == 2 else 1])[1] for n in POSES}
    return {n: round((max(sole.values()) - s) / 4) for n, s in sole.items()}


def stride():
    """Ground covered per frame, in sprite pixels, so planted feet do not slide: front to back takes two frames."""
    return (toe(HIP_NEAR, FRONT)[0] - toe(HIP_NEAR, BACK)[0]) / 2 / 4


def dark(c, k=.5):
    return tuple(int(v * k) for v in c)


def background(a):
    return np.median(a[5:30, 5:200].reshape(-1, 3), 0)


def base_raw(name):
    return np.array(Image.open(char_dir(name) / "base_raw.png").convert("RGB"))


def base_sprite(name):
    return np.array(Image.open(char_dir(name) / "base.png").convert("RGBA"))


def keep_mask(a):
    p = Image.new("L", (1024, 1024), 0)
    d = ImageDraw.Draw(p)
    for q in KEEP:
        d.polygon(q, fill=255)
    return (np.array(p) > 0) & (np.abs(a.astype(int) - background(a)).sum(2) > GREEN_TOL)


def ramp(sprite):
    """Five shades taken from this character's own legs."""
    a = sprite.astype(int)[165:]
    p = a[a[..., 3] > 127][:, :3]
    p = p[p.max(1) > 50]
    sat = p.max(1) - p.min(1)
    q = p[sat >= np.quantile(sat, .4)]
    q = q[np.argsort(q.max(1))]
    return [tuple(int(v) for v in np.median(c, 0)) for c in np.array_split(q, 5)]


def draw_leg(d, hip, ang, col, boot):
    h = (hip, HIP_Y)
    k = point(h, THIGH, ang[0])
    f = point(k, SHIN, ang[1])
    t = math.radians(ang[2])

    def rot(u, v):
        return f[0] + u * math.cos(t) - v * math.sin(t), f[1] + u * math.sin(t) + v * math.cos(t)

    for g, outline in ((11, True), (0, False)):
        c = INK if outline else col
        for p, q, s in ((h, k, 92), (k, f, 90)):
            d.line([p, q], fill=c, width=s + 2 * g)
            for z in (p, q):
                r = s / 2 + g
                d.ellipse([z[0] - r, z[1] - r, z[0] + r, z[1] + r], fill=c)
        d.polygon([rot(-52 - g, -8 - g), rot(40 + g, -8 - g), rot(92 + g, 22 - g), rot(92 + g, 62 + g), rot(-52 - g, 62 + g)], fill=INK if outline else boot)
    # armor hints: thigh strap, knee joint and pad, shin seam, boot sole
    m = point(h, 70, ang[0])
    u = math.radians(ang[0])
    d.line([(m[0] - 46 * math.cos(u), m[1] + 46 * math.sin(u)), (m[0] + 46 * math.cos(u), m[1] - 46 * math.sin(u))], fill=(70, 74, 88), width=22)
    d.ellipse([k[0] - 46, k[1] - 46, k[0] + 46, k[1] + 46], fill=(58, 62, 76))
    d.rounded_rectangle([k[0] - 26, k[1] - 40, k[0] + 50, k[1] + 36], 14, fill=tuple(min(255, int(v * 1.25)) for v in col), outline=INK, width=9)
    d.line([point(k, 62, ang[1]), point(k, 118, ang[1])], fill=dark(col, .6), width=14)
    d.line([rot(-48, -2), rot(40, -2)], fill=INK, width=10)
    d.line([rot(-50, 54), rot(90, 54)], fill=(60, 62, 70), width=14)


def sketch(name):
    w = char_dir(name) / "walk"
    w.mkdir(parents=True, exist_ok=True)
    a = base_raw(name)
    k = keep_mask(a)
    bg = tuple(int(v) for v in background(a))
    near_col = ramp(base_sprite(name))[3]
    far_col = dark(near_col)
    for n, (near, far) in POSES.items():
        im = Image.new("RGB", (1024, 1024), bg)
        labels = Image.new("L", (1024, 1024), 0)
        for hip, ang, col, v in ((HIP_FAR, far, far_col, 1), (HIP_NEAR, near, near_col, 2)):
            draw_leg(ImageDraw.Draw(im), hip, ang, col, dark(col, .8))
            t = Image.new("RGB", (1024, 1024), (0, 0, 0))
            draw_leg(ImageDraw.Draw(t), hip, ang, (255, 0, 0), (255, 0, 0))
            labels.paste(v, (0, 0), Image.fromarray(((np.array(t).sum(2) > 0) * 255).astype(np.uint8)))
        s, lab = np.array(im), np.array(labels)
        s[k] = a[k]
        lab[k] = 0
        mask = np.zeros((1024, 1024), np.uint8)
        mask[560:] = 255
        mask[k] = 0
        Image.fromarray(s).save(w / f"sketch_{n}.png")
        Image.fromarray(lab).save(w / f"lab_{n}.png")
        Image.fromarray(mask).convert("RGB").save(w / f"mask_{n}.png")
    ref = Image.new("RGB", (512, 512), bg)
    ref.paste(Image.fromarray(a[650:960, 270:475]).resize((338, 512), 0), (87, 0))
    ref.save(w / "legref.png")


# ---------------- checks ----------------

def labels_of(name, n):
    return np.array(Image.open(char_dir(name) / "walk" / f"lab_{n}.png").resize((256, 256), 0))


def loose(o):
    """Opaque pixels not connected to the biggest piece."""
    seen, big = np.zeros_like(o), 0
    for y, x in zip(*np.where(o)):
        if seen[y, x]:
            continue
        todo, count = [(y, x)], 0
        seen[y, x] = True
        while todo:
            p, q = todo.pop()
            count += 1
            for yy, xx in ((p + 1, q), (p - 1, q), (p, q + 1), (p, q - 1)):
                if 0 <= yy < o.shape[0] and 0 <= xx < o.shape[1] and o[yy, xx] and not seen[yy, xx]:
                    seen[yy, xx] = True
                    todo.append((yy, xx))
        big = max(big, count)
    return int(o.sum() - big)


def measure(sprite, lab):
    """Does the drawing match the sketch, leg by leg? Returns numbers plus ok, why and score."""
    a = sprite.astype(int)
    o = a[..., 3] > 127
    lum = a[..., :3].max(2)
    zone = np.zeros(o.shape, bool)
    zone[166:] = True
    sk, got = (lab > 0) & zone, o & zone
    r = {"match": round(float((sk & got).sum() / max(1, (sk | got).sum())), 2)}
    for v, nm in ((1, "far"), (2, "near")):
        q = (lab == v) & zone
        lit = o & q & (lum > 45)
        r[nm + "_fill"] = round(float((o & q).sum() / max(1, q.sum())), 2)
        r[nm + "_light"] = int(np.median(lum[lit])) if lit.sum() > 20 else 0
    q = o & (lab == 1) & zone
    r["far_black"] = round(float((lum[q] < 40).mean()), 2) if q.sum() else 1.0
    r["loose_px"] = loose(o)
    fill = min(r["far_fill"], r["near_fill"])
    gap = r["near_light"] - r["far_light"]
    # recolour() sets the final leg shades, so a small gap only lowers the score; a reversed one means the legs are swapped
    bad = [why for cond, why in ((r["match"] < .75, "shape differs from the sketch"), (fill < .8, "part of a leg is missing"),
                                 (gap < -10, "far leg brighter than the near leg"), (r["far_black"] > .55, "far leg nearly black"),
                                 (r["loose_px"] > 12, "loose pieces")) if cond]
    r.update(ok=not bad, why="; ".join(bad), score=round(r["match"] + fill + min(gap, 60) / 100, 3))
    return r


def parse_json(t):
    m = re.search(r"\{.*\}", t, re.S)
    try:
        return json.loads(m.group(0)) if m else {}
    except ValueError:
        return {}


def ask(im, question=QUESTION):
    im = im.convert("RGBA")
    bg = Image.new("RGBA", im.size, (150, 150, 160, 255))
    bg.alpha_composite(im)
    b = io.BytesIO()
    bg.convert("RGB").save(b, "PNG")
    content = [{"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()}}, {"type": "text", "text": question}]
    d = post(VISION + "/v1/chat/completions", {"messages": [{"role": "user", "content": content}], "max_tokens": 300, "temperature": 0.2,
                                               "chat_template_kwargs": {"enable_thinking": False}})
    return parse_json(d["choices"][0]["message"]["content"])


def rank(rows):
    rows.sort(key=lambda h: (not h["code"]["ok"], h["flags"] > 1, -h["code"]["score"]))
    for i, h in enumerate(rows):
        h["rank"] = i + 1
    return rows


# ---------------- actions ----------------

def act_new(name, source, text, tries):
    ref = base_sprite(source)[..., 3] > 127
    best = None
    proc = start_comfy()
    try:
        for i in range(tries):
            seed = 901 + i
            f = run_job(graph("base_" + name, seed, OUTFIT.format(text.rstrip(". ") + "."), [char_dir(source) / "base_raw.png"]),
                        char_dir(name) / "tries" / f"base_{seed}.png", seed)
            if f is None:
                continue
            o = np.array(Image.open(f).convert("RGBA"))[..., 3] > 127
            m = float((o & ref).sum() / (o | ref).sum())
            say("base", seed, f"outline match {m:.2f}")
            if best is None or m > best[0]:
                best = (m, f)
    finally:
        kill(proc)
    if best is None or best[0] < .93:
        raise SystemExit("no try kept the template's body shape; nothing saved as the base")
    shutil.copy(best[1], char_dir(name) / "base.png")
    shutil.copy(best[1].with_name(best[1].stem + "_raw.png"), char_dir(name) / "base_raw.png")
    say("saved base", char_dir(name) / "base.png")


def act_walk(name, tries, rounds):
    w = char_dir(name) / "walk"
    sketch(name)
    hist, seed, proc = [], 1000, None
    try:
        proc = start_comfy()
        for rd in range(rounds):
            todo = [n for n in POSES if not any(h["pose"] == n and h["code"]["ok"] for h in hist)]
            for n in todo:
                for _ in range(tries):
                    seed += 1
                    f = run_job(graph(f"{name}_{n}", seed, PROMPT, [w / f"sketch_{n}.png", w / "legref.png"], w / f"mask_{n}.png"),
                                w / "tries" / f"{n}_{seed}.png", seed)
                    if f:
                        code = measure(np.array(Image.open(f).convert("RGBA")), labels_of(name, n))
                        hist.append({"pose": n, "seed": seed, "file": str(f), "code": code})
                        say("round", rd + 1, n, seed, "ok" if code["ok"] else code["why"])
        kill(proc)
        proc = None
        proc = start_vision()
        for n in POSES:
            rows = [h for h in hist if h["pose"] == n]
            for h in rows:
                im = Image.open(h["file"]).convert("RGBA").crop((40, 125, 216, 250))
                h["bonsai"] = ask(im.resize((im.width * 3, im.height * 3), 0))
                h["flags"] = sum(str(h["bonsai"].get(k, "")).lower() != "yes" for k in ASKED)
            rank(rows)
    finally:
        if proc:
            kill(proc)
    save_json(w / "result.json", hist)
    page(name, hist)
    act_join(name, {})
    failed = [n for n in POSES if not any(h["pose"] == n and h["code"]["ok"] for h in hist)]
    print("SUMMARY " + json.dumps({"images": len(hist), "passed": sum(h["code"]["ok"] for h in hist), "minutes": round((time.time() - T0) / 60, 1),
                                   "failed_poses": failed, "choices": str(w / "choices.png"), "gif": str(w / "walk.gif")}))
    return 1 if failed else 0


def page(name, hist):
    s = 300
    w = char_dir(name) / "walk"
    im = Image.new("RGB", (s * 4, s * 4), (111, 122, 106))
    d = ImageDraw.Draw(im)
    for r, n in enumerate(POSES):
        im.paste(Image.open(w / f"sketch_{n}.png").resize((s, s)), (0, r * s))
        for h in hist:
            if h["pose"] == n and h["rank"] <= 3:
                t = Image.open(h["file"]).convert("RGBA").resize((s, s), 0)
                im.paste(t, (h["rank"] * s, r * s), t)
                d.text((h["rank"] * s + 6, r * s + 6), f"{n}={h['seed']} {'ok' if h['code']['ok'] else 'FAIL'}" + (f" flags {h['flags']}" if h["flags"] else ""), fill=(255, 255, 255))
    im.save(w / "choices.png")


def restore_accents(sprite, raw, keep):
    """Bring back small bright details (a visor) that the 32-colour limit dropped."""
    cell = np.median(raw.reshape(256, 4, 256, 4, 3), axis=(1, 3)).astype(int)
    fix = (np.abs(cell - sprite[..., :3].astype(int)).sum(2) > 90) & keep & (cell.max(2) - cell.min(2) > 70) & (cell.max(2) > 120)
    fix &= np.abs(cell - background(raw)).sum(2) >= 120
    fix[100:] = False
    out = sprite.copy()
    out[fix, :3] = cell[fix]
    return out


def recolour(rgba, lab, keep, shades):
    """Same leg shades in every frame: rank each leg's brightness, then use the character's own shades (half for the far leg)."""
    for _ in range(14):
        for ax, d in ((0, 1), (0, -1), (1, 1), (1, -1)):
            lab = np.where(lab == 0, np.roll(lab, d, ax), lab)
    rgb = rgba[..., :3].astype(int)
    lum, sat = rgb.max(2), rgb.max(2) - rgb.min(2)
    op = rgba[..., 3] > 127
    coloured = np.mean([max(c) - min(c) for c in shades]) > 60
    new = rgb.copy()
    for v, k in ((2, 1.0), (1, .5)):
        m = op & (lab == v) & ~keep
        ink = m & (lum < 40)
        grey = m & ~ink & (sat < 30) & coloured
        m &= ~ink & ~grey
        if m.any():
            new[m] = (np.array(shades) * k).astype(int)[np.searchsorted(np.quantile(lum[m], [.12, .35, .65, .9]), lum[m])]
        new[grey] = (np.array([(52, 55, 66), (78, 82, 95), (112, 116, 128)]) * k).astype(int)[np.digitize(lum[grey], [70, 110])]
        new[ink] = INK
    out = np.zeros_like(rgba)
    out[op] = np.dstack([new, np.full(op.shape, 255)]).astype(np.uint8)[op]
    return out, lab


def ground_feet(f, planted, row=SHIN_ROW, limit=8):
    """Put the weight-bearing foot exactly on GROUND by removing or repeating rows at the shin; nothing else moves."""
    ys = np.where((f[..., 3] > 0) & planted)[0]
    e = int(ys.max()) - GROUND if len(ys) else 0
    if abs(e) > limit:
        raise SystemExit(f"foot is {e} rows off the ground line; the pose does not fit the template")
    if e > 0:
        f = np.concatenate([f[:row], f[row + e:], np.zeros_like(f[:e])])
    elif e < 0:
        f = np.concatenate([f[:row], np.repeat(f[row:row + 1], -e, 0), f[row:]])[:f.shape[0]]
    f = f.copy()
    f[GROUND + 1:] = 0
    return f


def act_join(name, picks):
    w = char_dir(name) / "walk"
    hist = json.loads((w / "result.json").read_text(encoding="utf-8"))
    for n, seed in picks.items():
        if not any(h["pose"] == n and h["seed"] == seed for h in hist):
            raise SystemExit(f"no image {n}={seed}")
    raw = base_raw(name)
    sprite = base_sprite(name)
    keep = np.array(Image.fromarray(keep_mask(raw)).resize((256, 256), 0)) & (sprite[..., 3] > 127)
    sprite = restore_accents(sprite, raw, keep)
    shades = ramp(sprite)
    frames, used, low = [], {}, drops()
    for n in POSES:
        rows = [h for h in hist if h["pose"] == n]
        h = next((h for h in rows if h["seed"] == picks.get(n)), None) or min(rows, key=lambda h: h["rank"])
        used[n] = h["seed"]
        f, lab = recolour(np.array(Image.open(h["file"]).convert("RGBA")), labels_of(name, n), keep, shades)
        f[:140][~keep[:140]] = 0
        f[keep] = sprite[keep]
        f[keep, 3] = 255
        f = ground_feet(np.roll(f, low[n], 0), np.roll(lab == PLANT[n], low[n], 0))
        Image.fromarray(f).save(w / f"{n}.png")
        frames.append(f)
    step = stride()
    save_json(w / "walk.json", {"frames": list(POSES), "seeds": used, "fps": FPS, "pixels_per_frame": round(step, 2),
                                "pixels_per_second": round(step * FPS, 1), "ground_row": GROUND, "size": 256})
    strip = Image.new("RGB", (1024, 256), (111, 122, 106))
    gif = []
    for i in range(16):
        im = Image.fromarray(frames[i % 4])
        bg = Image.new("RGB", (800, 256), (111, 122, 106))
        ImageDraw.Draw(bg).line([(0, GROUND + 1), (800, GROUND + 1)], fill=(80, 90, 76))
        for x in range(0, 800, 40):
            ImageDraw.Draw(bg).line([(x, GROUND + 1), (x, GROUND + 6)], fill=(60, 70, 58))
        bg.paste(im, (round(i * step) - 40, 0), im)
        gif.append(bg)
        if i < 4:
            strip.paste(im, (i * 256, 0), im)
    strip.save(w / "strip.png")
    gif[0].save(w / "walk.gif", save_all=True, append_images=gif[1:], duration=round(1000 / FPS), loop=0)
    say("joined", used)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="action", required=True)
    for a in ("new", "walk", "join", "sketch"):
        sp = sub.add_parser(a)
        sp.add_argument("name")
        if a == "new":
            sp.add_argument("--from", dest="source", required=True)
            sp.add_argument("--text", required=True)
        if a in ("new", "walk"):
            sp.add_argument("--tries", type=int, default=6)
        if a == "walk":
            sp.add_argument("--rounds", type=int, default=2)
        if a == "join":
            sp.add_argument("picks", nargs="*")
    o = ap.parse_args()
    if o.action == "new":
        act_new(o.name, o.source, o.text, o.tries)
    elif o.action == "walk":
        return act_walk(o.name, o.tries, o.rounds)
    elif o.action == "join":
        act_join(o.name, {k: int(v) for k, v in (p.split("=") for p in o.picks)})
    else:
        sketch(o.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
