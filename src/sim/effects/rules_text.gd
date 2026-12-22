class_name RulesText
extends RefCounted
## Rules text generated from compiled bundles (E1Q5). Every phrase goes
## through a translation key ("fx.<name>", "stat.<id>", "pool.<name>",
## "damage.<type>"); the English lives in locales/en.csv, loaded at startup.
## Authors never write rules text, only flavour.

## One line per effect, then duration and stacking lines.
static func bundle_lines(fx: EffectRules, b: int, registry: StatRegistry, tps: int) -> PackedStringArray:
	var bd: Dictionary = fx.bundles[b]
	var out := PackedStringArray()
	for e: Dictionary in bd["effects"]:
		out.append(effect(fx, bd, e, registry, tps))
	if bd["seconds_ticks"] > 0:
		out.append(_f("fx.duration.seconds", {"seconds": _num(Fixed.from_ratio(bd["seconds_ticks"], tps))}))
	elif bd["turns"] > 0:
		out.append(_f("fx.duration.turns", {"turns": bd["turns"]}))
	if bd.get("until_left", false):
		out.append(_w("fx.duration.until_left"))
	if bd["policy"] == "stack":
		out.append(_f("fx.stacks", {"n": bd["max_stacks"]}))
	return out


static func effect(fx: EffectRules, bd: Dictionary, e: Dictionary, registry: StatRegistry, tps: int) -> String:
	var amount: int = e["amount"]
	var text := ""
	match e["op"]:
		"modify":
			var def: StatDef = registry.find(String(e["stat"]))
			var stat := stat_name(def.id) if def != null else String(e["stat"])
			var unit := ("%" if def != null and def.unit == "%" else "")
			match int(e["mod"]):
				StatModifier.Kind.FLAT:
					text = _f("fx.flat", {"sign": "+" if amount >= 0 else "-", "amount": _num(absi(amount)), "unit": unit, "stat": stat})
				StatModifier.Kind.INCREASED:
					text = _f("fx.increased" if amount >= 0 else "fx.reduced", {"amount": _num(absi(amount)), "stat": stat})
				StatModifier.Kind.MORE:
					text = _f("fx.more" if amount >= 0 else "fx.less", {"amount": _num(absi(amount)), "stat": stat})
				_:
					text = _f("fx.override", {"stat": stat, "amount": _num(amount), "unit": unit})
		"damage":
			text = _f("fx.damage", {"amount": _num(amount), "damage_type": _t("damage." + fx.damage_types[e["dtype"]], fx.damage_types[e["dtype"]])})
		"heal":
			text = _f("fx.heal", {"amount": _num(amount)})
		"strike":
			text = _f("fx.damage", {"amount": _num(e["power"]), "damage_type": _t("damage." + fx.damage_types[e["dtype"]], fx.damage_types[e["dtype"]])})
		"place_terrain":
			var feat: String = fx._features[e["feature"]] if e["feature"] >= 0 else "?"
			if e["line"]:
				text = _f("fx.place_terrain_line", {"length": str(e["length"]), "feature": feat})
			else:
				text = _f("fx.place_terrain", {"size": str(e["size"]), "feature": feat})
		"pool_flow":
			text = _f("fx.pool_flow", {"sign": "+" if amount >= 0 else "-", "amount": _num(absi(amount)), "pool": _pool(fx.pool_ids[e["pool"]])})
		"apply_bundle":
			text = _f("fx.apply_bundle", {"bundle": fx.bundles[e["bundle"]]["name"]})
		"ward":
			text = _f("fx.ward_" + str(e["mode"]), {"radius": _num(e["radius"]), "hp": str(e["hp"])})
		"pierce":
			text = _f("fx.pierce", {"weight": str(e["weight"]), "cut": str(e["cut"])})
		"dispel":
			var names := PackedStringArray()
			for tag: String in e["tags"]:
				names.append(_t("tag." + tag, tag))
			text = _f("fx.dispel", {"tags": _w("ab.or").join(names)})
		"order":
			var order: String = DataSchema.ORDERS[e["order"]]
			text = _f("fx.order." + order, {"who": _w("fx.order.who." + str((e["target"] as Dictionary).get("select", "other")))})
	var per: Dictionary = e["per"]
	if not per.is_empty():
		match per["source"]:
			"selector":
				var sel: Dictionary = per["selector"]
				text = _f("fx.per.selector", {"text": text, "who": _w("fx.who." + str(sel["select"])), "within": _within(sel)})
			"pool":
				text = _f("fx.per.pool", {"text": text, "each": _num(per["each"]), "pool": _pool(fx.pool_ids[per["pool"]])})
			"accumulator":
				text = _f("fx.per.accumulator", {"text": text, "each": _num(per["each"])})
	var sel: Dictionary = e["target"]
	if not sel.is_empty() and sel["select"] != "self" and e["op"] != "order":
		text = _f("fx.target." + str(sel["select"]), {"text": text, "within": _within(sel)})
	text = _condition(text, e["cond"])
	var when: String = e["when"]
	match when:
		"while":
			pass
		"apply" when bd.get("instant", false):
			pass  # Applying is all an instant bundle does.
		"every":
			text = _f("fx.when.every", {"seconds": _num(Fixed.from_ratio(e["every"], tps)), "text": text})
		"accumulator":
			var acc: Dictionary = bd["acc"]
			text = _f("fx.when.accumulator", {"threshold": _num(acc["threshold"]), "event": _w("fx.event." + str(acc["event"])), "text": text})
		_:
			text = _f("fx.when." + when, {"text": text})
	if e["cooldown"] > 0:
		text = _f("fx.cooldown", {"text": text, "seconds": _num(Fixed.from_ratio(e["cooldown"], tps))})
	return text


## Accumulator progress, e.g. "Next in 2 hits" (E2Q9). `n` is fixed.
static func next_in(event: String, n: int) -> String:
	var word := _w(("fx.event_one." if n == Fixed.ONE else "fx.event.") + event)
	return _f("fx.next_in", {"n": _num(n), "event": word})


## Activation lines for ability `ab`, then its bundle's lines (E2Q10).
static func ability_lines(r: BattleRules, ab: int) -> PackedStringArray:
	var out := PackedStringArray()
	if r.ab_reaction[ab] == 1:
		out.append(_w("ab.reaction"))
	if r.ab_toggle[ab] == 1:
		out.append(_w("ab.toggle"))
	for p in r.pool_ids.size():
		if r.ab_costs[ab][p] > 0:
			out.append(_f("ab.cost", {"amount": _num(r.ab_costs[ab][p]), "pool": _pool(r.pool_ids[p])}))
	for p in r.pool_ids.size():
		if r.ab_upkeep[ab][p] > 0:
			out.append(_f("ab.upkeep", {"amount": _num(r.ab_upkeep[ab][p]), "pool": _pool(r.pool_ids[p]),
				"band": DataSchema.BANDS[r.ab_auto_off_band[ab]].capitalize()}))
	if r.ab_cooldown_s[ab] > 0:
		out.append(_f("ab.cooldown", {"seconds": _num(r.ab_cooldown_s[ab])}))
	if r.ab_charges[ab] > 0:
		out.append(_f("ab.charges", {"n": r.ab_charges[ab]}))
	if r.ab_range[ab] >= 0:
		out.append(_f("ab.range", {"range": _num(r.ab_range[ab])}))
	if r.ab_radius[ab] > 0 and BattleRules.TARGETING[r.ab_targeting[ab]] == "point":
		out.append(_f("ab.radius", {"radius": _num(r.ab_radius[ab])}))
	if r.ab_ready_s[ab] > 0:
		out.append(_f("ab.ready", {"seconds": _num(r.ab_ready_s[ab]), "prowess": _num(r.ab_ready_prowess[ab])}))
	var lose := r.ab_lose_on[ab]
	if not lose.is_empty():
		var evs := PackedStringArray()
		for ev in lose:
			evs.append(_w("ab.lose." + ev))
		out.append(_f("ab.lose_on", {"events": _w("ab.or").join(evs)}))
	if r.ab_bundle[ab] >= 0:
		out.append_array(bundle_lines(r.fx, r.ab_bundle[ab], r.stats, r.tps))
	return out


## Display name of a stat: its translation, else a readable form of its ID.
static func stat_name(id: String) -> String:
	var parts := id.split(".")
	var leaf := parts[parts.size() - 1]
	if leaf in ["capacity", "start_pct", "neutral_pct", "drift_pct_per_s", "instinct_cost"] and parts.size() >= 2:
		leaf = parts[parts.size() - 2] + " " + leaf
	var fallback := leaf.replace("_pct", "").replace("_", " ").capitalize()
	if id.begins_with("defense.resist_pct."):
		fallback += " Resistance"
	return _t("stat." + id, fallback)


static func _condition(text: String, c: Dictionary) -> String:
	if c.is_empty():
		return text
	if c.has("pool") and c.has("band_at_least"):
		text = _f("fx.cond.band_at_least", {"text": text, "pool": _pool(str(c["pool"])), "band": str(c["band_at_least"]).capitalize()})
	if c.has("pool") and c.has("band_at_most"):
		text = _f("fx.cond.band_at_most", {"text": text, "pool": _pool(str(c["pool"])), "band": str(c["band_at_most"]).capitalize()})
	if c.has("moving"):
		text = _f("fx.cond.moving" if c["moving"] else "fx.cond.not_moving", {"text": text})
	if c.has("firing"):
		text = _f("fx.cond.firing" if c["firing"] else "fx.cond.not_firing", {"text": text})
	if c.has("hp_below_pct"):
		text = _f("fx.cond.hp_below", {"text": text, "pct": c["hp_below_pct"]})
	if c.has("on_feature"):
		var names := PackedStringArray()
		for f: String in c["on_feature"]:
			names.append(_t("feature." + f, f.capitalize()))
		text = _f("fx.cond.on_feature", {"text": text, "features": _w("ab.or").join(names)})
	return text


static func _within(sel: Dictionary) -> String:
	return _f("fx.within", {"range": _num(sel["within"])}) if sel.get("within", -1) >= 0 else ""


static func _pool(name: String) -> String:
	return _t("pool." + name, name.capitalize())


static func _num(v: int) -> String:
	return Fixed.to_display(v)


static func _f(key: String, args: Dictionary) -> String:
	return _t(key, key).format(args)


## A single word or phrase by key, English table as fallback.
static func _w(key: String) -> String:
	return _t(key, key.get_slice(".", key.get_slice_count(".") - 1))


static func _t(key: String, fallback: String) -> String:
	var s := String(TranslationServer.translate(key))
	return fallback if s == key else s
