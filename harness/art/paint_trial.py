"""Trial (sw-9cdl): Klein paints over the claude3d soldier walk. `run` draws (needs the GPU, see hx art), `post` cuts, measures and joins.

A alone: each frame by itself, same seed.  B key: the same plus the first painted frame as a half-size reference.
C sheet: four frames in one picture, the second sheet sees the first.  D light: starts from the 3D picture, only part of the noise, plus the key.
"""

import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent))
import walk  # noqa: E402

SRC, OUT = Path("D:/ai-art/claude3d/raw/human"), Path("D:/ai-art/paint_trial")
CROP, GREEN, SEED, N = (104, 100, 704, 700), (52, 222, 64), 7, 8
LOOK = ("A battle-worn sci-fi infantry soldier: olive camouflage cloth with folds and seams, dark green scratched armor plates with edge highlights, "
        "a helmet with a blue visor, tan pouches with straps and buckles, a detailed black rifle, worn brown leather boots with laces, "
        "a backpack with a radio. Detailed hand-drawn pixel art, rich shading, crisp dark outline. ")
KEEP = ("Keep exactly the pose, leg positions, outline, direction, position and size of image 1. Flat solid bright green background, no shadow, no ground.")
A = "Edit image 1: it is a simple 3D model of a soldier. Paint over it as finished art. " + LOOK + KEEP
B = "Edit image 1: it is a simple 3D model of a soldier. Paint over it as the finished soldier from image 2: same design, colors and details. " + LOOK + KEEP
C = "Edit image 1: it shows four simple 3D models of the same soldier walking. Paint over all four as finished art of one identical soldier. " + LOOK + KEEP
C2 = "Edit image 1: it shows four simple 3D models of the same soldier walking. Paint over all four as the soldier from image 2. " + LOOK + KEEP


def source(i, size=1024):
    im = Image.open(SRC / f"move_{i}_east.png").convert("RGBA").crop(CROP).resize((size, size), Image.LANCZOS)
    bg = Image.new("RGBA", im.size, GREEN + (255,))
    bg.alpha_composite(im)
    return bg.convert("RGB"), np.asarray(im)[..., 3] > 127


def light(g, keep):
    """Start from image 1 and skip the first steps, so its shapes and shading stay."""
    g["sc"]["inputs"]["steps"] = 8
    g["ss"] = {"class_type": "SplitSigmas", "inputs": {"sigmas": ["sc", 0], "step": keep}}
    g["sa"]["inputs"]["sigmas"] = ["ss", 1]
    g["sa"]["inputs"]["latent_image"] = ["e0", 0]
    return g


def run():
    inp = OUT / "in"
    inp.mkdir(parents=True, exist_ok=True)
    for i in range(N):
        source(i)[0].save(inp / f"{i}.png")
    for k in (0, 1):
        s = Image.new("RGB", (1024, 1024), GREEN)
        for j in range(4):
            s.paste(source(k * 4 + j, 512)[0], (512 * (j % 2), 512 * (j // 2)))
        s.save(inp / f"sheet{k}.png")
    proc, t0, times = walk.start_comfy(), time.time(), {}

    def job(name, prompt, refs, tweak=None):
        g = walk.graph("pt_" + name, SEED, prompt, refs)
        t = time.time()
        ok = walk.run_job(tweak(g) if tweak else g, OUT / f"{name}.png", SEED, 480)
        times[name] = round(time.time() - t, 1)
        print(name, "ok" if ok else "FAILED", times[name], flush=True)
        return ok

    try:
        for i in range(N):
            if not job(f"A{i}", A, [inp / f"{i}.png"]) and i == 0:
                return
        key = inp / "key.png"
        Image.open(OUT / "A0_raw.png").convert("RGB").resize((512, 512), Image.LANCZOS).save(key)
        for i in range(N):
            job(f"B{i}", B, [inp / f"{i}.png", key])
        if job("C0", C, [inp / "sheet0.png"]):
            job("C1", C2, [inp / "sheet1.png", OUT / "C0_raw.png"])
        for keep in (3, 5):
            for i in range(N):
                job(f"D{keep}_{i}", B, [inp / f"{i}.png", key], lambda g, k=keep: light(g, k))
    finally:
        walk.kill(proc)
        walk.save_json(OUT / "times.json", {"total": time.time() - t0, **times})


def post():
    def raw(m, i):
        if m == "src":
            return source(i)[0]
        if m == "C":
            return Image.open(OUT / f"C{i // 4}_raw.png").convert("RGB").crop((512 * (i % 2), 512 * (i % 4 // 2), 512 * (i % 2) + 512, 512 * (i % 4 // 2) + 512)).resize((1024, 1024), Image.LANCZOS)
        return Image.open(OUT / f"{m}{i}_raw.png").convert("RGB")

    def halves(a):
        return a.reshape(256, 4, 256, 4, -1).mean((1, 3))

    rows, anims = [], {}
    for m in ("src", "A", "B", "C", "D3_", "D5_"):
        frames, ious = [], []
        for i in range(N):
            a = np.asarray(raw(m, i)).astype(float)
            own = source(i)[1]
            bg = np.median(np.concatenate([a[:40].reshape(-1, 3), a[-30:].reshape(-1, 3)]), 0)
            solid = np.abs(a - bg).max(2) > 70
            ious.append((solid & own).sum() / (solid | own).sum())
            keep = own & ~((a[..., 1] - np.maximum(a[..., 0], a[..., 2])) > 60)  # leftover green inside the outline
            w = halves(keep[..., None].astype(float))
            rgb = halves(a * keep[..., None]) / np.maximum(w, .01)
            frames.append((rgb, halves(own[..., None].astype(float))[..., 0] > .5, w[..., 0] < .25))
        pool = np.concatenate([f[0][f[1] & ~f[2]] for f in frames]).astype(np.uint8)
        pal = Image.fromarray(pool[None]).quantize(40, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        out = []
        holes = []
        for k, (rgb, mask, bad) in enumerate(frames):
            holes.append(float((bad & mask).sum() / mask.sum()))
            q = np.asarray(Image.fromarray(rgb.astype(np.uint8)).quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB")).copy()
            q[bad & mask] = (20, 16, 20)
            im = Image.fromarray(np.dstack([q, np.where(mask, 255, 0).astype(np.uint8)]), "RGBA")
            (OUT / "final").mkdir(exist_ok=True)
            im.save(OUT / "final" / f"{m}{k}.png")
            out.append(im)
        anims[m] = out

        def up(i):
            """Upper body moved so the head-top (from the 3D mask) lines up: measures detail that changes when only bobbing should."""
            mask = np.asarray(out[i])[..., 3] > 0
            col = np.where(mask[:, 100:150].any(1))[0].min()
            return np.roll(np.asarray(out[i].convert("RGB")).astype(float), 40 - col, 0)[42:110, 90:150]
        fl = float(np.mean([np.abs(up(i) - up((i + 1) % N)).mean() for i in range(N)]))
        detail = float(np.mean([np.abs(np.diff(np.asarray(f.convert("L")).astype(float), axis=1))[np.asarray(f)[:, 1:, 3] > 0].mean() for f in out]))
        rows.append((m, round(fl, 2), round(float(np.mean(ious)), 3), round(min(ious), 3), round(float(np.mean(holes)), 4), round(detail, 1)))
    print("mode flicker iou_mean iou_min holes detail")
    for r in rows:
        print(*r)
    bg = (111, 122, 106)
    page = Image.new("RGB", (200 * N, 215 * len(anims)), bg)
    gifs = []
    for r, (m, fr) in enumerate(anims.items()):
        ImageDraw.Draw(page).text((4, 215 * r + 2), m, fill="white")
        for i, f in enumerate(fr):
            c = f.crop((40, 10, 240, 250)).resize((167, 200), 0) if False else f.crop((28, 8, 228, 208))
            c = f.crop((28, 28, 228, 256)).resize((200, 228), 0).crop((0, 0, 200, 215)) if False else f.resize((200, 200), 0)
            page.paste(c, (200 * i, 215 * r + 14), c)
    page.save(OUT / "frames.png")
    for i in range(N):
        g = Image.new("RGB", (256 * 3, 270 * 2), bg)
        for k, (m, fr) in enumerate(anims.items()):
            g.paste(fr[i], (256 * (k % 3), 270 * (k // 3) + 14), fr[i])
            ImageDraw.Draw(g).text((256 * (k % 3) + 6, 270 * (k // 3) + 2), {"src": "Claude 3D", "A": "A: alone", "B": "B: with key picture", "C": "C: four per sheet", "D3_": "D: light paint", "D5_": "E: lightest paint"}[m], fill="white")
        gifs.append(g)
    gifs[0].save(OUT / "compare.gif", save_all=True, append_images=gifs[1:], duration=100, loop=0)
    for i in (0, 2):
        z = Image.new("RGB", (256 * 6, 256), bg)
        for k, fr in enumerate(anims.values()):
            z.paste(fr[i], (256 * k, 0), fr[i])
        z.resize((256 * 6, 256), 0).save(OUT / f"zoom{i}.png")


{"run": run, "post": post}[sys.argv[1]]()
