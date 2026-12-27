extends GutTest
## The plot records an observation gives a player are kept between observations
## (sw-jt3w, OverworldPlotCache). Kept records must equal records built from
## scratch after orders and turns, and an observation already returned must not
## change when the match moves on. Map: test_vale (as test_overworld_fog).

const W := 16

static var _loader: PackageLoader
static var _rules_cache: OverworldRules


func _rules() -> OverworldRules:
	if _rules_cache == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
		_rules_cache = OverworldRules.compile(_loader.templates, "test_vale", _loader.data_hash)
	return _rules_cache


## A fresh map without its seeded caches.
func _s() -> OverworldState:
	var s := OverworldState.create(1, _rules(), 7)
	var cache := _rules().feature_index("hex_supply_cache")
	for id in s.features.ids():
		if s.features.get_value(id, &"tmpl") == cache:
			s.remove_feature(id)
	return s


func P(col: int, row: int) -> int:
	return Hex.plot(col, row, W)


func _route(cells: Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	for c: Vector2i in cells:
		out.append(P(c.x, c.y))
	return out


func _cmd(s: OverworldState, player: int, col: int, row: int) -> int:
	return Commanders.spawn(s, player, "field_commander", P(col, row))


## The plots and surveyed records of `player`'s view, built from scratch: the
## same rule (OverworldVision.put_view) for every plot, nothing kept.
func _fresh(s: OverworldState, player: int) -> Array:
	var mask := OverworldVision.sight(s, player)
	var mem: Dictionary = s.memory.get(player, {})
	var far: Dictionary = s.surveyed.get(player, {})
	var plots := {}
	var surveyed := {}
	OverworldVision.fill_views(s, mask, mem, far, -1, plots, surveyed)
	return [plots, surveyed]


## The observation's plots and surveyed records equal a fresh build's.
func _check(s: OverworldState, player: int, label: String) -> void:
	var obs := OverworldVision.observe(s, player)
	var fresh := _fresh(s, player)
	assert_gt((obs["plots"] as Dictionary).size(), 20, "%s: a map to compare" % label)
	assert_eq(obs["plots"], fresh[0], "%s: plots as a fresh build has them" % label)
	assert_eq(obs["surveyed"], fresh[1], "%s: surveyed as a fresh build has them" % label)


func test_dictionary_equality_is_deep() -> void:
	# The comparisons below rely on == comparing nested records by content.
	assert_ne({"a": {"b": 1}}, {"a": {"b": 2}}, "nested values differ")
	assert_eq({"a": {"b": 1}}, {"a": {"b": 1}}, "nested values match")


func test_kept_records_match_a_fresh_build_over_orders_and_turns() -> void:
	var s := _s()
	var a := _cmd(s, 1, 6, 8)
	var b := _cmd(s, 2, 11, 5)
	_check(s, 1, "start")
	_check(s, 2, "start")
	for step in 6:
		OverworldOrders.set_route(s, 1, a, _route([Vector2i(7 + step, 8)]))
		OverworldOrders.set_route(s, 2, b, _route([Vector2i(10 - step, 5)]))
		_check(s, 1, "order %d" % step)
		_check(s, 2, "order %d" % step)
		OverworldTurn.resolve(s)
		_check(s, 1, "turn %d" % step)
		_check(s, 2, "turn %d" % step)
	var snap := s.snapshot()
	OverworldTurn.resolve(s)
	_check(s, 1, "an extra turn")
	s.restore(snap)
	_check(s, 1, "after a restore")
	# The whole observation, with no kept records, is the same as with them.
	var kept := OverworldVision.observe(s, 1)
	s.observed = OverworldPlotCache.new()
	assert_eq(OverworldVision.observe(s, 1), kept, "whole observation, kept or fresh")


func test_observation_already_returned_does_not_change() -> void:
	var s := _s()
	_cmd(s, 1, 6, 8)
	var before := OverworldVision.observe(s, 1)
	var recorded: Dictionary = (before["plots"] as Dictionary).duplicate(true)
	var surveyed: Dictionary = (before["surveyed"] as Dictionary).duplicate(true)
	OverworldTurn.resolve(s)
	OverworldTurn.resolve(s)
	OverworldVision.observe(s, 1)
	assert_eq(before["plots"], recorded, "the earlier plots are still what they were")
	assert_eq(before["surveyed"], surveyed, "the earlier survey records are too")
