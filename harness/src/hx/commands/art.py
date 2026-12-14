"""hx art: make game sprites on this computer, for free (ComfyUI draws, code checks, the local model (Qwen4) looks for damage).

  hx art concept [name] --wireframe tank --append "desert colors"    start from scratch: a spread of designs in every facing
  hx art pick <concept> <design>                       final frames, sheet and GIFs of the design you chose (no GPU)
  hx art wireframe list | check | new <body> | draw    the pose guides concept uses (no GPU)
  hx art skin tank winter "white winter paint"         paint a 3D model and animate it in eight directions (GPU, 10 to 20 minutes)
  hx art skin tank winter --use body_east=2            use another painting from its choices.png (2 minutes, no GPU drawing)
  hx art touchup human-first --check                   which parts do the paintings of a skin show differently? (seconds, no GPU)
  hx art touchup human-first helmet "plain olive"      repaint one part of a skin, in every side it can be seen from (GPU, minutes)
  hx art touchup human-first --keep helmet-1 body_east=2   put the tries you like in and wrap again (2 minutes); --undo takes all touchups out
  hx art port quadruped_beast-touch-kept cindermole --package arena   a finished skin as sprite sheets in a game package (no GPU)
  hx art status                                        is a concept run working, stalled or stopped?
  hx art list                                          the soldiers and concepts made so far
  hx art new <name> --from rust "dark slate armor"     a new outfit on the same body (uses the GPU, a few minutes)
  hx art walk <name> [--tries 6] [--rounds 2]          a four-frame walk (uses the GPU, 15 to 25 minutes)
  hx art join <name> [contactA=1003 ...]               rebuild the walk with the images you picked (seconds, no GPU)
  hx art sketch <name>                                 draw the pose guides only (no GPU)

concept prints its prompt, settings and folder first (--dry-run stops there), shows progress, and can be stopped and
continued with --resume. Defaults: [concept] in config/art.toml. One column of choices.png is one design seen from all sides.

walk writes choices.png (the best three images per pose, each labelled pose=number), walk.gif, the frames and
walk.json (speed and ground line) under <root>/chars/<name>/walk/. Exit 1 when a pose has no passing image.
Images that pass can still look wrong: a person picks the final ones. walk only knows the trooper body.
skin paints a model from claude3d.py (human, tank, quadruped_beast, biped_beast, insect_beast; settings in art/skins.toml) from each side
and wraps the paintings on it, so details stay put while it moves. Running it again continues; more --tries adds paintings. Exit 1 when
no painting of a side passes the outline check; sides are chosen so that they agree in color, and worst_parts names what still differs (fix
the words first, then hx art touchup); look at choices.png, then use --use or more --tries. Text replaces the whole description.
touchup repaints one part (parts in art/parts.toml) in the flat paintings; nothing outside the part changes, and one wrap carries it to every
frame. It stops after drawing: look at compare.png, then --keep (without views it keeps the best try that passed). It is good at
removing or unifying markings, not at adding detail. --bonsai adds Bonsai's opinion, which is only a tie-break.
new, walk, skin, touchup and concept hold the whole GPU through the lease broker (hx.gpu; `hx llm status` shows it): the normal local
model server (Qwen4) is stopped while they run and started again afterwards; they refuse, saying who holds the card and why, when it is
busy, leased by another process or another hx art run is going. Blender steps hold a smaller blender-job lease. Settings: harness/config/art.toml. Engine: harness/art/walk.py.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import tomllib
from pathlib import Path

from hx import concept, gpu, localmodel
from hx.output import FAIL, OK, Check, Result
from hx.paths import HARNESS_ROOT, repo_root

HELP = "Local sprites: concept | pick | skin | touchup | wireframe | new outfit | walk | join | sketch | list (ComfyUI and Qwen4, no cloud)"
ENGINE = HARNESS_ROOT / "art" / "walk.py"
CONCEPT_ENGINE = HARNESS_ROOT / "art" / "concept.py"
WIRE_ENGINE = HARNESS_ROOT / "art" / "wireframes.py"
SKIN_ENGINE = HARNESS_ROOT / "art" / "skin.py"
TOUCH_ENGINE = HARNESS_ROOT / "art" / "touchup.py"
PORT_ENGINE = HARNESS_ROOT / "art" / "port.py"
PARTS = HARNESS_ROOT / "art" / "parts.toml"
SKINS = HARNESS_ROOT / "art" / "skins.toml"
WIRES = HARNESS_ROOT / "art" / "wireframes"
GPU = ("new", "walk")


def config() -> dict:
    return tomllib.loads((HARNESS_ROOT / "config" / "art.toml").read_text(encoding="utf-8"))


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    add_concept_args(sub)
    for a, h in (("status", "is a concept run working, stalled or stopped?"), ("list", "soldiers and concepts made so far"), ("new", "new outfit on an existing body"), ("walk", "make a four-frame walk"),
                 ("join", "rebuild the walk from picked images"), ("sketch", "draw the pose guides only")):
        sp = sub.add_parser(a, help=h)
        if a not in ("list", "status"):
            sp.add_argument("name", help="soldier name: small letters, digits, - and _")
        if a == "new":
            sp.add_argument("text", help="what the outfit looks like")
            sp.add_argument("--from", dest="source", default="rust", help="soldier whose body to reuse (default rust)")
        if a in GPU:
            sp.add_argument("--tries", type=int, default=4 if a == "new" else 6, help="images per pose (per round for walk)")
        if a == "walk":
            sp.add_argument("--rounds", type=int, default=2, help="extra rounds only for poses with no passing image (default 2)")
        if a == "join":
            sp.add_argument("picks", nargs="*", metavar="pose=number", help="numbers from choices.png; others keep the top choice")
        sp.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
        sp.add_argument("-v", "--verbose", action="store_true", default=argparse.SUPPRESS)


def shared(sp) -> None:
    sp.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
    sp.add_argument("-v", "--verbose", action="store_true", default=argparse.SUPPRESS)


def add_concept_args(sub) -> None:
    c = sub.add_parser("concept", help="start from scratch: a spread of designs in every facing")
    c.add_argument("name", nargs="?", help="concept name (default: wireframe plus the time)")
    c.add_argument("--wireframe", help="body folder to pose from; see hx art wireframe list")
    words = c.add_mutually_exclusive_group()
    words.add_argument("--append", metavar="TEXT", help="add to the default prompt")
    words.add_argument("--override", metavar="TEXT", help="replace the default subject and style")
    c.add_argument("--style", metavar="TEXT", help="replace only the style part of the default prompt")
    c.add_argument("--preset", help="a [concept_preset.NAME] from config/art.toml (quick, full)")
    c.add_argument("--anim", help="animation folders, comma separated, or all (default idle)")
    c.add_argument("--facings", help="comma separated: s,se,e,ne,n,nw,w,sw or all")
    c.add_argument("--frames", help="only these frames, comma separated")
    c.add_argument("--choices", type=int, help="designs to make")
    c.add_argument("--size", type=int, help="sprite size in pixels: 64, 128, 256, 512")
    c.add_argument("--colors", type=int, help="colors per image")
    c.add_argument("--lock-palette", type=int, help="shared colors per design; 0 turns it off")
    c.add_argument("--steps", type=int, help="drawing steps (4 is what the model is made for)")
    c.add_argument("--lora", type=float, help="pixel style strength")
    c.add_argument("--seed", type=int, help="another number gives other designs")
    c.add_argument("--retries", type=int, choices=range(0, 4), help="draw again when the direction looks wrong")
    c.add_argument("--mirror", action=argparse.BooleanOptionalAction, default=None, help="make left views by flipping right views")
    c.add_argument("--check", action=argparse.BooleanOptionalAction, default=None, help="Bonsai looks for damage")
    c.add_argument("--like", metavar="CONCEPT:DESIGN|PICTURE", help="copy a design you already have, for example to animate it")
    c.add_argument("--dry-run", action="store_true", help="print the prompt and settings, draw nothing")
    c.add_argument("--resume", action="store_true", help="continue a stopped concept (give its name)")
    c.add_argument("--open", action="store_true", help="open the folder in File Explorer")
    shared(c)
    k = sub.add_parser("pick", help="final frames, sheet and GIFs of one design")
    k.add_argument("name")
    k.add_argument("design", type=int)
    k.add_argument("swaps", nargs="*", metavar="picture=design", help="take one picture from another design")
    shared(k)
    q = sub.add_parser("skin", help="paint a 3D model and animate it in eight directions")
    q.add_argument("subject", help="human, tank, quadruped_beast, biped_beast or insect_beast")
    q.add_argument("look", help="name of this look: small letters, digits, - and _")
    q.add_argument("text", nargs="?", help="what it looks like (default: the subject's text in art/skins.toml)")
    q.add_argument("--tries", type=int, help="paintings per side (default 2)")
    q.add_argument("--seed", type=int, help="another number gives other paintings (default 7)")
    q.add_argument("--use", nargs="+", metavar="view=try", help="use these paintings from choices.png; the others keep the check's choice")
    q.add_argument("--dry-run", action="store_true", help="print the settings, draw nothing")
    shared(q)
    o = sub.add_parser("port", help="a finished skin as sprite sheets in a game package")
    o.add_argument("skin", help="subject-look, as in hx art list")
    o.add_argument("name", help="sprite name in the package: small letters, digits and _")
    o.add_argument("--package", default="arena", help="package folder under data/packages (default arena)")
    o.add_argument("--scale", type=float, default=0.5, help="size of the 256 px frames in the game (default 0.5)")
    o.add_argument("--fps", type=int, default=8)
    o.add_argument("--layers", action="store_true", help="the body and its weapon as separate sheets (run hx art layers first)")
    shared(o)
    y = sub.add_parser("layers", help="render a finished skin's body and weapon apart, for swappable kit")
    y.add_argument("skin", help="subject-look, as in hx art list")
    shared(y)
    u = sub.add_parser("touchup", help="repaint one part of a skin")
    u.add_argument("skin", help="subject-look, as in hx art list")
    u.add_argument("part", nargs="?", help="a part from art/parts.toml")
    u.add_argument("text", nargs="?", help="what the part looks like")
    u.add_argument("--views", nargs="+", metavar="view", help="only these sides, such as body_east")
    u.add_argument("--tries", type=int, default=3)
    u.add_argument("--seed", type=int, default=101)
    u.add_argument("--bonsai", action="store_true", help="Bonsai compares before and after")
    u.add_argument("--keep", nargs="+", metavar="touchup", help="use a touchup's tries and wrap again; add view=try to choose, 0 leaves a side as it is")
    u.add_argument("--check", action="store_true", help="only compare the paintings with each other")
    u.add_argument("--undo", action="store_true", help="take all touchups out and wrap again")
    shared(u)
    wf = sub.add_parser("wireframe", help="the pose guides: list, check, new, draw")
    wf.add_argument("what", choices=("list", "check", "new", "draw"))
    wf.add_argument("body", nargs="?")
    wf.add_argument("--like", help="new: start from a copy of this body")
    shared(wf)


def bar(line: str) -> str:
    """'PROGRESS 3 32 640 label' as a progress bar."""
    _, done, total, left, *label = line.split(" ")
    d, t, s = int(done), max(1, int(total)), int(left)
    full = round(24 * d / t)
    eta = "" if s < 0 or d >= t else f", about {max(1, round(s / 60))} min left"
    return f"[{'#' * full}{'.' * (24 - full)}] {d}/{t} {' '.join(label)}{eta}"


def show(line: str) -> None:
    if not line.startswith("PROGRESS "):
        if not line.startswith("SUMMARY "):
            print(line, file=sys.stderr, flush=True)
        return
    text = bar(line)
    if sys.stderr.isatty():  # redraw in place
        print("\r\x1b[2K" + text, end="\n" if line.split(" ")[1] == line.split(" ")[2] else "", file=sys.stderr, flush=True)
    else:
        print(text, file=sys.stderr, flush=True)


def engine(cmd: list[str]) -> tuple[int, list[str]]:
    """Run the engine, showing progress on stderr as it goes."""
    lines: list[str] = []
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
                         env=dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONDONTWRITEBYTECODE="1"))
    try:
        for line in p.stdout:
            lines.append(line.rstrip())
            show(line.rstrip())
        return p.wait(), lines
    finally:
        if p.poll() is None:
            p.terminate()


def command(args, cfg: dict) -> list[str]:
    cmd = [cfg["python"], str(ENGINE), args.action, args.name]
    if args.action == "new":
        cmd += ["--from", args.source, "--text", args.text]
    if args.action in GPU:
        cmd += ["--tries", str(args.tries)]
    if args.action == "walk":
        cmd += ["--rounds", str(args.rounds)]
    if args.action == "join":
        cmd += args.picks
    return cmd


def problem(args, chars: Path) -> str | None:
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,30}", args.name):
        return "name: use small letters, digits, - and _"
    if args.action == "new":
        if (chars / args.name / "base.png").exists():
            return f"{args.name} already exists; pick another name"
        if not (chars / args.source / "base.png").exists():
            return f"no soldier called {args.source}; see hx art list"
    elif not (chars / args.name / "base.png").exists():
        return f"no soldier called {args.name}; see hx art list"
    if args.action == "join":
        if not (chars / args.name / "walk" / "result.json").exists():
            return f"no walk made yet; run hx art walk {args.name}"
        if any(not re.fullmatch(r"(contactA|passA|contactB|passB)=\d+", p) for p in args.picks):
            return "picks look like contactA=1003; poses are contactA, passA, contactB, passB"
    if args.action in GPU and not 1 <= args.tries <= 20:
        return "--tries: 1 to 20"
    if args.action == "walk" and not 1 <= args.rounds <= 4:
        return "--rounds: 1 to 4"
    return None


def run(args) -> Result:
    r = Result(f"art {args.action}")
    cfg = config()
    if args.action == "status":
        return run_status(cfg, r)
    if args.action == "concept":
        return run_concept(args, cfg, r)
    if args.action == "pick":
        return run_pick(args, cfg, r)
    if args.action == "wireframe":
        return run_wireframe(args, cfg, r)
    if args.action == "skin":
        return run_skin(args, cfg, r)
    if args.action == "touchup":
        return run_touchup(args, cfg, r)
    if args.action == "port":
        return run_port(args, cfg, r)
    if args.action == "layers":
        return run_layers(args, cfg, r)
    chars = Path(cfg["root"]) / "chars"
    if args.action == "list":
        r.tables["soldiers"] = [{"name": d.name, "walk": "yes" if (d / "walk" / "walk.gif").exists() else "no"}
                                for d in sorted(chars.glob("*")) if (d / "base.png").exists()]
        done = Path(cfg["root"]) / "concepts"
        r.tables["concepts"] = [{"name": d.name, "spread": "yes" if (d / "results.json").exists() else "not finished",
                                 "picked": "yes" if (d / "picked.json").exists() else "no"}
                                for d in sorted(done.glob("*")) if (d / "concept.json").exists()]
        r.tables["skins"] = [{"name": d.name, "finished": "yes" if (d / "result.json").exists() else "no"}
                             for d in sorted((Path(cfg["root"]) / "skins").glob("*")) if (d / "job.json").exists()]
        r.data["folder"] = str(cfg["root"])
        return r
    bad = problem(args, chars)
    if bad:
        r.checks.append(Check("request", FAIL, bad))
        r.exit_override = 2
        return r
    if args.action in GPU:
        code, lines = with_gpu(r, command(args, cfg))
    else:
        code, lines = engine(command(args, cfg))
    if code is None:
        return r
    for line in lines:
        if line.startswith("SUMMARY "):
            r.data.update(json.loads(line[8:]))
    if args.action == "new":
        r.data["base"] = str(chars / args.name / "base.png")
    elif args.action != "sketch":
        r.data.setdefault("gif", str(chars / args.name / "walk" / "walk.gif"))
    r.checks.append(Check("run", OK if code == 0 else FAIL, "" if code == 0 else
                          (f"no passing image for {', '.join(r.data['failed_poses'])}" if r.data.get("failed_poses") else (lines[-1] if lines else "no output")[:300])))
    return r


def refuse(r: Result, why: str) -> Result:
    r.checks.append(Check("request", FAIL, why))
    r.exit_override = 2
    return r


def like_file(text: str, concepts: Path) -> Path:
    """--like: a picture on disk, or concept:design (that design's key picture)."""
    f = Path(text)
    if f.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp"):
        if not f.is_file():
            raise concept.ConceptError(f"no picture {text}")
        return f.resolve()
    name, _, design = text.partition(":")
    if not concept.NAME.fullmatch(name) or not design.isdigit():
        raise concept.ConceptError("--like takes a picture file or concept:design, such as tank-1203:2")
    raw = concepts / name / "images" / f"{concept.load(concepts / name)['key']}__d{design}_raw.png"
    if not raw.exists():
        raise concept.ConceptError(f"{name} has no design {design}")
    return raw


OPTS = ("append", "override", "style", "preset", "anim", "facings", "frames", "choices", "size", "colors", "lock_palette", "steps", "lora",
        "seed", "mirror", "check", "like", "retries")


def run_concept(args, cfg: dict, r: Result) -> Result:
    concepts = Path(cfg["root"]) / "concepts"
    opts = {k: getattr(args, k) for k in OPTS if getattr(args, k) is not None}
    try:
        if args.resume:
            if not args.name or not concept.NAME.fullmatch(args.name):
                return refuse(r, "--resume needs the concept's name")
            if opts or args.wireframe:
                return refuse(r, "--resume keeps the saved settings; leave the other options out")
            plan = concept.load(concepts / args.name)
        else:
            plan = concept.plan(cfg, WIRES, concepts, name=args.name, wireframe=args.wireframe, opts=opts)
            if (Path(plan["folder"]) / "concept.json").exists():
                return refuse(r, f"{plan['name']} already exists; pick another name, or continue it with --resume")
            if args.like:
                plan["like_file"] = str(like_file(args.like, concepts))
    except concept.ConceptError as e:
        return refuse(r, str(e))
    folder = Path(plan["folder"])
    if not args.dry_run and not args.resume:
        concept.save(plan)  # the folder exists before the link is printed
    print(concept.describe(plan, concept.link(folder, sys.stderr.isatty())), file=sys.stderr, flush=True)
    r.data.update({"concept": plan["name"], "folder": str(folder), "images": plan["images"]})
    if args.dry_run:
        r.data["dry_run"] = "nothing drawn"
        return r
    if args.open and hasattr(os, "startfile"):
        os.startfile(folder)
    code, lines = with_gpu(r, [cfg["python"], str(CONCEPT_ENGINE), "run", str(folder)])
    if code is None:
        r.data["continue_with"] = f"hx art concept {plan['name']} --resume"
        return r
    for line in lines:
        if line.startswith("SUMMARY "):
            s = json.loads(line[8:])
            r.tables["designs"] = s.pop("designs", [])
            r.data.update(s)
    r.checks.append(Check("run", OK if code == 0 else FAIL, "" if code == 0 else
                          (f"{r.data['failed']} pictures failed; run again with --resume" if r.data.get("failed") else (lines[-1] if lines else "no output")[:300])))
    return r


def run_skin(args, cfg: dict, r: Result) -> Result:
    subjects = tomllib.loads(SKINS.read_text(encoding="utf-8"))
    if args.subject not in subjects:
        return refuse(r, f"no subject {args.subject!r}; there are: {', '.join(subjects)}")
    if not concept.NAME.fullmatch(args.look):
        return refuse(r, "look: use small letters, digits, - and _")
    if args.tries is not None and not 1 <= args.tries <= 20:
        return refuse(r, "--tries: 1 to 20")
    if any(not re.fullmatch(r"[a-z]+_(south|east|north|west|top)=\d{1,2}", u) for u in args.use or []):
        return refuse(r, "--use looks like body_east=2")
    folder = Path(cfg["root"]) / "skins" / f"{args.subject}-{args.look}"
    f = folder / "job.json"
    r.data["folder"] = str(folder)
    if f.exists():
        job = json.loads(f.read_text(encoding="utf-8"))
        if args.text or args.seed is not None:
            return refuse(r, f"{folder.name} already exists; its text and seed are fixed, pick another look name")
        job["tries"] = max(job["tries"], args.tries or 0)
    else:
        if args.use:
            return refuse(r, f"no paintings for {folder.name} yet; run it without --use first")
        job = {**subjects[args.subject], "subject": args.subject, "tries": args.tries or 2, "seed": 7 if args.seed is None else args.seed}
        job["text"] = args.text or job["text"]
    r.data.update({"text": job["text"], "tries": job["tries"]})
    if args.dry_run:
        r.data["dry_run"] = "nothing drawn"
        return r
    base = [cfg["python"], str(SKIN_ENGINE)]
    if not args.use:
        folder.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps(job, indent=1), encoding="utf-8", newline="\n")
        code, lines = with_blender(r, [*base, "views", str(folder)])
        if code == 0:
            code, lines = with_gpu(r, [*base, "paint", str(folder)])
        if code is None:
            return r
        if code:
            r.checks.append(Check("paint", FAIL, (lines[-1] if lines else "no output")[:300]))
            return r
    code, lines = with_blender(r, [*base, "finish", str(folder), *(args.use or [])])
    if code is None:
        return r
    if code:
        r.checks.append(Check("finish", FAIL, (lines[-1] if lines else "no output")[:300]))
        return r
    for line in lines:
        if line.startswith("SUMMARY "):
            r.data.update(json.loads(line[8:]))
    bad = r.data.get("bad_views", [])
    r.data["choices"] = str(folder / "choices.png")
    r.checks.append(Check("outline check", FAIL if bad else OK, f"no good painting of {', '.join(bad)}; see choices.png" if bad else ""))
    return r


def run_port(args, cfg: dict, r: Result) -> Result:
    """Sheets into data/packages/<package>/art/sprites, their asset IDs into the manifest; data["sprite"] is the
    template's `sprite` block to paste into its JSON (hand-formatted files are not rewritten)."""
    skin = Path(cfg["root"]) / "skins" / args.skin
    pkg = repo_root() / "data" / "packages" / args.package
    if not (skin / "sprites").is_dir():
        return refuse(r, f"no finished skin called {args.skin}; see hx art list")
    if not re.fullmatch(r"[a-z0-9_]+", args.name):
        return refuse(r, "name: small letters, digits and _")
    if not (pkg / "manifest.json").exists():
        return refuse(r, f"no package {args.package} under data/packages")
    if not 0.1 <= args.scale <= 1.0:
        return refuse(r, "--scale: 0.1 to 1")
    cmd = [cfg["python"], str(PORT_ENGINE), str(skin), str(pkg), args.name, "--scale", str(args.scale), "--fps", str(args.fps)]
    code, lines = engine(cmd + (["--layers"] if getattr(args, "layers", False) else []))
    if code != 0 or not lines:
        r.checks.append(Check("port", FAIL, (lines[-1] if lines else "no output")[:300]))
        return r
    block = json.loads(lines[-1])
    man_file = pkg / "manifest.json"
    man = json.loads(man_file.read_text(encoding="utf-8"))
    assets = man.setdefault("assets", {})
    for aid in list(block["anims"].values()) + [a for lay in block.get("layers", []) for a in lay["anims"].values()]:
        assets[aid] = f"art/sprites/{aid.removeprefix('sprite_')}.png"
    man_file.write_text(json.dumps(man, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    r.data["sprite"] = block
    r.checks.append(Check("port", OK, f"{len(block['anims'])} sheets, {block['w']}x{block['h']} px frames"))
    return r


def run_layers(args, cfg: dict, r: Result) -> Result:
    """Body and weapon as separate frames under <skin>/sprites/<subject>.body and .<part>, for hx art port --layers."""
    folder = Path(cfg["root"]) / "skins" / args.skin
    if not re.fullmatch(r"[a-z0-9_-]+", args.skin) or not (folder / "result.json").exists():
        return refuse(r, f"no finished skin {args.skin!r}; see hx art list")
    r.data["folder"] = str(folder)
    code, lines = with_blender(r, [cfg["python"], str(SKIN_ENGINE), "layers", str(folder)])
    if code is None:
        return r
    summary = next((x for x in reversed(lines) if x.startswith("SUMMARY ")), None)
    if code != 0 or summary is None:
        r.checks.append(Check("layers", FAIL, (lines[-1] if lines else "no output")[:300]))
        return r
    r.data.update(json.loads(summary[len("SUMMARY "):]))
    r.checks.append(Check("layers", OK, f"next: hx art port {args.skin} <name> --layers"))
    return r


def run_touchup(args, cfg: dict, r: Result) -> Result:
    folder = Path(cfg["root"]) / "skins" / args.skin
    if not re.fullmatch(r"[a-z0-9_-]+", args.skin) or not (folder / "result.json").exists():
        return refuse(r, f"no finished skin {args.skin!r}; see hx art list")
    base = [cfg["python"], str(TOUCH_ENGINE)]
    r.data["folder"] = str(folder)

    def step(*cmd, gpu=None, blender=False):
        """True when the engine ran; its SUMMARY goes into the result. gpu: the profile to hold exclusively."""
        code, lines = (with_gpu(r, list(cmd), gpu) if gpu else with_blender(r, list(cmd)) if blender else engine(list(cmd)))
        if code is None:
            return False
        for line in lines:
            if line.startswith("SUMMARY "):
                r.data.update(json.loads(line[8:]))
        if code:
            r.checks.append(Check("touchup", FAIL, (lines[-1] if lines else "no output")[:300]))
        return code == 0

    def wrap():
        if step(cfg["python"], str(SKIN_ENGINE), "finish", str(folder), blender=True):
            r.checks.append(Check("wrap", OK, ""))
        return r

    if args.check:
        if step(*base, "check", str(folder)):
            r.tables["worst"] = r.data.pop("worst")
        return r
    if args.undo:
        return wrap() if step(*base, "undo", str(folder)) else r
    if args.keep:
        tid, *picks = args.keep
        if not (folder / "touchup" / tid / "judged.json").exists():
            return refuse(r, f"no finished touchup {tid!r} in {folder / 'touchup'}")
        if any(not re.fullmatch(r"[a-z]+_(south|east|north|west|top)=\d{1,2}", w) for w in picks):
            return refuse(r, "picks look like body_east=2")
        return wrap() if step(*base, "keep", str(folder), tid, *picks) else r
    if not args.part or not args.text:
        return refuse(r, "give a part and what it looks like (or --check, --keep, --undo)")
    if not 1 <= args.tries <= 20:
        return refuse(r, "--tries: 1 to 20")
    subject = json.loads((folder / "job.json").read_text(encoding="utf-8"))["subject"]
    known = tomllib.loads(PARTS.read_text(encoding="utf-8")).get(subject, {})
    if known and args.part not in known:
        return refuse(r, f"no part {args.part!r}; there are: {', '.join(known)}")
    n = 1
    while (folder / "touchup" / f"{args.part}-{n}").exists():
        n += 1
    tid = f"{args.part}-{n}"
    t = {"id": tid, "part": args.part, "text": args.text, "views": args.views, "tries": args.tries, "seed": args.seed, "bonsai": args.bonsai}
    (folder / "touchup" / tid).mkdir(parents=True)
    (folder / "touchup" / tid / "job.json").write_text(json.dumps(t, indent=1), encoding="utf-8", newline="\n")
    r.data["touchup"] = tid
    if step(*base, "draw", str(folder), tid, gpu="comfy") and step(*base, "judge", str(folder), tid, gpu="vision" if args.bonsai else None):
        r.checks.append(Check("touchup", OK, f"look at compare.png, then: hx art touchup {args.skin} --keep {tid}"))
    return r


def run_status(cfg: dict, r: Result) -> Result:
    files = sorted((Path(cfg["root"]) / "concepts").glob("*/progress.json"), key=lambda f: f.stat().st_mtime)
    art = [le for le in gpu.broker().leases() if le.purpose.startswith("hx art")]
    r.data["gpu_used_mib"], r.data["art_run_active"] = localmodel.vram_used_mib(), ", ".join(le.who() for le in art) or False
    if not files:
        r.data["concept"] = "no unfinished run"
        return r
    f = files[-1]
    try:
        p = json.loads(f.read_text(encoding="utf-8"))
    except ValueError:
        r.data["concept"] = "busy writing; try again"
        return r
    quiet = round(time.time() - p["updated"])
    r.data.update({"concept": f.parent.name, "working_on": p["label"], "pictures": f"{p['done']} of {p['total']}", "seconds_since_last_step": quiet,
                   "folder": str(f.parent)})
    if not art:
        r.checks.append(Check("run", FAIL, f"stopped; continue with: hx art concept {f.parent.name} --resume"))
    elif quiet > p["limit"]:
        r.checks.append(Check("run", FAIL, f"stalled: no step for {quiet // 60} minutes"))
    else:
        r.checks.append(Check("run", OK, "working"))
    return r


def run_pick(args, cfg: dict, r: Result) -> Result:
    folder = Path(cfg["root"]) / "concepts" / args.name
    if not concept.NAME.fullmatch(args.name) or not (folder / "concept.json").exists():
        return refuse(r, f"no concept called {args.name}; see hx art list")
    if any(not re.fullmatch(r"[a-z0-9_-]+=\d+", s) for s in args.swaps):
        return refuse(r, "swaps look like idle__stand__east=3")
    code, lines = engine([cfg["python"], str(CONCEPT_ENGINE), "pick", str(folder), str(args.design), *args.swaps])
    r.data["final"] = str(folder / "final")
    r.checks.append(Check("pick", OK if code == 0 else FAIL, "" if code == 0 else (lines[-1] if lines else "no output")[:300]))
    return r


def run_wireframe(args, cfg: dict, r: Result) -> Result:
    try:
        if args.what == "new":
            if not args.body:
                return refuse(r, "give the new body a name")
            r.data["folder"] = str(concept.new_body(WIRES, args.body, args.like))
        elif args.what == "draw":
            code, lines = engine([cfg["python"], str(WIRE_ENGINE), *([args.body] if args.body else [])])
            r.checks.append(Check("draw", OK if code == 0 else FAIL, "" if code == 0 else (lines[-1] if lines else "")[:300]))
        else:
            names = [args.body] if args.body else concept.bodies(WIRES)
            for n in names:
                if n not in concept.bodies(WIRES):
                    return refuse(r, f"no wireframe {n!r}")
                if args.what == "check":
                    bad = concept.check(WIRES / n)
                    r.checks.append(Check(n, FAIL if bad else OK, "; ".join(bad)[:400]))
            if args.what == "list":
                r.tables["wireframes"] = [{"body": n, "anims": ", ".join(f"{a} {len({j['frame'] for j in concept.frames(WIRES / n, a)})}f" for a in concept.anims(WIRES / n)),
                                           "pictures": sum(len(concept.frames(WIRES / n, a)) for a in concept.anims(WIRES / n))} for n in names]
                r.data["folder"] = str(WIRES)
    except concept.ConceptError as e:
        return refuse(r, str(e))
    return r


def with_gpu(r: Result, cmd: list[str], profile: str = "comfy", exclusive: bool = True) -> tuple[int | None, list[str]]:
    """Run cmd holding a GPU lease on `profile` (config/llm.toml). Exclusive (the default, for ComfyUI and the vision
    model the engines start themselves): the broker stops the normal local model if it is idle and the harness started
    it, refuses with the holder and the reason otherwise, and starts it again however the run ends. (None, []) when
    refused; the refusal is a check on r."""
    b = gpu.broker()
    try:
        lease = b.acquire(profile, f"hx {r.verb}", exclusive=exclusive, mode="reserve", restore=True)
    except gpu.Refused as e:
        r.checks.append(Check("gpu", FAIL, e.reason))
        return None, []
    try:
        return engine(cmd)
    finally:
        for name, ok, msg in b.release(lease):
            r.checks.append(Check(f"{name} restored", OK if ok else FAIL, msg))


def with_blender(r: Result, cmd: list[str]) -> tuple[int | None, list[str]]:
    """A Blender step (skin views, finish, layers): a shared blender-job lease, so it shows in hx llm status and an
    exclusive run can't start under it; servers are stopped only if VRAM is short."""
    return with_gpu(r, cmd, "blender-job", exclusive=False)
