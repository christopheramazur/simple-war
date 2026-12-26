class_name OverworldSessionQueries
extends RefCounted
## The session's queries (sw-4upn.16): observations, inspection, the
## glance summary, routes and the recorded turn's playback. Static functions
## on an OverworldSession, which owns all the state; read-only but for the
## caches the session keeps for them.


static func turn_cursor(s: OverworldSession, eid: int) -> BattleCursor:
	var rec: Dictionary = s._playback.get(eid, {})
	if not rec.has("cursor"):
		rec["cursor"] = BattleCursor.new(rec.get("start", {}), rec.get("rules"))
	return rec["cursor"]


static func tick_of_frame(frame: int, ticks: int) -> int:
	return clampi(frame, 0, ticks)


static func playback_relation(s: OverworldSession, view: Variant, eid: int, frame: int, a: int, b: int) -> Array:
	var v := Perspective.of(view)
	var st := _moment(s, v, eid, frame)
	return SquadRelation.facts(st, v, a, b) if st != null else []


static func playback(s: OverworldSession, view: Variant) -> Dictionary:
	var v := Perspective.of(view)
	var out := {}
	PerfRecorder.begin(&"playback_build")
	for eid: int in s._playback:
		if _fought(s, eid, v):
			out[eid] = BattleProjection.entry(s._playback[eid], v)
	PerfRecorder.end(&"playback_build")
	return out


## Whether `view` may watch the recorded turn of battle `eid`: there is one,
## and a one-player view fought in it.
static func _fought(s: OverworldSession, eid: int, view: Perspective) -> bool:
	var rec: Dictionary = s._playback.get(eid, {})
	return not rec.is_empty() and may_view(s, view) and (not view.is_player() or (rec["players"] as PackedInt64Array).has(view.player))


## The battle state playback frame `frame` of battle `eid`'s last turn shows
## (unresolved: exactly what the live battle had at that tick), or null: no
## such battle or frame for `view`, or a record with no usable snapshot (an
## old one). Read-only, and only until the next seek.
static func _moment(s: OverworldSession, view: Perspective, eid: int, frame: int) -> BattleState:
	if not _fought(s, eid, view) or frame < 0 or frame >= (s._playback[eid]["frames"] as Array).size():
		return null
	var c := turn_cursor(s, eid)
	return c.seek_unresolved(tick_of_frame(frame, c.ticks))


static func playback_moment(s: OverworldSession, view: Variant, eid: int, frame: int) -> Dictionary:
	var v := Perspective.of(view)
	var rec: Dictionary = s._playback.get(eid, {})
	var key := "%s:%d" % [v.key(), frame]
	if String(rec.get("moment_key", "")) == key and may_view(s, v):
		return rec["moment"]
	PerfRecorder.begin(&"playback_moment")
	var st := _moment(s, v, eid, frame)
	var out := {}
	if st != null:
		out = BattleProjection.observe(st, v, _allies_in(s, st, v), false)
		out["engagement"] = eid
		_call_squads(s, _links(s, eid), out["squads"], v)
		rec["moment_key"] = key
		rec["moment"] = out
	PerfRecorder.end(&"playback_moment")
	return out


static func playback_inspect(s: OverworldSession, view: Variant, eid: int, frame: int, squad_id: int) -> Dictionary:
	var v := Perspective.of(view)
	var st := _moment(s, v, eid, frame)
	return _inspect_in(s, st, v, squad_id, _links(s, eid)) if st != null else {}


static func may_view(s: OverworldSession, view: Perspective) -> bool:
	return view.is_player() or may_reveal(s)


static func may_reveal(s: OverworldSession) -> bool:
	return s.open_view or s.locked or not s.state.outcome.is_empty()


static func observe(s: OverworldSession, view: Variant) -> Dictionary:
	var v := Perspective.of(view)
	if not may_view(s, v):
		return {}
	var o := OverworldVision.observe(s.state, v)
	o["phase"] = s.phase_name()
	o["remaining_ms"] = s.clock.remaining_ms(v.player) if v.is_player() else 0  # a player's own time
	o["width"] = s.rules.width
	o["height"] = s.rules.height
	var told := OverworldVision.filter_events(s.state, v, s.last_events)
	OverworldVision.name_in_events(s.state, told, o["names"])
	o["events"] = told.map(func(e: SimEvent) -> Dictionary: return e.to_dict())
	for bt: Dictionary in o["battles"]:
		bt["battle"] = s.battles.has(bt["engagement"])
	o["reactions"] = OverworldSessionInputs.reaction_opportunities(s, v.player)
	o["outcome"] = s.state.outcome.duplicate()
	return o


static func observe_battle(s: OverworldSession, view: Variant, engagement_id: int) -> Dictionary:
	var v := Perspective.of(view)
	var b: OverworldBattle = s.battles.get(engagement_id)
	if b == null or not may_view(s, v) or (v.is_player() and not b.state.players.has(v.player)):
		return {}
	var o := BattleProjection.observe(b.state, v, _allies_in(s, b.state, v))
	o["engagement"] = engagement_id
	o["phase"] = s.phase_name()
	var mine := {}
	for bid: int in b.links:
		var id: int = b.links[bid]
		var row := b.state.squads.row_of(bid)
		if id >= 0 and row >= 0 and v.full(b.state.squads.player[row]):
			mine[bid] = id
	o["links"] = mine
	_call_squads(s, b.links, o["squads"], v)
	return o


## Gives the squads a view knows in full the names their side calls them by
## (OverworldNames): "2nd Rifle squad", "Voss's rifle squad". `links`: battle
## squad ID -> overworld squad ID.
static func _call_squads(s: OverworldSession, links: Dictionary, squads: Array, v: Perspective) -> void:
	var names := MapNames.new(s.rules)
	names.learn({"names": s.state.names.all()})
	for sq: Dictionary in squads:
		var id := int(links.get(int(sq["id"]), -1))
		if id >= 0 and v.full(int(sq["player"])):
			sq["name"] = names.squad_called(sq["name"], int(s.state.names.squads.get(id, 0)), int(s.state.names.led_by.get(id, -1)))


## Battle squad ID -> overworld squad ID of battle `eid`, or of its last
## recorded turn once it is over.
static func _links(s: OverworldSession, eid: int) -> Dictionary:
	var b: OverworldBattle = s.battles.get(eid)
	return b.links if b != null else (s._playback.get(eid, {}) as Dictionary).get("links", {})


static func battle_summary(s: OverworldSession, player: int, engagement_id: int) -> Dictionary:
	var b: OverworldBattle = s.battles.get(engagement_id)
	if b == null or not b.state.players.has(player):
		return {}
	var worst := _worst_own_band(b, player)
	if worst.is_empty():
		return {}
	var prev: int = (s._band_history.get(engagement_id, {}) as Dictionary).get(player, -1)
	var trend := "new"
	if prev >= 0:
		trend = "worsening" if worst["band"] < prev else ("improving" if worst["band"] > prev else "steady")
	return {"band": DataSchema.BANDS[worst["band"]], "pool": DataSchema.SIMPL[worst["pool"]], "squad": worst["squad"],
		"trend": trend, "prev_band": DataSchema.BANDS[prev] if prev >= 0 else ""}


## The lowest band across the player's own active squads and all five SIMPL
## pools, by the sim's own mapping (Pools.band): {"band", "pool", "squad"}
## of the first worst entry (store order breaks ties), or {} with no own
## squad fighting.
static func _worst_own_band(b: OverworldBattle, player: int) -> Dictionary:
	var out := {}
	var sq := b.state.squads
	for row in sq.count():
		if sq.player[row] != player or not sq.is_active(row):
			continue
		for p in DataSchema.SIMPL.size():
			var band := Pools.band(b.state, row, p)
			if out.is_empty() or band < int(out["band"]):
				out = {"band": band, "pool": p, "squad": sq.id_at(row)}
	return out


## Records every side's worst own band: the trend's reference point.
static func _record_bands(s: OverworldSession, eid: int, b: OverworldBattle) -> void:
	var h: Dictionary = s._band_history.get(eid, {})
	for p in b.state.players:
		var w := _worst_own_band(b, p)
		if not w.is_empty():
			h[p] = w["band"]
	s._band_history[eid] = h


static func inspect_battle(s: OverworldSession, view: Variant, engagement_id: int, squad_id: int) -> Dictionary:
	var v := Perspective.of(view)
	var b: OverworldBattle = s.battles.get(engagement_id)
	if b == null or not may_view(s, v) or (v.is_player() and not b.state.players.has(v.player)):
		return {}
	return _inspect_in(s, b.state, v, squad_id, b.links)


## Compiled preview battle rules by data hash and scenario (army details).
static var _preview_rules: Dictionary = {}


## Full details of an overworld squad for the army window (sw-iqz6.2): the
## squad as it would enter a battle now, on the map's default battlefield.
## {"squad": BattleProjection squad entry (units, health, SIMPL pools at the
## start of a battle), "inspect": Inspection.squad (weapons, abilities,
## stats), "rules": the BattleRules (names for SquadCard), "overworld": its
## OverworldArmies.view_ids entry (items, leader, size)}. {} unless `view`
## sees the owner's armies in full (fog: an enemy army shows nothing more
## than the observation) and the squad is alive.
static func inspect_army_squad(s: OverworldSession, view: Variant, squad_id: int) -> Dictionary:
	var v := Perspective.of(view)
	var os := s.state
	if os == null or os.squads.row_of(squad_id) < 0:
		return {}
	var owner := OverworldArmies.player_of(os, squad_id)
	var alive := os.squads.get_value(squad_id, &"alive")
	if owner < 0 or alive <= 0 or not v.full(owner):
		return {}
	var scenario := os.rules.battle_scenario
	var key := "%s|%s" % [s.data_hash, scenario]
	var br: BattleRules = _preview_rules.get(key)
	if br == null:
		br = BattleRules.compile(s.templates, scenario, s.data_hash)
		_preview_rules[key] = br
	if not br.is_valid() or br.sides.is_empty():
		return {}
	var tmpl := br.squad_index(os.rules.squad_ids[os.squads.get_value(squad_id, &"tmpl")])
	if tmpl < 0:
		return {}
	var st := BattleState.new(0, br, 0)
	var side: Dictionary = br.sides[0]
	var facing: int = side["facing"]
	var spot := OverworldBattles.default_spot(side["deploy"], 0, 0, facing)
	var bid := BattleSetup.spawn_squad(st, owner, tmpl, spot[0], spot[1], facing, alive,
		WarChest.gear(os, squad_id, alive))
	if bid < 0:
		return {}
	Centroids.update(st)
	var entry := {}
	for q: Dictionary in BattleProjection.observe(st, owner, PackedInt64Array(), false).get("squads", []):
		if int(q["id"]) == bid:
			entry = q
	var ow: Array = OverworldArmies.view_ids(os, PackedInt64Array([squad_id]))
	entry["id"] = squad_id
	var insp := Inspection.squad(st, bid, owner)
	insp["id"] = squad_id
	return {"squad": entry, "inspect": insp, "rules": br, "overworld": ow[0] if not ow.is_empty() else {}}


## Inspection.squad of a squad `view` sees in `st`, with "visibility" for a
## squad shown in full; {} for one it does not see.
static func _inspect_in(s: OverworldSession, st: BattleState, view: Perspective, squad_id: int, links: Dictionary) -> Dictionary:
	var row := st.squads.row_of(squad_id)
	if row < 0 or not BattleSight.sees(st, view, row, _allies_in(s, st, view)):
		return {}
	var out := Inspection.squad(st, squad_id, view)
	if view.full(st.squads.player[row]):
		out["visibility"] = _visibility(s, st, st.squads.player[row], row)
	_call_squads(s, links, [out], view)
	return out


## Whether an enemy has spotted the player's own squad at `row`, and whether
## it can be inspected (it is on the field and not hidden by deployment).
static func _visibility(s: OverworldSession, st: BattleState, player: int, row: int) -> Dictionary:
	var spotted := false
	var inspectable := false
	for p in st.players:
		if p == player or not s.state.hostile(p, player):
			continue
		if st.squads.seen_by[row] & BattleSquads.bit(p) == 0:
			continue
		spotted = true
		var theirs := Perspective.of_player(p)
		inspectable = inspectable or BattleSight.sees(st, theirs, row, _allies_in(s, st, theirs))
	return {"spotted": spotted, "inspectable": inspectable}


## The other players in battle `st` on a one-player view's team
## (OverworldState.teams); none for the other perspectives.
static func _allies_in(s: OverworldSession, st: BattleState, view: Perspective) -> PackedInt64Array:
	var out := PackedInt64Array()
	if view.is_player():
		for p in st.players:
			if p != view.player and not s.state.hostile(p, view.player):
				out.append(p)
	return out


## `moment`: an earlier observation of that view (a frame of OverworldFilm) to
## read instead of the present.
static func inspect_plot(s: OverworldSession, view: Variant, plot: int, moment: Dictionary = {}) -> Dictionary:
	var v := Perspective.of(view)
	var out := {"plot": plot, "known": false, "visible": false, "surveyed": false, "cost": -1, "features": [], "commanders": [],
		"detachments": [], "contacts": [], "battle": false}
	if plot < 0 or plot >= s.rules.plot_count() or not _knows(s, v):
		return out
	var obs := moment if not moment.is_empty() else OverworldVision.observe(s.state, v, plot)
	var entry: Dictionary = _plot_entry(obs, plot)
	if entry.is_empty():
		return out
	out["known"] = true
	out["surveyed"] = not (obs["plots"] as Dictionary).has(plot)
	out["visible"] = bool(entry.get("visible", false))
	for c: Dictionary in obs.get("contacts", []):
		if int(c["plot"]) == plot:
			out["contacts"].append(c)
	out["cost"] = OverworldVision.known_cost(s.state, v, plot)
	for f: Dictionary in entry.get("features", []):
		var fact := _feature_facts(s, obs, int(f["id"]), int(f["tmpl"]), int(f.get("owner", 0)))
		if not fact.is_empty():
			out["features"].append(fact)
	for c: Dictionary in obs.get("commanders", []):
		if int(c["plot"]) == plot:
			out["commanders"].append({"id": c["id"], "player": c["player"], "tmpl": c["tmpl"], "engagement": c["engagement"],
				"squads": (c["army"] as Array).size() if c.has("army") else -1})
	for d: Dictionary in obs.get("detachments", []):
		if int(d["plot"]) == plot:
			var names := PackedStringArray()
			for q: Dictionary in d.get("squads", []):
				names.append(MapNames.new(s.rules).squad(q))
			out["detachments"].append({"id": d["id"], "player": d["player"], "convoy": d.get("convoy", false), "band": d.get("band", ""), "squads": names})
	for b: Dictionary in obs.get("battles", []):
		if int(b["plot"]) == plot:
			out["battle"] = true
	return out


static func inspect_feature(s: OverworldSession, view: Variant, feature_id: int) -> Dictionary:
	var v := Perspective.of(view)
	if not _knows(s, v):
		return {}
	var row := s.state.features.row_of(feature_id)
	if row < 0:
		return {}
	var plot := s.state.features.plot[row]
	var obs := OverworldVision.observe(s.state, v, plot)
	var entry: Dictionary = _plot_entry(obs, plot)
	for f: Dictionary in entry.get("features", []):
		if int(f["id"]) != feature_id:
			continue
		var out := _feature_facts(s, obs, feature_id, int(f["tmpl"]), int(f.get("owner", 0)))
		if out.is_empty():
			return {}
		out["plot"] = plot
		out["visible"] = bool(entry.get("visible", false))
		out["turn"] = int(entry.get("turn", -1))
		return out
	return {}


## What the observation knows of a plot: explored, else surveyed ({} = neither).
static func _plot_entry(obs: Dictionary, plot: int) -> Dictionary:
	var seen: Dictionary = obs["plots"]
	return seen[plot] if seen.has(plot) else (obs.get("surveyed", {}) as Dictionary).get(plot, {})


## Whether hex and site facts can be asked for `view`: not refused, and a
## player of this match when it is one player's.
static func _knows(s: OverworldSession, view: Perspective) -> bool:
	return may_view(s, view) and (not view.is_player() or s._players.has(view.player))


## One feature's facts (see inspect_plot), from the observation `obs` of the
## player: its template `t` and the owner it is known to have. {} if the
## template is unknown.
static func _feature_facts(s: OverworldSession, obs: Dictionary, fid: int, t: int, owner: int) -> Dictionary:
	if t < 0 or t >= s.rules.hf_names.size():
		return {}
	var production: Dictionary = obs.get("production", {})
	var lines: Dictionary = obs.get("supply_lines", {})
	var guard := PackedStringArray()
	for g in s.rules.hf_guard[t]:
		var gi := s.rules.squad_index(g)
		guard.append(s.rules.sq_names[gi] if gi >= 0 else g)
	var acts := PackedStringArray()
	for i in OverworldRules.ACTIVITIES.size():
		if s.rules.hf_activities[t] & (1 << i) != 0:
			acts.append(OverworldRules.ACTIVITIES[i])
	var own := owner > 0 and owner == int(obs.get("player", -1))
	var recruits := []
	# Dwelling growth (U1Q35): the owner alone sees how many squads have
	# accumulated (`available`, -1 for everyone else) and the option's `growth`
	# and `turns`.
	var st: Dictionary = s.state.stock.get(fid, {}) if own else {}
	for i in range(0, s.rules.hf_recruits[t].size(), 2):
		var sq := s.rules.hf_recruits[t][i]
		recruits.append({"id": s.rules.squad_ids[sq], "name": s.rules.sq_names[sq], "cost": s.rules.hf_recruits[t][i + 1],
			"growth": s.rules.growth_of(t, sq), "turns": s.rules.invest_turns_of(t, sq),
			"available": int(st.get(sq, 0)) if own else -1})
	var hires := []
	for i in range(0, s.rules.hf_hires[t].size(), 2):
		var cm := s.rules.hf_hires[t][i]
		hires.append({"id": s.rules.commander_ids[cm], "name": s.rules.cm_names[cm], "cost": s.rules.hf_hires[t][i + 1],
			"trait": String(s.rules.trait_of(cm).get("name", ""))})
	var produces := []
	var opts := s.rules.hf_produces[t]
	var made: Dictionary = production.get(fid, {})
	@warning_ignore("integer_division")
	for i in opts.size() / OverworldRules.PRODUCTION_STRIDE:
		var o := i * OverworldRules.PRODUCTION_STRIDE
		var what := s.rules.sq_names[opts[o]] if opts[o] >= 0 else "%d × %s" % [opts[o + 4], s.rules.it_names[opts[o + 3]] if opts[o + 3] >= 0 else "item"]
		var chosen: bool = not made.is_empty() and int(made["output"]) == i
		produces.append({"name": what, "turns": opts[o + 1], "cost": opts[o + 2], "selected": chosen,
			"progress": int(made["progress"]) if chosen else -1})
	return {"id": fid, "tmpl": t, "name": s.rules.hf_names[t], "owner": owner,
		"controllable": s.rules.hf_controllable[t] == 1, "guard": guard, "value_per_turn": s.rules.hf_value_per_turn[t],
		"cache_value": s.rules.hf_cache_value[t], "activities": acts, "recruits": recruits, "hires": hires, "produces": produces,
		"line": (lines.get(fid, {}) as Dictionary).duplicate(),
		"actions": _owner_actions(s, obs, fid, t, produces) if own else [],
		"buys": _planned_buys(s, obs, fid, t) if own else []}


## The owner actions a feature offers its owner (U1Q24, GDD 04 §4.4): a buy
## per recruits squad or sells item, and a hire per hires commander
## ({"action": "buy" or "hire", "option" (its ID), "name", "cost" (plain),
## "price" (with the remote markup), "markup"}),
## an output per production option ({"action": "output", "option" (its
## index), "name", "turns", "cost", "selected"}) and "rally" when the
## feature allows it. Every action has a "reason": "" if it can be planned
## now, else why not (engaged, contested, no squad in stock and none
## investable, or the Value). A squad option also has "available" (squads in
## stock) and "invested" (turns of investment paid).
static func _owner_actions(s: OverworldSession, obs: Dictionary, fid: int, t: int, produces: Array) -> Array:
	var out := []
	var plot := s.state.features.plot[s.state.features.row_of(fid)]
	var value := int(obs.get("value", 0))
	var stock: Dictionary = s.state.stock.get(fid, {})
	var investing: Dictionary = s.state.investing.get(fid, {})
	var blocked := ""
	if s.state.engagement_at(plot) >= 0:
		blocked = OverworldOwnerActions.ENGAGED
	elif OverworldOwnerActions.contested(s.state, int(obs.get("player", -1)), plot):
		blocked = OverworldOwnerActions.CONTESTED
	var ids := []
	if s.rules.has_owner_action(t, "buy"):
		for i in range(0, s.rules.hf_recruits[t].size(), 2):
			ids.append(s.rules.squad_ids[s.rules.hf_recruits[t][i]])
		for i in range(0, s.rules.hf_sells[t].size(), 3):
			ids.append(s.rules.item_ids[s.rules.hf_sells[t][i]])
	if s.rules.has_owner_action(t, "hire"):
		for i in range(0, s.rules.hf_hires[t].size(), 2):
			ids.append(s.rules.commander_ids[s.rules.hf_hires[t][i]])
	for id: String in ids:
		var o := _purchase(s, t, id)
		var why := blocked
		var sq := s.rules.squad_index(id)
		if why.is_empty() and sq >= 0 and s.rules.has_owner_action(t, "buy"):
			# Dwelling growth (U1Q35): a squad can still be bought from stock
			# or invested in; otherwise the buy is refused.
			if int(stock.get(sq, 0)) == 0 and s.rules.invest_turns_of(t, sq) <= 0:
				why = OverworldOwnerActions.NO_STOCK
			o.merge({"available": int(stock.get(sq, 0)), "invested": int(investing.get(sq, 0))})
		if why.is_empty() and value < int(o["price"]):
			why = OverworldOwnerActions.NO_VALUE
		o.merge({"action": s.rules.purchase_action(id), "option": id, "markup": s.rules.hf_markup[t], "reason": why})
		out.append(o)
	if s.rules.has_owner_action(t, "output"):
		for i in produces.size():
			var p: Dictionary = produces[i]
			out.append({"action": "output", "option": str(i), "name": p["name"], "turns": p["turns"], "cost": p["cost"],
				"selected": p["selected"], "reason": ""})
	if s.rules.has_owner_action(t, "rally"):
		out.append({"action": "rally", "option": "", "name": "Rally point", "reason": ""})
	return out


## The buys planned at feature fid, in order: [{"option", "name", "price"}]
## (own features only; the observation's owner_orders).
static func _planned_buys(s: OverworldSession, obs: Dictionary, fid: int, t: int) -> Array:
	var order: Dictionary = (obs.get("owner_orders", {}) as Dictionary).get(fid, {})
	var out := []
	for opt: String in order.get("buys", PackedStringArray()):
		var o := _purchase(s, t, opt)
		if not o.is_empty():
			out.append({"option": opt, "name": o["name"], "price": o["price"]})
	return out


## What feature t sells or hires out as `option`: {"name" (an item's with its
## count), "cost" (plain), "price" (with the remote markup)}, {} if nothing.
static func _purchase(s: OverworldSession, t: int, option: String) -> Dictionary:
	var r := s.rules
	var hire := r.hire_option(t, option)
	if not hire.is_empty():
		return {"name": r.cm_names[hire[0]], "cost": r.hire_cost(t, hire[0]), "price": hire[1]}
	var buy := r.buy_option(t, option)
	if buy.is_empty():
		return {}
	if buy[0] >= 0:
		return {"name": r.sq_names[buy[0]], "cost": r.recruit_cost(t, buy[0]), "price": buy[3]}
	return {"name": r.it_names[buy[1]] if buy[2] == 1 else "%d × %s" % [buy[2], r.it_names[buy[1]]],
		"cost": _sell_cost(s, t, buy[1]), "price": buy[3]}


## An item's plain (markup-free) cost at feature t's sells.
static func _sell_cost(s: OverworldSession, t: int, item: int) -> int:
	var opts := s.rules.hf_sells[t]
	for i in range(0, opts.size(), 3):
		if opts[i] == item:
			return opts[i + 2]
	return -1


static func activity_offers(s: OverworldSession, player: int, commander_id: int) -> Array:
	var out := []
	var c := s.state.commanders
	var row := c.row_of(commander_id)
	if row < 0 or c.player[row] != player or c.engagement[row] >= 0:
		return out
	var r := s.rules
	var here := OverworldVision.known_tmpls(s.state, player, OverworldOrders.route_end(s.state, commander_id), OverworldVision.sight(s.state, player))
	for activity in OverworldRules.ACTIVITIES:
		for t in here:
			if not r.has_activity(t, activity):
				continue
			var options := PackedStringArray([""])
			if activity == "recruit":
				options = _options(r.hf_recruits[t], r.squad_ids)
			elif activity == "hire":
				options = _options(r.hf_hires[t], r.commander_ids)
			for option in options:
				var bill := OverworldOrders.weigh_activity(s.state, commander_id, t, activity, option)
				out.append({"activity": activity, "option": option, "site": r.hf_names[t], "cost": bill["cost"], "why": bill["why"]})
			break  # the first site that offers it is the one an order uses
	return out


## The IDs in a site's [index, price, ...] list.
static func _options(list: PackedInt64Array, ids: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for i in range(0, list.size(), 2):
		out.append(ids[list[i]])
	return out


static func reach(s: OverworldSession, player: int, commander_id: int) -> Dictionary:
	var row := s.state.commanders.row_of(commander_id)
	if row < 0 or s.state.commanders.player[row] != player:
		return {}
	var budget := Commanders.budget(s.state, row)
	var costs := OverworldVision.known_costs(s.state, player)
	var spent := 0
	for p: int in s.state.routes.get(commander_id, PackedInt64Array()):
		spent += maxi(costs[p], 0)
	var held := s.state.commanders.engagement[row] >= 0
	return {"budget": budget, "spent": spent,
		"reach": {} if held else OverworldPath.reach(s.state, s.state.commanders.plot[row], budget, player)}


static func path(s: OverworldSession, player: int, commander_id: int, to: int, via: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	var row := s.state.commanders.row_of(commander_id)
	if row < 0 or s.state.commanders.player[row] != player:
		return PackedInt64Array()
	var from := s.state.commanders.plot[row] if via.is_empty() else via[via.size() - 1]
	var costs := OverworldVision.known_costs(s.state, player)
	var full := OverworldPath.find(s.state, from, to, player, PackedByteArray(), costs)
	var budget := Commanders.budget(s.state, row)
	var out := via.duplicate()
	var spent := 0
	for p in via:
		spent += maxi(costs[p], 0)
	if full.is_empty():
		return PackedInt64Array()
	for p in full:
		spent += costs[p]
		if spent > budget:
			break
		out.append(p)
	return out
