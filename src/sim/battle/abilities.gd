class_name Abilities
extends RefCounted
## Abilities at runtime: a bundle plus an activation (GDD 02 §2.13, E2Q10,
## E3Q6, E3Q7). Owns the abilities table.
##
## - Planning orders use abilities ("abilities" in the order; BattleOrders
##   validates through validate_use). Toggles switch on or off at execute
##   start (R8Q2); others pay their costs, start their cooldown and spend a
##   charge.
## - A toggle that sinks nothing starts on (R7Q4). One that sinks a pool
##   pays upkeep each tick and switches off when a pool it sinks falls to its
##   auto-off band (default Broken, R8Q2).
## - Reactions are queued in the reaction window (Reactions) and fire on
##   contact; their bundle sees the trigger as "other".
## - Readying (R7Q3, E3Q6): with a ready time, the ability readies first,
##   sinking its readying pool (Prowess unless activation.readying_pool names
##   another registry pool, sw-l1su.3), and its bundle — the readied
##   state — applies when readying ends. lose_on events cancel readying or
##   end the readied state; interrupting a readying squad floats the
##   interrupter's Prowess.
## Activation numbers are read through the ability.activation.* stats, so
## effects can change them for the whole squad.

const COOLDOWN_STAT: StringName = &"ability.activation.cooldown_s"
const READY_STAT: StringName = &"ability.activation.ready_s"
const READY_PROWESS_STAT: StringName = &"ability.activation.readying_prowess_per_s"
const RANGE_STAT: StringName = &"ability.activation.range"


## Creates the squad's ability rows; toggles that sink nothing start on.
## `loadout` (sw-l1su.19, arena 02 §3.7) names the abilities to spawn; empty
## keeps the template's whole list, as Simple War has always done. Rows are
## made per battle, so charges (move points) reset at every battle start.
## A creature's learnable abilities (BattleRules.sq_learn_only, sw-l1su.99)
## are not in its default list: they spawn only when a loadout names them.
static func spawn_for(state: BattleState, squad_id: int, st: int, loadout: PackedStringArray = PackedStringArray()) -> void:
	var r := state.rules
	var learn_only: PackedInt64Array = r.sq_learn_only.get(st, PackedInt64Array())
	for ab in r.sq_abilities[st]:
		if not loadout.is_empty() and not loadout.has(r.ab_ids[ab]):
			continue
		if loadout.is_empty() and learn_only.has(ab):
			continue
		var aid := state.abilities.spawn({"squad": squad_id, "ability": ab, "charges": r.ab_charges[ab]})
		if r.ab_default_on[ab] == 1:
			set_toggle(state, aid, true)


## "" if every name in `loadout` is an ability of template `st`, each named
## once; else why. An empty loadout is valid (the template's default list).
static func loadout_error(r: BattleRules, st: int, loadout: PackedStringArray) -> String:
	var known := PackedStringArray()
	for ab in r.sq_abilities[st]:
		known.append(r.ab_ids[ab])
	var seen := PackedStringArray()
	for id in loadout:
		if not known.has(id):
			return "'%s' is not an ability of this squad" % id
		if seen.has(id):
			return "'%s' is in the loadout twice" % id
		seen.append(id)
	return ""


## Ability row ID for (squad, ability index), or -1.
static func find(state: BattleState, squad_id: int, ab: int) -> int:
	var t := state.abilities
	for row in t.count():
		if t.squad[row] == squad_id and t.ability[row] == ab:
			return t.id_at(row)
	return -1


## Ability index by template ID, or -1.
static func index_of(state: BattleState, ability_id: String) -> int:
	return Array(state.rules.ab_ids).find(ability_id)


## Ability row IDs of a squad, in template order.
static func of_squad(state: BattleState, squad_id: int) -> PackedInt64Array:
	var t := state.abilities
	var out := PackedInt64Array()
	for row in t.count():
		if t.squad[row] == squad_id:
			out.append(t.id_at(row))
	return out


static func cost(state: BattleState, srow: int, ab: int, pool: int) -> int:
	var base := state.rules.ab_costs[ab][pool]
	return Stats.squad(state, srow, state.rules.pool_cost_stat[pool], base) if base > 0 or pool < BattleRules.SIMPL_POOLS else 0


## "" if the ability can be used now (cooldown, charges, costs), else why.
static func can_use(state: BattleState, aid: int) -> String:
	var t := state.abilities
	var row := t.row_of(aid)
	var ab := t.ability[row]
	var name: String = state.rules.ab_ids[ab]
	if t.cooldown_until[row] > state.tick:
		return "'%s' is cooling down" % name
	if t.charges[row] == 0:
		return "'%s' has no charges left" % name
	if Effects.locked(state, t.squad[row], Effects.LOCK_ACT):
		return "cannot act: '%s' waits" % name  # asleep or frozen (sw-l1su.22)
	var need: String = state.rules.ab_requires_tag[ab] if ab < state.rules.ab_requires_tag.size() else ""
	if need != "" and not Effects.holds_tag(state, t.squad[row], need):
		return "'%s' needs %s" % [name, need]  # Burrow Strike from underground (sw-l1su.28)
	var srow := state.squads.row_of(t.squad[row])
	for p in state.rules.pool_ids.size():
		var c := cost(state, srow, ab, p)
		if c > 0 and Pools.value(state, srow, p) < c:
			return "not enough %s for '%s'" % [state.rules.pool_ids[p], name]
	return ""


## Validates one entry of an order's "abilities" list for squad row `srow`:
## {"id": ability, "on": bool} for toggles, {"id": ability, "target": squad}
## for others ("target" only when the ability targets a squad; "x", "y" in
## fixed point when it targets a point). "approach": true (sw-l1su.100)
## accepts a target or point out of range: BattleOrders then keeps the use
## as a pending cast that fires once the squad is in range (tick_pending).
static func validate_use(state: BattleState, srow: int, a: Variant) -> String:
	if typeof(a) != TYPE_DICTIONARY or typeof((a as Dictionary).get("id")) != TYPE_STRING:
		return "ability entry needs an id"
	if (a as Dictionary).has("approach") and typeof(a["approach"]) != TYPE_BOOL:
		return "approach must be true or false"
	var err := _validate_use(state, srow, a)
	if err == OUT_OF_RANGE and (a as Dictionary).get("approach", false):
		return ""
	return err


## validate_use's error for an out-of-range target or point.
const OUT_OF_RANGE := "target out of range"


static func _validate_use(state: BattleState, srow: int, a: Dictionary) -> String:
	var r := state.rules
	var sq := state.squads
	var ab := index_of(state, a["id"])
	var aid := find(state, sq.id_at(srow), ab) if ab >= 0 else -1
	if aid < 0:
		return "squad has no ability '%s'" % a["id"]
	if r.ab_reaction[ab] == 1:
		return "'%s' is a reaction: queue it in the reaction window" % a["id"]
	var t := state.abilities
	if r.ab_toggle[ab] == 1:
		if typeof(a.get("on")) != TYPE_BOOL:
			return "'%s' needs on: true or false" % a["id"]
		if a["on"] and t.on[t.row_of(aid)] == 0:
			return can_use(state, aid)
		return ""
	var err := can_use(state, aid)
	if not err.is_empty():
		return err
	match BattleRules.TARGETING[r.ab_targeting[ab]]:
		"squad":
			var tid: Variant = a.get("target")
			if typeof(tid) != TYPE_INT or not sq.is_alive(tid):
				return "'%s' needs a target squad" % a["id"]
			var trow := sq.row_of(tid)
			if not sq.is_active(trow):
				return "invalid target"
			if sq.player[trow] != sq.player[srow] and sq.seen_by[trow] & BattleSquads.bit(sq.player[srow]) == 0:
				return "target not visible"
			var reach := Stats.squad(state, srow, RANGE_STAT, r.ab_range[ab]) if r.ab_range[ab] >= 0 else -1
			if reach >= 0 and Fixed.distance(sq.cx[srow], sq.cy[srow], sq.cx[trow], sq.cy[trow]) > reach:
				return OUT_OF_RANGE
		"point":
			var px: Variant = a.get("x")
			var py: Variant = a.get("y")
			if typeof(px) != TYPE_INT or typeof(py) != TYPE_INT:
				return "'%s' needs a target point (x, y)" % a["id"]
			if px < 0 or py < 0 or px > Fixed.from_int(r.width) or py > Fixed.from_int(r.height):
				return "target point off the map"
			var preach := Stats.squad(state, srow, RANGE_STAT, r.ab_range[ab]) if r.ab_range[ab] >= 0 else -1
			if preach >= 0 and Fixed.distance(sq.cx[srow], sq.cy[srow], px, py) > preach:
				return OUT_OF_RANGE
	return ""


## Whether use `a` (validated) is out of range now, so an "approach" use
## waits as a pending cast instead of going off.
static func out_of_range(state: BattleState, srow: int, a: Dictionary) -> bool:
	return _validate_use(state, srow, a) == OUT_OF_RANGE


## Keeps use `a` (an "approach" use out of range, or any use given while the
## squad is landing, sw-l1su.46) as squad row `srow`'s pending cast,
## replacing any earlier one: [ability, target (a toggle: 1 on, 0 off), x, y,
## approach (1 or 0)].
static func set_pending(state: BattleState, srow: int, a: Dictionary) -> void:
	var ab := index_of(state, a["id"])
	var tgt := (1 if a.get("on", false) else 0) if state.rules.ab_toggle[ab] == 1 else int(a.get("target", -1))
	state.pending_casts[state.squads.id_at(srow)] = PackedInt64Array([ab, tgt, int(a.get("x", 0)), int(a.get("y", 0)),
		1 if a.get("approach", false) else 0])


## Per tick, before readying (AbilitySystem; sw-l1su.100): each pending cast
## goes off the first tick its squad is in range (paying then), waits while
## it is still out of range (an approach use) or its squad is landing
## (sw-l1su.46: a switched-in creature cannot act until its act tick), and is
## dropped once it could not go (its squad or target gone, not enough to pay,
## no charges, cooling down, out of range without approach). Squads in id
## order, so the result is deterministic.
static func tick_pending(state: BattleState) -> void:
	if state.pending_casts.is_empty():
		return
	var ids: Array = state.pending_casts.keys()
	ids.sort()
	for sid: int in ids:
		var p: PackedInt64Array = state.pending_casts[sid]
		var srow := state.squads.row_of(sid)
		if srow < 0 or not state.squads.is_active(srow) or p[0] < 0:
			state.pending_casts.erase(sid)
			continue
		if BattleSwitch.landing(state, srow):
			continue
		var a := {"id": String(state.rules.ab_ids[p[0]])}
		if state.rules.ab_toggle[p[0]] == 1:
			a["on"] = p[1] == 1
		else:
			match BattleRules.TARGETING[state.rules.ab_targeting[p[0]]]:
				"squad":
					a["target"] = p[1]
				"point":
					a["x"] = p[2]
					a["y"] = p[3]
		var err := _validate_use(state, srow, a)
		if err == OUT_OF_RANGE and (p.size() < 5 or p[4] == 1):
			continue
		state.pending_casts.erase(sid)
		if err.is_empty():
			apply_use(state, srow, a)


## Applies a validated order entry.
static func apply_use(state: BattleState, srow: int, a: Dictionary) -> void:
	var aid := find(state, state.squads.id_at(srow), index_of(state, a["id"]))
	if state.rules.ab_toggle[state.abilities.ability[state.abilities.row_of(aid)]] == 1:
		set_toggle(state, aid, a["on"])
	else:
		use(state, aid, int(a.get("target", -1)), int(a.get("x", 0)), int(a.get("y", 0)))


## Switches a toggle on (paying its costs, readying if it has a ready time)
## or off.
static func set_toggle(state: BattleState, aid: int, turn_on: bool) -> void:
	var t := state.abilities
	var row := t.row_of(aid)
	if (t.on[row] == 1) == turn_on:
		return
	if not turn_on:
		_end(state, aid, "off")
		return
	_pay(state, aid, StringName("ability_" + state.rules.ab_ids[t.ability[row]]))
	_begin(state, aid, -1)


## Uses a non-toggle ability on `target_id` (-1 = its own squad), or at the
## fixed-point (x, y) when it targets a point.
static func use(state: BattleState, aid: int, target_id: int, x: int = 0, y: int = 0) -> void:
	_put(state.abilities, aid, &"tx", x)
	_put(state.abilities, aid, &"ty", y)
	var ab := state.abilities.ability[state.abilities.row_of(aid)]
	_pay(state, aid, StringName("ability_" + state.rules.ab_ids[ab]))
	# consumes_tag (sw-l1su.28): Burrow Strike ends the burrow as it strikes.
	if ab < state.rules.ab_consumes_tag.size() and state.rules.ab_consumes_tag[ab] == 1:
		Effects.dispel(state, state.abilities.squad[state.abilities.row_of(aid)], PackedStringArray([state.rules.ab_requires_tag[ab]]))
	_begin(state, aid, target_id)


## Fires a queued reaction against its trigger squad (Reactions).
static func react(state: BattleState, aid: int, trigger_id: int) -> void:
	_pay(state, aid, &"reaction")
	var t := state.abilities
	var row := t.row_of(aid)
	_put(t, aid, &"since", state.tick)
	var eid := Effects.apply(state, state.rules.ab_bundle[t.ability[row]], t.squad[row], -1, -1, 0, trigger_id)
	_hold(state, aid, eid)


## Reports a damaged / casualty event on `squad_id` caused by `by_squad`
## (HealthSystem), for lose_on.
static func on_event(state: BattleState, event: String, squad_id: int, by_squad: int) -> void:
	if not state.rules.ab_lost_on_hits:
		return
	var t := state.abilities
	for row in t.count():
		if t.squad[row] == squad_id and t.on[row] == 1 and state.rules.ab_lose_on[t.ability[row]].has(event):
			lose(state, t.id_at(row), by_squad)


## A lose_on condition hit: readying is interrupted (floating the
## interrupter's Prowess if an enemy did it), or the readied state ends.
static func lose(state: BattleState, aid: int, by_squad: int) -> void:
	var t := state.abilities
	var row := t.row_of(aid)
	var sid := t.squad[row]
	var name: String = state.rules.ab_ids[t.ability[row]]
	var readying := t.ready_at[row] >= 0
	_end(state, aid, "interrupted" if readying else "lost")
	if not readying:
		return
	var sq := state.squads
	var brow := sq.row_of(by_squad)
	if brow >= 0 and sq.player[brow] != sq.player[sq.row_of(sid)]:
		Pools.flow(state, brow, BattleSquads.PROWESS, Fixed.from_int(state.rules.flt("prowess_interrupt")), &"interrupt")
	state.events.push(&"ability_interrupted", {"squad": sid, "ability": name, "by": by_squad}, state.tick)


## Per tick (AbilitySystem): lose_on move / attack, readying, expiry of the
## held state, upkeep and auto-off.
static func tick(state: BattleState) -> void:
	var r := state.rules
	var t := state.abilities
	var sq := state.squads
	for row in t.count():
		if t.on[row] == 0:
			continue
		var aid := t.id_at(row)
		var srow := sq.row_of(t.squad[row])
		if srow < 0 or not sq.is_active(srow):
			continue
		var ab := t.ability[row]
		var lose_on := r.ab_lose_on[ab]
		if state.tick > t.since[row] and ((lose_on.has("move") and sq.moving[srow] == 1) \
				or (lose_on.has("attack") and sq.fired_tick[srow] >= t.since[row])):
			lose(state, aid, -1)
			continue
		if t.ready_at[row] >= 0:
			var vac := Fixed.round_div(Stats.squad(state, srow, READY_PROWESS_STAT, r.ab_ready_prowess[ab]), r.tps)
			Pools.flow(state, srow, r.ab_ready_pool[ab], -vac, &"readying")
			if state.tick >= t.ready_at[row]:
				_put(t, aid, &"ready_at", -1)
				_fire(state, aid)
				state.events.push(&"ability_ready", {"squad": t.squad[row], "ability": r.ab_ids[ab]}, state.tick)
				if t.on[row] == 0:
					continue
		elif t.effect[row] >= 0 and state.effects.row_of(t.effect[row]) < 0:
			_end(state, aid, "expired")
			continue
		if r.ab_toggle[ab] == 0:
			continue
		var off := false
		var rule := auto_off_rule(state, t.squad[row], r.ab_ids[ab])
		var turns := int(rule.get("turns", 0))
		if turns > 0 and state.tick + 1 - t.since[row] >= turns * r.ticks_per_turn:
			off = true
		var band_limit: int = int(rule.get("band", -1))
		if band_limit < 0:
			band_limit = r.ab_auto_off_band[ab]
		for p in r.pool_ids.size():
			if p >= BattleRules.SIMPL_POOLS and r.ab_upkeep[ab][p] <= 0:
				continue
			var up := Stats.squad(state, srow, r.pool_upkeep_stat[p], r.ab_upkeep[ab][p])
			if up <= 0:
				continue
			Pools.flow(state, srow, p, -Fixed.round_div(up, r.tps), StringName("ability_" + r.ab_ids[ab]))
			off = off or Pools.band(state, srow, p) <= band_limit
		if off:
			_end(state, aid, "auto_off")
			state.events.push(&"ability_auto_off", {"squad": t.squad[row], "ability": r.ab_ids[ab]}, state.tick)


## The owner's auto-off rule for a toggle ability ({} = the data band only).
static func auto_off_rule(state: BattleState, squad_id: int, ability_id: String) -> Dictionary:
	var srow := state.squads.row_of(squad_id)
	if srow < 0 or state.auto_off_rules.is_empty():
		return {}
	var mine: Dictionary = state.auto_off_rules.get(state.squads.player[srow], {})
	return mine.get(ability_id, {})


## Sets (or with an empty rule clears) a player's auto-off rule for a toggle
## ability: {"turns": N >= 0 (0 none), "band": band name or ""}. "turns" ends
## it N battle turns after switch-on; "band" replaces the data band (ends at
## or below it). Returns an error text, "" if accepted.
static func set_auto_off(state: BattleState, player: int, ability_id: String, rule: Dictionary) -> String:
	if not state.players.has(player):
		return "unknown player"
	var ab := index_of(state, ability_id)
	if ab < 0 or state.rules.ab_toggle[ab] == 0:
		return "not a toggle ability: " + ability_id
	var turns := int(rule.get("turns", 0))
	var band_name := String(rule.get("band", ""))
	var band := DataSchema.BANDS.find(band_name) if band_name != "" else -1
	if turns < 0 or (band_name != "" and band < 0):
		return "bad auto-off rule"
	var mine: Dictionary = state.auto_off_rules.get(player, {})
	if turns == 0 and band < 0:
		mine.erase(ability_id)
	else:
		mine[ability_id] = {"turns": turns, "band": band}
	if mine.is_empty():
		state.auto_off_rules.erase(player)
	else:
		state.auto_off_rules[player] = mine
	return ""


## What the Game API shows for a squad's abilities.
static func view(state: BattleState, squad_id: int) -> Array:
	var r := state.rules
	var t := state.abilities
	var out := []
	for aid in of_squad(state, squad_id):
		var row := t.row_of(aid)
		var ab := t.ability[row]
		out.append({
			"id": r.ab_ids[ab], "name": r.ab_names[ab], "toggle": r.ab_toggle[ab] == 1,
			"reaction": r.ab_reaction[ab] == 1, "on": t.on[row] == 1,
			"readying_ticks": maxi(t.ready_at[row] - state.tick, 0) if t.ready_at[row] >= 0 else 0,
			"cooldown_ticks": maxi(t.cooldown_until[row] - state.tick, 0), "charges": t.charges[row],
		})
	return out


static func _pay(state: BattleState, aid: int, source: StringName) -> void:
	var r := state.rules
	var t := state.abilities
	var row := t.row_of(aid)
	var ab := t.ability[row]
	var srow := state.squads.row_of(t.squad[row])
	for p in r.pool_ids.size():
		var c := cost(state, srow, ab, p)
		if c > 0:
			Pools.flow(state, srow, p, -c, source)
	var cd := Stats.squad(state, srow, COOLDOWN_STAT, r.ab_cooldown_s[ab])
	_put(t, aid, &"cooldown_until", state.tick + Fixed.to_int_round(cd * r.tps))
	if t.charges[row] > 0:
		_put(t, aid, &"charges", t.charges[row] - 1)


static func _begin(state: BattleState, aid: int, target_id: int) -> void:
	var r := state.rules
	var t := state.abilities
	var row := t.row_of(aid)
	var ab := t.ability[row]
	_put(t, aid, &"on", 1)
	_put(t, aid, &"since", state.tick)
	_put(t, aid, &"target", target_id)
	var srow := state.squads.row_of(t.squad[row])
	var ready := Fixed.to_int_round(Stats.squad(state, srow, READY_STAT, r.ab_ready_s[ab]) * r.tps)
	if ready > 0:
		_put(t, aid, &"ready_at", state.tick + ready)
		state.events.push(&"ability_readying", {"squad": t.squad[row], "ability": r.ab_ids[ab], "ticks": ready}, state.tick)
		return
	_fire(state, aid)


## Fire-time check (arena 02 R-P2, R-T2, G-11): "" if the ability can still
## fire, else why it fizzles. A squad target must still be alive and active,
## and both a squad and a point must still be within reach of the user. Only
## the order-time check ran before, so a readied ability could fire at a
## target that had moved away or died. Costs were paid at order (R-W1).
static func fizzle_reason(state: BattleState, aid: int) -> String:
	var t := state.abilities
	var row := t.row_of(aid)
	var ab := t.ability[row]
	var r := state.rules
	var sq := state.squads
	var srow := sq.row_of(t.squad[row])
	if srow < 0:
		return "user gone"
	var reach := Stats.squad(state, srow, RANGE_STAT, r.ab_range[ab]) if r.ab_range[ab] >= 0 else -1
	match BattleRules.TARGETING[r.ab_targeting[ab]]:
		"squad":
			var tgt := t.target[row]
			if tgt < 0 or tgt == t.squad[row]:
				return ""
			var trow := sq.row_of(tgt)
			if trow < 0 or not sq.is_active(trow) or not sq.is_alive(tgt):
				return "no target left"
			if reach >= 0 and Fixed.distance(sq.cx[srow], sq.cy[srow], sq.cx[trow], sq.cy[trow]) > reach:
				return "target out of range"
		"point":
			if reach >= 0 and Fixed.distance(sq.cx[srow], sq.cy[srow], t.tx[row], t.ty[row]) > reach:
				return "target out of range"
	return ""


## Applies the bundle: to the target squad (sourced from the user) or to
## the user itself.
static func _fire(state: BattleState, aid: int) -> void:
	var t := state.abilities
	var row := t.row_of(aid)
	var me := t.squad[row]
	var tgt := t.target[row]
	var b := state.rules.ab_bundle[t.ability[row]]
	var why := fizzle_reason(state, aid) if state.rules.ab_toggle[t.ability[row]] == 0 else ""
	if not why.is_empty():
		_end(state, aid, "fizzled")
		state.events.push(&"ability_fizzled", {"squad": me, "ability": state.rules.ab_ids[t.ability[row]], "reason": why}, state.tick)
		return
	if _deliver(state, aid):
		return
	if BattleRules.TARGETING[state.rules.ab_targeting[t.ability[row]]] == "point":
		_burst(state, aid)
		return
	var eid := Effects.apply(state, b, tgt, -1, me) if tgt >= 0 and tgt != me else Effects.apply(state, b, me)
	state.events.push(&"ability_used", {"squad": me, "ability": state.rules.ab_ids[t.ability[row]], "target": tgt}, state.tick)
	_hold(state, aid, eid)


## A delivered ability (sw-l1su.81: a delivery speed) aimed at a foe squad
## or a point flies as a shot (ProjectileSystem.launch_ability) and lands
## later; the ability is finished at once, nothing is held. False when it
## acts instantly (no delivery, its own squad or an ally).
static func _deliver(state: BattleState, aid: int) -> bool:
	var t := state.abilities
	var row := t.row_of(aid)
	var ab := t.ability[row]
	var r := state.rules
	if r.ab_speed[ab] <= 0:
		return false
	var sq := state.squads
	var mrow := sq.row_of(t.squad[row])
	var trow := -1
	match BattleRules.TARGETING[r.ab_targeting[ab]]:
		"squad":
			trow = sq.row_of(t.target[row])
			if trow < 0 or t.target[row] == t.squad[row] or sq.player[trow] == sq.player[mrow]:
				return false
		"point":
			pass
		_:
			return false
	ProjectileSystem.launch_ability(state, ab, mrow, trow, t.tx[row], t.ty[row])
	state.events.push(&"ability_used", {"squad": t.squad[row], "ability": r.ab_ids[ab], "target": t.target[row] if trow >= 0 else -1,
		"x": t.tx[row], "y": t.ty[row], "flying": true}, state.tick)
	_put(t, aid, &"effect", -1)
	_put(t, aid, &"on", 0)
	return true


## Point abilities (sw-ps1.8): a burst. The bundle is applied, sourced from
## the user, to every active squad whose centre lies within the radius of the
## aimed point when the ability fires (after any readying), ascending by squad
## ID. Squads then carry their own instances, so nothing is held by the
## ability and the ability is finished at once.
static func _burst(state: BattleState, aid: int) -> void:
	var t := state.abilities
	var row := t.row_of(aid)
	var hit := burst_at(state, t.ability[row], t.squad[row], t.tx[row], t.ty[row])
	state.events.push(&"ability_used", {"squad": t.squad[row], "ability": state.rules.ab_ids[t.ability[row]], "target": -1,
		"x": t.tx[row], "y": t.ty[row], "hit": hit}, state.tick)
	_put(t, aid, &"effect", -1)
	_put(t, aid, &"on", 0)


## Point ability `ab` of squad `me` acts at (x, y) (fixed): terrain it places,
## then its bundle on every squad in its radius (see _burst). Also where a
## delivered point ability lands (ProjectileSystem). Returns how many squads
## it reached.
static func burst_at(state: BattleState, ab: int, me: int, x: int, y: int) -> int:
	var r := state.rules
	var sq := state.squads
	var mrow := sq.row_of(me)
	# Terrain the bundle places lands once at the aim, before the burst's
	# squads are found, so a landing's crush and push-out come first
	# (sw-l1su.25, arena 05 R9.1).
	for e: Dictionary in r.fx.bundles[r.ab_bundle[ab]]["effects"]:
		if e["op"] == "place_terrain" and not e["trail"]:
			if e["line"]:
				ArenaTerrain.place_line(state, me, x, y, e)
			else:
				ArenaTerrain.place(state, me, x, y, e)
	var hit: Array = []
	var hide := not state.locks.is_empty() and not (ab < r.ab_reveals.size() and r.ab_reveals[ab] == 1)
	for s in sq.count():
		if not sq.is_active(s) or sq.alive[s] <= 0:
			continue
		var same := mrow >= 0 and sq.player[s] == sq.player[mrow]
		if (r.ab_affects[ab] == "allies" and not same) or (r.ab_affects[ab] == "enemies" and same):
			continue
		if Altitude.level(state, s) > 0:
			continue  # a burst on the ground spares a squad aloft (sw-l1su.85)
		# A hidden squad (burrowed, sw-l1su.28) is passed by unless the burst
		# reveals (Tremor) or it is the user's own side.
		if not same and hide and Effects.locked(state, sq.id_at(s), Effects.LOCK_HIDE):
			continue
		if _in_burst(state, ab, mrow, x, y, sq.cx[s], sq.cy[s]):
			hit.append(sq.id_at(s))
	hit.sort()
	for sid: int in hit:
		Effects.apply(state, r.ab_bundle[ab], sid, -1, me)
	return hit.size()


## Whether a squad centred at (px, py) is in ability `ab`'s burst aimed at
## (ax, ay) by the squad at row `mrow` (sw-l1su.50, ArenaShapes): circle
## around the aim (the sim's burst, unchanged), line and cone from the user
## towards the aim, ring around the aim.
static func _in_burst(state: BattleState, ab: int, mrow: int, ax: int, ay: int, px: int, py: int) -> bool:
	var r := state.rules
	var shape: int = r.ab_shape[ab] if ab < r.ab_shape.size() else 0
	if shape == 0 or mrow < 0:
		return Fixed.distance(px, py, ax, ay) <= r.ab_radius[ab]
	var sq := state.squads
	var ux := sq.cx[mrow]
	var uy := sq.cy[mrow]
	match shape:
		1:
			return ArenaShapes.line_hit(ux, uy, ax - ux, ay - uy, r.ab_length[ab], r.ab_width[ab], px, py)
		2:
			return ArenaShapes.cone_hit(ux, uy, ax - ux, ay - uy, r.ab_radius[ab], r.ab_cos2[ab], px, py)
		3:
			return ArenaShapes.ring_hit(ax, ay, r.ab_inner[ab], r.ab_radius[ab], px, py)
	return false


## Keeps the bundle instance as the ability's held state, unless it is
## instant (it has acted and nothing is left to hold) or was refused.
static func _hold(state: BattleState, aid: int, eid: int) -> void:
	var t := state.abilities
	var held := eid >= 0 and state.effects.row_of(eid) >= 0
	if held and state.rules.fx.bundles[state.effects.bundle[state.effects.row_of(eid)]]["instant"]:
		Effects.remove(state, eid, false)
		held = false
	_put(t, aid, &"effect", eid if held else -1)
	_put(t, aid, &"on", 1 if held else 0)


static func _end(state: BattleState, aid: int, reason: String) -> void:
	var t := state.abilities
	var row := t.row_of(aid)
	if t.effect[row] >= 0:
		Effects.remove(state, t.effect[row], false)
	_put(t, aid, &"on", 0)
	_put(t, aid, &"effect", -1)
	_put(t, aid, &"ready_at", -1)
	state.events.push(&"ability_ended", {"squad": t.squad[row], "ability": state.rules.ab_ids[t.ability[row]], "reason": reason}, state.tick)


static func _put(t: BattleAbilities, aid: int, column: StringName, v: int) -> void:
	t.set_value(aid, column, v)
