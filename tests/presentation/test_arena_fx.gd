extends GutTest
## Simulated projectiles and abilities in playback (sw-l1su.67): BattleFx
## draws flights on their real ticks (bolts, lobs with a landing marker,
## strikes), area bursts, and ability uses; an arena turn's playback carries
## them.


func _rec() -> Dictionary:
	var frames := []
	for i in 12:
		frames.append({10: {"player": 1, "ids": [1], "units": [Vector2(10, 10)], "tmpls": [""]},
			20: {"player": 2, "ids": [2], "units": [Vector2(30, 10)], "tmpls": [""]}})
	return {"frames": frames, "hits": [], "volleys": [[3, 1, 2, false]],
		"flights": [[1, 4, 1, Vector2(10, 10), Vector2(30, 10), 2, false, 0.0],
			[2, 8, 1, Vector2(10, 10), Vector2(30, 11), -1, true, 2.0],
			[5, 5, 1, Vector2(28, 10), Vector2(30, 10), 2, false, 0.0]],
		"abilities": [[6, 10, "boulder_toss", -1, Vector2(30, 10), 3.0, "enemies"], [7, 10, "cheer", 10, null, 0.0, "allies"]]}


func test_flights_replace_the_drawn_volleys_and_fly_on_their_ticks() -> void:
	var fx := BattleFx.from_playback(_rec())
	assert_eq(fx.shots.size(), 3, "the three flights, not the volley")
	var at2 := fx.projectiles(2.5)
	assert_eq(at2.size(), 2, "the bolt and the lob are in the air")
	var bolt: Dictionary = at2.filter(func(p: Dictionary) -> bool: return p["kind"] == "bolt")[0]
	assert_almost_eq((bolt["at"] as Vector2).x, 10.0 + 20.0 * 2.5 / 4.0, 0.01, "it leaves as its first tick begins (frame 0) and ends on frame 4")
	var lob: Dictionary = at2.filter(func(p: Dictionary) -> bool: return p["kind"] == "lob")[0]
	assert_gt(float(lob["height"]), 0.0, "a lob is up in the air")
	assert_true(fx.projectiles(4.0).filter(func(p: Dictionary) -> bool: return p["kind"] == "bolt").is_empty(), "the bolt landed")


func test_lobs_mark_where_they_land_and_bursts_ring_out() -> void:
	var fx := BattleFx.from_playback(_rec())
	var l := fx.landings(5.0)
	assert_eq(l.size(), 1)
	assert_eq(l[0]["at"], Vector2(30, 11))
	assert_eq(l[0]["radius"], 2.0)
	assert_almost_eq(float(l[0]["progress"]), 4.0 / 7.0, 0.01)
	assert_true(fx.landings(8.0).is_empty(), "landed")
	var b := fx.bursts(8.5).filter(func(x: Dictionary) -> bool: return x["affects"] == "enemies" and x["at"] == Vector2(30, 11))
	assert_eq(b.size(), 1, "the lob's burst where it landed")
	assert_eq(b[0]["radius"], 2.0)
	assert_eq(fx.bursts(6.5).size(), 1, "the ability's point burst")
	assert_eq(fx.bursts(6.5)[0]["affects"], "enemies")


func test_strikes_and_ability_marks() -> void:
	var fx := BattleFx.from_playback(_rec())
	assert_eq(fx.strikes(5.5).size(), 1, "an instant hit shows as a strike")
	assert_true(fx.strikes(5.5)[0]["hit"])
	var marks := fx.ability_marks(7.5)
	assert_eq(marks.size(), 1, "a self ability")
	assert_null(marks[0]["to"])
	assert_true(marks[0]["ally"])


func test_an_arena_playback_carries_flights() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["glintwing"]), PackedStringArray(["sparkhound"]), 3)
	assert_true(m.start(), m.error)
	for i in 8:
		m.play_turn({})
	var rec := m.run.playback(Perspective.omniscient())
	assert_false((rec["flights"] as Array).is_empty(), "the turns' flights are in the playback")
	assert_true(rec.has("abilities"))


## Every shot in the air is drawn from the same record, whichever way it was
## recorded: a flight without a key the drawing asks for was once not drawn.
func test_flights_in_the_air_are_drawn() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["glintwing"]), PackedStringArray(["sparkhound"]), 3)
	assert_true(m.start(), m.error)
	var v := ContextView.new()
	v.size = Vector2(800, 500)
	add_child_autofree(v)
	var drawn := 0
	for i in 8:
		m.play_turn({})
		var rec := m.run.playback(Perspective.omniscient())
		var fx := BattleFx.from_playback(rec)
		var n := (rec["frames"] as Array).size()
		for f in n:
			if fx.projectiles(f + 0.5).is_empty() or drawn >= 3:
				continue
			drawn += 1
			v.show_playback(rec, (f + 0.5) / maxf(n - 1, 1.0), BattleSession.observe_state(m.state(), ArenaMatch.HUMAN), -1, [])
			await wait_process_frames(2)
	assert_gt(drawn, 0, "something flies")
	var keys := {}
	assert_true(BattleFx.from_playback({"frames": _rec()["frames"], "hits": [], "volleys": [[3, 1, 2, false]]}).shots.is_empty(),
		"without a recorded flight nothing is drawn")
	for p: Dictionary in BattleFx.from_playback(_rec()).projectiles(2.5):
		for k: String in ["at", "tail", "alpha", "player", "hit", "covered"]:
			assert_true(p.has(k), "a projectile says '%s'" % k)
		keys[p["kind"]] = true
	assert_eq(keys.size(), 2, "bolts and lobs: %s" % [keys])
