class_name BattleFog
extends RefCounted
## The fog of war of one battle (GDD 02 §2.16, MF1Q11; sw-ln92.12): a FogSide
## for each player. BattleState.fog is null where the format has none.
##
## look() runs at the end of VisionSystem, so whoever works out which squads
## are seen works out which ground is. A squad sees a fog cell when it is within
## its sight and the line to the cell's nearest corner is clear, by the same
## line of sight squads see each other by. It looks again when it enters
## another fog cell, its sight changes, or the terrain does. Scripted reveals
## uncover ground too, and a squad in sight always stands on ground in sight.
##
## A forecast's scratch battle holds one player's picture instead of the true
## terrain (as_known_to); there the fog is `frozen`: the forecast
## uncovers nothing.

var sides: Dictionary = {}
var frozen: bool = false


static func open(state: BattleState) -> BattleFog:
	var f := BattleFog.new()
	for p in state.players:
		f.sides[p] = FogSide.open(state.rules, p)
	return f


func side(player: int) -> FogSide:
	return sides.get(player)


func save() -> Dictionary:
	var out := {}
	for p: int in sides:
		out[p] = (sides[p] as FogSide).save()
	return out


static func restore(r: BattleRules, d: Dictionary) -> BattleFog:
	var f := BattleFog.new()
	for p: int in d:
		f.sides[p] = FogSide.restore(r, p, d[p])
	return f


func fork() -> BattleFog:
	var f := BattleFog.new()
	f.frozen = frozen
	for p: int in sides:
		f.sides[p] = (sides[p] as FogSide).fork()
	return f


func update_hash(ctx: HashingContext) -> void:
	for p: int in sides:
		(sides[p] as FogSide).update_hash(ctx)


func look(state: BattleState) -> void:
	if frozen:
		return
	for p: int in sides:
		_look(state, sides[p])


func _look(state: BattleState, s: FogSide) -> void:
	var r := state.rules
	var sq := state.squads
	var me := BattleSquads.bit(s.player)
	var edge := int(s.turned)
	var kept := {}
	var foes := PackedInt64Array()
	var fresh := false
	var paces := []
	for row in sq.count():
		if not sq.is_active(row):
			continue
		if sq.player[row] != s.player:
			if sq.seen_by[row] & me != 0:
				foes.append(s.block(r, _cell(sq.cx[row] - edge, r.width), _cell(sq.cy[row] - edge, r.height)))
			continue
		if sq.alive[row] == 0:
			continue
		var id := sq.id_at(row)
		var x := _cell(sq.cx[row] - edge, r.width)
		var y := _cell(sq.cy[row] - edge, r.height)
		var reach := Stats.squad(state, row, &"squad.sight", r.sq_sight[sq.tmpl[row]]) >> Fixed.FRAC_BITS
		var eye: PackedInt64Array = s.eyes.get(id, PackedInt64Array())
		var b := s.block(r, x, y)
		if eye.is_empty() or eye[0] < 0 or eye[1] != reach or s.block(r, eye[0] % r.width, eye[0] / r.width) != b:
			eye = PackedInt64Array([y * r.width + x, reach])
			eye.append_array(_seen_from(r, s, x, y, reach))
			paces.append([eye, s.pace(r, id, b, state.tick)])
			fresh = true
		kept[id] = eye
	# On most ticks nobody has come to another fog cell: the same is in sight.
	if not fresh and s.foes_known and kept.size() == s.eyes.size() and foes == s.foes and state.reveals.is_empty() and not state.deploying:
		return
	s.eyes = kept
	s.foes = foes
	s.foes_known = state.reveals.is_empty() and not state.deploying
	var now := PackedInt64Array()
	now.resize(s.explored.size())
	for b in foes:
		s.add(now, b)
	for eye: PackedInt64Array in kept.values():
		for i in now.size():
			now[i] |= eye[2 + i]
	for rv: Array in state.reveals:
		if int(rv[0]) == s.player and (int(rv[4]) < 0 or state.turn < int(rv[4])):
			_circle(r, s, now, int(rv[1]) - edge, int(rv[2]) - edge, int(rv[3]) >> Fixed.FRAC_BITS)
	if state.deploying:
		var a := BattleDeploy.area(state, s.player)
		if not a.is_empty():
			for y in range(_cell(a[1], r.height), _cell(a[1] + a[3] - 1, r.height) + 1):
				for x in range(_cell(a[0], r.width), _cell(a[0] + a[2] - 1, r.width) + 1):
					s.add(now, s.block(r, x, y))
	# Setting up, and a side's first look, show at once.
	s.look(r, now, state.tick, 0 if state.deploying or s.unlooked() else r.fog.reveal_ticks, paces)


static func _cell(at: int, most: int) -> int:
	return clampi(at >> Fixed.FRAC_BITS, 0, most - 1)


## The fog cells a squad at map cell (x, y) sees, as FogSide.sight.
static func _seen_from(r: BattleRules, s: FogSide, x: int, y: int, reach: int) -> PackedInt64Array:
	r.los_ready()
	var out := PackedInt64Array()
	out.resize(s.explored.size())
	var cell := r.fog.cell
	var flat := r.elev.is_empty()
	var most := reach + (0 if flat else Elevation.max_sight_bonus(r) >> Fixed.FRAC_BITS)
	# In the side's frame; the line of sight is asked for on the map.
	var ex := r.width - 1 - x if s.turned else x
	var ey := r.height - 1 - y if s.turned else y
	var open := r.los_dist[y * r.width + x]
	for by in range(maxi(ey - most, 0) / cell, mini(ey + most, r.height - 1) / cell + 1):
		var ty := clampi(ey, by * cell, mini(by * cell + cell, r.height) - 1)
		var dy := ty - ey
		var span := Fixed.isqrt(most * most - dy * dy)
		var base := by * s.words
		for bx in range(maxi(ex - span, 0) / cell, mini(ex + span, r.width - 1) / cell + 1):
			var tx := clampi(ex, bx * cell, mini(bx * cell + cell, r.width) - 1)
			var dx := tx - ex
			if dx * dx + dy * dy > most * most:
				continue
			if not flat or maxi(absi(dx), absi(dy)) > open:
				var mx := x - dx if s.turned else x + dx
				var my := y - dy if s.turned else y + dy
				if not flat:
					var far := reach + (Elevation.sight_bonus(r, x << Fixed.FRAC_BITS, y << Fixed.FRAC_BITS, mx << Fixed.FRAC_BITS, my << Fixed.FRAC_BITS) >> Fixed.FRAC_BITS)
					if dx * dx + dy * dy > far * far or not Elevation.clear(r, x, y, mx, my):
						continue
				if not LineOfSights.jump(r, x, y, mx, my):
					continue
			out[base + bx / FogSide.WORD] |= 1 << (bx % FogSide.WORD)
	return out


static func _circle(r: BattleRules, s: FogSide, bits: PackedInt64Array, fx: int, fy: int, reach: int) -> void:
	var x := _cell(fx, r.width)
	var y := _cell(fy, r.height)
	for qy in range(maxi(y - reach, 0), mini(y + reach, r.height - 1) + 1):
		for qx in range(maxi(x - reach, 0), mini(x + reach, r.width - 1) + 1):
			if (qx - x) * (qx - x) + (qy - y) * (qy - y) <= reach * reach:
				s.add(bits, s.block(r, qx, qy))


## The true terrain changed in `cells`. Who has them in sight sees it; the
## others keep what they saw last. `sight`: lines of sight may have changed.
func changed(r: BattleRules, cells: PackedInt64Array, lines: bool) -> void:
	for p: int in sides:
		var s: FogSide = sides[p]
		var walkable := false
		for c in cells:
			if s.has(s.sight, s.block(r, c % r.width, c / r.width)):
				walkable = s.see(r, c) or walkable
		if walkable:
			s.epoch += 1
		if lines and not frozen:
			for id: int in s.eyes:
				var eye: PackedInt64Array = s.eyes[id]
				eye[0] = -1
				s.eyes[id] = eye


## Runtime terrain records (cell -> record) as `player` can know them now:
## those in sight.
func in_sight(state: BattleState, player: int, records: Dictionary) -> Dictionary:
	var s := side(player)
	var out := {}
	for c: int in records:
		if s.has(s.sight, s.block(state.rules, c % state.rules.width, c / state.rules.width)):
			out[c] = records[c]
	return out


## The fog for a forecast made for `player`: everybody plans by that player's
## picture, since what the others know is not the player's to learn.
func as_known_to(r: BattleRules, player: int) -> BattleFog:
	var f := BattleFog.new()
	f.frozen = true
	var mine := side(player)
	for p: int in sides:
		f.sides[p] = mine.fork() if p == player else FogSide.over(r, p, mine)
	return f
