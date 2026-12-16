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
	for srow in n:
		alive[srow] = cnt[srow]
		if cnt[srow] > 0:
			cx[srow] = Fixed.round_div(sum_x[srow], cnt[srow])
			cy[srow] = Fixed.round_div(sum_y[srow], cnt[srow])
	sq.put_column(&"cx", cx)
	sq.put_column(&"cy", cy)
	sq.put_column(&"alive", alive)
	state.squad_units = by_squad


static func units_of(state: BattleState, srow: int) -> PackedInt64Array:
	return state.squad_units.get(srow, PackedInt64Array())
