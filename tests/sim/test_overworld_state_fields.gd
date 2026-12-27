extends GutTest
## OverworldState field coverage (sw-l4d, review F2). A saved field must be
## written by _snapshot_extra, read back by _restore_extra and fed into
## state_hash; nothing in the code ties the four places together, so this
## test does. Adding a field fails `test_every_field_has_a_sample` until it
## gets a sample here (or a place in NOT_SAVED with a reason), and then the
## round-trip and hash tests cover it.

## Fields that are not saved extras: the rules, the SoaTables (SoaTable
## snapshots and hashes its own columns) the derived plot index,
## the kept path searches (scratch, OverworldPath), the last turn's sight
## log (OverworldSessionPersistence saves it beside the turn's events) and the
## names, an object that saves and hashes itself (test_overworld_names.gd),
## and `observed`, the plot records kept between observations: a cache of
## memory and surveyed, rebuilt from them (test_overworld_observe_cache.gd).
const NOT_SAVED := ["rules", "features", "commanders", "engagements", "squads",
	"detachments", "items", "plot_features", "searches", "sight_log", "names", "observed"]

var _rules_cache: OverworldRules


func _rules() -> OverworldRules:
	if _rules_cache == null:
		var loader := PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
		_rules_cache = OverworldRules.compile(loader.templates, "test_vale", loader.data_hash)
	return _rules_cache


## One non-default value per saved field, in the shape its owner writes.
func _samples() -> Dictionary:
	return {
		"turn": 3,
		"routes": {1: PackedInt64Array([2, 3])},
		"convoy_routes": {2: PackedInt64Array([4])},
		"activities": {1: {"activity": "battle", "plot": 5}},
		"owner_orders": {7: {"player": 1, "buys": PackedStringArray(["recruit"])}},
		"drops": {1: {"step": 0, "plot": 4}},
		"supply_lines": {7: {"player": 1, "plot": 4, "commander": -1}},
		"vars": {"flag": 1},
		"fired": {"trigger": 2},
		"outcome": {"outcome": "won", "key": "k", "text": "", "turn": 2},
		"dialogues": {"intro": "n1"},
		"value": {1: 9},
		"stock": {7: {2: 3}},
		"investing": {7: {2: 1}},
		"offers": [{"plot": 1, "feature": 2, "player": 1}] as Array[Dictionary],
		"memory": {1: {4: PackedInt64Array([1, 2, 3, 1])}},
		"surveyed": {1: {5: PackedInt64Array([1, 2, 3, -1])}},
		"contacts": {1: {6: PackedInt64Array([1, 0, 3, 7, 2, 0])}},
		"teams": {1: 1, 2: 1},
		"battleforces": {1: {"preset": "p", "lead": "x", "squads": PackedInt64Array([3])}},
		"presets": {1: {"p": {"prefer": PackedStringArray(["a"]), "avoid": PackedStringArray()}}},
	}


## Script variables OverworldState declares itself (not SimContext's).
func _own_fields() -> Array[String]:
	var base := {}
	for p in (SimContext as Script).get_script_property_list():
		base[p["name"]] = true
	var out: Array[String] = []
	for p in (OverworldState as Script).get_script_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not base.has(p["name"]):
			out.append(p["name"])
	return out


func test_every_field_has_a_sample() -> void:
	var samples := _samples()
	for f in _own_fields():
		assert_true(samples.has(f) or f in NOT_SAVED,
			"OverworldState.%s: add a sample to this test (or to NOT_SAVED with a reason)" % f)
	for f: String in samples:
		assert_true(f in _own_fields(), "sample for a field that no longer exists: %s" % f)


func test_every_saved_field_is_in_the_snapshot_and_round_trips() -> void:
	var samples := _samples()
	for f: String in samples:
		var s := OverworldState.new(1, _rules(), 0)
		s.set(f, samples[f])
		var snap := s.snapshot()
		assert_true((snap["overworld"] as Dictionary).has(f), "%s is written by _snapshot_extra" % f)
		var t := OverworldState.new(1, _rules(), 0)
		t.restore(snap)
		assert_eq(var_to_str(t.get(f)), var_to_str(samples[f]), "%s is read back by _restore_extra" % f)
		assert_eq(t.state_hash_hex(), s.state_hash_hex(), "%s restores to the same hash" % f)


func test_every_saved_field_moves_the_hash() -> void:
	var samples := _samples()
	var empty := OverworldState.new(1, _rules(), 0).state_hash_hex()
	for f: String in samples:
		var s := OverworldState.new(1, _rules(), 0)
		s.set(f, samples[f])
		assert_ne(s.state_hash_hex(), empty, "%s is fed into state_hash" % f)


func test_snapshot_does_not_alias_live_fields() -> void:
	var samples := _samples()
	for f: String in samples:
		if typeof(samples[f]) == TYPE_INT:
			continue
		var s := OverworldState.new(1, _rules(), 0)
		s.set(f, samples[f])
		var snap := s.snapshot()
		var before := var_to_str(snap["overworld"][f])
		var live: Variant = s.get(f)
		if live is Dictionary:
			(live as Dictionary).clear()
		elif live is Array:
			(live as Array).clear()
		assert_eq(var_to_str(snap["overworld"][f]), before, "%s snapshot is a copy" % f)
