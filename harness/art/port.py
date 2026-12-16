"""Port a finished skin into a game package as sprite sheets (hx art port; no GPU).

  python port.py <skin folder> <package dir> <name> [--scale 0.5] [--fps 8] [--layers]

Reads <skin>/sprites/<subject>/<anim>_<frame>_<facing>.png (256 px, from skin.py), crops every frame to
one shared box (the union of what is drawn), scales it, and writes one sheet per animation to
<package>/art/sprites/<name>_<anim>.png: a column per frame, a row per facing in DIRS order. Prints the
template's `sprite` block (DataSchema "sprite_set") as JSON on the last line. The anchor (ax, ay) is the
point that stands on the unit's position: the middle of the original frame, at the lowest drawn row of
the idle frames.

--layers ports the layered render instead (skin3d.py layers: <subject>.body and one folder per part
painted by itself). The body goes to <name>_<anim>.png and each part to <name>_<slot>_<anim>.png, all
cropped to one box so they stack pixel for pixel; the block gains "layers": [{"slot", "anims"}].
A part's slot is its game meaning (the gun is the "weapon"). Paste a weapon layer into a weapon
template's `sprite_layer` to make every unit carrying that weapon show it.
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
SLOT_OF = {"gun": "weapon"}

Frames = dict[str, dict[str, dict[int, Image.Image]]]


def load(folder: Path) -> Frames | str:
    frames: Frames = {}
    for f in folder.glob("*.png"):
        m = NAME.fullmatch(f.name)
        if not m or m["anim"] not in ANIMS or m["dir"] not in DIRS:
            continue
        frames.setdefault(m["anim"], {}).setdefault(m["dir"], {})[int(m["frame"])] = Image.open(f).convert("RGBA")
    if "idle" not in frames:
        return f"{folder.name}: no idle frames"
    for anim, by_dir in frames.items():
        if set(by_dir) != set(DIRS):
            return f"{folder.name} {anim}: needs all eight facings, has {sorted(by_dir)}"
        for d, by_n in by_dir.items():
            if set(by_n) != set(range(len(by_n))):
                return f"{folder.name} {anim} {d}: frames are not numbered 0..n-1"
    return frames


def bounds(sets: list[Frames], body: Frames) -> tuple[tuple[int, int, int, int] | None, int]:
    """The union box of every drawn pixel in every set, and the feet: the lowest drawn row of the body's idle frames."""
    box, foot = None, 0
    for frames in sets:
        for anim, by_dir in frames.items():
            for by_n in by_dir.values():
                for im in by_n.values():
                    b = im.getbbox()
                    if b is None:
                        continue
                    box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
                    if anim == "idle" and frames is body:
                        foot = max(foot, b[3])
    return box, foot


def sheets(frames: Frames, box, w: int, h: int, out: Path, name: str) -> dict[str, str]:
    anims = {}
    for anim in ANIMS:
        if anim not in frames:
            continue
        n = len(frames[anim]["east"])
        sheet = Image.new("RGBA", (w * n, h * len(DIRS)), (0, 0, 0, 0))
        for row, d in enumerate(DIRS):
            for i in range(n):
                sheet.paste(frames[anim][d][i].crop(box).resize((w, h), Image.LANCZOS), (i * w, row * h))
        sheet.save(out / f"{name}_{anim}.png", optimize=True)
        anims[anim] = f"sprite_{name}_{anim}"
    return anims


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("skin")
    ap.add_argument("package")
    ap.add_argument("name")
    ap.add_argument("--scale", type=float, default=0.5)
    ap.add_argument("--fps", type=int, default=8)
    ap.add_argument("--layers", action="store_true")
    a = ap.parse_args()
    dirs = [d for d in (Path(a.skin) / "sprites").iterdir() if d.is_dir()]
    mains = [d for d in dirs if "." not in d.name]
    if len(mains) != 1:
        print(f"expected one subject folder under {a.skin}/sprites, found {len(mains)}")
        return 1
    subject = mains[0].name
    parts: dict[str, Path] = {}
    if a.layers:
        body_dir = Path(a.skin) / "sprites" / f"{subject}.body"
        if not body_dir.is_dir():
            print(f"no layered render: run hx art layers {Path(a.skin).name} first")
            return 1
        parts = {d.name.split(".", 1)[1]: d for d in dirs if d.name.startswith(subject + ".") and d.name != body_dir.name}
    else:
        body_dir = mains[0]
    body = load(body_dir)
    if isinstance(body, str):
        print(body)
        return 1
    loaded: dict[str, Frames] = {}
    for part, d in sorted(parts.items()):
        f = load(d)
        if isinstance(f, str):
            print(f)
            return 1
        loaded[part] = f
    size = next(iter(body["idle"]["east"].values())).size
    box, foot = bounds([body] + list(loaded.values()), body)
    if box is None:
        print("nothing drawn")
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
    block = {"anims": sheets(body, box, w, h, out, a.name), "w": w, "h": h, "fps": a.fps,
             "ax": round((size[0] / 2 - box[0]) * a.scale), "ay": round((foot - box[1]) * a.scale)}
    if loaded:
        block["layers"] = []
        for part, frames in loaded.items():
            slot = SLOT_OF.get(part, part)
            block["layers"].append({"slot": slot, "anims": sheets(frames, box, w, h, out, f"{a.name}_{slot}")})
    print(json.dumps(block))
    return 0


if __name__ == "__main__":
    sys.exit(main())
