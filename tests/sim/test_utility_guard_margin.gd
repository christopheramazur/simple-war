extends GutTest
## sw-rji8: the overworld utility AI goes after a guarded site (a pass fort or
## a camp) only when its battleforce beats the guard by the profile's
## fight_margin. The guard is valued with the squad Value the army is valued
## with (UtilityOverworld._guard_value), so the margin is the only knob.

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _loader


func _mask() -> SimCriteria.Mask:
	return SimCriteria.Mask.new(ProfileController.default_mask())


## A skirmish observation for player 1 with a pass fort injected onto the
## plot next to its first commander: the commander, its whole army as the
## battleforce, the fort's guard value, and the fort's plot.
func _fort_case() -> Dictionary:
	var x := OverworldSession.create(_l().templates, _l().data_hash, "skirmish_great_cross", 1)
	var r := x.rules
	var obs := x.observe(1)
	var c := {}
	for cm: Dictionary in obs["commanders"]:
		if int(cm["player"]) == 1:
			c = cm
			break
	var army: Array = c.get("army", [])
	var ids := []
	for q: Dictionary in army:
		ids.append(int(q["id"]))
	c["battleforce"] = ids
	var fort := r.feature_index("hex_pass_fort")
	var p := int(c["plot"]) + 1
	obs["plots"][p] = {"features": [{"id": 9001, "tmpl": fort, "owner": 0}]}
	var ut := UtilityOverworld.new(1, _mask(), {})
	return {"x": x, "r": r, "obs": obs, "c": c, "plot": p, "ut": ut,
		"army": SimCriteria.squads_value(r, army), "guard": ut._guard_value(r, fort)}


## The attack candidates on the fort's plot, with the margin set to `margin`.
func _fort_targets(d: Dictionary, margin: float) -> Array:
	var ut: UtilityOverworld = d["ut"]
	ut.fight_margin = margin
	var r: OverworldRules = d["r"]
	var obs: Dictionary = d["obs"]
	var c: Dictionary = d["c"]
	var out := []
	for cand: Dictionary in ut._candidates(c, obs, r, ut._context(obs, r)):
		if int(cand["plot"]) == int(d["plot"]) and cand.has("fight"):
			out.append(cand)
	return out


func test_a_commander_does_not_attack_a_guard_its_army_cannot_beat() -> void:
	var d := _fort_case()
	assert_gt(float(d["army"]), 0.0, "the commander has an army to fight with")
	assert_gt(float(d["guard"]), 0.0, "the fort is guarded")
	# Guards stronger than the army: the army has to beat them by 1.5x to go.
	var ratio := float(d["army"]) / float(d["guard"])
	assert_eq(_fort_targets(d, ratio * 1.5).size(), 0, "no attack on a fort the army cannot beat")


func test_a_commander_attacks_a_guard_it_clearly_outclasses() -> void:
	var d := _fort_case()
	var ratio := float(d["army"]) / float(d["guard"])
	# The army beats the guard with room to spare: the fort is a target.
	var targets := _fort_targets(d, ratio * 0.5)
	assert_eq(targets.size(), 1, "the fort is a target for a clearly stronger army")
	assert_almost_eq(float(targets[0]["fight"]), float(d["guard"]), 0.001, "the fight is valued at the guard")


func test_the_margin_is_read_from_the_profile_params() -> void:
	assert_eq(UtilityOverworld.new(1, _mask(), {}).fight_margin, 1.0, "1.0 is the Lanchester win line by default")
	assert_eq(UtilityOverworld.new(1, _mask(), {"fight_margin": "1.5"}).fight_margin, 1.5)


func test_can_take_guard_needs_the_battleforce_above_the_guard_times_the_margin() -> void:
	assert_false(UtilityOverworld.can_take_guard(10.0, 10.0, 1.0), "equal strength does not go in")
	assert_true(UtilityOverworld.can_take_guard(11.0, 10.0, 1.0), "a win by the estimate goes in")
	assert_false(UtilityOverworld.can_take_guard(14.0, 10.0, 1.5), "a thin margin is not enough")
	assert_true(UtilityOverworld.can_take_guard(16.0, 10.0, 1.5), "a clear margin goes in")
