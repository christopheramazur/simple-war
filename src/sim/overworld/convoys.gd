class_name Convoys
extends RefCounted
## Production, supply lines and convoys (GDD 02 §2.9, R5Q10, R6Q13, R8Q3).
##   - Production: a feature with `produces` options makes squads or items
##     for its owner: the selected option (the first by default) advances
##     one turn per overworld turn, and on reaching its `turns` the squad or
##     items are made for its `cost` in Value (waiting while the owner can't
##     pay). While its hex is engaged, production holds its progress and
##     makes nothing. Items go into the receiving detachment's War Chest (WarChest). Capturing the
##     feature resets its progress and output, and its supply line lapses.
##   - Without a supply line, produced squads join the owner's detachment
##     holding the feature's hex: a garrison commanders pick up from.
##   - Supply lines: the owner sends a feature's output to a plot or to one
##     of its commanders. Each produced squad leaves as a convoy on that line;
##     convoys on one hex along the same line merge.
##   - Bands (U1Q27): a detachment sent anywhere (a rally, steering, a
##     supply line) becomes a caravan (OverworldStats.band_of). A caravan
##     that halts stays a caravan: it keeps its sight and movement and can
##     be sent on again. It still holds its hex like any detachment (it
##     blocks and fights what enters, commanders pick squads up from it),
##     but it is not the hex's garrison: drop-offs, production and arriving
##     caravans join the garrison, never a halted caravan. A caravan that
##     reaches its plot joins the garrison there or becomes it.
##   - Rallies: a detachment sent to a plot or commander becomes a convoy.
##     The survivors of a commander that left its battle rally to it (R8Q3).
##   - Movement: a convoy is a detachment with a destination. Each turn it
##     walks the cheapest path it knows (avoiding hexes it knows are
##     guarded) for its movement points (OverworldStats), on the commanders'
##     timeline (OverworldMovement). Like any detachment, it fights what it
##     meets: entering a hostile hex, or being entered, starts an engagement
##     (interception).
##   - Steering (sw-kys.8): the owner may route any of its detachments by
##     hand, like a commander (set_route): a list of plots, through
##     waypoints, that may take several turns; it walks it at its own
##     movement points and the route is used up as it goes. Convoys never
##     take features, pick up caches or perform activities: those stay with
##     commanders (OverworldMovement.arrive, OverworldActivities).
##   - Arrival: at a plot, it becomes a detachment holding it (joining the
##     player's one there). At its commander's hex, its squads join the army
##     up to the cap. The rest walk on to the nearest own commander with room
##     (sw-c5p9), or halt there if none has room. A caravan left with no
##     squads and no War Chest items is removed at once (sw-iqz6.1), whatever
##     steered route it had: it is the last step of delivery, pickup, arrival,
##     a lost commander, a squad transferred by hand, or its chest taken or
##     seized (retire_if_empty). A caravan with only chest items stays until
##     they go. A convoy whose commander is gone halts where it is, or is
##     removed if it is empty. Old saves' empty caravans go at the next settle.


static func is_convoy(s: OverworldState, row: int) -> bool:
	return s.detachments.dest_plot[row] >= 0 or s.detachments.dest_commander[row] >= 0


## Convoy IDs, ascending.
static func ids(s: OverworldState) -> PackedInt64Array:
	var out := PackedInt64Array()
	var d := s.detachments
	for row in d.count():
		if is_convoy(s, row):
			out.append(d.id_at(row))
	out.sort()
	return out


## The plot a convoy heads for now, or -1.
static func target(s: OverworldState, did: int) -> int:
	var d := s.detachments
	var row := d.row_of(did)
	if d.dest_plot[row] >= 0:
		return d.dest_plot[row]
	var cr := s.commanders.row_of(d.dest_commander[row])
	return s.commanders.plot[cr] if cr >= 0 else -1


## Where a convoy walks to this turn. A convoy sent to a plot walks to it.
## One sent to a commander walks to where that commander's planned route
## ends this turn (the owner's own plan, so nothing is given away), and is
## picked up early if the commander passes through its hex on the way
## (OverworldMovement).
static func aim(s: OverworldState, did: int) -> int:
	var d := s.detachments
	var row := d.row_of(did)
	if d.dest_plot[row] >= 0:
		return d.dest_plot[row]
	var cid := d.dest_commander[row]
	var cr := s.commanders.row_of(cid)
	if cr < 0:
		return -1
	var at := s.commanders.plot[cr]
	if s.commanders.engagement[cr] >= 0:
		return at
	var budget := Commanders.budget(s, cr)
	var t := 0
	for p: int in s.routes.get(cid, PackedInt64Array()):
		var cost := s.move_cost(p)
		if cost < 0 or not Hex.adjacent(at, p, s.rules.width) or t + cost > budget:
			break
		t += cost
		at = p
	return at


# --- planning ----------------------------------------------------------------

## Selects which of an owned feature's production options it makes.
static func set_output(s: OverworldState, player: int, fid: int, option: int) -> String:
	var err := _own_producer(s, player, fid)
	if not err.is_empty():
		return err
	var row := s.features.row_of(fid)
	if option < 0 or option >= s.rules.production_count(s.features.tmpl[row]):
		return "no such output"
	if s.features.output[row] != option:
		s.features.set_value(fid, &"output", option)
		s.features.set_value(fid, &"progress", 0)
	return ""


## Sends an owned feature's output to a plot or one of the player's
## commanders (both -1 clears the line). Convoys already on the line turn
## to the new destination.
static func set_line(s: OverworldState, player: int, fid: int, plot: int, commander: int) -> String:
	var err := _own_producer(s, player, fid)
	if not err.is_empty():
		return err
	if plot < 0 and commander < 0:
		s.supply_lines.erase(fid)
		return ""
	err = _dest(s, player, plot, commander)
	if not err.is_empty():
		return err
	if commander >= 0:
		plot = -1
	s.supply_lines[fid] = {"player": player, "plot": plot, "commander": commander}
	var d := s.detachments
	for row in d.count():
		if d.line[row] == fid and d.player[row] == player:
			s.convoy_routes.erase(d.id_at(row))
			d.set_value(d.id_at(row), &"dest_plot", plot)
			d.set_value(d.id_at(row), &"dest_commander", commander)
	return ""


## Steers a detachment by hand (sw-kys.8): `plots` is the way to walk, each
## adjacent to the one before (the first to the detachment's hex) and
## passable as the player knows the map; it may take several turns. Its
## last plot becomes the destination. Empty halts it. "" or why not.
static func set_route(s: OverworldState, player: int, did: int, plots: PackedInt64Array) -> String:
	var d := s.detachments
	var row := d.row_of(did)
	if row < 0:
		return "no such detachment"
	if d.player[row] != player:
		return "not your detachment"
	if d.engagement[row] >= 0:
		return "is in a battle"
	if plots.is_empty():
		_stop(s, did)
		return ""
	var costs := OverworldVision.known_costs(s, player)
	var at := d.plot[row]
	for p in plots:
		if p < 0 or p >= s.rules.plot_count():
			return "that hex is off the map"
		if not Hex.adjacent(at, p, s.rules.width):
			return "the route must be a chain of neighbouring hexes"
		if costs[p] < 0:
			return "the route crosses an impassable hex"
		at = p
	d.set_value(did, &"dest_plot", plots[plots.size() - 1])
	d.set_value(did, &"dest_commander", -1)
	d.set_value(did, &"line", -1)
	d.set_value(did, &"band", s.rules.band_caravan)
	s.convoy_routes[did] = plots.duplicate()
	return ""


## Sends a detachment (or redirects a convoy) to a plot or one of the
## player's commanders; both -1 halts it where it is.
static func rally(s: OverworldState, player: int, did: int, plot: int, commander: int) -> String:
	var d := s.detachments
	var row := d.row_of(did)
	if row < 0:
		return "no such detachment"
	if d.player[row] != player:
		return "not your detachment"
	if d.engagement[row] >= 0:
		return "is in a battle"
	if plot >= 0 or commander >= 0:
		var err := _dest(s, player, plot, commander)
		if not err.is_empty():
			return err
	if plot < 0 and commander < 0:
		_stop(s, did)
		return ""
	d.set_value(did, &"dest_plot", plot if commander < 0 else -1)
	d.set_value(did, &"dest_commander", commander)
	d.set_value(did, &"line", -1)
	d.set_value(did, &"band", s.rules.band_caravan)
	s.convoy_routes.erase(did)
	return ""


static func _own_producer(s: OverworldState, player: int, fid: int) -> String:
	var row := s.features.row_of(fid)
	if row < 0:
		return "no such feature"
	if s.features.owner[row] != player:
		return "not your feature"
	if s.rules.production_count(s.features.tmpl[row]) == 0:
		return "this feature produces nothing"
	return ""


static func _dest(s: OverworldState, player: int, plot: int, commander: int) -> String:
	if commander >= 0:
		var cr := s.commanders.row_of(commander)
		if cr < 0:
			return "no such commander"
		if s.commanders.player[cr] != player:
			return "not your commander"
		return ""
	if plot >= s.rules.plot_count():
		return "that hex is off the map"
	if OverworldVision.known_costs(s, player)[plot] < 0:
		return "that hex is impassable"
	return ""


# --- production --------------------------------------------------------------

## Advances every owned producing feature; makes squads that are due.
static func produce(s: OverworldState) -> void:
	var f := s.features
	var fids := f.ids()
	fids.sort()
	for fid in fids:
		var row := f.row_of(fid)
		var owner := f.owner[row]
		var t := f.tmpl[row]
		var n := s.rules.production_count(t)
		if owner <= 0 or n == 0:
			continue
		# An engaged hex pauses production: progress is held, nothing is made (GDD 02 §2.9, sw-63wt.12).
		if s.engagement_at(f.plot[row]) >= 0:
			continue
		var o := clampi(f.output[row], 0, n - 1) * OverworldRules.PRODUCTION_STRIDE
		var opts := s.rules.hf_produces[t]
		var turns := opts[o + 1]
		var cost := opts[o + 2]
		var progress := mini(f.progress[row] + 1, turns)
		if progress >= turns and s.value_of(owner) >= cost:
			s.add_value(owner, -cost, &"production")
			_make(s, fid, owner, f.plot[row], opts[o], opts[o + 3], opts[o + 4])
			progress = 0
		f.set_value(fid, &"progress", progress)


## The detachment feature fid's output (produced or bought, U1Q24) joins
## on plot p: the line's convoy leaving the hex, or the owner's garrison
## holding it; a new one if there is none.
static func output_detachment(s: OverworldState, fid: int, owner: int, p: int) -> int:
	var d := s.detachments
	var sl: Dictionary = s.supply_lines.get(fid, {})
	var did := -1
	for row in d.count():
		if d.plot[row] != p or d.player[row] != owner or d.engagement[row] >= 0:
			continue
		if (sl.is_empty() and OverworldStats.is_garrison(s, row)) or (not sl.is_empty() and d.line[row] == fid):
			did = d.id_at(row)
			break
	if did < 0:
		var v := {&"player": owner, &"plot": p, &"band": s.rules.band_garrison}
		if not sl.is_empty():
			v[&"dest_plot"] = sl["plot"]
			v[&"dest_commander"] = sl["commander"]
			v[&"line"] = fid
			v[&"band"] = s.rules.band_caravan
		did = d.spawn(v)
	return did


## A produced squad (or `count` items of template `item`) joins the line's
## convoy leaving the hex, or the owner's detachment holding it.
static func _make(s: OverworldState, fid: int, owner: int, p: int, sq: int, item: int, count: int) -> void:
	var did := output_detachment(s, fid, owner, p)
	if sq < 0:
		WarChest.add(s, item, count, -1, did, -1)
		s.events.push(&"item_produced", {"feature": fid, "feature_tmpl": s.features.get_value(fid, &"tmpl"), "player": owner, "plot": p, "item": item,
			"count": count, "detachment": did}, s.tick)
		return
	var id := OverworldArmies.raise(s, owner, sq, -1, did)
	s.events.push(&"squad_produced", {"feature": fid, "feature_tmpl": s.features.get_value(fid, &"tmpl"), "player": owner, "plot": p, "squad": id,
		"tmpl": sq, "detachment": did}, s.tick)


## A captured feature starts over, and its supply line lapses.
static func on_captured(s: OverworldState, fid: int) -> void:
	s.features.set_value(fid, &"progress", 0)
	s.features.set_value(fid, &"output", 0)
	s.supply_lines.erase(fid)
	s.stock.erase(fid)
	s.investing.erase(fid)


# --- dwelling growth (U1Q35) --------------------------------------------------

## Advances every owned feature that grows or takes investment: investment
## takes a turn of work and makes a squad when its turns are paid, and each option adds its
## `growth` squads to the feature's stock for a remote buy. Stock accumulates
## without a cap (U1Q35: the owner may buy as many as they like). As with
## production, an engaged hex does not grow.
static func grow(s: OverworldState) -> void:
	var f := s.features
	var fids := f.ids()
	fids.sort()
	for fid in fids:
		var row := f.row_of(fid)
		var owner := f.owner[row]
		var t := f.tmpl[row]
		if owner <= 0 or (not s.rules.grows(t) and not s.rules.invests(t)):
			continue
		if s.engagement_at(f.plot[row]) >= 0:
			continue
		var inv: Dictionary = s.investing.get(fid, {})
		# Each investment is `turns` units of work (one unit a owned turn); a squad is made each
		# time the work passes a multiple of `turns`, so n bought squads take n * turns turns.
		for sq: int in inv.keys():
			var turns: int = s.rules.invest_turns_of(t, sq)
			var left := int(inv[sq]) - 1
			if turns > 0 and left >= 0 and left % turns == 0:
				_make(s, fid, owner, f.plot[row], sq, -1, 1)
			inv[sq] = left
			if left <= 0:
				inv.erase(sq)
		if inv.is_empty():
			s.investing.erase(fid)
		else:
			s.investing[fid] = inv
		if s.rules.grows(t):
			var st: Dictionary = s.stock.get(fid, {})
			var g := s.rules.hf_growth[t]
			for i in g.size() / 2:
				var growth: int = g[i * 2 + 1]
				if growth > 0:
					st[g[i * 2]] = int(st.get(g[i * 2], 0)) + growth
			s.stock[fid] = st


# --- movement ----------------------------------------------------------------

## Plots the player knows hold a guard feature (convoys route around them).
static func guarded_mask(s: OverworldState, player: int) -> PackedByteArray:
	var n := s.rules.plot_count()
	var mask := PackedByteArray()
	mask.resize(n)
	var sight := OverworldVision.sight(s, player)
	var seen: Dictionary = {}
	seen.merge(s.memory.get(player, {}))
	seen.merge(s.surveyed.get(player, {}))
	var at := sight.find(1)
	while at >= 0:
		seen[at] = true
		at = sight.find(1, at + 1)
	for p: int in seen:
		for t in OverworldVision.known_tmpls(s, player, p, sight):
			if not s.rules.hf_guard[t].is_empty():
				mask[p] = 1
	return mask


## The convoy's path this turn: [plots to enter, times] within its points.
## `masks` and `costs` (player -> what its convoys share: guarded hexes, known
## costs) are filled as needed; pass the same two for a turn's convoys.
static func plan(s: OverworldState, did: int, masks: Dictionary, costs: Dictionary = {}) -> Array:
	var d := s.detachments
	var row := d.row_of(did)
	var to := aim(s, did)
	var player := d.player[row]
	if to < 0 or to == d.plot[row]:
		return [PackedInt64Array(), PackedInt64Array()]
	var path: PackedInt64Array
	if s.convoy_routes.has(did):  # steered: the owner's way, guards and all
		path = s.convoy_routes[did]
	else:
		if not masks.has(player):
			masks[player] = guarded_mask(s, player)
		if not costs.has(player):
			costs[player] = OverworldVision.known_costs(s, player)
		path = OverworldPath.find(s, d.plot[row], to, player, masks[player], costs[player])
	var plots := PackedInt64Array()
	var times := PackedInt64Array()
	var budget := OverworldStats.movement_of(s, OverworldStats.BAND, did)
	var t := 0
	var at := d.plot[row]
	for p in path:
		var cost := s.move_cost(p)
		if cost < 0 or not Hex.adjacent(at, p, s.rules.width) or t + cost > budget:
			break
		t += cost
		plots.append(p)
		times.append(t)
		at = p
	return [plots, times]


## A convoy on its commander's hex hands over its squads, up to the army
## cap, and its chest. Squads that did not fit send it on to the nearest own
## commander with room (sw-c5p9), or halt it there if none has room: it stays
## with its squads and any steered route left. With no squads left its chest
## has gone too, so it is removed (sw-iqz6.1), steered route or not: a
## steered route is only kept while squads still walk it. Returns whether it
## reached its commander.
static func deliver(s: OverworldState, did: int) -> bool:
	var d := s.detachments
	var row := d.row_of(did)
	var cid := d.dest_commander[row]
	var cr := s.commanders.row_of(cid)
	if cr < 0 or s.commanders.plot[cr] != d.plot[row] or s.commanders.engagement[cr] >= 0 or d.engagement[row] >= 0:
		return false
	var room := OverworldArmies.cap(s, cid) - OverworldArmies.count(s, cid)
	var moved := PackedInt64Array()
	for id in Detachments.squads_of(s, did):
		if moved.size() >= room:
			break
		OverworldArmies.move(s, id, cid)
		moved.append(id)
	var player := d.player[row]
	var items := WarChest.hand_over(s, did, cid)
	s.events.push(&"convoy_delivered", {"detachment": did, "commander": cid, "player": player,
		"plot": d.plot[row], "squads": moved, "items": items}, s.tick)
	var steered := not (s.convoy_routes.get(did, PackedInt64Array()) as PackedInt64Array).is_empty()
	if not Detachments.squads_of(s, did).is_empty():
		var next := -1 if steered else _commander_with_room(s, did, cid)
		if next >= 0:
			# Retarget: the squads that did not fit walk on to the next army.
			_walk_on(s, did, next)
		else:
			_halt(s, did, "army_full")
	else:
		# Delivered and empty: its chest went with it, so it is removed (sw-iqz6.1).
		_halt(s, did, "delivered")
	return true


## After movement: convoys arrive, reach their commanders, and those whose
## commander is gone walk on to the nearest own commander with room (sw-c5p9),
## or halt if none has room. Those sharing a hex and a line merge. Then
## unguarded chests sharing a hex with hostile forces are seized.
static func settle(s: OverworldState) -> void:
	var d := s.detachments
	_trim_routes(s)
	_retire_empty(s)
	for did in ids(s):
		var row := d.row_of(did)
		if row < 0 or d.engagement[row] >= 0:
			continue
		if d.dest_commander[row] >= 0:
			var lost := d.dest_commander[row]
			if not s.commanders.is_alive(lost):
				_on_commander_lost(s, did, lost)
			else:
				deliver(s, did)
		elif d.plot[row] == d.dest_plot[row]:
			_arrive(s, did)
	var convoys := ids(s)
	for i in convoys.size():
		var a := d.row_of(convoys[i])
		if a < 0 or d.line[a] < 0 or d.engagement[a] >= 0:
			continue
		for j in range(i + 1, convoys.size()):
			var b := d.row_of(convoys[j])
			if b < 0 or d.engagement[b] >= 0 or d.line[b] != d.line[a] or d.plot[b] != d.plot[a] or d.player[b] != d.player[a]:
				continue
			for id in Detachments.squads_of(s, convoys[j]):
				s.squads.set_value(id, &"detachment", convoys[i])
			WarChest.hand_over(s, convoys[j], -1, convoys[i])
			s.events.push(&"convoys_merged", {"detachment": convoys[j], "into": convoys[i], "player": d.player[a],
				"plot": d.plot[a]}, s.tick)
			Detachments.remove(s, convoys[j])
			a = d.row_of(convoys[i])
	WarChest.seize_all(s)


## The commander a convoy walks to died on the way. Its squads walk on to the
## nearest own commander with room (sw-c5p9): before this they halted as
## commander_lost and stood forever. Steered routes, the owner's own order,
## and convoys with no squads keep the halt.
static func _on_commander_lost(s: OverworldState, did: int, cid: int) -> void:
	var steered := not (s.convoy_routes.get(did, PackedInt64Array()) as PackedInt64Array).is_empty()
	if not steered and not Detachments.squads_of(s, did).is_empty():
		var next := _commander_with_room(s, did, cid)
		if next >= 0:
			_walk_on(s, did, next)
			return
	_halt(s, did, "commander_lost")


## Sets the commander a convoy now walks to, and drops its old stop line.
static func _walk_on(s: OverworldState, did: int, cid: int) -> void:
	s.detachments.set_value(did, &"dest_commander", cid)
	s.detachments.set_value(did, &"line", -1)


## The nearest commander of the convoy's player, other than cid, with room
## in its army and free of any engagement; ties go to the lowest ID. -1 if
## none has room. Deterministic: no RNG, IDs in ascending order.
static func _commander_with_room(s: OverworldState, did: int, cid: int) -> int:
	var d := s.detachments
	var row := d.row_of(did)
	var ids := s.commanders.ids()
	ids.sort()
	var best := -1
	var best_dist := 0
	for c in ids:
		var cr := s.commanders.row_of(c)
		if c == cid or cr < 0 or not s.commanders.is_alive(c) or s.commanders.engagement[cr] >= 0:
			continue
		if s.commanders.player[cr] != d.player[row]:
			continue
		if OverworldArmies.cap(s, c) - OverworldArmies.count(s, c) <= 0:
			continue
		var dist := Hex.plot_distance(d.plot[row], s.commanders.plot[cr], s.rules.width)
		if best < 0 or dist < best_dist:
			best = c
			best_dist = dist
	return best


## Arrived at its plot: it holds the hex as a garrison, joining the
## player's garrison already holding it.
static func _arrive(s: OverworldState, did: int) -> void:
	var d := s.detachments
	var row := d.row_of(did)
	var p := d.plot[row]
	var player := d.player[row]
	s.events.push(&"convoy_arrived", {"detachment": did, "player": player, "plot": p}, s.tick)
	if retire_if_empty(s, did, "arrived"):
		return
	_stop(s, did)
	d.set_value(did, &"band", s.rules.band_garrison)
	for other in Detachments.at(s, p):
		var orow := d.row_of(other)
		if other != did and d.player[orow] == player and OverworldStats.is_garrison(s, orow) and d.engagement[orow] < 0:
			for id in Detachments.squads_of(s, did):
				s.squads.set_value(id, &"detachment", other)
			WarChest.hand_over(s, did, -1, other)
			Detachments.remove(s, did)
			return


## A caravan with no squads and no War Chest items is gone (sw-iqz6.1): it is
## removed, its steered route with it. Returns whether it was removed. Only
## caravans: garrisons stay, and so does a caravan still holding squads or
## chest items (e.g. a chest left to be taken or seized).
static func retire_if_empty(s: OverworldState, did: int, reason: String) -> bool:
	var row := s.detachments.row_of(did)
	if row < 0 or s.detachments.engagement[row] >= 0 or not OverworldStats.is_caravan(s, row):
		return false
	if not Detachments.squads_of(s, did).is_empty() or not WarChest.of_detachment(s, did).is_empty():
		return false
	Detachments.disband(s, did, reason)
	return true


## Old saves may hold empty caravans; they go at the next settle (sw-iqz6.1).
## Collected first, then removed, so rows do not shift under the walk.
static func _retire_empty(s: OverworldState) -> void:
	var d := s.detachments
	var found := PackedInt64Array()
	for row in d.count():
		found.append(d.id_at(row))
	found.sort()
	for did in found:
		retire_if_empty(s, did, "empty")


static func _halt(s: OverworldState, did: int, reason: String) -> void:
	if retire_if_empty(s, did, reason):
		return
	var d := s.detachments
	var row := d.row_of(did)
	s.events.push(&"convoy_halted", {"detachment": did, "player": d.player[row], "plot": d.plot[row], "reason": reason}, s.tick)
	_stop(s, did)


## Steered routes lose the plots walked; gone or stopped convoys lose theirs.
static func _trim_routes(s: OverworldState) -> void:
	var d := s.detachments
	for did: int in s.convoy_routes.keys():
		var row := d.row_of(did)
		if row < 0 or not is_convoy(s, row):
			s.convoy_routes.erase(did)
			continue
		var route: PackedInt64Array = s.convoy_routes[did]
		var i := route.find(d.plot[row])
		if i >= 0:
			route = route.slice(i + 1)
		if route.is_empty():
			s.convoy_routes.erase(did)
		else:
			s.convoy_routes[did] = route


## Clears the destination. The band kind is pinned first, so a halted
## caravan stays a caravan even in a row that had none (derived).
static func _stop(s: OverworldState, did: int) -> void:
	var row := s.detachments.row_of(did)
	if s.detachments.band[row] < 0:
		s.detachments.set_value(did, &"band", OverworldStats.band_of(s, row))
	s.convoy_routes.erase(did)
	s.detachments.set_value(did, &"dest_plot", -1)
	s.detachments.set_value(did, &"dest_commander", -1)
	s.detachments.set_value(did, &"line", -1)


## Squads of commander cid that come out of a battle it left: they form a
## convoy at plot p rallied to it (R8Q3).
static func rally_survivors(s: OverworldState, cid: int, p: int, squads: PackedInt64Array) -> void:
	if squads.is_empty():
		return
	var player := s.commanders.get_value(cid, &"player")
	var did := s.detachments.spawn({&"player": player, &"plot": p, &"dest_commander": cid,
		&"band": s.rules.band_caravan})
	for id in squads:
		s.squads.set_value(id, &"holder", -1)
		s.squads.set_value(id, &"detachment", did)
	s.events.push(&"convoy_rallied", {"detachment": did, "commander": cid, "player": player, "plot": p, "squads": squads}, s.tick)
