extends GutTest
## Nothing about ground a player has not seen reaches that player (GDD 02 §2.16
## Fog of war, MF1Q11; sw-ln92.12). Two battles are alike but for terrain that
## player 1 cannot have seen; every way out of the battle must then give
## player 1 the same answer in both. Player 2 stands on the difference, so the
## same questions asked for player 2 prove that they can tell.

const ONE := Fixed.ONE
## Walls no squad of player 1 has in sight at the start: across the middle,
## across the line of fire of the far squad, and round player 2's area.
const HIDDEN := [["wall", 140, 20, 3, 110], ["wall", 60, 64, 3, 28], ["forest", 170, 10, 40, 60], ["wall", 220, 60, 2, 30]]

static var _loader: PackageLoader


static func _session(cells: Array, fog: bool = true) -> BattleSession:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var defs := _loader.defs.duplicate(true)
	for d: Dictionary in defs:
		var v: Dictionary = d["values"]
		match d.get("id"):
			"standard":
				v["movement"] = (v["movement"] as Dictionary).merged({"model": "momentum"}, true)
				v["bodies"] = (v["bodies"] as Dictionary).merged({"blocking": true}, true)
				v["fog"] = (v["fog"] as Dictionary).merged({"enabled": fog}, true)
			"crossroads_map":
				var all := []
				for w: Array in cells:
					all.append({"feature": w[0], "x": w[1], "y": w[2], "w": w[3], "h": w[4]})
				v["cells"] = all
			"rifle":
				v["range"] = 150
			"duel_crossroads":
				for side: Dictionary in v["sides"]:
					side["squads"] = ["rifle_squad", "rifle_squad"]
		if d.get("kind") == "squad":
			v["sight"] = 24
	var s := BattleSession.create(TemplateTable.build(defs), "leak", "duel_crossroads", 5)
	return s


## Two sessions on the hidden walls and without them, in Planning, with a
## squad of player 2 that only player 1's scout has in sight.
static func _pair(fog: bool = true, deploying: bool = false) -> Array[BattleSession]:
	var out: Array[BattleSession] = []
	for cells: Array in [HIDDEN, []]:
		var s := _session(cells, fog)
		var st := s.state
		st.deploying = deploying
		_put(st, 0, 20, 78)
		_put(st, 1, 100, 78)
		var foe := BattleSetup.spawn_squad(st, 2, st.rules.squad_index("rifle_squad"), 118 * ONE, 78 * ONE, Fixed.ANGLE_HALF)
		assert(foe > 0)
		Centroids.update(st)
		if st.fog != null:
			# What the places before the move had shown is not to count.
			st.fog = BattleFog.open(st)
		VisionSystem.new().run(st)
		out.append(s)
	return out


static func _put(st: BattleState, row: int, x: int, y: int) -> void:
	var dx := x * ONE - st.squads.cx[row]
	var dy := y * ONE - st.squads.cy[row]
	for u in Centroids.units_of(st, row):
		st.units.set_value(st.units.id_at(u), &"x", st.units.x[u] + dx)
		st.units.set_value(st.units.id_at(u), &"y", st.units.y[u] + dy)
	for k: StringName in [&"ax", &"rx", &"wx"]:
		st.squads.set_value(st.squads.id_at(row), k, x * ONE)
	for k: StringName in [&"ay", &"ry", &"wy"]:
		st.squads.set_value(st.squads.id_at(row), k, y * ONE)


## Everything `player` can get out of a battle in Planning, by name.
static func _received(s: BattleSession, player: int) -> Dictionary:
	var st := s.state
	var out := {"observe": s.observe(player)}
	var known := s.known_rules(player)
	out["terrain"] = known.terrain
	out["elevation"] = known.elev
	var mine := []
	for row in st.squads.count():
		var id := st.squads.id_at(row)
		out["inspect %d" % row] = s.inspect(player, id)
		if st.squads.player[row] == player:
			mine.append(id)
		for other in st.squads.count():
			if other != row:
				out["relation %d %d" % [row, other]] = s.relation(player, id, st.squads.id_at(other))
	var orders := []
	for i in mine.size():
		var o := {"squad": mine[i], "type": "move", "x": (200 - 90 * i) * ONE, "y": (75 + 30 * i) * ONE, "run": true}
		orders.append(o)
		for at: Array in [[141, 75], [200, 40], [221, 70], [61, 78]]:
			out["check %d %s" % [i, at]] = s.check_order(player, {"squad": mine[i], "type": "move", "x": at[0] * ONE, "y": at[1] * ONE})
		for intent: String in [BattleIntents.ADVANCE, BattleIntents.HIGH_GROUND, BattleIntents.GUARD]:
			out["check %d %s" % [i, intent]] = s.check_order(player, {"squad": mine[i], "type": intent})
	out["forecast"] = s.forecast(player, orders)
	out["layers"] = BattleLayers.capture(st, BattleRoute.new(), player)
	# The routes the squads choose, before anybody has taken a step.
	var twin := st.clone()
	BattleOrders.apply(twin, player, orders)
	var legs := []
	for o: Dictionary in orders:
		var row := twin.squads.row_of(o["squad"])
		var way := SquadMarch.way_to(twin, row, twin.squads.ax[row], twin.squads.ay[row],
			PackedInt64Array([o["x"], o["y"]]), KnownGround.squad_lane(twin, row))
		legs.append(way)
	out["routes"] = legs
	var told := Reactions.forecast_run(st, BattleSim.new())["forecast"] as Dictionary
	for k: String in told:
		out[k] = (told[k] as Array).filter(func(o: Dictionary) -> bool: return o["player"] == player)
	return out


## The names of what differs between two _received.
static func _differ(a: Dictionary, b: Dictionary) -> Array:
	return a.keys().filter(func(k: String) -> bool: return var_to_bytes(a[k]) != var_to_bytes(b[k]))


func test_ground_never_seen_changes_nothing_a_player_receives() -> void:
	for deploying: bool in [true, false]:
		var pair := _pair(true, deploying)
		assert_eq(_differ(_received(pair[0], 1), _received(pair[1], 1)), [], "player 1, deploying %s" % deploying)
	var two := _pair()
	assert_ne(two[0].state.rules.terrain, two[1].state.rules.terrain, "though the ground differs")


func test_without_fog_the_same_questions_do_tell() -> void:
	var two := _pair(false)
	var told := _differ(_received(two[0], 1), _received(two[1], 1))
	for k: String in ["observe", "terrain", "relation 0 4", "forecast", "routes", "layers"]:
		assert_true(told.has(k), "%s tells without fog (else this test proves nothing): %s" % [k, told])


## The same for a change in the middle of a battle, on ground that was
## explored and is out of sight again.
func test_a_change_nobody_saw_changes_nothing_either() -> void:
	var two := _pair()
	for s in two:
		var st := s.state
		_put(st, 1, 40, 120)
		Centroids.update(st)
		VisionSystem.new().run(st)
		assert_true(st.fog.side(1).knows(st.rules, 100, 78), "explored")
	var st := two[1].state
	assert_eq(st.rules.terrain[78 * st.rules.width + 100], st.rules.fog.ground)
	for y in range(70, 88):
		st.set_terrain(y * st.rules.width + 100, 9, st.rules.feature_ids.find("wall"), 0)
	assert_ne(st.rules.terrain[78 * st.rules.width + 100], st.rules.fog.ground, "changed")
	assert_eq(_differ(_received(two[0], 1), _received(two[1], 1)), [], "player 1")


## A turn played while the difference stays out of sight: what playback shows,
## its rules and its fog included.
func test_playback_shows_no_ground_the_player_had_not_seen() -> void:
	var shown := []
	for s in _pair():
		var st := s.state
		# Nobody walks or shoots, so that the turn itself is the same.
		for row in st.units.count():
			st.units.set_value(st.units.id_at(row), &"weapon", -1)
		var rec := OverworldSessionClock.record_turn(BattleSim.new(), st)
		var e := BattleProjection.entry(rec, 1)
		assert_eq((e["fog"] as Array).size(), (e["frames"] as Array).size(), "fog for every frame")
		var r: BattleRules = e["rules"]
		e["rules"] = [r.terrain, r.elev]
		assert_false((e["grounds"] as Array).is_empty())
		e["grounds"] = (e["grounds"] as Array).map(func(g: Array) -> Array: return [g[0], g[1].terrain, g[1].elev])
		shown.append(e)
	assert_eq(_differ(shown[0], shown[1]), [])


## Runtime terrain out of sight is not listed, and an enemy's is not told of.
func test_runtime_terrain_out_of_sight_is_not_told() -> void:
	var s := _pair()[1]
	var st := s.state
	var wall := st.rules.feature_ids.find("wall")
	st.set_terrain(78 * st.rules.width + 104, 3, wall, 0)
	st.set_terrain(20 * st.rules.width + 200, 4, wall, 0)
	var obs := s.observe(1)
	assert_eq((obs["ground"] as PackedInt64Array).size(), 1 + BattleOngoing.GROUND_STRIDE, "the one in sight")
	assert_eq(int(obs["ground"][1]), 78 * st.rules.width + 104)
	assert_eq(FogSide.state_at(obs["fog"], 104, 78), FogSide.IN_SIGHT)
	assert_eq(FogSide.state_at(obs["fog"], 200, 20), FogSide.UNKNOWN)
	var mask := FogSide.mask(obs["fog"])
	assert_eq(mask[(78 / 4) * int(obs["fog"]["w"]) + 104 / 4], FogSide.IN_SIGHT)


## A controller gets the same view as a player, and still finds the enemy and
## the objectives (main content, the trial scenario).
func test_controllers_in_the_fog_take_ground_and_fight() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := BattleSession.create(l.templates, l.data_hash, "duel_crossroads_fog", 3)
	assert_not_null(s.state.fog)
	var hit := [false]
	var held := false
	var c := {1: ProfileController.new(1, {}, 3), 2: ProfileController.new(2, {}, 3)}
	for turn in range(1, 6):
		HeadlessDuel.play(s, c, 1, turn + 1)
		hit[0] = hit[0] or s.state.turn_log.any(func(e: SimEvent) -> bool: return e.type == &"squad_damaged")
		held = held or (s.observe(1)["zones"] as Array).any(func(z: Dictionary) -> bool: return int(z["owner"]) != 0)
	assert_true(hit[0], "they met")
	assert_true(held, "and took a post")
	for p in [1, 2]:
		var mask := FogSide.mask(s.state.fog.side(p).shown(s.state.rules))
		assert_gt(mask.count(FogSide.UNKNOWN), 0, "without having seen everything")


func test_the_trial_skirmish_fights_its_battles_in_the_fog() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	assert_eq(l.templates.values_of("skirmish_fog").get("battle_scenario"), "ow_field_fog")
	assert_true(l.templates.values_of("skirmish_fog").get("mirror", false), "listed in the menu")
	assert_not_null(BattleRules.compile(l.templates, "ow_field_fog").fog)
	assert_null(BattleRules.compile(l.templates, "ow_field").fog, "and nobody else's yet")
