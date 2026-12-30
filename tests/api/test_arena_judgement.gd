extends GutTest
## Creature Arena judgement (sw-l1su.58, sw-l1su.60; docs/design/arena/06):
## SIMPL grades, archetypes and training compile into each creature; each
## turn a creature judges its order: Morale obedience, its archetype's
## optimal intent, and that intent fuzzed by Instinct and Prowess, with
## Stamina deciding runs and paying maneuvers, and Legend evolving it.


func _match(mine: Array, theirs: Array, fmt: String = "format_1v1", seed_number: int = 3) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	assert_true(m.start(), m.error)
	return m


func _row(m: ArenaMatch, key: String) -> int:
	return m.run.state.squads.row_of(m.run.sids[key])


## Sets a SIMPL pool of `key` to `pct` percent of its capacity.
func _set_pool(m: ArenaMatch, key: String, pool: int, pct: int) -> void:
	var st := m.run.state
	var row := _row(m, key)
	var want := Pools.capacity(st, row, pool) * pct / 100
	Pools.flow(st, row, pool, want - Pools.value(st, row, pool), &"test")


## Plays AUTO turns until the two creatures are within `d` metres (or 10 turns).
func _close_to(m: ArenaMatch, d: float) -> void:
	for i in 10:
		if m.pos("p1_0").distance_to(m.pos("p2_0")) <= d or m.is_over():
			return
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0"}}), m.error)


# ---- Data and compile -------------------------------------------------------

func test_every_creature_has_an_archetype_simpl_grades_and_training() -> void:
	var t := BattleCatalog.arena().loader.templates
	var archetypes := {}
	for id: String in BattleCatalog.arena().roster():
		var v := t.values_of(id)
		assert_eq(t.kind_of(String(v.get("archetype", ""))), "archetype", "%s has an archetype" % id)
		archetypes[v["archetype"]] = true
		for k: String in ["stamina", "instinct", "morale", "prowess"]:
			assert_between(int((v.get("simpl", {}) as Dictionary).get(k, 0)), 1, 5, "%s %s grade" % [id, k])
		assert_between(int(v.get("training", 0)), 1, 5, "%s training" % id)
	assert_eq(archetypes.size(), 8, "eight archetypes in use")


func test_grades_compile_into_pools_discipline_and_abilities() -> void:
	# Glacierback: Stamina 5, Morale 5, Prowess 2. Gloomcap: Stamina 2.
	var m := _match(["glacierback"], ["gloomcap"])
	var st := m.run.state
	var r := m.run.rules
	var jt := ArenaCreatures.judgement(BattleCatalog.arena().loader.templates)
	var g := _row(m, "p1_0")
	var c := _row(m, "p2_0")
	assert_eq(Pools.capacity(st, g, BattleSquads.STAMINA), Fixed.from_int(int(jt["stamina_capacity"][4])))
	assert_eq(Pools.capacity(st, c, BattleSquads.STAMINA), Fixed.from_int(int(jt["stamina_capacity"][1])))
	assert_eq(Pools.neutral(st, g, BattleSquads.MORALE) * 100 / Pools.capacity(st, g, BattleSquads.MORALE), int(jt["morale_pct"][4]))
	assert_eq(r.sq_fire_discipline[st.squads.tmpl[g]], Fixed.from_int(int(jt["discipline_pct"][1])))
	var ids := Abilities.of_squad(st, m.run.sids["p1_0"])
	var names := []
	for aid in ids:
		names.append(String(r.ab_ids[st.abilities.ability[st.abilities.row_of(aid)]]))
	assert_eq(names, ["glacial_slam", "ice_rampart", "brace", "evolve_living_wall"], "its own abilities first, then maneuver and evolution")
	assert_eq(m.moves().ability("p1_0")["id"], "glacial_slam", "the active ability the UI shows first is its own")
	assert_eq(BattleRules.ARCHETYPES[r.sq_archetype[st.squads.tmpl[g]]], "tank", "a Bulwark floats Legend as a tank")


# ---- Determinism ------------------------------------------------------------

func test_the_preview_is_the_reading_the_turn_makes_and_replays_hash_alike() -> void:
	var m := _match(["sparkhound", "glintwing", "pyrestag"], ["squallbeak", "hoarmite", "mossbound"], "format_3v3", 11)
	for i in 6:
		if m.is_over():
			break
		var preview := {}
		for k: String in ["p1_0", "p1_1", "p1_2"]:
			if m.creature(k)["on_field"]:
				preview[k] = m.reading(k, {"type": ArenaMatch.AUTO})
		assert_true(m.play_turn({}), m.error)
		for k: String in preview:
			assert_eq(m.readings[k]["entry"], preview[k]["entry"], "turn %d %s: the preview is the order" % [m.turn, k])
	assert_gt(m.turn, 2, "a few turns were compared")
	var sc := ArenaScenario.of(m)
	sc["turns"] = m.turn
	var again := WorkshopRun.execute(WorkshopScenario.from_dict(sc), WorkshopScenario.BASE, true)
	assert_eq(again.final_hash, m.run.final_hash, "the match replays from its orders alone")


# ---- Instinct ---------------------------------------------------------------

func test_the_first_volley_error_stays_within_the_instinct_grade() -> void:
	var jt := ArenaCreatures.judgement(BattleCatalog.arena().loader.templates)
	# Coilback: Instinct 5; Pollenpod: Instinct 2.
	var seen := {}
	for s in 12:
		var m := _match(["coilback"], ["pollenpod"], "format_1v1", 100 + s)
		var a := m.reading("p1_0", {"type": ArenaMatch.AUTO})
		var b := m.reading("p2_0", {"type": ArenaMatch.AUTO})
		assert_eq(a["error_cap_pct"], int(jt["instinct_error_pct"][4]))
		assert_eq(b["error_cap_pct"], int(jt["instinct_error_pct"][1]))
		assert_lte(absi(int(a["error_pct"])), int(a["error_cap_pct"]))
		assert_lte(absi(int(b["error_pct"])), int(b["error_cap_pct"]))
		seen[b["error_pct"]] = true
	assert_gt(seen.size(), 3, "the error varies from match to match")


func test_after_its_first_volley_only_a_fraying_instinct_misjudges() -> void:
	var m := _match(["glintwing"], ["shellguard"], "format_1v1", 5)
	_close_to(m, 22.0)
	for i in 2:
		assert_true(m.play_turn({}), m.error)
	var row := _row(m, "p1_0")
	assert_true(m.run.state.squads.fired_tick[row] >= 0, "it has fired")
	_set_pool(m, "p1_0", BattleSquads.INSTINCT, 60)
	assert_eq(m.reading("p1_0", {"type": ArenaMatch.AUTO})["error_cap_pct"], 0, "a calm Instinct reads true once it has fired")
	_set_pool(m, "p1_0", BattleSquads.INSTINCT, 10)
	assert_gt(m.reading("p1_0", {"type": ArenaMatch.AUTO})["error_cap_pct"], 0, "a fraying Instinct misjudges")


# ---- Archetype intent: bands, gait, maneuvers -----------------------------

func test_a_gunboat_fights_from_its_band_and_a_skirmisher_closes() -> void:
	var m := _match(["glintwing"], ["sparkhound"], "format_1v1", 4)
	var g := m.reading("p1_0", {"type": ArenaMatch.AUTO})
	var s := m.reading("p2_0", {"type": ArenaMatch.AUTO})
	var reach := float(m.run.state.squads.reach[_row(m, "p1_0")]) / Fixed.ONE
	assert_almost_eq(float(g["optimal"]["band"][1]), reach * 0.95, 0.11, "the gunboat wants 70-95% of its reach")
	assert_true(g["entry"].has("keep"), "its order carries its judged band")
	assert_eq(g["optimal"]["run"], false, "a gunboat cruises")
	assert_eq(s["optimal"]["band"], [], "a skirmisher has no band: it closes to bite")
	assert_eq(s["optimal"]["run"], true, "a skirmisher sprints in from afar")
	assert_false(s["entry"].has("keep"))


func test_a_skirmisher_dodges_when_a_foe_can_reach_it() -> void:
	var m := _match(["sparkhound"], ["glintwing"], "format_1v1", 4)
	_close_to(m, 26.0)
	var rd := m.reading("p1_0", {"type": ArenaMatch.AUTO})
	assert_true(rd["optimal"]["maneuver"], "inside a foe's reach, the optimal call is to dodge")
	if rd["judged"]["maneuver"]:
		assert_eq(rd["maneuver"], "dodge")
		assert_true(rd["entry"]["abilities"].any(func(a: Dictionary) -> bool: return a["id"] == "dodge"))


func test_a_winded_creature_will_not_run() -> void:
	var m := _match(["sparkhound"], ["shellguard"])
	_set_pool(m, "p1_0", BattleSquads.STAMINA, 20)
	var rd := m.reading("p1_0", {"type": ArenaMatch.AUTO})
	assert_false(rd["judged"]["run"], "too winded to sprint")
	assert_false(rd["entry"].get("run", false))


# ---- Morale: obedience ------------------------------------------------------

func test_a_timid_creature_balks_and_insisting_adds_nerve() -> void:
	# Tidewisp (Warden, boldness 30) against Mossbound, whose Bloom is strong on Tide.
	var m := _match(["tidewisp"], ["mossbound"], "format_1v1", 2)
	_close_to(m, 40.0)
	var order := {"type": ArenaMatch.ATTACK, "target": "p2_0"}
	var rd := m.reading("p1_0", order)
	assert_gt(int(rd["danger"]), int(rd["nerve"]), "the order is more danger than its nerve")
	assert_eq(rd["obey"], "balks")
	assert_eq(rd["act"], ArenaMatch.FALL_BACK, "a Warden withdraws")
	assert_true(m.play_turn({"p1_0": order}), m.error)
	assert_true(Array(m.notes).any(func(n: String) -> bool: return "balks" in n), "the turn notes say so")
	var again := m.reading("p1_0", order)
	assert_eq(int(again["insist"]), 1, "the handler repeats the order")
	assert_eq(int(again["nerve"]) - int(rd["nerve"]) >= ArenaJudgement.DEFAULTS["insist_nerve"] - 10, true, "insisting adds nerve")


func test_a_berserker_presses_on_and_ignores_a_hold() -> void:
	# Squallbeak: Berserker (press), training 1.
	var m := _match(["squallbeak"], ["shellguard"], "format_1v1", 6)
	_set_pool(m, "p1_0", BattleSquads.MORALE, 5)
	var rd := m.reading("p1_0", {"type": ArenaMatch.ATTACK, "target": "p2_0"})
	assert_ne(rd["obey"], "balks", "a berserker never balks")
	_close_to(m, 6.0)
	var held := m.reading("p1_0", {"type": ArenaMatch.HOLD})
	assert_eq(held["obey"], "wilful", "told to hold with a foe in reach, it goes for it")
	assert_eq(held["act"], ArenaMatch.ATTACK)


func test_a_drilled_creature_in_good_heart_goes_above_and_beyond() -> void:
	# Hoarmite: training 5.
	var m := _match(["hoarmite"], ["pollenpod"], "format_1v1", 8)
	_set_pool(m, "p1_0", BattleSquads.MORALE, 80)
	var rd := m.reading("p1_0", {"type": ArenaMatch.AUTO})
	assert_eq(rd["obey"], "beyond")
	assert_eq(rd["error_pct"], 0, "it reads the field as it is")
	assert_eq(rd["judged"]["band"], rd["optimal"]["band"])
	_set_pool(m, "p1_0", BattleSquads.MORALE, 40)
	assert_ne(m.reading("p1_0", {"type": ArenaMatch.AUTO})["obey"], "beyond", "not in poor heart")


# ---- Prowess: precision -----------------------------------------------------

func test_a_sloppy_creature_sometimes_picks_a_worse_target_and_a_precise_one_never() -> void:
	var worse := 0
	for s in 10:
		var m := _match(["pollenpod", "coilback", "glintwing"], ["sparkhound", "shoalclaw", "pyrestag"], "format_3v3", 40 + s)
		_set_pool(m, "p1_0", BattleSquads.PROWESS, 10)
		_set_pool(m, "p1_2", BattleSquads.PROWESS, 100)
		# In good heart, so neither balks before it picks.
		_set_pool(m, "p1_0", BattleSquads.MORALE, 100)
		_set_pool(m, "p1_2", BattleSquads.MORALE, 100)
		var sloppy := m.reading("p1_0", {"type": ArenaMatch.AUTO})
		var sharp := m.reading("p1_2", {"type": ArenaMatch.AUTO})
		assert_eq(sharp["picked_rank"], 0, "a precise creature takes the best target")
		worse += 1 if int(sloppy["picked_rank"]) > 0 else 0
		assert_lt(int(sloppy["precision_pm"]), int(sharp["precision_pm"]))
	assert_gt(worse, 0, "a sloppy one sometimes goes for a worse target")


# ---- Legend: evolution ------------------------------------------------------

func test_a_surging_legend_evolves_the_creature_once() -> void:
	var m := _match(["rimefang"], ["shellguard"])
	_set_pool(m, "p1_0", BattleSquads.LEGEND, 95)
	var rd := m.reading("p1_0", {"type": ArenaMatch.AUTO})
	assert_eq(rd["evolution"], "evolve_blur")
	assert_true(m.play_turn({}), m.error)
	assert_true(Array(m.notes).any(func(n: String) -> bool: return "evolves" in n), ", ".join(m.notes))
	_set_pool(m, "p1_0", BattleSquads.LEGEND, 95)
	assert_eq(m.reading("p1_0", {"type": ArenaMatch.AUTO})["evolution"], "", "one evolution a battle")


## The judgement knobs are data (sw-4upn.8): the package's judgement template
## carries each one at today's value, so War Data shows it and an edit moves it.
func test_judgement_knobs_are_package_data() -> void:
	var jt := ArenaCreatures.judgement(BattleCatalog.arena().loader.templates)
	for k: String in ArenaJudgement.DEFAULTS:
		assert_true(jt.has(k), "%s is in the judgement template" % k)
		assert_eq(float(jt.get(k, -1)), float(ArenaJudgement.DEFAULTS[k]), "%s is today's value" % k)
	assert_eq(ArenaJudgement.int_knob("wilful_training"), 2, "int_knob reads the package's value")
