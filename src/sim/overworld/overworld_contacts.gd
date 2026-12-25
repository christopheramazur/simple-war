class_name OverworldContacts
extends RefCounted
## Where each player last saw hostile forces (GDD 02 §2.9). A commander or
## band that walks out of sight leaves a contact behind: the hex it was last
## seen on, and when.
##   - Noted when a hostile force is in sight: at the start and end of a
##     turn, and after every moment of its movement. One seen walking out of
##     sight is noted on the hex it stepped to: it went that way.
##   - Dropped when its hex is in sight and the force is not there, or after
##     the map's contact_turns. A force that dies out of sight keeps its
##     contact until then: losing it would tell the player what they did not
##     see.
##   - What it holds is what an onlooker sees (R5Q9): whose it is, its kind,
##     and a commander's template. Never its army.
## Owner of OverworldState.contacts: player -> {key -> record}.

## Force kinds, as stored.
const COMMANDER: int = 0
const BAND: int = 1

## Record fields.
const TURN: int = 0
const KIND: int = 1
const ID: int = 2
const PLOT: int = 3
const PLAYER: int = 4
const TMPL: int = 5  ## commander template index, or band kind index


static func key(kind: int, id: int) -> int:
	return id * 2 + kind


## A moment of movement is over (SimEvent.at): every side notes the hostile
## forces that came into its sight, stepped within it or stepped out of it.
## Both the hexes before and after the moment count, for who looks and for
## who is looked at (OverworldSightLog.during), so two forces that step at
## once see the same whichever is listed first.
static func settle(s: OverworldState) -> void:
	if s.rules.contact_turns <= 0:
		return
	var looks := s.sight_log.during(s.events.at)
	var stepped := {}  # source key -> true
	var trod := {}  # force key -> its entries: the hexes it was on
	for e in looks:
		var k := OverworldSightLog.key_of(e)
		if e[OverworldSightLog.AT] == s.events.at:
			stepped[k] = true
		if e[OverworldSightLog.KIND] != OverworldSightLog.FEATURE:
			(trod.get_or_add(k, []) as Array).append(e)
	var players := OverworldVision.players(s)
	for k: int in trod:
		var e: PackedInt64Array = trod[k][0]
		var force := _force(s, COMMANDER if e[OverworldSightLog.KIND] == OverworldSightLog.COMMANDER else BAND, e[OverworldSightLog.ID])
		if force.is_empty():
			continue
		var watchers := {}
		for by in looks:
			if (stepped.has(k) or stepped.has(OverworldSightLog.key_of(by))) and not watchers.has(by[OverworldSightLog.PLAYER]) \
					and s.hostile(by[OverworldSightLog.PLAYER], force[PLAYER]) and _sees(s, by, trod[k]):
				watchers[by[OverworldSightLog.PLAYER]] = true
		for player: int in players:
			for who: int in watchers:
				if not s.hostile(player, who):
					_note(s, player, force)
					break


## Notes every hostile force in `mask` (what the player sees now), and drops
## the contacts it disproves and those too old.
static func update(s: OverworldState, player: int, mask: PackedByteArray) -> void:
	if s.rules.contact_turns <= 0:
		return
	for f in _forces(s):
		if mask[f[PLOT]] == 1 and s.hostile(player, f[PLAYER]):
			_note(s, player, f)
	var known: Dictionary = s.contacts.get(player, {})
	for k: int in known.keys():
		var c: PackedInt64Array = known[k]
		var here := _force(s, c[KIND], c[ID])
		var there: bool = not here.is_empty() and here[PLOT] == c[PLOT]
		if s.turn - c[TURN] >= s.rules.contact_turns or (mask[c[PLOT]] == 1 and not there):
			known.erase(k)
	if known.is_empty():
		s.contacts.erase(player)


## The contacts the lookers hold on hexes out of their sight (`mask`), the
## newest of each force: [{"kind" ("commander" or "band"), "id", "player",
## "tmpl", "plot", "turn"}], by kind and ID.
static func view(s: OverworldState, lookers: PackedInt64Array, mask: PackedByteArray) -> Array:
	var best := {}
	for looker in lookers:
		var known: Dictionary = s.contacts.get(looker, {})
		for k: int in known:
			var c: PackedInt64Array = known[k]
			if mask[c[PLOT]] == 0 and (not best.has(k) or (best[k] as PackedInt64Array)[TURN] < c[TURN]):
				best[k] = c
	var keys: Array = best.keys()
	keys.sort()
	var out := []
	for k: int in keys:
		var c: PackedInt64Array = best[k]
		out.append({"kind": String(_stat_kind(c[KIND])), "id": c[ID], "player": c[PLAYER], "tmpl": c[TMPL],
			"plot": c[PLOT], "turn": c[TURN]})
	return out


static func _note(s: OverworldState, player: int, force: PackedInt64Array) -> void:
	if not s.contacts.has(player):
		s.contacts[player] = {}
	s.contacts[player][key(force[KIND], force[ID])] = force


## Whether the source of log entry `by` sees any of the hexes of `trod`.
static func _sees(s: OverworldState, by: PackedInt64Array, trod: Array) -> bool:
	for e: PackedInt64Array in trod:
		if Hex.plot_distance(by[OverworldSightLog.PLOT], e[OverworldSightLog.PLOT], s.rules.width) <= by[OverworldSightLog.SIGHT]:
			return true
	return false


## Every commander and band now, as records of this turn.
static func _forces(s: OverworldState) -> Array[PackedInt64Array]:
	var out: Array[PackedInt64Array] = []
	for row in s.commanders.count():
		out.append(_force(s, COMMANDER, s.commanders.id_at(row)))
	for row in s.detachments.count():
		out.append(_force(s, BAND, s.detachments.id_at(row)))
	return out


## One force as a record of this turn, empty when it is gone.
static func _force(s: OverworldState, kind: int, id: int) -> PackedInt64Array:
	if kind == COMMANDER:
		var c := s.commanders
		var row := c.row_of(id)
		return PackedInt64Array() if row < 0 else PackedInt64Array([s.turn, kind, id, c.plot[row], c.player[row], c.tmpl[row]])
	var d := s.detachments
	var row := d.row_of(id)
	return PackedInt64Array() if row < 0 else PackedInt64Array([s.turn, kind, id, d.plot[row], d.player[row], OverworldStats.band_of(s, row)])


static func _stat_kind(kind: int) -> StringName:
	return OverworldStats.COMMANDER if kind == COMMANDER else OverworldStats.BAND
