extends GutTest
## sw-abcf: a fresh demo session's clock answers for the no-player id 0 without
## indexing its player tables. The all-seeing view is Perspective.omniscient(),
## and fog still applies to it during Planning (OverworldSessionQueries.may_view).
##
## observe(0) itself is not called here: Perspective.of refuses 0 with a
## push_error by design ("0 is refused, not all-seeing", perspective.gd), and
## hx's gut gate fails on any engine ERROR line, even one GUT asserted.


func test_clock_has_no_limit_or_reserve_for_player_zero() -> void:
	var s := MatchDriver.demo_session()
	assert_eq(s.clock.remaining_ms(0), -1, "player 0 is no clock player: no limit")
	assert_eq(s.clock.reserve_ms(0), 0, "player 0 holds no reserve")
	assert_true(s.clock.remaining_ms(1) >= 0, "a real player keeps its limit")


func test_all_seeing_view_on_fresh_demo_session_is_quiet() -> void:
	var s := MatchDriver.demo_session()
	var d: Dictionary = s.observe(Perspective.omniscient())
	# Fog: nothing is revealed during Planning, so the view is refused. If a
	# session shows it, its clock field must be 0 (no clock of its own).
	assert_true(d.is_empty() or d["remaining_ms"] == 0, "the all-seeing view has no clock of its own")
