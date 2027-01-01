extends GutTest
## Persistent aim (GDD 02 §2.16 The three aims, Aiming, Trigger control;
## sw-ln92.6): the three characters, the relations the numbers must keep
## whatever they are tuned to, and that an aim is saved, bounded and the same at
## any tick rate. Fair sides: test_fair_sides.gd.

const ONE := Fixed.ONE
const CHARACTERS := "res://data/sim/workshop/mf1_aim_characters.json"
const WEAPONS := "res://data/sim/workshop/grids/mf1_aim_weapons.json"

static var _grid: WorkshopGrid
static var _cells := {}


# --- helpers ------------------------------------------------------------------

## The scenario shows the line trooper's Morale break, far longer than a
## character takes to show: two turns do.
func _characters(tune: Dictionary = {}, turns: int = 2) -> WorkshopRun:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CHARACTERS))
	d["tune"] = _merged(d["tune"], tune)
	d["turns"] = turns
	var run := WorkshopRun.execute(WorkshopScenario.from_dict(d), WorkshopScenario.BASE, true, true)
	assert_eq(run.errors, PackedStringArray())
	return run


static func _merged(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate(true)
	for k: String in b:
		out[k] = _merged(out[k], b[k]) if out.get(k) is Dictionary and b[k] is Dictionary else b[k]
	return out


## Every shot of squad `key`, in mrad off true.
func _shots(run: WorkshopRun, key: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for frame: Dictionary in run.debug_frames.values():
		for u: Dictionary in frame["units"]:
			if u["squad"] == run.sids[key] and u.has("aim_log"):
				var t: PackedFloat32Array = u["aim_log"]
				var last := t.size() - BattleLayers.LOG_STRIDE
				if int(t[last]) == frame["tick"] and not is_nan(t[last + 3]):
					out.append(t[last + 3])
	return out


static func _middle(shots: PackedFloat32Array) -> float:
	var sum := 0.0
	for s in shots:
		sum += s
	return sum / maxi(shots.size(), 1)


static func _spread(shots: PackedFloat32Array) -> float:
	var m := _middle(shots)
	var sum := 0.0
	for s in shots:
		sum += (s - m) ** 2
	return sqrt(sum / maxi(shots.size(), 1))


## The share of shots within `mrad` of true.
static func _true_share(shots: PackedFloat32Array, mrad: float) -> float:
	var n := 0
	for s in shots:
		n += 1 if absf(s) <= mrad else 0
	return float(n) / maxi(shots.size(), 1)


func _cell(weapon: String, pools: int, moves: String, distance: int) -> Dictionary:
	if _grid == null:
		_grid = WorkshopGrid.load_file(WEAPONS)
		assert_eq(_grid.errors, PackedStringArray())
	var key := "weapon=%s,pools=%d,target_moves=%s,distance=%d" % [weapon, pools, moves, distance]
	if not _cells.has(key):
		_cells[key] = _grid.run_cell(key)
	assert_eq(_cells[key]["error"], "", key)
	return _cells[key]["values"]


# --- the three characters -----------------------------------------------------

func _assert_characters(run: WorkshopRun, what: String) -> void:
	var line := _shots(run, "line")
	var snap := _shots(run, "snap")
	var brute := _shots(run, "brute")
	assert_gt(_spread(line), 1.4 * _spread(brute), "%s: with the same gun the line trooper sprays, the brute's group is tight" % what)
	assert_lt(_true_share(brute, 20.0), 0.2, "%s: the brute rarely hits true" % what)
	assert_gt(absf(_middle(brute)), 2.0 * _spread(brute), "%s: the group lies beside the target" % what)
	# The snap-shooter: true, then wide, over and over.
	assert_between(_true_share(snap, 20.0), 0.2, 0.5, "%s: about every third is true" % what)
	var longest := 0
	var since := 0
	for s in snap:
		since = 0 if absf(s) <= 20.0 else since + 1
		longest = maxi(longest, since)
	assert_lt(longest, 5, "%s: never long without one" % what)


func test_two_axes_make_the_three_characters() -> void:
	_assert_characters(_characters(), "20 ticks a second")


func test_they_stay_who_they_are_at_ten_ticks_a_second() -> void:
	_assert_characters(_characters({"standard": {"ticks_per_second": 10}}), "10 ticks a second")


## What a unit believes follows its pools and its target: both stand still, so
## it does, whatever recoil and corrections do to the weapon.
func test_a_belief_stands_still_while_pools_and_target_do() -> void:
	var run := _characters()
	for key: String in ["line", "snap", "snap_elite", "brute"]:
		var beliefs := {}
		var aims := {}
		for frame: Dictionary in run.debug_frames.values():
			for u: Dictionary in frame["units"]:
				if u["squad"] == run.sids[key] and u.has("aim_log"):
					var t: PackedFloat32Array = u["aim_log"]
					beliefs[snappedf(t[t.size() - BattleLayers.LOG_STRIDE + 2], 0.1)] = true
					aims[snappedf(t[t.size() - BattleLayers.LOG_STRIDE + 1], 0.1)] = true
		assert_eq(beliefs.size(), 1, "%s: one belief" % key)
		assert_gt(aims.size(), 10, "%s: while its aim moves" % key)


## Pools count in points: an elite at 80 of 160 beats an ordinary squad at 52
## of 100, though both stand at their Neutral.
func test_an_elite_with_the_same_weapon_shoots_better() -> void:
	var run := _characters()
	assert_gt(_true_share(_shots(run, "snap_elite"), 20.0), 2.0 * _true_share(_shots(run, "snap"), 20.0))
	assert_lt(_spread(_shots(run, "snap_elite")), 0.5 * _spread(_shots(run, "snap")))


## The governor at work (GDD 02 §2.8): Stamina is paid from Morale, and only
## Morale that is Broken takes from Instinct and Prowess. A bigger Stamina pool
## wants less of it.
func test_morale_pays_for_recoil_and_breaks_for_the_line_trooper_only() -> void:
	var run := _characters({}, 8)
	var least := {}
	for frame: Dictionary in run.debug_frames.values():
		for q: Dictionary in frame["squads"]:
			for key: String in ["line", "brute"]:
				if q["id"] == run.sids[key]:
					var at: Dictionary = least.get_or_add(key, {"morale": INF, "prowess": INF})
					for p: String in at:
						at[p] = minf(at[p], q["pools"][p][0])
	assert_lt(least["line"]["morale"], 15.0, "the line trooper's Morale breaks")
	assert_lt(least["line"]["prowess"], 50.0, "and takes from Prowess")
	assert_gt(least["brute"]["morale"], 30.0, "the brute's holds")
	assert_almost_eq(float(least["brute"]["prowess"]), 52.0, 0.5)


# --- relations ----------------------------------------------------------------

## Better pools hit at least as often. A cell of 28 shots moves by whole
## shots, so three of them are let go.
func test_better_pools_hit_at_least_as_often() -> void:
	for weapon: String in ["range_automatic_rifle", "range_carbine", "range_lmg", "range_slow_bolt", "range_lobber", "range_vehicle_gun"]:
		for moves: String in ["still", "crossing", "weaving"]:
			var was := 0.0
			for pools: int in [10, 52, 95]:
				var v := _cell(weapon, pools, moves, 40)
				assert_gt(float(v["hit_share"]), was - 3.0 / float(v["shots"]), "%s at a target %s, pools %d" % [weapon, moves, pools])
				was = v["hit_share"]


func test_a_zigzag_throws_off_slow_projectiles() -> void:
	for pools: int in [52, 95]:
		var slow := float(_cell("range_slow_bolt", pools, "weaving", 40)["hit_share"])
		assert_lt(slow, 0.6 * float(_cell("range_carbine", pools, "weaving", 40)["hit_share"]), "than fast ones, pools %d" % pools)
		assert_lt(slow, 0.6 * float(_cell("range_slow_bolt", pools, "still", 40)["hit_share"]), "than at one that stands, pools %d" % pools)


func test_a_tripod_costs_less_stamina() -> void:
	for pools: int in [10, 52, 95]:
		assert_gt(float(_cell("range_lmg_tripod", pools, "still", 40)["stamina"]), float(_cell("range_lmg", pools, "still", 40)["stamina"]), "pools %d" % pools)


## Slow careful fire gives the corrections time to take the kick out again:
## three times its recoil costs it little against none at all, where full auto
## loses a good share. Hits count, not hits a shot: a kick also makes it wait.
func test_handling_hardly_touches_slow_careful_fire() -> void:
	var hits := {}
	for weapon: Array in [["range_carbine", 15], ["range_lmg", 14]]:
		for kick: int in [0, weapon[1]]:
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WEAPONS))
			d["axes"] = {"weapon": [weapon[0]]}
			d["distance"] = 40
			d["tune"][weapon[0]] = {"handling": {"recoil_mrad": kick}}
			var g := WorkshopGrid.from_dict(d)
			assert_eq(g.errors, PackedStringArray())
			var v: Dictionary = g.run_cell(g.cells.keys()[0])["values"]
			hits["%s %s" % [weapon[0], "kicks" if kick > 0 else "still"]] = float(v["hit_share"]) * float(v["shots"])
	assert_gt(hits["range_carbine kicks"], 0.85 * hits["range_carbine still"])
	assert_lt(hits["range_lmg kicks"], 0.75 * hits["range_lmg still"])


# --- bounds, trigger, saving --------------------------------------------------

func _rules(tune: Dictionary = {}) -> BattleRules:
	var defs := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).defs.duplicate(true)
	for d: Dictionary in defs:
		if d.get("id") == "standard":
			d["values"] = _merged(d["values"], {"fire": {"aim_model": "persistent"}})
		if tune.has(d.get("id")):
			d["values"] = _merged(d["values"], tune[d["id"]])
	var r := BattleRules.compile(TemplateTable.build(defs), "duel_crossroads")
	assert_eq(r.errors, PackedStringArray())
	return r


## Two squads that face each other, `gap` metres apart, the first attacking.
func _duel(r: BattleRules, a: String = "rifle_squad", b: String = "rifle_squad", gap: int = 25) -> BattleState:
	var s := BattleState.new(1, r, 1)
	var y := r.height * ONE / 2
	var one := BattleSetup.spawn_squad(s, 1, r.squad_index(a), 20 * ONE, y, 0)
	var two := BattleSetup.spawn_squad(s, 2, r.squad_index(b), (20 + gap) * ONE, y, Fixed.ANGLE_HALF)
	Centroids.update(s)
	BattleSim.new().runner.step(s)  # the first look: orders need a target in sight
	assert_eq(BattleOrders.apply(s, 1, [{"squad": one, "type": "attack", "target": two}]), PackedStringArray())
	return s


func _own(s: BattleState, row: int) -> bool:
	return s.squads.player[s.squads.row_of(s.units.squad[row])] == 1


## Nothing runs away: whatever the pools, no aim passes the caps.
func test_every_error_stays_within_its_cap() -> void:
	var r := _rules({"lmg": {"handling": {"recoil_mrad": 500, "recoil_cap_mrad": 5000}}})
	for full: bool in [false, true]:
		var s := _duel(r, "heavy_weapons_team", "scout_team", 40)
		var sim := BattleSim.new()
		var worst := 0
		for _t in 10 * r.tps:
			for pool in 5:
				for row in s.squads.count():
					s.squads.set_value(s.squads.id_at(row), BattleSquads.POOLS[pool], 100 * ONE if full else 0)
			sim.runner.step(s)
			for row in s.units.count():
				for c: StringName in [&"aim_e", &"aim_b", &"aim_r", &"aim_rb"]:
					worst = maxi(worst, absi(s.units.get(c)[row]))
		assert_gt(worst, 0, "they aimed")
		assert_lte(worst, r.aim.cap, "pools %s" % ("full" if full else "empty"))


## A burst is one attack: its shots all leave, though the target falls.
func test_a_burst_finishes() -> void:
	var r := _rules({"rifle": {"modes": {"aimed": {"shots": 6, "interval_s": "0.1", "cooldown_s": 3}}}})
	var s := _duel(r)
	var sim := BattleSim.new()
	var uid := -1
	while uid < 0 and s.tick < 10 * r.tps:
		sim.runner.step(s)
		for row in s.units.count():
			if s.units.aim_burst[row] == 4 and _own(s, row):
				uid = s.units.id_at(row)
	assert_gt(uid, -1, "a unit is two shots into its burst")
	if uid < 0:
		return
	s.units.set_value(s.units.aim_t[s.units.row_of(uid)], &"hp", 0)
	var left := 0
	for _t in r.tps:
		sim.runner.step(s)
		var row := s.units.row_of(uid)
		if row >= 0 and s.units.fired_tick[row] == s.tick - 1:
			left += 1
	assert_eq(left, 4, "the other four follow")


func test_a_new_target_resets_the_aim_or_carries_it_over() -> void:
	for how: String in ["reset", "carry"]:
		var r := _rules({"standard": {"fire": {"aim": {"on_new_target": how}}}})
		var s := _duel(r)
		var sim := BattleSim.new()
		for _t in 2 * r.tps:
			sim.runner.step(s)
		var u := s.units
		var row := 0
		while row < u.count() and (u.aim_state[row] == Aim.OFF or not _own(s, row)):
			row += 1
		assert_lt(row, u.count(), "somebody aims")
		u.set_value(u.id_at(row), &"aim_e", 7)
		u.set_value(u.id_at(row), &"aim_b", 5)
		AimFire._acquire(s, row, u.row_of(u.aim_t[row]), false, 25 * ONE, Aim.skills(s, s.squads.row_of(u.squad[row])))
		assert_eq([u.aim_e[row] == 7, u.aim_b[row] == 5], [how == "carry", how == "carry"], how)


## Hold reasons come from the state the fire pass left.
func test_a_unit_that_steadies_its_aim_says_so() -> void:
	var r := _rules({"standard": {"fire": {"aim": {"steady_pct": [1, 1, 1], "patience_s": [30, 30, 30]}}}})
	var s := _duel(r)
	var sim := BattleSim.new()
	var seen := {}
	for _t in 2 * r.tps:
		sim.runner.step(s)
		for row in s.units.count():
			if _own(s, row):
				seen[BattleActivity.hold(s, row)] = true
	assert_true(seen.has(BattleActivity.Hold.SETTLING), str(seen))


func test_an_aim_is_saved_and_goes_on_the_same() -> void:
	var r := _rules()
	var s := _duel(r)
	var sim := BattleSim.new()
	for _t in 3 * r.tps + 1:
		sim.runner.step(s)
	var copy := BattleState.new(1, r.forecast_copy(), 1)
	copy.restore(s.snapshot())
	assert_eq(copy.state_hash_hex(), s.state_hash_hex(), "saved whole")
	var other := BattleSim.new()
	for _t in 5 * r.tps:
		sim.runner.step(s)
		other.runner.step(copy)
	assert_eq(copy.state_hash_hex(), s.state_hash_hex(), "and plays on the same, with cold caches")


## The switch off: no column of aim is touched, so none is hashed.
func test_the_old_aim_leaves_no_trace() -> void:
	var r := _rules({"standard": {"fire": {"aim_model": "pattern"}}})
	assert_null(r.aim)
	var s := _duel(r)
	var sim := BattleSim.new()
	for _t in 2 * r.tps:
		sim.runner.step(s)
	assert_eq(Array(s.units.aim_state).max(), Aim.OFF)
	assert_eq(Array(s.units.aim_t).max(), -1)
