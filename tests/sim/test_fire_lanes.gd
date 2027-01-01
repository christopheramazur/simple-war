extends GutTest
## Friendly fire and lane discipline (GDD 02 §2.16, sw-ln92.7): what a shot can
## hit, what follows when it was a friend, and that a unit's pools decide how well
## it keeps its friends out of its lane. Fair sides: test_fair_sides.gd.

const ONE := Fixed.ONE
const GRID := "res://data/sim/workshop/grids/mf1_lane_friends.json"
const SCENARIO := "res://data/sim/workshop/mf1_lanes.json"
const ON := {"aim_model": "persistent", "friendly_fire": true, "lane_discipline": true}


func _rules(fire: Dictionary) -> BattleRules:
	var defs := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).defs.duplicate(true)
	for d: Dictionary in defs:
		if d.get("id") == "standard":
			(d["values"]["fire"] as Dictionary).merge(fire, true)
			(d["values"]["movement"] as Dictionary)["model"] = "momentum"
	var r := BattleRules.compile(TemplateTable.build(defs), "duel_crossroads")
	assert_eq(r.errors, PackedStringArray())
	return r


## A squad of side 1, one of side `ahead` in front of it, and a foe behind that,
## all in a line `gap` metres apart.
func _row(r: BattleRules, ahead: int, gap: int = 10) -> BattleState:
	var s := BattleState.new(1, r, 1)
	var y := r.height * ONE / 2
	for i in 3:
		BattleSetup.spawn_squad(s, [1, ahead, 2][i], r.squad_index("rifle_squad"), (20 + gap * i) * ONE, y, Fixed.ANGLE_HALF if i == 2 else 0)
	Centroids.update(s)
	return s


func _unit_of(s: BattleState, row: int) -> int:
	return Centroids.units_of(s, row)[0]


func _hp(s: BattleState, row: int) -> int:
	var n := 0
	for o in Centroids.units_of(s, row):
		n += s.units.hp[o]
	return n


## Fires one shot from squad 0's first unit at the point (x, y), and lets it land.
func _shoot(s: BattleState, x: int, y: int) -> void:
	var u := s.units
	var me := _unit_of(s, 0)
	var w := u.weapon[me]
	var m := s.rules.wp_mode_start[w]
	ProjectileSystem.launch_aimed(s, me, 0, x, y, m, w, 5 * ONE, Fixed.round_div(s.rules.md_speed[m], s.rules.tps), 0, 0, false)
	var fly := ProjectileSystem.new()
	var hurt := HealthSystem.new()
	for _t in 2 * s.rules.tps:
		fly.run(s)
		hurt.run(s)
		s.tick += 1


func test_a_shot_hits_whoever_it_meets_first() -> void:
	for case: Array in [[true, 1, 1, "a friend in the way"], [false, 1, 2, "a friend is passed without the rule"], [true, 2, 1, "an enemy in the way"]]:
		var s := _row(_rules({"friendly_fire": case[0]}), case[1])
		var before := [_hp(s, 0), _hp(s, 1), _hp(s, 2)]
		var front := _unit_of(s, 1)
		# In one line: the shooter, the first of the middle squad and of the last.
		var me := _unit_of(s, 0)
		var last := _unit_of(s, 2)
		for o: int in [front, last]:
			s.units.set_value(s.units.id_at(o), &"y", s.units.y[me])
		_shoot(s, s.units.x[last], s.units.y[me])
		for i in 3:
			assert_eq(_hp(s, i) < before[i], i == case[2], "%s: squad %d" % [case[3], i])


## Aimed at the one in front and wide of it, a shot goes on to whoever is behind.
func test_an_enemy_behind_the_target_is_hit() -> void:
	var s := _row(_rules({"friendly_fire": true}), 2, 8)
	var u := s.units
	var me := _unit_of(s, 0)
	var last := _unit_of(s, 2)
	for o in Centroids.units_of(s, 1):
		u.set_value(u.id_at(o), &"y", u.y[me] + 3 * ONE)
	u.set_value(u.id_at(last), &"y", u.y[me])
	var before := _hp(s, 2)
	_shoot(s, u.x[_unit_of(s, 1)], u.y[me])
	assert_lt(_hp(s, 2), before)


## The table (Health.AFTER): a friend's wounds cost it Hit Points, Stamina and
## life, and move nothing else on either side.
func test_friendly_fire_wounds_and_nothing_more() -> void:
	for friend: bool in [true, false]:
		var s := _row(_rules({"friendly_fire": true}), 1 if friend else 2)
		var sq := s.squads
		var pools := [BattleSquads.MORALE, BattleSquads.PROWESS, BattleSquads.LEGEND]
		var was := []
		for row in 2:
			for p: int in pools:
				was.append(sq.get(BattleSquads.POOLS[p])[row])
		var stamina: int = sq.get(BattleSquads.POOLS[BattleSquads.STAMINA])[1]
		var hp := _hp(s, 1)
		var score: Variant = s.value_score.duplicate(true)
		var me := s.units.id_at(_unit_of(s, 0))
		for o in Centroids.units_of(s, 1).slice(0, 2):
			Health.queue(s, me, sq.id_at(0), s.units.id_at(o), sq.id_at(1), 1000 * ONE, 0, 0, Health.F_FRIENDLY_FIRE if friend else 0)
		HealthSystem.new().run(s)
		var now := []
		for row in 2:
			for p: int in pools:
				now.append(sq.get(BattleSquads.POOLS[p])[row])
		assert_lt(_hp(s, 1), hp, "it is hurt")
		assert_lt(sq.get(BattleSquads.POOLS[BattleSquads.STAMINA])[1], stamina, "and loses Stamina for it")
		assert_eq(sq.alive[1], r_members(s, 1) - 2, "two fall")
		assert_eq(str(s.value_score) == str(score), friend, "score, friend %s" % friend)
		if friend:
			assert_eq(now, was, "Morale, Prowess and Legend of both")


func r_members(s: BattleState, row: int) -> int:
	return s.rules.sq_members[s.squads.tmpl[row]].size()


func test_healing_a_friend_still_earns_what_it_did() -> void:
	assert_true(Health.follows(Health.From.OWN, Health.After.HEAL_LEGEND))
	assert_false(Health.follows(Health.From.FRIENDLY_FIRE, Health.After.DEALER_HOOKS), "no on-hit effect is fed by shooting friends")
	assert_false(Health.follows(Health.From.FRIENDLY_FIRE, Health.After.VICTIM_HOOKS))
	assert_true(Health.follows(Health.From.FRIENDLY_FIRE, Health.After.ENDS), "a wound wakes a sleeper, whoever gave it")


# --- lanes ----------------------------------------------------------------------

## Sums of the cells of `weapon` with `friends` in the way, by pool level.
func _cells(weapon: String, friends: String) -> Dictionary:
	var g := WorkshopGrid.load_file(GRID)
	assert_eq(g.errors, PackedStringArray())
	var out := {}
	for pools: int in [10, 52, 95]:
		var sum := {"shots": 0.0, "friendly_hits": 0.0, "damage": 0.0}
		for away: int in [6, 14]:
			var c := g.run_cell("weapon=%s,pools=%d,friends=%s,friend_distance=%d,distance=40" % [weapon, pools, friends, away])
			assert_eq(c["error"], "")
			for k: String in sum:
				sum[k] += float(c["values"][k])
		out[pools] = sum
	return out


func test_poor_units_hit_friends_and_skilled_ones_hardly_do() -> void:
	var share := {}
	var c := _cells("range_automatic_rifle", "rank")
	for pools: int in c:
		share[pools] = c[pools]["friendly_hits"] / maxf(c[pools]["shots"], 1.0)
	assert_gt(share[10], 0.25, "a poor team fires into the rank")
	assert_lt(share[52], 0.6 * share[10])
	assert_lt(share[95], 0.1)
	assert_gt(c[95]["damage"], c[10]["damage"], "looking out costs it less than it saves")


func test_friends_who_cross_hardly_cost_any_fire() -> void:
	var open := _cells("range_automatic_rifle", "none")
	var c := _cells("range_automatic_rifle", "moving")
	for pools: int in [52, 95]:
		assert_gt(c[pools]["damage"], 0.5 * open[pools]["damage"], "pools %d" % pools)
		assert_lt(c[pools]["friendly_hits"], 0.03 * c[pools]["shots"] + 1.0, "pools %d" % pools)


func _scenario(tune: Dictionary = {}) -> WorkshopRun:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO))
	(d["tune"]["standard"] as Dictionary).merge(tune)
	d["turns"] = 1
	var run := WorkshopRun.execute(WorkshopScenario.from_dict(d), WorkshopScenario.BASE, true, true)
	assert_eq(run.errors, PackedStringArray())
	return run


## Every unit the lane stops says so, the mask holds its first reason too, and a
## hold for friends out of sight gives no place away.
func test_each_held_shot_names_its_reason() -> void:
	for tune: Dictionary in [{}, {"ticks_per_second": 10}]:
		var run := _scenario(tune)
		var seen := {}
		for frame: Dictionary in run.debug_frames.values():
			for u: Dictionary in frame["units"]:
				if not u.has("lane") or u["hold"] == "":
					continue
				assert_true((u["why"] as PackedStringArray).has(u["hold"]), "the mask has the first reason")
				if u["lane"]["hold"] != "":
					assert_true((u["why"] as PackedStringArray).has(u["lane"]["hold"]))
					seen["%s %s" % [run.sids.find_key(u["squad"]), u["lane"]["hold"]]] = true
		assert_true(seen.has("average FRIEND_IN_LANE"), str(seen))
		assert_true(seen.has("crossing LANE_CLOSING"), str(seen))


func test_an_unseen_friend_is_known_once_hit_and_then_forgotten() -> void:
	var r := _rules(ON)
	var s := _row(r, 1)
	var a := s.squads.id_at(0)
	var b := s.squads.id_at(1)
	s.lanes_unseen = {a: {b: PackedInt64Array([-1, 0, 0, 0])}}
	var me := _unit_of(s, 0)
	var t := _unit_of(s, 2)
	for o: int in [_unit_of(s, 1), t]:
		s.units.set_value(s.units.id_at(o), &"y", s.units.y[me])
	var m := r.wp_mode_start[s.units.weapon[me]]
	var ask := func() -> PackedInt64Array:
		s.drop_near()
		return FireLanes.test(s, me, t, m, s.units.x[me], s.units.y[me])
	assert_eq(ask.call()[0], FireLanes.CLEAR, "it does not know of it")
	FireLanes.struck(s, a, b)
	assert_eq(ask.call(), PackedInt64Array([FireLanes.FRIEND, -1, 0]), "it knows, and names nobody")
	s.tick += 60 * r.tps
	assert_eq(ask.call()[0], FireLanes.CLEAR, "forgotten")
	s.lanes_unseen = {}
	assert_eq(ask.call()[0], FireLanes.FRIEND)
	assert_eq(s.units.squad[ask.call()[1]], b, "one in sight is named")


## A battle saved while units hold goes on as it would have, and looking at it
## between ticks changes nothing.
func test_a_hold_is_saved_and_watching_changes_nothing() -> void:
	var r := _rules(ON)
	var s := _row(r, 1)
	var sim := BattleSim.new()
	sim.runner.step(s)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": s.squads.id_at(0), "type": "attack", "target": s.squads.id_at(2)}]), PackedStringArray())
	var held := false
	while not held and s.tick < 10 * r.tps:
		sim.runner.step(s)
		for v in s.units.lane:
			held = held or v != FireLanes.CLEAR
	assert_true(held, "somebody holds for the rank")
	var twin := BattleState.new(1, r, 1)
	twin.restore(s.snapshot())
	assert_eq(twin.state_hash(), s.state_hash())
	var other := BattleSim.new()
	for _t in 5 * r.tps:
		twin.units_near()
		sim.runner.step(s)
		other.runner.step(twin)
	assert_eq(twin.state_hash(), s.state_hash())


## Once the friend is gone the hold is over, so the next one is held for as
## long as the first.
func test_a_hold_ends_when_the_friend_has_gone() -> void:
	var s := _row(_rules(ON), 1)
	var u := s.units
	var me := _unit_of(s, 0)
	var t := _unit_of(s, 2)
	var friends := Centroids.units_of(s, 1)
	u.set_value(u.id_at(t), &"y", u.y[me])
	var m := s.rules.wp_mode_start[u.weapon[me]]
	var ask := func() -> bool:
		s.drop_near()
		return FireLanes.may_fire(s, me, 0, t, m, PackedInt64Array([t]), false)
	for o in friends:
		u.set_value(u.id_at(o), &"y", u.y[me])
	assert_false(ask.call(), "held")
	assert_eq(FireLanes.hold(s, me), BattleActivity.Hold.FRIEND_IN_LANE)
	for o in friends:
		u.set_value(u.id_at(o), &"y", u.y[me] + 15 * ONE)
	s.tick += s.rules.lanes.recheck_ticks
	assert_true(ask.call(), "they have gone")
	assert_eq(FireLanes.hold(s, me), BattleActivity.Hold.NONE)


func test_lane_discipline_needs_what_it_builds_on() -> void:
	var defs := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).defs.duplicate(true)
	for d: Dictionary in defs:
		if d.get("id") == "standard":
			d["values"]["fire"]["lane_discipline"] = true
	assert_string_contains("\n".join(BattleRules.compile(TemplateTable.build(defs), "duel_crossroads").errors), "fire.friendly_fire")
