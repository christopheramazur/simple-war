extends GutTest
## Difficulties (GDD 05 §5.4, B1Q9, sw-mv0m.5): package data laid over an
## opponent's style. They change how it decides, never what it gets or sees;
## a saved game goes on at the difficulty it was started at. How strong each
## is against the others is measured with `hx sim run` (the difficulty_*
## variants in data/sim/variants/).

const SAVES := "user://test_difficulty_saves"
const STYLES: Array[String] = ["profile_utility", "profile_aggressor", "profile_turtle"]


## A battle process that orders every squad of a fixed list.
class Orders extends RefCounted:
	var squads: Array = []

	func orders(_obs: Dictionary) -> Array:
		return squads.map(func(id: int) -> Dictionary: return {"squad": id, "type": "hold"})


var _t: TemplateTable


func before_all() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	assert_true(l.is_valid(), "; ".join(l.errors))
	_t = l.templates


func after_all() -> void:
	MatchDriver.save_dir = "user://saves"
	var d := DirAccess.open(SAVES)
	if d != null:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(SAVES)


func _difficulties() -> Array:
	return Array(_t.ids()).filter(func(id: String) -> bool: return _t.kind_of(id) == "difficulty")


func test_one_difficulty_is_the_default_and_it_changes_nothing() -> void:
	var defaults := _difficulties().filter(func(id: String) -> bool: return bool(_t.values_of(id).get("default", false)))
	assert_eq(defaults, ["difficulty_normal"])
	for style in STYLES:
		assert_eq(MatchDriver.opponent_values(_t, style, "difficulty_normal"), _t.values_of(style), style)
		assert_eq(MatchDriver.opponent_values(_t, style), _t.values_of(style), "no difficulty: as the style is")


func test_an_easy_opponent_keeps_its_style_and_looks_after_less() -> void:
	for style in STYLES:
		var was := _t.values_of(style).duplicate(true)
		var plain := ProfileController.new(2, was)
		var easy := MatchDriver.opponent_values(_t, style, "difficulty_easy")
		var pc := ProfileController.new(2, easy)
		assert_eq(plain.attention, 0)
		assert_true(plain.reinforce)
		assert_eq(pc.attention, 2, "the words say two squads")
		assert_false(pc.reinforce, "and no reserves")
		assert_eq(easy.get("mask"), was.get("mask"), "it wants what its style wants")
		assert_eq(easy["overworld"], was["overworld"])
		assert_eq((easy["battle"]["params"] as Dictionary).get("fall_back_pct"), (was["battle"].get("params", {}) as Dictionary).get("fall_back_pct"))
		assert_eq(_t.values_of(style), was, "the template itself is untouched")


## A difficulty's changes for one style are laid over its changes for all,
## for that style only (sw-mv0m.7).
func test_changes_for_one_style_reach_only_that_style() -> void:
	var defs := [
		{"id": "s_a", "kind": "controller_profile", "values": {"name": "A", "overworld": {"process": "utility", "params": {"risk": "1.0"}}, "battle": {"process": "utility"}}},
		{"id": "s_b", "kind": "controller_profile", "values": {"name": "B", "overworld": {"process": "utility", "params": {"risk": "1.0"}}, "battle": {"process": "utility"}}},
		{"id": "d_x", "kind": "difficulty", "values": {"name": "X", "changes": {"fuzz": 3, "overworld": {"params": {"risk": "1.2"}}},
			"styles": {"s_a": {"overworld": {"params": {"risk": "0.6"}}, "battle": {"params": {"fall_back_pct": 10}}}}}},
	]
	var t := TemplateTable.build(defs)
	assert_true(t.is_valid(), "; ".join(t.errors))
	var a := MatchDriver.opponent_values(t, "s_a", "d_x")
	var b := MatchDriver.opponent_values(t, "s_b", "d_x")
	assert_eq(String(a["overworld"]["params"]["risk"]), "0.6", "the style's own change wins")
	assert_eq(int(a["battle"]["params"]["fall_back_pct"]), 10)
	assert_eq(int(a["fuzz"]), 3, "and the changes for all still hold")
	assert_eq(String(b["overworld"]["params"]["risk"]), "1.2", "another style gets only the changes for all")
	assert_false((b["battle"] as Dictionary).has("params"))
	var v := SimVariant.new()
	v.templates = t
	v.data = {"controllers": {"1": {"profile": "s_a", "difficulty": "d_x"}}}
	var pc: ProfileController = v.controller(1, "utility")
	assert_eq(pc.fuzz_pct, 3, "harness runs lay it the same way")


## Hard (sw-mv0m.7): commanders attack once their side is a match, and
## nothing else about the style moves. Measured stronger in every style
## (GDD 05 §5.4).
func test_a_hard_opponent_keeps_its_style_and_commits_its_commanders() -> void:
	for style in STYLES:
		var was := _t.values_of(style).duplicate(true)
		var hard := MatchDriver.opponent_values(_t, style, "difficulty_hard")
		assert_eq(float(hard["battle"]["params"]["leader_margin"]), 1.0, style)
		assert_eq(hard.get("mask"), was.get("mask"), "it wants what its style wants")
		assert_eq(hard["overworld"], was["overworld"])
		for k: String in (was["battle"].get("params", {}) as Dictionary):
			assert_eq(hard["battle"]["params"][k], was["battle"]["params"][k], "%s keeps %s" % [style, k])
		assert_eq(ProfileController.new(2, hard).attention, 0, "it looks after every squad")


func test_changes_per_style_name_styles_that_exist() -> void:
	var named: Array = []
	for d: String in _difficulties():
		named.append_array((_t.values_of(d).get("styles", {}) as Dictionary).keys())
	assert_eq(named.filter(func(style: String) -> bool: return not (_t.has(style) and _t.kind_of(style) == "controller_profile")), [])


func test_changes_are_laid_over_sections_not_in_place_of_them() -> void:
	var values := {"fuzz": 5, "battle": {"process": "utility", "params": {"run": true, "reinforce": 1}}, "mask": {"tempo": {"base": 1}}}
	var changes := {"attention": 1, "battle": {"params": {"reinforce": 0}}}
	var out := ProfileController.overlaid(values, changes)
	assert_eq(out, {"fuzz": 5, "attention": 1, "battle": {"process": "utility", "params": {"run": true, "reinforce": 0}}, "mask": {"tempo": {"base": 1}}})
	assert_eq(int(values["battle"]["params"]["reinforce"]), 1)
	(out["mask"]["tempo"] as Dictionary)["base"] = 9
	assert_eq(int(values["mask"]["tempo"]["base"]), 1, "nothing is shared")
	assert_eq(changes, {"attention": 1, "battle": {"params": {"reinforce": 0}}})


## With attention for two squads a turn, everyone is looked after in turn and
## nobody waits long; without a limit every squad gets its order every turn.
func test_limited_attention_goes_round_the_squads() -> void:
	var proc := Orders.new()
	proc.squads = [9, 4, 7, 2, 5]
	var pc := ProfileController.new(1, {"attention": 2})
	pc._battles[0] = proc
	var waited := {2: 0, 4: 0, 5: 0, 7: 0, 9: 0}
	for turn in range(1, 13):
		var ids := pc.battle_orders({"turn": turn, "squads": [], "zones": []}).map(func(o: Dictionary) -> int: return int(o["squad"]))
		assert_eq(ids.size(), 2, "turn %d" % turn)
		assert_ne(ids[0], ids[1])
		for id: int in waited:
			waited[id] = 0 if ids.has(id) else int(waited[id]) + 1
			assert_lt(int(waited[id]), 3, "squad %d, turn %d" % [id, turn])
	proc.squads = [4, 9]
	assert_eq(pc.battle_orders({"turn": 1}).size(), 2, "two are left: both, every turn")
	var free := ProfileController.new(1, {})
	free._battles[0] = proc
	proc.squads = [9, 4, 7]
	assert_eq(free.battle_orders({"turn": 1}).map(func(o: Dictionary) -> int: return int(o["squad"])), [9, 4, 7], "no limit: as they were given")


func test_a_saved_game_goes_on_at_its_difficulty() -> void:
	MatchDriver.save_dir = SAVES
	var d := MatchDriver.new(MatchDriver.play_session("skirmish_mirror", 3), 1)
	d.meta = {"map": "skirmish_mirror", "seed": 3, "profile": "profile_turtle", "difficulty": "difficulty_easy", "human": 1}
	d.seat_opponents("profile_turtle", 3, "difficulty_easy")
	assert_eq((d.ai[2] as ProfileController).attention, 2)
	var path := d.save_game("easy")
	assert_eq(String(MatchDriver.saves()[0]["difficulty"]), "difficulty_easy", "the list of saves says it")
	var loaded := MatchDriver.load_game(path)
	assert_not_null(loaded, MatchDriver.last_error)
	assert_eq(String(loaded.meta["difficulty"]), "difficulty_easy")
	assert_eq((loaded.ai[2] as ProfileController).profile, (d.ai[2] as ProfileController).profile)
	# A game saved before there were difficulties plays on as it was.
	d.meta.erase("difficulty")
	var old := MatchDriver.load_game(d.save_game("old"))
	assert_eq(String(old.meta["difficulty"]), "")
	assert_eq((old.ai[2] as ProfileController).attention, 0)


func test_a_sim_variant_can_seat_a_difficulty() -> void:
	var v := SimVariant.new()
	v.data = {"controllers": {"1": {"profile": "profile_turtle", "difficulty": "difficulty_easy"}, "2": {"profile": "profile_turtle"}}}
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	assert_true(v.apply(l))
	assert_eq((v.controller(1, "utility") as ProfileController).attention, 2)
	assert_eq((v.controller(2, "utility") as ProfileController).attention, 0)
