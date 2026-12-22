"""Engine behind `hx art skin`: local paintings wrapped onto a claude3d model. Runs on ComfyUI's Python.

  skin.py views DIR               pictures of the 3D model to paint (Blender, seconds)
  skin.py paint DIR               Klein paints every view DIR/job.json["tries"] times (GPU); finished pictures are kept, so it can be run again
  skin.py finish DIR [view=try]   choose the best try per view, wrap, render all frames, make sprites, sheets and GIFs (about 2 minutes)

The check of a painting: outline match with the 3D picture (1 is perfect; an extra arm or a moved leg lowers it), agreement of light and dark
with the 3D picture, and colour like the other views. choices.png shows all tries, best first.
"""

import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent))
import walk  # noqa: E402

HERE, GREEN, FIRST_LIMIT, LIMIT = Path(__file__).parent, (52, 222, 64), 330, 240
TOUCHED = 51  # painting numbers from here on are touchups (touchup.py); used only when picks.json names them
VIEW_WORDS = {"south": "seen from the front", "east": "seen from the side, facing right", "north": "seen from behind",
              "west": "seen from the side, facing left", "top": "seen from above, facing right"}
STYLE = "Detailed hand-drawn game art, even soft light from all sides, no cast shadows, crisp small details. "
KEEP = "Keep exactly the pose, outline, direction, position and size of image 1. Flat solid bright green background, no shadow, no ground."


def picked(d):
    f = d / "picks.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}


def parts(job):
    """(kind, view, settings) of every picture to paint."""
    out = [("body", v, job) for v in ("south", "east", "north", "west") + (("top",) if job.get("top") else ())]
    return out + [(k, "east", v) for k, v in job.items() if isinstance(v, dict)]


def prompt(kind, view, s):
    words = f"{s['noun']}, {VIEW_WORDS[view]}" if kind == "body" else s["noun"]
    return f"Edit image 1: it is a simple 3D model of {words}. Paint over it as finished art: {s['text']}. {STYLE}{KEEP}"


def blender(d, what):
    p = subprocess.run([walk.CFG["blender"], "-b", "--factory-startup", "-P", str(HERE / "skin3d.py"), "--", what, str(d)],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    lines = p.stdout.splitlines() + p.stderr.splitlines()
    for x in lines:
        if x.startswith("BAKE"):
            walk.say(x)
    if "DONE" not in lines:
        raise SystemExit("blender failed: " + next((x for x in reversed(lines) if "Error" in x), lines[-1] if lines else "no output"))


def flat(d, kind, view):
    im = Image.open(d / "in" / f"{kind}_{view}.png").convert("RGBA")
    bg = Image.new("RGBA", im.size, GREEN + (255,))
    bg.alpha_composite(im)
    return bg.convert("RGB")


def paint(d, job):
    (d / "draw").mkdir(exist_ok=True)
    todo = [(k, v, s, n) for n in range(1, job["tries"] + 1) for k, v, s in parts(job) if not (d / "draw" / f"{k}_{v}_{n}_raw.png").exists()]
    if not todo:
        return
    for k, v, _, _ in todo:
        flat(d, k, v).save(d / "in" / f"flat_{k}_{v}.png")
    proc, failed, warm = walk.start_comfy(), 0, False
    try:
        for i, (k, v, s, n) in enumerate(todo):
            print(f"PROGRESS {i} {len(todo)} {round((len(todo) - i) * 45 + (0 if warm else 120))} {k} {v} try {n}", flush=True)

            def draw(limit):
                g = walk.graph(f"skin_{k}_{v}", job["seed"] + n - 1, prompt(k, v, s), [d / "in" / f"flat_{k}_{v}.png"])
                return walk.run_job(g, d / "draw" / f"{k}_{v}_{n}.png", job["seed"] + n - 1, limit)
            ok = draw(LIMIT if warm else FIRST_LIMIT)
            if not ok:  # usually out of memory while the models load: a fresh server gets one more chance
                walk.say("drawing failed, starting ComfyUI again")
                walk.kill(proc)
                proc = walk.start_comfy()
                ok = draw(FIRST_LIMIT)
                if not ok and not warm:
                    raise SystemExit("ComfyUI cannot draw (see comfy.log); close other programs, memory may be short, and run again")
            warm = warm or bool(ok)
            failed += not ok
        print(f"PROGRESS {len(todo)} {len(todo)} 0 painted", flush=True)
    finally:
        walk.kill(proc)
    if failed:
        raise SystemExit(f"{failed} pictures failed; run the same command again")


# ---------------- check ----------------

def shape(rgb):
    """Where the painted figure is: unlike the background, which the painter may tint."""
    a = rgb.astype(float)
    bg = np.median(np.concatenate([a[:24].reshape(-1, 3), a[-24:].reshape(-1, 3)]), 0)
    return np.abs(a - bg).max(2) > 60


def score(rgb, src):
    """rgb: painting, src: RGBA 3D picture, same size. Returns (outline match, light and dark match, mean colour)."""
    own, fig = src[..., 3] > 127, shape(rgb)
    match = (own & fig).sum() / max(1, (own | fig).sum())

    def grey(a, m):
        k = 16
        h, w = a.shape[0] // k * k, a.shape[1] // k * k
        g = (a[:h, :w, :3].mean(2) * m[:h, :w]).reshape(h // k, k, w // k, k).sum((1, 3))
        return g / np.maximum(1, m[:h, :w].reshape(h // k, k, w // k, k).sum((1, 3)))
    cells = own[: own.shape[0] // 16 * 16, : own.shape[1] // 16 * 16].reshape(own.shape[0] // 16, 16, own.shape[1] // 16, 16).mean((1, 3)) > .5
    x, y = grey(rgb.astype(float), own)[cells], grey(src.astype(float), own)[cells]
    corr = float(np.corrcoef(x, y)[0, 1]) if len(x) > 2 and x.std() > 0 and y.std() > 0 else 0.0
    both = own & fig
    return float(match), corr, rgb[both].mean(0) if both.any() else np.zeros(3)


def choose(d, job, picks):
    rows = {}
    for k, v, s in parts(job):
        src = np.asarray(Image.open(d / "in" / f"{k}_{v}.png").convert("RGBA"))
        rows[k, v] = [(n, *score(np.asarray(Image.open(f).convert("RGB")), src)) for n in range(1, 100) if (n < TOUCHED or picks.get(f"{k}_{v}") == n) and (f := d / "draw" / f"{k}_{v}_{n}_raw.png").exists()]
        if not rows[k, v]:
            raise SystemExit(f"no painting of {k} {v} yet")
    report = []
    body = np.median([r[3] for key, rs in rows.items() if key[0] == "body" for r in rs], 0)
    for (k, v), rs in rows.items():
        limit = next(s for a, b, s in parts(job) if (a, b) == (k, v))["match"]
        ranked = []
        for n, m, c, mean in rs:
            tint = float(np.abs(mean - body).max() / 255) if k == "body" else 0.0
            ranked.append({"view": f"{k}_{v}", "try": n, "match": round(m, 3), "light": round(c, 2), "tint": round(tint, 3),
                           "score": round(m + .25 * c - tint, 3), "ok": bool(m >= limit)})
        ranked.sort(key=lambda r: (-r["ok"], -r["score"]))
        want = picks.get(f"{k}_{v}")
        if want:
            if want not in [r["try"] for r in ranked]:
                raise SystemExit(f"{k}_{v} has no try {want}")
            ranked.sort(key=lambda r: r["try"] != want)
        report.append(ranked)
    return report


def sheet(d, report):
    cols = max(len(r) for r in report)
    page = Image.new("RGB", (cols * 300, len(report) * 300), "black")
    for y, ranked in enumerate(report):
        for x, r in enumerate(ranked):
            page.paste(Image.open(d / "draw" / f"{r['view']}_{r['try']}_raw.png").convert("RGB").resize((300, 300)), (300 * x, 300 * y))
            ImageDraw.Draw(page).text((300 * x + 6, 300 * y + 4), f"{'USED ' if x == 0 else ''}{r['view']}={r['try']}  outline {r['match']:.2f}{'' if r['ok'] else ' BAD'}", fill="black")
    page.save(d / "choices.png")


def finish(d, job, picks):
    picks = picked(d) | picks
    report = choose(d, job, picks)
    import touchup  # imports this file
    rows = touchup.tune(d, job, report, picks)
    walk.save_json(d / "agreement.json", rows)
    walk.save_json(d / "picks.json", picks)
    sheet(d, report)
    (d / "out").mkdir(exist_ok=True)
    for ranked in report:
        r = ranked[0]
        im = Image.open(d / "draw" / f"{r['view']}_{r['try']}_raw.png").convert("RGB")
        im.save(d / "out" / f"{r['view']}.png")
        if not r["view"].startswith("body_"):
            im.transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(d / "out" / f"{r['view'].split('_')[0]}_west.png")
    walk.save_json(d / "result.json", report)
    bad = [r[0]["view"] for r in report if not r[0]["ok"]]
    walk.say("wrapping and rendering")
    blender(d, "render")
    subprocess.run([sys.executable, str(HERE / "claude3d_post.py"), str(d), job["subject"]], check=True)
    print("SUMMARY " + json.dumps({"bad_views": bad, "sides_differ": round(touchup.total(rows), 3),
                                   "worst_parts": [f"{r['part']} {r['view']} {r['differs']:.0%}" for r in rows if r["differs"] >= .1][:5], "used": {r[0]["view"]: r[0]["try"] for r in report}}), flush=True)


if __name__ == "__main__":
    folder = Path(sys.argv[2])
    settings = json.loads((folder / "job.json").read_text(encoding="utf-8"))
    if sys.argv[1] == "views":
        blender(folder, "views")
    elif sys.argv[1] == "paint":
        paint(folder, settings)
    elif sys.argv[1] == "layers":  # the body and each part painted by itself as separate frames (no GPU; about 4 minutes)
        walk.say("rendering the body and its parts apart")
        blender(folder, "layers")
        parts = [k for k, v in settings.items() if isinstance(v, dict)]
        subprocess.run([sys.executable, str(HERE / "claude3d_post.py"), str(folder),
                        *[f"{settings['subject']}.{k}" for k in ["body"] + parts]], check=True)
        print("SUMMARY " + json.dumps({"layers": ["body"] + parts}), flush=True)
    else:
        finish(folder, settings, {a.split("=")[0]: int(a.split("=")[1]) for a in sys.argv[3:]})
