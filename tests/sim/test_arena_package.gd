extends GutTest
## The Creature Arena package (docs/design/arena, sw-l1su.2): its kinds, the
## compiler checks in DataSchema, the original content, the elevation data
## on its map, the workshop mapping, and the rule that core's hash does not move.

const CORE := "res://data/packages/core"
const ARENA := "res://data/packages/arena"
const TMP := "user://test_arena_package"
## Core's data hash on its own (sw-l1su.2 moved nothing in core). Pinned so a
## change to core content or to the hashed template shape shows up here.
## Moved by sw-iqil (sight, map sizes, the soldier sprite and rifle layer) and
## sw-f7ud (the great cross map and its hex features), and sw-l1su.40
## (commander traits, the standard_elevation ruleset, the Field hill and
## ow_field_hills; core battles on the standard ruleset hash as before), and
## sw-rji8 (profile_utility's overworld fight_margin param; its default 1.0
## changes no behaviour), and sw-686e (the sapper_legend flag on explosive's
## tag; the sapper legend reads it, so behaviour is unchanged), and the
## quality pass of 2026-12 (the overworld pace: movement, sight, survey,
## claims, landmarks; docs/design/quality-pass/01-log.md), which also took the
## fields that only say how something looks or sounds out of the hash, so new
## art or a new sound no longer moves it; and its difficulty levels and plainer
## names for styles and the great cross (sw-mv0m.5), and the deployment areas
## centred on their maps (sw-mv0m.8), and the Hard difficulty (sw-mv0m.7).
## Repinned by sw-mv0m.9: field_map is its own half-turn image, so its cells changed.
## Repinned by sw-2080.3: ruleset flank_reserve_turn and the scouts' deploy_forward_m.
## Repinned by sw-ln92.3: the ruleset states the momentum model's numbers (MF1Q14); the model stays off, so battles play as before.
## Repinned by sw-ln92.4: the ruleset's `bodies` block and the crowd distances; solid enemies stay off, so battles play as before.
## Repinned by sw-ln92.12: the ruleset's `fog` block (off), and the trial of it: standard_fog, ow_field_fog, duel_crossroads_fog, skirmish_fog.
## Repinned by sw-ln92.5: the wall states its height (3 m), which only a movement profile that climbs or flies reads; battles play as before.
## Repinned by sw-ln92.7: the ruleset's `round_m` and `lanes` numbers; friendly fire and lane discipline stay off, so battles play as before.
## Repinned by sw-ln92.8: the ruleset's `arrange` numbers; lanes inside a squad stay off, so battles play as before.
const CORE_HASH := "fbe640ee743e7fd74ac6d39996d93b4dcb4206fa0ca792035418520fb21962fa"


func _write(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()


## A mod package that depends on core and arena and carries one data file.
func _mod(templates: Array, patches: Array = []) -> String:
	var dir := TMP.path_join("mod")
	_write(dir.path_join("manifest.json"), {"format": 1, "id": "arena_probe", "version": "1.0.0",
		"dependencies": [{"id": "core"}, {"id": "arena"}], "data": ["defs/probe.json"]})
	_write(dir.path_join("defs/probe.json"), {"templates": templates, "patches": patches})
	return dir


## Loads core, arena and one probe mod, and returns the loader.
func _load_with(templates: Array, patches: Array = []) -> PackageLoader:
	return PackageLoader.load_dirs(PackedStringArray([CORE, ARENA, _mod(templates, patches)]))


func _has(errors: PackedStringArray, fragment: String) -> bool:
	for e in errors:
		if e.contains(fragment):
			return true
	return false


func _arena() -> PackageLoader:
	return PackageLoader.load_dirs(PackedStringArray([CORE, ARENA]))


func before_each() -> void:
	_rm(TMP)


func after_all() -> void:
	_rm(TMP)


func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm(path.path_join(sub))
	DirAccess.remove_absolute(path)


# --- the package loads beside core ----------------------------------------------

func test_arena_loads_beside_core() -> void:
	var l := _arena()
	assert_true(l.is_valid(), "\n".join(l.errors))
	assert_eq(l.package_ids(), PackedStringArray(["core", "arena"]), "core first")
	assert_eq(l.templates.kind_of("format_2v2"), "battle_format")
	assert_eq(l.templates.kind_of("shellguard"), "creature")
	assert_eq(l.templates.kind_of("burrow_strike"), "move")
	assert_eq(l.templates.kind_of("arena_chart"), "element_chart")
	assert_eq(l.templates.kind_of("arena_field"), "battle_map")


## sw-3hse: the arena manifest names core, and arena_height names core's
## 'standard' as its parent. Loading arena alone must find core beside it.
func test_arena_loads_on_its_own() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray([ARENA]))
	assert_eq(l.errors, PackedStringArray(), "no parent-resolution or dependency errors")
	assert_eq(l.package_ids(), PackedStringArray(["core", "arena"]), "core is read from beside arena")
	assert_eq(l.templates.kind_of("arena_height"), "ruleset")
	assert_eq(l.templates.kind_of("arena_chart"), "element_chart")


func test_arena_opens_alone_in_the_editor() -> void:
	var e := PackageEditor.open(ARENA)
	assert_eq(e.errors, PackedStringArray(), "the editor sees the same package")
	assert_true(e.ids_of("element_chart").has("arena_chart"), "the element chart grid has its template")


func test_missing_dependency_is_still_reported() -> void:
	var dir := TMP.path_join("ghost_base")
	_write(dir.path_join("manifest.json"), {"format": 1, "id": "ghost_base", "version": "1.0.0",
		"dependencies": [{"id": "ghost"}]})
	var l := PackageLoader.load_dirs(PackedStringArray([dir]))
	assert_true(_has(l.errors, "missing dependency 'ghost'"), "\n".join(l.errors))


func test_core_hash_does_not_move() -> void:
	var core := PackageLoader.load_dirs(PackedStringArray([CORE]))
	assert_true(core.is_valid(), "\n".join(core.errors))
	assert_eq(core.data_hash, CORE_HASH, "core-only data hash")


func test_arena_changes_the_combined_hash_only() -> void:
	var core := PackageLoader.load_dirs(PackedStringArray([CORE]))
	var both := _arena()
	assert_ne(both.data_hash, core.data_hash, "arena adds templates, so the combined hash differs")
	assert_eq(PackageLoader.load_dirs(PackedStringArray([CORE, ARENA])).data_hash, both.data_hash, "stable")


func test_element_tags_are_damage_types_and_elements() -> void:
	var l := _arena()
	assert_eq(DataSchema.element_tags(l.templates), PackedStringArray(["alloy", "blight", "bloom", "brawn", "dawn", "dream", "ember", "frost", "gale", "shade", "stone", "tide", "volt"]),
		"the eight, and Alloy, Blight, Brawn, Dawn and Dream (sw-l1su.99)")
	assert_true(l.templates.values_of("ember")["damage_type"], "an element is a damage type")
	assert_true(DataSchema.damage_types(l.templates).has("ember"))
	assert_eq(DataSchema.damage_types(PackageLoader.load_dirs(PackedStringArray([CORE])).templates).size(), 4, "core alone keeps four")


# --- the chart: the first five form a pentagon; Gale, Frost and Shade join it (sw-l1su.54) ---

const PENTAGON: Array[String] = ["ember", "tide", "bloom", "volt", "stone"]


func _chart() -> Dictionary:
	var by := {}
	for r: Dictionary in _arena().templates.values_of("arena_chart")["rows"]:
		by[r["attack"]] = r["against"]
	return by


func test_chart_keeps_the_pentagon() -> void:
	var by := _chart()
	assert_eq(by.size(), 13, "one row per element (13 since sw-l1su.99)")
	for a: String in PENTAGON:
		var strong := 0
		var resisted := 0
		for d: String in PENTAGON:
			if not by[a].has(d):
				continue
			var v: int = by[a][d]
			assert_true(v == 200 or v == 50, "pentagon uses only 200 and 50: %s vs %s" % [a, d])
			if v == 200:
				strong += 1
			else:
				resisted += 1
			assert_eq(by[d][a], 250 - v, "the reverse of %s vs %s mirrors it" % [a, d])
		assert_eq(strong, 2, "%s is strong against two of the five" % a)
		assert_eq(resisted, 2, "%s is resisted by two of the five" % a)


func test_chart_rules_hold_for_every_element() -> void:
	# Arena 04 R2.2.4 and R2.2.5: only 0, 50 and 200; every attacker has two strong
	# entries and one resisted; every element is hit for 200 and resisted by someone.
	var by := _chart()
	for a: String in by:
		var strong := 0
		var resisted := 0
		for d: String in by[a]:
			var v: int = by[a][d]
			assert_true(v in [0, 50, 200], "%s vs %s: %d" % [a, d, v])
			assert_true(by.has(d), "%s names %s, which has no row" % [a, d])
			strong += 1 if v == 200 else 0
			resisted += 1 if v == 50 else 0
		assert_gte(strong, 2, "%s is strong against two" % a)
		assert_gte(resisted, 1, "%s is resisted by one" % a)
	for d: String in by:
		var hit := false
		var held := false
		for a: String in by:
			hit = hit or by[a].get(d, 100) == 200
			held = held or by[a].get(d, 100) == 50
		assert_true(hit, "%s is hit for 200 by some element" % d)
		assert_true(held, "%s resists some element" % d)


# --- the format records ----------------------------------------------------------

func test_formats_cover_1v1_2v2_3v3_6v6() -> void:
	var l := _arena()
	var want := {"format_1v1": 1, "format_2v2": 2, "format_3v3": 3, "format_6v6": 6}
	for id: String in want:
		var v := l.templates.values_of(id)
		assert_eq(v["active"], want[id], "%s active" % id)
		assert_eq(v["brought"], 6, "%s brought" % id)
		assert_eq(v["roster"], 6, "%s roster" % id)
		assert_eq(v["turn_s"], 3, "%s turn length" % id)
		assert_eq(v["map"], "arena_vale", "%s map (sw-l1su.57: twice the grove)" % id)
		assert_eq(v["stands"].size(), want[id], "%s has one stand per active slot" % id)


func test_format_stands_are_on_the_map_and_distinct() -> void:
	var l := _arena()
	var w: int = l.templates.values_of("arena_vale")["width"]
	var h: int = l.templates.values_of("arena_vale")["height"]
	for id: String in ["format_1v1", "format_2v2", "format_3v3", "format_6v6"]:
		var seen := {}
		for s: Dictionary in l.templates.values_of(id)["stands"]:
			assert_true(s["x"] < w and s["y"] < h, "%s stand on the map" % id)
			assert_false(seen.has(Vector2i(s["x"], s["y"])), "%s stands share no cell" % id)
			seen[Vector2i(s["x"], s["y"])] = true


# --- original content ------------------------------------------------------------

func test_creatures_and_moves_are_well_formed() -> void:
	var l := _arena()
	var creatures := ["cindermole", "tidewisp", "mossbound", "shellguard"]
	for c in creatures:
		var v := l.templates.values_of(c)
		assert_true(DataSchema.element_tags(l.templates).has(v["element"]), "%s has an element tag" % c)
		assert_between(v["moves"].size(), 1, 4, "%s moves" % c)
		for m: String in v["moves"]:
			assert_eq(l.templates.kind_of(m), "move", "%s move %s" % [c, m])
	var moves := ["cinder_puff", "burrow_strike", "tide_lash", "mend_pulse"]
	for m in moves:
		var v := l.templates.values_of(m)
		assert_true(DataSchema.element_tags(l.templates).has(v["element"]), "%s element" % m)
	assert_true(l.templates.values_of("burrow_strike")["contact"], "a contact move")
	assert_true(DataSchema.to_fixed(l.templates.values_of("burrow_strike")["range_m"]) <= DataSchema.to_fixed("2.5"), "reach is within the contact limit")


func test_arena_ids_do_not_clash_with_core() -> void:
	# 4 formats, 4 creatures, 4 moves, 5 element tags, 1 chart, 1 map, 2 pools, 4 scenarios = 25 new templates,
	# plus terrain.json (sw-l1su.25): crush tag, boulder and rubble features, Boulder Toss and its bundle,
	# 2 creatures, 1 ruleset, 1 map and 1 scenario = 10, and the Stone Barrier (sw-l1su.26): barrier feature, ability and bundle = 3, and the lane map and barrier lab scenario (workshop gate) = 2, and the arena_height ruleset (sw-l1su.30, elevation on) = 1, and the arena grove map (sw-af71) = 1.
	var l := _arena()
	assert_true(l.is_valid(), "\n".join(l.errors))
	var core := PackageLoader.load_dirs(PackedStringArray([CORE]))
	# The competitive lineup (sw-l1su.71, defs/lineup.json): the field tag, 3 features, 4 weapons, 4 bodies,
	# 45 abilities and 47 bundles, 28 creatures = 132. The first 26 at the lineup's depth (sw-l1su.73):
	# 4 weapons, 4 bodies, 27 abilities and 29 bundles = 64. The move library (sw-l1su.99): 13 elements x
	# (58 abilities, 58 bundles and 3 side bundles) = 1547, 11 features, 5 element tags, 10 creatures and
	# their 10 preview moves = 1583. The AI handler profiles (sw-l1su.95.2) = 3. Saved teams (sw-l1su.95.3) = 4.
	# The AI handler doctrine (sw-l1su.104, defs/handler_ai.json) = 1. Battle effect rules (sw-l1su.21
	# to .24, defs/field.json): 3 tags, 8 status bundles, 5 weathers and their 5 bundles, 6 feature
	# bundles, 3 features, 5 reactions = 35. Burrow (sw-l1su.28, defs/burrow.json): 1 tag, 2 features,
	# 3 abilities and 5 bundles = 11. Altitude (sw-l1su.118, defs/altitude.json): 2 abilities and
	# their 2 bundles = 4. Handler traits (sw-l1su.33, defs/handler_traits.json): 8 traits, the Glass
	# Cannon bundle and 3 trait profiles = 12.
	assert_eq(l.templates.ids().size(), core.templates.ids().size() + 2035, "every arena template is new (none redefines core)")


# --- elevation on the arena map (owner note; 05 §3.2) ----------------------------

func test_arena_map_carries_elevation() -> void:
	var cells: Array = _arena().templates.values_of("arena_grove")["cells"]
	var levels := []
	for c: Dictionary in cells:
		if c.has("elevation"):
			levels.append(c["elevation"])
			assert_false(c.has("feature") or c.has("stamp"), "an elevation entry paints nothing else")
	assert_eq(levels, [1, 2], "a hill and a peak")


func test_elevation_cell_must_not_paint_a_feature() -> void:
	var l := _load_with([
		{"id": "bad_map", "kind": "battle_map", "values": {"width": 4, "height": 4, "base": "open",
			"cells": [{"elevation": 1, "feature": "forest", "x": 0, "y": 0}]}}])
	assert_false(l.is_valid())
	assert_true(_has(l.errors, "sets 'elevation' and also 'feature'"), "\n".join(l.errors))


func test_elevation_level_is_zero_to_three() -> void:
	var l := _load_with([
		{"id": "bad_map", "kind": "battle_map", "values": {"width": 4, "height": 4, "base": "open",
			"cells": [{"elevation": 4, "x": 0, "y": 0}]}}])
	assert_true(_has(l.errors, "'cells/0/elevation' above maximum 3"), "\n".join(l.errors))


# --- compiler checks -------------------------------------------------------------

func test_format_with_active_above_brought_is_refused() -> void:
	var l := _load_with([
		{"id": "format_bad", "kind": "battle_format", "values": _good_format(7, 6, 7)}])
	assert_false(l.is_valid())
	assert_true(_has(l.errors, "'active' (7) is above 'brought' (6)"), "\n".join(l.errors))


func test_format_with_active_above_roster_is_refused() -> void:
	var l := _load_with([
		{"id": "format_bad", "kind": "battle_format", "values": _good_format(3, 6, 2)}])
	assert_true(_has(l.errors, "'active' (3) is above 'roster' (2)"), "\n".join(l.errors))


func test_format_stand_count_must_match_active() -> void:
	var v := _good_format(2, 6, 6)
	v["stands"] = [{"slot": 1, "x": 2, "y": 2, "facing": 1}]
	var l := _load_with([{"id": "format_bad", "kind": "battle_format", "values": v}])
	assert_true(_has(l.errors, "needs one stand per active slot (2), has 1"), "\n".join(l.errors))


func test_format_stand_must_be_on_the_map() -> void:
	var v := _good_format(1, 6, 6)
	v["stands"] = [{"slot": 1, "x": 24, "y": 0, "facing": 1}]
	var l := _load_with([{"id": "format_bad", "kind": "battle_format", "values": v}])
	assert_true(_has(l.errors, "is off the 24x16 map"), "\n".join(l.errors))


func test_creature_with_no_element_is_refused() -> void:
	var l := _load_with([
		{"id": "pebble", "kind": "creature", "values": {"name": "Pebble", "hp": 10, "value": 1, "moves": ["mend_pulse"]}}])
	assert_false(l.is_valid())
	assert_true(_has(l.errors, "pebble: missing required field 'element'"), "\n".join(l.errors))


func test_creature_element_must_be_an_element_tag() -> void:
	var l := _load_with([
		{"id": "pebble", "kind": "creature", "values": {"name": "Pebble", "element": "fire", "hp": 10, "value": 1, "moves": ["mend_pulse"]}}])
	assert_true(_has(l.errors, "'element' 'fire' is not an element tag"), "\n".join(l.errors))


func test_creature_needs_one_to_four_moves() -> void:
	var l := _load_with([
		{"id": "pebble", "kind": "creature", "values": {"name": "Pebble", "element": "stone", "hp": 10, "value": 1, "moves": []}}])
	assert_true(_has(l.errors, "needs one to four moves, has 0"), "\n".join(l.errors))


func test_move_element_must_be_an_element_tag() -> void:
	var l := _load_with([
		{"id": "poke", "kind": "move", "values": _good_move({"element": "normal"})}])
	assert_true(_has(l.errors, "'element' 'normal' is not an element tag"), "\n".join(l.errors))


func test_damaging_move_needs_power() -> void:
	var l := _load_with([
		{"id": "poke", "kind": "move", "values": _good_move({"power": 0})}])
	assert_true(_has(l.errors, "a standard move needs 'power' above 0"), "\n".join(l.errors))


func test_contact_move_reaches_two_and_a_half_metres() -> void:
	var l := _load_with([
		{"id": "poke", "kind": "move", "values": _good_move({"contact": true, "range_m": 3})}])
	assert_true(_has(l.errors, "a contact move has 'range_m' above 2.5"), "\n".join(l.errors))


func test_chart_value_must_be_0_50_100_or_200() -> void:
	var rows := _pentagon_rows()
	rows[0]["against"]["bloom"] = 75
	var l := _load_with([{"id": "bad_chart", "kind": "element_chart", "values": {"rows": rows}}])
	assert_true(_has(l.errors, "'bloom' is 75; chart values are 0, 50, 100 or 200"), "\n".join(l.errors))


func test_chart_needs_a_row_for_every_element() -> void:
	var rows := _pentagon_rows().filter(func(r: Dictionary) -> bool: return r["attack"] != "stone")
	var l := _load_with([{"id": "bad_chart", "kind": "element_chart", "values": {"rows": rows}}])
	assert_true(_has(l.errors, "element 'stone' has no row"), "\n".join(l.errors))


func test_chart_row_names_only_element_tags() -> void:
	var rows := _pentagon_rows()
	rows[0]["against"]["moss"] = 200
	var l := _load_with([{"id": "bad_chart", "kind": "element_chart", "values": {"rows": rows}}])
	assert_true(_has(l.errors, "names 'moss', which is not an element tag"), "\n".join(l.errors))


func test_chart_attacker_needs_two_strong_entries() -> void:
	var rows := _pentagon_rows()
	rows[0]["against"]["bloom"] = 100
	rows[0]["against"]["frost"] = 100
	rows[0]["against"]["alloy"] = 100
	var l := _load_with([{"id": "bad_chart", "kind": "element_chart", "values": {"rows": rows}}])
	assert_true(_has(l.errors, "attacker 'ember' has 1 strong entries; needs at least 2"), "\n".join(l.errors))


# --- workshop mapping ------------------------------------------------------------

func test_workshop_maps_arena_with_core_beside_it() -> void:
	assert_true(WorkshopScenario.PACKAGES.has("arena"), "arena is a workshop package")
	var l := WorkshopRun.loader_for("arena")
	assert_true(l.is_valid(), "\n".join(l.errors))
	assert_eq(l.package_ids(), PackedStringArray(["core", "arena"]))


# --- fixtures --------------------------------------------------------------------

func _good_format(active: int, brought: int, roster: int) -> Dictionary:
	var stands := []
	for i in active:
		stands.append({"slot": i + 1, "x": 2, "y": 2 + i, "facing": 1})
	return {"name": "Probe", "brought": brought, "roster": roster, "active": active,
		"map": "arena_field", "turn_s": 3, "stands": stands,
		"victory": {"turn_limit": 20, "score": "count_then_hp", "tie": "draw"}}


func _good_move(over: Dictionary) -> Dictionary:
	var v := {"name": "Poke", "element": "ember", "class": "standard", "power": 40, "accuracy_pm": 900,
		"contact": false, "range_m": 8, "points": 10, "cooldown_turns": 0, "costs": {"arena_energy": 1}}
	v.merge(over, true)
	return v


func _pentagon_rows() -> Array:
	return _arena().templates.values_of("arena_chart")["rows"].duplicate(true)
