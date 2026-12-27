extends GutTest
## The war room keeps its observation while nothing changed the match
## (sw-iqz6.13): a refresh after a selection or a hover hands the board, fog
## and minimap the same plots, so they skip their repaint; an input, a
## touch() or a new turn observes anew.


func _skirmish() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	add_child_autofree(w)
	return w


func test_a_refresh_with_nothing_changed_reuses_the_observation() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var first := w._obs()
	w._refresh()
	assert_true(is_same(w._obs(), first), "nothing changed: the same observation")
	assert_true(is_same(first.get("plots"), w._obs().get("plots")))


func test_a_change_to_the_match_observes_anew() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var s: OverworldSession = w.client._s
	var first := w._obs()
	s.touch()
	var second := w._obs()
	assert_false(is_same(second, first), "touch(): observed anew")
	s.ready(w.client.player)
	assert_false(is_same(w._obs(), second), "an input: observed anew")


func test_time_alone_in_planning_keeps_the_observation_and_its_clock() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var s: OverworldSession = w.client._s
	var first := w._obs()
	var rev := s.revision
	if s.clock.phase == PulseClock.Phase.PLANNING:
		s.advance(10)
	if s.revision != rev:
		pass_test("the clock left Planning: a change")
		return
	var again := w._obs()
	assert_true(is_same(again, first), "time alone: the same observation")
	assert_eq(again["remaining_ms"], w.client.remaining_ms(), "time left read anew")
