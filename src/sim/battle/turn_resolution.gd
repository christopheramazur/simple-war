class_name TurnResolution
extends RefCounted
## End-of-turn rules: zone capture and scoring, victory conditions and
## end-of-battle hooks. Runs once after the last Execute tick of each turn.
## GDD 02 §2.4-2.5, R6Q10, R7Q5, R7Q6, R8Q3.


static func resolve(state: BattleState) -> void:
	state.turn += 1
	Pools.turn_start(state)
	ArenaStages.turn_end(state)
	ArenaShield.turn_end(state)
	ArenaField.turn_end(state)
	resolve_zones(state)
	check_victory(state)


## Per zone: vacuum (only at/above threshold) -> faction Capture Rate ->
## net push -> capture -> score.
static func resolve_zones(state: BattleState) -> void:
	var r := state.rules
	var sq := state.squads
	for z in r.zone_ids.size():
		if state.zone_locked.size() > z and state.zone_locked[z] == 1:
			continue  # locked by a scripted objective
		var owner := state.zone_owner[z]
		var amount := state.zone_amount[z]
		# Vacuum applies only while the zone is at or above its threshold
		# (designer correction after R7Q5).
		if amount >= r.zn_threshold[z]:
			amount = maxi(amount - r.zn_decay[z], 0)
		if amount == 0:
			owner = 0
		# Capture Rate per player from squads ending the turn in the zone.
		var cr := {}
		for row in sq.count():
			if not sq.is_active(row) or sq.alive[row] == 0:
				continue
			if Fixed.distance(sq.cx[row], sq.cy[row], r.zn_x[z], r.zn_y[z]) > r.zn_radius[z]:
				continue
			var p := sq.player[row]
			cr[p] = int(cr.get(p, 0)) + r.sq_cr[sq.tmpl[row]]
		var strongest := 0
		var s1 := 0
		var s2 := 0
		for p in state.players:
			var v: int = cr.get(p, 0)
			if v > s1:
				s2 = s1
				s1 = v
				strongest = p
			elif v > s2:
				s2 = v
		var net := s1 - s2
		var cap := r.zn_threshold[z] + r.zn_buffer[z]
		if net > 0:
			if owner == 0 or owner == strongest:
				owner = strongest
				amount = mini(amount + net, cap)
			else:
				amount -= net
				if amount < 0:
					owner = strongest
					amount = mini(-amount, cap)
				elif amount == 0:
					owner = 0
		var was_held := state.zone_owner[z] != 0 and state.zone_amount[z] >= r.zn_threshold[z]
		var was_owner := state.zone_owner[z]
		state.zone_owner[z] = owner
		state.zone_amount[z] = amount
		var held := owner != 0 and amount >= r.zn_threshold[z]
		if held and (not was_held or was_owner != owner):
			state.post(&"zone_captured", {"zone": r.zone_ids[z], "player": owner, "turn": state.turn})
		if held:
			state.influence[owner] = int(state.influence[owner]) + r.zn_vp[z]


## Ends the battle when a victory condition holds. Data-driven (R7Q6).
static func check_victory(state: BattleState) -> void:
	if state.is_over():
		return
	var r := state.rules
	var sq := state.squads
	var fielded := {}
	var benched := {}
	var withdrew := {}
	for p in state.players:
		fielded[p] = 0
		benched[p] = 0
		withdrew[p] = 0
	for row in sq.count():
		var p := sq.player[row]
		if sq.is_active(row) and sq.alive[row] > 0:
			fielded[p] = int(fielded[p]) + 1
		elif sq.is_bench(row):
			benched[p] = int(benched[p]) + 1
		elif sq.withdrawn[row] == 1:
			withdrew[p] = int(withdrew[p]) + 1
	var out := PackedInt64Array()
	var reason := ""
	for p in state.players:
		# A side with a creature on the bench has reserves left: it has not lost
		# (arena 01 §2.9). Withdrawn squads are never counted (sw-l1su.8).
		if int(fielded[p]) == 0 and int(benched[p]) == 0:
			if r.withdrawal and int(withdrew[p]) > 0:
				out.append(p)
				reason = "withdrawal"
			elif r.annihilation:
				out.append(p)
				if reason.is_empty():
					reason = "annihilation"
	var winner := 0
	if out.size() > 0:
		var remaining := PackedInt64Array()
		for p in state.players:
			if not out.has(p):
				remaining.append(p)
		winner = remaining[0] if remaining.size() == 1 else 0
		if remaining.size() > 1:
			return
		_finish(state, winner, reason)
		return
	if r.score_target > 0:
		for p in state.players:
			if _primary(state, p) >= r.score_target:
				_finish(state, p, "score_target")
				return
	if state.turn >= r.turn_limit:
		_finish(state, count_hp_leader(state) if r.primary_count_hp else _leader(state), "turn_limit")


static func _primary(state: BattleState, p: int) -> int:
	return int(state.influence[p]) if state.rules.primary_influence else int(state.value_score[p])


static func _secondary(state: BattleState, p: int) -> int:
	return int(state.value_score[p]) if state.rules.primary_influence else int(state.influence[p])


## Highest primary score, ties broken by the secondary; 0 if still tied (draw).
static func _leader(state: BattleState) -> int:
	var best := 0
	var tie := false
	for p in state.players:
		if best == 0:
			best = p
			continue
		var cmp := _compare(state, p, best)
		if cmp > 0:
			best = p
			tie = false
		elif cmp == 0:
			tie = true
	return 0 if tie else best


static func _compare(state: BattleState, a: int, b: int) -> int:
	var pa := _primary(state, a)
	var pb := _primary(state, b)
	if pa != pb:
		return 1 if pa > pb else -1
	var sa := _secondary(state, a)
	var sb := _secondary(state, b)
	if sa != sb:
		return 1 if sa > sb else -1
	return 0


## [creatures standing, HP left, HP in all] of `player` (fixed HP): every
## squad of the side but withdrawn ones (picked out at preview, or gone from
## the field), bench included. HP left is the units' own HP, so heals count.
static func standing(state: BattleState, player: int) -> PackedInt64Array:
	var sq := state.squads
	var u := state.units
	var out := PackedInt64Array([0, 0, 0])
	for row in sq.count():
		if sq.player[row] != player or sq.withdrawn[row] != 0:
			continue
		out[2] += sq.hp_max[row]
		if sq.destroyed[row] != 0 or sq.alive[row] <= 0:
			continue
		out[0] += 1
		var sid := sq.id_at(row)
		for urow in u.count():
			if u.squad[urow] == sid and u.hp[urow] > 0:
				out[1] += u.hp[urow]
	return out


## The turn-limit winner under count_then_hp (arena 01 §2.9, G10): the side
## with more creatures standing; then the larger share of its HP left
## (compared without division); else 0, a draw. More than two sides: the one
## that beats every other, else a draw.
static func count_hp_leader(state: BattleState) -> int:
	var best := 0
	var tie := false
	for p in state.players:
		if best == 0:
			best = p
			continue
		var cmp := _compare_count_hp(state, p, best)
		if cmp > 0:
			best = p
			tie = false
		elif cmp == 0:
			tie = true
	return 0 if tie else best


static func _compare_count_hp(state: BattleState, a: int, b: int) -> int:
	var sa := standing(state, a)
	var sb := standing(state, b)
	if sa[0] != sb[0]:
		return 1 if sa[0] > sb[0] else -1
	var lhs: int = sa[1] * maxi(sb[2], 1)
	var rhs: int = sb[1] * maxi(sa[2], 1)
	if lhs != rhs:
		return 1 if lhs > rhs else -1
	return 0


## A handler's forfeit (arena 01 §2.9, gap G15): the other side wins with the
## reason "forfeit". If every side forfeits, it is a draw (winner 0). Does
## nothing once the battle is over.
static func forfeit(state: BattleState, forfeiting: PackedInt64Array) -> void:
	if state.is_over():
		return
	var remaining := PackedInt64Array()
	for p in state.players:
		if not forfeiting.has(p):
			remaining.append(p)
	_finish(state, remaining[0] if remaining.size() == 1 else 0, "forfeit")


static func _finish(state: BattleState, winner: int, reason: String) -> void:
	var sq := state.squads
	var survivors := {}
	for p in state.players:
		survivors[p] = []
	for row in sq.count():
		if sq.destroyed[row] == 1:
			continue
		var p := sq.player[row]
		var loser := winner != 0 and p != winner
		if loser and state.rules.loser_hook == "scatter" and sq.withdrawn[row] == 0:
			_scatter(state, row)
			continue
		(survivors[p] as Array).append(sq.id_at(row))
	Centroids.regroup(state)  # the scattered units left their rows
	var scores := {}
	for p in state.players:
		scores[p] = {"influence": state.influence[p], "value": state.value_score[p]}
	state.result = {"winner": winner, "reason": reason, "turn": state.turn, "scores": scores, "survivors": survivors}
	state.post(&"battle_ended", state.result.duplicate(true))


## End-of-battle hook "scatter": the loser's remaining squads leave play for
## good (R7Q6). Winners stay for the overworld to collect (R8Q3).
static func _scatter(state: BattleState, row: int) -> void:
	var sq := state.squads
	var col: PackedByteArray = sq.take_column(&"destroyed")
	col[row] = 1
	sq.put_column(&"destroyed", col)
	var u := state.units
	var sid := sq.id_at(row)
	var dead := PackedInt64Array()
	for urow in u.count():
		if u.squad[urow] == sid:
			dead.append(u.id_at(urow))
	for uid in dead:
		u.despawn(uid)
	state.post(&"squad_scattered", {"squad": sid, "player": sq.player[row]})
