"""Engine behind `hx art touchup`: small repaints of a skin's paintings. Runs on ComfyUI's Python.

  touchup.py map DIR                      which part every pixel shows (Blender, seconds)
  touchup.py check DIR                    where do two paintings show the same spot in different colours? (seconds, no GPU)
  touchup.py draw DIR ID                  Klein repaints one part in every view, DIR/touchup/ID/job.json["tries"] times (GPU)
  touchup.py judge DIR ID                 measure every try; with job.json["bonsai"], Bonsai compares before and after (GPU)
  touchup.py keep DIR ID [view=try ...]   put the best (or these) tries in as paintings; view=0 leaves a view as it is
  touchup.py undo DIR                     back to the paintings without any touchups

Edits are made on the flat paintings, never on finished frames, so one wrap carries them to all frames. A part is cut out with some
surroundings and enlarged, so the painter works with more pixels than the first painting had. Pixels outside the part do not change.
"""

import base64
import io
import json
import sys
import tomllib
from contextlib import nullcontext
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).parent))
import skin  # noqa: E402
import walk  # noqa: E402

PARTS = tomllib.loads((Path(__file__).parent / "parts.toml").read_text(encoding="utf-8"))
FIRST = skin.TOUCHED  # painting numbers from here on are touchups
MIN_SHARE, CHANGED, HOLES, SEAM, DIFFERS, WORTH = .0015, 4.0, .01, 1.6, 40, .004
COMPARE = ("Both pictures show the same close-up of a game character: {noun}. The artist was asked for this change to the {what}: {text}. "
           "Picture 1 and picture 2 are two versions. Which one is the better finished art: cleaner, more detailed, closer to what was asked, "
           "with no smears, holes or broken shapes? Answer one-line JSON: {{\"better\": \"1\" or \"2\" or \"same\", \"why\": \"a few words\"}}")


# ---------------- parts ----------------

def rule(subject, part, names):
    r = PARTS.get(subject, {}).get(part)
    if r is None and part in names["bones"]:
        r = {"what": part, "bones": [part]}
    if r is None:
        raise SystemExit(f"no part {part!r}; there are: {', '.join([*PARTS.get(subject, {}), *names['bones']])}")
    return r


def maps(d):
    if not (d / "map" / "names.json").exists():
        skin.blender(d, "map")
    return json.loads((d / "map" / "names.json").read_text(encoding="utf-8"))


def select(m, names, r):
    """Pixels (size of the map) of a part."""
    out = m["bone"] != 255
    for key, at in (("bones", "bone"), ("base", "base")):
        if key in r:
            out &= np.isin(m[at], [names[key].index(x) for x in r[key] if x in names[key]])
    for i, axis in enumerate("xyz"):
        if axis in r:
            out &= (m["xyz"][..., i] >= r[axis][0]) & (m["xyz"][..., i] < r[axis][1])
    return out


def big(a, size=1024):
    """A map at painting size."""
    return np.asarray(Image.fromarray(a.astype(np.uint8)).resize((size, size), 0))


def targets(d, job, part, views=None):
    """(rule, [(view, mask at painting size)]) where the part is big enough to repaint."""
    names, out = maps(d), []
    r = rule(job["subject"], part, names)
    for k, v, _ in skin.parts(job):
        if k != r.get("kind", "body") or (views and f"{k}_{v}" not in views):
            continue
        mask = big(select(np.load(d / "map" / f"{k}_{v}.npz"), names, r)) > 0
        if mask.mean() >= MIN_SHARE:
            out.append((f"{k}_{v}", mask))
    return r, out


def window(mask):
    """Square (left, top, size) around the part, with some surroundings."""
    ys, xs = np.where(mask)
    n = int(min(1024, max(256, max(np.ptp(ys), np.ptp(xs)) * 1.35)))
    cy, cx = (ys.min() + ys.max()) // 2, (xs.min() + xs.max()) // 2
    return int(np.clip(cx - n // 2, 0, 1024 - n)), int(np.clip(cy - n // 2, 0, 1024 - n)), n


def painting(d, view):
    """The painting a view uses now."""
    used = {r[0]["view"]: r[0]["try"] for r in json.loads((d / "result.json").read_text(encoding="utf-8"))} | skin.picked(d)
    return Image.open(d / "draw" / f"{view}_{used[view]}_raw.png").convert("RGB"), used[view]


def store(d, view, im, why):
    n = FIRST
    while (d / "draw" / f"{view}_{n}_raw.png").exists():
        n += 1
    im.save(d / "draw" / f"{view}_{n}_raw.png")
    f = d / "touchups.json"
    log = json.loads(f.read_text(encoding="utf-8")) if f.exists() else []
    log.append({"view": view, "try": n, **why})
    walk.save_json(f, log)
    walk.save_json(d / "picks.json", skin.picked(d) | {view: n})


# ---------------- drawing ----------------

def words(job, r, text):
    return (f"Edit image 1: a close-up of {job['noun']}, painted as game art. Repaint only the {r['what']}: {text}. {skin.STYLE}"
            "Same art style, light and colors as the rest of image 1. Keep exactly the outline, pose, position and size. "
            "Everything else in image 1 stays the same.")


def draw(d, job, t):
    td = d / "touchup" / t["id"]
    r, todo = targets(d, job, t["part"], t.get("views"))
    if not todo:
        raise SystemExit(f"the {t['part']} is too small in every view")
    jobs = []
    (td / "in").mkdir(parents=True, exist_ok=True)
    for view, mask in todo:
        inner = ndimage.binary_erosion(mask, iterations=2)  # the outline stays
        part = Image.fromarray(inner.astype(np.uint8) * 255)
        if not (td / "in" / f"{view}_part.png").exists():  # running again continues from the same pictures
            im, _ = painting(d, view)
            x, y, n = window(inner)
            im.save(td / "in" / f"{view}_whole.png")
            im.crop((x, y, x + n, y + n)).resize((1024, 1024), Image.Resampling.LANCZOS).save(td / "in" / f"{view}.png")
            part.crop((x, y, x + n, y + n)).resize((1024, 1024), 0).convert("RGB").save(td / "in" / f"{view}_mask.png")
            part.save(td / "in" / f"{view}_part.png")
        jobs += [(view, k) for k in range(1, t["tries"] + 1) if not (td / f"{view}_{k}_raw.png").exists()]
    if not jobs:
        return
    proc, failed, warm = walk.start_comfy(), 0, False
    try:
        for i, (view, k) in enumerate(jobs):
            print(f"PROGRESS {i} {len(jobs)} {(len(jobs) - i) * 30 + (0 if warm else 120)} {t['id']} {view} try {k}", flush=True)

            def go(limit):
                seed = t["seed"] + k - 1
                g = walk.graph(f"touch_{view}", seed, words(job, r, t["text"]),
                               [td / "in" / f"{view}.png"], mask=td / "in" / f"{view}_mask.png")
                g = {a: b for a, b in g.items() if a not in ("bm", "br", "k", "pp", "pl", "cl", "o")}
                return walk.run_job(g, td / f"{view}_{k}.png", seed, limit)
            ok = go(skin.LIMIT if warm else skin.FIRST_LIMIT)
            if not ok:
                walk.kill(proc)
                proc = walk.start_comfy()
                ok = go(skin.FIRST_LIMIT)
                if not ok and not warm:
                    raise SystemExit("ComfyUI cannot draw (see comfy.log); close other programs, memory may be short, and run again")
            warm = warm or bool(ok)
            failed += not ok
        print(f"PROGRESS {len(jobs)} {len(jobs)} 0 painted", flush=True)
    finally:
        walk.kill(proc)
    if failed:
        raise SystemExit(f"{failed} pictures failed; run the same command again")


def merged(td, view, k):
    """(whole painting before, whole painting after try k, mask)."""
    before = Image.open(td / "in" / f"{view}_whole.png").convert("RGB")
    mask = np.asarray(Image.open(td / "in" / f"{view}_part.png").convert("L")) > 127
    x, y, n = window(mask)
    new = before.copy()
    new.paste(Image.open(td / f"{view}_{k}_raw.png").convert("RGB").resize((n, n), Image.Resampling.LANCZOS), (x, y))
    # soft edge inwards: nothing outside the part changes
    soft = Image.fromarray((np.clip(ndimage.distance_transform_edt(mask) / 3, 0, 1) * 255).astype(np.uint8))
    return before, Image.composite(new, before, soft), mask


# ---------------- check ----------------

def luma(a):
    return a.astype(float) @ np.array([.3, .59, .11])


def green(a):
    a = a.astype(float)
    return a[..., 1] - np.maximum(a[..., 0], a[..., 2]) > 60


def seam(a, mask):
    """How hard the border of the part is."""
    ring = mask & ~ndimage.binary_erosion(mask, iterations=5)
    return float(ndimage.gaussian_gradient_magnitude(luma(a), 1)[ring].mean()) if ring.any() else 0.0


def detail(a, mask):
    inner = ndimage.binary_erosion(mask, iterations=4)
    return float(np.abs(ndimage.laplace(ndimage.gaussian_filter(luma(a), .7)))[inner].mean()) if inner.sum() > 100 else 1.0


def measure(before, after, mask):
    b, a = np.asarray(before), np.asarray(after)
    c = float(np.abs(a.astype(float) - b)[mask].mean())
    out = {"changed": round(c, 1), "holes": round(float((green(a) & ~green(b))[mask].mean()), 4),
           "seam": round(seam(a, mask) / max(1e-6, seam(b, mask)), 2), "detail": round(detail(a, mask) / max(1e-6, detail(b, mask)), 2),
           "color": [round(float(x)) for x in a[mask].mean(0) - b[mask].mean(0)]}
    bad = [w for w, x in (("no change", c < CHANGED), ("holes", out["holes"] > HOLES), ("hard edge", out["seam"] > SEAM)) if x]
    return out | {"ok": not bad, "why": ", ".join(bad)}


class Eyes:
    """Bonsai's image reader; started again when it stops answering."""

    def __enter__(self):
        self.proc = walk.start_vision()
        return self

    def __exit__(self, *a):
        walk.kill(self.proc)

    def look(self, images, question):
        for last in (False, False, True):
            try:
                return look(images, question)
            except (OSError, KeyError):  # no answer, or an error page
                if last:
                    raise
                walk.say("Bonsai stopped answering, starting it again")
                walk.kill(self.proc)
                self.proc = walk.start_vision()

    def duel(self, before, after, question):
        """+1 when Bonsai prefers after in both orders, -1 when before, else 0 (it may just like one position)."""
        one = str(self.look([before, after], question).get("better", "")).strip()
        two = str(self.look([after, before], question).get("better", "")).strip()
        return 1 if (one, two) == ("2", "1") else -1 if (one, two) == ("1", "2") else 0


def look(images, question, tokens=250):
    """Bonsai's JSON answer about some pictures."""
    content = []
    for im in images:
        b = io.BytesIO()
        im.convert("RGB").save(b, "PNG")
        content.append({"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()}})
    d = walk.post(walk.VISION + "/v1/chat/completions", {"messages": [{"role": "user", "content": [*content, {"type": "text", "text": question}]}],
                                                         "max_tokens": tokens, "temperature": 0.0, "chat_template_kwargs": {"enable_thinking": False}}, 90)
    return walk.parse_json(d["choices"][0]["message"]["content"])


def crop(im, mask, size=512):
    x, y, n = window(mask)
    return im.crop((x, y, x + n, y + n)).resize((size, size), Image.Resampling.LANCZOS)


def judge(d, job, t):
    td = d / "touchup" / t["id"]
    r = rule(job["subject"], t["part"], maps(d))
    files = sorted(td.glob("*_raw.png"))
    views, rows = sorted({f.name.rsplit("_", 2)[0] for f in files}), []
    with Eyes() if t.get("bonsai") else nullcontext() as eyes:
        for f in files:
            view, k = f.name.rsplit("_", 2)[0], int(f.name.split("_")[-2])
            before, after, mask = merged(td, view, k)
            row = {"view": view, "try": k, **measure(before, after, mask)}
            if eyes:
                row["bonsai"] = eyes.duel(crop(before, mask), crop(after, mask), COMPARE.format(noun=job["noun"], what=r["what"], text=t["text"]))
            row["score"] = round(row.get("bonsai", 0) + min(row["detail"], 2) / 4 - abs(row["seam"] - 1) / 4, 3)
            rows.append(row)
    best, before_all, after_all = pick(d, job, t, td, rows, views)
    rows.sort(key=lambda x: (x["view"], not x["ok"], -x["score"]))
    walk.save_json(td / "judged.json", {"best": best, "rows": rows})
    cols = 1 + max(sum(x["view"] == v for x in rows) for v in views)
    page = Image.new("RGB", (cols * 360, len(views) * 360))
    for y, v in enumerate(views):
        mine = [x for x in rows if x["view"] == v]
        for x, row in enumerate([None, *mine]):
            before, after, mask = merged(td, v, (row or mine[0])["try"])
            page.paste(crop(after if row else before, mask, 360), (360 * x, 360 * y))
            note = f"{v} before" if row is None else f"{'USE ' if best[v] == row['try'] else ''}{v}={row['try']} {row['why'] or 'ok'} bonsai {row.get('bonsai', '-')} detail {row['detail']}"
            ImageDraw.Draw(page).text((360 * x + 5, 360 * y + 4), note, fill="white", stroke_width=2, stroke_fill="black")
    page.save(td / "compare.png")
    print("SUMMARY " + json.dumps({"compare": str(td / "compare.png"), "tries": len(rows), "passed": sum(x["ok"] for x in rows), "best": best,
                                   "sides_differ_before": before_all, "sides_differ_after": after_all,
                                   "bonsai_prefers_new": sum(x.get("bonsai", 0) > 0 for x in rows)}), flush=True)


def pick(d, job, t, td, rows, views):
    """The try to use per view (0: leave it). A try needs to make the sides agree better; when that is even, Bonsai must prefer it.
    Returns (picks, share of the part that differs between sides before, after)."""
    pictures = {(x["view"], x["try"]): merged(td, x["view"], x["try"])[1] for x in rows if x["ok"] and x.get("bonsai", 0) >= 0}
    info = {(x["view"], x["try"]): x for x in rows}
    seen = {}

    def differs(now):
        key = tuple(sorted(now.items()))
        if key not in seen:
            seen[key] = total(agreement(d, job, {v: pictures[v, k] for v, k in now.items() if k}, t["part"]))
        return seen[key]

    def cost(now):
        use = [info[v, k] for v, k in now.items() if k]
        return differs(now) + sum(WORTH * (1 - 2 * x.get("bonsai", 0)) - WORTH / 4 * min(x["score"], 1) for x in use)
    none = {v: 0 for v in views}
    best, _ = combine({v: [0, *(k for w, k in pictures if w == v)] for v in views}, cost, none)
    return best, round(differs(none), 3), round(differs(best), 3)


def keep(d, t, picks):
    td = d / "touchup" / t["id"]
    best, kept = json.loads((td / "judged.json").read_text(encoding="utf-8"))["best"], {}
    for view in best:
        k = picks.get(view, best[view])
        if k:
            store(d, view, merged(td, view, k)[1], {"part": t["part"], "text": t["text"], "from": t["id"], "source_try": k})
        kept[view] = k
    used = {r[0]["view"]: r[0]["try"] for r in json.loads((d / "result.json").read_text(encoding="utf-8"))}
    walk.save_json(d / "picks.json", used | skin.picked(d))  # the other sides stay as they were
    print("SUMMARY " + json.dumps({"kept": kept}), flush=True)


# ---------------- do the views agree? ----------------

def chroma(a):
    return a - a.mean(2, keepdims=True)


def disagree(d, job, swap=None):
    """Places that two paintings show in different colours. Returns ({view: colour difference, NaN where only one view sees it}, {view: map}).
    swap: {view: picture} to look at instead of the current painting."""
    px, ms = {}, {}
    for k, v, _ in skin.parts(job):
        if k == "body":
            view = f"{k}_{v}"
            im = (swap or {}).get(view) or painting(d, view)[0]
            ms[view] = np.load(d / "map" / f"{view}.npz")
            a = np.asarray(im.resize((512, 512), Image.Resampling.BOX)).astype(float)
            own = (ndimage.binary_erosion(ms[view]["bone"] != 255, iterations=4) & ~green(a)).astype(float)
            w = ndimage.gaussian_filter(own, 2)
            px[view] = chroma(np.stack([ndimage.gaussian_filter(a[..., i] * own, 2) for i in range(3)], 2) / np.maximum(w, .01)[..., None]), own > 0
    out = {}
    for view, (c, own) in px.items():
        worst = np.full(c.shape[:2], np.nan)
        for other, (c2, own2) in px.items():
            if other == view:
                continue
            tree = cKDTree(ms[other]["xyz"][own2])
            dist, at = tree.query(ms[view]["xyz"][own], distance_upper_bound=.004 * job["scale"])
            near = np.isfinite(dist)
            diff = np.full(len(dist), np.nan)
            diff[near] = np.abs(c[own][near] - c2[own2][at[near]]).max(1)
            worst[own] = np.fmax(worst[own], diff)
        out[view] = worst
    return out, ms


def agreement(d, job, swap=None, only=None):
    """[{part, view, differs (share of the seen-twice pixels), pixels}], worst first."""
    names = maps(d)
    diff, ms = disagree(d, job, swap)
    rows = []
    for part, r in PARTS.get(job["subject"], {}).items():
        for view, x in diff.items():
            if only in (None, part) and r.get("kind", "body") == "body":
                y = x[select(ms[view], names, r) & np.isfinite(x)]
                if len(y) >= 150:
                    rows.append({"part": part, "view": view, "differs": round(float((y > DIFFERS).mean()), 3), "pixels": len(y)})
    return sorted(rows, key=lambda r: -r["differs"])


def total(rows, part=None):
    """Share of all seen-twice pixels that differ."""
    rows = [r for r in rows if part in (None, r["part"])]
    return sum(r["differs"] * r["pixels"] for r in rows) / max(1, sum(r["pixels"] for r in rows))


def combine(options, cost, start):
    """Choose one option per view so that the views together cost least (changes one view at a time, twice around)."""
    now, best = dict(start), cost(start)
    for _ in range(2):
        for view, tries in options.items():
            for k in tries:
                c = cost(now | {view: k})
                if c < best - 1e-6:
                    now, best = now | {view: k}, c
    return now, best


def tune(d, job, report, picks):
    """Reorders report so that each body side starts with the painting that fits the other sides best; picks stay. Returns the agreement rows."""
    sides = {r[0]["view"]: r for r in report if r[0]["view"].startswith("body_")}
    options = {v: [r[0]["try"]] if v in picks else [x["try"] for x in r if x["ok"]] or [r[0]["try"]] for v, r in sides.items()}
    pictures = {(v, k): Image.open(d / "draw" / f"{v}_{k}_raw.png").convert("RGB") for v, ks in options.items() for k in ks}
    info, seen = {(v, x["try"]): x for v, r in sides.items() for x in r}, {}

    def rows(now):
        key = tuple(sorted(now.items()))
        if key not in seen:
            seen[key] = agreement(d, job, {v: pictures[v, k] for v, k in now.items()})
        return seen[key]
    best, _ = combine(options, lambda now: total(rows(now)) - .01 * sum(info[v, k]["score"] for v, k in now.items()), {v: k[0] for v, k in options.items()})
    for v, r in sides.items():
        r.sort(key=lambda x: x["try"] != best[v])
    return rows(best)


def check(d, job):
    rows = agreement(d, job)
    walk.save_json(d / "agreement.json", rows)
    print("SUMMARY " + json.dumps({"worst": rows[:8]}), flush=True)


def undo(d):
    for f in (d / "draw").glob("*_raw.png"):
        if int(f.name.split("_")[-2]) >= FIRST:
            f.unlink()
    for f in ("picks.json", "touchups.json"):
        (d / f).unlink(missing_ok=True)


def main():
    what, d = sys.argv[1], Path(sys.argv[2])
    job = json.loads((d / "job.json").read_text(encoding="utf-8"))
    if what == "map":
        maps(d)
    elif what == "check":
        check(d, job)
    elif what == "undo":
        undo(d)
    else:
        t = json.loads((d / "touchup" / sys.argv[3] / "job.json").read_text(encoding="utf-8"))
        if what == "keep":
            keep(d, t, {a.split("=")[0]: int(a.split("=")[1]) for a in sys.argv[4:]})
        else:
            {"draw": draw, "judge": judge}[what](d, job, t)


if __name__ == "__main__":
    main()
