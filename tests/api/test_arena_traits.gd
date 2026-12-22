extends GutTest
## Handler traits (sw-l1su.33, arena 03 §3.7-3.8): a handler_trait template
## laid over the handler's params and doctrine with a strength dial (assist
## 0..150), chosen per controller profile, plus trait stats the seat's
## creatures are placed with. No trait leaves everything as it was.

const MINE := ["cindermole", "tidewisp", "mossbound"]
const THEIRS := ["shellguard", "mossbound", "tidewisp"]
const TRAITS := ["trait_aggressive", "trait_venom_stall", "trait_hit_and_run", "trait_fortress",
	"trait_weather_setter", "trait_glass_cannon", "trait_opportunist", "trait_protective"]


func _t() -> TemplateTable:
	return BattleCatalog.arena().loader.templates


func _match(ai_profile: String, fmt: String = "format_1v1", seed_number: int = 3) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(MINE), PackedStringArray(THEIRS), seed_number)
	m.profiles[ArenaMatch.AI] = ai_profile
	assert_true(m.start(), m.error)
	return m


func test_the_eight_traits_are_data() -> void:
	for id: String in TRAITS:
		var v := _t().values_of(id)
		assert_false(v.is_empty(), id + " loads")
		assert_false(String(v.get("name", "")).is_empty(), id + " has a name")
		var h := ArenaHandler.new({}, "test", id, 100)
		assert_true(h.has_trait(), id + " is a trait")
		assert_false(h.trait_mults().is_empty(), id + " carries its utility weights")
	assert_false(ArenaHandler.new({}, "test", "no_such_trait").has_trait(), "an unknown trait is no trait")
	assert_false(ArenaHandler.new({}, "test", "cindermole").has_trait(), "a template of another kind is no trait")


func test_no_trait_changes_nothing() -> void:
	var plain := ArenaHandler.new({}, "test")
	assert_eq(plain.params, ArenaHandler.defaults(), "no trait plays the defaults")
	assert_eq(plain.placement_patch(), {}, "no trait places nothing")
	var off := ArenaHandler.new({}, "test", "trait_glass_cannon", 0)
	assert_false(off.has_trait(), "a dial at 0 is off")
	assert_eq(off.params, ArenaHandler.defaults(), "a dial at 0 plays the defaults")
	assert_eq(off.placement_patch(), {})


func test_the_dial() -> void:
	assert_eq(ArenaHandler.dial(20, 60, 0), 20, "0 is the base")
	assert_eq(ArenaHandler.dial(20, 60, 50), 40, "50 is half way")
	assert_eq(ArenaHandler.dial(20, 60, 100), 60, "100 is the trait")
	assert_eq(ArenaHandler.dial(20, 60, 150), 80, "150 goes past it")
	assert_eq(ArenaHandler.dial(false, true, 40), false, "a switch needs 50")
	assert_eq(ArenaHandler.dial(false, true, 50), true)
	var hit := ArenaHandler.new({}, "test", "trait_hit_and_run", 150)
	assert_gt(int(hit.params["switch_below_pct"]), 55, "150 goes past the trait")
	assert_lte(int(hit.params["switch_below_pct"]), 100, "percents clamp at 100")
	var gc := ArenaHandler.new({}, "test", "trait_glass_cannon", 150)
	assert_eq(int(gc.params["switch_below_pct"]), 0, "percents clamp at 0")
	var full := ArenaHandler.new({}, "test", "trait_hit_and_run", 100)
	assert_eq(int(full.params["switch_below_pct"]), 55)
	assert_eq(int(full.params["switch_into_pct"]), 50)


func test_the_trait_doctrine_overlays_the_plain_one() -> void:
	var plain := ArenaAI.doctrine("format_1v1")
	var agg := ArenaHandler.new({}, "test", "trait_aggressive", 100)
	var doc := ArenaAI.doctrine("format_1v1", agg)
	assert_eq(int(doc["targeting"]["landing_within_m"]), 12, "Aggressive hits landers from further")
	assert_eq(int(doc["switch"]["matchup_below_pm"]), -4000)
	assert_eq(ArenaAI.doctrine("format_1v1", ArenaHandler.new({}, "test")), plain, "no trait, the plain doctrine")
	assert_eq(ArenaAI.doctrine("format_1v1"), plain, "the plain doctrine is untouched by an overlay")
	var opp := ArenaAI.doctrine("format_1v1", ArenaHandler.new({}, "test", "trait_opportunist", 100))
	assert_true(bool(opp["targeting"]["burst_centre"]), "Opportunist centres its bursts")


func test_trait_stats_are_placement_patches() -> void:
	assert_eq(ArenaHandler.new({}, "test", "trait_glass_cannon").placement_patch(), {"bundle": "trait_glass_cannon_edge"})
	assert_eq(ArenaHandler.new({}, "test", "trait_opportunist").placement_patch(), {"fire_policy": "focus"})
	assert_eq(ArenaHandler.new({}, "test", "trait_opportunist", 40).placement_patch(), {}, "below 50 on the dial, no stats")


func _row(m: ArenaMatch, key: String) -> int:
	return m.run.state.squads.row_of(int(m.run.sids[key]))


func _unit_hp_max(m: ArenaMatch, key: String) -> int:
	var u := m.run.state.units
	for i in u.squad.size():
		if u.squad[i] == int(m.run.sids[key]):
			return int(u.hp_max[i])
	return -1


func test_glass_cannon_creatures_have_less_hp_and_hit_harder() -> void:
	var plain := _match(BattleCatalog.DEFAULT_PROFILE)
	var gc := _match("arena_handler_glass_cannon")
	assert_true(plain.play_turn({}), plain.error)
	assert_true(gc.play_turn({}), gc.error)
	var hp_plain := _unit_hp_max(plain, "p2_0")
	var hp_gc := _unit_hp_max(gc, "p2_0")
	assert_almost_eq(hp_gc * 100 / maxi(hp_plain, 1), 60, 1, "40% less HP")
	assert_eq(_unit_hp_max(gc, "p1_0"), _unit_hp_max(plain, "p1_0"), "the other seat is untouched")
	assert_lt(int(gc.creature("p2_0")["hp_max"]), int(plain.creature("p2_0")["hp_max"]), "the match shows it")
	var st := gc.run.state
	var bi := st.rules.fx.index_of("trait_glass_cannon_edge")
	var holders := {}
	for f in st.effects.count():
		if st.effects.bundle[f] == bi:
			holders[int(st.effects.holder_squad[f])] = true
	assert_true(holders.has(gc.run.sids["p2_0"]), "the Glass Cannon seat's creature holds the edge")
	assert_false(holders.has(gc.run.sids["p1_0"]), "the other seat's does not")
	var dmg := StringName("weapon.modes.*.damage")
	var urow := -1
	for u in st.units.squad.size():
		if st.units.squad[u] == int(gc.run.sids["p2_0"]):
			urow = u
			break
	if urow >= 0:
		assert_eq(Stats.unit(st, urow, dmg, 1000), 1400, "40% harder")


func test_trait_stats_reach_the_scenario() -> void:
	for s: Dictionary in ArenaScenario.of(_match(BattleCatalog.DEFAULT_PROFILE))["squads"]:
		assert_false(s.has("patch"), "a plain match's scenario has no patches")
	for s: Dictionary in ArenaScenario.of(_match("arena_handler_glass_cannon"))["squads"]:
		if int(s["player"]) == ArenaMatch.AI:
			assert_eq(s.get("patch", {}), {"bundle": "trait_glass_cannon_edge"}, "the trait seat is placed with its stats")
		else:
			assert_false(s.has("patch"), "the plain seat is not")


func test_a_trait_match_is_deterministic_and_replays() -> void:
	for pid: String in ["arena_handler_aggressive", "arena_handler_glass_cannon", "arena_handler_protective"]:
		var a := _match(pid, "format_2v2", 5)
		var b := _match(pid, "format_2v2", 5)
		var turns := 0
		while not a.is_over() and turns < 60:
			assert_true(a.play_turn({}), a.error)
			assert_true(b.play_turn({}), b.error)
			turns += 1
		assert_eq(a.run.final_hash, b.run.final_hash, pid + ": same seed, same battle")
		var once := WorkshopRun.execute(WorkshopScenario.from_dict(ArenaScenario.of(a)), WorkshopScenario.BASE, true)
		assert_true(once.is_ok(), "\n".join(once.errors))
		assert_eq(once.final_hash, a.run.final_hash, pid + ": its scenario replays the battle")
