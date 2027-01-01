class_name Effects
extends RefCounted
## The effect language at runtime (GDD 02 §2.13). Owns the effects table:
## applying and removing bundle instances, running instant effects, firing
## hooks and accumulators. EffectSystem drives time; HealthSystem and combat
## report events here.
##
## Chain depth (E2Q5): an action's depth is its instance's depth, plus 1 when
## a hook or accumulator caused it, plus 1 for apply_bundle. Hooks only fire
## on depth-0 actions, and apply_bundle stops beyond depth 2, so chains end.
## Instances are spawned and removed directly (not through the command
## buffer): only Effects and EffectSystem touch this table, and they never
## hold rows across a structural change.

const MAX_DEPTH: int = 2
## A squad that fired within this many seconds counts as "firing".
const FIRING_WINDOW_S: int = 2
## DataSchema.LOCKS indices.
const LOCK_FIRE: int = 0
const LOCK_ACT: int = 1
const LOCK_CONFUSE: int = 2
## Hidden (sw-l1su.28, arena 05 R5.2, R10.2): the holder is seen by its own
## side only (VisionSystem), so no foe can target it by fire, ability or
## melee; bursts pass it by unless they reveal; it makes no melee contact.
const LOCK_HIDE: int = 3


## Applies bundle `b` to a squad (or one of its units). Returns the instance
## ID, or -1 if refused. Stacking per the bundle (E2Q6): refresh / stack /
## strongest update the existing instance; independent always adds one.
## "apply" effects run only when a new instance is created; `other_squad` is
## the other party they see (a reaction's trigger).
static func apply(state: BattleState, b: int, squad_id: int, unit_id: int = -1, source_id: int = -1, depth: int = 0, other_squad: int = -1) -> int:
	if b < 0 or depth > MAX_DEPTH or state.squads.row_of(squad_id) < 0:
		return -1
	var bd: Dictionary = state.rules.fx.bundles[b]
	var fx := state.effects
	if not (bd["immune"] as PackedStringArray).is_empty() and immune(state, squad_id, bd["immune"]):
		state.events.push(&"effect_immune", {"bundle": bd["id"], "squad": squad_id, "source": source_id}, state.tick)
		return -1
	var expires := _expiry(state, bd)
	if bd["policy"] != "independent":
		for row in fx.count():
			if fx.bundle[row] != b or fx.holder_squad[row] != squad_id or fx.holder_unit[row] != unit_id:
				continue
			if bd["per_source"] and fx.source[row] != source_id:
				continue
			var eid := fx.id_at(row)
			match bd["policy"]:
				"refresh":
					fx.set_value(eid, &"applied", state.tick)
					fx.set_value(eid, &"expires", expires)
				"stack":
					fx.set_value(eid, &"stacks", mini(fx.stacks[row] + 1, int(bd["max_stacks"])))
					fx.set_value(eid, &"applied", state.tick)
					fx.set_value(eid, &"expires", expires)
				"strongest":
					if fx.expires[row] >= 0 and (expires < 0 or expires > fx.expires[row]):
						fx.set_value(eid, &"expires", expires)
			return eid
	# One instance of an exclusive group per holder (arena 04 R2.6.1, G4): a new
	# major status replaces the old one at once.
	if not String(bd["exclusive"]).is_empty():
		var old := PackedInt64Array()
		for row in fx.count():
			if fx.holder_squad[row] == squad_id and state.rules.fx.bundles[fx.bundle[row]]["exclusive"] == bd["exclusive"]:
				old.append(fx.id_at(row))
		old.sort()
		for o in old:
			remove(state, o, false)
	var acc: Dictionary = bd["acc"]
	var eid := fx.spawn({
		"bundle": b, "holder_squad": squad_id, "holder_unit": unit_id, "source": source_id,
		"stacks": 1, "applied": state.tick, "expires": expires, "depth": depth,
		"acc": acc.get("start", 0), "acc_last": state.tick, "hook_ready": 0,
	})
	for ev: String in bd["listens"]:
		state.fx_listening[ev] = true
	state.events.push(&"effect_applied", {"effect": eid, "bundle": bd["id"], "squad": squad_id, "unit": unit_id, "source": source_id}, state.tick)
	for e: Dictionary in bd["effects"]:
		if e["when"] == "apply":
			run_effect(state, eid, e, other_squad)
	return eid


## Ends an instance: runs its "expire" effects if it ran its course.
static func remove(state: BattleState, eid: int, expired: bool) -> void:
	var row := state.effects.row_of(eid)
	if row < 0:
		return
	var bd: Dictionary = state.rules.fx.bundles[state.effects.bundle[row]]
	if expired:
		for e: Dictionary in bd["effects"]:
			if e["when"] == "expire":
				run_effect(state, eid, e)
	state.events.push(&"effect_ended", {"effect": eid, "bundle": bd["id"], "squad": state.effects.holder_squad[row], "expired": expired}, state.tick)
	state.effects.despawn(eid)


## Runs one instant effect of instance `eid` (damage, heal, pool_flow,
## apply_bundle, order, dispel). `other_*` is the other party of a hook event.
static func run_effect(state: BattleState, eid: int, e: Dictionary, other_squad: int = -1, other_unit: int = -1) -> void:
	var fx := state.effects
	var row := fx.row_of(eid)
	if row < 0:
		return
	var srow := state.squads.row_of(fx.holder_squad[row])
	if srow < 0 or not condition_holds(state, srow, e["cond"], fx.holder_unit[row]):
		return
	var depth := fx.depth[row]
	if e["when"] in DataSchema.HOOK_EVENTS or e["when"] == "accumulator":
		depth += 1
	var amount: int = e["amount"] * stacks_for(state, row, e)
	# Damage is credited to whoever applied the bundle, else its holder.
	var by: int = fx.source[row] if fx.source[row] >= 0 else fx.holder_squad[row]
	if e["op"] == "order":
		_order(state, srow, e, targets(state, row, e["target"], other_squad, other_unit))
		return
	if e["op"] == "dispel":
		for tgt in targets(state, row, e["target"], other_squad, other_unit):
			dispel(state, tgt[0], e["tags"], eid)
		return
	# place_terrain acts once at a point ability's aim (Abilities._burst), not
	# per holder; a trail lays a cell under the holder (sw-l1su.28 tunnels).
	if e["op"] == "place_terrain" and e["trail"]:
		ArenaTerrain.trail(state, fx.holder_squad[row], state.squads.cx[srow], state.squads.cy[srow], e)
		return
	if e["op"] == "place_terrain" or e["op"] == "lock" or e["op"] == "ward" or e["op"] == "pierce":
		# ward and pierce act while held (ProjectileSystem, sw-l1su.80)
		return
	if e["op"] == "set_weather":
		ArenaField.set_weather(state, e["weather"], e["turns"])
		return
	for tgt in targets(state, row, e["target"], other_squad, other_unit):
		var ts: int = tgt[0]
		var tu: int = tgt[1]
		match e["op"]:
			"damage", "heal":
				var signed := amount if e["op"] == "damage" else -amount
				var dtype: int = maxi(e["dtype"], 0)
				var flags := Health.F_UNAVOIDABLE if e["unavoidable"] else 0
				if e["when"] != "apply":
					flags |= Health.F_UNAIMED
				for uid in _units_of(state, ts, tu):
					Health.queue(state, -1, by, uid, ts, signed, dtype, depth, flags)
			"stage":
				ArenaStages.change(state, state.squads.row_of(ts), e["stage"], e["steps"] * stacks_for(state, row, e))
			"shield":
				ArenaShield.raise(state, ts, tu, amount, e)
			"strike":
				for uid in _units_of(state, ts, tu):
					ArenaStrike.strike(state, by, ts, uid, e, depth)
			"push":
				MeleeContact.push(state, by, ts, e["distance"])
			"altitude":
				Altitude.apply(state, ts, e["level"], e["ticks"])
			"pool_flow":
				var trow := state.squads.row_of(ts)
				if trow >= 0:
					Pools.flow(state, trow, e["pool"], amount, StringName("effect:" + str(e["source"])))
			"apply_bundle":
				apply(state, e["bundle"], ts, tu, fx.holder_squad[row], depth + 1)


## Reports an event to listening instances on (squad_id, unit_id): hooks with
## that `when`, and accumulators counting it (E2Q5, E2Q9). Only depth-0
## actions fire hooks. `amount` is fixed (1.0 per shot/hit/kill, HP lost for
## "damaged").
static func on_event(state: BattleState, event: String, squad_id: int, unit_id: int, other_squad: int, other_unit: int, amount: int, depth: int = 0, dtype: int = -1, flags: int = 0) -> void:
	if depth > 0 or not state.fx_listening.has(event):
		return
	_end_on(state, event, squad_id, dtype)
	var fx := state.effects
	# IDs first: hooks may add or remove instances.
	var ids := PackedInt64Array()
	for row in fx.count():
		if fx.holder_squad[row] == squad_id and (fx.holder_unit[row] < 0 or fx.holder_unit[row] == unit_id):
			ids.append(fx.id_at(row))
	for eid in ids:
		var row := fx.row_of(eid)
		if row < 0:
			continue
		var bd: Dictionary = state.rules.fx.bundles[fx.bundle[row]]
		if not (bd["listens"] as PackedStringArray).has(event):
			continue
		var acc: Dictionary = bd["acc"]
		if not acc.is_empty():
			if acc["event"] == event:
				var step: int = acc["step"]
				count(state, eid, Fixed.mul(amount, step) if event == "damaged" else step)
			elif acc["reset_on"] == event:
				fx.set_value(eid, &"acc", acc["start"])
				fx.set_value(eid, &"acc_last", state.tick)
		row = fx.row_of(eid)
		if row < 0 or fx.hook_ready[row] > state.tick:
			continue
		var fired := false
		var cooldown := 0
		for e: Dictionary in bd["effects"]:
			if e["when"] == event:
				if (e["cond"] as Dictionary).has("has_tag") and (str(e["cond"]["has_tag"]) == "contact") != (flags & Health.F_CONTACT != 0):
					continue  # a contact-only or ranged-only hook (sw-l1su.20)
				run_effect(state, eid, e, other_squad, other_unit)
				fired = true
				cooldown = maxi(cooldown, e["cooldown"])
		if fired and cooldown > 0 and fx.row_of(eid) >= 0:
			fx.set_value(eid, &"hook_ready", state.tick + cooldown)


## Only ends what `event` ends, without firing a hook (Health.AFTER).
static func end_on(state: BattleState, event: String, squad_id: int, depth: int, dtype: int) -> void:
	if depth == 0 and state.fx_listening.has(event):
		_end_on(state, event, squad_id, dtype)


## Statuses that end on an event (sw-l1su.22, arena 04 R2.6.4): an instance
## held by `squad_id` whose bundle lists `event` in ends_on (and, with
## ends_on_types, only for a hit of one of those types) expires on the next
## tick, not this one, so the order stays fixed.
static func _end_on(state: BattleState, event: String, squad_id: int, dtype: int) -> void:
	var fx := state.effects
	for row in fx.count():
		if fx.holder_squad[row] != squad_id:
			continue
		var bd: Dictionary = state.rules.fx.bundles[fx.bundle[row]]
		if not (bd["ends_on"] as PackedStringArray).has(event):
			continue
		var types: PackedInt64Array = bd["ends_on_types"]
		if not types.is_empty() and not types.has(dtype):
			continue
		var next := state.tick + 1
		if fx.expires[row] < 0 or fx.expires[row] > next:
			fx.set_value(fx.id_at(row), &"expires", next)


## Whether squad `squad_id` holds a lock of kind `what` this tick (an index in
## DataSchema.LOCKS; "act" covers "fire" too). sw-l1su.22.
static func locked(state: BattleState, squad_id: int, what: int) -> bool:
	if state.locks.is_empty():
		return false
	var bits := int(state.locks.get(squad_id, 0))
	if bits == 0:
		return false
	if bits & (1 << what) != 0:
		return true
	return what == LOCK_FIRE and bits & (1 << LOCK_ACT) != 0


## Whether squad `squad_id` holds a live bundle tagged `tag` (sw-l1su.28:
## an ability's requires_tag).
static func holds_tag(state: BattleState, squad_id: int, tag: String) -> bool:
	var fx := state.effects
	for row in fx.count():
		if fx.holder_squad[row] == squad_id and (state.rules.fx.bundles[fx.bundle[row]]["tags"] as Array).has(tag):
			return true
	return false


## Whether squad `squad_id` is a creature with one of the element types in
## `elements` (a status's element immunity, arena 04 R2.6.5).
static func immune(state: BattleState, squad_id: int, elements: PackedStringArray) -> bool:
	var srow := state.squads.row_of(squad_id)
	if srow < 0:
		return false
	var info: Dictionary = state.rules.creature_of.get(state.squads.tmpl[srow], {})
	for t: String in info.get("types", PackedStringArray()):
		if elements.has(t):
			return true
	return false


## Adds `step` to an instance's accumulator; at the threshold its
## "accumulator" effects fire and the counter returns to start.
static func count(state: BattleState, eid: int, step: int) -> void:
	var fx := state.effects
	var row := fx.row_of(eid)
	if row < 0:
		return
	var bd: Dictionary = state.rules.fx.bundles[fx.bundle[row]]
	var acc: Dictionary = bd["acc"]
	var v := fx.acc[row] + step
	fx.set_value(eid, &"acc_last", state.tick)
	if v < acc["threshold"]:
		fx.set_value(eid, &"acc", v)
		return
	fx.set_value(eid, &"acc", acc["start"])
	state.events.push(&"accumulator_fired", {"effect": eid, "bundle": bd["id"], "squad": fx.holder_squad[row]}, state.tick)
	for e: Dictionary in bd["effects"]:
		if e["when"] == "accumulator":
			run_effect(state, eid, e)


## Ends every instance held by squad `squad_id` whose bundle carries one of
## `tags` (the dispel op, sw-l1su.71: a field-breaker ends a setter's field,
## a cleric clears debuffs), except instance `keep`. In instance ID order;
## not run to its course, so no "expire" effects fire.
static func dispel(state: BattleState, squad_id: int, tags: PackedStringArray, keep: int = -1) -> void:
	var fx := state.effects
	var ids := PackedInt64Array()
	for row in fx.count():
		if fx.holder_squad[row] != squad_id or fx.id_at(row) == keep:
			continue
		for tag in state.rules.fx.bundles[fx.bundle[row]]["tags"]:
			if tags.has(tag):
				ids.append(fx.id_at(row))
				break
	ids.sort()
	for eid in ids:
		remove(state, eid, false)


## Squad `squad_id` left the field (recalled, sw-l1su.14): every instance it
## holds whose bundle lasts until_left_field ends, in instance ID order, not
## run to its course.
static func left_field(state: BattleState, squad_id: int) -> void:
	var fx := state.effects
	var ids := PackedInt64Array()
	for row in fx.count():
		if fx.holder_squad[row] == squad_id and state.rules.fx.bundles[fx.bundle[row]]["until_left"]:
			ids.append(fx.id_at(row))
	ids.sort()
	for eid in ids:
		remove(state, eid, false)


## [squad_id, unit_id] pairs an effect acts on, in canonical order (distance
## from the holder, then ID; E2Q4). Empty selector = the holder itself.
static func targets(state: BattleState, row: int, sel: Dictionary, other_squad: int = -1, other_unit: int = -1) -> Array:
	var fx := state.effects
	var me: int = fx.holder_squad[row]
	var mine_unit: int = fx.holder_unit[row]
	var kind: String = sel.get("select", "self")
	match kind:
		"self":
			return [[me, mine_unit]]
		"source":
			return [[fx.source[row], -1]] if state.squads.row_of(fx.source[row]) >= 0 else []
		"other":
			return [[other_squad, other_unit]] if state.squads.row_of(other_squad) >= 0 else []
	var out := []
	for sid in select_squads(state, state.squads.row_of(me), sel):
		out.append([sid, -1])
	return out


## Squad IDs matched by an allies / enemies / squads selector around squad
## row `srow`, nearest first (then by ID), never the squad itself.
static func select_squads(state: BattleState, srow: int, sel: Dictionary) -> PackedInt64Array:
	var sq := state.squads
	var found := []
	# A holder on the bench (arena) carries no aura onto the field.
	if srow < 0 or sq.slot[srow] == BattleSquads.BENCH:
		return PackedInt64Array()
	var kind: String = sel.get("select", "squads")
	var within: int = sel.get("within", -1)
	var tags: PackedStringArray = sel.get("tags", PackedStringArray())
	for t in sq.count():
		if t == srow or not sq.is_active(t) or sq.alive[t] <= 0:
			continue
		var ally := sq.player[t] == sq.player[srow]
		if (kind == "allies" and not ally) or (kind == "enemies" and ally):
			continue
		var d := Fixed.distance(sq.cx[srow], sq.cy[srow], sq.cx[t], sq.cy[t])
		if within >= 0 and d > within:
			continue
		if not tags.is_empty():
			var kw: PackedStringArray = state.rules.sq_keywords[sq.tmpl[t]]
			var ok := true
			for tag in tags:
				if not kw.has(tag):
					ok = false
					break
			if not ok:
				continue
		found.append([d, sq.id_at(t)])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	var cap: int = sel.get("max", 0)
	var out := PackedInt64Array()
	for f: Array in found:
		if cap > 0 and out.size() >= cap:
			break
		out.append(f[1])
	return out


## Stack multiplier for effect `e` of the instance at `row`: its stacks,
## times the effect's stack source if it has one (E4Q2).
static func stacks_for(state: BattleState, row: int, e: Dictionary) -> int:
	var fx := state.effects
	var n := fx.stacks[row]
	var per: Dictionary = e["per"]
	if per.is_empty():
		return n
	var srow := state.squads.row_of(fx.holder_squad[row])
	match per["source"]:
		"selector":
			return n * select_squads(state, srow, per["selector"]).size()
		"pool":
			return n * (Pools.value(state, srow, per["pool"]) / int(per["each"])) if srow >= 0 else 0
		"accumulator":
			return n * (fx.acc[row] / int(per["each"]))
	return n


## Data-defined conditions, all of which must hold (GDD 02 §2.13).
static func condition_holds(state: BattleState, srow: int, c: Dictionary, unit_id: int = -1) -> bool:
	if c.is_empty():
		return true
	var sq := state.squads
	if c.has("pool"):
		var band := Pools.band(state, srow, state.rules.pool_index(c["pool"]))
		if c.has("band_at_least") and band < DataSchema.BANDS.find(c["band_at_least"]):
			return false
		if c.has("band_at_most") and band > DataSchema.BANDS.find(c["band_at_most"]):
			return false
	if c.has("moving") and (sq.moving[srow] == 1) != bool(c["moving"]):
		return false
	if c.has("firing"):
		var ft := sq.fired_tick[srow]
		var firing := ft >= 0 and state.tick - ft <= FIRING_WINDOW_S * state.rules.tps
		if firing != bool(c["firing"]):
			return false
	if c.has("hp_below_pct"):
		var pct := int(c["hp_below_pct"])
		var urow := state.units.row_of(unit_id) if unit_id >= 0 else -1
		if urow >= 0:
			if state.units.hp[urow] * 100 >= state.units.hp_max[urow] * pct:
				return false
		elif (sq.hp_max[srow] - sq.hp_lost[srow]) * 100 >= sq.hp_max[srow] * pct:
			return false
	if c.has("has_keyword") and not state.rules.sq_keywords[sq.tmpl[srow]].has(c["has_keyword"]):
		return false
	if c.has("lacks_keyword") and state.rules.sq_keywords[sq.tmpl[srow]].has(c["lacks_keyword"]):
		return false
	if c.has("aloft") and (Altitude.level(state, srow) > 0) != bool(c["aloft"]):
		return false
	if c.has("features") and not (c["features"] as PackedInt64Array).has(state.rules.feature_at(sq.cx[srow], sq.cy[srow])):
		return false
	return true


## "order" effects (reactions, E3Q7): the holder squad takes the order.
static func _order(state: BattleState, srow: int, e: Dictionary, tgts: Array) -> void:
	var sq := state.squads
	if sq.slot[srow] == BattleSquads.BENCH:
		return  # a creature on the bench takes no orders from effects
	match DataSchema.ORDERS[e["order"]]:
		"hold":
			BattleOrders.set_order(state, srow, BattleSquads.Order.HOLD, sq.cx[srow], sq.cy[srow], -1, 0)
		"fall_back":
			var p := BattleOrders.fall_back_point(state, srow)
			BattleOrders.set_order(state, srow, BattleSquads.Order.FALL_BACK, p[0], p[1], -1, 1)
		"attack":
			if tgts.is_empty():
				return
			var trow := sq.row_of(tgts[0][0])
			if trow >= 0 and sq.is_active(trow):
				# A retarget keeps the squad's run flag: a running squad stays running.
				BattleOrders.set_order(state, srow, BattleSquads.Order.ATTACK, sq.cx[trow], sq.cy[trow], sq.id_at(trow), sq.run[srow])


static func _expiry(state: BattleState, bd: Dictionary) -> int:
	if bd["seconds_ticks"] > 0:
		return state.tick + int(bd["seconds_ticks"])
	if bd["turns"] > 0:
		return state.tick + int(bd["turns"]) * state.rules.ticks_per_turn
	return -1


## Unit IDs an instant effect hits: the one unit, or every living unit of
## the squad.
static func _units_of(state: BattleState, squad_id: int, unit_id: int) -> PackedInt64Array:
	if unit_id >= 0:
		return PackedInt64Array([unit_id]) if state.units.row_of(unit_id) >= 0 else PackedInt64Array()
	var out := PackedInt64Array()
	var srow := state.squads.row_of(squad_id)
	if srow < 0:
		return out
	for urow in Centroids.units_of(state, srow):
		if state.units.hp[urow] > 0:
			out.append(state.units.id_at(urow))
	return out
