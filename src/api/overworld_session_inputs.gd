class_name OverworldSessionInputs
extends RefCounted
## The session's inputs (sw-4upn.16): orders, battle drafts, reactions,
## ready and advance. Static functions on an OverworldSession, which owns all
## the state; the session's public methods of the same names call these.


static func dialogue_view(s: OverworldSession, id: String) -> Dictionary:
	if not s.templates.has(id) or s.templates.kind_of(id) != "dialogue":
		return {}
	var v := s.templates.values_of(id)
	var at: String = s.state.dialogues.get(id, String(v["start"]))
	var out := {"dialogue": id, "node": at, "ended": at == Dialogue.END, "speaker": "", "key": "", "text": "", "choices": []}
	if out["ended"]:
		return out
	var node: Dictionary = (v["nodes"] as Dictionary)[at]
	out["speaker"] = String(node.get("speaker", ""))
	out["key"] = String(node.get("key", ""))
	out["text"] = String(node.get("text", ""))
	var list: Array = node.get("choices", [])
	for i in Dialogue.available(s.state, v, at):
		var c: Dictionary = list[i]
		out["choices"].append({"index": i, "key": String(c.get("key", "")), "text": String(c.get("text", ""))})
	return out


static func dialogue_begin(s: OverworldSession, player: int, id: String) -> String:
	var err := _planning(s, player)
	if not err.is_empty():
		return err
	if not s.templates.has(id) or s.templates.kind_of(id) != "dialogue":
		return "unknown dialogue"
	if not s.state.dialogues.has(id):
		var v := s.templates.values_of(id)
		s.state.dialogues[id] = String(v["start"])
		Dialogue.enter(s.state, v, String(v["start"]))
		_log(s, player, "dialogue_begin", id)
	return ""


static func dialogue_pick(s: OverworldSession, player: int, id: String, choice: int) -> String:
	var err := _planning(s, player)
	if not err.is_empty():
		return err
	var view := dialogue_view(s, id)
	if view.is_empty():
		return "unknown dialogue"
	if not s.state.dialogues.has(id):
		return "the dialogue has not begun"
	if view["ended"]:
		return "the dialogue has ended"
	var v := s.templates.values_of(id)
	var node: Dictionary = (v["nodes"] as Dictionary)[view["node"]]
	var nxt := ""
	if node.has("choices"):
		if choice < 0 or not view["choices"].any(func(c: Dictionary) -> bool: return c["index"] == choice):
			return "that choice is not available"
		nxt = Dialogue.choose(s.state, v, view["node"], choice)
	elif choice != -1:
		return "this line has no choices"
	else:
		nxt = String(node.get("next", ""))
	if nxt.is_empty():
		s.state.dialogues[id] = Dialogue.END
	else:
		s.state.dialogues[id] = nxt
		Dialogue.enter(s.state, v, nxt)
	_log(s, player, "dialogue", {"dialogue": id, "choice": choice})
	return ""


static func set_route(s: OverworldSession, player: int, commander_id: int, plots: PackedInt64Array) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldOrders.set_route(s.state, player, commander_id, plots)
	if err.is_empty():
		_log(s, player, "route", {"commander": commander_id, "plots": plots.duplicate()})
	return err


static func set_drop_off(s: OverworldSession, player: int, commander_id: int, step: int, plot: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldOrders.set_drop_off(s.state, player, commander_id, step, plot)
	if err.is_empty():
		_log(s, player, "drop", {"commander": commander_id, "step": step, "plot": plot})
	return err


static func set_output(s: OverworldSession, player: int, feature_id: int, option: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = Convoys.set_output(s.state, player, feature_id, option)
	if err.is_empty():
		_log(s, player, "output", {"feature": feature_id, "option": option})
	return err


static func set_supply_line(s: OverworldSession, player: int, feature_id: int, plot: int, commander: int = -1) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = Convoys.set_line(s.state, player, feature_id, plot, commander)
	if err.is_empty():
		_log(s, player, "supply", {"feature": feature_id, "plot": plot, "commander": commander})
	return err


static func set_convoy_route(s: OverworldSession, player: int, detachment_id: int, plots: PackedInt64Array) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = Convoys.set_route(s.state, player, detachment_id, plots)
	if err.is_empty():
		_log(s, player, "convoy_route", {"detachment": detachment_id, "plots": plots.duplicate()})
	return err


static func convoy_reach(s: OverworldSession, player: int, detachment_id: int) -> Dictionary:
	var row := s.state.detachments.row_of(detachment_id)
	if row < 0 or s.state.detachments.player[row] != player or s.state.detachments.engagement[row] >= 0:
		return {}
	var mp := OverworldStats.movement_of(s.state, OverworldStats.BAND, detachment_id, s.rules.band_caravan)
	return {"budget": mp, "reach": OverworldPath.reach(s.state, s.state.detachments.plot[row], mp, player)}


static func convoy_path(s: OverworldSession, player: int, detachment_id: int, to: int, via: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	var row := s.state.detachments.row_of(detachment_id)
	if row < 0 or s.state.detachments.player[row] != player:
		return PackedInt64Array()
	var from := s.state.detachments.plot[row] if via.is_empty() else via[via.size() - 1]
	var way := OverworldPath.find(s.state, from, to, player)
	if way.is_empty():
		return PackedInt64Array()
	var out := via.duplicate()
	out.append_array(way)
	return out


static func rally(s: OverworldSession, player: int, detachment_id: int, plot: int, commander: int = -1) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = Convoys.rally(s.state, player, detachment_id, plot, commander)
	if err.is_empty():
		_log(s, player, "rally", {"detachment": detachment_id, "plot": plot, "commander": commander})
	return err


static func equip(s: OverworldSession, player: int, commander_id: int, item_id: int, squad_id: int, count: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = WarChest.equip(s.state, player, commander_id, item_id, squad_id, count)
	if err.is_empty():
		_log(s, player, "equip", {"commander": commander_id, "item": item_id, "squad": squad_id, "count": count})
	return err


static func unequip(s: OverworldSession, player: int, commander_id: int, item_id: int, count: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = WarChest.unequip(s.state, player, commander_id, item_id, count)
	if err.is_empty():
		_log(s, player, "unequip", {"commander": commander_id, "item": item_id, "count": count})
	return err


static func give_item(s: OverworldSession, player: int, from_commander: int, item_id: int, count: int, to_commander: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = WarChest.give(s.state, player, from_commander, item_id, count, to_commander)
	if err.is_empty():
		_log(s, player, "give", {"from": from_commander, "item": item_id, "count": count, "to": to_commander})
	return err


static func take_items(s: OverworldSession, player: int, commander_id: int, detachment_id: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = WarChest.take(s.state, player, commander_id, detachment_id)
	if err.is_empty():
		_log(s, player, "take", {"commander": commander_id, "detachment": detachment_id})
	return err


static func answer_offer(s: OverworldSession, player: int, feature_id: int, choice: String) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldTurn.answer(s.state, player, feature_id, choice)
	if err.is_empty():
		_log(s, player, "answer", {"feature": feature_id, "choice": choice})
	return err


static func set_owner_action(s: OverworldSession, player: int, feature_id: int, action: String, option: String = "") -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldOrders.set_owner_action(s.state, player, feature_id, action, option)
	if err.is_empty():
		_log(s, player, "owner_action", {"feature": feature_id, "action": action, "option": option})
	return err


static func cancel_owner_buy(s: OverworldSession, player: int, feature_id: int, index: int) -> String:
	var err := _planning(s, player)
	var order: Dictionary = s.state.owner_orders.get(feature_id, {})
	var buys: PackedStringArray = order.get("buys", PackedStringArray())
	if err.is_empty() and (order.get("player", -1) != player or index < 0 or index >= buys.size()):
		err = "no such buy"
	if err.is_empty():
		var keep := buys.duplicate()
		keep.remove_at(index)
		err = set_owner_action(s, player, feature_id, "")
		for opt in keep:
			if err.is_empty():
				err = set_owner_action(s, player, feature_id, s.rules.purchase_action(opt), opt)
	return err


static func set_activity(s: OverworldSession, player: int, commander_id: int, activity: String, option: String = "") -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldOrders.set_activity(s.state, player, commander_id, activity, option)
	if err.is_empty():
		_log(s, player, "activity", {"commander": commander_id, "activity": activity, "option": option})
	return err


static func set_battleforce(s: OverworldSession, player: int, commander_id: int, preset: String, squads: PackedInt64Array = PackedInt64Array(), lead: bool = true) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldBattleforce.set_plan(s.state, player, commander_id, preset, squads, lead)
	if err.is_empty():
		_log(s, player, "battleforce", {"commander": commander_id, "preset": preset, "squads": squads.duplicate(), "lead": lead})
	return err


static func save_preset(s: OverworldSession, player: int, name: String, prefer: PackedStringArray, avoid: PackedStringArray = PackedStringArray()) -> String:
	if not s._players.has(player):
		return "unknown player"
	var err := OverworldBattleforce.save_preset(s.state, player, name, prefer, avoid)
	if err.is_empty():
		_log(s, player, "preset", {"name": name, "prefer": prefer.duplicate(), "avoid": avoid.duplicate()})
	return err


static func submit_battle_orders(s: OverworldSession, player: int, engagement_id: int, orders: Array) -> PackedStringArray:
	var errs := PackedStringArray()
	var err := _planning(s, player)
	var b: OverworldBattle = s.battles.get(engagement_id)
	if err.is_empty() and (b == null or not b.state.players.has(player)):
		err = "not in that battle"
	if not err.is_empty():
		errs.append(err)
		return errs
	var kept := []
	for i in orders.size():
		var e := BattleOrders.validate(b.state, player, orders[i])
		if e.is_empty():
			kept.append((orders[i] as Dictionary).duplicate(true))
		else:
			errs.append("order %d: %s" % [i, e])
	var plan_err := BattleOrders.validate_plan(b.state, player, kept)
	if not plan_err.is_empty():
		errs.append("plan: " + plan_err)
		kept = []
	b.orders[player] = kept
	_drafts_changed(s, engagement_id)
	_log(s, player, "battle_orders", {"engagement": engagement_id, "orders": kept})
	return errs


static func submit_battle_deployment(s: OverworldSession, player: int, engagement_id: int, placements: Array) -> PackedStringArray:
	var errs := PackedStringArray()
	var err := _planning(s, player)
	var b: OverworldBattle = s.battles.get(engagement_id)
	if err.is_empty() and (b == null or not b.state.players.has(player)):
		err = "not in that battle"
	if err.is_empty() and not b.state.deploying:
		err = "the battle is not deploying"
	if not err.is_empty():
		errs.append(err)
		return errs
	var c := BattleDeploy.check(b.state, player, placements)
	b.deploys[player] = c["kept"]
	_deploy_draft_changed(s, engagement_id)
	_sync_deploying(s)
	_log(s, player, "battle_deploy", {"engagement": engagement_id, "placements": c["kept"]})
	return c["errors"]


## Tells the clock how many battles each player deploys in this Planning
## (a non-empty draft), for the deployment bonus (GDD 02 §2.2 Time).
static func _sync_deploying(s: OverworldSession) -> void:
	for p in s._players:
		var n := 0
		for eid: int in s.battles:
			var b: OverworldBattle = s.battles[eid]
			if b.state.players.has(p) and not (b.deploys.get(p, []) as Array).is_empty():
				n += 1
		s.clock.set_deploying(p, n)


## A deployment draft changed: the battle's cached reaction-window forecasts
## are stale. (C4's forecast_battle cache clears here too once it lands.)
static func _deploy_draft_changed(s: OverworldSession, engagement_id: int) -> void:
	s._opportunities.erase(engagement_id)
	s._telegraphs.erase(engagement_id)
	_drafts_changed(s, engagement_id)


## A draft of one battle changed (orders, deployment, arrivals): its cached
## forecasts no longer describe what the player would submit (sw-bafi.4).
static func _drafts_changed(s: OverworldSession, engagement_id: int) -> void:
	s._forecasts.erase(engagement_id)


static func forecast_battle(s: OverworldSession, player: int, engagement_id: int, orders: Array) -> Dictionary:
	var b: OverworldBattle = s.battles.get(engagement_id)
	if s.clock.phase != PulseClock.Phase.PLANNING or b == null or not b.state.players.has(player):
		return {}
	var fc := IntentForecast.run(b.state, s._battle_sim, player, orders, b.deploys.get(player, []))
	var per: Dictionary = s._forecasts.get(engagement_id, {})
	per[player] = fc
	s._forecasts[engagement_id] = per
	return fc


static func forecast_job(s: OverworldSession, player: int, engagement_id: int, orders: Array) -> Callable:
	var b: OverworldBattle = s.battles.get(engagement_id)
	if s.clock.phase != PulseClock.Phase.PLANNING or b == null or not b.state.players.has(player):
		return Callable()
	return IntentForecast.job(b.state, player, orders, b.deploys.get(player, []))


static func battle_relation(s: OverworldSession, view: Variant, engagement_id: int, a: int, other: int) -> Array:
	var v := Perspective.of(view)
	var bt: OverworldBattle = s.battles.get(engagement_id)
	if bt == null or s.clock.phase == PulseClock.Phase.EXECUTE or not OverworldSessionQueries.may_view(s, v) or (v.is_player() and not bt.state.players.has(v.player)):
		return []
	var fc: Dictionary = s._forecasts.get(engagement_id, {}).get(v.player, {})
	var opps := reaction_opportunities(s, v.player).filter(
		func(o: Dictionary) -> bool: return o["engagement"] == engagement_id)
	return RelationFacts.facts(bt.state, v, a, other, s.clock.phase, fc.get("contacts", []), opps)


static func reinforce(s: OverworldSession, player: int, commander_id: int, squad_id: int, place: Dictionary = {}) -> String:
	var err := _planning(s, player)
	var b: OverworldBattle = null
	if err.is_empty():
		var eid := s.state.commanders.get_value(commander_id, &"engagement") if s.state.commanders.is_alive(commander_id) else -1
		b = s.battles.get(eid)
		if b == null:
			err = "is not in a battle"
		elif not place.is_empty():
			err = OverworldBattles.place_error(s.state, b, player, squad_id, place)
		if err.is_empty():
			err = OverworldOrders.reinforce(s.state, player, commander_id, squad_id, _in_field(s, b, commander_id))
			if err.is_empty():
				_drafts_changed(s, s.state.commanders.get_value(commander_id, &"engagement"))
	if err.is_empty():
		var payload := {"commander": commander_id, "squad": squad_id}
		if not place.is_empty():
			b.places[squad_id] = {"x": place["x"], "y": place["y"], "facing": place["facing"]}
			payload["place"] = b.places[squad_id].duplicate()
		_log(s, player, "reinforce", payload)
	return err


static func submit_arrival(s: OverworldSession, player: int, engagement_id: int, placements: Array) -> PackedStringArray:
	var errs := PackedStringArray()
	var err := _planning(s, player)
	var b: OverworldBattle = s.battles.get(engagement_id)
	var mine := {}
	if err.is_empty() and b != null:
		for id: int in OverworldBattles.arriving(s.state, b):
			if OverworldArmies.player_of(s.state, id) == player:
				mine[id] = true
	if err.is_empty() and mine.is_empty():
		err = "nothing of yours arrives in that battle"
	if not err.is_empty():
		errs.append(err)
		return errs
	for id: int in mine:
		b.places.erase(id)
	var kept := []
	for i in placements.size():
		var pc: Variant = placements[i]
		var e := ""
		if typeof(pc) != TYPE_DICTIONARY or typeof((pc as Dictionary).get("squad")) != TYPE_INT:
			e = "squad must be an int"
		elif not mine.has(pc["squad"]):
			e = "not a squad of yours arriving there"
		elif b.places.has(pc["squad"]):
			e = "squad placed twice"
		else:
			e = OverworldBattles.place_error(s.state, b, player, pc["squad"], pc)
		if not e.is_empty():
			errs.append("placement %d: %s" % [i, e])
			continue
		var d := {"x": pc["x"], "y": pc["y"], "facing": pc["facing"]}
		b.places[pc["squad"]] = d
		var k := d.duplicate()
		k["squad"] = pc["squad"]
		kept.append(k)
	_drafts_changed(s, engagement_id)
	_log(s, player, "arrival", {"engagement": engagement_id, "placements": kept})
	return errs


static func arrival(s: OverworldSession, player: int, engagement_id: int) -> Dictionary:
	var b: OverworldBattle = s.battles.get(engagement_id)
	if b == null or player == Perspective.NO_PLAYER:
		return {}
	var ids := []
	for id: int in OverworldBattles.arriving(s.state, b):
		if OverworldArmies.player_of(s.state, id) == player:
			ids.append(id)
	if ids.is_empty():
		return {}
	var a := OverworldBattles.arrival_area_of(s.state, b, player)
	var d: PackedInt64Array = a["deploy"]
	var joining := not b.state.players.has(player)
	var squads := []
	for i in ids.size():
		var id: int = ids[i]
		var st := b.rules.squad_index(s.rules.squad_ids[s.state.squads.get_value(id, &"tmpl")])
		var spot := OverworldBattles.default_spot(d, i, ids.size() if joining else 0, a["facing"])
		var e := {"squad": id, "tmpl": st, "x": spot[0], "y": spot[1], "facing": a["facing"], "placed": false}
		var pc: Dictionary = b.places.get(id, {})
		if not pc.is_empty():
			e.merge({"x": pc["x"], "y": pc["y"], "facing": pc["facing"], "placed": true}, true)
		squads.append(e)
	return {"facing": a["facing"], "area": Array(d), "joining": joining, "squads": squads}


static func reaction_opportunities(s: OverworldSession, player: int) -> Array:
	if s.clock.phase != PulseClock.Phase.REACTION:
		return []
	var out := []
	var eids: Array = s._opportunities.keys()
	eids.sort()
	for eid: int in eids:
		for o: Dictionary in s._opportunities[eid]:
			if o["player"] == player:
				var x := o.duplicate()
				x["engagement"] = eid
				out.append(x)
	return out


static func telegraphs(s: OverworldSession, player: int, engagement_id: int) -> Array:
	if s.clock.phase != PulseClock.Phase.REACTION:
		return []
	if s.want_telegraphs and not s._telegraphs.has(engagement_id) and s.battles.has(engagement_id):
		# Lazy (sw-pcl): the scratch turn runs only for a battle someone asks about
		# (the focused one), not for every battle at REACTION.
		s._telegraphs[engagement_id] = OverworldSessionClock._forecast(s, engagement_id)["telegraphs"]
	return (s._telegraphs.get(engagement_id, []) as Array).filter(
		func(t: Dictionary) -> bool: return t["player"] == player)


static func submit_reaction(s: OverworldSession, player: int, engagement_id: int, squad: int, reaction: String, trigger: int) -> String:
	if s.clock.phase != PulseClock.Phase.REACTION:
		return "reactions are only accepted in the reaction window"
	var b: OverworldBattle = s.battles.get(engagement_id)
	var ok := false
	for o: Dictionary in s._opportunities.get(engagement_id, []):
		if o["player"] == player and o["squad"] == squad and o["trigger"] == trigger and reaction in o["reactions"]:
			ok = true
			break
	if b == null or not ok:
		return "no such reaction opportunity"
	var err := Reactions.queue(b.state, squad, reaction, trigger)
	if err.is_empty():
		_log(s, player, "reaction", {"engagement": engagement_id, "squad": squad, "reaction": reaction, "trigger": trigger})
	return err


static func leave_battle(s: OverworldSession, player: int, commander_id: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldOrders.leave_battle(s.state, player, commander_id)
	if err.is_empty():
		_log(s, player, "leave", {"commander": commander_id})
	return err


static func reserves(s: OverworldSession, player: int, eid: int) -> Array:
	var out := []
	var b: OverworldBattle = s.battles.get(eid)
	if b == null:
		return out
	var c := s.state.commanders
	var q := s.state.squads
	var joined := {}
	for bid: int in b.links:
		joined[b.links[bid]] = true
	var phase_err := _planning(s, player)
	for row in c.count():
		if c.player[row] != player or c.engagement[row] != eid:
			continue
		var cid := c.id_at(row)
		var in_field := _in_field(s, b, cid)
		var squads := []
		for id in OverworldArmies.of(s.state, cid):
			var r := q.row_of(id)
			var sent := q.deployed[r] == eid and not joined.has(id)
			if q.own[r] == 1 or q.alive[r] <= 0 or (q.deployed[r] >= 0 and not sent):
				continue
			var why := ""
			if not sent:
				why = phase_err if not phase_err.is_empty() else OverworldOrders.reinforce_error(s.state, player, cid, id, in_field)
			squads.append({"squad": id, "tmpl": q.tmpl[r], "alive": q.alive[r], "size": q.size[r], "sent": sent, "why": why})
		if not squads.is_empty():
			out.append({"commander": cid, "open": maxi(s.rules.bf_cap_squads - in_field, 0), "squads": squads})
	return out


## The commander's squads still fighting in battle b, plus those on the way.
static func _in_field(s: OverworldSession, b: OverworldBattle, cid: int) -> int:
	var n := 0
	var linked := {}
	for bid: int in b.links:
		var id: int = b.links[bid]
		linked[id] = true
		if id < 0 or not s.state.squads.is_alive(id) or s.state.squads.get_value(id, &"holder") != cid:
			continue
		var row := b.state.squads.row_of(bid)
		if row >= 0 and b.state.squads.is_active(row):
			n += 1
	for id in OverworldBattleforce.deployed_in(s.state, b.engagement):
		if not linked.has(id) and s.state.squads.get_value(id, &"holder") == cid:
			n += 1
	return n


static func transfer_squad(s: OverworldSession, player: int, squad_id: int, to_commander: int) -> String:
	var err := _planning(s, player)
	if err.is_empty():
		err = OverworldOrders.transfer_squad(s.state, player, squad_id, to_commander)
	if err.is_empty():
		_log(s, player, "transfer", {"squad": squad_id, "to": to_commander})
	return err


static func ready(s: OverworldSession, player: int) -> void:
	if s.locked or not s._players.has(player):
		return
	_log(s, player, "ready", null)
	s.clock.mark_ready(player)
	OverworldSessionClock._pump(s)


static func advance(s: OverworldSession, ms: int) -> void:
	if s.locked or ms <= 0:
		return
	_log(s, 0, "advance", ms)
	# Time alone in Planning changes only remaining_ms; a timeout changes the
	# phase (_on_phase counts that).
	if s.clock.phase != PulseClock.Phase.PLANNING:
		s.revision += 1
	s.clock.advance(ms)
	OverworldSessionClock._pump(s)


static func _planning(s: OverworldSession, player: int) -> String:
	if s.locked:
		return "this is a replay: it takes no orders"
	if s.clock.phase != PulseClock.Phase.PLANNING:
		return "orders are only accepted during planning"
	if not s._players.has(player):
		return "unknown player"
	return ""


## Logs an input and counts it as a change (revision), except time, which
## advance counts itself.
static func _log(s: OverworldSession, player: int, kind: String, payload: Variant) -> void:
	if kind != "advance":
		s.revision += 1
	s.input_log.append({"turn": s.state.turn + 1, "phase": s.clock.phase, "player": player, "kind": kind,
		"payload": payload.duplicate(true) if payload is Dictionary else payload})
