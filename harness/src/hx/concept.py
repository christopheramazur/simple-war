"""Planning for `hx art concept`: reads wireframe folders, builds the prompt and settings, and lists the images to make.

Pure Python, no GPU. The plan is saved as <root>/concepts/<name>/concept.json; harness/art/concept.py carries it out.

Wireframe layout: <wireframes>/<body>/<anim>/<frame>_<facing>.png (facing may be left out: one view). An optional
<body>/wireframe.toml holds the default subject, the key facing, frame order, speed and notes; see README.md there.
"""

from __future__ import annotations

import json
import re
import shutil
import tomllib
from datetime import datetime
from pathlib import Path

# ring order, used for rows and turntables
FACINGS = ["south", "southeast", "east", "northeast", "north", "northwest", "west", "southwest"]
FACING_WORDS = {
    "south": "front view, facing straight toward the viewer",
    "southeast": "three-quarter front view, facing toward the viewer and to the right",
    "east": "side view, facing right",
    "northeast": "three-quarter back view, facing away from the viewer and to the right, back visible, face hidden",
    "north": "back view, facing straight away from the viewer, only the back is visible, face hidden",
    "northwest": "three-quarter back view, facing away from the viewer and to the left, back visible, face hidden",
    "west": "side view, facing left",
    "southwest": "three-quarter front view, facing toward the viewer and to the left",
    "": "same view as image 1",
}
MIRROR = {"west": "east", "southwest": "southeast", "northwest": "northeast"}
SHORT = {"s": "south", "se": "southeast", "e": "east", "ne": "northeast", "n": "north", "nw": "northwest", "w": "west", "sw": "southwest",
         "toward": "south", "away": "north", "right": "east", "left": "west"}
NAME = re.compile(r"[a-z0-9][a-z0-9_-]{0,40}")
TECH = "Exactly one subject, the whole body inside the frame. Flat solid bright green background, no shadow, no ground, no text."
KEY = ("Edit image 1: it is only a pose guide made of plain grey shapes. Replace every grey shape with the finished subject: {prompt} "
       "Real anatomy and surface detail in full color, no grey ball joints, no smooth mannequin parts, no blank face. "
       "Keep the pose, direction, position and size of image 1. {view}. {note}" + TECH)
TURN = ("Edit image 1: it is only a pose guide made of plain grey shapes. Replace every grey shape with the subject from image 2, seen from a "
        "different side: {view}. Image 2 shows only the design, colors, materials and equipment; do not copy its direction or pose. "
        "Keep the pose, direction, position and size of image 1. {prompt} "
        "The result must be: {view}. {note}" + TECH)


class ConceptError(ValueError):
    pass


def split_stem(stem: str) -> tuple[str, str]:
    """'hover_takeoff_east' -> ('hover_takeoff', 'east'); no facing at the end -> (stem, '')."""
    head, _, tail = stem.rpartition("_")
    if tail in FACINGS:
        return head, tail
    return ("", stem) if stem in FACINGS else (stem, "")


def facing_list(text: str) -> list[str]:
    out = []
    for t in text.lower().replace(" ", "").split(","):
        if t == "all":
            return list(FACINGS)
        f = SHORT.get(t, t)
        if f not in FACINGS:
            raise ConceptError(f"unknown facing {t!r}; use {', '.join(FACINGS)} (or s, se, e, ne, n, nw, w, sw)")
        out.append(f)
    return out


def meta(body: Path) -> dict:
    f = body / "wireframe.toml"
    try:
        return tomllib.loads(f.read_text(encoding="utf-8")) if f.exists() else {}
    except tomllib.TOMLDecodeError as e:
        raise ConceptError(f"{f}: {e}") from None


def bodies(root: Path) -> list[str]:
    return sorted(d.name for d in root.glob("*") if d.is_dir() and not d.name.startswith((".", "_")))


def anims(body: Path) -> list[str]:
    found = [d.name for d in body.glob("*") if d.is_dir() and any(d.glob("*.png"))]
    first = ["idle", "move", "attack"]
    return sorted(found, key=lambda a: (first.index(a) if a in first else len(first), a))


def frames(body: Path, anim: str, info: dict | None = None) -> list[dict]:
    """Every wireframe picture of one animation, in frame order and then facing order."""
    info = meta(body) if info is None else info
    order = info.get("anim", {}).get(anim, {}).get("order", [])
    out = []
    for f in (body / anim).glob("*.png"):
        frame, facing = split_stem(f.stem)
        out.append({"anim": anim, "frame": frame, "facing": facing, "wire": str(f)})
    return sorted(out, key=lambda j: (order.index(j["frame"]) if j["frame"] in order else len(order), j["frame"],
                                      FACINGS.index(j["facing"]) if j["facing"] else -1))


def key_of(job: dict) -> str:
    return "__".join(p for p in (job["anim"], job["frame"], job["facing"]) if p)


def check(body: Path) -> list[str]:
    """Problems in a wireframe folder, in plain words."""
    out = []
    if not anims(body):
        out.append("no animation folder with .png files in it")
    for d in body.glob("*"):
        if d.is_file() and d.suffix.lower() == ".png":
            out.append(f"{d.name}: put pictures inside an animation folder such as idle/")
    info = meta(body)
    for a in anims(body):
        js = frames(body, a, info)
        for j in js:
            stem = Path(j["wire"]).stem
            if not re.fullmatch(r"[a-z0-9_-]+", stem):
                out.append(f"{a}/{stem}: use small letters, digits, - and _ in names")
        have = {f: {j["facing"] for j in js if j["frame"] == f} for f in {j["frame"] for j in js}}
        widest = set().union(*have.values())
        for f, s in sorted(have.items()):
            if s != widest:
                out.append(f"{a}/{f}: missing {', '.join(x for x in FACINGS if x in widest - s)}")
        for f in info.get("anim", {}).get(a, {}).get("order", []):
            if f not in have:
                out.append(f"wireframe.toml: anim {a} lists frame {f}, which has no picture")
    return out


def build_prompt(subject: str, style: str, append: str | None, override: str | None) -> str:
    parts = [override] if override else [subject, style]
    if append:
        parts.append(append)
    return " ".join(p.strip().rstrip(".") + "." for p in parts if p and p.strip())


def note_for(job: dict, info: dict) -> str:
    """What the frame shows: the wireframe's own note, else the words of its file name."""
    n = info.get("notes", {}).get(job["anim"], {})
    n = n.get(job["frame"], "") if isinstance(n, dict) else str(n)
    if not n:
        words = re.sub(r"^\d+[_-]*", "", job["frame"]).replace("_", " ").replace("-", " ").strip()
        n = "" if words in ("", "stand") else f"Action: {job['anim']}, {words}"
    return n.rstrip(".") + ". " if n else ""


def plan(cfg: dict, wire_root: Path, out_root: Path, *, name: str | None, wireframe: str | None, opts: dict, now: datetime | None = None) -> dict:
    """The full plan. opts holds only what the user set; everything else comes from the wireframe, then config [concept]."""
    defaults = dict(cfg.get("concept", {}))
    preset = opts.get("preset")
    if preset:
        sets = cfg.get("concept_preset", {})
        if preset not in sets:
            raise ConceptError(f"no preset {preset!r}; presets: {', '.join(sets) or 'none'} (config/art.toml)")
        defaults.update(sets[preset])
    body_name = wireframe or defaults.get("wireframe", "human")
    if not NAME.fullmatch(body_name):
        raise ConceptError("wireframe: use small letters, digits, - and _")
    body = wire_root / body_name
    if not body.is_dir():
        raise ConceptError(f"no wireframe {body_name!r}; wireframes: {', '.join(bodies(wire_root))}")
    info = meta(body)

    def setting(k, fallback=None):
        v = opts.get(k)
        return v if v is not None else defaults.get(k, fallback)

    have = anims(body)
    want = str(setting("anim", "idle"))
    chosen = have if want == "all" else [a for a in want.replace(" ", "").split(",") if a]
    missing = [a for a in chosen if a not in have]
    if missing or not chosen:
        raise ConceptError(f"{body_name} has no animation {', '.join(missing)}; it has {', '.join(have) or 'none'}")
    jobs = [j for a in chosen for j in frames(body, a, info)]
    if setting("frames"):
        keep = set(str(setting("frames")).replace(" ", "").split(","))
        jobs = [j for j in jobs if j["frame"] in keep]
    if str(setting("facings", "all")) != "all":
        keep = set(facing_list(str(setting("facings"))))
        jobs = [j for j in jobs if j["facing"] in keep or not j["facing"]]
    if not jobs:
        raise ConceptError("nothing to draw: no wireframe picture matches those frames and facings")

    subject, style = info.get("subject", defaults.get("subject", "a game character")), str(setting("style", ""))
    prompt = build_prompt(subject, style, opts.get("append"), opts.get("override"))
    mirror = bool(setting("mirror", False))
    choices, seed = int(setting("choices", 4)), int(setting("seed", 1))
    size, colors, steps, lora = int(setting("size", 256)), int(setting("colors", 32)), int(setting("steps", 4)), float(setting("lora", 0.5))
    for ok, why in ((1 <= choices <= 8, "choices: 1 to 8"), (size in (64, 128, 256, 512), "size: 64, 128, 256 or 512"),
                    (2 <= colors <= 96, "colors: 2 to 96"), (1 <= steps <= 12, "steps: 1 to 12"), (0 <= lora <= 1.5, "lora: 0 to 1.5")):
        if not ok:
            raise ConceptError(why)

    # the key picture sets the design; every other picture of that design copies it
    key_facing = info.get("key_facing", "southeast")
    key = next((j for j in jobs if j["facing"] == key_facing), jobs[0])
    keys = {(j["anim"], j["frame"], j["facing"]) for j in jobs}
    for j in jobs:
        j["key"] = key_of(j)
        twin = (j["anim"], j["frame"], MIRROR.get(j["facing"]))
        # a mirrored view is never the key picture, and needs its twin in the plan
        j["mirror_of"] = key_of({"anim": twin[0], "frame": twin[1], "facing": twin[2]}) if mirror and j is not key and twin in keys else None
        view, note = FACING_WORDS[j["facing"]], note_for(j, info)
        j["prompt_key"] = KEY.format(prompt=prompt, view=view.capitalize(), note=note)
        j["prompt_turn"] = TURN.format(prompt=prompt, view=view.capitalize(), note=note)
    dup = {j["key"] for j in jobs if sum(x["key"] == j["key"] for x in jobs) > 1}
    if dup:
        raise ConceptError(f"two pictures have the same name: {', '.join(sorted(dup))}")

    stamp = (now or datetime.now()).strftime("%m%d-%H%M%S")
    name = name or f"{body_name}-{stamp}"
    if not NAME.fullmatch(name):
        raise ConceptError("name: use small letters, digits, - and _")
    folder = out_root / name
    p = {"name": name, "folder": str(folder), "wireframe": body_name, "anims": chosen, "prompt": prompt,
         "prompt_mode": "override" if opts.get("override") else ("append" if opts.get("append") else "default"),
         "choices": choices, "seed": seed, "size": size, "colors": colors, "steps": steps, "lora": lora, "mirror": mirror,
         "check": bool(setting("check", True)), "retries": int(setting("retries", 1)), "lock_palette": int(setting("lock_palette", 48)), "preset": preset,
         "fps": {a: info.get("anim", {}).get(a, {}).get("fps", 6) for a in chosen},
         "key": key["key"], "like": opts.get("like"), "jobs": jobs}
    p["images"] = choices * sum(1 for j in jobs if not j["mirror_of"])
    p["minutes"] = estimate(p)
    return p


def estimate(p: dict) -> int:
    """Rough: two to three minutes to load the models, 23 seconds a picture, 3 a check; a quarter of the pictures drawn again."""
    return max(1, round((150 + p["images"] * (23 * (1 + .25 * min(1, p["retries"])) + (3 if p["check"] else 0)) * max(1, p["steps"] / 4)) / 60))


def describe(p: dict, link: str) -> str:
    js = p["jobs"]
    fac = [f or "single view" for f in [*FACINGS, ""] if any(j["facing"] == f for j in js)]
    rows = [("name", p["name"]), ("wireframe", p["wireframe"]),
            ("animations", ", ".join(f"{a} ({len({j['frame'] for j in js if j['anim'] == a})} frames)" for a in p["anims"])),
            ("facings", ", ".join(fac)), ("choices", f"{p['choices']} designs"),
            ("images", f"{p['images']} to draw" + (f", {sum(1 for j in js if j['mirror_of']) * p['choices']} mirrored" if p["mirror"] else "")),
            ("time", f"about {p['minutes']} minutes"), ("size", f"{p['size']} x {p['size']} pixels, {p['colors']} colors"),
            ("shared colors", f"{p['lock_palette']} per design" if p["lock_palette"] else "off"), ("seed", p["seed"]), ("steps", p["steps"]),
            ("pixel style strength", p["lora"]), ("mirror", "on" if p["mirror"] else "off"), ("retries", f"{p['retries']} when the direction looks wrong"), ("Bonsai check", "on" if p["check"] else "off"),
            ("key picture", p["key"]), ("design copied from", p["like"] or "-"), ("preset", p["preset"] or "-"), ("prompt mode", p["prompt_mode"])]
    key = next(j for j in js if j["key"] == p["key"])
    out = ["SETTINGS", *(f"  {k:<21}{v}" for k, v in rows), "", "PROMPT", "  " + p["prompt"], "",
           "FULL TEXT SENT FOR THE KEY PICTURE" if not p["like"] else "FULL TEXT SENT FOR THE FIRST PICTURE",
           "  " + (key["prompt_turn"] if p["like"] else key["prompt_key"]), "", "FOLDER", "  " + link]
    return "\n".join(out)


def link(folder: Path, tty: bool) -> str:
    """A file link; in a real terminal it is clickable (Ctrl+click) and opens File Explorer."""
    uri = folder.resolve().as_uri()
    return f"\x1b]8;;{uri}\x1b\\{uri}\x1b]8;;\x1b\\" if tty else uri


def save(p: dict) -> Path:
    folder = Path(p["folder"])
    (folder / "images").mkdir(parents=True, exist_ok=True)
    f = folder / "concept.json"
    f.write_text(json.dumps(p, indent=1), encoding="utf-8", newline="\n")
    return f


def load(folder: Path) -> dict:
    f = folder / "concept.json"
    if not f.exists():
        raise ConceptError(f"no concept called {folder.name}; see hx art list")
    return json.loads(f.read_text(encoding="utf-8"))


def new_body(root: Path, name: str, like: str | None) -> Path:
    """An empty wireframe folder to fill in, or a copy of another body to edit."""
    if not NAME.fullmatch(name):
        raise ConceptError("name: use small letters, digits, - and _")
    body = root / name
    if body.exists():
        raise ConceptError(f"{name} already exists")
    if like:
        if like not in bodies(root):
            raise ConceptError(f"no wireframe {like!r}; wireframes: {', '.join(bodies(root))}")
        shutil.copytree(root / like, body)
        return body
    for a in ("idle", "move", "attack"):
        (body / a).mkdir(parents=True)
    (body / "wireframe.toml").write_text('subject = "describe the default subject here"\nkey_facing = "southeast"\n\n[anim.move]\n'
                                         '# order = ["1_first", "2_second"]   # only needed when file names do not sort in order\nfps = 6\n',
                                         encoding="utf-8", newline="\n")
    return body
