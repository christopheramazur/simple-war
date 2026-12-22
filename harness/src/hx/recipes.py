"""hx do: run a recipe from config/recipes.toml step by step (sw-vh75.9). See that file for the format.

A run keeps its variables and finished steps in data/do/<run>.json, so a stopped or failed run continues with
`hx do --resume <run>`. Every step prints what it runs and why it waits; a failing step stops the run with the
resume command.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import tomllib
from datetime import datetime
from pathlib import Path

from hx.paths import HARNESS_ROOT, data_dir

FILE = HARNESS_ROOT / "config" / "recipes.toml"
PLACEHOLDER = re.compile(r"\{([a-z_][a-z0-9_]*)\}")


class RecipeError(ValueError):
    pass


def load(path: Path | None = None) -> dict[str, dict]:
    p = path or FILE
    return tomllib.loads(p.read_text(encoding="utf-8")).get("recipe", {}) if p.exists() else {}


def fill(value, vars_: dict):
    """{name} placeholders in strings (and lists of them); a missing variable is an error."""
    if isinstance(value, list):
        return [fill(v, vars_) for v in value]
    if not isinstance(value, str):
        return value

    def sub(m):
        if m.group(1) not in vars_:
            raise RecipeError(f"no value for {{{m.group(1)}}} (give it with --set {m.group(1)}=...)")
        return str(vars_[m.group(1)])
    return PLACEHOLDER.sub(sub, value)


def art_root() -> str:
    try:
        return tomllib.loads((HARNESS_ROOT / "config" / "art.toml").read_text(encoding="utf-8")).get("root", "")
    except OSError:
        return ""


def new_run(name: str, recipe: dict, positional: list[str], sets: dict[str, str]) -> dict:
    args = recipe.get("args", [])
    if len(positional) != len(args):
        raise RecipeError(f"{name} takes {len(args)} argument(s): {' '.join(args) or '(none)'}")
    run_id = f"{name}-{datetime.now():%Y%m%d-%H%M%S}"
    vars_ = {**recipe.get("defaults", {}), **dict(zip(args, positional)), **sets, "art_root": art_root(), "run": run_id}
    return {"id": run_id, "recipe": name, "vars": vars_, "done": [], "log": []}


def state_path(run_id: str) -> Path:
    return data_dir() / "do" / f"{run_id}.json"


def save(run: dict) -> None:
    p = state_path(run["id"])
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(run, indent=1), encoding="utf-8")


def load_run(run_id: str) -> dict:
    p = state_path(run_id)
    if not p.exists():
        raise RecipeError(f"no run {run_id!r} in {p.parent}")
    return json.loads(p.read_text(encoding="utf-8"))


def plan(run: dict, recipe: dict) -> list[dict]:
    """The steps with their placeholders filled as far as known now (a value from an earlier step shows as
    <from step>)."""
    later = {s.get("out") for s in recipe["steps"] if s.get("out")}
    known = {**run["vars"], **{k: f"<from {next(s['id'] for s in recipe['steps'] if s.get('out') == k)}>"
                               for k in later if k not in run["vars"]}}
    out = []
    for s in recipe["steps"]:
        what = " ".join(["hx", *fill(s["run"], known)]) if "run" in s else \
            f"{s['kind']}: " + ", ".join(f"{k}={fill(v, known)}" for k, v in s.items() if k not in ("id", "kind"))
        out.append({"step": s["id"], "done": s["id"] in run["done"], "does": what})
    return out


# ---------------------------------------------------------------- step kinds

def run_hx(argv: list[str], log) -> int:
    log("$ hx " + " ".join(argv))
    cmd = [sys.executable, "-c", "import sys; from hx.cli import main; sys.exit(main(sys.argv[1:]))", *argv]
    return subprocess.run(cmd, cwd=HARNESS_ROOT.parent).returncode


PICK_PROMPT = """This image is a spread of {count} candidate sprite designs for a game: one column per design (numbered
1 to {count} from the left), one row per facing. The brief was: {brief}

Pick the design that best fits the brief AND reads cleanly as a game sprite (clear silhouette, no broken anatomy,
no missing limbs, consistent between facings). Reply with only JSON:
{{"design": <1-{count}>, "reason": "one sentence", "problems_of_others": "one sentence"}}"""


def vision_pick(step: dict, vars_: dict, log, call=None) -> dict:
    from hx import llm
    image = Path(fill(step["image"], vars_))
    if not image.exists():
        raise RecipeError(f"no image to pick from: {image}")
    count = int(fill(step.get("count", "4"), vars_))
    prompt = PICK_PROMPT.format(count=count, brief=fill(step.get("brief", ""), vars_))
    log(f"asking the local vision model to pick 1 of {count} designs in {image.name}")
    if call is None:
        reply = llm.call("vision", llm.with_images(prompt, [image.read_bytes()]), purpose="hx do vision-pick",
                         max_tokens=400)
        if reply.error:
            raise RecipeError(f"vision model: {reply.error}")
        text = reply.text
    else:
        text = call(prompt, image.read_bytes())
    m = re.search(r"\{.*\}", text, re.S)
    try:
        v = json.loads(m.group(0)) if m else {}
        design = int(v.get("design"))
    except (ValueError, TypeError):
        raise RecipeError(f"no design number in the reply: {text[:200]}") from None
    if not 1 <= design <= count:
        raise RecipeError(f"design {design} is out of range 1-{count}")
    log(f"picked design {design}: {v.get('reason', '')}")
    return {step["out"]: design, "pick_reason": v.get("reason", ""), "pick_others": v.get("problems_of_others", "")}


def body_author_step(step: dict, vars_: dict, log) -> dict:
    from hx import body_author
    python = tomllib.loads((HARNESS_ROOT / "config" / "art.toml").read_text(encoding="utf-8"))["python"]
    out = body_author.author(fill(step["name"], vars_), fill(step["brief"], vars_), python,
                             rounds=int(fill(step.get("rounds", "3"), vars_)), log=log)
    if not out.get("ok"):
        raise RecipeError("no round produced a body that renders; see the log above")
    log(f"kept round {out['best_round']} (match {out['match']:g}/10): {out['file']}; guides in {out['guides']}")
    return {"body_match": out["match"]}


def execute(run: dict, recipe: dict, log=print, hx_runner=run_hx, pick_call=None) -> tuple[bool, str]:
    """Run every unfinished step in order; (finished, message)."""
    for s in recipe["steps"]:
        if s["id"] in run["done"]:
            continue
        log(f"--- step {s['id']}")
        try:
            if "run" in s:
                code = hx_runner(fill(s["run"], run["vars"]), log)
                if code != 0:
                    raise RecipeError(f"hx exited {code}")
            elif s.get("kind") == "vision-pick":
                run["vars"].update(vision_pick(s, run["vars"], log, pick_call))
            elif s.get("kind") == "body-author":
                run["vars"].update(body_author_step(s, run["vars"], log))
            else:
                raise RecipeError(f"unknown step kind {s.get('kind')!r}")
        except Exception as e:
            run["log"].append({"step": s["id"], "error": str(e)[:500]})
            save(run)
            return False, f"step {s['id']} failed: {e}. Continue with: hx do --resume {run['id']}"
        run["done"].append(s["id"])
        run["log"].append({"step": s["id"], "ok": True})
        save(run)
    return True, f"{run['recipe']} finished ({run['id']})"
