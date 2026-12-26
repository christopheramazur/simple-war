extends GutTest
## A creature fires its moves in battle through the strike op (sw-mg7p;
## ArenaMoveFire, arena 02 §2.4, §2.5, §2.8): power, element and accuracy come
## from the move; a move on cooldown or out of points is not fired; with no
## usable move the body weapon (the Basic attack) fires.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## A cindermole (player 1, moves Cinder Puff 12 m then Burrow Strike 2 m)
## and a tidewisp (player 2) `gap` m east, both on the field.
func _battle(gap: float) -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 3)
	var st := s.state
	var a := BattleSetup.spawn_squad(st, 1, st.rules.squad_index("cindermole"), 20 * ONE, 40 * ONE, 0)
	var b := BattleSetup.spawn_squad(st, 2, st.rules.squad_index("tidewisp"), 20 * ONE + int(gap * ONE), 40 * ONE, Fixed.ANGLE_HALF)
	for sid in [a, b]:
		st.squads.set_value(sid, &"slot", 3)
	Centroids.update(st)
	return [st, a, b]


func _of(events: Array, type: StringName, squad: int) -> Array:
	var out := []
	for e in events:
		if e.type == type and e.data.get("squad", -1) == squad:
			out.append(e)
	return out


func _unit_row(st: BattleState, squad: int) -> int:
	for row in st.units.count():
		if st.units.squad[row] == squad:
			return row
	return -1


## The team scenario through the preview into turn 1 (as test_arena_preview).
func _session() -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_team_2v2", 11)
	s.ready(1)
	s.ready(2)
	return s


func _sid(s: BattleSession, player: int, creature: String) -> int:
	return ArenaPreview.squads_of(s.state, player)[creature]


## Plays `turns` turns with player 1's cindermole attack-moving on player 2's
## mossbound (sw-l1su.30: it closes until it sees it, then fires); returns
## every event of those turns.
func _play(s: BattleSession, turns: int) -> Array:
	var mine := _sid(s, 1, "cindermole")
	var trow := s.state.squads.row_of(_sid(s, 2, "mossbound"))
	var all := []
	for _t in turns:
		s.submit_orders(1, [{"squad": mine, "type": "attack_move", "x": s.state.squads.cx[trow], "y": s.state.squads.cy[trow]}])
		for _i in 6:
			s.ready(1)
			s.ready(2)
		all.append_array(s.state.turn_log)
		if s.is_over():
			break
	return all


func test_moves_compile_with_their_battle_values() -> void:
	var r: BattleRules = _battle(10.0)[0].rules
	var puff: Dictionary = r.move_info["cinder_puff"]
	assert_eq(puff["power"], 40)
	assert_eq(puff["accuracy_pm"], 950)
	assert_eq(puff["range"], 12 * ONE)
	assert_eq(puff["points"], 15)
	assert_eq(r.damage_types[puff["dtype"]], "ember")
	var c: Dictionary = r.creature_of[r.squad_index("cindermole")]
	assert_eq(c["fire_moves"], PackedStringArray(["cinder_puff", "burrow_strike"]))


## (a) In a battle the creature damages its target through its move's
## strike: Cinder Puff's power and element, not the borrowed weapon.
func test_a_creature_damages_through_its_move_strike() -> void:
	var s := _session()
	var mine := _sid(s, 1, "cindermole")
	var ev := _play(s, 14)
	var used := _of(ev, &"move_used", mine)
	assert_gt(used.size(), 0, "the cindermole fires a move")
	if used.is_empty():
		return
	assert_eq(used[0].data["move"], "cinder_puff", "the first move in reach")
	var strikes := _of(ev, &"strike", mine)
	assert_eq(strikes.size(), used.size(), "every fired move is one strike")
	assert_eq(strikes[0].data["element"], "ember")
	assert_eq(strikes[0].data["power"], 40, "power from the move")
	var landed := 0
	for e in strikes:
		landed += int(e.data["damage"])
	assert_gt(landed, 0, "its strikes land")
	var trow := s.state.squads.row_of(_sid(s, 2, "mossbound"))
	assert_gt(s.state.squads.hp_lost[trow], 0, "the mossbound is hurt")


## (b) A move on cooldown is not fired again until its cooldown ends. Any
## move waits a turn after the last (one move a turn); Cinder Puff here has
## a two-turn cooldown, so the second turn still refuses it.
func test_a_move_on_cooldown_waits_for_it_to_end() -> void:
	var b3 := _battle(10.0)
	var st: BattleState = b3[0]
	var r := st.rules
	var info: Dictionary = r.move_info["cinder_puff"]
	var was: int = info["cooldown_turns"]
	info["cooldown_turns"] = 2
	var sq := st.squads
	var ra := sq.row_of(b3[1])
	var rb := sq.row_of(b3[2])
	var urow := _unit_row(st, b3[1])
	var targets := Centroids.units_of(st, rb)
	var tpt := r.ticks_per_turn
	var first := ArenaMoveFire.fire(st, ra, urow, rb, targets)
	var again := ArenaMoveFire.fire(st, ra, urow, rb, targets)
	st.tick += tpt
	var turn2 := ArenaMoveFire.fire(st, ra, urow, rb, targets)
	assert_false(ArenaMoveFire.paced(st, b3[1]), "a turn on, moves may fire again")
	assert_true(ArenaMoveFire.cooling(st, b3[1], 0), "but Cinder Puff still cools")
	st.tick += tpt - 1
	var still := ArenaMoveFire.fire(st, ra, urow, rb, targets)
	st.tick += 1
	var after := ArenaMoveFire.fire(st, ra, urow, rb, targets)
	info["cooldown_turns"] = was
	assert_eq(first.get("move", ""), "cinder_puff")
	assert_true(again.is_empty(), "the same tick: nothing more fires")
	assert_true(turn2.is_empty(), "cooling (Burrow Strike is out of reach): nothing fires")
	assert_true(still.is_empty(), "one tick before its cooldown ends it still cools")
	assert_eq(after.get("move", ""), "cinder_puff", "two turns later it fires again")


## In a whole battle: Cinder Puff on a long cooldown fires once; the
## creature goes on fighting meanwhile (its other move or body weapon).
func test_in_battle_a_cooling_move_is_not_fired_again() -> void:
	var s := _session()
	var mine := _sid(s, 1, "cindermole")
	s.state.rules.move_info["cinder_puff"]["cooldown_turns"] = 4
	var ev := _play(s, 8)
	var puffs := _of(ev, &"move_used", mine).filter(func(e: SimEvent) -> bool: return e.data["move"] == "cinder_puff")
	var fired := _of(ev, &"squad_fired", mine)
	assert_gt(puffs.size(), 0, "it fires Cinder Puff")
	for i in range(1, puffs.size()):
		assert_true(puffs[i].tick - puffs[i - 1].tick >= 4 * s.state.rules.ticks_per_turn, "four turns between puffs")
	assert_gt(fired.size(), puffs.size(), "it fires something else while Cinder Puff cools")


## Points run out (R-MP1); then the body weapon fires (the Basic attack).
func test_points_run_out_then_the_body_weapon_fires() -> void:
	var s := _session()
	var mine := _sid(s, 1, "cindermole")
	var st := s.state
	st.rules.move_info["cinder_puff"]["points"] = 1
	st.rules.move_info["burrow_strike"]["points"] = 0
	var ev := _play(s, 14)
	var used := _of(ev, &"move_used", mine)
	var fired := _of(ev, &"squad_fired", mine)
	assert_eq(used.size(), 1, "one point, one puff; no Burrow Strike points")
	assert_gt(fired.size(), used.size(), "it keeps fighting with its body's weapon")
	assert_eq(ArenaMoveFire.points_left(st, mine, "cinder_puff", 0), 0)


func test_a_fired_move_is_revealed_after_the_turn() -> void:
	var s := _session()
	var mine := _sid(s, 1, "cindermole")
	_play(s, 6)
	assert_true((s.state.revealed_moves.get(mine, PackedStringArray()) as PackedStringArray).has("cinder_puff"))


func test_move_state_is_hashed_and_saved() -> void:
	var s := _session()
	var st := s.state
	_play(s, 6)
	assert_false(st.move_state.is_empty(), "the battle holds move state")
	assert_true((st.snapshot()["battle"] as Dictionary).has("move_state"))
	var h := st.state_hash()
	var keep: Dictionary = st.move_state.duplicate(true)
	st.move_state.clear()
	assert_ne(h, st.state_hash(), "move state is in the hash")
	st.move_state = keep
