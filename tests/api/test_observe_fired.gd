extends GutTest
## The per-unit "fired" flag of the observation (sw-ckf4): true only for a unit
## that fired on the last completed tick, from the sim's fire record. It is set
## for every unit the viewer is shown, enemies included. Cooling down does not
## count: a unit still in its cooldown keeps the attacking bit but is not fired.


## A 2v2: each side has two squads, so the observation holds several units.
func _match() -> ArenaMatch:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(["cindermole", "tidewisp"]), PackedStringArray(["shellguard", "mossbound"]), 4)
	assert_true(m.start(), m.error)
	return m


## The observed unit dicts by unit ID.
func _by_id(obs: Dictionary) -> Dictionary:
	var out := {}
	for u: Dictionary in obs["units"]:
		out[u["id"]] = u
	return out


## The state's unit rows of squad `sid`.
func _rows_of(st: BattleState, sid: int) -> Array:
	var out := []
	for row in st.units.count():
		if st.units.squad[row] == sid:
			out.append(row)
	return out


func test_a_unit_that_fired_on_the_last_tick_is_flagged_and_one_that_did_not_is_not() -> void:
	var m := _match()
	var st := m.state()
	# The enemy's units first, then our own, for three units to tell apart.
	var rows: Array = _rows_of(st, m.run.sids["p2_0"]) + _rows_of(st, m.run.sids["p2_1"]) + _rows_of(st, m.run.sids["p1_0"])
	assert_gt(rows.size(), 2, "the battle has three units to tell apart")
	st.tick = 10
	st.units.fired_tick[rows[0]] = 9  # fired on the last completed tick
	st.units.fired_tick[rows[1]] = 5  # last fired long ago, still cooling down
	st.units.cooldown[rows[1]] = 3
	st.units.fired_tick[rows[2]] = 7  # last fired two ticks ago
	var seen := _by_id(BattleSession.observe_state(st, Perspective.omniscient()))
	var fired: Dictionary = seen[st.units.id_at(rows[0])]
	assert_true(fired["fired"], "a unit that fired on the last tick is flagged")
	assert_ne(int(fired["acts"]) & BattleSession.ACT_ATTACKING, 0, "and it shows the attacking bit")
	var cooling: Dictionary = seen[st.units.id_at(rows[1])]
	assert_false(cooling["fired"], "a unit cooling down after its shot is not flagged")
	assert_ne(int(cooling["acts"]) & BattleSession.ACT_ATTACKING, 0, "cooldown still sets the attacking bit")
	assert_false(seen[st.units.id_at(rows[2])]["fired"], "a unit that fired two ticks ago is not flagged")


func test_real_shots_flag_units_of_the_squads_that_fired() -> void:
	var m := _match()
	# Checked after every tick, as the sim ends it: the squads whose shot the
	# turn log has on that tick, against the flags of their units.
	var checked := {"flagged": 0, "fired_squads": 0}
	var sim: Object = m.run._sim
	var inner: Callable = sim.tick_hook
	sim.tick_hook = func(st: BattleState) -> void:
		if inner.is_valid():
			inner.call(st)
		var fired_squads := {}
		for e: SimEvent in st.turn_log:
			if e.type == &"squad_fired" and e.tick == st.tick - 1:
				fired_squads[int(e.data["squad"])] = true
		var seen := _by_id(BattleSession.observe_state(st, Perspective.omniscient()))
		for sid: int in fired_squads:
			checked["fired_squads"] += 1
			var any := false
			for row in _rows_of(st, sid):
				any = any or bool(seen.get(st.units.id_at(row), {}).get("fired", false))
			assert_true(any, "squad %d fired, so one of its units is flagged" % sid)
		for row in st.units.count():
			var u: Dictionary = seen.get(st.units.id_at(row), {})
			if u.is_empty() or not u["fired"]:
				continue
			checked["flagged"] += 1
			assert_true(fired_squads.has(st.units.squad[row]), "a flagged unit's squad fired on the last tick")
	for t in 8:
		assert_true(m.play_turn({}), m.error)
		if checked["flagged"] > 0 or m.is_over():
			break
	sim.tick_hook = inner
	assert_gt(checked["fired_squads"], 0, "a squad fired on a tick the turn log has")
	assert_gt(checked["flagged"], 0, "a unit that fired was flagged")
