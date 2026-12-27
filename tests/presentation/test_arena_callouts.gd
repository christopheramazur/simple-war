extends GutTest
## Callouts in the battle view (sw-iqz6.12): an arena playback drawn with
## callouts on puts the moment's words at the creatures; none with callouts
## off (the war room) or at density "off"; none for a squad not drawn.


func _match() -> ArenaMatch:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["glintwing"]), PackedStringArray(["sparkhound"]), 3)
	assert_true(m.start(), m.error)
	for i in 3:
		m.play_turn({})
	return m


func _view(on: bool, density: String) -> ContextView:
	var v := ContextView.new()
	v.size = Vector2(800, 500)
	v.callouts_on = on
	v.callout_density = density
	add_child_autofree(v)
	return v


## Draws `rec` at the frame just after its first callout; returns the callout
## texts the view said.
func _said(v: ContextView, m: ArenaMatch, rec: Dictionary) -> Array:
	var c: Array = PlaybackTell.build(rec, {})["callouts"]
	if c.is_empty():
		return []
	var n := (rec["frames"] as Array).size()
	v.show_playback(rec, (float(c[0]["frame"]) + 1.0) / maxf(n - 1, 1.0), BattleSession.observe_state(m.state(), ArenaMatch.HUMAN), -1, [])
	v.queue_redraw()
	await wait_process_frames(2)
	return v.labels.said.filter(func(s: Dictionary) -> bool: return str(s.get("key", "")).begins_with("callout:"))


func test_callouts_show_in_the_arena_view() -> void:
	var m := _match()
	var rec := m.run.playback(Perspective.omniscient())
	assert_false(PlaybackTell.build(rec, {})["callouts"].is_empty(), "three turns say something")
	var said: Array = await _said(_view(true, "all"), m, rec)
	assert_gt(said.size(), 0, "the moment's callout is drawn")


func test_no_callouts_when_off() -> void:
	var m := _match()
	var rec := m.run.playback(Perspective.omniscient())
	assert_eq((await _said(_view(false, "all"), m, rec)).size(), 0, "the war room draws none")
	assert_eq((await _said(_view(true, "off"), m, rec)).size(), 0, "density off draws none")


func test_no_callout_for_a_squad_not_seen() -> void:
	var m := _match()
	var rec := m.run.playback(Perspective.omniscient()).duplicate()
	rec["facts"] = [[1, &"squad_destroyed", {"squad": 99, "player": 2}]]
	rec["marks"] = []
	assert_eq((await _said(_view(true, "all"), m, rec)).size(), 0, "a squad not drawn gets no callout")
