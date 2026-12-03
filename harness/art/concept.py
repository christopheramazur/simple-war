"""Image engine for `hx art concept`. Carries out the plan that harness/src/hx/concept.py saved as <folder>/concept.json.

  concept.py run FOLDER                      draw what is missing, check it, build spreads, sheets and GIFs
  concept.py pick FOLDER DESIGN [key=D ...]  final folder from one design; key=D takes one picture from another design

Each design starts from its key picture. Every other picture of that design gets the key picture as a second
reference, so one column of the spread is one consistent subject seen from all sides.
"""

import argparse
import json
import os
import re
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import walk

CELL, PAGE_BG = 220, (111, 122, 106)
FIRST_LIMIT, LIMIT = 480, 150  # seconds for one picture: right after the models load, and later
TURNED = .03  # a lead this far below zero counts as turned the wrong way; smaller ones were mostly fine pictures
QUESTION = """This is a game sprite: {what}. Do not judge the style or the direction. Answer one-line JSON with quoted yes or no:
{{"one_whole_subject":"","no_holes_or_missing_parts":"","clean_finished_drawing":"","problem":"one short sentence or none"}}"""
ASKED = ("one_whole_subject", "no_holes_or_missing_parts", "clean_finished_drawing")
RING = ["south", "southeast", "east", "northeast", "north", "northwest", "west", "southwest"]


def image_path(folder, job, design):
    return folder / "images" / f"{job['key']}__d{design}.png"


def raw_path(folder, job, design):
    return folder / "images" / f"{job['key']}__d{design}_raw.png"


def wire_1024(src, dest):
    """The wireframe as a square 1024 picture on its own background colour."""
    im = Image.open(src).convert("RGBA")
    bg = Image.new("RGBA", im.size, (52, 222, 64, 255))
    bg.alpha_composite(im)
    im = bg.convert("RGB")
    side = max(im.size)
    out = Image.new("RGB", (side, side), im.getpixel((0, 0)))
    out.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    out.resize((1024, 1024), Image.LANCZOS).save(dest)


def silhouette(wire, size):
    a = np.array(wire.convert("RGB").resize((size, size), 0)).astype(int)
    return np.abs(a - a[0, 0]).sum(2) > 90


def overlap(sprite, wire):
    o = sprite[..., 3] > 127
    sk = silhouette(wire, o.shape[0])
    return float((o & sk).sum() / max(1, (o | sk).sum()))


def facing_lead(sprite, wires, job, jobs):
    """How much better the picture fits its own wireframe than any other facing of the same frame; below zero = wrong way round."""
    others = [j for j in jobs if (j["anim"], j["frame"]) == (job["anim"], job["frame"]) and j["facing"] != job["facing"]]
    if not others or not job["facing"]:
        return 1.0
    fit = {j["key"]: overlap(sprite, Image.open(wires / f"{j['key']}.png")) for j in [job, *others]}
    return fit[job["key"]] - max(fit[j["key"]] for j in others)


def small_ref(src, dest):
    """Half size: enough to carry the design, too weak to force its direction onto the new picture."""
    Image.open(src).convert("RGB").resize((512, 512), Image.LANCZOS).save(dest)
    return dest


def measure(sprite, wire):
    """What code can tell: is it there, inside the frame, in one piece, and roughly where the wireframe is?"""
    o = sprite[..., 3] > 127
    sk = silhouette(wire, o.shape[0])
    r = {"match": round(float((o & sk).sum() / max(1, (o | sk).sum())), 2), "filled": round(float(o.mean()), 3)}
    r["loose"] = round(walk.loose(o) / max(1, int(o.sum())), 3) if o.any() else 1.0
    edge = bool(o[0].any() or o[-1].any() or o[:, 0].any() or o[:, -1].any())
    r["flags"] = [w for c, w in ((not o.any(), "empty"), (edge, "cut off"), (o.any() and r["match"] < .45, "off pose"), (r["loose"] > .03, "loose bits")) if c]
    return r


def mirror(src, dst):
    for a, b in zip(src, dst):
        Image.open(a).transpose(Image.Transpose.FLIP_LEFT_RIGHT).save(b)


class Stuck(SystemExit):
    pass


def save_image(im, path):
    """Pages may be open in a viewer: write beside, then swap in. A locked page is left for the next save, not an error."""
    tmp = path.with_name("~" + path.name)
    try:
        im.save(tmp)
        os.replace(tmp, path)
    except OSError as e:
        print(f"could not update {path.name} (open in another program?): {e}", flush=True)
        tmp.unlink(missing_ok=True)


def progress(done, total, t0, drawn, label, folder=None, limit=0):
    if folder:
        try:
            walk.save_json(folder / "progress.json", {"done": done, "total": total, "label": label, "updated": time.time(), "limit": limit})
        except OSError:
            pass
    left = int((time.time() - t0) / drawn * (total - done)) if drawn else -1
    print(f"PROGRESS {done} {total} {left} {label}", flush=True)


def rows_of(p):
    """Jobs grouped into pages: one page per animation frame, one row per facing."""
    pages = {}
    for j in p["jobs"]:
        pages.setdefault((j["anim"], j["frame"]), []).append(j)
    return pages


def page_name(p, anim, frame):
    key = next(j for j in p["jobs"] if j["key"] == p["key"])
    return "choices.png" if (anim, frame) == (key["anim"], key["frame"]) else f"spread_{anim}__{frame or 'view'}.png"


def spread(p, folder, results, only=None):
    for (anim, frame), jobs in rows_of(p).items():
        if only and (anim, frame) != only:
            continue
        im = Image.new("RGB", (CELL * (p["choices"] + 1), CELL * len(jobs) + 20), PAGE_BG)
        d = ImageDraw.Draw(im)
        d.text((6, 4), f"{p['name']}: {anim} {frame}", fill=(255, 255, 255))
        for c in range(1, p["choices"] + 1):
            d.text((c * CELL + 6, 4), f"design {c}", fill=(255, 255, 255))
        for r, j in enumerate(jobs):
            y = 20 + r * CELL
            im.paste(Image.open(j["wire"]).convert("RGB").resize((CELL, CELL)), (0, y))
            d.text((6, y + 4), j["facing"] or "view", fill=(15, 12, 15))
            for c in range(1, p["choices"] + 1):
                f = image_path(folder, j, c)
                if f.exists():
                    t = Image.open(f).convert("RGBA")
                    k = CELL / max(t.size)
                    t = t.resize((round(t.width * k), round(t.height * k)), 0)
                    im.paste(t, (c * CELL, y), t)
                    flags = results.get(f"{j['key']}__d{c}", {}).get("flags", [])
                    if flags:
                        d.text((c * CELL + 6, y + CELL - 16), ", ".join(flags), fill=(255, 220, 120))
                else:
                    d.text((c * CELL + 80, y + 100), "waiting", fill=(200, 205, 196))
        save_image(im, folder / page_name(p, anim, frame))


def shared_palette(sprites, n):
    """One palette for all the pictures of a design. Each colour counts by the square root of its area, so small bright details survive."""
    px = np.concatenate([s[s[..., 3] > 127][:, :3] for s in sprites])
    u, c = np.unique(px, axis=0, return_counts=True)
    px = np.repeat(u, np.ceil(np.sqrt(c)).astype(int), axis=0)
    return Image.fromarray(px[None]).quantize(n, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)


def lock(sprite, pal):
    out = sprite.copy()
    out[..., 3] = np.where(out[..., 3] > 127, 255, 0)
    if pal is not None:
        out[..., :3] = np.array(Image.fromarray(out[..., :3]).quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB"))
    out[out[..., 3] == 0] = 0
    return out


def flat(sprite, scale=2):
    im = Image.fromarray(sprite)
    bg = Image.new("RGB", im.size, PAGE_BG)
    bg.paste(im, (0, 0), im)
    return bg.resize((im.width * scale, im.height * scale), 0)


def gif(path, sprites, ms):
    if len(sprites) > 1:
        fs = [flat(s, max(1, 256 // sprites[0].shape[0])) for s in sprites]
        fs[0].save(path, save_all=True, append_images=fs[1:], duration=ms, loop=0)


def build(p, out, files):
    """Sheet, sheet.json, GIFs and separate frames for one design. files: {job key: sprite path}."""
    jobs = [j for j in p["jobs"] if j["key"] in files]
    if not jobs:
        return
    out.mkdir(parents=True, exist_ok=True)
    sprites = {j["key"]: np.array(Image.open(files[j["key"]]).convert("RGBA")) for j in jobs}
    pal = shared_palette(list(sprites.values()), p["lock_palette"]) if p["lock_palette"] else None
    sprites = {k: lock(s, pal) for k, s in sprites.items()}
    for k, s in sprites.items():
        Image.fromarray(s).save(out / f"{k}.png")
    strips = {}
    for j in jobs:
        strips.setdefault((j["anim"], j["facing"]), []).append(j)
    size = p["size"]
    sheet = Image.new("RGBA", (size * max(len(v) for v in strips.values()), size * len(strips)))
    info = {"concept": p["name"], "size": size, "rows": []}
    for r, ((anim, facing), js) in enumerate(strips.items()):
        for c, j in enumerate(js):
            sheet.paste(Image.fromarray(sprites[j["key"]]), (c * size, r * size))
        info["rows"].append({"row": r, "anim": anim, "facing": facing, "frames": [j["frame"] for j in js], "fps": p["fps"].get(anim, 6)})
        gif(out / f"{anim}_{facing or 'view'}.gif", [sprites[j["key"]] for j in js], round(1000 / max(1, p["fps"].get(anim, 6))))
    sheet.save(out / "sheet.png")
    walk.save_json(out / "sheet.json", info)
    anim, frame = next((j["anim"], j["frame"]) for j in jobs)
    turn = [j for f in RING for j in jobs if (j["anim"], j["frame"], j["facing"]) == (anim, frame, f)]
    gif(out / "turntable.gif", [sprites[j["key"]] for j in turn], 250)


def tag(p, *parts):
    return re.sub(r"[^a-z0-9_]+", "_", "_".join(["c", p["name"], *map(str, parts)]))


def make(p, j, d, seed, refs, turned, dest, limit):
    g = walk.graph(tag(p, j["key"], d), seed, j["prompt_turn"] if turned else j["prompt_key"], refs,
                   size=p["size"], colors=p["colors"], lora=p["lora"], steps=p["steps"])
    return walk.run_job(g, dest, seed, limit) is not None


def again(p, j, d, base, refs, turned, dest, wires):
    """Draw up to `retries` more when the picture fits another facing better; keep whichever fits its own best."""
    def lead(f):
        return facing_lead(np.array(Image.open(f).convert("RGBA")), wires, j, p["jobs"])

    best = lead(dest)
    for n in range(1, p.get("retries", 0) + 1):
        if best >= -TURNED:
            return
        print(f"  {j['key']} looks turned the wrong way; drawing it again", flush=True)
        other = dest.with_name(f"~{dest.stem}.png")
        if not make(p, j, d, base + 50000 * n, refs, turned, other, LIMIT):
            return
        new = lead(other)
        for suffix in (".png", "_raw.png", ".json"):
            a = other.with_name(other.stem + suffix)
            if new > best and a.exists():
                os.replace(a, dest.with_name(dest.stem + suffix))
            a.unlink(missing_ok=True)
        best = max(best, new)


def draw(p, folder):
    """Make every missing picture, design by design, key picture first. Returns the number that failed."""
    wires = folder / "wires"
    wires.mkdir(exist_ok=True)
    for j in p["jobs"]:
        wire_1024(j["wire"], wires / f"{j['key']}.png")
    key = next(j for j in p["jobs"] if j["key"] == p["key"])
    order = [key] + [j for j in p["jobs"] if j is not key and not j["mirror_of"]]
    work = [(d, j) for d in range(1, p["choices"] + 1) for j in order]
    results, failed, proc, drawn, t0, fresh, bad_row = {}, 0, None, 0, time.time(), True, 0
    spread(p, folder, results)
    try:
        for n, (d, j) in enumerate(work):
            dest = image_path(folder, j, d)
            progress(n, len(work), t0, drawn, f"design {d} of {p['choices']}: {j['key'].replace('__', ' ')}", folder, FIRST_LIMIT + LIMIT)
            # the raw picture is copied last, so it marks a finished job
            if not (dest.exists() and raw_path(folder, j, d).exists()):
                ref = p.get("like_file") or (None if j is key else str(raw_path(folder, key, d)))
                if ref and not Path(ref).exists():
                    failed += 1
                    continue
                refs = [wires / f"{j['key']}.png"] + ([small_ref(ref, wires / f"_ref_d{d}.png")] if ref else [])
                base = p["seed"] * 1000 + d * 100 + p["jobs"].index(j)
                ok = False
                for attempt in (1, 2):
                    if proc is None:
                        print("loading the image models (two to three minutes)", flush=True)
                        proc, fresh = walk.start_comfy(), True
                    ok = make(p, j, d, base, refs, bool(ref), dest, FIRST_LIMIT if fresh else LIMIT)
                    if ok:
                        fresh = False
                        break
                    # after an out-of-memory error ComfyUI often hangs, so start it again instead of waiting on it
                    walk.kill(proc)
                    proc = None
                    if attempt == 1:
                        print("that picture failed; restarting ComfyUI and trying it once more", flush=True)
                if not ok:
                    failed += 1
                    bad_row += 1
                    if bad_row == 2:
                        raise Stuck("two pictures in a row failed twice; stopped. See comfy.log, free some memory, then --resume")
                    continue
                bad_row = 0
                drawn += 1
                again(p, j, d, base, refs, bool(ref), dest, wires)
            for m in p["jobs"]:
                if m["mirror_of"] == j["key"]:
                    mirror((dest, raw_path(folder, j, d)), (image_path(folder, m, d), raw_path(folder, m, d)))
            spread(p, folder, results, (j["anim"], j["frame"]))
        progress(len(work), len(work), t0, drawn, "drawing done", folder, 600)
    finally:
        if proc:
            walk.kill(proc)
    return failed


def review(p, folder):
    results, proc = {}, None
    have = [(j, d) for d in range(1, p["choices"] + 1) for j in p["jobs"] if image_path(folder, j, d).exists()]
    try:
        if p["check"] and have:
            print("Bonsai is looking for damage", flush=True)
            proc = walk.start_vision()
        for n, (j, d) in enumerate(have):
            im = Image.open(image_path(folder, j, d)).convert("RGBA")
            r = measure(np.array(im), Image.open(folder / "wires" / f"{j['key']}.png"))
            r["facing_lead"] = round(facing_lead(np.array(im), folder / "wires", j, p["jobs"]), 3)
            if r["facing_lead"] < -TURNED:
                r["flags"].append("check direction")
            if proc:
                if n % 8 == 0:
                    print(f"PROGRESS {n} {len(have)} -1 checking", flush=True)
                k = max(1, 512 // im.width)
                r["bonsai"] = walk.ask(im.resize((im.width * k, im.height * k), 0), QUESTION.format(what=p["prompt"][:160]))
                bad = [a.replace("_", " ") for a in ASKED if str(r["bonsai"].get(a, "")).lower() != "yes"]
                if bad:
                    r["flags"].append("Bonsai: look closely")
            results[f"{j['key']}__d{d}"] = r
        if proc:
            print(f"PROGRESS {len(have)} {len(have)} 0 checking done", flush=True)
    finally:
        if proc:
            walk.kill(proc)
    return results


def act_run(folder):
    p = json.loads((folder / "concept.json").read_text(encoding="utf-8"))
    failed = draw(p, folder)
    results = review(p, folder)
    walk.save_json(folder / "results.json", results)
    spread(p, folder, results)
    table = []
    for d in range(1, p["choices"] + 1):
        files = {j["key"]: image_path(folder, j, d) for j in p["jobs"] if image_path(folder, j, d).exists()}
        build(p, folder / f"design_{d}", files)
        rs = [results[f"{k}__d{d}"] for k in files]
        table.append({"design": d, "images": len(files), "pose_match": round(sum(r["match"] for r in rs) / max(1, len(rs)), 2),
                      "flagged": sum(bool(r["flags"]) for r in rs)})
    (folder / "progress.json").unlink(missing_ok=True)
    print("SUMMARY " + json.dumps({"images": len(results), "failed": failed, "minutes": round((time.time() - walk.T0) / 60, 1),
                                   "choices": str(folder / "choices.png"), "designs": table}))
    return 1 if failed else 0


def act_pick(folder, design, swaps):
    p = json.loads((folder / "concept.json").read_text(encoding="utf-8"))
    if not 1 <= design <= p["choices"]:
        raise SystemExit(f"designs are 1 to {p['choices']}")
    keys = {j["key"] for j in p["jobs"]}
    for k, d in swaps.items():
        if k not in keys or not 1 <= d <= p["choices"]:
            raise SystemExit(f"no picture {k}={d}; names look like {p['key']}")
    files = {j["key"]: image_path(folder, j, swaps.get(j["key"], design)) for j in p["jobs"]}
    gone = [k for k, f in files.items() if not f.exists()]
    if gone:
        raise SystemExit(f"not drawn yet: {', '.join(gone[:5])}")
    build(p, folder / "final", files)
    walk.save_json(folder / "picked.json", {"design": design, "swaps": swaps})


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="action", required=True)
    for a in ("run", "pick"):
        sp = sub.add_parser(a)
        sp.add_argument("folder", type=Path)
        if a == "pick":
            sp.add_argument("design", type=int)
            sp.add_argument("swaps", nargs="*")
    o = ap.parse_args()
    if o.action == "run":
        return act_run(o.folder)
    act_pick(o.folder, o.design, {k: int(v) for k, v in (s.split("=") for s in o.swaps)})
    return 0


if __name__ == "__main__":
    sys.exit(main())
