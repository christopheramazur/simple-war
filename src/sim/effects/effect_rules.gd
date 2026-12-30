class_name EffectRules
extends RefCounted
## Bundles compiled for the simulation (GDD 02 §2.13, 03 §3.4). Built once
## per battle from the template table; read-only afterwards.
##
## A compiled bundle is a Dictionary:
##   id, name, tags (PackedStringArray), effects (Array of compiled effects),
##   seconds_ticks (-1 = none), turns (0 = none), policy (String),
##   per_source (bool), max_stacks (int), acc (Dictionary or {}),
##   disguise (bundle index or -1), listens (PackedStringArray of hook events),
##   instant (bool: only "apply" effects and no duration, so nothing is left
##   to hold once it has acted).
## A compiled effect is a Dictionary:
##   op, when (Strings), stat (StringName, "" if none), mod (StatModifier.Kind),
##   amount (fixed), dtype, pool, bundle (ints, -1 if none), target / per /
##   cond (Dictionaries, {} if none), every, cooldown (ticks, 0 if none),
##   restores (bool), source (String: "<bundle id>#<index>"), order (index
##   into DataSchema.ORDERS, -1 if none), tags (dispel: PackedStringArray).
##   A condition's on_feature list is
##   compiled to "features" (PackedInt64Array of BattleRules feature indices).

const OP_DEFAULT_WHEN: Dictionary = {"modify": "while", "lock": "while"}

var bundles: Array[Dictionary] = []
var errors: PackedStringArray = PackedStringArray()
## Damage types of the compiled table (DataSchema.damage_types); a damage effect's dtype indexes this.
var damage_types: Array[String] = []
var _index: Dictionary = {}  # bundle template id -> index
## The pool registry's names (DataSchema.pool_names, sw-l1su.3): a pool
## index in an effect is a position here, as in BattleRules.pool_ids.
var pool_ids: Array[String] = []
var _features: PackedStringArray = PackedStringArray()


## `features` is BattleRules.feature_ids, for on_feature conditions.
static func compile(t: TemplateTable, registry: StatRegistry, tps: int, features: PackedStringArray = PackedStringArray()) -> EffectRules:
	var fx := EffectRules.new()
	fx._features = features
	fx.damage_types = DataSchema.damage_types(t)
	fx.pool_ids = DataSchema.pool_names(t)
	var ids: PackedStringArray = PackedStringArray()
	var tags := {}
	for tid in t.ids():
		if t.is_abstract(tid):
			continue
		if t.kind_of(tid) == "bundle":
			ids.append(tid)
		elif t.kind_of(tid) == "tag":
			tags[tid] = true
	ids = t.compile_order(ids)
	for tid in ids:
		fx._index[tid] = fx.bundles.size()
		fx.bundles.append({})
	for tid in ids:
		fx.bundles[fx._index[tid]] = fx._compile_bundle(tid, t.values_of(tid), registry, tps, tags)
	return fx


func index_of(bundle_id: String) -> int:
	return _index.get(bundle_id, -1)


func size() -> int:
	return bundles.size()


func _compile_bundle(tid: String, v: Dictionary, registry: StatRegistry, tps: int, tags: Dictionary) -> Dictionary:
	var b := {
		"id": tid, "name": str(v.get("name", tid)), "tags": PackedStringArray(v.get("tags", [])),
		"effects": [], "seconds_ticks": -1, "turns": 0, "policy": "refresh", "per_source": false,
		"max_stacks": 1, "acc": {}, "disguise": -1, "listens": PackedStringArray(), "until_left": false,
	}
	for tag: String in b["tags"]:
		if not tags.has(tag):
			errors.append("%s: unknown tag '%s'" % [tid, tag])
	var dur: Dictionary = v.get("duration", {})
	if dur.has("seconds"):
		b["seconds_ticks"] = Timing.at_least_one(dur["seconds"], tps, tid + " duration.seconds", errors)
	if dur.has("turns"):
		b["turns"] = int(dur["turns"])
	# Ends when its holder leaves the field (recalled; arena 01 §2.10 rule 5, G9).
	b["until_left"] = bool(dur.get("until_left_field", false))
	var st: Dictionary = v.get("stacking", {})
	b["policy"] = str(st.get("policy", "refresh"))
	b["per_source"] = st.get("per", "target") == "source"
	b["max_stacks"] = int(st.get("max_stacks", 1 if b["policy"] != "stack" else 99))
	if v.has("disguise"):
		b["disguise"] = _index.get(v["disguise"], -1)
	# Statuses (sw-l1su.21, .22): an exclusive group, what ends it early, and
	# the elements immune to it (damage type indices).
	b["exclusive"] = str(v.get("exclusive", ""))
	b["ends_on"] = PackedStringArray(v.get("ends_on", []))
	b["ends_on_types"] = PackedInt64Array()
	for dt: String in v.get("ends_on_types", []):
		b["ends_on_types"].append(damage_types.find(dt))
	b["immune"] = PackedStringArray(v.get("immune", []))
	b["steady"] = bool(v.get("steady", false))
	for ev: String in b["ends_on"]:
		if not b["listens"].has(ev):
			b["listens"].append(ev)
	if v.has("accumulator"):
		var a: Dictionary = v["accumulator"]
		b["acc"] = {
			"event": str(a["event"]), "threshold": DataSchema.to_fixed(a["threshold"]),
			"step": DataSchema.to_fixed(a.get("step", 1)), "start": DataSchema.to_fixed(a.get("start", 0)),
			"reset_on": str(a.get("reset_on", "")),
			"reset_after": Timing.ticks(a.get("reset_after_s", 0), tps, tid + " accumulator.reset_after_s", errors),
		}
		if b["acc"]["event"] in DataSchema.HOOK_EVENTS:
			b["listens"].append(b["acc"]["event"])
		if b["acc"]["reset_on"] != "" and not b["listens"].has(b["acc"]["reset_on"]):
			b["listens"].append(b["acc"]["reset_on"])
	var list: Array = v.get("effects", [])
	for i in list.size():
		var e := _compile_effect("%s#%d" % [tid, i], list[i], b, registry, tps, tags)
		b["effects"].append(e)
		if e["when"] in DataSchema.HOOK_EVENTS and not b["listens"].has(e["when"]):
			b["listens"].append(e["when"])
	var instant: bool = b["seconds_ticks"] < 0 and b["turns"] == 0 and (b["acc"] as Dictionary).is_empty() \
		and not b["until_left"]
	b["ward"] = {}
	b["pierce"] = {}
	for e: Dictionary in b["effects"]:
		instant = instant and e["when"] == "apply" and not e["op"] in ["ward", "pierce"]
		if e["op"] == "ward":
			b["ward"] = e
		elif e["op"] == "pierce":
			b["pierce"] = e
	b["instant"] = instant
	return b


func _compile_effect(src: String, v: Dictionary, b: Dictionary, registry: StatRegistry, tps: int, tags: Dictionary) -> Dictionary:
	var op := str(v["op"])
	var e := {
		"op": op, "when": str(v.get("when", OP_DEFAULT_WHEN.get(op, "apply"))),
		"stat": &"", "mod": StatModifier.Kind.FLAT, "amount": DataSchema.to_fixed(v.get("amount", 0)),
		"dtype": -1, "pool": -1, "bundle": -1, "order": -1, "target": _selector(v.get("target", {})),
		"per": {}, "cond": _condition(src, v.get("condition", {})), "every": 0, "cooldown": 0,
		"restores": bool(v.get("restores", false)), "source": src,
	}
	for tag: String in v.get("tags", []):
		if not tags.has(tag):
			errors.append("%s: unknown tag '%s'" % [src, tag])
	var need_amount := op not in ["apply_bundle", "order", "strike", "place_terrain", "dispel", "lock", "set_weather", "ward", "pierce", "push", "altitude"]
	if need_amount and not v.has("amount"):
		errors.append("%s: '%s' needs an amount" % [src, op])
	e["unavoidable"] = bool(v.get("unavoidable", false))
	match op:
		"stage":
			# sw-l1su.18: `amount` whole steps of one stat stage.
			e["stage"] = DataSchema.STAGE_STATS.find(str(v.get("stat", "")))
			e["steps"] = Fixed.to_int_round(e["amount"])
			if e["stage"] < 0:
				errors.append("%s: stage needs a stat (%s)" % [src, ", ".join(DataSchema.STAGE_STATS)])
			if e["when"] == "while":
				errors.append("%s: a stage changes once; it does not act 'while'" % src)
		"lock":
			# sw-l1su.22: held while the bundle is (a 'while' effect).
			e["what"] = DataSchema.LOCKS.find(str(v.get("what", "")))
			if e["what"] < 0:
				errors.append("%s: lock needs what (%s)" % [src, ", ".join(DataSchema.LOCKS)])
			if e["when"] != "while":
				errors.append("%s: a lock acts 'while' the bundle is active" % src)
		"shield":
			# sw-l1su.27: temporary HP, repeat_pct of the last for each repeat
			# in a row within repeat_turns.
			e["repeat_pct"] = int(v.get("repeat_pct", 50))
			e["repeat_turns"] = int(v.get("repeat_turns", 1))
		"set_weather":
			e["weather"] = str(v.get("weather", ""))
			e["turns"] = int(v.get("turns", 0))
			if e["weather"].is_empty():
				errors.append("%s: set_weather needs a weather" % src)
		"modify":
			var def: StatDef = registry.find(str(v.get("stat", "")))
			if def == null:
				errors.append("%s: unknown stat '%s'" % [src, v.get("stat", "")])
			else:
				e["stat"] = StringName(def.id)
			e["mod"] = maxi(DataSchema.MOD_KINDS.find(str(v.get("mod", "flat"))), 0)
			if e["when"] != "while":
				errors.append("%s: modify effects act 'while' the bundle is active" % src)
		"damage":
			e["dtype"] = damage_types.find(str(v.get("damage_type", "")))
			if e["dtype"] < 0:
				errors.append("%s: damage needs a damage_type" % src)
		"pool_flow":
			e["pool"] = pool_ids.find(str(v.get("pool", "")))
			if e["pool"] < 0:
				errors.append("%s: pool_flow needs a pool" % src)
		"strike":
			e["power"] = int(v.get("power", 0))
			e["accuracy_pm"] = int(v.get("accuracy_pm", ArenaFormula.NEUTRAL))
			e["element"] = str(v.get("element", ""))
			e["dtype"] = damage_types.find(e["element"])
			# A contact strike (sw-l1su.20): has_tag hooks read it.
			e["contact"] = bool(v.get("contact", false))
			if e["dtype"] < 0:
				errors.append("%s: strike needs an element (a damage_type tag)" % src)
			if e["power"] < 0 or e["accuracy_pm"] < 0 or e["accuracy_pm"] > ArenaFormula.NEUTRAL:
				errors.append("%s: strike needs power >= 0 and accuracy_pm in 0..1000" % src)
			if e["when"] != "apply":
				errors.append("%s: strike acts when the bundle is applied" % src)
		"place_terrain":
			# sw-l1su.25 (ArenaTerrain.place): runs once at a point ability's aim.
			e["feature"] = _features.find(str(v.get("feature", "")))
			e["size"] = int(v.get("size", 1))
			e["lifetime_turns"] = int(v.get("lifetime_turns", 0))
			e["crush_in"] = int(v.get("crush_in", 0))
			e["crush_ring"] = int(v.get("crush_ring", 0))
			e["dtype"] = damage_types.find(str(v.get("damage_type", "")))
			# shape "line" (sw-l1su.26, arena 05 R3.1): a straight wall of
			# `length` cells across the aim, not a square.
			e["line"] = str(v.get("shape", "square")) == "line"
			e["length"] = int(v.get("length", 0))
			if not e["line"] and str(v.get("shape", "square")) != "square":
				errors.append("%s: place_terrain shape must be square or line" % src)
			if e["line"] and e["length"] < 1:
				errors.append("%s: a line place_terrain needs a length of at least 1" % src)
			if e["feature"] < 0:
				errors.append("%s: place_terrain needs a feature" % src)
			if (e["crush_in"] > 0 or e["crush_ring"] > 0) and e["dtype"] < 0:
				errors.append("%s: place_terrain crush needs a damage_type" % src)
			e["trail"] = bool(v.get("trail", false))
			if e["trail"] and (e["line"] or e["size"] != 1 or e["crush_in"] > 0 or e["crush_ring"] > 0):
				errors.append("%s: a trail place_terrain is one cell, no line, no crush" % src)
			if e["when"] != "apply" and not (e["trail"] and e["when"] == "every"):
				errors.append("%s: place_terrain acts when the bundle is applied (a trail also every)" % src)
		"apply_bundle":
			e["bundle"] = _index.get(v.get("bundle", ""), -1)
			if e["bundle"] < 0:
				errors.append("%s: apply_bundle needs a bundle" % src)
		"ward":
			# sw-l1su.80: read by ProjectileSystem while the bundle is held.
			e["mode"] = str(v.get("mode", "block"))
			e["radius"] = DataSchema.to_fixed(v.get("radius_m", 2))
			e["arc"] = int(v.get("arc_deg", 360))
			e["hp"] = int(v.get("hp", 100))
			e["breaks_on"] = PackedStringArray(v.get("breaks_on", []))
			if e["when"] != "apply":
				errors.append("%s: a ward acts while its bundle is held (when apply)" % src)
		"altitude":
			# sw-l1su.85: Altitude.apply on each target squad.
			e["level"] = int(v.get("level", 0))
			e["ticks"] = Timing.ticks(v.get("for_s", 0), tps, src + " for_s", errors)
		"push":
			# sw-l1su.20: MeleeContact.push, from the source away.
			e["distance"] = DataSchema.to_fixed(v.get("distance_m", 0))
			if e["distance"] <= 0:
				errors.append("%s: push needs distance_m > 0" % src)
		"pierce":
			# sw-l1su.80: read by ProjectileSystem while the bundle is held.
			e["weight"] = int(v.get("weight", 1))
			e["cut"] = int(v.get("cut_pct", 0))
			if e["when"] != "apply":
				errors.append("%s: pierce acts while its bundle is held (when apply)" % src)
		"dispel":
			# sw-l1su.71: ends the target's instances whose bundles carry a tag.
			e["tags"] = PackedStringArray(v.get("tags", []))
			if (e["tags"] as PackedStringArray).is_empty():
				errors.append("%s: dispel needs tags" % src)
		"order":
			e["order"] = DataSchema.ORDERS.find(str(v.get("order", "")))
			if e["order"] < 0:
				errors.append("%s: order needs an order" % src)
			elif DataSchema.ORDERS[e["order"]] == "attack" and (e["target"] as Dictionary).get("select", "self") == "self":
				errors.append("%s: an attack order needs a target selector" % src)
	if op not in ["modify", "lock"] and e["when"] == "while":
		errors.append("%s: only modify effects act 'while'" % src)
	if e["when"] == "every":
		e["every"] = Timing.ticks(v.get("every_s", 0), tps, src + " every_s", errors)
		if e["every"] <= 0:
			errors.append("%s: 'every' needs every_s > 0" % src)
	if e["when"] == "accumulator" and (b["acc"] as Dictionary).is_empty():
		errors.append("%s: 'accumulator' effects need the bundle to have an accumulator" % src)
	e["cooldown"] = Timing.ticks(v.get("cooldown_s", 0), tps, src + " cooldown_s", errors)
	if v.has("per"):
		var p: Dictionary = v["per"]
		e["per"] = {"source": str(p["source"]), "selector": _selector(p.get("selector", {})),
			"pool": pool_ids.find(str(p.get("pool", ""))),
			"each": DataSchema.to_fixed(p.get("each", 1))}
		if e["per"]["each"] <= 0:
			e["per"]["each"] = Fixed.ONE
		match e["per"]["source"]:
			"selector":
				if (e["per"]["selector"] as Dictionary).is_empty():
					errors.append("%s: per selector needs a selector" % src)
			"pool":
				if e["per"]["pool"] < 0:
					errors.append("%s: per pool needs a pool" % src)
			"accumulator":
				if (b["acc"] as Dictionary).is_empty():
					errors.append("%s: per accumulator needs the bundle to have an accumulator" % src)
	return e


func _condition(src: String, c: Dictionary) -> Dictionary:
	if not c.has("on_feature"):
		return c
	var out := c.duplicate()
	var idx := PackedInt64Array()
	for f: String in c["on_feature"]:
		var i := _features.find(f)
		if i < 0:
			errors.append("%s: unknown feature '%s'" % [src, f])
		else:
			idx.append(i)
	out["features"] = idx
	return out


static func _selector(v: Dictionary) -> Dictionary:
	if v.is_empty():
		return {}
	return {"select": str(v["select"]), "within": DataSchema.to_fixed(v.get("within"), -1),
		"tags": PackedStringArray(v.get("tags", [])), "max": int(v.get("max", 0))}
