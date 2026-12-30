class_name ArenaTerrain
extends RefCounted
## Terrain that moves change at runtime (arena 05 build steps 3 and 4,
## sw-l1su.25): Boulder Toss landings (R2.2-R2.6) and demolition (R3.5-R3.6).
## Writes the overlay through BattleState (set_terrain, clear_terrain,
## set_terrain_hp) and unit positions for the push-out; damage to units goes
## through Health.queue like every other hit.
##
## Rules taken here (bead notes):
## - The obstacle lands on the aimed cell, the top-left of its square. There
##   is no scatter: the owner dropped every random draw (2026-12-01), and
##   SimRng is never drawn for gameplay.
## - A footprint that would cover a breakable record (a boulder or barrier)
##   moves to the nearest free top-left in ring order, then lowest index (R1.4);
##   with none within PLACE_SEARCH cells the placement fails (event).
## - A unit is "in" a cell when its centre is. Crush: crush_in to units in the
##   footprint, crush_ring to units in the ring of cells around it; every side
##   is hit. Units in the footprint are then pushed to the nearest cell their
##   movement profile can enter, by distance from the unit, ties lowest index,
##   in unit ID order (R2.3, R9.1 step 4).
## - Each tick (TerrainSystem, first in the tick, R9.1): records at or past
##   their expire tick end (sorted by expire tick, then cell); a breakable one
##   becomes its feature's breaks_to (rubble) for that feature's lifetime, as
##   does any record whose feature has a breaks_to (a tunnel collapses to a
##   sinkhole, sw-l1su.28); any other record clears. Then every unit with demolish_per_s > 0 (unit ID order)
##   deals that much to the nearest breakable overlay cell within 1 m, then
##   lowest index (R3.6). A shared-hp group loses hp on every cell at once.
##
## Stone Barrier (sw-l1su.26, R3.1-R3.4, R3.7): a line of 1 x 1 barrier cells
## centred on the aimed cell, across the bearing from the thrower to the aim.
## The bearing snaps to 8 directions and the line runs perpendicular to it,
## `length` cells long, clipped to the map. Each cell has its own hp (not a
## shared pool). R3.2 is applied per cell: a cell holding a living unit or a
## breakable record (boulder, barrier) gets no barrier and is left as a gap.
## No crush: a barrier only stops movement and sight.
##
## Fixed point throughout: cells are whole metres, positions Fixed.

## Demolish reach (R3.6): from the unit's centre to the nearest point of the cell.
const DEMOLISH_REACH: int = Fixed.ONE
## How far (in cells) a blocked placement or a push-out looks for a free cell.
const PLACE_SEARCH: int = 8
const PUSH_SEARCH: int = 12


## Lands `e` (a compiled place_terrain effect) at the fixed-point aim (x, y),
## thrown by squad `by`. Returns the overlay group ID, or -1 if no footprint fit.
static func place(state: BattleState, by: int, x: int, y: int, e: Dictionary, depth: int = 0) -> int:
	var r := state.rules
	var n: int = e["size"]
	var f: int = e["feature"]
	if f < 0 or n > r.width or n > r.height:
		return -1
	var x0 := clampi(Fixed.to_int_floor(x), 0, r.width - n)
	var y0 := clampi(Fixed.to_int_floor(y), 0, r.height - n)
	var at := _free_footprint(state, x0, y0, n)
	if at.is_empty():
		state.events.push(&"terrain_blocked", {"squad": by, "feature": r.feature_ids[f], "x": x0, "y": y0}, state.tick)
		return -1
	x0 = at[0]
	y0 = at[1]
	var group := state.terrain_epoch + 1
	var life: int = e["lifetime_turns"]
	var expire := state.tick + life * r.ticks_per_turn if life > 0 else -1
	for cy in range(y0, y0 + n):
		for cx in range(x0, x0 + n):
			var cell := cy * r.width + cx
			var under: int = (state.terrain_overlay[cell] as Array)[2] if state.terrain_overlay.has(cell) else r.terrain[cell]
			state.set_terrain(cell, group, f, under, r.f_hp[f], expire)
	state.events.push(&"terrain_placed", {"squad": by, "feature": r.feature_ids[f], "group": group, "x": x0, "y": y0, "size": n}, state.tick)
	_crush_and_push(state, by, x0, y0, n, e, depth)
	return group


## A trail cell (sw-l1su.28, arena 05 R5.3 tunnels): one cell of `e`'s
## feature under squad `by`'s centre (x, y), for its lifetime_turns, kept
## over the cell's base feature. Only on a cell with no runtime record (a
## tunnel already there is not refreshed, so standing still changes nothing),
## no crush and no push-out. Returns the cell, or -1.
static func trail(state: BattleState, by: int, x: int, y: int, e: Dictionary) -> int:
	var r := state.rules
	var f: int = e["feature"]
	var cx := Fixed.to_int_floor(x)
	var cy := Fixed.to_int_floor(y)
	if f < 0 or cx < 0 or cy < 0 or cx >= r.width or cy >= r.height:
		return -1
	var cell := cy * r.width + cx
	if state.terrain_overlay.has(cell):
		return -1
	var life: int = e["lifetime_turns"]
	state.set_terrain(cell, state.terrain_epoch + 1, f, r.terrain[cell], r.f_hp[f],
			state.tick + life * r.ticks_per_turn if life > 0 else -1)
	state.events.push(&"terrain_trail", {"squad": by, "feature": r.feature_ids[f], "cell": cell}, state.tick)
	return cell


## Lays a Stone Barrier line (`e` is a compiled place_terrain with line set)
## for squad `by`, aimed at the fixed-point point (x, y). Returns the overlay
## group ID, or -1 if no cell of the line could take a barrier.
static func place_line(state: BattleState, by: int, x: int, y: int, e: Dictionary) -> int:
	var r := state.rules
	var sq := state.squads
	var f: int = e["feature"]
	var srow := sq.row_of(by)
	if f < 0 or srow < 0:
		return -1
	var dir := _bearing(x - sq.cx[srow], y - sq.cy[srow])
	var n: int = e["length"]
	var cells := PackedInt64Array()
	if dir != Vector2i.ZERO and n > 0:
		# Perpendicular to the bearing: still one of the 8 directions.
		var p := Vector2i(-dir.y, dir.x)
		var cx := clampi(Fixed.to_int_floor(x), 0, r.width - 1)
		var cy := clampi(Fixed.to_int_floor(y), 0, r.height - 1)
		for k in range(-(n >> 1), n - (n >> 1)):
			var tx := cx + k * p.x
			var ty := cy + k * p.y
			if tx < 0 or ty < 0 or tx >= r.width or ty >= r.height:
				continue
			var c := ty * r.width + tx
			if _line_cell_free(state, c):
				cells.append(c)
	if cells.is_empty():
		state.events.push(&"terrain_blocked", {"squad": by, "feature": r.feature_ids[f], "x": Fixed.to_int_floor(x), "y": Fixed.to_int_floor(y)}, state.tick)
		return -1
	var group := state.terrain_epoch + 1
	var life: int = e["lifetime_turns"]
	var expire := state.tick + life * r.ticks_per_turn if life > 0 else -1
	for c in cells:
		var under: int = (state.terrain_overlay[c] as Array)[2] if state.terrain_overlay.has(c) else r.terrain[c]
		state.set_terrain(c, group, f, under, r.f_hp[f], expire)
	state.events.push(&"terrain_placed", {"squad": by, "feature": r.feature_ids[f], "group": group, "cells": cells.size()}, state.tick)
	return group


## The 8-direction step nearest the bearing (dx, dy) (fixed point): cardinal
## when one axis is under half the other, else diagonal. (0, 0) for no bearing.
static func _bearing(dx: int, dy: int) -> Vector2i:
	var ax := absi(dx)
	var ay := absi(dy)
	if ax == 0 and ay == 0:
		return Vector2i.ZERO
	if ay * 2 <= ax:
		return Vector2i(signi(dx), 0)
	if ax * 2 <= ay:
		return Vector2i(0, signi(dy))
	return Vector2i(signi(dx), signi(dy))


## A line cell takes a barrier unless a living unit stands in it (R3.2) or it
## holds a breakable record (R1.4).
static func _line_cell_free(state: BattleState, c: int) -> bool:
	var r := state.rules
	if state.terrain_overlay.has(c) and r.f_hp[(state.terrain_overlay[c] as Array)[1]] > 0:
		return false
	var u := state.units
	var sq := state.squads
	for row in u.count():
		if u.hp[row] <= 0 or Fixed.to_int_floor(u.y[row]) * r.width + Fixed.to_int_floor(u.x[row]) != c:
			continue
		var srow := sq.row_of(u.squad[row])
		if srow >= 0 and sq.is_active(srow):
			return false
	return true


## Damages breakable overlay cell `cell` by `amount` hp: a shared group loses
## it on every cell. At 0 hp the cells break (R2.5, R3.4). Returns true if it broke.
static func damage_cell(state: BattleState, cell: int, amount: int) -> bool:
	if amount <= 0 or not state.terrain_overlay.has(cell):
		return false
	var rec: Array = state.terrain_overlay[cell]
	var hp: int = rec[3]
	if hp <= 0:
		return false
	var cells := _group_cells(state, rec[0]) if state.rules.f_hp_shared[rec[1]] == 1 else PackedInt64Array([cell])
	var left := maxi(hp - amount, 0)
	for c in cells:
		state.set_terrain_hp(c, left)
	if left > 0:
		return false
	for c in cells:
		_break(state, c)
	state.events.push(&"terrain_broken", {"group": rec[0], "feature": state.rules.feature_ids[rec[1]], "cells": cells.size()}, state.tick)
	return true


## One tick of runtime terrain: expiries, then demolition (R9.1).
static func tick(state: BattleState) -> void:
	if state.terrain_overlay.is_empty():
		return
	_expire(state)
	_demolish(state)


static func _expire(state: BattleState) -> void:
	var due := []
	for c: int in state.terrain_overlay:
		var ex: int = (state.terrain_overlay[c] as Array)[4]
		if ex >= 0 and ex <= state.tick:
			due.append([ex, c])
	if due.is_empty():
		return
	due.sort()
	for d: Array in due:
		var c: int = d[1]
		var rec: Array = state.terrain_overlay[c]
		# A record with breaks_to becomes it on expiry too (a tunnel collapses
		# to a sinkhole, sw-l1su.28, 05 R5.4), not only a breakable one.
		if state.rules.f_hp[rec[1]] > 0 or state.rules.f_breaks_to[rec[1]] >= 0:
			_break(state, c)
		else:
			state.clear_terrain(c)


## Cell `c` (a breakable record) becomes its feature's breaks_to for that
## feature's lifetime, keeping `under`; with no breaks_to it clears.
static func _break(state: BattleState, c: int) -> void:
	var r := state.rules
	var rec: Array = state.terrain_overlay[c]
	var to: int = r.f_breaks_to[rec[1]]
	if to < 0:
		state.clear_terrain(c)
		return
	var life: int = r.f_life_turns[to]
	state.set_terrain(c, rec[0], to, rec[2], r.f_hp[to], state.tick + life * r.ticks_per_turn if life > 0 else -1)


static func _demolish(state: BattleState) -> void:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	var rows := []
	for row in u.count():
		if u.hp[row] > 0 and r.ut_demolish[u.tmpl[row]] > 0:
			var srow := sq.row_of(u.squad[row])
			if srow >= 0 and sq.is_active(srow):
				rows.append([u.id_at(row), row])
	rows.sort()
	for pair: Array in rows:
		var row: int = pair[1]
		var cell := _demolish_target(state, u.x[row], u.y[row])
		if cell >= 0:
			# A rate a second: a tick may owe nothing.
			var dmg := Timing.share(r.ut_demolish[u.tmpl[row]], state.tick, r.tps)
			if dmg > 0:
				damage_cell(state, cell, dmg)


## The nearest breakable overlay cell within DEMOLISH_REACH of (x, y), then
## the lowest index; -1 if none.
static func _demolish_target(state: BattleState, x: int, y: int) -> int:
	var r := state.rules
	var ux := Fixed.to_int_floor(x)
	var uy := Fixed.to_int_floor(y)
	var best := -1
	var best_d := DEMOLISH_REACH + 1
	for cy in range(maxi(uy - 1, 0), mini(uy + 2, r.height)):
		for cx in range(maxi(ux - 1, 0), mini(ux + 2, r.width)):
			var c := cy * r.width + cx
			if not state.terrain_overlay.has(c) or int((state.terrain_overlay[c] as Array)[3]) <= 0:
				continue
			# Distance from (x, y) to the nearest point of the cell's square.
			var dx := maxi(maxi(Fixed.from_int(cx) - x, x - Fixed.from_int(cx + 1)), 0)
			var dy := maxi(maxi(Fixed.from_int(cy) - y, y - Fixed.from_int(cy + 1)), 0)
			var d := Fixed.distance(0, 0, dx, dy)
			if d < best_d or (d == best_d and c < best):
				best = c
				best_d = d
	return best if best_d <= DEMOLISH_REACH else -1


static func _group_cells(state: BattleState, group: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for c: int in state.terrain_overlay:
		if int((state.terrain_overlay[c] as Array)[0]) == group:
			out.append(c)
	out.sort()
	return out


## The top-left (x, y) nearest (x0, y0) in ring order, then lowest index, whose
## n x n square holds no breakable record (R1.4); [] if none within PLACE_SEARCH.
static func _free_footprint(state: BattleState, x0: int, y0: int, n: int) -> Array:
	var r := state.rules
	for ring in PLACE_SEARCH + 1:
		var best := -1
		for ty in range(y0 - ring, y0 + ring + 1):
			for tx in range(x0 - ring, x0 + ring + 1):
				if maxi(absi(tx - x0), absi(ty - y0)) != ring:
					continue
				if tx < 0 or ty < 0 or tx > r.width - n or ty > r.height - n:
					continue
				var idx := ty * r.width + tx
				if (best < 0 or idx < best) and _footprint_free(state, tx, ty, n):
					best = idx
		if best >= 0:
			@warning_ignore("integer_division")
			return [best % r.width, best / r.width]
	return []


static func _footprint_free(state: BattleState, x0: int, y0: int, n: int) -> bool:
	var r := state.rules
	for cy in range(y0, y0 + n):
		for cx in range(x0, x0 + n):
			var c := cy * r.width + cx
			if state.terrain_overlay.has(c) and r.f_hp[(state.terrain_overlay[c] as Array)[1]] > 0:
				return false
	return true


## Crush damage to units in and around the n x n square at (x0, y0), then the
## push-out of units in it (R2.3). Unit ID order.
static func _crush_and_push(state: BattleState, by: int, x0: int, y0: int, n: int, e: Dictionary, depth: int) -> void:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	var rows := []
	for row in u.count():
		if u.hp[row] <= 0:
			continue
		var srow := sq.row_of(u.squad[row])
		if srow < 0 or not sq.is_active(srow):
			continue
		var cx := Fixed.to_int_floor(u.x[row])
		var cy := Fixed.to_int_floor(u.y[row])
		var ring := maxi(maxi(x0 - cx, cx - (x0 + n - 1)), maxi(y0 - cy, cy - (y0 + n - 1)))
		if ring <= 1:
			rows.append([u.id_at(row), ring <= 0])
	rows.sort()
	var dtype: int = e["dtype"]
	for pair: Array in rows:
		var uid: int = pair[0]
		var dmg: int = e["crush_in"] if pair[1] else e["crush_ring"]
		if dmg > 0:
			Health.queue(state, -1, by, uid, u.squad[u.row_of(uid)], dmg * Fixed.ONE, dtype, depth)
	for pair: Array in rows:
		if not pair[1]:
			continue
		var row := u.row_of(pair[0])
		var dest := _push_cell(state, row)
		if dest < 0:
			continue
		var from_level := Elevation.level_at(r, u.x[row], u.y[row])
		u.set_value(pair[0], &"x", Fixed.from_int(dest % r.width) + Fixed.HALF)
		@warning_ignore("integer_division")
		u.set_value(pair[0], &"y", Fixed.from_int(dest / r.width) + Fixed.HALF)
		state.events.push(&"unit_pushed", {"unit": pair[0], "squad": u.squad[row], "cell": dest}, state.tick)
		# Pushed off a ledge (05 R7.9): a drop of 2 or more levels falls.
		Elevation.land(state, pair[0], from_level, u.x[row], u.y[row])


## The nearest cell unit `row` can enter (its movement profile's cost on the
## effective grid is above 0), by distance from the unit to the cell's centre,
## ties lowest index; -1 if none within PUSH_SEARCH.
static func _push_cell(state: BattleState, row: int) -> int:
	var r := state.rules
	var u := state.units
	var fc := r.feature_count()
	var base := r.ut_movement[u.tmpl[row]] * fc
	var ux := Fixed.to_int_floor(u.x[row])
	var uy := Fixed.to_int_floor(u.y[row])
	var best := -1
	var best_d := -1
	for cy in range(maxi(uy - PUSH_SEARCH, 0), mini(uy + PUSH_SEARCH + 1, r.height)):
		for cx in range(maxi(ux - PUSH_SEARCH, 0), mini(ux + PUSH_SEARCH + 1, r.width)):
			var c := cy * r.width + cx
			if r.mv_cost[base + r.terrain[c]] <= 0:
				continue
			var dx := Fixed.from_int(cx) + Fixed.HALF - u.x[row]
			var dy := Fixed.from_int(cy) + Fixed.HALF - u.y[row]
			var d := Fixed.mul(dx, dx) + Fixed.mul(dy, dy)
			if best < 0 or d < best_d:
				best = c
				best_d = d
	return best
