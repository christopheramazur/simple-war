extends GutTest
## The pace rule of the shipped overworld (GDD 02 §2.9): how far a turn takes
## a commander against how far it can see and make out. Checked for every
## commander on every core map, so new content keeps it or is named here.
##   - A turn over open ground ends within sight of where it began.
##   - A turn along a road ends within what was made out when it began.
## The great cross is drawn at another scale (LARGE): a turn there may go
## past sight, but never past what is made out on open ground.

const CORE := "res://data/packages/core"
const LARGE: Array[String] = ["skirmish_great_cross"]

static var _loaded: PackageLoader
static var _rules_of: Dictionary = {}


func _templates() -> TemplateTable:
	if _loaded == null:
		_loaded = PackageLoader.load_dirs(PackedStringArray([CORE]))
	return _loaded.templates


func _of_kind(kind: String) -> Array:
	var t := _templates()
	return Array(t.ids()).filter(func(id: String) -> bool: return t.kind_of(id) == kind and not t.is_abstract(id))


## Map ID -> its compiled rules, for every overworld map of the package.
func _maps() -> Dictionary:
	if _rules_of.is_empty():
		for id: String in _of_kind("overworld_map"):
			_rules_of[id] = OverworldRules.compile(_templates(), id, _loaded.data_hash)
	return _rules_of


func _reach(r: OverworldRules, commander: int, cost: int) -> int:
	return r.cm_mp[commander] / cost


func test_a_turn_on_open_ground_ends_in_sight() -> void:
	for id: String in _maps():
		var r: OverworldRules = _maps()[id]
		for c in r.commander_ids.size():
			var far := _reach(r, c, r.base_cost)
			var known := r.cm_sight[c] + (r.cm_survey[c] if LARGE.has(id) else 0)
			assert_lte(far, known, "%s on %s: %d hexes a turn, knows %d ahead" % [r.commander_ids[c], id, far, known])


func test_a_turn_on_a_road_ends_on_known_ground() -> void:
	for id: String in _maps():
		if LARGE.has(id):
			continue
		var r: OverworldRules = _maps()[id]
		var road := r.base_cost + r.hf_move_cost[r.feature_index("hex_road")]
		for c in r.commander_ids.size():
			assert_lte(_reach(r, c, road), r.cm_sight[c] + r.cm_survey[c],
				"%s by road on %s" % [r.commander_ids[c], id])


## Every commander can be out of its own sight's reach only by road, so no
## template is so slow that sight stops mattering either.
func test_nobody_crawls() -> void:
	var r: OverworldRules = _maps()["skirmish_mirror"]
	for c in r.commander_ids.size():
		assert_gte(_reach(r, c, r.base_cost), r.cm_sight[c] - 1, "%s sees no further than it needs to" % r.commander_ids[c])


func test_settlements_and_works_are_landmarks_finds_are_not() -> void:
	var t := _templates()
	for id in ["hex_village", "hex_depot", "hex_barracks", "hex_mine", "hex_frontier_town", "hex_spaceport",
			"hex_pass_fort", "hex_gold_mine", "hex_citadel"]:
		assert_true(bool(t.values_of(id).get("landmark", false)), "%s can be made out from afar" % id)
	for id in ["hex_supply_cache", "hex_arms_cache", "hex_ore_deposit", "hex_bandit_camp", "hex_angel_host",
			"hex_angel_blockade", "hex_vault"]:
		assert_false(bool(t.values_of(id).get("landmark", false)), "%s has to be found" % id)


## A place that hires commanders does so for its owner from anywhere: nobody
## has to walk home for it.
func test_every_place_that_hires_also_hires_remotely() -> void:
	var t := _templates()
	for id: String in _of_kind("hex_feature"):
		var v := t.values_of(id)
		if not (v.get("hires", []) as Array).is_empty():
			assert_has(v.get("owner_actions", []), "hire", id)
