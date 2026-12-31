class_name StuckGroups
extends RefCounted
## Reports units that want to go somewhere and get nowhere, as groups (GDD 02
## §2.16; sw-ln92.4). It exists to find faults in the movement rules: nothing
## in a battle reads it, it changes nothing, and it is no state. A host that
## wants it feeds it every tick (WorkshopMotion, the sweep tool).
##
## A unit is stuck once it has stayed within STILL_M of one spot for `after_s`
## seconds while its place is farther than a body away, and nobody stands in
## that place. A squad is, when its front stays put as long on its way
## somewhere; one that lets another through (RightOfWay) only after three times
## as long. Stuck units side by side are one group, also across others that
## stand between them. A group round two equal
## enemies on exactly opposed ways is `locked`: the rules mean that one.
## Held off, not stuck, is a unit whose squad has arrived and whose place lies
## behind an enemy that stands for good and that it can't shove. A squad in good
## order that only waits is reported with the stuck friends it waits for, and
## alone when there are none.

const STILL_M: int = Fixed.ONE / 2
const BESIDE: int = Fixed.ONE / 2
const PATIENCE: int = 3

var after_s: int = 3
## Unit ID -> [x, y, tick] of the spot it has not left, and the same for
## squads' anchors.
var _units := {}
var _squads := {}


## Takes in the state after a tick; returns the groups stuck now: [{"squads":
## IDs, "units": IDs, "locked": bool}], by their lowest unit.
func feed(state: BattleState) -> Array:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	if r.motion == null:
		return []
	var stuck := PackedInt64Array()
	var waiting := {}  # unit row -> true: its squad waits, itself in place
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] == 0:
			continue
		var long := after_s * r.tps
		var halted := false
		if sq.moving[row] == 1 and sq.blocked[row] == 0:
			var still := _still(_squads, sq.id_at(row), sq.ax[row], sq.ay[row], state.tick)
			halted = still >= long * PATIENCE
		else:
			_squads.erase(sq.id_at(row))
		var first := true
		for k in Centroids.units_of(state, row):
			if u.hp[k] <= 0:
				continue
			var still := _still(_units, u.id_at(k), u.x[k], u.y[k], state.tick)
			var to := BattleLayers.goal(state, k, row)
			var astray := Fixed.distance(u.x[k], u.y[k], to[0], to[1]) > Fixed.ONE + r.ut_foot[u.tmpl[k]] / 2
			if still >= long and astray and not _taken(state, k, to) and not (sq.moving[row] == 0 and _held_off(state, k, row, to)):
				stuck.append(k)
			elif halted and first:
				stuck.append(k)
				waiting[k] = true
			first = false
	return _with_waiting(state, _groups(state, stuck), waiting)


## Joins squads that only wait to the first group with a friend stuck in it.
static func _with_waiting(state: BattleState, groups: Array, waiting: Dictionary) -> Array:
	if waiting.is_empty():
		return groups
	var sq := state.squads
	var out := []
	var alone := []
	var ids := {}
	for k: int in waiting:
		ids[state.units.id_at(k)] = true
	for g: Dictionary in groups:
		var only := true
		for id: int in g["units"]:
			only = only and ids.has(id)
		(alone if only else out).append(g)
	for g: Dictionary in alone:
		var player := sq.player[sq.row_of(g["squads"][0])]
		var host := {}
		for o: Dictionary in out:
			for id: int in o["squads"]:
				if host.is_empty() and sq.player[sq.row_of(id)] == player:
					host = o
		if host.is_empty():
			out.append(g)
			continue
		for part: String in ["squads", "units"]:
			for id: int in g[part]:
				if not id in host[part]:
					host[part].append(id)
	return out


## How long it has stayed near one spot, ticks.
static func _still(kept: Dictionary, id: int, x: int, y: int, tick: int) -> int:
	var was: PackedInt64Array = kept.get(id, PackedInt64Array())
	if was.is_empty() or Fixed.distance(x, y, was[0], was[1]) > STILL_M:
		kept[id] = PackedInt64Array([x, y, tick])
		return 0
	return tick - was[2]


## True if an enemy that has arrived stands against unit `k`, on its way to
## `to`, and is solid to it.
static func _held_off(state: BattleState, k: int, row: int, to: PackedInt64Array) -> bool:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	if not r.bodies_block:
		return false
	for o in u.count():
		var other := sq.row_of(u.squad[o])
		if u.hp[o] <= 0 or u.moving[o] == 1 or other < 0 or not sq.is_active(other) or sq.player[other] == sq.player[row] or sq.moving[other] == 1:
			continue
		var lim := (r.ut_foot[u.tmpl[k]] + r.ut_foot[u.tmpl[o]]) / 2 + BESIDE
		var dx := u.x[o] - u.x[k]
		var dy := u.y[o] - u.y[k]
		if absi(dx) < lim and absi(dy) < lim and Fixed.mul(dx, to[0] - u.x[k]) + Fixed.mul(dy, to[1] - u.y[k]) > 0 \
				and r.bodies.result(r.ut_band[u.tmpl[k]], r.ut_band[u.tmpl[o]], false) == BodyRules.SOLID:
			return true
	return false


## True if somebody else stands where unit `k` belongs.
static func _taken(state: BattleState, k: int, to: PackedInt64Array) -> bool:
	var r := state.rules
	var u := state.units
	var half := r.ut_foot[u.tmpl[k]] / 2
	for o in u.count():
		if o == k or u.hp[o] <= 0:
			continue
		var lim := half + r.ut_foot[u.tmpl[o]] / 2
		if absi(u.x[o] - to[0]) < lim and absi(u.y[o] - to[1]) < lim:
			var srow := state.squads.row_of(u.squad[o])
			if srow >= 0 and state.squads.is_active(srow) and u.moving[o] == 0:
				return true
	return false


static func _groups(state: BattleState, stuck: PackedInt64Array) -> Array:
	var u := state.units
	var r := state.rules
	var out := []
	var left := stuck.duplicate()
	# Units that stand between stuck ones hold them together.
	var is_stuck := {}
	for k in stuck:
		is_stuck[k] = true
	if not stuck.is_empty():
		for k in u.count():
			var row := state.squads.row_of(u.squad[k])
			if u.hp[k] > 0 and u.moving[k] == 0 and not is_stuck.has(k) and row >= 0 and state.squads.is_active(row):
				left.append(k)
	while not left.is_empty():
		var group := PackedInt64Array([left[0]])
		left.remove_at(0)
		var i := 0
		while i < group.size():
			var a := group[i]
			i += 1
			for j in range(left.size() - 1, -1, -1):
				var b := left[j]
				var lim := (r.ut_foot[u.tmpl[a]] + r.ut_foot[u.tmpl[b]]) / 2 + BESIDE
				if (u.squad[a] == u.squad[b] and is_stuck.has(a) and is_stuck.has(b)) or (absi(u.x[a] - u.x[b]) < lim and absi(u.y[a] - u.y[b]) < lim):
					group.append(b)
					left.remove_at(j)
		if not is_stuck.has(group[0]):
			break  # only bystanders left
		var squads := {}
		var ids := PackedInt64Array()
		for k in group:
			if not is_stuck.has(k):
				continue
			squads[u.squad[k]] = true
			ids.append(u.id_at(k))
		ids.sort()
		var sids := squads.keys()
		sids.sort()
		out.append({"squads": sids, "units": ids, "locked": _locked(state, group)})
	return out


## True if a unit of the group is up against an equal enemy on an exactly
## opposed way.
static func _locked(state: BattleState, group: PackedInt64Array) -> bool:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	if not r.bodies_block:
		return false
	for a in group:
		var ra := sq.row_of(u.squad[a])
		var ga := _way(state, a, ra)
		for b in u.count():
			var rb := sq.row_of(u.squad[b])
			if u.hp[b] <= 0 or rb < 0 or not sq.is_active(rb) or sq.player[rb] == sq.player[ra]:
				continue
			var lim := (r.ut_foot[u.tmpl[a]] + r.ut_foot[u.tmpl[b]]) / 2 + BESIDE
			if absi(u.x[a] - u.x[b]) >= lim or absi(u.y[a] - u.y[b]) >= lim or r.ut_band[u.tmpl[a]] != r.ut_band[u.tmpl[b]]:
				continue
			var gb := _way(state, b, rb)
			if SquadMotion.opposed(r.bodies, ga[0], ga[1], gb[0], gb[1]):
				return true
	return false


## The way a unit's squad takes it, or to its place when the squad stands: as
## SquadMotion.locked reads it.
static func _way(state: BattleState, k: int, row: int) -> PackedInt64Array:
	if state.squads.moving[row] == 1 and state.units.fpos[k] != FiringPositions.HAS:
		var all := SquadLayout.of(state, row)
		var i := (all[SquadLayout.ROWS] as PackedInt64Array).find(k)
		if i >= 0:
			return (all[SquadLayout.WAYS] as PackedInt64Array).slice(2 * i, 2 * i + 2)
	var to := BattleLayers.goal(state, k, row)
	return PackedInt64Array([to[0] - state.units.x[k], to[1] - state.units.y[k]])
