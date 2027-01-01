extends GutTest
## Fair sides (GDD 02 §2.4, sw-mv0m.8). The two ends of a battlefield are
## half-turn images of each other, so equal armies with equal orders must
## fight an exact mirror image: after every tick each unit stands on the
## point-mirror of its twin, faces the other way and has the same HP and
## weapon timers. One difference is enough for a seat to win for no reason,
## and it says when and where the mirror broke.

const COLUMNS: Array[StringName] = [&"hp", &"cooldown", &"reload", &"ammo", &"moving", &"fpos", &"acc_hit", &"acc_evade", &"speed"]

static var _loader: PackageLoader

var _twins := []  # [unit ID of side 1, unit ID of its twin]
var _centre := PackedInt64Array()
var _ticks := 0
var _broken := ""


func before_each() -> void:
	_twins = []
	_ticks = 0
	_broken = ""


## Plays `scenario` with the same AI on both sides (`profile`, or "" for the
## zone controllers the harness measures against), and the same `squads` when
## the scenario leaves the armies open.
func _play(scenario: String, profile: String, squads: Array = [], fire: Dictionary = {}) -> BattleSession:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var defs := _loader.defs.duplicate(true)
	if not squads.is_empty():
		for d: Dictionary in defs:
			if d.get("id") == scenario and d.get("kind") == "scenario":
				for side: Dictionary in d["values"]["sides"]:
					side["squads"] = squads.duplicate()
	for d: Dictionary in defs:
		if d.get("id") == "standard":
			(d["values"]["fire"] as Dictionary).merge(fire, true)
			if fire.get("squad_lanes", false):
				(d["values"]["movement"] as Dictionary)["model"] = "momentum"
	var t := TemplateTable.build(defs)
	assert_true(t.is_valid(), "\n".join(t.errors))
	var s := BattleSession.create(t, PackageLoader._hash(t), scenario, 1)
	_centre = Centroids.mirror_centre(s.state.rules)
	_pair_up(s.state)
	s.sim.tick_hook = _check_mirror
	var controllers := {}
	for p: int in [1, 2]:
		controllers[p] = ZoneController.new(p) if profile.is_empty() \
			else ProfileController.new(p, t.values_of(profile).duplicate(true), 1)
	HeadlessDuel.play(s, controllers, 30)
	assert_true(s.is_over(), "the battle ran to its end")
	return s


## The k-th squad of one side and the k-th of the other are twins, unit by
## unit: both sides list the same squads in the same order.
func _pair_up(state: BattleState) -> void:
	var sq := state.squads
	var u := state.units
	var lists := {1: [], 2: []}
	for urow in u.count():
		(lists[sq.player[sq.row_of(u.squad[urow])]] as Array).append(u.id_at(urow))
	assert_eq((lists[1] as Array).size(), (lists[2] as Array).size(), "equal armies")
	for i in (lists[1] as Array).size():
		_twins.append([lists[1][i], lists[2][i]])


func _check_mirror(state: BattleState) -> void:
	_ticks += 1
	if not _broken.is_empty() or state.is_over():  # the end scatters a loser, if there is one
		return
	var u := state.units
	for pair: Array in _twins:
		var a := u.row_of(pair[0])
		var b := u.row_of(pair[1])
		if a < 0 and b < 0:
			continue
		if a < 0 or b < 0:
			_broken = "tick %d: only one of twins %s is alive" % [_ticks, pair]
			return
		if u.x[a] + u.x[b] != 2 * _centre[0] or u.y[a] + u.y[b] != 2 * _centre[1]:
			_broken = "tick %d: twins %s stand %d, %d raw units off the mirror" % [_ticks, pair,
				u.x[a] + u.x[b] - 2 * _centre[0], u.y[a] + u.y[b] - 2 * _centre[1]]
			return
		if (u.facing[a] - u.facing[b]) & Fixed.ANGLE_MASK != Fixed.ANGLE_HALF:
			_broken = "tick %d: twins %s face %d and %d" % [_ticks, pair, u.facing[a], u.facing[b]]
			return
		for c in COLUMNS:
			if u.get(c)[a] != u.get(c)[b]:
				_broken = "tick %d: twins %s differ in %s, %d and %d" % [_ticks, pair, c, u.get(c)[a], u.get(c)[b]]
				return


## The first fight of a match between two Aggressive AIs: two rifle squads
## each, at a run. Before sw-mv0m.8 the east won 14 of the 15 that were decided.
func test_two_rifle_squads_a_side_at_a_run_are_even() -> void:
	var s := _play("ow_field", "profile_aggressor", ["rifle_squad", "rifle_squad"])
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_gt(_ticks, 100, "it was a fight, not a stand-off")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## The same with aims that move (fire.aim_model persistent, sw-ln92.6): every
## error a unit carries is its twin's too.
func test_persistent_aim_is_even() -> void:
	var s := _play("duel_crossroads", "profile_aggressor", [], {"aim_model": "persistent"})
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_gt(_ticks, 100, "it was a fight, not a stand-off")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## The same with shots that hit friends and units that look out for them
## (sw-ln92.7): who is in the way, and which way a unit steps aside.
func test_lane_discipline_is_even() -> void:
	var s := _play("duel_crossroads", "profile_aggressor", [], {"aim_model": "persistent", "friendly_fire": true, "lane_discipline": true})
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_gt(_ticks, 100, "it was a fight, not a stand-off")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## The same with squads that arrange themselves (sw-ln92.8): who opens up which
## way, and who trades places with whom.
func test_lanes_inside_a_squad_are_even() -> void:
	var s := _play("duel_crossroads", "profile_aggressor", [], {"aim_model": "persistent", "friendly_fire": true, "lane_discipline": true, "squad_lanes": true})
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_gt(_ticks, 100, "it was a fight, not a stand-off")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## Five different squads a side over a map with roads, woods and ruins.
func test_the_stock_duel_is_even() -> void:
	var s := _play("duel_crossroads", "profile_aggressor")
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## The zone controllers walk to zone centres, which lie on the corner of four
## cells: the point is turned for the side facing 180°, not the cell under it
## (BattleRoute._cell).
func test_a_duel_for_the_zone_centres_is_even() -> void:
	var s := _play("duel_crossroads", "")
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## Every scenario of the core package that faces two sides across a field has
## its deployment areas centred on the map: half a metre to one side is an
## earlier arrival for the other.
func test_deployment_areas_are_centred_on_the_map() -> void:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var t := TemplateTable.build(_loader.defs)
	var checked := 0
	for id in t.ids():
		if t.kind_of(id) != "scenario" or t.is_abstract(id):
			continue
		var r := BattleRules.compile(t, id)
		if r.sides.size() != 2 or int(r.sides[0]["facing"]) != 0 or int(r.sides[1]["facing"]) != Fixed.ANGLE_HALF:
			continue
		var a: PackedInt64Array = r.sides[0]["deploy"]
		var b: PackedInt64Array = r.sides[1]["deploy"]
		assert_eq(a[0] + b[0] + b[2], Fixed.from_int(r.width), "%s: east-west" % id)
		assert_eq(a[1] + b[1] + b[3], Fixed.from_int(r.height), "%s: north-south" % id)
		checked += 1
	assert_gt(checked, 1, "there are such scenarios")


## Two scout teams a side on the field, at a run: the armies are not the
## rifle squads of the test above, so a different mix of weapons meets the
## woods, the ruins and the hill of field_map (sw-mv0m.9).
func test_two_scout_teams_a_side_on_the_field_are_even() -> void:
	var s := _play("ow_field", "profile_aggressor", ["scout_team", "scout_team"])
	assert_eq(_broken, "", "the battle stays a mirror image")
	assert_gt(_ticks, 100, "it was a fight, not a stand-off")
	assert_eq(int(s.state.result["winner"]), 0, "nobody wins it")


## field_map is its own half-turn image (sw-mv0m.9): every one of its 180 x 120
## cells has the same feature and elevation as the cell diagonally opposite,
## so the two seats see the same ground from their own corners (GDD 02 §2.4).
func test_field_map_is_a_half_turn_image() -> void:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var field := {}
	for d: Dictionary in _loader.defs:
		if d.get("id") == "field_map":
			field = d["values"]
	assert_false(field.is_empty(), "field_map is in the core package")
	var w := int(field["width"])
	var h := int(field["height"])
	var feat := []
	var elev := []
	feat.resize(w * h)
	elev.resize(w * h)
	feat.fill(String(field["base"]))
	elev.fill(0)
	for c: Dictionary in field["cells"]:
		for yy in range(int(c["y"]), int(c["y"]) + int(c["h"])):
			for xx in range(int(c["x"]), int(c["x"]) + int(c["w"])):
				var i := yy * w + xx
				if c.has("feature"):
					feat[i] = String(c["feature"])
				else:
					elev[i] = int(c["elevation"])
	var mismatches := 0
	var first := ""
	for yy in h:
		for xx in w:
			var i := yy * w + xx
			var j := (h - 1 - yy) * w + (w - 1 - xx)
			if feat[i] != feat[j] or elev[i] != elev[j]:
				mismatches += 1
				if first.is_empty():
					first = "(%d,%d) against (%d,%d)" % [xx, yy, w - 1 - xx, h - 1 - yy]
	assert_eq(mismatches, 0, "cells that differ from their half-turn twin, first %s" % first)
