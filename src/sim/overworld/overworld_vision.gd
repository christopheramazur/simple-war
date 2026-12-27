class_name OverworldVision
extends RefCounted
## Fog of war on the overworld (GDD 02 §2.9, R8Q4).
##   - Sight sources: commanders, controlled features and bands (garrisons
##     and caravans) see every plot within their radius in hexes, as
##     OverworldStats.sight gives it (U1Q26, U1Q27). Every source sees its own
##     plot. There is no line of sight on the overworld yet: terrain does
##     not block; high ground only adds to the radius (vantage).
##   - Allies: a player sees what every non-hostile player's sources see.
##   - Memory: each player remembers, per explored plot, the features last
##     seen there and the turn it was seen (OverworldState.memory). Plots are
##     recorded at the start and end of every turn and around every hex a
##     force enters mid-turn (look).
##   - Beyond sight: the ground and landmarks further out are surveyed
##     (OverworldSurvey), and hostile forces that left sight stay as contacts
##     where they were last seen (OverworldContacts).
##   - Battles: where a battle is is public (every route needs to know that a
##     battle tile ends movement); what is in it (kinds, commanders) is seen
##     only with sight.
## Orders and pathfinding use what the player knows: a plot neither explored
## nor surveyed costs the map's base cost and is passable until known
## otherwise; movement itself always uses the truth.

## Fields of a sight source (sources): whose it is, where it looks from, and
## its OverworldStats kind and ID.
const SOURCE_PLAYER: int = 0
const SOURCE_PLOT: int = 1
const SOURCE_KIND: int = 2
const SOURCE_ID: int = 3

## Per event type: [commander fields, player fields, plot fields]. A player
## sees an event that concerns an allied commander or player, or happened on
## a plot it saw at that moment (OverworldSightLog).
const _EVENT_FIELDS := {
	&"commander_moved": [["commander"], [], ["from", "to"]],
	&"commander_engaged": [["commander"], [], ["plot"]],
	&"engagement_started": [[], [], ["plot"]],
	&"engagement_ended": [[], [], ["plot"]],
	&"feature_captured": [[], ["player", "from"], ["plot"]],
	&"cache_picked": [["commander"], ["player"], ["plot"]],
	&"value_changed": [[], ["player"], []],
	&"activity_cancelled": [["commander"], [], []],
	&"activity_performed": [["commander"], [], ["plot"]],
	&"feature_converted": [[], ["player"], ["plot"]],
	&"interaction_offered": [[], ["player"], []],
	&"squad_recruited": [["commander"], [], []],
	&"commander_hired": [["commander"], ["player"], ["plot"]],
	&"army_refitted": [["commander"], [], []],
	&"squad_transferred": [[], ["player"], []],
	&"battleforce_deployed": [["commander"], ["player"], []],
	&"battle_started": [[], [], ["plot"]],
	&"battle_resolved": [[], ["winner"], ["plot"]],
	&"guard_cleared": [[], ["player"], ["plot"]],
	&"squad_reinforced": [[], ["player"], []],
	&"battle_joined": [[], ["player"], ["plot"]],
	&"commander_defeated": [[], ["player"], ["plot"]],
	&"squads_lost": [[], ["player"], ["plot"]],
	&"commander_left_battle": [["commander"], ["player"], ["plot"]],
	&"battleforce_dropped": [["commander"], ["player"], ["plot"]],
	&"squad_picked_up": [["commander"], ["player"], ["plot"]],
	&"detachment_disbanded": [[], ["player"], ["plot"]],
	&"squad_produced": [[], ["player"], ["plot"]],
	&"convoy_moved": [[], ["player"], ["from", "to"]],
	&"convoy_delivered": [["commander"], ["player"], ["plot"]],
	&"convoy_arrived": [[], ["player"], ["plot"]],
	&"convoy_halted": [[], ["player"], ["plot"]],
	&"convoys_merged": [[], ["player"], ["plot"]],
	&"convoy_rallied": [["commander"], ["player"], ["plot"]],
	&"item_produced": [[], ["player"], ["plot"]],
	&"squad_bought": [[], ["player"], ["plot"]],
	&"squad_invested": [[], ["player"], ["plot"]],
	&"item_bought": [[], ["player"], ["plot"]],
	&"owner_action_cancelled": [[], ["player"], []],
	&"items_picked": [["commander"], ["player"], ["plot"]],
	&"item_equipped": [["commander"], ["player"], []],
	&"item_unequipped": [["commander"], ["player"], []],
	&"item_given": [["from", "to"], ["player"], []],
	&"items_taken": [["commander"], ["player"], ["plot"]],
	&"items_seized": [["commander"], ["player", "by"], ["plot"]],
	&"offer_answered": [[], ["player"], ["plot"]],
	&"feature_added": [[], [], ["plot"]],
	&"feature_removed": [[], [], ["plot"]],
	&"trigger_message": [[], ["player"], []],
	&"dialogue_started": [[], ["player"], []],
	&"guard_dispersed": [[], ["player"], ["plot"]],
	&"guard_returned": [[], [], ["plot"]],
	&"mission_ended": [[], [], []],
}
## Events a hostile player sees only through sight of the plot, reduced to
## these keys: what forces hold is never shown to enemies (R5Q9).
const _HOSTILE := {
	&"battleforce_dropped": ["detachment", "player", "plot"],
	&"squad_picked_up": ["detachment", "player", "plot"],
	&"squads_lost": ["engagement", "player", "plot", "count"],
	&"commander_defeated": ["commander", "player", "plot", "template"],
	&"squad_produced": ["feature", "player", "plot", "detachment"],
	&"convoy_delivered": ["detachment", "player", "plot"],
	&"convoy_rallied": ["detachment", "player", "plot"],
	&"item_produced": ["feature", "player", "plot", "detachment"],
	&"squad_bought": ["feature", "player", "plot", "detachment"],
	&"squad_invested": ["feature", "player", "plot"],
	&"item_bought": ["feature", "player", "plot", "detachment"],
	&"owner_action_cancelled": ["player", "feature", "plot"],
	&"items_picked": ["commander", "player", "plot", "feature", "tmpl"],
	&"items_taken": ["commander", "detachment", "player", "plot"],
	&"items_seized": ["detachment", "player", "plot", "by", "commander"],
}
## Events everyone sees, reduced to these keys without sight (battle tiles).
const _PUBLIC := {
	&"mission_ended": ["outcome", "winner", "key", "text", "turn"],
	&"engagement_started": ["engagement", "plot"],
	&"engagement_ended": ["engagement", "plot"],
	&"battle_started": ["engagement", "plot"],
	&"battle_resolved": ["engagement", "plot"],
}


## Plots in sight of `of_view` (a Perspective, or a player's ID): 1 per plot
## in sight of a looking player or its allies; every plot when omniscient.
static func sight(s: OverworldState, of_view: Variant) -> PackedByteArray:
	var view := Perspective.of(of_view)
	var r := s.rules
	var out := PackedByteArray()
	out.resize(r.plot_count())
	if view.is_omniscient():
		out.fill(1)
		return out
	var lookers := _lookers(s, view)
	for src: Array in sources(s):
		if _allied(s, lookers, src[SOURCE_PLAYER]):
			_mark(s, out, src[SOURCE_PLOT], OverworldStats.sight_of(s, src[SOURCE_KIND], src[SOURCE_ID]))
	return out


## Everything that looks at the map: commanders, owned features and bands,
## as [player, plot, OverworldStats kind, ID].
static func sources(s: OverworldState) -> Array[Array]:
	var out: Array[Array] = []
	var c := s.commanders
	for row in c.count():
		out.append([c.player[row], c.plot[row], OverworldStats.COMMANDER, c.id_at(row)])
	var f := s.features
	for row in f.owned_rows():
		out.append([f.owner[row], f.plot[row], OverworldStats.FEATURE, f.id_at(row)])
	var d := s.detachments
	for row in d.count():
		out.append([d.player[row], d.plot[row], OverworldStats.BAND, d.id_at(row)])
	return out


## The players whose knowledge `view` shows (Perspective.viewers): a union
## is over every player with a sight source or a memory.
static func _lookers(s: OverworldState, view: Perspective) -> PackedInt64Array:
	if not view.is_all_players():
		return view.viewers([])
	var all := {}
	for p: int in players(s) + s.memory.keys():
		all[p] = true
	var ids := all.keys()
	ids.sort()
	return view.viewers(ids)


## Whether `owner` is one of the lookers or an ally of one.
static func _allied(s: OverworldState, lookers: PackedInt64Array, owner: int) -> bool:
	for p in lookers:
		if not s.hostile(p, owner):
			return true
	return false


## What the lookers remember of each plot: for several, the newest record of
## any of them. Read-only for callers (one looker's is the state's own).
static func _memory(s: OverworldState, lookers: PackedInt64Array) -> Dictionary:
	if lookers.size() == 1:
		return s.memory.get(lookers[0], {})
	var out := {}
	for looker in lookers:
		var mem: Dictionary = s.memory.get(looker, {})
		for p: int in mem:
			if not out.has(p) or (mem[p] as PackedInt64Array)[0] > (out[p] as PackedInt64Array)[0]:
				out[p] = mem[p]
	return out


static func _mark(s: OverworldState, mask: PackedByteArray, p: int, radius: int) -> void:
	for q in Hex.within(p, maxi(radius, 0), s.rules.width, s.rules.height):
		mask[q] = 1


## Players with a sight source, ascending.
static func players(s: OverworldState) -> Array:
	var seen := {}
	var c := s.commanders
	for row in c.count():
		seen[c.player[row]] = true
	var f := s.features
	for row in f.owned_rows():
		seen[f.owner[row]] = true
	for row in s.detachments.count():
		seen[s.detachments.player[row]] = true
	var out: Array = seen.keys()
	out.sort()
	return out


## Records what every player sees now into its memory, stamped with s.turn,
## and what its forces survey beyond that.
static func update(s: OverworldState) -> void:
	for player: int in players(s):
		var mask := sight(s, player)
		_record(s, player, mask)
		OverworldContacts.update(s, player, mask)
	for src: Array in sources(s):
		_survey(s, src)


## A commander or band has just entered its hex mid-turn: its side sees,
## and surveys, the land around it as it is at that moment. Whom it meets
## is settled when the moment is over (OverworldContacts.settle).
static func look(s: OverworldState, kind: StringName, id: int) -> void:
	var src := _force_source(s, kind, id)
	if src.is_empty():
		return
	s.sight_log.add(s, src)
	glimpse(s, src[SOURCE_PLAYER], src[SOURCE_PLOT], OverworldStats.sight_of(s, kind, id))
	_survey(s, src)


static func _force_source(s: OverworldState, kind: StringName, id: int) -> Array:
	if kind == OverworldStats.COMMANDER:
		var row := s.commanders.row_of(id)
		return [] if row < 0 else [s.commanders.player[row], s.commanders.plot[row], kind, id]
	var row := s.detachments.row_of(id)
	return [] if row < 0 else [s.detachments.player[row], s.detachments.plot[row], kind, id]


static func _survey(s: OverworldState, src: Array) -> void:
	var more := OverworldStats.survey_of(s, src[SOURCE_KIND], src[SOURCE_ID])
	if more > 0:
		OverworldSurvey.record(s, src[SOURCE_PLAYER], src[SOURCE_PLOT],
			OverworldStats.sight_of(s, src[SOURCE_KIND], src[SOURCE_ID]) + more)


## Forces of `mover` see the plots within `radius` of p as they are now.
static func glimpse(s: OverworldState, mover: int, p: int, radius: int) -> void:
	var cells := Hex.within(p, maxi(radius, 0), s.rules.width, s.rules.height)
	for player: int in players(s):
		if s.hostile(player, mover):
			continue
		var mem: Dictionary = s.memory.get(player, {})
		for q in cells:
			mem[q] = _entry(s, q)
		s.memory[player] = mem
		s.observed.touch(player, cells)
		OverworldSurvey.forget(s, player, cells)


static func _record(s: OverworldState, player: int, mask: PackedByteArray) -> void:
	var mem: Dictionary = s.memory.get(player, {})
	var cells := PackedInt64Array()
	var p := mask.find(1)
	while p >= 0:
		mem[p] = _entry(s, p)
		cells.append(p)
		p = mask.find(1, p + 1)
	s.memory[player] = mem
	s.observed.touch(player, cells)
	OverworldSurvey.forget(s, player, cells)


## [turn, then (feature ID, template, owner) per feature on the plot].
static func _entry(s: OverworldState, p: int) -> PackedInt64Array:
	var e := PackedInt64Array([s.turn])
	var f := s.features
	for row in s.features_at(p):
		e.append_array([f.id_at(row), f.tmpl[row], f.owner[row]])
	return e


## Whether the player has ever seen plot p (sight now or memory).
static func explored(s: OverworldState, player: int, p: int) -> bool:
	return (s.memory.get(player, {}) as Dictionary).has(p) or sight(s, player)[p] == 1


## Plots whose ground the player knows (1 per plot): explored, surveyed or in
## sight.
static func ground_known(s: OverworldState, player: int) -> PackedByteArray:
	var out := sight(s, player)
	for known: Dictionary in [s.memory.get(player, {}), s.surveyed.get(player, {})]:
		for p: int in known:
			out[p] = 1
	return out


## The turn plot p was last recorded for the player, or -1 if never.
static func last_seen(s: OverworldState, player: int, p: int) -> int:
	var e: Variant = (s.memory.get(player, {}) as Dictionary).get(p)
	return -1 if e == null else (e as PackedInt64Array)[0]


## Feature templates the player believes are on plot p: the truth if in
## sight, else the remembered or surveyed ones (none if neither).
static func known_tmpls(s: OverworldState, player: int, p: int, mask: PackedByteArray) -> PackedInt64Array:
	return _known(s, s.memory.get(player, {}), s.surveyed.get(player, {}), p, mask)


## known_tmpls with the lookers' memory `mem` (_memory) and surveyed ground
## `far` (OverworldSurvey.known_to).
static func _known(s: OverworldState, mem: Dictionary, far: Dictionary, p: int, mask: PackedByteArray) -> PackedInt64Array:
	var out := PackedInt64Array()
	var entry := _known_entry(s, mem, far, p, mask)
	for i in range(2, entry.size(), 3):
		out.append(entry[i])
	return out


## What the player believes is on plot p, as memory keeps it: [turn, then
## (feature ID, template, owner) per feature]; the owner of a site only
## surveyed is OverworldSurvey.UNKNOWN_OWNER. Empty if the plot is unknown.
static func known_entry(s: OverworldState, player: int, p: int, mask: PackedByteArray) -> PackedInt64Array:
	return _known_entry(s, s.memory.get(player, {}), s.surveyed.get(player, {}), p, mask)


static func _known_entry(s: OverworldState, mem: Dictionary, far: Dictionary, p: int, mask: PackedByteArray) -> PackedInt64Array:
	return _entry(s, p) if mask[p] == 1 else mem.get(p, far.get(p, PackedInt64Array()))


## Movement cost of every plot as `of_view` (a Perspective, or a player's ID)
## knows it (-1 = impassable); the truth when omniscient.
static func known_costs(s: OverworldState, of_view: Variant) -> PackedInt64Array:
	var view := Perspective.of(of_view)
	var n := s.rules.plot_count()
	var out := PackedInt64Array()
	out.resize(n)
	if view.is_omniscient():
		for p in n:
			out[p] = s.move_cost(p)
		return out
	# Unknown hexes are open ground; only the known ones are worked out.
	out.fill(s.rules.cost_of(PackedInt64Array()))
	var mask := sight(s, view)
	var lookers := _lookers(s, view)
	var mem := _memory(s, lookers)
	var far := OverworldSurvey.known_to(s, lookers, mem)
	for known: Dictionary in [far, mem]:
		for p: int in known:
			if mask[p] == 0:
				out[p] = s.rules.cost_of(_known(s, mem, far, p, mask))
	var p := mask.find(1)
	while p >= 0:
		out[p] = s.move_cost(p)
		p = mask.find(1, p + 1)
	return out


## known_costs of one plot.
static func known_cost(s: OverworldState, of_view: Variant, p: int) -> int:
	var view := Perspective.of(of_view)
	if view.is_omniscient():
		return s.move_cost(p)
	var lookers := _lookers(s, view)
	var mem := _memory(s, lookers)
	return s.rules.cost_of(_known(s, mem, OverworldSurvey.known_to(s, lookers, mem), p, sight(s, view)))


## The template of the first known feature on plot p offering the activity,
## or -1.
static func known_offering(s: OverworldState, player: int, p: int, activity: String) -> int:
	for t in known_tmpls(s, player, p, sight(s, player)):
		if s.rules.has_activity(t, activity):
			return t
	return -1


## The overworld as `of_view` may see it (GDD 04 §4.4 observations; a
## Perspective, or a player's ID). "Own" below is what the perspective shows
## in full (Perspective.full); "allied", an ally of a looking player:
##   turn, player (Perspective.NO_PLAYER unless one player's), perspective
##     (its key), value (own), values (player -> value, own), incomes
##     (player -> Value its features pay a turn, own);
##   plots: explored plot -> {"visible", "turn" (now if visible, else when
##     last seen), "features": [{"id", "tmpl", "owner"}]};
##   surveyed: plot made out from afar but not explored -> {"turn",
##     "features": its landmarks, the owner OverworldSurvey.UNKNOWN_OWNER};
##   contacts: hostile forces out of sight, where they were last seen
##     (OverworldContacts.view);
##   watch: from where the lookers' own and allied forces and sites looked
##     during the last turn, by moment (OverworldSightLog.of_players);
##   commanders in sight: [{"id", "player", "tmpl", "plot", "engagement"}],
##     with "army" (OverworldArmies.view, equipped items included) and
##     "chest" (WarChest.chest_view) for own and allied commanders,
##     plus "battleforce" (deployed squads, or those that would fight if
##     engaged now) and
##     "battleforce_plan" for own ones;
##     what a hostile army holds is never shown (R5Q9);
##   detachments in sight, convoys included: [{"id", "player", "plot",
##     "engagement", "convoy" (has a destination), "band" (its band kind ID,
##     U1Q27)}], with "squads" (OverworldArmies.view), "items" (its War
##     Chest, WarChest.view), "dest_plot", "dest_commander", "line", and
##     "sight" and "movement" (OverworldStats: {"value", "terms"}) for own
##     and allied ones only;
##   owner_orders: own planned owner actions (feature ID -> {"player",
##     "buys"}, OverworldState.owner_orders);
##   production of own producing features: feature ID -> {"output",
##     "progress"}; own supply lines (feature ID -> {"player", "plot",
##     "commander"});
##   battles: every engagement {"engagement", "plot"}, plus "kinds" and
##     "since" (turn) when in sight;
##   own routes, drop-offs, activities and offers.
## With `only_plot` >= 0, "plots" holds at most that plot (inspecting one hex
## of a large map needs no other).
static func observe(s: OverworldState, of_view: Variant, only_plot: int = -1) -> Dictionary:
	var view := Perspective.of(of_view)
	var lookers := _lookers(s, view)
	var mask := sight(s, view)
	var mem := _memory(s, lookers)
	var far := {} if view.is_omniscient() else OverworldSurvey.known_to(s, lookers, mem)
	# The plot records: one player's are kept between observations (sw-jt3w);
	# any other view, or one plot, is built here.
	var pair: Array
	if only_plot < 0 and view.is_player():
		pair = s.observed.views(s, view.player, mask, mem, far)
	else:
		pair = [{}, {}]
		fill_views(s, mask, mem, far, only_plot, pair[0], pair[1])
	var plots: Dictionary = pair[0]
	var surveyed: Dictionary = pair[1]
	var c := s.commanders
	var cmds := []
	var own := {}
	for row in c.count():
		if mask[c.plot[row]] == 1:
			var d := {"id": c.id_at(row), "player": c.player[row], "tmpl": c.tmpl[row],
				"plot": c.plot[row], "engagement": c.engagement[row]}
			if view.is_omniscient() or _allied(s, lookers, c.player[row]):
				d["army"] = OverworldArmies.view(s, c.id_at(row))
				d["chest"] = WarChest.chest_view(s, c.id_at(row))
			if view.full(c.player[row]):
				d["battleforce"] = OverworldBattleforce.of(s, c.id_at(row))
				d["battleforce_plan"] = OverworldBattleforce.plan_of(s, c.id_at(row)).duplicate(true)
			cmds.append(d)
		if view.full(c.player[row]):
			own[c.id_at(row)] = true
	var d := s.detachments
	var dets := []
	for row in d.count():
		if mask[d.plot[row]] == 1:
			var x := {"id": d.id_at(row), "player": d.player[row], "plot": d.plot[row], "engagement": d.engagement[row],
				"convoy": Convoys.is_convoy(s, row), "band": s.rules.band_ids[OverworldStats.band_of(s, row)]}
			if view.is_omniscient() or _allied(s, lookers, d.player[row]):
				x["squads"] = Detachments.view(s, d.id_at(row))
				x["items"] = WarChest.view(s, WarChest.of_detachment(s, d.id_at(row)))
				x["dest_plot"] = d.dest_plot[row]
				x["dest_commander"] = d.dest_commander[row]
				x["line"] = d.line[row]
				x["sight"] = OverworldStats.sight(s, OverworldStats.BAND, d.id_at(row))
				x["movement"] = OverworldStats.movement(s, OverworldStats.BAND, d.id_at(row))
			dets.append(x)
	var e := s.engagements
	var battles := []
	for row in e.count():
		var b := {"engagement": e.id_at(row), "plot": e.plot[row]}
		if mask[e.plot[row]] == 1:
			b["kinds"] = e.kinds[row]
			b["since"] = e.turn[row]
		battles.append(b)
	var routes := {}
	for cid: int in s.routes:
		if own.has(cid):
			routes[cid] = (s.routes[cid] as PackedInt64Array).duplicate()
	var production := {}
	var f := s.features
	for row in f.owned_rows():
		if view.full(f.owner[row]) and s.rules.production_count(f.tmpl[row]) > 0:
			production[f.id_at(row)] = {"output": f.output[row], "progress": f.progress[row]}
	var lines := {}
	for fid: int in s.supply_lines:
		if view.full(s.supply_lines[fid]["player"]):
			lines[fid] = (s.supply_lines[fid] as Dictionary).duplicate()
	# Dwelling growth (U1Q35): a feature's accumulated stock and paid
	# investment, to its owner alone.
	var stock := {}
	for fid: int in s.stock:
		var srow := f.row_of(fid)
		if srow >= 0 and view.full(f.owner[srow]):
			stock[fid] = (s.stock[fid] as Dictionary).duplicate()
	var investing := {}
	for fid: int in s.investing:
		var irow := f.row_of(fid)
		if irow >= 0 and view.full(f.owner[irow]):
			investing[fid] = (s.investing[fid] as Dictionary).duplicate()
	var owner_orders := {}
	for fid: int in s.owner_orders:
		if view.full(s.owner_orders[fid]["player"]):
			owner_orders[fid] = (s.owner_orders[fid] as Dictionary).duplicate(true)
	var drops := {}
	for cid: int in s.drops:
		if own.has(cid):
			drops[cid] = (s.drops[cid] as Dictionary).duplicate()
	var croutes := {}
	for did: int in s.convoy_routes:
		var drow := s.detachments.row_of(did)
		if drow >= 0 and view.full(s.detachments.player[drow]):
			croutes[did] = (s.convoy_routes[did] as PackedInt64Array).duplicate()
	var acts := {}
	for cid: int in s.activities:
		if own.has(cid):
			acts[cid] = (s.activities[cid] as Dictionary).duplicate()
	var offers := []
	for o in s.offers:
		if view.full(o["player"]):
			offers.append(o.duplicate())
	var values := {}
	var incomes := {}
	for p: int in players(s):
		if view.full(p) and p != Perspective.NEUTRAL:
			values[p] = s.value_of(p)
			incomes[p] = 0
	for row in f.owned_rows():
		if incomes.has(f.owner[row]):
			incomes[f.owner[row]] += s.rules.hf_value_per_turn[f.tmpl[row]]
	var contacts := OverworldContacts.view(s, lookers, mask)
	return {"turn": s.turn, "player": view.player, "perspective": view.key(), "value": s.value_of(view.player), "values": values, "incomes": incomes, "plots": plots,
		"surveyed": surveyed, "contacts": contacts,
		"names": s.names.all() if view.is_omniscient() else s.names.told(_met(cmds, contacts, own), [plots, surveyed]),
		"watch": [] if view.is_omniscient() else s.sight_log.of_players(_side(s, lookers)),
		"commanders": cmds, "detachments": dets, "battles": battles, "routes": routes, "drops": drops,
		"convoy_routes": croutes, "activities": acts, "offers": offers, "production": production, "supply_lines": lines, "owner_orders": owner_orders,
		"stock": stock, "investing": investing,
		"presets": (s.presets.get(view.player, {}) as Dictionary).duplicate(true)}


## The plots in sight by a sight mask, ascending.
static func in_sight_plots(mask: PackedByteArray) -> PackedInt64Array:
	var out := PackedInt64Array()
	var at := mask.find(1)
	while at >= 0:
		out.append(at)
		at = mask.find(1, at + 1)
	return out


## Fills plots and surveyed (observe's "plots" and "surveyed") for every plot a
## player knows of, or for only_plot when that is >= 0.
static func fill_views(s: OverworldState, mask: PackedByteArray, mem: Dictionary, far: Dictionary,
		only_plot: int, plots: Dictionary, surveyed: Dictionary) -> void:
	var ids := PackedInt64Array([only_plot])
	if only_plot < 0:
		var all := {}
		for p: int in mem:
			all[p] = true
		for p: int in far:
			all[p] = true
		for p: int in in_sight_plots(mask):
			all[p] = true
		ids = PackedInt64Array(all.keys())
		ids.sort()
	for p in ids:
		put_view(s, p, mask, mem, far, plots, surveyed)


## Sets plot p in what a player is shown: in plots while it is in sight or
## remembered (the truth when in sight), else in surveyed while it is surveyed;
## takes it out of whichever does not hold it now. Only this decides a plot's
## record, so an incremental observation (OverworldPlotCache) matches a full one.
static func put_view(s: OverworldState, p: int, mask: PackedByteArray, mem: Dictionary, far: Dictionary,
		plots: Dictionary, surveyed: Dictionary) -> void:
	if mask[p] == 1:
		var entry := _entry(s, p)
		entry[0] = s.turn
		plots[p] = {"visible": true, "turn": entry[0], "features": _features_of(entry)}
	elif mem.has(p):
		var entry: PackedInt64Array = mem[p]
		plots[p] = {"visible": false, "turn": entry[0], "features": _features_of(entry)}
	else:
		plots.erase(p)
	if plots.has(p):
		surveyed.erase(p)
	elif far.has(p):
		var entry: PackedInt64Array = far[p]
		surveyed[p] = {"turn": entry[0], "features": _features_of(entry)}
	else:
		surveyed.erase(p)


## The features of a memory or survey record: [{"id", "tmpl", "owner"}].
static func _features_of(entry: PackedInt64Array) -> Array:
	var out := []
	for i in range(1, entry.size(), 3):
		out.append({"id": entry[i], "tmpl": entry[i + 1], "owner": entry[i + 2]})
	return out


## The events of turn `turn` (default: the one just resolved) that `of_view`
## (a Perspective, or a player's ID) may see: those concerning an allied
## commander or player, or on a plot a looking player saw when it happened.
## Battle tiles starting and ending are public, reduced to where they are. A
## union tells each event as the looker who knows most of it.
static func filter_events(s: OverworldState, of_view: Variant, events: Array[SimEvent], turn: int = -1) -> Array[SimEvent]:
	var view := Perspective.of(of_view)
	if view.is_omniscient():
		return events.duplicate()
	if turn < 0:
		turn = s.turn - 1
	var lookers := _lookers(s, view)
	var watch := {}
	var out: Array[SimEvent] = []
	for ev in events:
		var best := _UNTOLD
		for p in lookers:
			best = maxi(best, _told(s, p, ev, turn, watch))
		match best:
			_WHOLE:
				out.append(ev)
			_SEEN:
				out.append(_redact(ev, _HOSTILE[ev.type]))
			_PLACE:
				out.append(_redact(ev, _PUBLIC[ev.type]))
	return out


## How much of an event a player is told, least first: nothing, that it
## happened there (_PUBLIC), what an onlooker sees (_HOSTILE), all of it.
const _UNTOLD: int = 0
const _PLACE: int = 1
const _SEEN: int = 2
const _WHOLE: int = 3


## `watch` keeps what _saw works out, for the next event.
static func _told(s: OverworldState, player: int, ev: SimEvent, turn: int, watch: Dictionary) -> int:
	var spec: Array = _EVENT_FIELDS.get(ev.type, [[], [], []])
	for k: String in spec[0]:
		var row := s.commanders.row_of(int(ev.data.get(k, -1)))
		if row >= 0 and not s.hostile(player, s.commanders.player[row]):
			return _WHOLE
	for k: String in spec[1]:
		var who := int(ev.data.get(k, 0))
		if who > 0 and not s.hostile(player, who):
			return _WHOLE
	for k: String in spec[2]:
		if _saw(s, player, int(ev.data.get(k, -1)), ev.at, turn, watch):
			return _SEEN if _HOSTILE.has(ev.type) else _WHOLE
	return _PLACE if _PUBLIC.has(ev.type) else _UNTOLD


## Whether the player or an ally had plot p in sight at moment `at` of turn
## `turn`. Its memory says whether it saw the plot at all that turn; the sight
## log says when (without a log of that turn, any time will do).
static func _saw(s: OverworldState, player: int, p: int, at: int, turn: int, watch: Dictionary) -> bool:
	var mem: Dictionary = s.memory.get(player, {})
	if not mem.has(p) or (mem[p] as PackedInt64Array)[0] != turn:
		return false
	if s.sight_log.turn != turn:
		return true
	if not watch.has(player):
		watch[player] = {"side": _side(s, PackedInt64Array([player])), "during": {}}
	var during: Dictionary = watch[player]["during"]
	if not during.has(at):
		during[at] = s.sight_log.during(at, watch[player]["side"])
	for e: PackedInt64Array in during[at]:
		if Hex.plot_distance(e[OverworldSightLog.PLOT], p, s.rules.width) <= e[OverworldSightLog.SIGHT]:
			return true
	return false


## The commanders a view knows by name: those it sees or saw last, and its own.
static func _met(cmds: Array, contacts: Array, own: Dictionary) -> Dictionary:
	var out := own.duplicate()
	for c: Dictionary in cmds + contacts:
		if c.get("kind", "commander") == "commander":
			out[int(c["id"])] = true
	return out


## The names of the commanders that events told to a view are about: added to
## its observation's names, so a fallen one can still be named.
static func name_in_events(s: OverworldState, events: Array[SimEvent], names: Dictionary) -> void:
	var cids := {}
	for ev in events:
		for k: String in ["commander"] + (_EVENT_FIELDS.get(ev.type, [[], [], []])[0] as Array):
			cids[int(ev.data.get(k, -1))] = true
	(names["commanders"] as Dictionary).merge(s.names.told(cids, [])["commanders"])


## Every player whose forces look for the lookers: they and their allies, as
## player -> true.
static func _side(s: OverworldState, lookers: PackedInt64Array) -> Dictionary:
	var out := {}
	for e in s.sight_log.entries:
		if not out.has(e[OverworldSightLog.PLAYER]) and _allied(s, lookers, e[OverworldSightLog.PLAYER]):
			out[e[OverworldSightLog.PLAYER]] = true
	return out


static func _redact(ev: SimEvent, keys: Array) -> SimEvent:
	var data := {}
	for k: String in keys:
		if ev.data.has(k):  # optional keys (a mission_ended winner)
			data[k] = ev.data[k]
	var redacted := SimEvent.new(ev.type, data)
	redacted.source = ev.source
	redacted.seq = ev.seq
	redacted.tick = ev.tick
	redacted.at = ev.at
	return redacted
