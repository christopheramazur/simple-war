extends GutTest
## The bench state and roster-aware victory (sw-l1su.8; arena 01 §2.6-2.9,
## gaps G3 and G4). A bench squad (slot 0) is alive, keeps its HP, is not on
## the field (it is not active: no moves, fire, sight or targeting) and still
## keeps its side in the battle. A withdrawn squad is not counted at all.
## Test A3 (regression for G4) is the first gate: it failed before the fix.

const ONE := Fixed.ONE
const FIX := "res://tests/fixtures/rules"
const BENCH := 0

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray([FIX]))
	return _loader


## A 1v1 ruleset on the fixture duel with no zones. `withdrawal` switches the
## walk-off victory on or off for the scenario.
func _rules(withdrawal: bool = true) -> BattleRules:
	var defs := _l().defs.duplicate()
	var rs: Dictionary = _l().templates.values_of("standard").duplicate(true)
	defs.append({"id": "bench_rules", "kind": "ruleset", "values": rs})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["ruleset"] = "bench_rules"
	sc["zones"] = []
	sc["victory"]["withdrawal"] = withdrawal
	sc["victory"]["annihilation"] = true
	defs.append({"id": "bench", "kind": "scenario", "values": sc})
	var t := TemplateTable.build(defs)
	assert_eq(DataSchema.validate(t), PackedStringArray())
	var r := BattleRules.compile(t, "bench", _l().data_hash)
	assert_eq(r.errors, PackedStringArray())
	return r


## One fielded rifle squad a side, the way a 1v1 starts.
func _battle(r: BattleRules) -> BattleState:
	var s := BattleState.new(1, r, 1)
	BattleSetup.spawn_squad(s, 1, r.squad_index("rifle_squad"), 20 * ONE, 50 * ONE, 0)
	BattleSetup.spawn_squad(s, 2, r.squad_index("rifle_squad"), 160 * ONE, 50 * ONE, 2)
	Centroids.update(s)
	return s


## Spawns a bench squad for `player`: alive, on no field slot.
func _bench(s: BattleState, player: int) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index("rifle_squad"), 100 * ONE, 90 * ONE, 0)
	s.squads.set_value(sid, &"slot", BENCH)
	return sid


## The fielded squad of `player` (the first one spawned for that side).
func _lead(s: BattleState, player: int) -> int:
	for row in s.squads.count():
		if s.squads.player[row] == player and s.squads.slot[row] != BENCH:
			return s.squads.id_at(row)
	return -1


## Faints a squad the way the health system does: no units, destroyed.
func _faint(s: BattleState, sid: int) -> void:
	s.squads.set_value(sid, &"alive", 0)
	s.squads.set_value(sid, &"destroyed", 1)


# --- Test A3 (regression for G4): the bench keeps the side in the battle ---

## 1v1. The lead is hit to zero; the side has five bench creatures alive. The
## battle must not end: the side has reserves left and a forced switch comes.
func test_A3_annihilation_counts_the_bench() -> void:
	var s := _battle(_rules())
	for k in 5:
		_bench(s, 2)
	_faint(s, _lead(s, 2))
	TurnResolution.check_victory(s)
	assert_false(s.is_over(), "a bench creature keeps the side in the battle")
	assert_eq(s.result, {}, "no result is set")


## Once the bench is gone too, the same faint is a loss by annihilation.
func test_bench_empty_then_annihilation_ends_the_battle() -> void:
	var s := _battle(_rules())
	var benched: Array[int] = [_bench(s, 2), _bench(s, 2)]
	_faint(s, _lead(s, 2))
	TurnResolution.check_victory(s)
	assert_false(s.is_over(), "two bench creatures still stand")
	for sid in benched:
		_faint(s, sid)
	TurnResolution.check_victory(s)
	assert_true(s.is_over())
	assert_eq(s.result["winner"], 1)
	assert_eq(s.result["reason"], "annihilation")


## The bench is not on the field: it is not active, so it is not in the
## fielded count, not in zone capture and not a fire target.
func test_bench_squad_is_not_active() -> void:
	var s := _battle(_rules())
	var sid := _bench(s, 2)
	var row := s.squads.row_of(sid)
	assert_false(s.squads.is_active(row), "a bench squad is not active")
	assert_true(s.squads.alive[row] > 0, "but it keeps its HP")
	assert_true(s.squads.is_active(s.squads.row_of(_lead(s, 2))), "a fielded squad is active")


## A withdrawn squad is not counted as alive or as bench: a walk-off with an
## empty bench still ends the battle by the withdrawal victory, as before.
func test_withdrawn_squad_is_not_counted_and_withdrawal_still_wins() -> void:
	var s := _battle(_rules(true))
	var lead := _lead(s, 2)
	s.squads.set_value(lead, &"withdrawn", 1)
	TurnResolution.check_victory(s)
	assert_true(s.is_over())
	assert_eq(s.result["winner"], 1)
	assert_eq(s.result["reason"], "withdrawal")


## A walk-off with reserves left is not a loss: the bench blocks the
## withdrawal victory, the same way it blocks annihilation.
func test_bench_blocks_the_withdrawal_victory() -> void:
	var s := _battle(_rules(true))
	s.squads.set_value(_lead(s, 2), &"withdrawn", 1)
	_bench(s, 2)
	TurnResolution.check_victory(s)
	assert_false(s.is_over(), "a side with a bench creature has not lost")


## Withdrawn squads do not keep a side alive: a side whose only other squads
## are withdrawn, with no bench, is out once its field is empty.
func test_withdrawn_squads_do_not_keep_the_side_alive() -> void:
	var s := _battle(_rules(false))
	var extra := BattleSetup.spawn_squad(s, 2, s.rules.squad_index("rifle_squad"), 120 * ONE, 60 * ONE, 0)
	s.squads.set_value(extra, &"withdrawn", 1)
	_faint(s, _lead(s, 2))
	TurnResolution.check_victory(s)
	assert_true(s.is_over())
	assert_eq(s.result["winner"], 1)
	assert_eq(s.result["reason"], "annihilation")


## The bench survives a save and restore, with its slot.
func test_bench_round_trips_through_a_snapshot() -> void:
	var r := _rules()
	var s := _battle(r)
	var sid := _bench(s, 2)
	var t := BattleState.new(1, r, 1)
	t.restore(s.snapshot())
	var row := t.squads.row_of(sid)
	assert_true(row >= 0, "the bench squad is restored")
	assert_eq(t.squads.slot[row], BENCH)
	assert_false(t.squads.is_active(row))


## A bench squad changes the state hash; a battle with no bench does not
## (core battles stay hash-equal, the column is hashed only when set).
func test_bench_changes_the_hash_only_when_present() -> void:
	var r := _rules()
	var core_a := _battle(r)
	var core_b := _battle(r)
	assert_eq(core_a.state_hash(), core_b.state_hash(), "two core battles hash alike")
	var with_bench := _battle(r)
	_bench(with_bench, 2)
	assert_ne(with_bench.state_hash(), core_a.state_hash(), "a bench squad is hashed")
