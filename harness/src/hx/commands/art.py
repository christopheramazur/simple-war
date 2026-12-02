"""hx art: make game sprites on this computer, for free (ComfyUI draws, code checks, Bonsai looks for damage).

  hx art list                                          the soldiers made so far
  hx art new <name> --from rust "dark slate armor"     a new outfit on the same body (uses the GPU, a few minutes)
  hx art walk <name> [--tries 6] [--rounds 2]          a four-frame walk (uses the GPU, 15 to 25 minutes)
  hx art join <name> [contactA=1003 ...]               rebuild the walk with the images you picked (seconds, no GPU)
  hx art sketch <name>                                 draw the pose guides only (no GPU)

walk writes choices.png (the best three images per pose, each labelled pose=number), walk.gif, the frames and
walk.json (speed and ground line) under <root>/chars/<name>/walk/. Exit 1 when a pose has no passing image.
Images that pass can still look wrong: a person picks the final ones. Only the trooper body is set up.
new and walk stop the normal Bonsai server while they run and start it again afterwards; they refuse when it is
busy or another hx art run is going. Settings: harness/config/art.toml. Engine: harness/art/walk.py.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tomllib
import urllib.error
import urllib.request
from pathlib import Path

from hx import localmodel, worker
from hx.output import FAIL, OK, Check, Result
from hx.paths import HARNESS_ROOT

HELP = "Local sprites: new outfit | walk | join | sketch | list (ComfyUI and Bonsai, no cloud)"
PID = "bonsai"
ENGINE = HARNESS_ROOT / "art" / "walk.py"
NEED_FREE_MIB = 10500
GPU = ("new", "walk")


def config() -> dict:
    return tomllib.loads((HARNESS_ROOT / "config" / "art.toml").read_text(encoding="utf-8"))


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    for a, h in (("list", "soldiers made so far"), ("new", "new outfit on an existing body"), ("walk", "make a four-frame walk"),
                 ("join", "rebuild the walk from picked images"), ("sketch", "draw the pose guides only")):
        sp = sub.add_parser(a, help=h)
        if a != "list":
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


def bonsai_busy() -> bool:
    try:
        with urllib.request.urlopen(localmodel.url(PID) + "/slots", timeout=3) as r:
            return any(s.get("is_processing") for s in json.loads(r.read()))
    except (urllib.error.URLError, OSError, ValueError):
        return False


def free_mib() -> int | None:
    used, total = localmodel.vram_used_mib(), localmodel.vram_total_mib()
    return None if used is None or total is None else total - used


def engine(cmd: list[str]) -> tuple[int, list[str]]:
    """Run the engine, showing progress on stderr as it goes."""
    lines: list[str] = []
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
                         env=dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONDONTWRITEBYTECODE="1"))
    try:
        for line in p.stdout:
            lines.append(line.rstrip())
            print(line.rstrip(), file=sys.stderr, flush=True)
            lock = worker.delegate_lock()
            if lock.exists():
                lock.touch()  # keeps the background worker off Bonsai during long runs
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
    chars = Path(cfg["root"]) / "chars"
    if args.action == "list":
        r.tables["soldiers"] = [{"name": d.name, "walk": "yes" if (d / "walk" / "walk.gif").exists() else "no"}
                                for d in sorted(chars.glob("*")) if (d / "base.png").exists()]
        r.data["folder"] = str(chars)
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


def with_gpu(r: Result, cmd: list[str]) -> tuple[int | None, list[str]]:
    """Run cmd with the normal Bonsai server out of the way, and put it back however the run ends."""
    lock = worker.delegate_lock()
    lock.parent.mkdir(parents=True, exist_ok=True)
    if worker.delegate_active() or bonsai_busy():
        r.checks.append(Check("gpu", FAIL, "Bonsai is busy, or another hx art run is going; try again later"))
        return None, []
    was_up = localmodel.alive(PID)
    lock.write_text("hx art")
    try:
        if was_up:
            localmodel.stop(PID)
        free = free_mib()
        if free is not None and free < NEED_FREE_MIB:
            r.checks.append(Check("gpu", FAIL, f"only {free} MiB of GPU memory is free, {NEED_FREE_MIB} needed; close other GPU programs"))
            return None, []
        return engine(cmd)
    finally:
        try:
            if was_up:
                ok, msg = localmodel.start(PID)
                r.checks.append(Check("bonsai restored", OK if ok else FAIL, msg))
        finally:
            lock.unlink(missing_ok=True)
