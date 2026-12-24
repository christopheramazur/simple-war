extends GutTest
## Commander traits (sw-l1su.40, arena 03 §8 items 1 and 5): the three
## overworld commanders carry a commander_trait on their card (Field commander
## Fortress, Outrider Hit-and-Run, Siege captain Opportunist). The trait's
## `battle` params reach the utility battle process only for a profile whose
## battle params set commander_traits, beneath the profile's own per-squad
## overrides; shipped profiles do not set it, so their battles are unchanged.

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _loader


func _ow() -> OverworldRules:
	var x := OverworldSession.create(_l().templates, _l().data_hash, "skirmish_mirror", 1)
	return x.rules


func test_each_commander_has_its_trait_on_the_card() -> void:
	var r := _ow()
	assert_eq(r.errors, PackedStringArray())
	var want := {"field_commander": "Fortress", "outrider": "Hit-and-Run", "siege_captain": "Opportunist"}
	for cid: String in want:
		var tr := r.trait_of(r.commander_index(cid))
		assert_eq(String(tr.get("name", "")), want[cid], cid)
		assert_false(String(tr.get("text", "")).is_empty(), cid + " has card text")
		assert_false((tr.get("battle", {}) as Dictionary).is_empty(), cid + " has battle params")
	assert_eq(r.trait_of(-1), {}, "no commander, no trait")


func test_trait_keys_are_utility_battle_params() -> void:
	var r := _ow()
	for id: String in r.traits:
		for k: String in (r.traits[id]["battle"] as Dictionary):
			assert_true(UtilityBattle.SQUAD_KEYS.has(k), "%s: %s is a utility battle param" % [id, k])


func test_unknown_trait_is_a_data_error() -> void:
	var defs := _l().defs.duplicate()
	defs.append({"id": "t_bad", "parent": "outrider", "values": {"trait": "no_such_trait"}})
	var errs := DataSchema.validate(TemplateTable.build(defs))
	assert_false(errs.is_empty(), "a commander's trait must name a commander_trait")


func test_trait_params_sit_under_the_profile_squad_overrides() -> void:
	var ub := UtilityBattle.new(1, SimCriteria.Mask.new(ProfileController.default_mask()),
		{"squads": {"rifle_squad": {"fall_back_pct": 90}}})
	ub.trait_params = {1: {"run": true, "fall_back_pct": 15}, 2: {"run": true, "fall_back_pct": 15}}
	var obs := {"squads": [
		{"id": 1, "player": 1, "template": "scout_team"},
		{"id": 2, "player": 1, "template": "rifle_squad"},
		{"id": 3, "player": 1, "template": "scout_team"},
		{"id": 9, "player": 2, "template": "scout_team"}]}
	ub._bind_squads(obs)
	assert_eq(ub.params_for(1)["run"], true, "the trait sets run")
	assert_eq(ub.params_for(1)["fall_back_pct"], 15, "the trait sets fall_back_pct")
	assert_eq(ub.params_for(2)["fall_back_pct"], 90, "the profile's squad entry wins over the trait")
	assert_eq(ub.params_for(2)["run"], true, "keys the entry leaves alone come from the trait")
	assert_eq(ub.params_for(3)["run"], false, "a squad of no traited commander plays the defaults")
	assert_eq(ub.params_for(3)["fall_back_pct"], 30)


func test_hit_and_run_squads_fall_back_sooner() -> void:
	var ub := UtilityBattle.new(1, SimCriteria.Mask.new(ProfileController.default_mask()))
	var obs := {"player": 1, "turn": 3, "scores": {},
		"squads": [_sq(1, 1, 0, 100, 20), _sq(10, 2, 6), _sq(11, 2, 7)],
		"zones": [{"x": Fixed.from_int(5), "y": 0, "owner": 0, "amount": 0, "threshold": 10, "locked": false}]}
	var plain := _type_of(ub.orders(obs), 1)
	ub.trait_params = {1: _ow().traits["trait_hit_and_run"]["battle"]}
	var traited := _type_of(ub.orders(obs), 1)
	assert_ne(plain, "fall_back", "20% lost is under the default 30% threshold")
	assert_eq(traited, "fall_back", "Hit-and-Run pulls out at 15% lost")


func test_profile_opts_in_to_its_commanders_traits() -> void:
	var x := OverworldSession.create(_l().templates, _l().data_hash, "skirmish_mirror", 1)
	var obs := x.observe(1)
	var army: Array = []
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == 1:
			army = c["army"]
	assert_false(army.is_empty(), "player 1's field commander has an army")
	var links := {}
	var squads := []
	for i in army.size():
		links[100 + i] = int(army[i]["id"])
		squads.append({"id": 100 + i, "player": 1, "template": "rifle_squad"})
	var bobs := {"player": 1, "turn": 1, "scores": {}, "squads": squads, "zones": [], "links": links}
	var fortress: Dictionary = x.rules.traits["trait_fortress"]["battle"]
	var on := ProfileController.new(1, {"overworld": {"process": "idle"},
		"battle": {"process": "utility", "params": {"commander_traits": true}}}, 1)
	on.plan(obs, x)
	on.battle_orders(bobs)
	var ub_on := on.battle_process() as UtilityBattle
	assert_eq(ub_on.trait_params.size(), army.size(), "every squad of the army plays by the trait")
	assert_eq(ub_on.params_for(100)["fall_back_pct"], int(fortress["fall_back_pct"]), "Fortress holds its line")
	var off := ProfileController.new(1, {"overworld": {"process": "idle"}, "battle": {"process": "utility"}}, 1)
	off.plan(obs, x)
	off.battle_orders(bobs)
	assert_true((off.battle_process() as UtilityBattle).trait_params.is_empty(), "off unless the profile opts in")


func test_shipped_profiles_do_not_opt_in() -> void:
	for id in _l().templates.ids():
		if _l().templates.kind_of(id) != "controller_profile":
			continue
		var battle: Dictionary = _l().templates.values_of(id).get("battle", {})
		assert_false(bool((battle.get("params", {}) as Dictionary).get("commander_traits", false)),
			"%s keeps its battles as they were" % id)


func _sq(id: int, player: int, x: int, hp_max: int = 100, hp_lost: int = 0) -> Dictionary:
	return {"id": id, "player": player, "template": "", "x": Fixed.from_int(x), "y": 0, "alive": 1,
		"destroyed": false, "withdrawn": false, "hp_max": hp_max, "hp_lost": hp_lost, "order": "hold"}


func _type_of(orders: Array, squad: int) -> String:
	for o: Dictionary in orders:
		if int(o["squad"]) == squad:
			return String(o["type"])
	return ""
