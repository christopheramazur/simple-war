extends GutTest
## What every battle view draws beyond the squads (sw-l1su.94, .96): what
## lasts (fields, buffs, debuffs, runtime terrain) comes with the
## observation and with each recorded playback frame, fogged like squads,
## and ContextView lays it out; the war room's intent ghosts and the arena's
## forecast share one format and one drawing path (ForecastMarks).


## A 1v1 arena match whose own creature has raised Storm Sentinel (a field).
func _match_with_field() -> ArenaMatch:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["coilback"]), PackedStringArray(["shellguard"]), 4)
	assert_true(m.start(), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"id": "storm_sentinel", "target": ""}}}), m.error)
	return m


func _field_count(rules: BattleRules, sample: PackedInt64Array) -> int:
	var n := 0
	for e: Dictionary in BattleOngoing.effects(rules, sample):
		if e["kind"] == "field":
			n += 1
	return n


func test_the_observation_carries_what_lasts_on_squads_it_sees() -> void:
	var m := _match_with_field()
	var st := m.state()
	var mine := BattleSession.observe_state(st, ArenaMatch.HUMAN)
	assert_gt(_field_count(st.rules, mine["ongoing"]), 0, "its holder sees its own field")
	assert_true(mine.has("ground"), "runtime terrain comes too")
	# A side that does not see the holder gets none of its effects.
	var holder := int(m.run.sids["p1_0"])
	var hidden := BattleOngoing.filter_effects(BattleOngoing.sample_effects(st), {})
	assert_eq(hidden.size(), 1, "only the tick is left when no holder is seen")
	var kept := BattleOngoing.filter_effects(BattleOngoing.sample_effects(st), {holder: true})
	assert_eq(_field_count(st.rules, kept), _field_count(st.rules, mine["ongoing"]))


func test_a_war_room_turn_records_what_lasts_per_frame() -> void:
	var m := _match_with_field()
	var f := m.run.fork()
	var rec := OverworldSession.record_turn(BattleSim.new(), f.state)
	assert_eq((rec["ongoing"] as Array).size(), (rec["frames"] as Array).size(), "one sample a frame")
	assert_eq((rec["ground"] as Array).size(), (rec["frames"] as Array).size())
	var entry := BattleProjection.entry(rec, ArenaMatch.HUMAN)
	assert_gt(_field_count(f.state.rules, entry["ongoing"][0]), 0, "the field shows in the player's playback")


func test_the_view_lays_out_fields_from_the_observation() -> void:
	var m := _match_with_field()
	var v := ContextView.new()
	v.size = Vector2(800, 500)
	add_child_autofree(v)
	v.show_battle(BattleSession.observe_state(m.state(), ArenaMatch.HUMAN), {"terrain": m.state().rules})
	var items := v.ongoing_items()
	var field := {}
	for e: Dictionary in items["effects"]:
		if e["kind"] == "field":
			field = e
	assert_false(field.is_empty(), "the view has the field: %s" % [items])
	assert_almost_eq(float(field["radius"]), 22.0, 0.01, "at its reach")
	assert_almost_eq((field["at"] as Vector2).distance_to(m.pos("p1_0")), 0.0, 1.0, "round its holder")


func test_ghosts_become_forecast_paths() -> void:
	var g := {7: PackedInt64Array([10 * Fixed.ONE, 5 * Fixed.ONE, 12 * Fixed.ONE, 6 * Fixed.ONE])}
	var paths := ForecastMarks.from_ghosts(g, {7: Vector2(8, 5), 9: Vector2(1, 1)})
	assert_eq(paths.size(), 1)
	var pts: PackedVector2Array = paths[0]["pts"]
	assert_eq(pts, PackedVector2Array([Vector2(8, 5), Vector2(10, 5), Vector2(12, 6)]), "from where it stands, in metres")
	assert_true(paths[0]["mine"])
	assert_false(paths[0]["predicted"])
	assert_true(ForecastMarks.from_ghosts(g, {}).is_empty(), "a squad not drawn has no ghost")


func test_the_arena_forecast_goes_to_the_battle_view() -> void:
	var a: CreatureArena = load("res://src/presentation/arena/creature_arena.tscn").instantiate()
	add_child_autofree(a)
	a.set_format("format_1v1")
	a.recruit("glintwing")
	assert_true(a.start_battle())
	await wait_process_frames(2)
	var fc := a.battle._view.forecast_marks()
	assert_false((fc.get("paths", []) as Array).is_empty(), "the view holds the forecast paths")
	var guessed := 0
	for p: Dictionary in fc["paths"]:
		assert_true(p.has("squad"), "each path names its squad, so fog can hide it")
		if p["predicted"]:
			guessed += 1
			assert_false(p["mine"], "only the opponent's plan is a guess")
	assert_gt(guessed, 0, "the opponent's ghost is marked as a guess (sw-l1su.82)")


## Landings and recalls (sw-l1su.38): a squad that comes onto the field and one
## that leaves alive are marked, but only where it cannot be fog.
func test_landings_and_recalls_are_marked_where_fog_cannot_explain_them() -> void:
	var sq := func(p: int, uid: int, at: Vector2, own: bool) -> Dictionary:
		var d := {"player": p, "ids": [uid], "units": [at], "tmpls": [""], "facing": 0}
		if own:
			d["holds"] = [0]
		return d
	var frames := [
		{1: sq.call(1, 10, Vector2(5, 5), true), 2: sq.call(2, 20, Vector2(30, 5), false)},
		{1: sq.call(1, 10, Vector2(5, 5), true), 3: sq.call(1, 30, Vector2(8, 9), true), 4: sq.call(2, 40, Vector2(40, 5), false)},
		{3: sq.call(1, 30, Vector2(8, 9), true), 4: sq.call(2, 40, Vector2(40, 5), false)}]
	var fx := BattleFx.from_playback({"frames": frames})
	assert_eq(fx.arrivals.size(), 1, "only the own squad landing; the foe may have walked into sight")
	assert_eq(int(fx.arrivals[0]["squad"]), 3)
	assert_eq(fx.departures.size(), 1, "the own squad recalled alive; the foe may have walked out of sight")
	assert_eq(int(fx.departures[0]["squad"]), 1)
	assert_eq(String(fx.comings(1.5)[0]["kind"]), "lands")
	var seen := BattleFx.from_playback({"frames": frames, "all_seeing": true})
	assert_eq(seen.arrivals.size(), 2, "an all-seeing record shows every landing")
	assert_eq(seen.departures.size(), 2)


## Event marks (sw-l1su.108, .113, .114, .116): drawn kinds only, fogged by
## the squads they name; a flying ability marks where it lands, not its use.
func test_event_marks_are_kept_fogged_and_timed() -> void:
	assert_true(BattleOngoing.mark_of(3, &"squad_fired", {}).is_empty(), "not a drawn kind")
	var m := BattleOngoing.mark_of(3, &"sidestep", {"squad": 5, "dx": Fixed.ONE, "dy": 0})
	assert_eq(m[0], 3)
	assert_true(BattleOngoing.mark_seen(m, {5: true}))
	assert_false(BattleOngoing.mark_seen(m, {6: true}), "a squad not seen hides its mark")
	var frames := [{5: {"player": 1, "ids": [50], "units": [Vector2(4, 4)], "tmpls": [""]}},
		{5: {"player": 1, "ids": [50], "units": [Vector2(5, 4)], "tmpls": [""]}}]
	var fx := BattleFx.from_playback({"frames": frames, "marks": [m],
		"abilities": [[1, 5, "gust", -1, Vector2(9, 9), 3.0, "enemies", true], [1, 5, "puff", -1, Vector2(2, 2), 3.0, "enemies", false]]})
	var shown := fx.marks_at(3.5)
	assert_eq(shown.size(), 1)
	assert_eq(StringName(shown[0]["type"]), &"sidestep")
	assert_true(fx.marks_at(2.0).is_empty(), "not before it happened")
	var bursts := fx.bursts(1.5)
	assert_eq(bursts.size(), 1, "only the ability that does not fly bursts when used")
	assert_eq(bursts[0]["at"], Vector2(2, 2))


func test_battle_lines_tell_the_new_events() -> void:
	var names := {5: "Glintwing", 6: "Cragbulk", "gust": "Gust Lance"}
	assert_eq(EventText.battle_line({"type": &"sidestep", "data": {"squad": 5}}, names), "Glintwing sidestepped.")
	assert_eq(EventText.battle_line({"type": &"ability_hit", "data": {"squad": 5, "ability": "gust", "target": 6}}, names),
		"Glintwing's Gust Lance reached Cragbulk.")
	assert_eq(EventText.battle_line({"type": &"target_lost", "data": {"squad": 6, "target": 5}}, names),
		"Cragbulk lost its target: Glintwing was recalled.")
	assert_string_contains(EventText.battle_line({"type": &"pushed", "data": {"squad": 6, "by": 5, "dx": 2 * Fixed.ONE, "dy": 0}}, names), "2.0 m")
	assert_string_contains(EventText.battle_line({"type": &"trigger", "data": {"squad": 5, "if": "foe_winds_up", "then": "dodge"}}, names),
		"foe winds up, so dodge")


func test_wind_ups_melee_and_switch_ins_are_laid_out() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["cindermole"]), PackedStringArray(["mossbound"]), 4)
	assert_true(m.start(), m.error)
	var rules := m.state().rules
	var a := int(m.run.sids["p1_0"])
	var b := int(m.run.sids["p2_0"])
	var samples := {
		"readying": PackedInt64Array([10, a, 0, 5, 15, -1, 0, 0]),
		"melee": PackedInt64Array([10, a, b]),
		"arriving": PackedInt64Array([10, b, 2, 20 * Fixed.ONE, 8 * Fixed.ONE, 16]),
	}
	var squads := [{"id": a, "player": 1, "c": Vector2(3, 3)}, {"id": b, "player": 2, "c": Vector2(4, 3)}]
	var out := OngoingMarks.layout(rules, samples, squads, {}, {}, func(_f: String) -> Color: return Color.WHITE)
	assert_almost_eq(float(out["readying"][0]["share"]), 0.5, 0.001, "half the wind-up done")
	assert_eq(String(out["readying"][0]["ability"]), String(rules.ab_ids[0]))
	assert_eq(out["melee"][0]["to"], Vector2(4, 3), "the link reaches the foe it is locked with")
	assert_eq(out["arriving"][0]["at"], Vector2(20, 8), "where the switch-in will land")
	assert_eq(BattleOngoing.filter_arriving(samples["arriving"], Perspective.of_player(1)).size(), 1, "an opponent's landing point is not shown before it enters")
	var c := m.creature("p1_0")
	assert_true(c.has("locked") and c.has("contact"), "the API says whether a creature is held in melee")


## Status icons and the weather overlay (sw-l1su.39): a status bundle is
## flagged for an icon; a weather's bundle is not drawn per squad but once as
## the overlay, named with its turns left.
func test_statuses_get_icons_and_weather_is_one_overlay() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["cindermole"]), PackedStringArray(["mossbound"]), 4)
	assert_true(m.start(), m.error)
	var rules := m.state().rules
	var burn := rules.fx.index_of("status_burn")
	if burn >= 0:
		assert_true(BattleOngoing.describe(rules, burn)["status"], "burn is a status")
	var rain := rules.weather_ids.find("rain")
	if rain < 0:
		pass_test("no rain in this ruleset")
		return
	assert_eq(String(BattleOngoing.describe(rules, int(rules.weather_bundle[rain]))["kind"]), "", "a weather's bundle is no ring")
	var w := BattleOngoing.weather(rules, PackedInt64Array([0, rain, 3, 2]))
	assert_eq(String(w["id"]), "rain")
	assert_eq(int(w["turns_left"]), 2)
	assert_true(BattleOngoing.weather(rules, PackedInt64Array([0, -1, -1, 2])).is_empty(), "no weather, no overlay")
	assert_eq(OngoingMarks.STATUS_ICONS["status_burn"][1], "BRN", "a tag, not colour alone")
