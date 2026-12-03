"""Trial (sw-him9): compares the wrapped soldier with plain 3D and with painting every frame (paint_trial A): flicker, detail, GIF, still sheet."""

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

T = Path("D:/ai-art/skin_trial")
FACE, N, BG = ("south", "east", "northeast"), 8, (111, 122, 106)
MODES = {"Claude 3D": "src", "Painted every frame": "A", **{f"Wrapped: {s}": s for s in sys.argv[1:] or ("SM", "I7", "L7")}}


def small(f):
    a = np.asarray(Image.open(f).convert("RGBA")).astype(float).reshape(256, 3, 256, 3, 4).transpose(0, 2, 1, 3, 4).reshape(256, 256, 9, 4)
    w = a[..., 3:] / 255
    n = w.sum(2)
    return ((a[..., :3] * w).sum(2) / np.maximum(n, .01)), n[..., 0] >= 4


def frames(m, fc):
    if m == "A":
        return [Image.open(f"D:/ai-art/paint_trial/final/A{i}.png") for i in range(N)] if fc == "east" else []
    raw = Path("D:/ai-art/claude3d/raw/human") if m == "src" else T / f"r_{m}/raw/human"
    px = [small(raw / f"move_{i}_{fc}.png") for i in range(N)]
    u, c = np.unique(np.concatenate([r[k] for r, k in px]).astype(np.uint8) // 8, axis=0, return_counts=True)
    pal = Image.fromarray(np.repeat(u * 8 + 4, np.ceil(c ** .5).astype(int), axis=0).astype(np.uint8)[None]).quantize(48, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    out = []
    for r, k in px:
        q = np.asarray(Image.fromarray(r.astype(np.uint8)).quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB"))
        out.append(Image.fromarray(np.dstack([q, np.where(k, 255, 0).astype(np.uint8)])))
    return out


def measure(fr):
    def up(f):
        mask = np.asarray(f)[..., 3] > 0
        col = np.where(mask[:, 100:150].any(1))[0].min()
        return np.roll(np.asarray(f.convert("RGB")).astype(float), 40 - col, 0)[42:110, 90:150]
    fl = np.mean([np.abs(up(fr[i]) - up(fr[(i + 1) % N])).mean() for i in range(N)])
    de = np.mean([np.abs(np.diff(np.asarray(f.convert("L")).astype(float), axis=1))[np.asarray(f)[:, 1:, 3] > 0].mean() for f in fr])
    return round(float(fl), 1), round(float(de), 1)


S = {}
for nm, m in MODES.items():
    S[nm] = [frames(m, fc) for fc in FACE]
    print(nm, "flicker, detail (east):", *measure(S[nm][1]))
W, gifs = len(MODES) * 256, []
for i in range(N):
    g = Image.new("RGB", (W, 780), BG)
    for c, (nm, rows) in enumerate(S.items()):
        ImageDraw.Draw(g).text((256 * c + 8, 4), nm, fill="white")
        for r, fr in enumerate(rows):
            if fr:
                g.paste(fr[i], (256 * c, 14 + 256 * r), fr[i])
    gifs.append(g)
gifs[0].save(T / "compare.gif", save_all=True, append_images=gifs[1:], duration=100, loop=0)
gifs[0].save(T / "compare0.png")
z = Image.new("RGB", (W * 2 - 0, 2 * 400), BG)
for r, i in enumerate((1, 4)):
    for c, rows in enumerate(S.values()):
        f = rows[1][i].crop((64, 20, 192, 220)).resize((512, 800), 0).resize((256, 400))
        f2 = rows[1][i].crop((50, 30, 178, 130)).resize((512, 400), 0)
        z.paste(f2, (512 * c, 400 * r), f2)
z.save(T / "zoom.png")
