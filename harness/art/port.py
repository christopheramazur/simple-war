"""Port a finished skin into a game package as sprite sheets (hx art port; no GPU).

  python port.py <skin folder> <package dir> <name> [--scale 0.5] [--fps 8]

Reads <skin>/sprites/<subject>/<anim>_<frame>_<facing>.png (256 px, from skin.py), crops every frame to
one shared box (the union of what is drawn), scales it, and writes one sheet per animation to
<package>/art/sprites/<name>_<anim>.png: a column per frame, a row per facing in DIRS order. Prints the
template's `sprite` block (DataSchema "sprite_set") as JSON on the last line. The anchor (ax, ay) is the
point that stands on the unit's position: the middle of the original frame, at the lowest drawn row of
the idle frames.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from PIL import Image

# Rows by screen angle (y down): 0 = east, then clockwise in 45 degree steps. ArtSprite.DIRS matches.
DIRS = ["east", "southeast", "south", "southwest", "west", "northwest", "north", "northeast"]
ANIMS = ["idle", "move", "attack"]
NAME = re.compile(r"(?P<anim>[a-z]+)_(?P<frame>\d+)_(?P<dir>[a-z]+)\.png")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("skin")
    ap.add_argument("package")
    ap.add_argument("name")
    ap.add_argument("--scale", type=float, default=0.5)
    ap.add_argument("--fps", type=int, default=8)
    a = ap.parse_args()
    roots = [d for d in (Path(a.skin) / "sprites").iterdir() if d.is_dir()]
    if len(roots) != 1:
        print(f"expected one subject folder under {a.skin}/sprites, found {len(roots)}")
        return 1
    frames: dict[str, dict[str, dict[int, Image.Image]]] = {}
    for f in roots[0].glob("*.png"):
        m = NAME.fullmatch(f.name)
        if not m or m["anim"] not in ANIMS or m["dir"] not in DIRS:
            continue
        im = Image.open(f).convert("RGBA")
        frames.setdefault(m["anim"], {}).setdefault(m["dir"], {})[int(m["frame"])] = im
    if "idle" not in frames:
        print("no idle frames")
        return 1
    size = next(iter(frames["idle"]["east"].values())).size
    box = None
    foot = 0
    for anim, by_dir in frames.items():
        for d, by_n in by_dir.items():
            if set(by_n) != set(range(len(by_n))):
                print(f"{anim} {d}: frames are not numbered 0..n-1")
                return 1
            for im in by_n.values():
                b = im.getbbox()
                if b is None:
                    continue
                box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
                if anim == "idle":
                    foot = max(foot, b[3])
    for anim, by_dir in frames.items():
        if set(by_dir) != set(DIRS):
            print(f"{anim}: needs all eight facings, has {sorted(by_dir)}")
            return 1
    pad = 2
    box = (max(box[0] - pad, 0), max(box[1] - pad, 0), min(box[2] + pad, size[0]), min(box[3] + pad, size[1]))
    w = max(1, round((box[2] - box[0]) * a.scale))
    h = max(1, round((box[3] - box[1]) * a.scale))
    out = Path(a.package) / "art" / "sprites"
    out.mkdir(parents=True, exist_ok=True)
    # Package art is read raw (PackageLoader), never imported by Godot.
    ignore = Path(a.package) / "art" / ".gdignore"
    if not ignore.exists():
        ignore.write_bytes(b"")
    anims = {}
    for anim in ANIMS:
        if anim not in frames:
            continue
        n = len(frames[anim]["east"])
        sheet = Image.new("RGBA", (w * n, h * len(DIRS)), (0, 0, 0, 0))
        for row, d in enumerate(DIRS):
            for i in range(n):
                cut = frames[anim][d][i].crop(box).resize((w, h), Image.LANCZOS)
                sheet.paste(cut, (i * w, row * h))
        aid = f"sprite_{a.name}_{anim}"
        sheet.save(out / f"{a.name}_{anim}.png", optimize=True)
        anims[anim] = aid
    block = {"anims": anims, "w": w, "h": h, "fps": a.fps,
             "ax": round((size[0] / 2 - box[0]) * a.scale), "ay": round((foot - box[1]) * a.scale)}
    print(json.dumps(block))
    return 0


if __name__ == "__main__":
    sys.exit(main())
