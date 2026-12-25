class_name OverworldOutlook
extends RefCounted
## What a plan would bring, worked out from what its player knows and nothing
## else: the rules of OverworldMovement applied to remembered and surveyed
## ground. It promises nothing about what the player cannot see.


## The sites and caches commander `cid` of `player` would take this turn along
## `route` (empty = it stays where it is; GDD 02 §2.9 Control and Claim):
## feature ID -> true, or false for a maybe: a site only made out from afar,
## which someone may hold, or one a hostile force in sight is as close to.
static func takes(s: OverworldState, player: int, cid: int, route: PackedInt64Array) -> Dictionary:
	var c := s.commanders
	var row := c.row_of(cid)
	if row < 0 or c.player[row] != player or c.engagement[row] >= 0:
		return {}
	var r := s.rules
	var mask := OverworldVision.sight(s, player)
	var radius := OverworldStats.claim_of(s, cid)
	var out := {}
	var stops := route if not route.is_empty() else PackedInt64Array([c.plot[row]])
	for p in stops:
		for q in Hex.within(p, radius, r.width, r.height):
			var entered := q == p and not route.is_empty()
			var entry := OverworldVision.known_entry(s, player, q, mask)
			if entry.is_empty() or _held_back(s, player, q, entry, mask):
				continue
			var open := entered or mask[q] == 0 or not OverworldMovement.claim_contested(s, player, q, mask)
			for i in range(1, entry.size(), 3):
				var t := entry[i + 1]
				var owner := entry[i + 2]
				var taken := OverworldMovement.takeable(r, t, owner, player) if entered \
					else OverworldMovement.claimable(r, t, maxi(owner, 0))
				if taken:
					var sure := open and (entered or owner != OverworldSurvey.UNKNOWN_OWNER)
					out[entry[i]] = sure or bool(out.get(entry[i], false))
	return out


## Whether a guard, a battle or hostile squads the player knows of keep plot p
## from being taken by whoever comes by.
static func _held_back(s: OverworldState, player: int, p: int, entry: PackedInt64Array, mask: PackedByteArray) -> bool:
	if s.engagement_at(p) >= 0:
		return true  # battles are public
	if mask[p] == 1:
		return not s.guard_at(p).is_empty() or OverworldOwnerActions.contested(s, player, p)
	for i in range(1, entry.size(), 3):
		# A site somebody holds has had its guard cleared.
		if entry[i + 2] <= 0 and not s.rules.hf_guard[entry[i + 1]].is_empty():
			return true
	return false
