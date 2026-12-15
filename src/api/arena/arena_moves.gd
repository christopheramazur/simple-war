class_name ArenaMoves
extends RefCounted
## A match's creature abilities as the battle has them (sw-l1su.55, out of
## ArenaMatch in sw-4upn.7): each creature's active abilities and archetype
## maneuver as the UI shows them, whether a use can go where it is aimed
## (use_check), the battle entry an ability order becomes, the handler's
## energy, and the field queries abilities aim with (landing_point,
## high_ground). It keeps no state: everything is read from its match's
## battle (ArenaMatch.moves), so it changes nothing.

## The handler's shared energy pool, which abilities spend.
const ENERGY := "arena_energy"
## A band index in DataSchema.BANDS: a creature spends its own pools freely
## only while they stay out of Broken, and not once its Morale is Broken
## (spends_freely).
const FRAYING_BAND := 1

var _m: ArenaMatch


func _init(m: ArenaMatch) -> void:
	_m = m


# --- active abilities (sw-l1su.55) ------------------------------------------------

## `player`'s energy left (whole points; 0 when the battle keeps none).
func energy(player: int) -> int:
	if _m.run == null:
		return 0
	var pool := _m.run.rules.pool_ids.find(ENERGY)
	if pool < 0 or not _m.run.rules.pools_handler.has(pool):
		return 0
	return Pools.handler_value(_m.run.state, player, pool) / Fixed.ONE


## The creature's active abilities as the UI shows them, in its template's
## order, which is also the priority of its own call (sw-l1su.71); [] when it
## has none. Each: {"id", "name", "text", "aim" ("foe", "ally", "self" or
## "ground"), "range" (m, -1 none), "radius" (m), "costs" ({pool: points} from
## the creature's own SIMPL pools, sw-l1su.70), "cost" (their sum), "cost_text"
## ("Stamina 1 · Prowess 6"), "cost_short" ("S1 P6", the pool bars'
## letters), "ready_s" (its wind-up), "cooldown_s", "ready" (bool), "why" (why
## not ready, ""), "tags" (the ability's tags), "field" (its bundle is a
## field), "held" (the creature holds an instance of its bundle now)}.
## "ground" abilities place terrain: they are aimed by naming a foe (a wall
## goes up halfway to it, the rest land on it, a trap on the foe's landing
## ground). An ability tagged aim_self is centred on the creature itself and
## shows as "self".
func abilities(key: String) -> Array:
	if _m.run == null or not _m.run.sids.has(key):
		return []
	var sid: int = _m.run.sids[key]
	var row := _m.run.state.squads.row_of(sid)
	if row < 0:
		return []
	var out := []
	for id: String in _m.loadout(key):
		var ab := Abilities.index_of(_m.run.state, id)
		var aid := Abilities.find(_m.run.state, sid, ab) if ab >= 0 else -1
		if aid >= 0:
			out.append(_ability_info(row, aid))
	return out


## One of the creature's active abilities (abilities()): the one named `id`,
## or with no id its first; {} when it has none.
func ability(key: String, id: String = "") -> Dictionary:
	for a: Dictionary in abilities(key):
		if id.is_empty() or a["id"] == id:
			return a
	return {}


## Whether creature `key` can make ability use `use` ({"id", "target" or
## "x", "y" m}, as an order's "ability") where it is aimed (sw-l1su.100):
## OrderReach on what its handler may know now (positions, range, its own
## speed, pools and cooldowns; never the opponent's plan). Keys: "status"
## (OrderReach: ready, approach, far, not_ready, unseen, no_target), "ok"
## (it can be ordered), "text" (short, for labels: "in range", "closes 6 m
## first", "out of reach (40 m)", or why not ready), "id", "name", "aim",
## "target" (key or ""), "at" (where it lands, m, or null for self), "stand"
## (where an approach stops, m), "dist_m", "range_m", "gap_m", "move_m",
## "why".
func use_check(key: String, use: Dictionary) -> Dictionary:
	var out := {"status": OrderReach.NO_TARGET, "ok": false, "text": "no target", "id": String(use.get("id", "")), "name": "",
		"aim": "", "target": "", "at": null, "stand": Vector2.ZERO, "dist_m": 0.0, "range_m": -1.0, "gap_m": 0.0, "move_m": 0.0, "why": ""}
	if _m.run == null or not _m.run.sids.has(key) or not _m.creature(key).get("on_field", false):
		return out
	var info := ability(key, String(use.get("id", "")))
	if info.is_empty():
		out["text"] = "no such ability"
		return out
	out["id"] = info["id"]
	out["name"] = info["name"]
	out["aim"] = info["aim"]
	var player := int(_m.creature(key)["player"])
	out["stand"] = _m.pos(key)
	var r: Dictionary
	if bool(info["ready"]) and _m.order_book().use_entry(player, key, info, use).is_empty():
		r = {"status": OrderReach.NO_TARGET, "ok": false}
	else:
		# The reach the "use" intent resolves from (BattleIntents.use_reach:
		# OrderReach.aimed, with "at" and the approach's "stand").
		var e := _m.order_book().use_intent(player, key, use)
		r = BattleIntents.use_reach(_m.run.state, _m.run.state.squads.row_of(_m.run.sids[key]), _m.order_book().sim_form(e))
		out["target"] = String(e.get("target", ""))
	for k: String in r:
		out[k] = r[k]
	match String(out["status"]):
		OrderReach.READY:
			out["text"] = "in range" if out["at"] != null and out["target"] != key else "ready"
		OrderReach.APPROACH:
			out["text"] = "closes %d m first" % ceili(float(out["gap_m"]))
		OrderReach.FAR:
			out["text"] = "out of reach (%d m, moves %d)" % [roundi(float(out["dist_m"])), roundi(float(out["move_m"]))]
		OrderReach.NOT_READY:
			out["text"] = String(info["why"])
		OrderReach.UNSEEN:
			out["text"] = "target not seen"
	return out


## The creature's archetype maneuver (sw-l1su.98; dodge, dash, charge or
## brace) as abilities() shows an ability, plus "maneuver": true and
## "moves" (it speeds the creature: dash and charge); {} when it has none.
func maneuver(key: String) -> Dictionary:
	if _m.run == null or not _m.run.sids.has(key):
		return {}
	var st := _m.run.state
	var row := st.squads.row_of(_m.run.sids[key])
	if row < 0:
		return {}
	var t := BattleCatalog.arena().loader.templates
	var arch := ArenaCreatures.archetype_of(t, {"archetype": _m.run.rules.creature_of.get(st.squads.tmpl[row], {}).get("archetype", "")})
	var id := String(arch.get("maneuver", ""))
	var ab := Abilities.index_of(st, id) if not id.is_empty() else -1
	var aid := Abilities.find(st, _m.run.sids[key], ab) if ab >= 0 else -1
	if aid < 0:
		return {}
	var info := _ability_info(row, aid)
	info["maneuver"] = true
	var moves := false
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		moves = moves or String(e.get("stat", "")).begins_with("movement.")
	info["moves"] = moves
	return info


func _ability_info(row: int, aid: int) -> Dictionary:
	var r := _m.run.rules
	var st := _m.run.state
	var ab := st.abilities.ability[st.abilities.row_of(aid)]
	var id := String(r.ab_ids[ab])
	var t := BattleCatalog.arena().loader.templates
	var v := t.values_of(id)
	var bv := t.values_of(String(v["bundle"]))
	var act: Dictionary = v.get("activation", {})
	var tags := PackedStringArray(v.get("tags", []))
	var ops := []
	for e: Dictionary in bv.get("effects", []):
		ops.append(String(e.get("op", "")))
	var aim := "self"
	match String(act.get("targeting", "self")):
		"squad":
			aim = "foe" if "strike" in ops or "debuff" in bv.get("tags", []) else "ally"
		"point":
			if tags.has("aim_self"):
				aim = "self"
			elif "place_terrain" in ops and not "dispel" in ops:
				aim = "ground"
			else:
				aim = "ally" if String(act.get("affects", "all")) == "allies" else "foe"
	var costs := {}
	var cost := 0
	var parts := PackedStringArray()
	var short := PackedStringArray()
	for p in r.pool_ids.size():
		var c := ceili(float(Abilities.cost(st, row, ab, p)) / Fixed.ONE)
		if c > 0:
			costs[String(r.pool_ids[p])] = c
			cost += c
			parts.append("%s %d" % [String(r.pool_ids[p]).capitalize(), c])
			short.append("%s%d" % [String(r.pool_ids[p]).substr(0, 1).to_upper(), c])
	var why := Abilities.can_use(st, aid)
	var held := false
	var sid := st.squads.id_at(row)
	for f in st.effects.count():
		if st.effects.holder_squad[f] == sid and st.effects.bundle[f] == r.ab_bundle[ab]:
			held = true
	return {"id": id, "name": String(v.get("name", id)), "text": String(v.get("text", "")), "aim": aim,
		"range": float(act.get("range", -1)), "radius": float(act.get("radius", 0)), "costs": costs, "cost": cost,
		"cost_text": " · ".join(parts), "cost_short": " ".join(short), "ready_s": float(act.get("ready_s", 0)), "cooldown_s": float(act.get("cooldown_s", 0)),
		"ready": why.is_empty() and sq_ready(row), "why": why if sq_ready(row) else "still landing",
		"tags": tags, "field": "field" in bv.get("tags", []), "held": held,
		"point": String(act.get("targeting", "self")) == "point"}


## Whether creature `key` would pay for ability `info` of its own accord
## (sw-l1su.70): each pool it costs stays out of Broken (Fraying or above)
## after paying, and its Morale is not Broken. Past that only its handler's order
## spends it (and Morale pays the deficit back, draining itself).
func spends_freely(key: String, info: Dictionary) -> bool:
	if info.is_empty() or not _m.run.sids.has(key):
		return false
	var st := _m.run.state
	var row := st.squads.row_of(_m.run.sids[key])
	if row < 0 or Pools.band(st, row, BattleSquads.MORALE) < FRAYING_BAND:
		return false
	var floor_pct := int(_m.run.rules.band_floor_pct[FRAYING_BAND])
	for pool: String in info.get("costs", {}):
		var p := _m.run.rules.pool_ids.find(pool)
		var after := Pools.value(st, row, p) - int(info["costs"][pool]) * Fixed.ONE
		if after * 100 < Pools.capacity(st, row, p) * floor_pct:
			return false
	return true


## False while the creature is landing after a switch-in (it cannot act).
func sq_ready(row: int) -> bool:
	var sq := _m.run.state.squads
	return row >= sq.act_tick.size() or sq.act_tick[row] < 0 or sq.act_tick[row] <= _m.run.state.tick


## Creature entry `o` (of `player`'s) with ability use `use` added, as the
## battle would take it: `use` is {"target": key}, with "id" naming one of
## its abilities (none: its first, the older single-ability form) and, for a
## point ability, "x", "y" (m) to aim at a spot rather than a creature.
## {"info": the ability (abilities()), "why": why it cannot go ("" when it
## goes: not ready, no target in range, or the battle's refusal),
## "abilities": the entry's uses with it}. Changes nothing (ArenaHandler
## adds it).
func ability_use(player: int, o: Dictionary, use: Dictionary) -> Dictionary:
	var key := String(o["squad"])
	var info := ability(key, String(use.get("id", "")))
	var out := {"info": info, "why": "", "abilities": []}
	if info.is_empty():
		out["why"] = "it has none"
		return out
	if not info["ready"]:
		out["why"] = String(info["why"])
		return out
	var entry := ability_entry(player, key, info, String(use.get("target", "")), use)
	if entry.is_empty():
		out["why"] = "no target in range"
		return out
	var with := o.duplicate(true)
	var list: Array = (with.get("abilities", []) as Array).duplicate(true)
	list.append(entry)
	with["abilities"] = list
	out["why"] = _m.order_book().refusal(player, with)
	out["abilities"] = list
	return out


## The ability entry for an order: {"id"} for self, {"id", "target": key} for
## a squad ability, {"id", "x", "y"} (m) for a point one; {} when it has no
## sensible target. A point ability tagged aim_self is centred on the user; one
## tagged aim_landing lands on the foe side's landing ground nearest the user
## (landing_point); `use` may carry "x", "y" (m) to aim a point ability at a
## spot. A point aim beyond reach is pulled back along the line from the user;
## a burst on a foe out of reach is no use and is dropped.
func ability_entry(player: int, key: String, info: Dictionary, target: String, use: Dictionary = {}) -> Dictionary:
	var id := String(info["id"])
	var targeting := String((BattleCatalog.arena().loader.templates.values_of(id).get("activation", {}) as Dictionary).get("targeting", "self"))
	if targeting == "self":
		return {"id": id}
	var approach: bool = use.get("approach", false) == true
	var me := _m.pos(key)
	var tags: PackedStringArray = info.get("tags", PackedStringArray())
	var w := float(_m.run.rules.width)
	var h := float(_m.run.rules.height)
	if targeting == "point" and tags.has("aim_self"):
		return {"id": id, "x": clampi(roundi(me.x), 0, int(w)), "y": clampi(roundi(me.y), 0, int(h))}
	var at := Vector2(-1, -1)
	if targeting == "point" and use.has("x") and use.has("y"):
		at = Vector2(float(use["x"]), float(use["y"]))
	elif targeting == "point" and tags.has("aim_landing"):
		at = landing_point(player, key)
	if at.x < 0.0:
		var c := _m.creature(target)
		var ok_target: bool = c.get("on_field", false) and (c["player"] != player if info["aim"] in ["foe", "ground"] else c["player"] == player)
		if not ok_target:
			target = _m.nearest_foe(player, key) if info["aim"] in ["foe", "ground"] else key
		if target.is_empty():
			return {}
		if targeting == "squad":
			return {"id": id, "target": target, "approach": true} if approach else {"id": id, "target": target}
		at = _m.pos(target)
		if info["aim"] == "ground" and float(info["radius"]) <= 0.0 and _places_line(id):
			at = me.lerp(at, 0.5)
	elif targeting == "squad":
		return {}
	var reach := float(info["range"])
	if approach and reach >= 0.0 and me.distance_to(at) > reach:
		# Approach-then-cast (sw-l1su.100): aimed where asked, it waits to
		# come in range.
		return {"id": id, "x": clampi(roundi(at.x), 0, int(w)), "y": clampi(roundi(at.y), 0, int(h)), "approach": true}
	if reach >= 0.0 and me.distance_to(at) > reach - 1.0:
		if info["aim"] == "foe" and me.distance_to(at) > reach + float(info["radius"]):
			return {}
		at = me + (at - me).normalized() * maxf(reach - 1.0, 0.0)
	return {"id": id, "x": clampi(roundi(at.x), 0, int(w)), "y": clampi(roundi(at.y), 0, int(h))}


## Where `player`'s foes land from the bench, nearest `key` (m): where the
## foe handler's own landing rule puts a switch-in (landing_spot: in the
## place of a creature it recalls, pulled into its deploy arc), else the foe
## side's format stands (the first side's as written, the other's the
## half-turn). (-1, -1) when the format has none.
func landing_point(player: int, key: String) -> Vector2:
	var foe := ArenaMatch.AI if player == ArenaMatch.HUMAN else ArenaMatch.HUMAN
	var me := _m.pos(key)
	var best := Vector2(-1, -1)
	for c: Dictionary in _m.lineup(foe):
		if c["on_field"]:
			var p: Variant = _m.landing_spot(foe, String(c["key"]))
			if p is Vector2 and (best.x < 0.0 or me.distance_squared_to(p) < me.distance_squared_to(best)):
				best = p
	if best.x >= 0.0:
		return best
	var t := BattleCatalog.arena().loader.templates
	var stands: Array = t.values_of(_m.format_id).get("stands", []) if t.has(_m.format_id) else []
	for s: Dictionary in stands:
		var p := Vector2(float(s["x"]), float(s["y"]))
		if player == ArenaMatch.HUMAN:
			p = Vector2(float(_m.run.rules.width), float(_m.run.rules.height)) - p
		if best.x < 0.0 or me.distance_squared_to(p) < me.distance_squared_to(best):
			best = p
	return best


## Whether ability `id` raises a wall (a line of terrain) rather than a patch.
func _places_line(id: String) -> bool:
	var t := BattleCatalog.arena().loader.templates
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		if String(e.get("shape", "")) == "line":
			return true
	return false


## The centre (m) of the nearest cell on the highest level of the field, or
## (-1, -1) when the field is flat or the creature already stands there.
func high_ground(key: String) -> Vector2:
	var top := BattleIntents.high_ground(_m.run.state, _m.run.state.squads.row_of(_m.run.sids[key]))
	return Vector2(-1, -1) if top.is_empty() else Vector2(top[0], top[1]) / float(Fixed.ONE)


## The creature's weapon reach (m).
func reach_m(key: String) -> float:
	var row := _m.run.state.squads.row_of(_m.run.sids[key])
	return float(_m.run.state.squads.reach[row]) / Fixed.ONE if row >= 0 else 0.0
