class_name Detachments
extends RefCounted
## Detachments on the overworld (GDD 02 §2.3, §2.9, R2Q1, R4Q13, R5Q9):
## forces that hold a hex without a commander.
##   - Drop-off: a commander drops its battleforce (planned with its own
##     squad kept out) on its route, or 1 hex off it at a movement cost. The
##     squads leave its army and form a detachment there, or join the
##     player's detachment already on that hex.
##   - Garrison: a detachment stays where it was dropped. It never takes
##     features (only commanders flip control, R7Q8), but a hostile commander
##     entering its hex stops and engages it first.
##   - Battles: dropped onto a guarded hex, or meeting hostile forces, it is
##     pulled into the engagement and its strongest squads fight, within the
##     battleforce caps. Survivors stay; a detachment on the losing side of
##     a decided battle scatters, and one with no squads left is gone.
##   - Pick-up: a commander of the same player on its hex takes squads back
##     during planning (OverworldOrders.transfer_squad).
##   - Bands (U1Q27): a detachment is a band of a kind (OverworldStats.
##     band_of): a garrison holds a hex, a caravan was sent somewhere. Its
##     kind gives its sight and movement points (OverworldStats).
##   - Convoys (Convoys) are detachments with a destination.


## Detachment IDs on a plot, ascending.
static func at(s: OverworldState, p: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var d := s.detachments
	for row in d.count():
		if d.plot[row] == p:
			out.append(d.id_at(row))
	out.sort()
	return out


## Squad IDs a detachment holds, ascending.
static func squads_of(s: OverworldState, did: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var q := s.squads
	for row in q.count():
		if q.detachment[row] == did:
			out.append(q.id_at(row))
	out.sort()
	return out


## Commander cid drops its battleforce (own squad kept out) on plot p.
## Returns the detachment ID, or -1 if there was nothing to drop.
static func drop(s: OverworldState, cid: int, p: int) -> int:
	var ids := OverworldBattleforce.pick(s, cid, true)
	if ids.is_empty():
		return -1
	var player := s.commanders.get_value(cid, &"player")
	var did := -1
	var d := s.detachments
	for other in at(s, p):
		var orow := d.row_of(other)
		if d.player[orow] == player and OverworldStats.is_garrison(s, orow) and d.engagement[orow] < 0:
			did = other
			break
	if did < 0:
		did = s.detachments.spawn({&"player": player, &"plot": p, &"band": s.rules.band_garrison})
	for id in ids:
		s.squads.set_value(id, &"holder", -1)
		s.squads.set_value(id, &"detachment", did)
	s.events.push(&"battleforce_dropped", {"commander": cid, "detachment": did, "player": player,
		"plot": p, "squads": ids}, s.tick)
	return did


## Pulls detachment did into engagement eid: its strongest squads not yet
## deployed join, within the battleforce caps for its whole side (what the
## player already has in the engagement counts).
static func deploy(s: OverworldState, did: int, eid: int) -> void:
	s.detachments.set_value(did, &"engagement", eid)
	var q := s.squads
	var r := s.rules
	var player: int = s.detachments.get_value(did, &"player")
	var load := OverworldBattleforce.side_load(s, eid, player)
	var count := load.x
	var total := load.y
	var free := []
	for id in squads_of(s, did):
		var row := q.row_of(id)
		if q.alive[row] > 0 and q.deployed[row] < 0:
			free.append([-OverworldBattleforce.strength(s, row), id])
	free.sort()
	var ids := PackedInt64Array()
	for f: Array in free:
		if count >= r.bf_cap_squads:
			break
		if r.bf_cap_value > 0 and total - int(f[0]) > r.bf_cap_value:
			continue
		ids.append(f[1])
		count += 1
		total -= int(f[0])
	for id in ids:
		q.set_value(id, &"deployed", eid)
	s.events.push(&"battleforce_deployed", {"detachment": did, "engagement": eid,
		"player": s.detachments.get_value(did, &"player"), "squads": ids}, s.tick)


## Takes a detachment that holds nothing any more off the map.
static func remove(s: OverworldState, did: int) -> void:
	s.sight_log.gone(s, OverworldStats.BAND, did)
	s.detachments.despawn(did)


## Removes a detachment, every squad it still holds, its War Chest and any
## steered route it was walking (sw-iqz6.1: every removal path clears it here).
static func disband(s: OverworldState, did: int, reason: String) -> void:
	var d := s.detachments
	var row := d.row_of(did)
	if row < 0:
		return
	var player := d.player[row]
	var p := d.plot[row]
	var band := s.rules.band_ids[OverworldStats.band_of(s, row)]
	for id in squads_of(s, did):
		s.squads.despawn(id)
	s.convoy_routes.erase(did)
	remove(s, did)
	WarChest.tidy(s)
	s.events.push(&"detachment_disbanded", {"detachment": did, "band": band, "player": player, "plot": p, "reason": reason}, s.tick)


## The detachment as plain data, like OverworldArmies.view.
static func view(s: OverworldState, did: int) -> Array:
	return OverworldArmies.view_ids(s, squads_of(s, did))
