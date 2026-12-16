"""hx arena: Creature Arena tournaments (sw-l1su.72).

  hx arena tourney [--format 2v2] [--mode teams|pool] [--seeds 10] [--jobs 8]
                   [--teams A,B,C,D,E,F] [--matches 20] [--pool lineup|all]
                   [--limit N] [--loadouts default|ai|random] [--leads sheet|ai|p1]
                   [--label NAME]
      play lineups against each other with both sides on autoplay
      (src/tools/arena_tournament.gd), in --jobs parallel Godot processes;
      teams: every ordered pairing of the team sheets in
      data/sim/arena_teams.json, so each pairing is played from both sides;
      pool: random lineups of six from the lineup creatures. Shards and
      summary.json go to <data>/arena/<stamp>-<label>/; prints the matrix,
      game length, stalemates, landing-window kills, creature win rates and
      the competitive-teams.md §7 targets. --loadouts picks what every
      creature brings (its own abilities, the AI handler's pick against the
      foe sheet, or a random draw from its learnable moves: per-move and
      per-kind win rates for the move library); --leads ai lets each side's
      handler choose its leads at preview, --leads p1 only side 1's, so the
      side-1 win rate is the lead picker against roster-order leads
      (sw-l1su.104, .78).
  hx arena report [DIR]
      re-read a run's shards (default: the latest) and print its summary.
"""

from __future__ import annotations

import json
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

from hx import arena, paths
from hx.commands import godot as godot_cmd
from hx.output import FAIL, OK, Check, Result

HELP = "Creature Arena tournaments: tourney (teams or random pool, both sides on autoplay) | report"
SCRIPT = "res://src/tools/arena_tournament.gd"


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    sp = sub.add_parser("tourney")
    sp.add_argument("--format", default="2v2", help="1v1, 2v2 or 3v3 (default 2v2)")
    sp.add_argument("--mode", default="teams", choices=["teams", "pool"])
    sp.add_argument("--seeds", default="10", help="N (1..N), A-B or a,b,c (default 10)")
    sp.add_argument("--jobs", type=int, default=8, help="parallel Godot processes (default 8)")
    sp.add_argument("--teams", default="A,B,C,D,E,F", help="team sheet IDs (teams mode)")
    sp.add_argument("--sheets", default="res://data/sim/arena_teams.json", help="team sheets file (res:// or absolute)")
    sp.add_argument("--matches", type=int, default=20, help="pool mode: matches per seed")
    sp.add_argument("--pool", default="lineup", choices=["lineup", "all"], help="pool mode: lineup creatures, or all")
    sp.add_argument("--limit", type=int, default=0, help="override the format's turn limit")
    sp.add_argument("--loadouts", default="default", choices=["default", "ai", "random"],
                    help="what each creature brings: its own abilities, the AI's pick, or a random draw")
    sp.add_argument("--leads", default="sheet", choices=["sheet", "ai", "p1"],
                    help="leads: roster order, the AI's pick, or p1 (side 1 picks, side 2 keeps roster order)")
    sp.add_argument("--label", default="", help="a name for the run's folder")
    sp.add_argument("--timeout", type=float, default=3600, help="seconds per shard")
    sp = sub.add_parser("report")
    sp.add_argument("dir", nargs="?", help="a run folder (default: the latest)")


def _root() -> Path:
    return paths.data_dir() / "arena"


def run(args) -> Result:
    r = Result("arena")
    if args.action == "report":
        d = Path(args.dir) if args.dir else max(_root().glob("*/"), key=lambda p: p.stat().st_mtime, default=None)
        if d is None or not d.exists():
            r.checks.append(Check("run", FAIL, "no arena runs yet"))
            return r
        return _summary(r, d, sorted(d.glob("shard*.jsonl")))
    root, exe = godot_cmd._console()
    if root is None:
        r.checks.append(Check("godot", FAIL, exe))
        return r
    fmt = args.format if args.format.startswith("format_") else f"format_{args.format}"
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    out = _root() / (stamp + (f"-{args.label}" if args.label else ""))
    out.mkdir(parents=True, exist_ok=True)
    jobs = max(args.jobs, 1)
    t0 = time.time()

    def shard(i: int) -> tuple[int, str]:
        f = out / f"shard{i}.jsonl"
        cmd = [str(exe), "--headless", "--path", str(root), "--script", SCRIPT, "--",
               "--format", fmt, "--mode", args.mode, "--teams", args.teams, "--seeds", args.seeds,
               "--matches", str(args.matches), "--sheets", args.sheets, "--pool", args.pool, "--limit", str(args.limit),
               "--loadouts", args.loadouts, "--leads", args.leads,
               "--shard", f"{i}/{jobs}", "--out", str(f)]
        try:
            p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=args.timeout)
        except subprocess.TimeoutExpired:
            return i, "timed out"
        errs = [x for x in (p.stdout + p.stderr).splitlines() if "SCRIPT ERROR" in x or "ERROR:" in x]
        return i, errs[0] if errs else ""

    with ThreadPoolExecutor(max_workers=jobs) as ex:
        for i, err in ex.map(shard, range(jobs)):
            if err:
                r.checks.append(Check(f"shard {i}", FAIL, err[:300]))
    (out / "args.json").write_text(json.dumps({k: v for k, v in vars(args).items() if not k.startswith("_")}, default=str))
    r.data["seconds"] = round(time.time() - t0)
    return _summary(r, out, sorted(out.glob("shard*.jsonl")))


def _summary(r: Result, d: Path, files: list[Path]) -> Result:
    recs = arena.load(files)
    bad = [x for x in recs if "error" in x]
    if bad:
        r.checks.append(Check("matches", FAIL, f"{len(bad)} failed: {bad[0]['error'][:200]}"))
    s = arena.summarize(recs)
    (d / "summary.json").write_text(json.dumps(s, indent=1))
    r.data["dir"] = str(d)
    r.raw = "\n".join([f"{k}: {v}" for k, v in r.data.items()] + [arena.text(s)]
                      + [f"[FAIL] {c.name}: {c.detail}" for c in r.checks if c.status == FAIL])
    if not r.checks:
        r.checks.append(Check("matches", OK, str(s["matches"])))
    return r
