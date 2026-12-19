"""hx ui: the UI tour of GDD 08 §8.8 in one command (sw-nlv4.13).

  hx ui tour [--variants 720,720@1.5,800] [--only menu,options,...] [--out DIR]
             [--fail-on outside,cut_text] [--gate 720,800] [--baseline DIR] [--timeout S]

Runs res://src/presentation/capture/ui_tour.gd windowed (a real renderer: it draws PNGs) once per
variant, through hx godot run's plumbing, into <out>/<variant>/, then reads each <variant>/lint.json.

Variants: 720 = 1280x720, 800 = 1280x800, 1080 = 1920x1080, uw = 2560x1080, or any WxH; an @S suffix
sets the UI scale (720@1.5, 1080@2), default 1.0. The default list is the first three of the matrix
(720, 720@1.5, 800): what a layout change reruns.

Output: totals per variant, and per shot the outside / cut_text / small_text / small_target counts
(shots with no finding are hidden unless -v). Exit 1 when a --gate variant (default 720 and 800, the
sizes a screen must pass at) has a --fail-on finding; with --baseline DIR (an earlier run's out folder,
or one lint.json folder when a single variant runs) only regressions count: a shot whose count of a
kind rose, matched by stop name so renumbered shots still line up. Exit 2 is a usage error.
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

from hx import paths
from hx.commands import godot as godot_cmd
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "UI tour (GDD 08 §8.8): run ui_tour.gd per screen size and summarise its layout lint"
TOUR = "res://src/presentation/capture/ui_tour.gd"
KINDS = ("outside", "cut_text", "small_text", "small_target")
SECTIONS = ("menu", "options", "lists", "editor", "arena", "story", "skirmish", "replay")
SIZES = {"720": (1280, 720), "800": (1280, 800), "1080": (1920, 1080), "uw": (2560, 1080)}
MATRIX = "720,720@1.5,800,1080,1080@2,uw"  # GDD 08 §8.8
DEFAULT_VARIANTS = "720,720@1.5,800"
DEFAULT_OUT = "docs/design/ui-ux/shots/latest"
DEFAULT_GATE = "720,800"
DEFAULT_FAIL_ON = "outside,cut_text"
TIMEOUT = 900
TAIL = 15
SHOT = re.compile(r"^\d+_(.+?)(\.png)?$")
WXH = re.compile(r"^(\d+)x(\d+)$")


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    t = sub.add_parser("tour", help="run the UI tour per variant and summarise lint.json")
    t.add_argument("--variants", default=DEFAULT_VARIANTS,
                   help=f"comma list (default {DEFAULT_VARIANTS}; the whole matrix: {MATRIX})")
    t.add_argument("--only", help=f"tour sections, comma list of {','.join(SECTIONS)} (default all)")
    t.add_argument("--out", default=DEFAULT_OUT, help=f"output root, repo-relative or absolute (default {DEFAULT_OUT})")
    t.add_argument("--fail-on", default=DEFAULT_FAIL_ON,
                   help=f"lint kinds that fail a gate variant (default {DEFAULT_FAIL_ON}; 'none' never fails)")
    t.add_argument("--gate", default=DEFAULT_GATE, help=f"variants the --fail-on kinds apply to (default {DEFAULT_GATE})")
    t.add_argument("--baseline", help="an earlier run's out folder: count only regressions against it")
    t.add_argument("--timeout", type=float, default=TIMEOUT, help=f"seconds per variant (default {TIMEOUT})")
    t.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
    t.add_argument("-v", "--verbose", action="store_true", default=argparse.SUPPRESS)


def run(args) -> Result:
    return _tour(args)


# --- parsing ---------------------------------------------------------------

def parse_variant(name: str) -> dict:
    """'720@1.5' -> {name, size: '1280x720', scale: 1.5}. Raises ValueError on an unknown size or scale."""
    base, _, scale_s = name.strip().partition("@")
    if base in SIZES:
        w, h = SIZES[base]
    elif m := WXH.match(base):
        w, h = int(m[1]), int(m[2])
    else:
        raise ValueError(f"unknown variant '{name}' (use {', '.join(SIZES)} or WxH, optionally @scale)")
    try:
        scale = float(scale_s) if scale_s else 1.0
    except ValueError:
        raise ValueError(f"bad scale in variant '{name}'") from None
    if not 0.25 <= scale <= 4.0:
        raise ValueError(f"scale out of range in variant '{name}' (0.25 to 4)")
    return {"name": name.strip(), "size": f"{w}x{h}", "scale": scale}


def parse_variants(spec: str) -> list[dict]:
    out, seen = [], set()
    for part in (x for x in spec.split(",") if x.strip()):
        v = parse_variant(part)
        if v["name"] not in seen:
            seen.add(v["name"])
            out.append(v)
    if not out:
        raise ValueError("no variants given")
    return out


def parse_kinds(spec: str) -> list[str]:
    if spec.strip().lower() == "none":
        return []
    kinds = [k.strip() for k in spec.split(",") if k.strip()]
    bad = [k for k in kinds if k not in KINDS]
    if bad:
        raise ValueError(f"unknown lint kind(s) {', '.join(bad)} (use {', '.join(KINDS)} or none)")
    return kinds


def parse_sections(spec: str | None) -> list[str]:
    if not spec:
        return []
    secs = [s.strip() for s in spec.split(",") if s.strip()]
    bad = [s for s in secs if s not in SECTIONS]
    if bad:
        raise ValueError(f"unknown section(s) {', '.join(bad)} (use {', '.join(SECTIONS)})")
    return secs


def tour_args(v: dict, out_dir: Path, sections: list[str]) -> list[str]:
    """The script arguments ui_tour.gd reads after --."""
    extra = ["--out", out_dir.as_posix(), "--size", v["size"], "--scale", f"{v['scale']:g}"]
    return extra + (["--only", ",".join(sections)] if sections else [])


# --- lint ------------------------------------------------------------------

def stop_name(shot: str) -> str:
    """'05_options.png' -> 'options': shots are numbered in order, so a skipped stop renumbers the rest."""
    m = SHOT.match(shot)
    return m[1] if m else shot.removesuffix(".png")


def summarise(lint: dict) -> dict[str, dict]:
    """{stop: {kind: count, ..., 'items': {kind: [...]}}} from one lint.json."""
    out: dict[str, dict] = {}
    for shot, found in (lint.get("shots") or {}).items():
        row = {k: int((found.get(k) or {}).get("count", 0)) for k in KINDS}
        row["items"] = {k: list((found.get(k) or {}).get("items", [])) for k in KINDS}
        out[stop_name(shot)] = row
    return out


def totals(shots: dict[str, dict]) -> dict[str, int]:
    return {k: sum(s[k] for s in shots.values()) for k in KINDS}


def regressions(now: dict[str, dict], before: dict[str, dict]) -> list[dict]:
    """A row per (stop, kind) whose count rose since the baseline; a stop new to this run counts from zero."""
    out = []
    for stop, row in now.items():
        old = before.get(stop)
        for k in KINDS:
            was = old[k] if old else 0
            if row[k] > was:
                known = set(old["items"][k]) if old else set()
                new = [i for i in row["items"][k] if i not in known]
                out.append({"shot": stop, "kind": k, "before": was, "after": row[k], "new": new[0] if new else ""})
    return out


def failures(shots: dict[str, dict], fail_on: list[str]) -> list[dict]:
    """The gate's findings without a baseline: every shot with a count of a fail_on kind."""
    return [{"shot": s, "kind": k, "before": 0, "after": row[k], "new": (row["items"][k] or [""])[0]}
            for s, row in shots.items() for k in fail_on if row[k]]


def read_lint(path: Path) -> dict:
    d = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(d, dict) or not isinstance(d.get("shots"), dict):
        raise ValueError(f"{path} has no shots")
    return d


def baseline_lint(base: Path, variant: str, single: bool) -> Path | None:
    """<base>/<variant>/lint.json, or <base>/lint.json when only one variant runs (an audit folder)."""
    for p in [base / variant / "lint.json", *([base / "lint.json"] if single else [])]:
        if p.is_file():
            return p
    return None


# --- the verb --------------------------------------------------------------

def _usage(r: Result, msg: str) -> Result:
    r.checks.append(Check("usage", FAIL, msg))
    r.exit_override = 2
    return r


def _clear(d: Path) -> None:
    """Old shots and lint go first, so a failed run cannot pass off the previous run's lint as its own."""
    d.mkdir(parents=True, exist_ok=True)
    for f in [*d.glob("[0-9][0-9]_*.png"), d / "lint.json"]:
        f.unlink(missing_ok=True)


def _tour(args) -> Result:
    r = Result("ui tour")
    try:
        variants = parse_variants(args.variants)
        fail_on = parse_kinds(args.fail_on)
        sections = parse_sections(args.only)
        gate = {parse_variant(g)["name"] for g in args.gate.split(",") if g.strip()}
    except ValueError as e:
        return _usage(r, str(e))
    root, exe = godot_cmd._console()
    if root is None:
        r.checks.append(Check("godot", FAIL, exe))
        return r
    out = Path(args.out)
    out = out if out.is_absolute() else root / out
    base = None
    if args.baseline:
        base = Path(args.baseline)
        base = base if base.is_absolute() else root / base
        if not base.is_dir():
            return _usage(r, f"no baseline folder {base}")
    note = godot_cmd.import_if_stale(exe, root, args.timeout)
    if note:
        r.checks.append(Check("class cache", WARN, note))
    r.data["out"] = out.as_posix()
    verbose = getattr(args, "verbose", False)
    total_rows, shot_rows, gate_rows, per_variant = [], [], [], {}
    for v in variants:
        vdir = out / v["name"]
        _clear(vdir)
        code, lines = godot_cmd._run(exe, root, godot_cmd.run_args(TOUR, False, None, ["--", *tour_args(v, vdir, sections)]),
                                     args.timeout, headless=False)
        try:
            lint = read_lint(vdir / "lint.json")
        except (OSError, ValueError) as e:
            tail = [x for x in lines if x.strip() and not godot_cmd.NOISE.match(x)][-TAIL:]
            r.checks.append(Check(f"tour {v['name']}", FAIL, "timed out" if code == godot_cmd.TIMED_OUT
                                  else f"no lint.json (exit {code}): {e}"))
            r.data[f"output {v['name']}"] = "\n  " + "\n  ".join(tail)
            continue
        shots = summarise(lint)
        errs = godot_cmd.errors(lines)
        if errs:
            r.checks.append(Check(f"tour {v['name']}", WARN, f"{len(errs)} engine error(s), first: {errs[0]}"))
        for m in lint.get("missed") or []:
            r.checks.append(Check(f"missed {v['name']}", WARN, str(m)))
        tot = totals(shots)
        total_rows.append({"variant": v["name"], "size": v["size"], "scale": v["scale"], "shots": len(shots), **tot})
        for stop, row in shots.items():
            if verbose or any(row[k] for k in KINDS):
                shot_rows.append({"variant": v["name"], "shot": stop, **{k: row[k] for k in KINDS}})
        found: list[dict] | None = None
        if base is not None:
            bl = baseline_lint(base, v["name"], len(variants) == 1)
            try:
                before = summarise(read_lint(bl)) if bl else None
            except (OSError, ValueError) as e:
                before, bl = None, f"unreadable ({e})"
            if before is None:
                r.checks.append(Check(f"baseline {v['name']}", WARN,
                                      f"{bl or 'no lint.json'}: every finding counts as new"))
            found = regressions(shots, before or {})
            gate_rows += [{"variant": v["name"], **x} for x in found]
        per_variant[v["name"]] = {**v, "totals": tot, "missed": lint.get("missed") or [], "engine_errors": len(errs),
                                  "shots": {s: {k: row[k] for k in KINDS} for s, row in shots.items()},
                                  **({"regressions": found} if found is not None else {})}
        if v["name"] in gate and fail_on:
            bad = [x for x in (found if found is not None else failures(shots, fail_on)) if x["kind"] in fail_on]
            what = "regression(s)" if base is not None else "finding(s)"
            r.checks.append(Check(f"gate {v['name']}", FAIL if bad else OK,
                                  f"{sum(x['after'] - x['before'] for x in bad)} {'/'.join(fail_on)} {what} in "
                                  f"{len({x['shot'] for x in bad})} shot(s)" if bad else ""))
            if base is None:
                gate_rows += [{"variant": v["name"], **x} for x in bad]
    r.data["variants"] = per_variant if getattr(args, "json", False) else [v["name"] for v in variants]
    if total_rows:
        r.tables["totals"] = total_rows
    if base is None or verbose:  # with a baseline, only the regressions table unless -v
        r.tables["shots" if verbose else "shots with findings (-v: all)"] = shot_rows
    if gate_rows:
        r.tables["regressions" if base is not None else "gate findings"] = [
            {**x, "new": x["new"][:90]} for x in gate_rows]
    return r
