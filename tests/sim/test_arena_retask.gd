extends GutTest
## Mid-turn re-tasking (sw-l1su.69, ArenaRetask): an attack order whose
## target leaves the field turns on the nearest foe; a creature that has just
## landed from a switch-in starts fighting freely; a format without `retask`
## changes nothing.

const ONE := Fixed.ONE
const BENCH := BattleSquads.BENCH

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _session() -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 11)
	assert_not_null(s, "the arena scenario compiles")
	return s


## The `index`-th squad of `player`, given field slot `slot`.
func _field(s: BattleSession, player: int, index: int, slot: int) -> int:
	var rows: Array[int] = []
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player:
			rows.append(row)
	var sid := s.state.squads.id_at(rows[index])
	s.state.squads.set_value(sid, &"slot", slot)
	return sid


func _events(s: BattleSession, type: StringName) -> Array:
	var out := []
	for e in s.state.turn_log:
		if e.type == type:
			out.append(e.data)
	return out


func _place(s: BattleSession, sid: int, x: int, y: int) -> void:
	BattleDeploy.place(s.state, sid, x * ONE, y * ONE, 0,
		PackedInt64Array([0, 0, Fixed.from_int(s.state.rules.width), Fixed.from_int(s.state.rules.height)]))
	Centroids.update(s.state)


func test_an_attack_on_a_foe_that_fainted_turns_on_the_nearest_foe() -> void:
	var s := _session()
	var st := s.state
	var me := _field(s, 1, 0, 1)
	var gone := _field(s, 2, 0, 1)
	var near := _field(s, 2, 1, 2)
	_place(s, me, 20, 30)
	_place(s, gone, 30, 30)
	_place(s, near, 34, 36)
	var row := st.squads.row_of(me)
	BattleOrders.set_order(st, row, BattleSquads.Order.ATTACK, 0, 0, gone, 1)
	ArenaRetask.new().run(st)
	assert_eq(st.squads.target[row], gone, "nothing changes while the target stands")
	st.squads.set_value(gone, &"destroyed", 1)
	ArenaRetask.new().run(st)
	var o := st.squads.order[row]
	assert_true(o in [BattleSquads.Order.ATTACK, BattleSquads.Order.ATTACK_MOVE], "it fights on")
	if o == BattleSquads.Order.ATTACK:
		assert_eq(st.squads.target[row], near, "on the foe still standing")
	assert_eq(st.squads.run[row], 1, "it keeps running")
	assert_eq(ArenaRetask.retask(st, row, "target_down"), near, "the nearest foe")


func test_a_creature_that_lands_from_a_switch_starts_fighting() -> void:
	var s := _session()
	_field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	_field(s, 1, 0, 1)
	_field(s, 1, 1, 2)
	var bench := BattleSetup.spawn_squad(s.state, 2, s.state.rules.squad_index("rifle_squad"), 100 * ONE, 90 * ONE, 0)
	s.state.squads.set_value(bench, &"slot", BENCH)
	Centroids.update(s.state)
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}]), PackedStringArray())
	s.ready(1)
	s.ready(2)
	for _i in 4:
		if s.phase_name() == "PLANNING" or s.is_over():
			break
		s.ready(1)
		s.ready(2)
	var landed := _events(s, &"retask").filter(func(d: Dictionary) -> bool: return d["squad"] == bench)
	assert_eq(landed.size(), 1, "re-tasked once")
	assert_eq(landed[0]["reason"], "landed")
	assert_ne(s.state.squads.order[s.state.squads.row_of(bench)], BattleSquads.Order.HOLD, "no longer holding")


func test_a_format_without_retask_leaves_the_order() -> void:
	var s := _session()
	var st := s.state
	st.rules.switch_retask = false
	var me := _field(s, 1, 0, 1)
	var gone := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var row := st.squads.row_of(me)
	BattleOrders.set_order(st, row, BattleSquads.Order.ATTACK, 0, 0, gone, 0)
	st.squads.set_value(gone, &"destroyed", 1)
	ArenaRetask.new().run(st)
	assert_eq(st.squads.target[row], gone)
	assert_eq(st.squads.order[row], BattleSquads.Order.ATTACK)
