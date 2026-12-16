extends GutTest
## Stats timing (sw-4sc0): the benchmark timer in Stats changes no result.
## The same battle with modifiers on every squad and unit ends with the same
## state hash whether the timer is off or on, and only the timed run counts
## reads. tools/bench_stat_reads.gd reports the share of tick time they cost.

const ONE := Fixed.ONE
const TICKS := 60

static var _rules_cache: BattleRules


func _rules() -> BattleRules:
	if _rules_cache == null:
		var l := PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
		_rules_cache = BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	return _rules_cache


## Six rifle squads a side, attack-moving across the centre, each squad under
## "inspired" and each unit under "hardy".
func _battle(r: BattleRules) -> BattleState:
	var s := BattleState.new(1, r, 1)
	var st := r.squad_index("rifle_squad")
	for i in 6:
		var y := 30 + i * 14
		var a := BattleSetup.spawn_squad(s, 1, st, 60 * ONE, y * ONE, 0)
		var b := BattleSetup.spawn_squad(s, 2, st, 140 * ONE, y * ONE, Fixed.ANGLE_HALF)
		Centroids.update(s)
		var ra := s.squads.row_of(a)
		var rb := s.squads.row_of(b)
		BattleOrders.set_order(s, ra, BattleSquads.Order.ATTACK_MOVE, s.squads.cx[rb], s.squads.cy[rb], -1, 0)
		BattleOrders.set_order(s, rb, BattleSquads.Order.ATTACK_MOVE, s.squads.cx[ra], s.squads.cy[ra], -1, 0)
	Centroids.update(s)
	var ib := r.fx.index_of("inspired")
	var hb := r.fx.index_of("hardy")
	for srow in s.squads.count():
		var sid := s.squads.id_at(srow)
		Effects.apply(s, ib, sid)
		for urow: int in Centroids.units_of(s, srow):
			Effects.apply(s, hb, sid, s.units.id_at(urow))
	return s


## Runs the battle and returns [state hash, reads counted] for the timer state.
func _run(timed: bool) -> Array:
	var r := _rules()
	var s := _battle(r)
	var sim := BattleSim.new()
	Stats.reads = 0
	Stats.read_usec = 0
	Stats.timing = timed
	for t in TICKS:
		if t % r.ticks_per_turn == 0:
			s.begin_turn()
		sim.runner.step(s)
	Stats.timing = false
	var reads := Stats.reads
	Stats.reads = 0
	Stats.read_usec = 0
	return [s.state_hash().hex_encode(), reads]


func test_timer_changes_no_result() -> void:
	var off := _run(false)
	var on := _run(true)
	assert_eq(on[0], off[0], "same state hash with the timer on and off")
	assert_eq(off[1], 0, "no reads counted with the timer off")
	assert_gt(on[1], 0, "reads counted with the timer on")


func test_reads_return_base_without_modifiers() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var sid := BattleSetup.spawn_squad(s, 1, r.squad_index("rifle_squad"), 60 * ONE, 50 * ONE, 0)
	Centroids.update(s)
	var srow := s.squads.row_of(sid)
	var urow: int = Centroids.units_of(s, srow)[0]
	assert_eq(Stats.squad(s, srow, &"defense.flat", 7), 7)
	assert_eq(Stats.unit(s, urow, &"defense.flat", 7), 7)
	assert_false(Stats.unit_has_mods(s, urow, &"unit.hp"))
	assert_false(Stats.squad_has_mods(s, srow, &"defense.flat"))
	assert_false(Stats.restores(s, sid, -1, &"unit.hp"))


## sw-sepf: the derived stat index (mod_stats) and the nested restore keys
## follow the modifiers: a copied battle reads the same values, a stat no
## modifier touches reads its base, and restore scope is kept apart.
func test_copy_keeps_reads_and_index() -> void:
	var r := _rules()
	var s := _battle(r)
	var sim := BattleSim.new()
	for t in 20:
		if t % r.ticks_per_turn == 0:
			s.begin_turn()
		sim.runner.step(s)
	var c := BattleState.new(1, r, 1)
	c.copy_from(s)
	assert_eq(c.mod_stats.size(), s.mod_stats.size(), "copy carries the stat index")
	assert_true(s.mod_stats.has(&"unit.hp"), "hardy touches unit.hp")
	var srow := 0
	var urow: int = Centroids.units_of(s, srow)[0]
	var sid := s.squads.id_at(srow)
	var uid := s.units.id_at(urow)
	assert_eq(Stats.unit(c, urow, &"weapon.modes.*.accuracy", 100 * ONE), Stats.unit(s, urow, &"weapon.modes.*.accuracy", 100 * ONE))
	assert_eq(Stats.unit(c, urow, &"unit.hp", 100 * ONE), Stats.unit(s, urow, &"unit.hp", 100 * ONE))
	assert_eq(Stats.unit(s, urow, &"movement.walk", 77 * ONE), 77 * ONE, "untouched stat reads its base")
	assert_false(Stats.squad_has_mods(s, srow, &"movement.walk"))
	assert_false(Stats.restores(s, sid, uid, &"unit.hp"), "hardy does not restore")
	assert_false(Stats.restores(s, sid, -1, &"unit.hp"), "nor at squad scope")
