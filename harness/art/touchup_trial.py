"""Planted flaws in finished paintings: can Bonsai (three questions, and a comparison) and the numbers find them?

Run on ComfyUI's Python with the normal Bonsai server stopped: touchup_trial.py OUT.json   (skins: the <subject>-first folders)
"""

import json
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).parent))
import touchup as t  # noqa: E402
import walk  # noqa: E402

CASES = {"human": ["helmet", "legs", "backpack", "chest"], "tank": ["turret", "hull", "hatches"], "quadruped_beast": ["head", "body", "legs"]}
NAMES = {"specks": "bright_spots_of_a_wrong_color", "smear": "dark_smear", "hole": "bright_green_hole",
         "wrongcolor": "large_area_of_a_wrong_color", "blur": "blurry_compared_with_its_surroundings"}
LIST = json.dumps(dict.fromkeys(NAMES.values(), ""))
Q1 = ("This is a close-up of the {what} of {noun}, painted as: {text}. List real painting flaws (specks of wrong color, smears, holes, blur, "
      "wrong-colored areas). Intended scratches, dirt and patterns are not flaws. One-line JSON: {{\"flaws\":[\"...\"]}} with an empty list if it is fine.")
Q2 = ("This is a close-up of the {what} of {noun}, meant to be: {text}. The artist says it is finished. "
      "Answer one-line JSON with \"yes\" or \"no\" for each: {list}")
Q3 = ("Picture 1 is a close-up of the {what} of {noun}, meant to be: {text}. Picture 2 is the same place in the plain 3D model, which shows the correct "
      "shapes and main colors. Detail, scratches and patterns in picture 1 are fine. Answer one-line JSON with \"yes\" or \"no\" for each, about picture 1: {list}")


def plant(a, mask, kind, rng):
    o = a.astype(float).copy()
    ys, xs = np.where(ndimage.binary_erosion(mask, iterations=6))
    size = np.sqrt(mask.sum())
    yy, xx = np.mgrid[:1024, :1024]

    def spot():
        i = rng.integers(len(ys))
        return ys[i], xs[i]

    def disc(r):
        y, x = spot()
        return ((yy - y) ** 2 + (xx - x) ** 2 < r * r) & mask
    if kind == "specks":
        for _ in range(8):
            o[disc(max(3, size * .03))] = (235, 60, 200)
    elif kind == "smear":
        y, x = spot()
        s = ((yy - y) ** 2 / (size * .08) ** 2 + (xx - x) ** 2 / (size * .4) ** 2 < 1) & mask
        w = ndimage.gaussian_filter(s.astype(float), 3)[..., None]
        o = o * (1 - w) + w * np.array([18, 14, 16])
    elif kind == "hole":
        o[disc(max(6, size * .14))] = (52, 222, 64)
    elif kind == "wrongcolor":
        s = (xx < np.median(xs)) & mask
        o[s] = o[s].mean(1, keepdims=True) * np.array([.5, .7, 1.7])
    elif kind == "blur":
        o[mask] = ndimage.gaussian_filter(o, (size * .04, size * .04, 0))[mask]
    return np.clip(o, 0, 255).astype(np.uint8)


def main():
    out = Path(sys.argv[1])
    rows = json.loads(out.read_text(encoding="utf-8")) if out.exists() else []  # continues a stopped run
    done = {(r["part"], r["view"], r["kind"]) for r in rows}
    with t.Eyes() as eyes:
        for sub, parts in CASES.items():
            d = Path(walk.ROOT) / "skins" / f"{sub}-first"
            job = json.loads((d / "job.json").read_text(encoding="utf-8"))
            plain = {(r["part"], r["view"]): r["differs"] for r in t.agreement(d, job)}
            for part in parts:
                r, todo = t.targets(d, job, part, ["body_east", "body_north"] if part == "backpack" else ["body_south", "body_east"])
                f = {"what": r["what"], "noun": job["noun"], "text": job["text"], "list": LIST}
                for view, mask in todo:
                    im = t.painting(d, view)[0]
                    ref = t.crop(t.skin.flat(d, *view.split("_")), mask, 640)
                    for kind in ("none", *NAMES):
                        if (part, view, kind) in done:
                            continue
                        bad = Image.fromarray(plant(np.asarray(im), mask, kind, np.random.default_rng(len(rows))))
                        c, t0 = t.crop(bad, mask, 640), time.time()
                        row = {"sub": sub, "part": part, "view": view, "kind": kind, "q1": eyes.look([c], Q1.format(**f)).get("flaws"),
                               "q2": eyes.look([c], Q2.format(**f)), "q3": eyes.look([c, ref], Q3.format(**f))}
                        row["seconds"] = round(time.time() - t0, 1)
                        if kind != "none":  # +1: prefers the clean picture whichever comes first
                            row["duel"] = eyes.duel(t.crop(bad, mask), t.crop(im, mask), t.COMPARE.format(text="clean finish", what=r["what"], noun=job["noun"]))
                        now = {(x["part"], x["view"]): x["differs"] for x in t.agreement(d, job, {view: bad})}
                        row["agree"] = [plain.get((part, view)), now.get((part, view))]
                        m = t.measure(im, bad, mask)
                        row |= {"detail": m["detail"], "holes": m["holes"]}
                        rows.append(row)
                        print(len(rows), sub, part, view, kind, row["seconds"], flush=True)
                        walk.save_json(out, rows)


if __name__ == "__main__":
    main()
