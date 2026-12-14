"""hx do: end-to-end toolchains in one call (sw-vh75.9; recipes in config/recipes.toml).

  hx do list                                   recipes and what they take
  hx do <recipe> ARG... [--set k=v ...] [--dry-run]
                                               e.g. hx do sprite rust-tank "rusty desert tank" --set wireframe=tank
  hx do --resume <run>                         continue a run from its first unfinished step
"""

from __future__ import annotations

import sys

from hx import recipes as rc
from hx.output import FAIL, OK, Check, Result

HELP = "Recipes: one call from a description to a result (sprite, sprite-update, wireframe-body); hx do list"


def add_args(p) -> None:
    p.add_argument("recipe", nargs="?", help="a recipe name, or list")
    p.add_argument("args", nargs="*", help="the recipe's arguments")
    p.add_argument("--set", action="append", default=[], metavar="KEY=VALUE", help="override a recipe default")
    p.add_argument("--dry-run", action="store_true", help="show the steps and the GPU's holder; run nothing")
    p.add_argument("--resume", metavar="RUN", help="continue this run")
    p.add_argument("--no-queue", action="store_true", help="when the GPU is busy, fail instead of queueing the run")


def _gpu_line() -> str:
    try:
        from hx import gpu
        snap = gpu.broker().snapshot()
        running = [p["profile"] for p in snap.get("profiles", []) if p.get("running")]
        return (f"GPU: {snap.get('vram_used_mib')} of {snap.get('vram_total_mib')} MiB used; "
                f"running: {', '.join(running) or 'nothing'} (details: hx llm status)")
    except Exception as e:
        return f"GPU: unknown ({e.__class__.__name__})"


def run(args) -> Result:
    r = Result("do")
    recipes = rc.load()
    if args.recipe in (None, "list") and not args.resume:
        r.tables["recipes"] = [{"recipe": n, "args": " ".join(x.get("args", [])), "does": x.get("description", "")}
                               for n, x in recipes.items()]
        return r
    try:
        if args.resume:
            run_ = rc.load_run(args.resume)
            recipe = recipes[run_["recipe"]]
        else:
            if args.recipe not in recipes:
                raise rc.RecipeError(f"no recipe {args.recipe!r} ({', '.join(recipes)})")
            recipe = recipes[args.recipe]
            sets = dict(s.split("=", 1) for s in args.set if "=" in s)
            run_ = rc.new_run(args.recipe, recipe, args.args, sets)
    except (rc.RecipeError, KeyError) as e:
        r.checks.append(Check("recipe", FAIL, str(e)))
        return r
    r.tables["steps"] = rc.plan(run_, recipe)
    r.data["run"] = run_["id"]
    r.data["gpu"] = _gpu_line()
    if args.dry_run:
        r.checks.append(Check("dry run", OK, "nothing ran"))
        return r
    rc.save(run_)
    print(f"hx do {run_['recipe']} ({run_['id']}); {r.data['gpu']}", file=sys.stderr)
    ok, msg = rc.execute(run_, recipe, log=lambda m: print(f"[do] {m}", file=sys.stderr, flush=True))
    r.data["vars"] = {k: v for k, v in run_["vars"].items() if k not in ("art_root",)}
    if not ok and "gpu:" in msg and not args.no_queue:
        from hx import worker
        job = worker.enqueue("do_resume", {"run": run_["id"]})
        worker.start_background()
        r.checks.append(Check(run_["recipe"], OK, f"the GPU is busy, so the run is queued (job {job}): the worker continues "
                                                  f"it when the card frees. Follow it with hx worker status; {msg}"))
        return r
    r.checks.append(Check(run_["recipe"], OK if ok else FAIL, msg))
    return r
