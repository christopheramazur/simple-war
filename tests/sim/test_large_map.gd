extends GutTest
## The 256 x 256 four-player map and what keeps a map that size quick
## (sw-f7ud): each shortcut gives exactly what the plain way gives.

const MAP := "skirmish_great_cross"

static var _loader: PackageLoader
static var _rules: OverworldRules


func _r() -> OverworldRules:
	if _rules == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
		_rules = OverworldRules.compile(_loader.templates, MAP, _loader.data_hash)
	return _rules


func test_the_great_cross_seats_four_players_alike() -> void:
	var r := _r()
	assert_eq(r.errors, PackedStringArray())
	assert_eq([r.width, r.height], [256, 256])
	assert_eq(r.players(), PackedInt64Array([1, 2, 3, 4]))
	var s := OverworldState.create(1, r, 5)
	var count := {}
	for row in s.features.owned_rows():
		var k := "%d:%d" % [s.features.owner[row], s.features.tmpl[row]]
		count[k] = int(count.get(k, 0)) + 1
	for id: String in ["hex_village", "hex_mine"]:
		for p in 4:
			assert_eq(int(count.get("%d:%d" % [p + 1, r.feature_index(id)], 0)), 1, "%s of player %d" % [id, p + 1])
	for st in r.starts:
		assert_gt(s.move_cost(st["plot"]), 0, "a start on open ground")


func test_a_homeland_is_left_only_through_its_forts() -> void:
	var r := _r()
	var s := OverworldState.create(1, r, 5)
	var fort := r.feature_index("hex_pass_fort")
	var home: int = r.starts[0]["plot"]
	var seen := {home: true}
	var todo := [home]
	var forts := 0
	while not todo.is_empty():
		for q in Hex.neighbours(todo.pop_back(), r.width, r.height):
			if seen.has(q) or s.move_cost(q) < 0:
				continue
			seen[q] = true
			if s.feature_row(q, fort) >= 0:
				forts += 1
			else:
				todo.append(q)
	assert_eq(forts, 2)
	for st in r.starts:
		if st["player"] != 1:
			assert_false(seen.has(st["plot"]), "player %d is behind other walls" % st["player"])


func test_players_three_and_four_swap_on_a_mirror_map() -> void:
	assert_eq(range(0, 6).map(OverworldRules.mirror_player), [0, 2, 1, 4, 3, 5])


func test_removing_a_feature_keeps_the_plot_index() -> void:
	var s := OverworldState.create(1, _r(), 2)
	var rng := SimRng.new(9)
	for i in 40:
		s.remove_feature(s.features.id_at(rng.next_below(s.features.count())))
	s.remove_feature(s.features.id_at(s.features.count() - 1))
	var kept := s.plot_features.duplicate(true)
	s.reindex()
	assert_true(kept == s.plot_features)


func test_spawn_many_is_spawn_repeated() -> void:
	var one := OverworldFeatures.new()
	var many := OverworldFeatures.new()
	for t: OverworldFeatures in [one, many]:
		var first := t.spawn({&"plot": 1})
		t.spawn({&"plot": 2, &"owner": 1})
		t.despawn(first)
	for p in [7, 8, 9]:
		one.spawn({&"plot": p, &"tmpl": 3, &"owner": 2})
	many.spawn_many(3, {&"plot": PackedInt64Array([7, 8, 9]), &"tmpl": 3, &"owner": 2})
	assert_eq(many.snapshot(), one.snapshot())
	assert_eq(many.owned_rows(), PackedInt64Array([0, 1, 2, 3]))
	many.set_value(many.id_at(1), &"owner", 0)
	assert_eq(many.owned_rows(), PackedInt64Array([0, 2, 3]), "a new owner is noticed")


func test_the_frontier_is_the_nearest_unexplored_plots() -> void:
	var r := OverworldRules.new()
	r.width = 17
	r.height = 12
	var plots := {}
	var rng := SimRng.new(4)
	for i in 150:
		plots[rng.next_below(r.plot_count())] = true
	var busy := {5: true, 60: true}
	for at in [0, 16, 100, 203]:
		plots[at] = true
		var want := []
		for p in r.plot_count():
			if not plots.has(p) and not busy.has(p):
				want.append([Hex.plot_distance(at, p, r.width), p])
		want.sort()
		for most in [6, 500]:
			assert_eq(Array(UtilityOverworld._frontier(at, plots, r, most, busy)),
				want.slice(0, most).map(func(e: Array) -> int: return e[1]))
