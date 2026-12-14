"""Qwen4 writes a new wireframe body (sw-vh75.9): write -> render -> look -> revise, keeping the best try.

A body is what harness/art/wireframes.py draws pose guides from: a function body(anim, i) returning parts
(limb / two / ball / box, in metres; x = the figure's left, y = up, z = the way it faces) plus ANIMS, the
frames of each animation. The model writes one as a small Python file; before it runs, an AST check refuses
anything but plain arithmetic, the helpers and a few builtins (no imports, no attribute tricks, no I/O).
wireframes.py loads files from art/wireframes/_bodies/ next to its built-in bodies.

Each round: the text model writes or revises the file; the engine renders the idle frame from four sides
(errors go back to the model); the vision model compares the renders with the brief and scores them 0-10
with the problems it sees; the next round gets the problems. The best-scoring version is kept and drawn.
Both calls use the vision profile (Qwen4 with its image reader also writes code), so the GPU is not swapped.
"""

from __future__ import annotations

import ast
import json
import re
import subprocess
import tempfile
from pathlib import Path

from hx.paths import HARNESS_ROOT

ENGINE = HARNESS_ROOT / "art" / "wireframes.py"
WIRES = HARNESS_ROOT / "art" / "wireframes"
BODIES_DIR = WIRES / "_bodies"
VIEWS = ("south", "southeast", "east", "north")
HELPERS = {"limb", "two", "ball", "box", "step", "add", "lerp", "ik", "MARK", "STEPS", "math"}
SAFE_BUILTINS = {"range", "len", "abs", "min", "max", "round", "enumerate", "zip", "list", "dict", "tuple", "float",
                 "int", "sum", "sorted", "reversed", "True", "False", "None"}
BANNED_CALLS = {"exec", "eval", "compile", "open", "getattr", "setattr", "delattr", "globals", "locals", "vars",
                "__import__", "input", "breakpoint", "memoryview", "type", "object", "super"}


class UnsafeBody(ValueError):
    pass


SAFE_ATTRS = {"append", "extend", "items", "keys", "values", "get", "copy", "pop", "index", "count", "insert"}


def check_source(src: str) -> None:
    """Refuse anything a pose function does not need. Raises UnsafeBody with the reason. Names must be the
    helpers, a few builtins or the file's own variables; attributes only list/dict methods and math.<name>."""
    tree = ast.parse(src)
    defined = {n.name for n in tree.body if isinstance(n, ast.FunctionDef)}
    if "body" not in defined:
        raise UnsafeBody("define def body(anim, i): returning a list of parts")
    if not any(isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "ANIMS" for t in n.targets)
               for n in tree.body):
        raise UnsafeBody("define ANIMS = {...} at the top level")
    own = set(defined)
    for n in ast.walk(tree):
        if isinstance(n, ast.Name) and isinstance(n.ctx, (ast.Store, ast.Del)):
            own.add(n.id)
        elif isinstance(n, ast.arg):
            own.add(n.arg)
    allowed = own | HELPERS | SAFE_BUILTINS
    for n in ast.walk(tree):
        if isinstance(n, (ast.Import, ast.ImportFrom, ast.Global, ast.Nonlocal, ast.With, ast.AsyncWith, ast.Try,
                          ast.ClassDef, ast.Lambda, ast.AsyncFunctionDef, ast.Await, ast.Yield, ast.YieldFrom)):
            raise UnsafeBody(f"{type(n).__name__} is not allowed in a body file")
        if isinstance(n, ast.Attribute):
            if n.attr.startswith("_") or not (n.attr in SAFE_ATTRS or (isinstance(n.value, ast.Name) and n.value.id == "math")):
                raise UnsafeBody(f"attribute .{n.attr} is not allowed (list/dict methods and math.<name> only)")
        if isinstance(n, ast.Name) and isinstance(n.ctx, ast.Load):
            if (n.id.startswith("_") and n.id != "_") or n.id not in allowed:
                raise UnsafeBody(f"name {n.id!r} is not available (helpers: {', '.join(sorted(HELPERS))})")
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in BANNED_CALLS:
            raise UnsafeBody(f"{n.func.id}() is not allowed")


def extract_code(text: str) -> str:
    m = re.search(r"```(?:python)?\s*\n(.*?)```", text, re.S)
    return (m.group(1) if m else text).strip() + "\n"


def example() -> str:
    """The built-in human body, as the model's worked example."""
    src = ENGINE.read_text(encoding="utf-8")
    a = src.index("def human(anim, i):")
    b = src.index("\ndef ", a + 10)
    helpers = src[src.index("def add(a, b):"):src.index("def human(anim, i):")]
    return helpers.strip() + "\n\n\n" + src[a:b].strip()


WRITE = """You write a wireframe body for Simple War's sprite pipeline: small 3D figures drawn as pose guides.

The helpers below already exist (do not redefine or import anything). Units are metres; x = the figure's left,
y = up, z = the way it faces; feet on y = 0. Parts: limb(p, q, r1, r2, tone), two(a, b, l1, l2, bend, r, tone)
(a two-segment limb with a knee/elbow), ball(p, r, tone), box(centre, size, tone, tilt); tone 0-255 shade, MARK
for the face marker. Worked example (the built-in human):

```python
{example}
```

Write ONE Python file that defines:
  ANIMS = {{"idle": ["stand"], "move": STEPS, "attack": ["1_ready", "2_strike"]}}   (adapt the frame names)
  def body(anim, i): ...  returning the list of parts for frame i of anim
No imports, no I/O, no attribute access except math.<function>. Reply with only the code in one ```python block.

The body to build: {brief}
"""

REVISE = """Revise this wireframe body so it matches the brief better. Brief: {brief}

Current code:
```python
{code}
```

Problems to fix: {problems}

Keep the same rules (helpers only, no imports, no I/O). Reply with only the full revised code in one ```python block."""

LOOK = """These are four views (south, southeast, east, north) of a pose-guide figure rendered from a body description.
Brief: {brief}

Score how well the figure matches the brief from 0 (nothing like it) to 10 (clearly it, well proportioned, readable
from every side). Reply with only JSON: {{"match": 0-10, "problems": ["short, concrete problem", "..."]}}"""


def render(name: str, src: str, python: str, out: Path) -> tuple[bool, str]:
    """Write the body file and render it with the engine into `out`; (ok, error text)."""
    BODIES_DIR.mkdir(parents=True, exist_ok=True)
    (BODIES_DIR / f"{name}.py").write_text(src, encoding="utf-8", newline="\n")
    p = subprocess.run([python, str(ENGINE), name, "--out", str(out)], capture_output=True, text=True, timeout=300)
    return p.returncode == 0, (p.stderr or p.stdout)[-1500:]


def author(name: str, brief: str, python: str, rounds: int = 3, call=None, look=None, log=print) -> dict:
    """call(prompt) -> text (writes code); look(prompt, [png bytes]) -> text (scores views)."""
    if call is None or look is None:
        from hx import llm

        def call(prompt):  # noqa: F811
            r = llm.call("vision", [{"role": "user", "content": prompt}], purpose="hx do wireframe-body", max_tokens=6000)
            if r.error:
                raise RuntimeError(r.error)
            return r.text

        def look(prompt, images):  # noqa: F811
            r = llm.call("vision", llm.with_images(prompt, images), purpose="hx do wireframe-body look", max_tokens=600)
            if r.error:
                raise RuntimeError(r.error)
            return r.text

    best, history, code, problems = None, [], None, ""
    for n in range(1, rounds + 1):
        prompt = WRITE.format(example=example(), brief=brief) if code is None else \
            REVISE.format(brief=brief, code=code, problems=problems)
        code = extract_code(call(prompt))
        try:
            check_source(code)
        except (UnsafeBody, SyntaxError) as e:
            problems = f"the code was refused: {e}"
            history.append({"round": n, "error": problems})
            log(f"round {n}: refused ({e})")
            continue
        with tempfile.TemporaryDirectory() as tmp:
            ok, err = render(name, code, python, Path(tmp))
            if not ok:
                problems = f"it failed to render: {err}"
                history.append({"round": n, "error": problems[:300]})
                log(f"round {n}: render failed")
                continue
            images = [(Path(tmp) / name / "idle" / f"stand_{v}.png").read_bytes() for v in VIEWS
                      if (Path(tmp) / name / "idle" / f"stand_{v}.png").exists()]
        text = look(LOOK.format(brief=brief), images)
        m = re.search(r"\{.*\}", text, re.S)
        verdict = json.loads(m.group(0)) if m else {"match": 0, "problems": ["no verdict"]}
        score = float(verdict.get("match", 0) or 0)
        problems = "; ".join(map(str, verdict.get("problems", []))) or "none named"
        history.append({"round": n, "match": score, "problems": verdict.get("problems", [])})
        log(f"round {n}: match {score:g}/10; {problems[:120]}")
        if best is None or score > best["match"]:
            best = {"round": n, "match": score, "code": code}
    if best is None:
        (BODIES_DIR / f"{name}.py").unlink(missing_ok=True)
        return {"ok": False, "history": history}
    BODIES_DIR.mkdir(parents=True, exist_ok=True)
    (BODIES_DIR / f"{name}.py").write_text(best["code"], encoding="utf-8", newline="\n")
    p = subprocess.run([python, str(ENGINE), name], capture_output=True, text=True, timeout=600)  # the real guides
    review = {"ok": p.returncode == 0, "name": name, "brief": brief, "best_round": best["round"],
              "match": best["match"], "history": history, "file": str(BODIES_DIR / f"{name}.py"),
              "guides": str(WIRES / name)}
    (BODIES_DIR / f"{name}.review.json").write_text(json.dumps(review, indent=1), encoding="utf-8")
    return review
