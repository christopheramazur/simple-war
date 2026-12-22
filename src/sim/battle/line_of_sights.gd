class_name LineOfSights
extends RefCounted
## Line-of-sight arithmetic for BattleRules (R3Q8, R8Q1, sw-arse): the
## Chebyshev distance field to the nearest blocking cell, the jump walk that
## reads it, and the reference blocker walk the jump walk must agree with. The
## rules keep the cache and the answer (BattleRules.los); these are pure
## functions of the terrain and the field.


## The distance field: per cell, the Chebyshev distance to the nearest cell
## that blocks line of sight (0 on one, capped at BattleRules.LOS_DIST_MAX).
## Two chamfer passes with unit weights: exact for the Chebyshev metric.
static func distance_field(r: BattleRules) -> PackedByteArray:
	var n := r.width * r.height
	var d := PackedByteArray()
	d.resize(n)
	for c in n:
		d[c] = 0 if r.f_blocks_los[r.terrain[c]] >= 1 else BattleRules.LOS_DIST_MAX
	var w := r.width
	for y in r.height:
		for x in w:
			var c := y * w + x
			var v := d[c]
			if v == 0:
				continue
			if x > 0:
				v = mini(v, d[c - 1] + 1)
			if y > 0:
				v = mini(v, d[c - w] + 1)
				if x > 0:
					v = mini(v, d[c - w - 1] + 1)
				if x < w - 1:
					v = mini(v, d[c - w + 1] + 1)
			d[c] = v
	for y in range(r.height - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var c := y * w + x
			var v := d[c]
			if v == 0:
				continue
			if x < w - 1:
				v = mini(v, d[c + 1] + 1)
			if y < r.height - 1:
				v = mini(v, d[c + w] + 1)
				if x < w - 1:
					v = mini(v, d[c + w + 1] + 1)
				if x > 0:
					v = mini(v, d[c + w - 1] + 1)
			d[c] = v
	return d


## _walk_los with jumps over open ground (sw-arse); same answer for every
## pair of cells (test_jump_los_answers_like_the_walk). The walk's i-th cell
## has a closed form: with a = |dx| >= b = |dy| it is (x0 + sx * i, y0 + sy *
## floor((2bi + a) / 2a)), and the same with the axes swapped when b > a
## (the walk's tie-breaks; test_walk_cells_have_a_closed_form). Cells i and
## i + k are k apart in Chebyshev distance, so from a cell at distance d
## from every blocker the next blocker is cell i + d at the earliest. Reads
## r.los_dist (BattleRules.los_ready first).
static func jump(r: BattleRules, x0: int, y0: int, x1: int, y1: int) -> bool:
	var a := absi(x1 - x0)
	var b := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var dist := r.los_dist
	var w := r.width
	var blocked := 0
	var i := 1
	var a2 := 2 * a
	var b2 := 2 * b
	if a >= b:
		while i < a:
			var c := (y0 + sy * ((b2 * i + a) / a2)) * w + x0 + sx * i
			var d := dist[c]
			if d == 0:
				blocked += r.f_blocks_los[r.terrain[c]]
				if blocked > BattleRules.LOS_DEPTH:
					return false
				i += 1
			else:
				i += d
	else:
		while i < b:
			var c := (y0 + sy * i) * w + x0 + sx * ((a2 * i + b) / b2)
			var d := dist[c]
			if d == 0:
				blocked += r.f_blocks_los[r.terrain[c]]
				if blocked > BattleRules.LOS_DEPTH:
					return false
				i += 1
			else:
				i += d
	return true


## The blocker walk between two cells (the endpoints themselves never
## block): the reference rule, which jump answers for the sim.
static func walk(r: BattleRules, x0: int, y0: int, x1: int, y1: int) -> bool:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var blocked := 0
	var x := x0
	var y := y0
	while true:
		if (x != x0 or y != y0) and (x != x1 or y != y1):
			var weight := r.f_blocks_los[r.terrain[y * r.width + x]]
			if weight > 0:
				blocked += weight
				if blocked > BattleRules.LOS_DEPTH:
					return false
		if x == x1 and y == y1:
			return true
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
	return true
