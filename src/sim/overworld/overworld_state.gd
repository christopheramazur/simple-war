class_name OverworldState
extends SimContext
## The overworld: one hex map, its features and (later) commanders, convoys
## and fog. GDD 02 §2.9, 04 §4.2.

var rules: OverworldRules
var features: OverworldFeatures
var commanders: OverworldCommanders
var engagements: OverworldEngagements
var squads: OverworldSquads
var detachments: OverworldDetachments
var items: OverworldItems
## What its commanders, places and squads are called.
var names: OverworldNames = OverworldNames.new()
## Turns resolved so far.
var turn: int = 0
## Planned routes: commander ID -> plots to enter, in order (start excluded).
## Set during planning by OverworldOrders; cleared when the turn resolves.
var routes: Dictionary = {}
## Convoys steered by hand (sw-kys.8): detachment ID -> the plots it still
## has to enter, in order, across turns; its destination is the last one.
var convoy_routes: Dictionary = {}
## Planned activities: commander ID -> {"activity": String, "plot": int}.
## Set during planning; performed if the commander ends the turn there.
var activities: Dictionary = {}
## Planned owner actions (U1Q24): feature ID -> {"player", "buys":
## PackedStringArray of recruits squad / sells item IDs, in planned order}.
## Set during planning by OverworldOrders.set_owner_action; resolved and
## cleared by OverworldOwnerActions.
var owner_orders: Dictionary = {}
## Dwelling growth (U1Q35): feature ID -> {squad template index -> squads
## accumulated but not bought yet}. Convoys.grow adds each owned feature's
## growth per turn; an owner buy spends one. Zero entries are erased, so a
## feature with nothing available holds no entry.
var stock: Dictionary = {}
## Dwelling investment (U1Q35): feature ID -> {squad template index -> work
## units left}. An owner invests when none is available; each investment adds
## the option's turns in units, and Convoys.grow takes one unit a turn and
## makes a squad every `turns` units.
var investing: Dictionary = {}
## Planned drop-offs (R4Q13): commander ID -> {"step" (route index the
## drop follows, -1 = before moving), "plot"}. Cleared when the turn resolves.
var drops: Dictionary = {}
## Supply lines (R5Q10, R6Q13): producing feature ID -> {"player", "plot",
## "commander"} (one of plot and commander is -1). A line lapses when the
## feature changes hands.
var supply_lines: Dictionary = {}
## Trigger variables (campaign state) and fire counts (Triggers).
var vars: Dictionary = {}
## How the mission ended ({} = still running): {"outcome" (won / lost,
## or drew), "key", "text", "turn"}, set by a trigger's end_mission or a
## built-in win condition (OverworldVictory, which adds "winner").
var outcome: Dictionary = {}
var fired: Dictionary = {}
## Dialogue progress: dialogue template ID -> the node the player is at (Dialogue.END once it has ended). Saved, hashed.
var dialogues: Dictionary = {}
## Value per player, the sole resource (R5Q11).
var value: Dictionary = {}
## Uncertain-outcome interactions presented this turn (R6Q14): [{"plot",
## "feature" (ID), "player"}], rebuilt as each turn resolves.
var offers: Array[Dictionary] = []
## Fog of war memory (R8Q4): player -> {plot -> PackedInt64Array [turn last
## seen, then (feature ID, template, owner) per feature]}. Kept by
## OverworldVision.
var memory: Dictionary = {}
## Surveyed ground: player -> {plot -> PackedInt64Array [turn, then (feature
## ID, template, -1) per landmark]} for hexes made out from afar and not yet
## seen. Kept by OverworldSurvey.
var surveyed: Dictionary = {}
## The plot records observations give each player, kept between them
## (OverworldPlotCache; a cache of memory and surveyed, never saved or hashed).
## Writers of memory and surveyed tell it which plots changed.
var observed: OverworldPlotCache = OverworldPlotCache.new()
## Where hostile forces were last seen: player -> {key -> PackedInt64Array}
## (OverworldContacts, which owns it).
var contacts: Dictionary = {}
## Who looked from where, when, during the last resolved turn. It follows from
## the turn, so it is never hashed; the session saves it beside the events.
var sight_log: OverworldSightLog = OverworldSightLog.new()
## Alliances: player -> team. Players on one team are allies; a player not
## listed is a team of its own. Set up by campaigns and matches.
var teams: Dictionary = {}
## Battleforce plans (OverworldBattleforce): commander ID -> {"preset",
## "squads" (PackedInt64Array), "lead"}. Kept across turns.
var battleforces: Dictionary = {}
## Players' own battleforce presets: player -> {name -> {"prefer", "avoid"}}.
var presets: Dictionary = {}
## Derived cache, plot -> feature rows (ascending template index). Rebuilt
## by reindex(); never hashed or saved.
var plot_features: Dictionary = {}
## Scratch: path searches worth asking again (OverworldPath). Never hashed or
## saved.
var searches: Array[HexSearch] = []


func _init(context_id: int, overworld_rules: OverworldRules, seed_value: int = 0) -> void:
	super(context_id, &"overworld", seed_value)
	rules = overworld_rules
	names.seed_value = seed_value
	features = OverworldFeatures.new()
	commanders = OverworldCommanders.new()
	engagements = OverworldEngagements.new()
	squads = OverworldSquads.new()
	detachments = OverworldDetachments.new()
	items = OverworldItems.new()
	add_table(features)
	add_table(commanders)
	add_table(engagements)
	add_table(squads)
	add_table(detachments)
	add_table(items)


## A new overworld with its map generated from the seed.
static func create(context_id: int, overworld_rules: OverworldRules, seed_value: int) -> OverworldState:
	var s := OverworldState.new(context_id, overworld_rules, seed_value)
	MapGen.generate(s)
	return s


## Feature rows on a plot, by ascending template index.
func features_at(p: int) -> PackedInt64Array:
	return plot_features.get(p, PackedInt64Array())


## The row of feature template f on plot p, or -1.
func feature_row(p: int, f: int) -> int:
	for row in features_at(p):
		if features.tmpl[row] == f:
			return row
	return -1


func value_of(player: int) -> int:
	return int(value.get(player, 0))


func add_value(player: int, amount: int, source: StringName) -> void:
	if amount == 0:
		return
	value[player] = value_of(player) + amount
	events.push(&"value_changed", {"player": player, "amount": amount, "source": source}, tick)


func team_of(player: int) -> int:
	return int(teams.get(player, player))


## Whether two players are enemies: different teams.
func hostile(a: int, b: int) -> bool:
	return team_of(a) != team_of(b)


## Guard squads on a plot (neutral guards, R4Q14): the union of its
## features' guard lists. Empty = unguarded.
func guard_at(p: int) -> PackedStringArray:
	var out := PackedStringArray()
	for row in features_at(p):
		if features.cleared[row] == 0:
			out.append_array(rules.hf_guard[features.tmpl[row]])
	return out


## The engagement on a plot (a battle tile), or -1.
func engagement_at(p: int) -> int:
	for row in engagements.count():
		if engagements.plot[row] == p:
			return engagements.id_at(row)
	return -1


## Movement points to enter a plot: the map's base cost plus its features'
## costs, at least 1. -1 = impassable.
func move_cost(p: int) -> int:
	var tmpls := PackedInt64Array()
	for row in features_at(p):
		tmpls.append(features.tmpl[row])
	return rules.cost_of(tmpls)


## Adds feature f to plot p (no-op if it is already there). Returns its ID.
func add_feature(p: int, f: int, owner: int = 0) -> int:
	var row := feature_row(p, f)
	if row >= 0:
		return features.id_at(row)
	var id := features.spawn({&"plot": p, &"tmpl": f, &"owner": owner})
	names.name_place(rules, p, f)
	# Spawning appends a row and moves none, so the cache updates in place.
	_index(p, f, features.row_of(id))
	return id


## Adds feature f to every plot of `plots` (each at most once) that lacks it:
## add_feature for each in turn, with the same IDs, in one pass (map
## generation, sw-f7ud).
func add_features(plots: PackedInt64Array, f: int, owner: int = 0) -> void:
	var fresh := PackedInt64Array()
	for p in plots:
		if feature_row(p, f) < 0:
			fresh.append(p)
	var row := features.spawn_many(fresh.size(), {&"plot": fresh, &"tmpl": f, &"owner": owner})
	for p in fresh:
		_index(p, f, row)
		row += 1
		names.name_place(rules, p, f)


## Puts a row of template f into plot p's list, by ascending template.
func _index(p: int, f: int, row: int) -> void:
	var list := features_at(p)
	var at := list.size()
	while at > 0 and features.tmpl[list[at - 1]] > f:
		at -= 1
	list.insert(at, row)
	plot_features[p] = list


## Despawning swap-removes: the last row takes the freed one, so only those
## two rows' plots change in the cache.
func remove_feature(id: int) -> void:
	var row := features.row_of(id)
	if row < 0:
		return
	var p := features.plot[row]
	var last := features.count() - 1
	var moved_plot := features.plot[last]
	features.despawn(id)
	var list := features_at(p)
	list.remove_at(list.find(row))
	if list.is_empty():
		plot_features.erase(p)
	else:
		plot_features[p] = list
	if row != last:
		var other := features_at(moved_plot)
		other[other.find(last)] = row
		plot_features[moved_plot] = other


## Rebuilds plot_features from the table (after a restore).
func reindex() -> void:
	plot_features = {}
	for row in features.count():
		_index(features.plot[row], features.tmpl[row], row)


func _snapshot_extra(snap: Dictionary) -> void:
	var r := {}
	for cid: int in routes:
		r[cid] = (routes[cid] as PackedInt64Array).duplicate()
	var cr := {}
	for did: int in convoy_routes:
		cr[did] = (convoy_routes[did] as PackedInt64Array).duplicate()
	snap["overworld"] = {"turn": turn, "routes": r, "convoy_routes": cr, "activities": activities.duplicate(true), "owner_orders": owner_orders.duplicate(true), "drops": drops.duplicate(true),
		"supply_lines": supply_lines.duplicate(true),
		"stock": stock.duplicate(true), "investing": investing.duplicate(true),
		"value": value.duplicate(), "offers": offers.duplicate(true),
		"memory": memory.duplicate(true), "surveyed": surveyed.duplicate(true), "contacts": contacts.duplicate(true),
		"teams": teams.duplicate(), "names": names.snapshot(),
		"battleforces": battleforces.duplicate(true), "presets": presets.duplicate(true),
		"vars": vars.duplicate(), "dialogues": dialogues.duplicate(), "fired": fired.duplicate(), "outcome": outcome.duplicate()}


func _restore_extra(snap: Dictionary) -> void:
	turn = snap["overworld"]["turn"]
	routes = {}
	var r: Dictionary = snap["overworld"].get("routes", {})
	for cid: int in r:
		routes[cid] = (r[cid] as PackedInt64Array).duplicate()
	convoy_routes = {}
	var cr: Dictionary = snap["overworld"].get("convoy_routes", {})
	for did: int in cr:
		convoy_routes[did] = (cr[did] as PackedInt64Array).duplicate()
	activities = (snap["overworld"].get("activities", {}) as Dictionary).duplicate(true)
	owner_orders = (snap["overworld"].get("owner_orders", {}) as Dictionary).duplicate(true)
	drops = (snap["overworld"].get("drops", {}) as Dictionary).duplicate(true)
	supply_lines = (snap["overworld"].get("supply_lines", {}) as Dictionary).duplicate(true)
	stock = (snap["overworld"].get("stock", {}) as Dictionary).duplicate(true)
	investing = (snap["overworld"].get("investing", {}) as Dictionary).duplicate(true)
	value = (snap["overworld"].get("value", {}) as Dictionary).duplicate()
	offers.assign((snap["overworld"].get("offers", []) as Array).duplicate(true))
	memory = (snap["overworld"].get("memory", {}) as Dictionary).duplicate(true)
	surveyed = (snap["overworld"].get("surveyed", {}) as Dictionary).duplicate(true)
	contacts = (snap["overworld"].get("contacts", {}) as Dictionary).duplicate(true)
	teams = (snap["overworld"].get("teams", {}) as Dictionary).duplicate()
	names.restore(snap["overworld"].get("names", {}))
	battleforces = (snap["overworld"].get("battleforces", {}) as Dictionary).duplicate(true)
	presets = (snap["overworld"].get("presets", {}) as Dictionary).duplicate(true)
	vars = (snap["overworld"].get("vars", {}) as Dictionary).duplicate()
	fired = (snap["overworld"].get("fired", {}) as Dictionary).duplicate()
	dialogues = (snap["overworld"].get("dialogues", {}) as Dictionary).duplicate()
	outcome = (snap["overworld"].get("outcome", {}) as Dictionary).duplicate()
	reindex()


## What the players know (player -> {key -> PackedInt64Array}) as one array,
## in key order, for the state hash.
static func _flat(known: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	var ids: Array = known.keys()
	ids.sort()
	for p: int in ids:
		var keys: Array = (known[p] as Dictionary).keys()
		keys.sort()
		out.append_array([p, keys.size()])
		for k: int in keys:
			var e: PackedInt64Array = known[p][k]
			out.append_array([k, e.size()])
			out.append_array(e)
	return out


func state_hash() -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(super.state_hash())
	h.update(PackedInt64Array([turn]).to_byte_array())
	var ids: Array = routes.keys()
	ids.sort()
	for cid: int in ids:
		h.update(PackedInt64Array([cid, (routes[cid] as PackedInt64Array).size()]).to_byte_array())
		h.update((routes[cid] as PackedInt64Array).to_byte_array())
	ids = convoy_routes.keys()
	ids.sort()
	for did: int in ids:
		h.update(PackedInt64Array([-did - 1, (convoy_routes[did] as PackedInt64Array).size()]).to_byte_array())
		h.update((convoy_routes[did] as PackedInt64Array).to_byte_array())
	var text := ""
	ids = activities.keys()
	ids.sort()
	for cid: int in ids:
		text += "A%d:%s:%s@%d;" % [cid, activities[cid]["activity"], activities[cid].get("option", ""), activities[cid]["plot"]]
	ids = owner_orders.keys()
	ids.sort()
	for fid: int in ids:
		text += "W%d:%d:%s;" % [fid, owner_orders[fid]["player"], ",".join(owner_orders[fid]["buys"])]
	ids = drops.keys()
	ids.sort()
	for cid: int in ids:
		text += "D%d:%d@%d;" % [cid, drops[cid]["step"], drops[cid]["plot"]]
	ids = supply_lines.keys()
	ids.sort()
	for fid: int in ids:
		var sl: Dictionary = supply_lines[fid]
		text += "S%d:%d:%d:%d;" % [fid, sl["player"], sl["plot"], sl["commander"]]
	ids = stock.keys()
	ids.sort()
	for fid: int in ids:
		var sk: Array = (stock[fid] as Dictionary).keys()
		sk.sort()
		for sq: int in sk:
			text += "G%d:%d:%d;" % [fid, sq, stock[fid][sq]]
	ids = investing.keys()
	ids.sort()
	for fid: int in ids:
		var ik: Array = (investing[fid] as Dictionary).keys()
		ik.sort()
		for sq: int in ik:
			text += "I%d:%d:%d;" % [fid, sq, investing[fid][sq]]
	var players: Array = value.keys()
	players.sort()
	for p: int in players:
		text += "V%d:%d;" % [p, value[p]]
	for o in offers:
		text += "O%d:%d:%d;" % [o["plot"], o["feature"], o["player"]]
	text += TriggerRules.hash_text(vars, fired)
	text += names.hash_text()
	var dkeys: Array = dialogues.keys()
	dkeys.sort()
	for k: String in dkeys:
		text += "D%s:%s;" % [k, dialogues[k]]
	if not outcome.is_empty():
		text += "M%s@%d;" % [outcome["outcome"], outcome["turn"]]
	players = teams.keys()
	players.sort()
	for p: int in players:
		text += "T%d:%d;" % [p, teams[p]]
	ids = battleforces.keys()
	ids.sort()
	for cid: int in ids:
		var bf: Dictionary = battleforces[cid]
		text += "B%d:%s:%s:%s;" % [cid, bf["preset"], bf["lead"], ",".join(Array(bf["squads"]).map(func(x: int) -> String: return str(x)))]
	players = presets.keys()
	players.sort()
	for p: int in players:
		var names: Array = (presets[p] as Dictionary).keys()
		names.sort()
		for n: String in names:
			var pr: Dictionary = presets[p][n]
			text += "P%d:%s:%s:%s;" % [p, n, ",".join(pr["prefer"]), ",".join(pr["avoid"])]
	for known: Dictionary in [memory, surveyed, contacts]:
		var flat := _flat(known)
		if not flat.is_empty():
			h.update(flat.to_byte_array())
	if not text.is_empty():
		h.update(text.to_utf8_buffer())
	return h.finish()
