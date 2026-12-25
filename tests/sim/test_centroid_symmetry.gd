extends GutTest
## Point symmetry of squad centroids (sw-d5za, found by sw-763l). duel_crossroads
## is a half-turn image about the map centre; the two seats' squads are mirrored
## at deployment, so every mirrored pair's centroids must sum to exactly twice
## the centre. Fixed.round_div breaks ties away from zero, which is not
## mirror-neutral, so Centroids rounds ties away from the map centre instead.

const ONE := Fixed.ONE


## The identity a tie rule must keep: rounding a reflected sum gives the
## reflection of the rounded sum, for ties and non-ties alike.
func test_mid_round_commutes_with_point_reflection() -> void:
	var mid := 3276800  # 50 m in raw units, the duel's map centre
	for count: int in [2, 3, 4, 5]:
		for s: int in range(-40, 41):
			var total: int = mid * count + s
			var reflected: int = mid * count * 2 - total
			var a: int = Centroids.mid_round(total, count, mid)
			var b: int = Centroids.mid_round(reflected, count, mid)
			assert_eq(a + b, 2 * mid, "sum %d over %d mirrors" % [total, count])


func test_a_tie_rounds_away_from_the_centre() -> void:
	# 201 / 2 = 100.5 with the centre at 0: away from the centre it is 101. The
	# mirror image, -201 / 2 = -100.5, goes to -101 (away from zero), not -100.
	assert_eq(Centroids.mid_round(201, 2, 0), 101, "upward tie goes up")
	assert_eq(Centroids.mid_round(-201, 2, 0), -101, "downward tie goes down, away from zero")
	assert_eq(Centroids.mid_round(2 * 50 * ONE + 1, 2, 50 * ONE), 50 * ONE + 1, "tie above the centre goes up")
	assert_eq(Centroids.mid_round(2 * 50 * ONE - 1, 2, 50 * ONE), 50 * ONE - 1, "tie below the centre goes down")


## Two squads of each seat mirrored by the duel's half-turn at tick 1, with
## jitter off, must have centroids that sum exactly to the doubled centre.
func test_mirrored_squads_centroids_sum_to_the_doubled_centre() -> void:
	var loader := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	assert_true(loader.is_valid(), "\n".join(loader.errors))
	var t := TemplateTable.build(loader.defs)
	assert_true(t.is_valid(), "\n".join(t.errors))
	var s := BattleSession.create(t, PackageLoader._hash(t), "duel_crossroads", 1)
	assert_not_null(s)
	var state := s.state
	var mid := Centroids.mirror_centre(state.rules)
	var mid_x: int = mid[0]
	var mid_y: int = mid[1]
	# One tick, no orders: the squads hold, the centroids are recomputed.
	state.begin_turn()
	s.sim.runner.step(state)
	var sq := state.squads
	var pairs := 0
	for r in sq.count():
		if sq.player[r] != 1:
			continue
		for q in sq.count():
			if sq.player[q] != 2 or sq.tmpl[q] != sq.tmpl[r]:
				continue
			if sq.ax[q] != 2 * mid_x - sq.ax[r] or sq.ay[q] != 2 * mid_y - sq.ay[r]:
				continue
			pairs += 1
			assert_eq(sq.cx[r] + sq.cx[q], 2 * mid_x, "centroid x of mirrored squads %d and %d" % [r, q])
			assert_eq(sq.cy[r] + sq.cy[q], 2 * mid_y, "centroid y of mirrored squads %d and %d" % [r, q])
	assert_gt(pairs, 0, "the duel has mirrored squad pairs to check")
