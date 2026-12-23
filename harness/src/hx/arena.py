"""Creature Arena tournament report (sw-l1su.72): aggregate the JSON lines that
src/tools/arena_tournament.gd writes (one match a line) into the numbers the
tuning loop checks against docs/design/arena/research/competitive-teams.md §7.

Definitions (docs/design/arena/09-tournament-workshop.md):
- a match counts once per side: team X's result as side 1 and as side 2; a
  draw is half a win;
- matrix[x][y]: X's win rate against Y, both sides pooled;
- vs field: X's mean over every other team (mirrors left out);
- a creature's win rate: its side's result over the matches it took the field;
  usage: the share of matches it took the field in, over all matches;
- contact turns: from the first turn with damage to the end, the game-length
  measure (09 §2);
- a stalemate: a match that reached the turn limit;
- a landing-window kill: a switch-in that fainted before it could act, or
  within one turn (30 ticks) of it;
- a move's win rate (sw-l1su.104): its side's result over the fielded
  creatures that brought it; uses: times used per fielded creature that
  brought it. A library move's kind is its ID's last part
  (mv_<element>_<kind>); a creature's own (non-library) ability is kind
  "own".
"""

from __future__ import annotations

import json
import statistics
from pathlib import Path

TICKS_PER_TURN = 30

# §7 targets 4-8: (team, foe, low, high) as win rates of `team` against `foe`.
PAIR_TARGETS = [
    ("A", "B", 0.45, 0.55, "4 Inversion vs Gale"),
    ("B", "D", 0.40, 0.50, "5 Gale vs Balance"),
    ("D", "A", 0.50, 0.60, "6 Balance vs Inversion"),
    ("F", "B", 0.55, 0.65, "7 Bastion vs Gale"),
    ("F", "D", 0.35, 0.45, "8 Bastion vs Balance"),
]


def load(paths: list[Path]) -> list[dict]:
    out = []
    for p in paths:
        for line in p.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line.startswith("{"):
                out.append(json.loads(line))
    return out


def _pct(xs: list[float], q: float) -> float:
    if not xs:
        return 0.0
    s = sorted(xs)
    i = min(len(s) - 1, max(0, round(q * (len(s) - 1))))
    return float(s[i])


def _score(rec: dict, side: int) -> float:
    w = int(rec.get("winner", 0))
    return 0.5 if w == 0 else (1.0 if w == side else 0.0)


def _band(v: float, lo: float, hi: float, slack: float = 0.05) -> str:
    if lo <= v <= hi:
        return "met"
    return "close" if lo - slack <= v <= hi + slack else "missed"


def summarize(recs: list[dict]) -> dict:
    recs = [r for r in recs if "error" not in r]
    teams = sorted({r["a"] for r in recs} | {r["b"] for r in recs})
    pts: dict[tuple, list[float]] = {}
    side1 = []
    for r in recs:
        pts.setdefault((r["a"], r["b"]), []).append(_score(r, 1))
        pts.setdefault((r["b"], r["a"]), []).append(_score(r, 2))
        if r["a"] != r["b"] or r["a"] == "pool":
            side1.append(_score(r, 1))
    matrix = {x: {y: round(statistics.mean(pts[(x, y)]), 3) for y in teams if (x, y) in pts} for x in teams}
    field = {}
    for x in teams:
        vals = [v for (a, b), vs in pts.items() if a == x and b != x for v in vs]
        if vals:
            field[x] = round(statistics.mean(vals), 3)
    turns = [r["turns"] for r in recs]
    contact = [r["turns"] - max(r.get("first_damage", 1), 1) + 1 for r in recs]
    caps = [r for r in recs if r.get("cap")]
    idle_end = [r for r in recs if r.get("cap") and r["turns"] - r.get("last_damage", 0) >= 10]
    # Creatures.
    cre: dict[str, dict] = {}
    for r in recs:
        for c in r["creatures"]:
            d = cre.setdefault(c["id"], {"lineups": 0, "fielded": 0, "pts": 0.0, "fainted": 0})
            d["lineups"] += 1
            if c["fielded"]:
                d["fielded"] += 1
                d["pts"] += _score(r, c["side"])
                d["fainted"] += 1 if c["fainted"] else 0
    n = max(len(recs), 1)
    creatures = []
    for cid, d in sorted(cre.items()):
        creatures.append({"creature": cid, "win": round(d["pts"] / d["fielded"], 3) if d["fielded"] else None,
                          "fielded": d["fielded"], "usage": round(d["fielded"] / n, 3),
                          "fielded_of_lineups": round(d["fielded"] / d["lineups"], 3)})
    moves, kinds = _moves(recs)
    # Swaps.
    swaps = [s for r in recs for s in r.get("swaps", [])]
    vol = [s for s in swaps if not s.get("forced")]

    def kills(ss: list[dict]) -> dict:
        strict = [s for s in ss if 0 <= s["faint_tick"] < s["act_tick"]]
        window = [s for s in ss if 0 <= s["faint_tick"] < s["act_tick"] + TICKS_PER_TURN]
        return {"swaps": len(ss), "before_act": round(len(strict) / max(len(ss), 1), 3),
                "window": round(len(window) / max(len(ss), 1), 3)}

    out = {
        "matches": len(recs),
        "teams": teams,
        "matrix": matrix,
        "vs_field": field,
        "side1_win": round(statistics.mean(side1), 3) if side1 else None,
        "draws": round(sum(1 for r in recs if int(r.get("winner", 0)) == 0) / n, 3),
        "turns": {"median": statistics.median(turns) if turns else 0, "p10": _pct(turns, 0.1), "p90": _pct(turns, 0.9),
                  "max": max(turns) if turns else 0},
        "contact_turns": {"median": statistics.median(contact) if contact else 0, "p10": _pct(contact, 0.1),
                          "p90": _pct(contact, 0.9)},
        "cap_share": round(len(caps) / n, 3),
        "idle_cap_share": round(len(idle_end) / n, 3),
        "over_50_turns": round(sum(1 for t in turns if t > 50) / n, 3),
        "landing": {"all": kills(swaps), "voluntary": kills(vol)},
        "swaps_per_match": round(len(swaps) / n, 2),
        "creatures": creatures,
        "moves": moves,
        "kinds": kinds,
        "ms_per_match": round(statistics.mean([r.get("ms", 0) for r in recs])) if recs else 0,
    }
    out["arena"] = arena_means(recs)
    if side1:
        # Seat bias (arena 03 §7.3): the two seats' win rates within 5 points.
        out["seat_gap"] = round(abs(2 * statistics.mean(side1) - 1), 3)
    out["targets"] = targets(out)
    return out


def move_kind(aid: str) -> str:
    parts = aid.split("_")
    return parts[-1] if aid.startswith("mv_") and len(parts) >= 3 else "own"


def _moves(recs: list[dict]) -> tuple[list[dict], list[dict]]:
    """Per move and per kind: fielded creatures that brought it, its side's
    win rate over them, and uses per fielded creature."""
    by: dict[str, dict] = {}
    kd: dict[str, dict] = {}
    for r in recs:
        for c in r["creatures"]:
            if not c.get("fielded") or not c.get("loadout"):
                continue
            sc = _score(r, c["side"])
            uses = c.get("uses", {})
            for aid in c["loadout"]:
                for key, table in ((aid, by), (move_kind(aid), kd)):
                    d = table.setdefault(key, {"n": 0, "pts": 0.0, "uses": 0})
                    d["n"] += 1
                    d["pts"] += sc
                    d["uses"] += int(uses.get(aid, 0))

    def rows(table: dict, name: str) -> list[dict]:
        return [{name: k, "n": d["n"], "win": round(d["pts"] / d["n"], 3), "uses": round(d["uses"] / d["n"], 2)}
                for k, d in sorted(table.items())]

    return rows(by, "move"), rows(kd, "kind")


def targets(s: dict) -> list[dict]:
    rows = []
    m = s["matrix"]
    for a, b, lo, hi, name in PAIR_TARGETS:
        if a in m and b in m[a]:
            v = m[a][b]
            rows.append({"target": name, "value": v, "want": f"{lo:.2f}-{hi:.2f}", "verdict": _band(v, lo, hi)})
    if s["vs_field"] and "pool" not in s["vs_field"]:
        worst = max(s["vs_field"].items(), key=lambda kv: abs(kv[1] - 0.5))
        rows.append({"target": "9 archetype vs field", "value": f"{worst[0]} {worst[1]:.3f}", "want": "0.42-0.58",
                     "verdict": _band(worst[1], 0.42, 0.58, 0.04)})
    wins = [c["win"] for c in s["creatures"] if c["win"] is not None and c["fielded"] >= 20]
    if wins:
        inside = sum(1 for w in wins if 0.45 <= w <= 0.55) / len(wins)
        rows.append({"target": "1 creatures in 45-55%", "value": f"{inside:.2f} ({min(wins):.2f}-{max(wins):.2f})",
                     "want": "all", "verdict": "met" if inside == 1 else ("close" if inside >= 0.6 else "missed")})
    lw = s["landing"]["voluntary"]["window"] if s["landing"]["voluntary"]["swaps"] else s["landing"]["all"]["window"]
    rows.append({"target": "20 landing-window kills", "value": lw, "want": "0.08-0.15", "verdict": _band(lw, 0.08, 0.15, 0.04)})
    rows.append({"target": "stalemates (turn limit)", "value": s["cap_share"], "want": "0", "verdict":
                 "met" if s["cap_share"] <= 0.01 else ("close" if s["cap_share"] <= 0.05 else "missed")})
    return rows


def arena_means(recs: list[dict]) -> dict:
    """Per-side means of the SimMetrics arena counters (arena 03 §7.2):
    {metric: {"1": mean, "2": mean}} over the records that carry them."""
    vals: dict[str, dict[str, list[float]]] = {}
    for r in recs:
        for side, ms in (r.get("arena") or {}).items():
            for m, v in ms.items():
                vals.setdefault(m, {}).setdefault(side, []).append(float(v))
    return {m: {side: round(statistics.mean(vs), 3) for side, vs in sorted(by.items())}
            for m, by in sorted(vals.items())}


def text(s: dict) -> str:
    lines = [f"matches {s['matches']}  side-1 win {s['side1_win']}  draws {s['draws']}  {s['ms_per_match']} ms/match"]
    t, c = s["turns"], s["contact_turns"]
    lines.append(f"turns median {t['median']} p10 {t['p10']:g} p90 {t['p90']:g} max {t['max']}  "
                 f"contact median {c['median']} p10 {c['p10']:g} p90 {c['p90']:g}  "
                 f"cap {s['cap_share']} (idle {s['idle_cap_share']})  >50 turns {s['over_50_turns']}")
    la, lv = s["landing"]["all"], s["landing"]["voluntary"]
    lines.append(f"swaps/match {s['swaps_per_match']}  landing kills: all {la['window']} (before act {la['before_act']}, n {la['swaps']})"
                 f"  voluntary {lv['window']} (before act {lv['before_act']}, n {lv['swaps']})")
    teams = [x for x in s["teams"] if x in s["matrix"]]
    if len(teams) > 1:
        lines.append("matrix (row's win rate vs column), field:")
        lines.append("      " + " ".join(f"{y:>6}" for y in teams) + "   field")
        for x in teams:
            lines.append(f"{x:>5} " + " ".join(f"{s['matrix'][x].get(y, 0):6.2f}" for y in teams)
                         + f"   {s['vs_field'].get(x, 0):.3f}")
    cs = sorted([c for c in s["creatures"] if c["win"] is not None], key=lambda c: c["win"])
    if cs:
        lines.append("creatures (win, usage): " + ", ".join(f"{c['creature']} {c['win']:.2f}/{c['usage']:.2f}" for c in cs))
    ks = sorted([k for k in s.get("kinds", []) if k["n"] >= 20], key=lambda k: k["win"])
    if len(ks) > 1:
        lines.append("move kinds (win, uses/creature, n): " + ", ".join(
            f"{k['kind']} {k['win']:.2f}/{k['uses']:.1f}/{k['n']}" for k in ks))
    ms = sorted([x for x in s.get("moves", []) if x["n"] >= 30], key=lambda x: x["win"])
    if len(ms) > 10:
        fmt = lambda x: f"{x['move']} {x['win']:.2f}/{x['uses']:.1f}/{x['n']}"
        lines.append(f"moves with n>=30: {len(ms)}; lowest: " + ", ".join(fmt(x) for x in ms[:6])
                     + "; highest: " + ", ".join(fmt(x) for x in ms[-6:]))
        never = [x["move"] for x in s.get("moves", []) if x["n"] >= 10 and x["uses"] == 0]
        if never:
            lines.append(f"never used ({len(never)}): " + ", ".join(never[:20]))
    if s.get("seat_gap") is not None:
        lines.append(f"seat gap {s['seat_gap']} (want 0.05 or less)")
    if s.get("arena"):
        lines.append("arena counters (side 1 / side 2 means): " + ", ".join(
            f"{m} {by.get('1', 0):g}/{by.get('2', 0):g}" for m, by in s["arena"].items()))
    for r in s["targets"]:
        lines.append(f"  [{r['verdict']}] {r['target']}: {r['value']} (want {r['want']})")
    return "\n".join(lines)
