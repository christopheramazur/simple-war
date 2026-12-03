"""Turns claude3d.py renders into 256 px sprites (one palette per subject, hard edges), sheets and GIFs: claude3d_post.py OUT [--test]"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

FACINGS = ["south", "southeast", "east", "northeast", "north", "northwest", "west", "southwest"]
FRAMES, FPS = {"idle": 4, "move": 8, "attack": 6}, {"idle": 4, "move": 10, "attack": 8}
CELL, COLORS, BG = 256, 48, (111, 122, 106)


def small(f):
    """3 render pixels to 1: a pixel is kept when at least 4 of 9 are solid; its colour is the mean of the solid ones."""
    a = np.asarray(Image.open(f).convert("RGBA")).astype(float).reshape(CELL, 3, CELL, 3, 4).transpose(0, 2, 1, 3, 4).reshape(CELL, CELL, 9, 4)
    w = a[..., 3:] / 255
    n = w.sum(2)
    rgb = (a[..., :3] * w).sum(2) / np.maximum(n, .01)
    return rgb.astype(np.uint8), n[..., 0] >= 4


def on_bg(im, bg=BG):
    b = Image.new("RGBA", im.size, bg + (255,))
    b.alpha_composite(im)
    return b.convert("RGB")


def main():
    out, test = Path(sys.argv[1]), "--test" in sys.argv
    names = [a for a in sys.argv[2:] if not a.startswith("--")]
    for d in sorted((out / "raw").iterdir()):
        if names and d.name not in names:
            continue
        files = sorted(d.glob("*.png"))
        px = {f.stem: small(f) for f in files}
        pool = np.concatenate([rgb[m] for rgb, m in px.values()])
        # rare colours (eyes, team marks, muzzle flash) count more than their area
        u, c = np.unique(pool // 8, axis=0, return_counts=True)
        pool = np.repeat(u * 8 + 4, np.ceil(c ** .4 ).astype(int), axis=0).astype(np.uint8)
        pal = Image.fromarray(pool[None]).quantize(COLORS, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        sp = {}
        (out / "sprites" / d.name).mkdir(parents=True, exist_ok=True)
        for k, (rgb, m) in px.items():
            q = np.asarray(Image.fromarray(rgb).quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB"))
            sp[k] = Image.fromarray(np.dstack([q, np.where(m, 255, 0).astype(np.uint8)]), "RGBA")
            sp[k].save(out / "sprites" / d.name / f"{k}.png")
        if test:
            page = Image.new("RGB", (CELL * 4, CELL * 3), BG)
            for i, k in enumerate(sorted(sp)):
                page.paste(on_bg(sp[k]), (CELL * (i % 4), CELL * (i // 4)))
            page.save(out / f"test_{d.name}.png")
            continue
        for anim, n in FRAMES.items():
            sheet = Image.new("RGBA", (CELL * n, CELL * 8))
            for r, fc in enumerate(FACINGS):
                for i in range(n):
                    sheet.paste(sp[f"{anim}_{i}_{fc}"], (CELL * i, CELL * r))
            sheet.save(out / f"{d.name}_{anim}_sheet.png")
            grid = []
            for i in range(n):
                g = Image.new("RGB", (CELL * 4, CELL * 2), BG)
                for k, fc in enumerate(FACINGS):
                    g.paste(on_bg(sp[f"{anim}_{i}_{fc}"]), (CELL * (k % 4), CELL * (k // 4)))
                grid.append(g)
            grid[0].save(out / f"{d.name}_{anim}.gif", save_all=True, append_images=grid[1:], duration=1000 // FPS[anim], loop=0)
        turn = [on_bg(sp[f"idle_0_{fc}"]) for fc in FACINGS]
        turn[0].save(out / f"{d.name}_turn.gif", save_all=True, append_images=turn[1:], duration=250, loop=0)


main()
