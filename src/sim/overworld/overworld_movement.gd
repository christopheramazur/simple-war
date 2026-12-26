class_name OverworldMovement
extends RefCounted
## Resolves every planned route at once (GDD 02 §2.9).
##
## Movement runs in movement-point "time": a commander enters each hex of its
## route when it has spent that hex's cumulative cost, so whoever gets there
## first arrives first. Entries are processed in (time, commander ID, step)
## order. A commander stops on entering a hex that:
##   - is already a battle tile (it joins that engagement, R4Q13);
##   - has a neutral guard (an engagement starts, R4Q14, R6Q11);
##   - holds a hostile commander at that moment, including one just about to
##     leave it: both stop and engage. Two commanders swapping hexes at the
##     same instant therefore meet. Full chase and intercept (R3Q22) is still
##     to be specified;
##   - holds a hostile detachment (a garrison must be engaged first, R7Q8).
## Drop-offs (R4Q13, R5Q9) are entries on the same timeline: after the
## planned route step (or before moving), at that time plus the movement
## cost of the hex 1 off the route if it is dropped there; later steps come
## that much later. A commander in an engagement by then drops nothing. A
## detachment dropped where it must fight starts or joins an engagement.
## Convoys (Convoys) walk their planned paths on the same timeline, after
## commanders at equal times; they stop where an engagement starts or is
## joined, and on reaching their commander. A convoy sent to a commander
## walks to where that commander's route ends, and a commander that enters
## the hex of a convoy sent to it picks it up there and carries on.
## Afterwards Convoys.settle runs.
## Every commander on a hex where an engagement starts or is joined stops
## there. A commander that passes through or ends on an unguarded hex takes
## its controllable features (R6Q14, R7Q8).
## Claims: a commander also takes, without entering, the unowned sites and
## caches within its claim radius (OverworldStats.claim_of) of every hex it
## enters, and of the one it stands on when movement ends. Not a hex with a
## guard, a battle or hostile squads on it, nor one within the claim radius
## of a hostile commander that is free: then someone has to step onto it.
## Claims are settled once everyone who enters a hex at that moment has, so
## it never matters who is worked out first.
## Every event says when it happened (SimEvent.at), in points spent.
## Banking (R6Q11): a commander whose route was cut short by an engagement
## banks 50% of its unused points, capped at one turn's worth, for next turn
## only; everyone else's bank expires.

const BANK_PCT: int = 50


static func resolve(s: OverworldState) -> void:
	var c := s.commanders
	# [time, 0, commander ID, order]: order 2i+2 enters route step i, 2i+3
	# is a drop-off after step i, 1 a drop-off before moving.
	# [time, 1, convoy ID, step index]: a convoy enters its path's step.
	var steps := []
	var moving := {}       # commander ID -> still following its route
	var last := {}         # commander ID -> index of its last reachable step
	var at_step := {}      # commander ID -> index of the last step entered
	var spent := {}        # commander ID -> points spent so far
	var cut := {}          # commander ID -> stopped by an engagement
	var ids: Array = s.routes.keys()
	for cid: int in s.drops:
		if not s.routes.has(cid):
			ids.append(cid)
	ids.sort()
	for cid: int in ids:
		var row := c.row_of(cid)
		if row < 0 or c.engagement[row] >= 0:
			continue
		var route: PackedInt64Array = s.routes.get(cid, PackedInt64Array())
		var drop: Dictionary = s.drops.get(cid, {})
		var budget := Commanders.budget(s, row)
		var t := 0
		var at := c.plot[row]
		if int(drop.get("step", -2)) == -1:
			t = _plan_drop(s, cid, at, drop, t, budget, 1, steps)
		for i in route.size():
			var cost := s.move_cost(route[i])
			# Routes were valid when set; stop at a step that no longer is.
			if cost < 0 or not Hex.adjacent(at, route[i], s.rules.width) or t + cost > budget:
				break
			t += cost
			steps.append([t, 0, cid, 2 * i + 2])
			last[cid] = i
			at = route[i]
			if int(drop.get("step", -2)) == i:
				t = _plan_drop(s, cid, at, drop, t, budget, 2 * i + 3, steps)
		moving[cid] = last.has(cid)
		spent[cid] = 0
	var paths := {}        # convoy ID -> plots it plans to enter
	var convoying := {}    # convoy ID -> still following its path
	var masks := {}
	var costs := {}
	for did in Convoys.ids(s):
		if s.detachments.get_value(did, &"engagement") >= 0:
			continue
		var pl: Array = Convoys.plan(s, did, masks, costs)
		paths[did] = pl[0]
		convoying[did] = not (pl[0] as PackedInt64Array).is_empty()
		for i in (pl[0] as PackedInt64Array).size():
			steps.append([(pl[1] as PackedInt64Array)[i], 1, did, i])
	steps.sort_custom(func(a: Array, b: Array) -> bool:
		for k in 4:
			if a[k] != b[k]:
				return a[k] < b[k]
		return false)
	var entered := PackedInt64Array()  # commanders that entered a hex at this moment
	for st: Array in steps:
		if st[0] != s.events.at:
			_claim(s, entered)
			OverworldContacts.settle(s)
			entered.clear()
			s.events.at = st[0]
		if st[1] == 1:
			_convoy_step(s, st[2], paths[st[2]], st[3], moving, cut, last, at_step, convoying)
			continue
		var cid: int = st[2]
		var order: int = st[3]
		if order % 2 == 1:
			var drop_at: int = s.drops[cid]["plot"]
			var did := _drop(s, cid)
			if did >= 0:
				spent[cid] = st[0]
				if _engages(s, s.detachments.get_value(did, &"player"), drop_at):
					_stop_all(s, drop_at, moving, cut, last, at_step, convoying)
			continue
		if not moving.get(cid, false):
			continue
		var i := (order - 2) / 2
		var to: int = (s.routes[cid] as PackedInt64Array)[i]
		var row := c.row_of(cid)
		var from := c.plot[row]
		c.set_value(cid, &"plot", to)
		spent[cid] = st[0]
		at_step[cid] = i
		s.events.push(&"commander_moved", {"commander": cid, "player": c.player[row], "tmpl": c.tmpl[row], "from": from, "to": to}, s.tick)
		if _engages(s, c.player[row], to):
			c.set_value(cid, &"entry", from)  # the edge a late joiner lands on (U1Q36)
			_stop_all(s, to, moving, cut, last, at_step, convoying)
		else:
			arrive(s, row, to)
			for did in Detachments.at(s, to):
				if s.detachments.get_value(did, &"dest_commander") == cid and Convoys.deliver(s, did):
					convoying[did] = false
			if i == last[cid]:
				moving[cid] = false  # route finished: being engaged later is not a cut plan
			entered.append(cid)
		OverworldVision.look(s, OverworldStats.COMMANDER, cid)
	var everyone := c.ids()
	everyone.sort()
	_claim(s, everyone)  # those who stood still too
	OverworldContacts.settle(s)
	Convoys.settle(s)
	for row in c.count():
		var cid := c.id_at(row)
		var bank := 0
		if cut.has(cid):
			var unused := Commanders.budget(s, row) - int(spent[cid])
			bank = mini(unused * BANK_PCT / 100, OverworldStats.movement_of(s, OverworldStats.COMMANDER, cid))
		c.set_value(cid, &"banked", bank)


## Schedules a drop-off after time t at the commander's hex `at`: on it,
## or on a passable hex next to it for that hex's movement cost, if the
## budget allows. Returns the time after it.
static func _plan_drop(s: OverworldState, cid: int, at: int, drop: Dictionary, t: int, budget: int, order: int, steps: Array) -> int:
	var p: int = drop["plot"]
	var cost := 0
	if p != at:
		cost = s.move_cost(p)
		if cost < 0 or not Hex.adjacent(at, p, s.rules.width) or t + cost > budget:
			return t
	steps.append([t + cost, 0, cid, order])
	return t + cost


## Performs a commander's planned drop-off unless it is held in an
## engagement. Returns the detachment ID or -1.
static func _drop(s: OverworldState, cid: int) -> int:
	var row := s.commanders.row_of(cid)
	if row < 0 or s.commanders.engagement[row] >= 0:
		return -1
	var p: int = s.drops[cid]["plot"]
	var did := Detachments.drop(s, cid, p)
	if did >= 0:
		OverworldVision.look(s, OverworldStats.BAND, did)
	return did


## Everyone moving on plot p stops there. Stopping on the route's last hex
## is arriving, not a cut plan.
static func _stop_all(s: OverworldState, p: int, moving: Dictionary, cut: Dictionary, last: Dictionary, at_step: Dictionary, convoying: Dictionary) -> void:
	for other in Commanders.at(s, p):
		if moving.get(other, false):
			moving[other] = false
			if int(at_step.get(other, -1)) < int(last[other]):
				cut[other] = true
	for did in Detachments.at(s, p):
		convoying[did] = false


## A convoy enters step i of its path: it may be intercepted there, or
## reach its commander.
static func _convoy_step(s: OverworldState, did: int, path: PackedInt64Array, i: int, moving: Dictionary, cut: Dictionary, last: Dictionary, at_step: Dictionary, convoying: Dictionary) -> void:
	if not convoying.get(did, false) or not s.detachments.is_alive(did):
		return
	var d := s.detachments
	var row := d.row_of(did)
	var player := d.player[row]
	var from := d.plot[row]
	var to := path[i]
	d.set_value(did, &"plot", to)
	s.events.push(&"convoy_moved", {"detachment": did, "player": player, "from": from, "to": to}, s.tick)
	OverworldVision.look(s, OverworldStats.BAND, did)
	if Detachments.squads_of(s, did).is_empty() and WarChest.seize(s, did, to):
		convoying[did] = false
	elif _engages(s, player, to):
		_stop_all(s, to, moving, cut, last, at_step, convoying)
	elif d.dest_commander[row] >= 0 and Convoys.deliver(s, did):
		convoying[did] = false
	elif i == path.size() - 1:
		convoying[did] = false


## Starts or joins an engagement if forces of `player` arriving on plot p
## must fight there, and pulls every commander and detachment on the hex
## into it. Returns whether there is one now.
static func _engages(s: OverworldState, player: int, p: int) -> bool:
	var c := s.commanders
	var kinds := 0
	if not s.guard_at(p).is_empty():
		kinds |= OverworldEngagements.GUARD
	var here := Commanders.at(s, p)
	for other in here:
		if s.hostile(player, c.player[c.row_of(other)]):
			kinds |= OverworldEngagements.COMMANDERS
	var held := PackedInt64Array()
	for did in Detachments.at(s, p):
		if not Detachments.squads_of(s, did).is_empty():
			held.append(did)  # a chest with no squads is seized, not fought
	for did in held:
		if s.hostile(player, s.detachments.get_value(did, &"player")):
			kinds |= OverworldEngagements.DETACHMENTS
	var eid := s.engagement_at(p)
	if eid < 0 and kinds == 0:
		return false
	var e := s.engagements
	if eid < 0:
		eid = e.spawn({&"plot": p, &"kinds": kinds, &"turn": s.turn})
		s.events.push(&"engagement_started", {"engagement": eid, "plot": p, "kinds": kinds}, s.tick)
	else:
		e.set_value(eid, &"kinds", e.kinds[e.row_of(eid)] | kinds)
	for other in here:
		var orow := c.row_of(other)
		if c.engagement[orow] != eid:
			c.set_value(other, &"engagement", eid)
			s.events.push(&"commander_engaged", {"commander": other, "engagement": eid, "plot": p}, s.tick)
			OverworldBattleforce.deploy(s, other, eid)
	for did in held:
		if s.detachments.get_value(did, &"engagement") != eid:
			Detachments.deploy(s, did, eid)
	return true


## A commander on an unguarded hex takes its controllable features, picks
## up its caches (stable outcomes, R6Q14) and seizes hostile chests left
## without squads.
static func arrive(s: OverworldState, row: int, p: int) -> void:
	_take(s, row, p, false)
	for did in Detachments.at(s, p):
		WarChest.seize(s, did, p)


## Commanders that are free take what they can claim around where they stand.
static func _claim(s: OverworldState, ids: PackedInt64Array) -> void:
	for cid in ids:
		var row := s.commanders.row_of(cid)
		if row < 0 or s.commanders.engagement[row] >= 0:
			continue
		var radius := OverworldStats.claim_of(s, cid)
		if radius <= 0:
			continue
		for p in Hex.within(s.commanders.plot[row], radius, s.rules.width, s.rules.height):
			if has_claim(s, p) and not claim_contested(s, s.commanders.player[row], p):
				_take(s, row, p, true)


## Whether plot p holds something to claim from beside it: an unowned site or
## a cache, unguarded and with no battle on it.
static func has_claim(s: OverworldState, p: int) -> bool:
	var any := false
	for fr in s.features_at(p):
		any = any or claimable(s.rules, s.features.tmpl[fr], s.features.owner[fr])
	return any and s.guard_at(p).is_empty() and s.engagement_at(p) < 0


## Whether a feature of template t held by `owner` can be claimed.
static func claimable(r: OverworldRules, t: int, owner: int) -> bool:
	return (r.hf_controllable[t] == 1 and owner == 0) or r.hf_cache_value[t] > 0 or not r.hf_items[t].is_empty()


## Whether a commander of `player` takes it by entering its hex: a cache, or a
## site that is nobody's or an enemy's. An ally keeps what it holds.
static func takeable(s: OverworldState, t: int, owner: int, player: int) -> bool:
	return claimable(s.rules, t, owner) or (s.rules.hf_controllable[t] == 1 and s.hostile(player, owner))


## Whether a free hostile commander is as close to claiming plot p, or
## hostile squads stand on it. With `seen` (1 per plot in sight) only the
## commanders standing there count.
static func claim_contested(s: OverworldState, player: int, p: int, seen: PackedByteArray = PackedByteArray()) -> bool:
	var c := s.commanders
	for row in c.count():
		if c.engagement[row] < 0 and s.hostile(player, c.player[row]) and (seen.is_empty() or seen[c.plot[row]] == 1) \
				and Hex.plot_distance(c.plot[row], p, s.rules.width) <= OverworldStats.claim_of(s, c.id_at(row)):
			return true
	return OverworldOwnerActions.contested(s, player, p)


## The commander's player takes plot p's controllable features that are nobody's
## or an enemy's (with `unowned` only nobody's) and the commander picks up its
## caches.
static func _take(s: OverworldState, row: int, p: int, unowned: bool) -> void:
	var player := s.commanders.player[row]
	var f := s.features
	var caches := PackedInt64Array()
	for fr in s.features_at(p):
		var t := f.tmpl[fr]
		var owner := f.owner[fr]
		if s.rules.hf_controllable[t] == 1 and (owner == 0 or (not unowned and s.hostile(player, owner))):
			var fid := f.id_at(fr)
			s.events.push(&"feature_captured", {"feature": fid, "feature_tmpl": t, "plot": p, "player": player, "from": owner}, s.tick)
			f.set_value(fid, &"owner", player)
			Convoys.on_captured(s, fid)
		if s.rules.hf_cache_value[t] > 0 or not s.rules.hf_items[t].is_empty():
			caches.append(f.id_at(fr))
	var cid := s.commanders.id_at(row)
	for fid in caches:
		var t := f.tmpl[f.row_of(fid)]
		var amount := s.rules.hf_cache_value[t]
		if amount > 0:
			s.events.push(&"cache_picked", {"commander": cid, "plot": p, "player": player, "feature": fid, "tmpl": t,
				"value": amount}, s.tick)
			s.add_value(player, amount, &"cache")
		if not s.rules.hf_items[t].is_empty():
			WarChest.pick_up(s, cid, fid)
		s.remove_feature(fid)


## Ends an engagement (its battle is over): commanders on it are free again.
static func end_engagement(s: OverworldState, eid: int) -> void:
	var c := s.commanders
	for row in c.count():
		if c.engagement[row] == eid:
			c.set_value(c.id_at(row), &"engagement", -1)
	var d := s.detachments
	for row in d.count():
		if d.engagement[row] == eid:
			d.set_value(d.id_at(row), &"engagement", -1)
	var erow := s.engagements.row_of(eid)
	if erow < 0:
		return
	OverworldBattleforce.release(s, eid)
	var p := s.engagements.plot[erow]
	s.engagements.despawn(eid)
	s.events.push(&"engagement_ended", {"engagement": eid, "plot": p}, s.tick)
