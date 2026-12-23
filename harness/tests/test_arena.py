"""hx arena: the tournament report (sw-l1su.72)."""

from hx import arena


def _rec(a, b, winner, turns=20, first=2, cap=False, swaps=(), seed=1):
    return {"a": a, "b": b, "seed": seed, "winner": winner, "turns": turns, "first_damage": first,
            "last_damage": turns, "cap": cap, "swaps": list(swaps),
            "creatures": [{"id": f"{a}1", "side": 1, "fielded": True, "fainted": winner != 1},
                          {"id": f"{b}1", "side": 2, "fielded": True, "fainted": winner != 2},
                          {"id": f"{a}9", "side": 1, "fielded": False, "fainted": False}]}


def test_both_sides_pool_into_the_matrix_and_the_field():
    recs = [_rec("A", "B", 1), _rec("B", "A", 1), _rec("A", "B", 1, seed=2), _rec("B", "A", 0, seed=2)]
    s = arena.summarize(recs)
    # A: won 1, lost 1 (as side 2), won 1, drew 1 -> 2.5 / 4.
    assert s["matrix"]["A"]["B"] == 0.625
    assert s["matrix"]["B"]["A"] == 0.375
    assert s["vs_field"]["A"] == 0.625
    assert s["side1_win"] == 0.875


def test_creatures_count_only_the_matches_they_took_the_field_in():
    s = arena.summarize([_rec("A", "B", 1), _rec("A", "B", 2, seed=2)])
    by = {c["creature"]: c for c in s["creatures"]}
    assert by["A1"]["win"] == 0.5 and by["A1"]["usage"] == 1.0
    assert by["A9"]["win"] is None and by["A9"]["usage"] == 0.0


def test_landing_window_and_game_length():
    swaps = [{"forced": False, "act_tick": 100, "faint_tick": 90},   # before it could act
             {"forced": False, "act_tick": 100, "faint_tick": 125},  # within a turn of it
             {"forced": False, "act_tick": 100, "faint_tick": 200},  # later
             {"forced": True, "act_tick": 100, "faint_tick": -1}]
    s = arena.summarize([_rec("A", "B", 1, turns=12, first=3, swaps=swaps), _rec("A", "B", 2, turns=90, cap=True)])
    assert s["landing"]["voluntary"] == {"swaps": 3, "before_act": 0.333, "window": 0.667}
    assert s["landing"]["all"]["window"] == 0.5
    assert s["contact_turns"]["p10"] == 10
    assert s["cap_share"] == 0.5
    names = {t["target"]: t for t in s["targets"]}
    assert names["stalemates (turn limit)"]["verdict"] == "missed"


def test_moves_and_kinds_count_the_fielded_creatures_that_brought_them():
    r1 = _rec("A", "B", 1)
    r2 = _rec("A", "B", 2, seed=2)
    for r in (r1, r2):
        for c in r["creatures"]:
            c["loadout"] = ["mv_ember_jab", "cinder_nip"] if c["side"] == 1 else ["mv_tide_jab"]
            c["uses"] = {"mv_ember_jab": 2} if c["side"] == 1 else {}
    s = arena.summarize([r1, r2])
    moves = {m["move"]: m for m in s["moves"]}
    kinds = {k["kind"]: k for k in s["kinds"]}
    assert moves["mv_ember_jab"]["win"] == 0.5 and moves["mv_ember_jab"]["uses"] == 2.0
    assert moves["mv_tide_jab"]["win"] == 0.5
    assert kinds["jab"]["n"] == moves["mv_ember_jab"]["n"] + moves["mv_tide_jab"]["n"]
    assert kinds["own"]["n"] == moves["cinder_nip"]["n"]
    assert arena.move_kind("mv_dawn_season") == "season" and arena.move_kind("downpour") == "own"


def test_arena_counters_average_per_side_and_the_seat_gap():
    r1 = _rec("A", "B", 1)
    r1["arena"] = {"1": {"switches": 2, "damage_share": 0.6}, "2": {"switches": 0, "damage_share": 0.4}}
    r2 = _rec("B", "A", 1, seed=2)
    r2["arena"] = {"1": {"switches": 4, "damage_share": 0.5}, "2": {"switches": 1, "damage_share": 0.5}}
    s = arena.summarize([r1, r2])
    assert s["arena"]["switches"] == {"1": 3.0, "2": 0.5}
    assert s["arena"]["damage_share"] == {"1": 0.55, "2": 0.45}
    assert s["seat_gap"] == 1.0  # side 1 won both
    assert "seat gap 1.0" in arena.text(s)
