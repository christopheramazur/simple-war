class_name Centroids
extends SimSystem
## Recomputes each squad's centroid and living-unit count from its units, and
## groups unit rows by squad row for the systems after it this tick.

func system_name() -> StringName:
	return &"centroids"


func run(ctx: SimContext) -> void:
	update(ctx as BattleState)


static func update(state: BattleState) -> void:
	var sq := state.squads
	var u := state.units
	var n := sq.count()
	var sum_x := PackedInt64Array()
	var sum_y := PackedInt64Array()
	var cnt := PackedInt64Array()
	sum_x.resize(n)
	sum_y.resize(n)
	cnt.resize(n)
	# The squad row of each unit row (-1 for none), from one pass over the units.
	var owner := PackedInt64Array()
	var rows_n := u.count()
	owner.resize(rows_n)
	var squad_of := u.squad
	var ux := u.x
	var uy := u.y
	for row in rows_n:
		var srow := sq.row_of(squad_of[row])
		owner[row] = srow
		if srow < 0:
			continue
		sum_x[srow] += ux[row]
		sum_y[srow] += uy[row]
		cnt[srow] += 1
	# Each squad's unit rows, in row order: one flat array cut into a slice per
	# squad. (Appending to a per-squad array held by the dictionary copied it on
	# every unit.)
	var start := PackedInt64Array()
	start.resize(n)
	var total := 0
	for srow in n:
		start[srow] = total
		total += cnt[srow]
	var flat := PackedInt64Array()
	flat.resize(total)
	var fill := start.duplicate()
	for row in rows_n:
		var srow := owner[row]
		if srow < 0:
			continue
		flat[fill[srow]] = row
		fill[srow] += 1
	var by_squad := {}
	for srow in n:
		if cnt[srow] > 0:
			by_squad[srow] = flat.slice(start[srow], start[srow] + cnt[srow])
	var cx: PackedInt64Array = sq.take_column(&"cx")
	var cy: PackedInt64Array = sq.take_column(&"cy")
	var alive: PackedInt64Array = sq.take_column(&"alive")
	# Ties round away from the mirror centre, not from absolute zero, so the
	# centroids of a point-mirrored pair (sw-d5za) stay point-mirrored.
	var mid := mirror_centre(state.rules)
	for srow in n:
		alive[srow] = cnt[srow]
		if cnt[srow] > 0:
			cx[srow] = mid_round(sum_x[srow], cnt[srow], mid[0])
			cy[srow] = mid_round(sum_y[srow], cnt[srow], mid[1])
	sq.put_column(&"cx", cx)
	sq.put_column(&"cy", cy)
	sq.put_column(&"alive", alive)
	state.squad_units = by_squad


## Groups the unit rows by squad again, after units left outside a tick (the
## loser scatters at a battle's end): the rows behind them move up, so the old
## lists name other squads' units or none. Changes no column.
static func regroup(state: BattleState) -> void:
	var sq := state.squads
	var u := state.units
	var by_squad := {}
	for urow in u.count():
		var srow := sq.row_of(u.squad[urow])
		if srow < 0:
			continue
		var rows: PackedInt64Array = by_squad.get(srow, PackedInt64Array())
		rows.append(urow)
		by_squad[srow] = rows
	state.squad_units = by_squad


## The point the battle is mirrored about, raw [x, y]: the centre of the
## deployment boxes (the half-turn seats stand in them), else the map centre.
## For duel_crossroads the boxes span x 8..292 and y 22..127 (cells), so the
## mirror is (150, 74.5): the deployed anchors of the two seats sum to that
## doubled exactly, which the map centre (150, 75) would not match.
static func mirror_centre(rules: BattleRules) -> PackedInt64Array:
	var lo := PackedInt64Array()
	var hi := PackedInt64Array()
	for side: Dictionary in rules.sides:
		var d: PackedInt64Array = side.get("deploy", PackedInt64Array())
		if d.size() != 4:
			continue
		if lo.is_empty():
			lo = PackedInt64Array([d[0], d[1]])
			hi = PackedInt64Array([d[0] + d[2], d[1] + d[3]])
		else:
			lo[0] = mini(lo[0], d[0])
			lo[1] = mini(lo[1], d[1])
			hi[0] = maxi(hi[0], d[0] + d[2])
			hi[1] = maxi(hi[1], d[1] + d[3])
	if lo.is_empty():
		return PackedInt64Array([rules.width * Fixed.ONE / 2, rules.height * Fixed.ONE / 2])
	return PackedInt64Array([(lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2])


## sum / count rounded to the nearest raw unit, with a tie going away from
## `mid` (the map centre, raw). Shifting by `mid` first makes the tie rule
## mirror-neutral: a point reflection about `mid` negates the shifted value,
## and round_div is symmetric about zero.
static func mid_round(sum: int, count: int, mid: int) -> int:
	return Fixed.round_div(sum - mid * count, count) + mid


static func units_of(state: BattleState, srow: int) -> PackedInt64Array:
	return state.squad_units.get(srow, PackedInt64Array())
