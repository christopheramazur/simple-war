class_name ArenaOrders
extends RefCounted
## A match's orders as battle entries (out of ArenaMatch in sw-4upn.7): one
## creature's order (ArenaMatch's order kinds) as the script entry the
## battle takes, resolved and checked on the state the turn starts from
## (BattleOrders, BattleIntents), and the conversions between the match's
## entries (squad keys, whole metres) and the battle's (squad IDs, fixed
## point). It keeps no state; a refused order is named in its match's notes.
## Made on each call (ArenaMatch.order_book), so it never holds the match in
## a cycle.

var _m: ArenaMatch


func _init(m: ArenaMatch) -> void:
	_m = m


## One creature's order as a script entry, or {} (nothing to do, or refused:
## notes). AUTO attacks the nearest foe on the field; an attack on a foe the
## creature cannot see yet becomes an attack-move to where the foe stands, so
## it closes in. The other kinds are described with the constants.
func order(player: int, key: String, o: Dictionary) -> Dictionary:
	if not _m.run.sids.has(key):
		return {}
	var kind := String(o.get("type", ArenaMatch.AUTO))
	match kind:
		ArenaMatch.HOLD, ArenaMatch.FALL_BACK:
			# BattleOrders.checked: a refused fall-back holds.
			return checked(player, {"squad": key, "type": kind})
		ArenaMatch.MOVE:
			if o.has("x") and o.has("y"):
				return checked(player, {"squad": key, "type": "move", "x": roundi(float(o["x"])), "y": roundi(float(o["y"]))})
			return checked(player, {"squad": key, "type": ArenaMatch.HOLD})
		ArenaMatch.HIGH_GROUND, ArenaMatch.GUARD, ArenaMatch.ADVANCE:
			# The battle's own intent orders (BattleIntents), as any battle
			# resolves them.
			return checked(player, intent(key, kind, String(o.get("target", ""))))
		ArenaMatch.USE:
			# The "use" intent (BattleIntents): close in when out of range
			# (attack-moving at a foe, walking otherwise); in range, fight
			# the foe it is aimed at, or hold.
			var use: Dictionary = o.get("ability", {}) if o.get("ability") is Dictionary else {}
			return checked(player, use_intent(player, key, use))
	var target := String(o.get("target", ""))
	if kind == ArenaMatch.AUTO or not _m.creature(target).get("on_field", false):
		# Its own call: its preferred foe (sw-l1su.71), else the nearest.
		var seat := _m.view(player)
		target = ArenaHandler.preferred_foe(seat, key) if not ArenaHandler.prefers(seat, key).is_empty() else _m.nearest_foe(player, key)
	if target.is_empty():
		return checked(player, {"squad": key, "type": ArenaMatch.HOLD})
	# Engage (BattleIntents): an attack, or an attack-move on a foe not seen yet.
	return checked(player, intent(key, BattleIntents.ENGAGE, target))


## Intent `kind` (BattleIntents) for creature `key`, aimed at creature
## `target` ("" none), as a script entry in keys; _checked resolves it.
func intent(key: String, kind: String, target: String) -> Dictionary:
	var e := {"squad": key, "type": kind}
	if _m.run.sids.has(target):
		e["target"] = target
	return e


## The "use" intent (BattleIntents.USE) for creature `key`'s ability use
## `use` ({"id", "target" key or "x", "y" m}), in keys and metres: its
## ability aimed as ArenaMoves.ability_entry aims it (approach-then-cast), "target" the
## creature it is aimed at, "hostile" from the ability's aim. With no such
## ability, one not ready, or no sensible aim, it names no aim (it holds).
func use_intent(player: int, key: String, use: Dictionary) -> Dictionary:
	var info := _m.moves().ability(key, String(use.get("id", "")))
	var e := {"squad": key, "type": BattleIntents.USE, "ability": {}, "hostile": String(info.get("aim", "")) in ["foe", "ground"]}
	if info.is_empty() or not _m.creature(key).get("on_field", false):
		return e
	e["ability"] = {"id": String(info["id"])}
	if not bool(info["ready"]):
		return e
	var entry := use_entry(player, key, info, use)
	if entry.has("target"):
		e["ability"] = entry
		e["target"] = String(entry["target"])
	elif entry.has("x"):
		e["ability"] = entry
		var c := _m.creature(String(use.get("target", "")))
		if c.get("on_field", false):
			e["target"] = String(c["key"])
	return e


## Ability `info`'s use entry for an order that may close in first
## (ArenaMoves.ability_entry with "approach"; {} when it has no sensible aim).
func use_entry(player: int, key: String, info: Dictionary, use: Dictionary) -> Dictionary:
	var with := use.duplicate()
	with["approach"] = true
	return _m.moves().ability_entry(player, key, info, String(use.get("target", "")), with)


## The squad key of squad ID `sid` ("" none).
func key_of(sid: int) -> String:
	for k: String in _m.run.sids:
		if _m.run.sids[k] == sid:
			return k
	return ""


## `e` when the battle would accept it (BattleOrders.validate on the state the
## turn starts from), else {} and, when `say`, a note. One bad order never
## stops the run.
func checked(player: int, e: Dictionary, say: bool = true) -> Dictionary:
	var c := BattleOrders.checked(_m.run.state, player, sim_form(e))
	var err := String(c["why"])
	if err.is_empty():
		var basic: Dictionary = c["order"]
		if not BattleIntents.is_intent(e) and String(basic["type"]) == String(e.get("type", "")):
			return e
		# An intent resolved, or a refused fall-back held.
		return entry_of(basic)
	if say and player == ArenaMatch.HUMAN:
		_m.notes.append("%s: order not given (%s)" % [_m.name_of(e["squad"]), err])
	return {}


## Why the battle would refuse `e` (a script entry in metres and keys), or "".
func refusal(player: int, e: Dictionary) -> String:
	return BattleOrders.validate(_m.run.state, player, sim_form(e))


## A script entry as the battle reads it (sw-4upn.3): metres in fixed point
## and squad keys as squad IDs, in its abilities and a "use" intent's
## ability too.
func sim_form(e: Dictionary) -> Dictionary:
	var check := read_form(e)
	check["squad"] = _m.run.sids.get(e["squad"], -1)
	if check.has("target"):
		check["target"] = _m.run.sids.get(check["target"], -1)
	var uses: Array = (check.get("abilities", []) as Array).duplicate()
	if check.get("ability") is Dictionary:
		var a: Dictionary = check["ability"]
		for k: String in ["x", "y"]:
			if a.has(k):
				a[k] = int(a[k]) * Fixed.ONE
		uses.append(a)
	for a: Dictionary in uses:
		if a.has("target"):
			a["target"] = _m.run.sids.get(a["target"], -1)
	return check


## A basic battle order (fixed point, squad IDs) as a script entry: whole
## metres, keys.
func entry_of(basic: Dictionary) -> Dictionary:
	var e := {"squad": key_of(int(basic["squad"])), "type": String(basic["type"])}
	if basic.has("x"):
		e["x"] = roundi(float(basic["x"]) / Fixed.ONE)
		e["y"] = roundi(float(basic["y"]) / Fixed.ONE)
	if basic.has("target"):
		e["target"] = key_of(int(basic["target"]))
	return e


## A script entry as the run reads it: metres in fixed point, an ability's
## aim too (keys stay keys: SessionRun maps them).
static func read_form(e: Dictionary) -> Dictionary:
	var r := e.duplicate(true)
	for k: String in ["x", "y"]:
		if r.has(k):
			r[k] = int(r[k]) * Fixed.ONE
	if r.has("keep"):
		r["keep"] = [WorkshopScenario.to_fixed(r["keep"][0]) if float(r["keep"][0]) >= 0.0 else -1, WorkshopScenario.to_fixed(r["keep"][1])]
	for a: Dictionary in r.get("abilities", []):
		for k: String in ["x", "y"]:
			if a.has(k):
				a[k] = int(a[k]) * Fixed.ONE
	return r
