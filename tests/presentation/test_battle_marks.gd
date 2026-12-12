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
	var entry := OverworldSession.playback_entry(rec, ArenaMatch.HUMAN)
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
	assert_almost_eq((field["at"] as Vector2).distance_to(m._pos("p1_0")), 0.0, 1.0, "round its holder")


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
	var fc := a._view.forecast_marks()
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
