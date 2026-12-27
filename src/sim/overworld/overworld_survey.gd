class_name OverworldSurvey
extends RefCounted
## Surveyed ground (GDD 02 §2.9, the fog's middle tier). A force makes out
## the lie of the land further than it can watch: up to its survey range
## beyond its sight (OverworldStats.survey) it learns which landmarks a hex
## holds, and so what the hex costs to enter.
##   - Landmarks only: features the content marks `landmark` (by default the
##     ones that change movement: forest, hills, water, roads). Everything
##     else on the hex (caches, camps, forces, who owns a site) stays unknown
##     until the hex is seen.
##   - Surveyed is not explored. The record lives in OverworldState.surveyed,
##     beside `memory`, and is dropped once the hex is seen; readers that
##     count explored hexes keep counting only `memory`.
##   - A hex is surveyed once: the record stands until the hex is seen.
##   - Allies share it, like sight.

## The owner of a surveyed site: nobody can tell from here.
const UNKNOWN_OWNER: int = -1


## Records what a force makes out around plot p for `player`'s side: hexes
## within `radius` that a player neither remembers nor has surveyed yet.
static func record(s: OverworldState, player: int, p: int, radius: int) -> void:
	var cells := Hex.within(p, radius, s.rules.width, s.rules.height)
	for ally: int in OverworldVision.players(s):
		if s.hostile(ally, player):
			continue
		var seen: Dictionary = s.memory.get(ally, {})
		var known: Dictionary = s.surveyed.get(ally, {})
		for q in cells:
			if not seen.has(q) and not known.has(q):
				known[q] = entry(s, q)
		if not known.is_empty():
			s.surveyed[ally] = known
		s.observed.touch(ally, cells)


## [turn, then (feature ID, template, UNKNOWN_OWNER) per landmark on plot p]:
## the shape of a memory record.
static func entry(s: OverworldState, p: int) -> PackedInt64Array:
	var e := PackedInt64Array([s.turn])
	var f := s.features
	for row in s.features_at(p):
		if s.rules.hf_landmark[f.tmpl[row]] == 1:
			e.append_array([f.id_at(row), f.tmpl[row], UNKNOWN_OWNER])
	return e


## Drops the records of hexes the player has now seen.
static func forget(s: OverworldState, player: int, cells: PackedInt64Array) -> void:
	s.observed.touch(player, cells)
	var known: Dictionary = s.surveyed.get(player, {})
	if known.is_empty():
		return
	for q in cells:
		known.erase(q)
	if known.is_empty():
		s.surveyed.erase(player)


## What the lookers have surveyed: plot -> record, for several the union,
## without the hexes any of them has explored (`mem`, their joint memory).
## Read-only for callers (one looker's is the state's own).
static func known_to(s: OverworldState, lookers: PackedInt64Array, mem: Dictionary) -> Dictionary:
	if lookers.size() == 1:
		return s.surveyed.get(lookers[0], {})
	var out := {}
	for looker in lookers:
		var known: Dictionary = s.surveyed.get(looker, {})
		for q: int in known:
			if not mem.has(q) and not out.has(q):
				out[q] = known[q]
	return out
