extends GutTest
## Creature Arena area shapes and target sets (sw-l1su.15; arena 02 §2.3, §7
## W-A1 to W-A3 and the boundaries). Pure geometry: no battle, no floats.
## The circle path is Abilities._burst's, untouched; test_abilities covers it.

const ONE := Fixed.ONE


## Fixed value of a decimal literal, exact for the tenths used here.
func _f(x: float) -> int:
	return roundi(x * ONE)


# --- W-A1 line -----------------------------------------------------------

func test_line_golden_w_a1() -> void:
	# User at (0, 0), aim +x, a 6 by 1 line.
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.line_hit(0, 0, ONE, 0, _f(6), _f(1), _f(px), _f(py))
	assert_true(hit.call(2, 0), "W-A1: (2, 0) is inside")
	assert_true(hit.call(5, 0), "W-A1: (5, 0) is inside")
	assert_false(hit.call(2, 1.2), "W-A1: (2, 1.2) is outside the width")
	assert_false(hit.call(7, 0), "W-A1: (7, 0) is past the length")
	assert_false(hit.call(0, 0.3), "W-A1: (0, 0.3) has zero projection, not ahead")


func test_line_limits_are_inclusive_on_length_and_half_width() -> void:
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.line_hit(0, 0, ONE, 0, _f(6), _f(1), _f(px), _f(py))
	assert_true(hit.call(6, 0), "length limit is inclusive")
	assert_true(hit.call(2, 0.5), "half-width limit is inclusive")
	assert_true(hit.call(2, -0.5), "half-width limit is inclusive on the other side")
	assert_false(hit.call(2, 0.5 + 1.0 / 65536.0 * 4), "a hair past half-width is out")
	assert_false(hit.call(6.01, 0), "a hair past the length is out")


func test_line_is_sign_symmetric() -> void:
	for p in [Vector2(2, 0.4), Vector2(4.5, 0.3), Vector2(1, 0.5)]:
		var a := ArenaShapes.line_hit(0, 0, ONE, 0, _f(6), _f(1), _f(p.x), _f(p.y))
		var b := ArenaShapes.line_hit(0, 0, ONE, 0, _f(6), _f(1), _f(p.x), _f(-p.y))
		assert_eq(a, b, "line hit is symmetric about the centreline at %s" % p)


func test_line_aim_length_does_not_matter() -> void:
	# A non-unit aim names the same direction, so the same creatures are hit.
	var unit := ArenaShapes.line_hit(0, 0, ONE, 0, _f(6), _f(1), _f(5), 0)
	var long := ArenaShapes.line_hit(0, 0, _f(20), 0, _f(6), _f(1), _f(5), 0)
	assert_eq(unit, long, "scaled aim keeps the hit")
	assert_true(long, "(5, 0) inside for a 20-long aim too")
	assert_false(ArenaShapes.line_hit(0, 0, _f(20), 0, _f(6), _f(1), _f(7), 0), "(7, 0) still past length")
	assert_false(ArenaShapes.line_hit(0, 0, _f(20), 0, _f(6), _f(1), _f(2), _f(1.2)), "(2, 1.2) still out of width")


func test_line_diagonal_aim() -> void:
	# Aim (1, 1). (3, 3) lies on the centreline. (3, -3) is 6 / sqrt(2) off it.
	assert_true(ArenaShapes.line_hit(0, 0, ONE, ONE, _f(6), _f(1), _f(3), _f(3)), "on the diagonal centreline")
	assert_false(ArenaShapes.line_hit(0, 0, ONE, ONE, _f(6), _f(1), _f(3), _f(-3)), "perpendicular, out of width")
	assert_false(ArenaShapes.line_hit(0, 0, ONE, ONE, _f(6), _f(1), _f(5), _f(5)), "(5, 5) is 7.07 along, past length 6")


func test_line_moves_with_user() -> void:
	# The line is measured from the user, not from the board.
	assert_true(ArenaShapes.line_hit(_f(10), _f(10), ONE, 0, _f(6), _f(1), _f(12), _f(10)))
	assert_false(ArenaShapes.line_hit(_f(10), _f(10), ONE, 0, _f(6), _f(1), _f(2), 0))


func test_zero_aim_hits_nothing_for_line_and_cone() -> void:
	assert_false(ArenaShapes.line_hit(0, 0, 0, 0, _f(6), _f(1), _f(2), 0))
	assert_false(ArenaShapes.cone_hit(0, 0, 0, 0, _f(5), 500, _f(2), 0))


# --- W-A2 cone -----------------------------------------------------------

func test_cone_golden_w_a2() -> void:
	# 90-degree cone (cos2 500), radius 5, aim +x.
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.cone_hit(0, 0, ONE, 0, _f(5), 500, _f(px), _f(py))
	assert_true(hit.call(3, 3), "W-A2: (3, 3) is on the exact 45-degree edge")
	assert_true(hit.call(2, 0), "W-A2: (2, 0) is inside")
	assert_false(hit.call(3, 3.1), "W-A2: (3, 3.1) is just outside")
	assert_false(hit.call(-2, 0), "W-A2: (-2, 0) is behind")


func test_cone_radius_limit_is_inclusive() -> void:
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.cone_hit(0, 0, ONE, 0, _f(5), 500, _f(px), _f(py))
	assert_true(hit.call(5, 0), "exactly radius 5 is in")
	assert_false(hit.call(5.01, 0), "past radius is out")


func test_cone_60_degree_edge() -> void:
	# cos2 750: the edge is at 30 degrees. (1.7, 1) is at 30.5 degrees (out);
	# (1.8, 1) is at 29.1 degrees (in).
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.cone_hit(0, 0, ONE, 0, _f(5), 750, _f(px), _f(py))
	assert_false(hit.call(1.7, 1), "30.5 degrees is outside a 60-degree cone")
	assert_true(hit.call(1.8, 1), "29.1 degrees is inside a 60-degree cone")


func test_cone_40_degree_edge() -> void:
	# cos2 883: (1, 0.4) is at 21.8 degrees (out); (1, 0.3) is at 16.7 degrees (in).
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.cone_hit(0, 0, ONE, 0, _f(5), 883, _f(px), _f(py))
	assert_false(hit.call(1, 0.4), "21.8 degrees is outside a 40-degree cone")
	assert_true(hit.call(1, 0.3), "16.7 degrees is inside a 40-degree cone")


func test_cone_follows_the_aim() -> void:
	# Aim +y: the same offsets, turned a quarter turn.
	assert_true(ArenaShapes.cone_hit(0, 0, 0, ONE, _f(5), 500, 0, _f(3)), "straight ahead on +y")
	assert_false(ArenaShapes.cone_hit(0, 0, 0, ONE, _f(5), 500, _f(3), 0), "to the side is 90 degrees off")
	assert_true(ArenaShapes.cone_hit(0, 0, 0, ONE, _f(5), 500, _f(-2), _f(2)), "45 degrees off, on the edge")


func test_cone_is_sign_symmetric_about_the_aim() -> void:
	var a := ArenaShapes.cone_hit(0, 0, ONE, 0, _f(5), 500, _f(3), _f(3))
	var b := ArenaShapes.cone_hit(0, 0, ONE, 0, _f(5), 500, _f(3), _f(-3))
	assert_eq(a, b, "the edge is symmetric")


# --- W-A3 ring -----------------------------------------------------------

func test_ring_golden_w_a3() -> void:
	# Ring 2 to 4 around the aim point (0, 0).
	var hit := func(px: float, py: float) -> bool:
		return ArenaShapes.ring_hit(0, 0, _f(2), _f(4), _f(px), _f(py))
	assert_false(hit.call(0, 0), "W-A3: the centre is inside the inner limit")
	assert_false(hit.call(2, 0), "W-A3: exactly 2 is out (inner limit exclusive)")
	assert_true(hit.call(3, 0), "W-A3: 3 is in")
	assert_true(hit.call(4, 0), "W-A3: exactly 4 is in (outer limit inclusive)")
	assert_false(hit.call(4.01, 0), "W-A3: past 4 is out")


func test_ring_is_measured_from_the_aim_point() -> void:
	# Aim point (10, 10): (13, 14) is 5 away (out); (12, 12) is 2.83 away (in).
	assert_false(ArenaShapes.ring_hit(_f(10), _f(10), _f(2), _f(4), _f(13), _f(14)))
	assert_true(ArenaShapes.ring_hit(_f(10), _f(10), _f(2), _f(4), _f(12), _f(12)))


func test_ring_with_zero_inner_is_a_disc_without_the_centre() -> void:
	assert_false(ArenaShapes.ring_hit(0, 0, 0, _f(3), 0, 0), "inner 0 excludes the exact centre")
	assert_true(ArenaShapes.ring_hit(0, 0, 0, _f(3), _f(0.5), 0))


# --- circle (the burst's own test) ---------------------------------------

func test_circle_matches_the_burst_distance_test() -> void:
	assert_true(ArenaShapes.circle_hit(0, 0, _f(3), _f(3), 0), "exactly radius 3 is in")
	assert_false(ArenaShapes.circle_hit(0, 0, _f(3), _f(3.01), 0), "past radius is out")
	assert_eq(ArenaShapes.circle_hit(0, 0, _f(3), _f(2), _f(2)), Fixed.distance(0, 0, _f(2), _f(2)) <= _f(3))


# --- range and target sets -----------------------------------------------

func test_in_range_limits_and_unlimited() -> void:
	assert_true(ArenaShapes.in_range(0, 0, _f(5), _f(3), _f(4)), "distance 5 is inside an inclusive reach of 5")
	assert_false(ArenaShapes.in_range(0, 0, _f(5), _f(3), _f(4.01)), "past reach is out")
	assert_true(ArenaShapes.in_range(0, 0, -1, _f(90), _f(90)), "negative reach is the whole board")


func test_aim_touches_table() -> void:
	# [aim, is_user, same_side, expected]
	var cases := [
		[&"self", true, true, true],
		[&"self", false, true, false],
		[&"ally", false, true, true],
		[&"ally", true, true, false],
		[&"ally", false, false, false],
		[&"enemy", false, false, true],
		[&"enemy", false, true, false],
		[&"all_allies", true, true, true],
		[&"all_allies", false, true, true],
		[&"all_allies", false, false, false],
		[&"all_enemies", false, false, true],
		[&"all_enemies", false, true, false],
		[&"point", false, false, true],
		[&"unknown", false, true, false],
	]
	for c in cases:
		assert_eq(ArenaShapes.aim_touches(c[0], c[1], c[2]), c[3], "aim %s user=%s same=%s" % [c[0], c[1], c[2]])


func test_affects_touches_table() -> void:
	var cases := [
		[&"both", false, false, true],
		[&"allies", false, true, true],
		[&"allies", false, false, false],
		[&"enemies", false, false, true],
		[&"enemies", false, true, false],
		[&"self", true, true, true],
		[&"self", false, true, false],
		[&"terrain", false, false, false],
	]
	for c in cases:
		assert_eq(ArenaShapes.affects_touches(c[0], c[1], c[2]), c[3], "affects %s user=%s same=%s" % [c[0], c[1], c[2]])


func test_all_allies_touches_the_user_but_ally_does_not() -> void:
	# 02 §2.3: all_allies touches every creature on that side, the user included.
	assert_true(ArenaShapes.aim_touches(&"all_allies", true, true))
	assert_false(ArenaShapes.aim_touches(&"ally", true, true))
