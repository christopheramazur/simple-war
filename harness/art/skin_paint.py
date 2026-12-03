"""Trial (sw-him9): paints the pictures from `skin3d.py views` with Klein. Sets: S<seed> four sides in one picture, I<seed> each side alone,
L<seed> each side alone starting from the 3D picture, G<seed> the rifle (three sides in one picture). `run` draws, `split` cuts the sheets up."""

import sys
import time
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
import walk  # noqa: E402

D = Path("D:/ai-art/skin_trial")
GREEN = (52, 222, 64)
BODY, GUN = ("south", "east", "north", "west"), ("left", "right", "top")
WORDS = {"south": "seen from the front", "east": "seen from the side", "north": "seen from behind", "west": "seen from the side"}
LOOK = ("olive camouflage cloth with folds and seams, dark green scratched armor plates with bolts and worn edges, a helmet with a bright blue visor and a "
        "bright orange stripe, tan pouches with straps and buckles, worn brown leather boots with laces, a backpack with a radio. "
        "Detailed hand-drawn game art, even soft light from all sides, no cast shadows, crisp small details. ")
KEEP = "Keep exactly the pose, outline, direction, position and size of image 1. Flat solid bright green background, no shadow, no ground."
ONE = "Edit image 1: it is a simple 3D model of a sci-fi infantry soldier {w}, no weapon. Paint over it as finished art: " + LOOK + KEEP
SHEET = ("Edit image 1: it is a character sheet with four views (front, side, back, other side) of one simple 3D model of a sci-fi infantry soldier, no weapon. "
         "Paint over all four as finished art of one identical soldier: " + LOOK + KEEP)
RIFLE = ("Edit image 1: it shows three views (left side, right side, top) of one simple 3D model of a rifle. Paint over all three as finished art of one identical "
         "military rifle: black and dark grey metal, worn edges, screws, grooves, a scope with blue glass. Detailed hand-drawn game art, even soft light. " + KEEP)


def flat(kind, nm, size=1024):
    im = Image.open(D / "in" / f"{kind}_{nm}.png").convert("RGBA")
    bg = Image.new("RGBA", im.size, GREEN + (255,))
    bg.alpha_composite(im)
    return bg.convert("RGB").resize((size, size), Image.LANCZOS)


def light(g, keep):
    g["sc"]["inputs"]["steps"] = 8
    g["ss"] = {"class_type": "SplitSigmas", "inputs": {"sigmas": ["sc", 0], "step": keep}}
    g["sa"]["inputs"]["sigmas"] = ["ss", 1]
    g["sa"]["inputs"]["latent_image"] = ["e0", 0]
    return g


def run():
    inp = D / "in"
    for nm in BODY:
        flat("body", nm).save(inp / f"f_{nm}.png")
    s = Image.new("RGB", (1024, 1024), GREEN)
    for j, nm in enumerate(BODY):
        s.paste(flat("body", nm, 512), (512 * (j % 2), 512 * (j // 2)))
    s.save(inp / "f_sheet.png")
    s = Image.new("RGB", (1024, 1024), GREEN)
    for j, nm in enumerate(GUN):
        s.paste(flat("gun", nm).crop((0, 342, 1024, 682)), (0, 342 * j))
    s.save(inp / "f_gun.png")
    (D / "draw").mkdir(exist_ok=True)
    proc, t0, times = walk.start_comfy(), time.time(), {}

    def job(name, prompt, ref, seed, tweak=None):
        g = walk.graph("sk_" + name, seed, prompt, [ref])
        t = time.time()
        ok = walk.run_job(tweak(g) if tweak else g, D / "draw" / f"{name}.png", seed, 480)
        times[name] = round(time.time() - t, 1)
        print(name, "ok" if ok else "FAILED", times[name], flush=True)
        return ok

    try:
        for seed in (7, 8, 9):
            if not job(f"S{seed}", SHEET, inp / "f_sheet.png", seed) and seed == 7:
                return
        for nm in BODY:
            job(f"I7_{nm}", ONE.format(w=WORDS[nm]), inp / f"f_{nm}.png", 7)
            job(f"L7_{nm}", ONE.format(w=WORDS[nm]), inp / f"f_{nm}.png", 7, lambda g: light(g, 2))
        for seed in (7, 8):
            job(f"G{seed}", RIFLE, inp / "f_gun.png", seed)
    finally:
        walk.kill(proc)
        walk.save_json(D / "times.json", {"total": time.time() - t0, **times})


def split():
    (D / "out").mkdir(exist_ok=True)
    for f in (D / "draw").glob("*_raw.png"):
        im, k = Image.open(f).convert("RGB"), f.stem[:-4]
        if k[0] == "S":
            for j, nm in enumerate(BODY):
                im.crop((512 * (j % 2), 512 * (j // 2), 512 * (j % 2) + 512, 512 * (j // 2) + 512)).resize((1024, 1024), Image.BICUBIC).save(D / "out" / f"{k}_{nm}.png")
        elif k[0] == "G":
            for j, nm in enumerate(GUN):
                o = Image.new("RGB", (1024, 1024), GREEN)
                o.paste(im.crop((0, 342 * j, 1024, 342 * j + 340)), (0, 342))
                o.save(D / "out" / f"{k}_{nm}.png")
        else:
            im.save(D / "out" / f"{k}.png")


{"run": run, "split": split}[sys.argv[1]]()
if sys.argv[1] == "split":  # mirrored sets: SM = S7 with its east side for both sides, GM = the better rifle side for both sides
    o = D / "out"
    for nm in ("south", "east", "north"):
        Image.open(o / f"S7_{nm}.png").save(o / f"SM_{nm}.png")
    Image.open(o / "S7_east.png").transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(o / "SM_west.png")
    Image.open(o / "G7_right.png").save(o / "GM_right.png")
    Image.open(o / "G7_right.png").transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(o / "GM_left.png")
    Image.open(o / "G8_top.png").save(o / "GM_top.png")
