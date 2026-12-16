"""hx graph: the code knowledge graph (graphify, with GDScript support from harness/tools/graphify_gd).

  hx graph install                 install the pinned graphify CLI with the GDScript extractor (uv tool)
  hx graph doctor                  check the install: version, GDScript patch, graph age
  hx graph update                  rebuild graphify-out/ from the code (AST only, no LLM, ~15 s)
  hx graph def NAME                where NAME is defined (file:line)
  hx graph callers NAME [--depth N]   call sites into NAME;  callees NAME: calls out of it
  hx graph explain NAME            a node and its connections
  hx graph path A B                how two things connect
  hx graph query "question"        a scoped subgraph for a plain-language question
  hx graph outline FILE | importers FILE | tests NAME | god-nodes | affected NAME | cycles

Any other graphify command passes through. A query builds the graph first when graphify-out/graph.json is missing.
graphify is Apache-2.0 (https://github.com/Graphify-Labs/graphify), used as a tool only: nothing of it ships in
the game. graphify-out/ is not committed; each checkout builds its own.
"""

from __future__ import annotations

import argparse
import shutil
import subprocess

from hx.output import FAIL, OK, WARN, Check, Result
from hx.paths import HARNESS_ROOT, repo_root

HELP = "Code knowledge graph (graphify + GDScript): install, update, and def/callers/explain/path/query lookups"
TOOL = HARNESS_ROOT / "tools" / "graphify_gd"
PIN = "graphifyy==0.9.129"
CHECK_PATCH = (
    "from importlib.metadata import version; from graphify_gdscript.patch import apply; m = apply(); "
    "print(version('graphifyy')); print('missing:' + ','.join(m))"
)


def add_args(p) -> None:
    p.add_argument("graph_args", nargs=argparse.REMAINDER, help="install | doctor | update | any graphify command")


def _graphify() -> str | None:
    return shutil.which("graphify")


def _run(cmd: list[str], timeout: int = 1800) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=repo_root(), capture_output=True, text=True, encoding="utf-8",
                          errors="replace", timeout=timeout)


def _tail(p: subprocess.CompletedProcess, keep: int = 200) -> str:
    lines = [ln for ln in (p.stdout + "\n" + p.stderr).splitlines()
             if ln.strip() and "graphify.com" not in ln and not ln.startswith("Tip:")]
    return "\n  " + "\n  ".join(lines[-keep:]) if lines else ""


def install(r: Result) -> None:
    uv = shutil.which("uv")
    if uv is None:
        r.checks.append(Check("uv", FAIL, "uv not found (winget install astral-sh.uv)"))
        return
    p = _run([uv, "tool", "install", "--force", "--reinstall-package", "graphify-gdscript", PIN,
              "--with", str(TOOL)], timeout=900)
    r.checks.append(Check("install", OK if p.returncode == 0 else FAIL,
                          PIN if p.returncode == 0 else (p.stderr.strip().splitlines() or ["?"])[-1]))
    if p.returncode == 0:
        doctor(r)


def tool_python() -> str | None:
    uv = shutil.which("uv")
    if uv is None:
        return None
    p = subprocess.run([uv, "tool", "dir"], capture_output=True, text=True)
    if p.returncode != 0:
        return None
    from pathlib import Path

    d = Path(p.stdout.strip()) / "graphifyy"
    for exe in (d / "Scripts" / "python.exe", d / "bin" / "python"):
        if exe.is_file():
            return str(exe)
    return None


def doctor(r: Result) -> None:
    if _graphify() is None:
        r.checks.append(Check("graphify", FAIL, "not on PATH: run `hx graph install`"))
        return
    py = tool_python()
    if py is None:
        r.checks.append(Check("graphify env", FAIL, "graphify's uv tool environment not found: `hx graph install`"))
        return
    p = subprocess.run([py, "-c", CHECK_PATCH], capture_output=True, text=True, encoding="utf-8", errors="replace")
    if p.returncode != 0:
        r.checks.append(Check("gdscript", FAIL, "graphify_gdscript missing from graphify's env: `hx graph install`"))
        return
    version, missing = (p.stdout.strip().splitlines() + ["", ""])[:2]
    r.data["graphify"] = version
    gap = missing.removeprefix("missing:")
    r.checks.append(Check("gdscript", FAIL if gap else OK,
                          f"tables not found: {gap} (graphify moved them; see patch.py)" if gap else ".gd registered"))
    graph = repo_root() / "graphify-out" / "graph.json"
    r.checks.append(Check("graph", OK if graph.is_file() else WARN,
                          "graphify-out/graph.json" if graph.is_file() else "not built yet: `hx graph update`"))


def update(r: Result) -> None:
    exe = _graphify()
    if exe is None:
        r.checks.append(Check("graphify", FAIL, "not on PATH: run `hx graph install`"))
        return
    p = _run([exe, "update", "."])
    built = [ln for ln in p.stdout.splitlines() if "Rebuilt:" in ln]
    r.data["graph"] = built[-1].split("Rebuilt:", 1)[1].strip() if built else "?"
    r.checks.append(Check("update", OK if p.returncode == 0 else FAIL, f"exit {p.returncode}"))
    if p.returncode != 0:
        r.data["output"] = _tail(p, 40)


def run(args) -> Result:
    r = Result("graph")
    gargs = list(args.graph_args or [])
    if gargs[:1] == ["--"]:
        gargs = gargs[1:]
    verb = gargs[0] if gargs else "doctor"
    if verb == "install":
        install(r)
        return r
    if verb == "doctor":
        doctor(r)
        return r
    if verb == "update":
        update(r)
        return r
    exe = _graphify()
    if exe is None:
        r.checks.append(Check("graphify", FAIL, "not on PATH: run `hx graph install`"))
        return r
    if not (repo_root() / "graphify-out" / "graph.json").is_file():
        update(r)
        if r.exit_code:
            return r
    p = _run([exe, *gargs], timeout=600)
    r.raw = _tail(p).removeprefix("\n  ").replace("\n  ", "\n") or f"(no output, exit {p.returncode})"
    # graphify's lookups exit 3 for an ambiguous name; pass the code through.
    r.exit_override = p.returncode
    return r
