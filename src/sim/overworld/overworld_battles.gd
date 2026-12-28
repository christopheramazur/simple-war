class_name OverworldBattles
extends RefCounted
## Battles fought for overworld engagements (GDD 02 §2.2-2.4, R2Q1, R3Q3).
##
## Building: the battlefield is the first feature's `battlefield` on the hex,
## else the map's `battle_scenario`. Each player with squads deployed in the
## engagement is a side, ascending; the hex's neutral guards (if any) are the
## last side, as battle player NEUTRAL. Sides take the scenario's deployment
## areas in order. Overworld squads keep their losses (fewer units spawn).
## Reinforcing: any squad deployed in the engagement but not yet in the
## battle (a reinforcement planned this turn) is spawned at its side's
## deployment area before the next battle turn.
## Joining: a player who enters a battle tile after the battle began (§2.10
## Stopping) becomes a new side at the next Reveal. Its arrival area is
## fixed at the start of Planning (plan_arrivals, arrival_area) and shown to
## that player only. Where (sw-2080.1, U1Q36): a side whose commander stepped
## onto the battle tile from a neighbour (its entry, entry_dir) lands on the
## battlefield edge that direction points at (Hex.EDGE_OF_DIR), a strip of the
## first area's size. Joiners from opposite directions land on opposite
## edges, and two joiners on one edge share it (no seat order between them).
## A side with no entry (a dropped detachment, a commander already on the
## tile) keeps the old rule: whichever of these is farthest from every
## squad already fighting (first on a tie): the scenario's deployment areas,
## then a strip along the middle of the top edge, then the bottom edge. Each
## side is worked out alone, so joiners need no order between them. Its squads
## spread along the area, facing the middle of the field, unless placed.
## Joiners that share an area spread separately, so their squads may stand on
## one spot (squads may share ground, §2.14 of the Rules Spec).
## Placing: an arriving squad (joiner or reinforcement) may be placed at
## {x, y, facing} inside its area (place_error); it spawns there.
## Finishing: survivors carry their units alive back to their armies (those
## of a commander that left form a convoy rallied to it, R8Q3); the
## destroyed and the scattered are gone. A commander whose own squad is gone
## is defeated, and the rest of its army scatters. A detachment on the
## losing side of a decided battle scatters; one with no squads left is
## gone. A win over guards clears them for good. The engagement ends, and winners on the hex take its
## features and caches. An engagement with only one side is won unopposed.

## Battle player ID of neutral guards.
const NEUTRAL: int = 30


## The battlefield scenario for a battle on plot p.
static func battlefield(s: OverworldState, p: int) -> String:
	for row in s.features_at(p):
		var b := s.rules.hf_battlefield[s.features.tmpl[row]]
		if not b.is_empty():
			return b
	return s.rules.battle_scenario


## Builds the battle for engagement eid, or returns null when it has fewer
## than two sides (then `finish_unopposed` applies). Errors go to `errors`.
static func build(t: TemplateTable, hash_hex: String, s: OverworldState, eid: int, context_id: int, seed_value: int, errors: PackedStringArray) -> OverworldBattle:
	var e := s.engagements
	var p := e.plot[e.row_of(eid)]
	var groups := _groups(s, eid)
	var guards := s.guard_at(p)
	if groups.size() + (0 if guards.is_empty() else 1) < 2:
		return null
	var scenario := battlefield(s, p)
	var br := BattleRules.compile(t, scenario, hash_hex)
	if not br.is_valid():
		errors.append("battlefield '%s': %s" % [scenario, "; ".join(br.errors)])
		return null
	var areas := br.sides.duplicate()
	var sides: Array[Dictionary] = []
	var owned := []
	var players: Array = groups.keys()
	players.sort()
	for pl: int in players:
		var sq := PackedInt64Array()
		var alive := PackedInt64Array()
		var gear := []
		for id: int in groups[pl]:
			sq.append(br.squad_index(s.rules.squad_ids[s.squads.get_value(id, &"tmpl")]))
			alive.append(s.squads.get_value(id, &"alive"))
			gear.append(WarChest.gear(s, id, s.squads.get_value(id, &"alive")))
		var side := _side(areas, sides.size(), pl, sq, alive)
		side["gear"] = gear
		sides.append(side)
		owned.append(groups[pl])
	if not guards.is_empty():
		var sq := PackedInt64Array()
		for g in guards:
			sq.append(br.squad_index(g))
		sides.append(_side(areas, sides.size(), NEUTRAL, sq, PackedInt64Array()))
		owned.append([])
	br.sides = sides
	var b := OverworldBattle.new()
	b.engagement = eid
	b.plot = p
	b.context_id = context_id
	b.scenario = scenario
	b.rules = br
	b.areas = areas
	b.state = BattleState.new(context_id, br, seed_value)
	b.state.deploying = br.deployment_open
	for i in sides.size():
		var ids := BattleSetup.deploy_side(b.state, sides[i])
		var mine: Array = owned[i]
		for j in ids.size():
			b.links[ids[j]] = mine[j] if j < mine.size() else -1
	Centroids.update(b.state)
	VisionSystem.new().run(b.state)
	b.state.turn_log.append_array(b.state.events.drain())
	s.events.push(&"battle_started", {"engagement": eid, "plot": p, "scenario": scenario}, s.tick)
	return b


static func _side(areas: Array, i: int, player: int, squads: PackedInt64Array, alive: PackedInt64Array) -> Dictionary:
	var a: Dictionary = areas[i % areas.size()]
	return {"player": player, "facing": a["facing"], "deploy": (a["deploy"] as PackedInt64Array).duplicate(),
		"squads": squads, "alive": alive}


## Overworld squads deployed in eid, by owning player (through their
## commander or detachment).
static func _groups(s: OverworldState, eid: int) -> Dictionary:
	var out := {}
	for id in OverworldBattleforce.deployed_in(s, eid):
		var pl := OverworldArmies.player_of(s, id)
		if not out.has(pl):
			out[pl] = []
		(out[pl] as Array).append(id)
	return out


## Spawns reinforcements: squads deployed in the engagement but not yet in
## the battle, at their side's deployment area (or where placed, `b.places`).
## Players not yet a side join at their arrival area: the one fixed at Planning
## start (`b.arrivals`, plan_arrivals) if there is one, else worked out now the
## same way. Every area is worked out before any side joins, so no joiner's
## area depends on another's (joiners may share one).
static func reinforce(s: OverworldState, b: OverworldBattle) -> void:
	var fresh := arriving(s, b)
	var joining := {}  # player -> how many of its squads arrive
	for id: int in fresh:
		var pl := OverworldArmies.player_of(s, id)
		if not b.state.players.has(pl):
			joining[pl] = int(joining.get(pl, 0)) + 1
	var joiners: Array = joining.keys()
	joiners.sort()
	var areas := {}  # player -> its arrival area
	for pl: int in joiners:
		var a: Dictionary = b.arrivals.get(pl, {})
		areas[pl] = a if not a.is_empty() else arrival_area(b, entry_dir(s, b, pl))
	for pl: int in joiners:
		_join(s, b, pl, areas[pl])
	var placed := {}  # player -> squads of a joining side placed so far
	for id: int in fresh:
		var pl := OverworldArmies.player_of(s, id)
		var side := {}
		for sd in b.rules.sides:
			if sd["player"] == pl:
				side = sd
		if side.is_empty():
			continue
		var d: PackedInt64Array = side["deploy"]
		var st := b.rules.squad_index(s.rules.squad_ids[s.squads.get_value(id, &"tmpl")])
		var rects := arrival_rects(s, b, pl, id)
		var alive := s.squads.get_value(id, &"alive")
		var i := int(placed.get(pl, 0))
		placed[pl] = i + 1
		var facing: int = side["facing"]
		var spot := default_spot(d, i, int(joining.get(pl, 0)), facing)
		var pc: Dictionary = b.places.get(id, {})
		if not pc.is_empty():
			var at := PackedInt64Array()
			var pr := _rect_holding(rects, int(pc["x"]), int(pc["y"]))
			if not pr.is_empty():
				at = BattleDeploy.open_point_in(b.rules, st, int(pc["x"]), int(pc["y"]), pr)
			if not at.is_empty():
				spot = at
				facing = int(pc["facing"]) & Fixed.ANGLE_MASK
		var bid := BattleSetup.spawn_squad(b.state, pl, st, spot[0], spot[1], facing, alive,
			WarChest.gear(s, id, alive))
		b.links[bid] = id
		s.events.push(&"squad_reinforced", {"engagement": b.engagement, "plot": b.plot, "squad": id, "tmpl": s.squads.get_value(id, &"tmpl"), "player": pl}, s.tick)
	b.arrivals = {}
	b.places = {}
	Centroids.update(b.state)


## Overworld squads deployed in b's engagement but not yet in the battle
## (they arrive at the next Reveal), in deployment order.
static func arriving(s: OverworldState, b: OverworldBattle) -> Array:
	var linked := {}
	for bid: int in b.links:
		linked[b.links[bid]] = true
	var out := []
	for id in OverworldBattleforce.deployed_in(s, b.engagement):
		if not linked.has(id):
			out.append(id)
	return out


## The automatic place [x, y] of the i-th arriving squad in area d: the
## centre, or for a joining side (`joining` = how many of its squads
## arrive, 0 for an existing side) spread evenly along the area's long axis,
## from the side's own left (BattleSetup.deal).
static func default_spot(d: PackedInt64Array, i: int, joining: int, facing: int) -> PackedInt64Array:
	var x := d[0] + d[2] / 2
	var y := d[1] + d[3] / 2
	if joining > 0:
		if d[2] > d[3]:
			x = d[0] + BattleSetup.deal(d[2], i, joining, facing == Fixed.ANGLE_HALF >> 1)
		else:
			y = d[1] + BattleSetup.deal(d[3], i, joining, facing == Fixed.ANGLE_HALF)
	return PackedInt64Array([x, y])


## Players with squads arriving in b who are not yet a side, ascending.
static func joiners(s: OverworldState, b: OverworldBattle) -> Array:
	var seen := {}
	for id: int in arriving(s, b):
		var pl := OverworldArmies.player_of(s, id)
		if not b.state.players.has(pl):
			seen[pl] = true
	var out: Array = seen.keys()
	out.sort()
	return out


## Fixes the arrival area of every player about to join b (called at the
## start of Planning, so the area shown in Planning is the one used at
## Reveal). Each joiner is worked out on its own, so the order of joiners does
## not matter. Clears placements left from an earlier Planning.
static func plan_arrivals(s: OverworldState, b: OverworldBattle) -> void:
	b.arrivals = {}
	for pl: int in joiners(s, b):
		b.arrivals[pl] = arrival_area(b, entry_dir(s, b, pl))
	b.places = {}


## The area `player`'s arriving squads land in ({facing, deploy}): its
## side's deployment area, else its planned arrival area (computed now if
## none was planned), else {} when it has nothing arriving.
##
## A side already in the battle also gets "flank" (its flank strip, see
## flank_area) once the ruleset's flank_reserve_turn has come.
static func arrival_area_of(s: OverworldState, b: OverworldBattle, player: int) -> Dictionary:
	for sd in b.rules.sides:
		if sd["player"] == player:
			var out := {"facing": sd["facing"], "deploy": (sd["deploy"] as PackedInt64Array).duplicate()}
			var fl := flank_area(b, player)
			if not fl.is_empty():
				out["flank"] = fl
			return out
	if b.arrivals.has(player):
		return b.arrivals[player]
	if not joiners(s, b).has(player):
		return {}
	return arrival_area(b, entry_dir(s, b, player))


## Whether flank reserves are open in b: the ruleset's flank_reserve_turn is
## set and the turn being planned (state.turn + 1) has reached it.
static func flank_open(b: OverworldBattle) -> bool:
	return b.rules.flank_reserve_turn > 0 and b.state.turn + 1 >= b.rules.flank_reserve_turn


## The flank strip of `player`'s side in b ([x, y, w, h], fixed), or empty
## when flank reserves are not open or the player is not a side (sw-2080.3).
## Of the two edge strips across the side's own (top and bottom for a side on
## the west or east edge, else west and east), the one whose centre is nearer
## the centre of the enemy squads (the first on a tie, or with no enemy).
static func flank_area(b: OverworldBattle, player: int) -> PackedInt64Array:
	if not flank_open(b):
		return PackedInt64Array()
	var own := PackedInt64Array()
	for sd in b.rules.sides:
		if sd["player"] == player:
			own = sd["deploy"]
	if own.is_empty():
		return own
	var fw := b.rules.width * Fixed.ONE
	var fh := b.rules.height * Fixed.ONE
	var options: Array = (b.areas if not b.areas.is_empty() else b.rules.sides)
	var first: PackedInt64Array = options[0]["deploy"]
	var edges: Array = [&"top", &"bottom"] if own[3] >= own[2] else [&"west", &"east"]
	var bq := b.state.squads
	var sx := 0
	var sy := 0
	var n := 0
	for row in bq.count():
		if bq.is_active(row) and bq.alive[row] > 0 and bq.destroyed[row] == 0 and bq.player[row] != player:
			sx += bq.cx[row]
			sy += bq.cy[row]
			n += 1
	var best := PackedInt64Array()
	var best_d := -1
	for e: StringName in edges:
		var d: PackedInt64Array = _edge_strip(first, fw, fh, e)["deploy"]
		var gap := 0 if n == 0 else Fixed.distance(d[0] + d[2] / 2, d[1] + d[3] / 2, sx / n, sy / n)
		if best_d < 0 or gap < best_d:
			best_d = gap
			best = d
	return best.duplicate()


## The rects squad `id` of `player` may be placed in when it arrives in b: its
## arrival area, reaching the squad's deploy_forward_m farther forward, then
## its side's flank strip once open (sw-2080.3). Empty when it has no area.
static func arrival_rects(s: OverworldState, b: OverworldBattle, player: int, id: int) -> Array:
	var a := arrival_area_of(s, b, player)
	if a.is_empty():
		return []
	var st := b.rules.squad_index(s.rules.squad_ids[s.squads.get_value(id, &"tmpl")])
	var reach := b.rules.sq_deploy_forward[st] if st >= 0 and st < b.rules.sq_deploy_forward.size() else 0
	var out := [BattleDeploy.forward(b.rules, a["deploy"], int(a["facing"]), reach)]
	if a.has("flank"):
		out.append(a["flank"])
	return out


## The first of `rects` holding (x, y) (fixed, edges included), or empty.
static func _rect_holding(rects: Array, x: int, y: int) -> PackedInt64Array:
	for r: PackedInt64Array in rects:
		if x >= r[0] and y >= r[1] and x <= r[0] + r[2] and y <= r[1] + r[3]:
			return r
	return PackedInt64Array()


## Why `place` ({x, y, facing}: ints, fixed and binary angle) can't be where
## squad `id` of `player` arrives in b, or "" if it can: inside one of its
## arrival_rects and on or near a cell the squad can enter there.
static func place_error(s: OverworldState, b: OverworldBattle, player: int, id: int, place: Variant) -> String:
	if typeof(place) != TYPE_DICTIONARY:
		return "placement must be a dictionary"
	for k in ["x", "y", "facing"]:
		if typeof((place as Dictionary).get(k)) != TYPE_INT:
			return "%s must be an int" % k
	if not s.squads.is_alive(id):
		return "unknown squad"
	var rects := arrival_rects(s, b, player, id)
	if rects.is_empty():
		return "no arrival area"
	var x: int = place["x"]
	var y: int = place["y"]
	var r := _rect_holding(rects, x, y)
	if r.is_empty():
		return "outside the arrival area"
	var st := b.rules.squad_index(s.rules.squad_ids[s.squads.get_value(id, &"tmpl")])
	if BattleDeploy.open_point_in(b.rules, st, x, y, r).is_empty():
		return "no cell the squad can enter in the arrival area"
	return ""


## Where a side joining b arrives ({facing, deploy}). With `entry` (the
## Hex.DIRS direction its commander stepped in from, see entry_dir) it lands on
## the strip along the edge that direction points at (sw-2080.1, U1Q36).
## Without one: whichever of these is farthest from every squad already
## fighting (first on a tie): the scenario's deployment areas, then a strip of
## the same size along the middle of the top edge, then the bottom edge. Other
## joiners are not counted, so two joiners may get the same area.
static func arrival_area(b: OverworldBattle, entry: int = -1) -> Dictionary:
	var fw := b.rules.width * Fixed.ONE
	var fh := b.rules.height * Fixed.ONE
	var options: Array = (b.areas if not b.areas.is_empty() else b.rules.sides).duplicate()
	var first: PackedInt64Array = options[0]["deploy"]
	if entry >= 0:
		return _edge_strip(first, fw, fh, Hex.EDGE_OF_DIR[entry])
	var bq := b.state.squads
	var pts := []
	for row in bq.count():
		if bq.is_active(row) and bq.alive[row] > 0 and bq.destroyed[row] == 0:
			pts.append([bq.cx[row], bq.cy[row]])
	var best := {}
	var best_gap := -1
	options.append(_edge_strip(first, fw, fh, &"top"))
	options.append(_edge_strip(first, fw, fh, &"bottom"))
	for a: Dictionary in options:
		var d: PackedInt64Array = a["deploy"]
		var gap := 1 << 62
		for pt: Array in pts:
			gap = mini(gap, Fixed.distance(d[0] + d[2] / 2, d[1] + d[3] / 2, pt[0], pt[1]))
		if gap > best_gap:
			best_gap = gap
			best = a
	return {"facing": best["facing"], "deploy": (best["deploy"] as PackedInt64Array).duplicate()}


## A strip of the first area's size along one battlefield edge ("top",
## "bottom", "west" or "east"), facing into the field. Top and bottom keep the
## strip the farthest rule has always used: the first area turned a quarter.
static func _edge_strip(first: PackedInt64Array, fw: int, fh: int, edge: StringName) -> Dictionary:
	if edge == &"top" or edge == &"bottom":
		var w := mini(first[3], fw)
		var h := mini(first[2], fh / 2)
		var inset := mini(first[0], fh / 4)  # as far in from the edge as the first area is
		var y := inset if edge == &"top" else fh - inset - h
		var facing := Fixed.atan2(Fixed.ONE, 0) if edge == &"top" else Fixed.atan2(-Fixed.ONE, 0)
		return {"facing": facing, "deploy": PackedInt64Array([(fw - w) / 2, y, w, h])}
	var l := mini(first[3], fh)
	var d := mini(first[2], fw / 2)
	var x := 0 if edge == &"west" else fw - d
	var facing := Fixed.atan2(0, Fixed.ONE) if edge == &"west" else Fixed.atan2(0, -Fixed.ONE)
	return {"facing": facing, "deploy": PackedInt64Array([x, (fh - l) / 2, d, l])}


## The Hex.DIRS direction, seen from the battle tile, that the commander of
## `player` stepped in from to join b (its `entry`, sw-2080.1). -1 when no
## commander of the player entered by a step: a side already there at the
## start, or one whose squads came by a detachment.
static func entry_dir(s: OverworldState, b: OverworldBattle, player: int) -> int:
	var c := s.commanders
	for other in Commanders.at(s, b.plot):
		var row := c.row_of(other)
		if c.player[row] == player and c.engagement[row] == b.engagement and c.entry[row] >= 0:
			return Hex.dir_of(b.plot, c.entry[row], s.rules.width)
	return -1


## Makes `pl` a side of a battle already running, arriving at area `a`.
static func _join(s: OverworldState, b: OverworldBattle, pl: int, a: Dictionary) -> void:
	b.rules.sides.append({"player": pl, "facing": a["facing"], "deploy": (a["deploy"] as PackedInt64Array).duplicate(),
		"squads": PackedInt64Array(), "alive": PackedInt64Array()})
	b.state.players.append(pl)
	b.state.players.sort()
	b.state.influence[pl] = 0
	b.state.value_score[pl] = 0
	s.events.push(&"battle_joined", {"engagement": b.engagement, "plot": b.plot, "player": pl}, s.tick)


## Applies a finished battle's result to the overworld and ends the
## engagement.
static func finish(s: OverworldState, b: OverworldBattle) -> void:
	var res := b.state.result
	var bq := b.state.squads
	var winner: int = res["winner"]
	var bids: Array = b.links.keys()
	bids.sort()
	var left := {}  # commander that left the battle -> its surviving squads
	var lost := {}  # player -> templates of its squads destroyed here
	var nth := {}  # beside it: which of their kind (OverworldNames)
	for bid: int in bids:
		var id: int = b.links[bid]
		if id < 0 or s.squads.row_of(id) < 0:
			continue
		var row := bq.row_of(bid)
		if row < 0 or bq.destroyed[row] == 1 or bq.alive[row] <= 0:
			var pl := OverworldArmies.player_of(s, id)
			var gone: PackedStringArray = lost.get(pl, PackedStringArray())
			gone.append(s.rules.squad_ids[s.squads.get_value(id, &"tmpl")])
			lost[pl] = gone
			var which: PackedInt64Array = nth.get(pl, PackedInt64Array())
			which.append(int(s.names.squads.get(id, 0)))
			nth[pl] = which
			WarChest.scavenge(s, id)
			s.squads.despawn(id)
			continue
		s.squads.set_value(id, &"alive", bq.alive[row])
		var holder := s.squads.get_value(id, &"holder")
		if holder >= 0 and s.commanders.get_value(holder, &"engagement") != b.engagement:
			var mine: PackedInt64Array = left.get(holder, PackedInt64Array())
			mine.append(id)
			left[holder] = mine
	var holders: Array = left.keys()
	holders.sort()
	for cid: int in holders:
		Convoys.rally_survivors(s, cid, b.plot, left[cid])
	var losers: Array = lost.keys()
	losers.sort()
	for pl: int in losers:  # squads destroyed in the battle (sw-ip8.7)
		s.events.push(&"squads_lost", {"engagement": b.engagement, "plot": b.plot, "player": pl,
			"squads": lost[pl], "nth": nth[pl], "count": (lost[pl] as PackedStringArray).size()}, s.tick)
	_end(s, b.engagement, b.plot, 0 if winner == NEUTRAL else winner, String(res["reason"]), winner != 0)


## Ends an engagement nobody opposes: its one side wins. Commanders that
## brought no squads against guards win only if every guard can be
## dispersed (R3Q17: Angels give way to a commander with no battleforce,
## for their dispersal_turns); any other guard holds.
static func finish_unopposed(s: OverworldState, eid: int) -> void:
	var e := s.engagements
	var p := e.plot[e.row_of(eid)]
	var groups := _groups(s, eid)
	if groups.is_empty() and not s.guard_at(p).is_empty():
		_face_guards(s, eid, p)
		return
	var winner := 0
	if groups.size() == 1:
		winner = groups.keys()[0]
	else:
		for cid in Commanders.at(s, p):
			if s.commanders.get_value(cid, &"engagement") == eid:
				winner = s.commanders.get_value(cid, &"player")
	_end(s, eid, p, winner, "unopposed", winner > 0)


## Commanders with no battleforce against guards: dispersible guards
## scatter until their return turn; others hold the hex.
static func _face_guards(s: OverworldState, eid: int, p: int) -> void:
	var player := 0
	for cid in Commanders.at(s, p):
		if s.commanders.get_value(cid, &"engagement") == eid:
			player = s.commanders.get_value(cid, &"player")
	var f := s.features
	var guards := []
	for row in s.features_at(p):
		if not s.rules.hf_guard[f.tmpl[row]].is_empty() and f.cleared[row] == 0:
			guards.append(f.id_at(row))
	var dispersible := not guards.is_empty()
	for fid: int in guards:
		dispersible = dispersible and s.rules.hf_dispersal[f.tmpl[f.row_of(fid)]] > 0
	if not dispersible or player == 0:
		_end(s, eid, p, 0, "unopposed", true)
		return
	for fid: int in guards:
		var turns := s.rules.hf_dispersal[f.tmpl[f.row_of(fid)]]
		f.set_value(fid, &"cleared", 1)
		f.set_value(fid, &"returns", s.turn + turns)
		s.events.push(&"guard_dispersed", {"plot": p, "feature": fid, "feature_tmpl": f.tmpl[f.row_of(fid)], "player": player, "turns": turns,
			"template": s.rules.feature_ids[f.tmpl[f.row_of(fid)]]}, s.tick)
	_end(s, eid, p, player, "dispersed", true)


## Ends engagement eid on plot p. `winner` is the winning player (0 =
## neutral guards or nobody); `decided` is false for a draw.
static func _end(s: OverworldState, eid: int, p: int, winner: int, reason: String, decided: bool) -> void:
	var c := s.commanders
	var engaged := []
	for row in c.count():
		if c.engagement[row] == eid:
			engaged.append(c.id_at(row))
	engaged.sort()
	for cid: int in engaged:
		_check_defeat(s, cid)
	var d := s.detachments
	var held := []
	for row in d.count():
		if d.engagement[row] == eid:
			held.append(d.id_at(row))
	held.sort()
	for did: int in held:
		if Detachments.squads_of(s, did).is_empty():
			Detachments.disband(s, did, "destroyed")
		elif decided and (winner == 0 or s.hostile(winner, d.get_value(did, &"player"))):
			Detachments.disband(s, did, "defeated")
	if winner > 0 and (s.engagements.get_value(eid, &"kinds") & OverworldEngagements.GUARD) != 0:
		for row in s.features_at(p):
			if not s.rules.hf_guard[s.features.tmpl[row]].is_empty() and s.features.cleared[row] == 0:
				s.features.set_value(s.features.id_at(row), &"cleared", 1)
				s.events.push(&"guard_cleared", {"plot": p, "feature": s.features.id_at(row), "feature_tmpl": s.features.tmpl[row], "player": winner}, s.tick)
	OverworldMovement.end_engagement(s, eid)
	s.events.push(&"battle_resolved", {"engagement": eid, "plot": p, "winner": winner, "reason": reason}, s.tick)
	OverworldVictory.check(s)
	if winner > 0:
		for cid in Commanders.at(s, p):
			var row := c.row_of(cid)
			if c.player[row] == winner and c.engagement[row] < 0:
				OverworldMovement.arrive(s, row, p)


## A commander whose own squad is gone is defeated; its army scatters.
static func _check_defeat(s: OverworldState, cid: int) -> void:
	var q := s.squads
	for row in q.count():
		if q.holder[row] == cid and q.own[row] == 1:
			return
	var c := s.commanders
	var row := c.row_of(cid)
	if s.rules.cm_own_squad[c.tmpl[row]] < 0:
		return  # a commander without a squad of its own cannot fall in battle
	var player := c.player[row]
	var p := c.plot[row]
	var tmpl := s.rules.commander_ids[c.tmpl[row]]
	var scattered := 0
	for id in OverworldArmies.of(s, cid):
		q.despawn(id)
		scattered += 1
	c.despawn(cid)
	WarChest.tidy(s)
	s.routes.erase(cid)
	s.activities.erase(cid)
	s.battleforces.erase(cid)
	s.events.push(&"commander_defeated", {"commander": cid, "player": player, "plot": p, "template": tmpl,
		"scattered": scattered}, s.tick)


## Plain data for saves.
static func to_dict(b: OverworldBattle) -> Dictionary:
	var sides := []
	for sd in b.rules.sides:
		sides.append(sd.duplicate(true))
	return {"engagement": b.engagement, "plot": b.plot, "context": b.context_id, "scenario": b.scenario,
		"sides": sides, "state": b.state.snapshot(), "links": b.links.duplicate(), "orders": b.orders.duplicate(true),
		"deploys": b.deploys.duplicate(true), "arrivals": b.arrivals.duplicate(true), "places": b.places.duplicate(true)}


static func from_dict(t: TemplateTable, hash_hex: String, d: Dictionary) -> OverworldBattle:
	var b := OverworldBattle.new()
	b.engagement = d["engagement"]
	b.plot = d["plot"]
	b.context_id = d["context"]
	b.scenario = d["scenario"]
	b.rules = BattleRules.compile(t, b.scenario, hash_hex)
	b.areas = b.rules.sides.duplicate()
	var sides: Array[Dictionary] = []
	for sd: Dictionary in d["sides"]:
		sides.append(sd)
	b.rules.sides = sides
	b.state = BattleState.new(b.context_id, b.rules, 0)
	b.state.restore(d["state"])
	Centroids.update(b.state)
	b.links = d["links"]
	b.orders = d["orders"]
	b.deploys = d.get("deploys", {})
	b.arrivals = d.get("arrivals", {})
	b.places = d.get("places", {})
	return b
