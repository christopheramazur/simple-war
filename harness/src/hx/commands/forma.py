"""hx forma: run forma, the headless modelling tool for props and hard-surface models (.glb for Godot).

  hx forma spec                                    the Forma-Pipe language reference (~500 tokens)
  hx forma spec --topic deform|curves|uv|remesh|scene
  hx forma eval --strict --scene --out assets/models/x/x.glb --render assets/models/x/x.png x.forma
  hx forma lint --json x.forma

Everything after `forma` goes to the pinned npm build (harness/tools/forma, forma-3d; GPL-3.0-or-later, used as a
tool only: nothing of it ships in the game). The first run installs it with `npm ci`. How to model with it:
.agents/skills/forma/SKILL.md. forma models and exports; it does not rig, animate or render sprites (Blender still
does that for hx art skin).
"""

from __future__ import annotations

import argparse
import shutil
import subprocess

from hx.output import FAIL, OK, Check, Result
from hx.paths import HARNESS_ROOT

HELP = "Run forma (headless modelling: Forma-Pipe scripts to .glb/.png/.svg) from the pinned npm build"
TOOL = HARNESS_ROOT / "tools" / "forma"
BIN = TOOL / "node_modules" / "forma-3d" / "bin" / "forma.mjs"


def add_args(p) -> None:
    p.add_argument("forma_args", nargs=argparse.REMAINDER, help="arguments for forma (spec, eval, render, draw, lint, inspect, ...)")


def ensure() -> str:
    """'' when forma is ready, else why not (installs it on first use)."""
    if BIN.is_file():
        return ""
    npm = shutil.which("npm")
    if npm is None:
        return "npm not found (install Node.js)"
    p = subprocess.run([npm, "ci", "--no-fund", "--no-audit"], cwd=TOOL, capture_output=True, text=True)
    return "" if p.returncode == 0 and BIN.is_file() else "npm ci failed: " + (p.stderr.strip().splitlines() or ["?"])[-1]


def run(args) -> Result:
    r = Result("forma")
    why = ensure()
    if why:
        r.checks.append(Check("install", FAIL, why))
        return r
    node = shutil.which("node")
    if node is None:
        r.checks.append(Check("node", FAIL, "node not found"))
        return r
    fargs = list(args.forma_args or [])
    if fargs[:1] == ["--"]:
        fargs = fargs[1:]
    if not fargs:
        fargs = ["--help"]
    p = subprocess.run([node, str(BIN), *fargs], capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = (p.stdout + ("\n" + p.stderr if p.stderr.strip() else "")).strip()
    if out:
        r.data["output"] = "\n  " + "\n  ".join(out.splitlines()[-200:])
    r.data["exit"] = p.returncode
    r.checks.append(Check("forma", OK if p.returncode == 0 else FAIL, f"exit {p.returncode}"))
    return r
