class_name BattleOngoing
extends RefCounted
## What is going on in a battle that lasts (sw-l1su.88): bundle instances on
## squads (buffs, debuffs, and fields: auras whose effects reach the squads
## within a radius of their holder, such as a weather ring) and runtime
## terrain (walls, boulders, rime, brambles) with the time each has left.
## Read-only: it samples a BattleState (compact packed arrays, one per
## recorded playback frame) and turns a sample into plain dictionaries for
## the presentation to draw.

## sample_effects: [tick, then per instance: bundle, holder squad, applied, expires].
const EFFECT_STRIDE: int = 4
## sample_ground: [tick, then per overlay cell: cell, feature, expire tick, group, hp].
const GROUND_STRIDE: int = 5

## EffectRules instance id -> bundle index -> describe() result.
static var _cache: Dictionary = {}


static func sample_effects(st: BattleState) -> PackedInt64Array:
	var fx := st.effects
	var out := PackedInt64Array([st.tick])
	for f in fx.count():
		out.append_array([fx.bundle[f], fx.holder_squad[f], fx.applied[f], fx.expires[f]])
	return out


## `sample` (sample_effects) cut to the instances whose holder squad is in
## `holders` (squad ID -> anything): what a player may see (sw-l1su.94).
static func filter_effects(sample: PackedInt64Array, holders: Dictionary) -> PackedInt64Array:
	if sample.is_empty():
		return sample
	var out := PackedInt64Array([sample[0]])
	for o in range(1, sample.size(), EFFECT_STRIDE):
		if holders.has(int(sample[o + 1])):
			out.append_array(sample.slice(o, o + EFFECT_STRIDE))
	return out


## sample_readying: [tick, then per ability winding up: squad, ability
## index, since (tick it began), ready_at, target squad (-1), x, y (fixed;
## the aim of a point ability, else 0)] (sw-l1su.116, 2c tells).
const READY_STRIDE: int = 7
## sample_melee: [tick, then per squad held in melee: squad, the foe it is
## locked with] (sw-l1su.114; MeleeContact's lock columns).
const MELEE_STRIDE: int = 2
## Events drawn as marks on the battlefield and told in the log (sw-l1su.108,
## .113, .114, .116): playback entries carry them as "marks" [[frame, type,
## data]], fogged like squads.
const MARK_TYPES: Array[StringName] = [&"entry", &"target_lost", &"ability_hit", &"ability_missed", &"ability_landed",
	&"sidestep", &"shots_met", &"shot_warded", &"shot_reflected", &"ward_broken", &"shot_pierced",
	&"melee_contact", &"pushed", &"push_held", &"trigger", &"trigger_failed"]
## The data keys of a mark that name squads (what fog checks).
const MARK_SQUAD_KEYS: Array[String] = ["squad", "by", "foe", "target", "a", "b"]
## Events playback tells as they happen (callouts at the creature and the
## battle log, sw-iqz6.12): records carry them as "facts" [[frame, type,
## data]], fogged like marks, with the squads the viewer did not see that
## frame written as -1. Not drawn as marks, so they need no sound cue.
const FACT_TYPES: Array[StringName] = [&"strike", &"squad_damaged", &"squad_healed", &"unit_killed",
	&"squad_destroyed", &"effect_applied", &"effect_ended", &"effect_immune", &"ability_used",
	&"ability_fizzled", &"ability_interrupted", &"shield", &"move_used"]


## The per-frame sample keys of a playback record, each an Array of samples.
const FRAME_KEYS: Array[String] = ["ongoing", "ground", "readying", "melee", "arriving", "weather"]
## sample_arriving: [tick, then per switch-in in flight: squad, player, x, y
## (fixed: where it will land), entry tick] (sw-l1su.108).
const ARRIVE_STRIDE: int = 5


## Appends one frame's samples of `st` to `into` (FRAME_KEYS -> Array).
static func sample_frame(st: BattleState, into: Dictionary) -> void:
	for k: String in FRAME_KEYS:
		if not into.has(k):
			into[k] = []
	(into["ongoing"] as Array).append(sample_effects(st))
	(into["ground"] as Array).append(sample_ground(st))
	(into["readying"] as Array).append(sample_readying(st))
	(into["melee"] as Array).append(sample_melee(st))
	(into["arriving"] as Array).append(sample_arriving(st))
	(into["weather"] as Array).append(sample_weather(st))


## sample_weather (sw-l1su.39): [tick, weather index (-1 none), its last
## turn, the turn now]. Weather is public.
static func sample_weather(st: BattleState) -> PackedInt64Array:
	return PackedInt64Array([st.tick, int(st.field.get(ArenaField.K_WEATHER, -1)), int(st.field.get(ArenaField.K_UNTIL, -1)), st.turn])


## The weather of a sample (sample_weather): {"id", "name" (its bundle's),
## "turns_left" (counting this one)} or {} none.
static func weather(rules: BattleRules, sample: PackedInt64Array) -> Dictionary:
	if sample.size() < 4 or sample[1] < 0 or sample[1] >= rules.weather_ids.size():
		return {}
	var w := int(sample[1])
	var b := int(rules.weather_bundle[w]) if w < rules.weather_bundle.size() else -1
	var nm := String(rules.fx.bundles[b]["name"]) if b >= 0 and b < rules.fx.bundles.size() else String(rules.weather_ids[w]).capitalize()
	return {"id": String(rules.weather_ids[w]), "name": nm, "turns_left": maxi(int(sample[2] - sample[3]) + 1, 1) if sample[2] >= 0 else -1}


static func sample_arriving(st: BattleState) -> PackedInt64Array:
	var sq := st.squads
	var out := PackedInt64Array([st.tick])
	for row in sq.count():
		if sq.is_arriving(row) and sq.alive[row] > 0:
			out.append_array([sq.id_at(row), sq.player[row], sq.cx[row], sq.cy[row], sq.entry_tick[row]])
	return out


## `sample` (sample_arriving) cut to the switch-ins `view` shows in full:
## where an opponent's lands is not known before it enters.
static func filter_arriving(sample: PackedInt64Array, view: Perspective) -> PackedInt64Array:
	if sample.is_empty():
		return sample
	var out := PackedInt64Array([sample[0]])
	for o in range(1, sample.size(), ARRIVE_STRIDE):
		if view.full(sample[o + 1]):
			out.append_array(sample.slice(o, o + ARRIVE_STRIDE))
	return out


## The switch-ins of a sample (sample_arriving): [{"squad", "player", "at"
## (m), "left_s" (until it enters)}].
static func arriving(rules: BattleRules, sample: PackedInt64Array) -> Array:
	var out := []
	if sample.is_empty():
		return out
	for o in range(1, sample.size(), ARRIVE_STRIDE):
		out.append({"squad": int(sample[o]), "player": int(sample[o + 1]),
			"at": Vector2(sample[o + 2], sample[o + 3]) / float(Fixed.ONE),
			"left_s": maxf(float(sample[o + 4] - sample[0]) / rules.tps, 0.0)})
	return out


## Marks of `events` (SimEvents) with their playback frame (tick - first_tick
## + 1, clamped to [0, last]).
static func marks_of_log(events: Array, first_tick: int, last: int) -> Array:
	var out := []
	for e: SimEvent in events:
		var m := mark_of(clampi(e.tick - first_tick + 1, 0, last), e.type, e.data)
		if not m.is_empty():
			out.append(m)
	return out


## Facts of `events` (SimEvents), framed as marks_of_log does.
static func facts_of_log(events: Array, first_tick: int, last: int) -> Array:
	var out := []
	for e: SimEvent in events:
		var m := fact_of(clampi(e.tick - first_tick + 1, 0, last), e.type, e.data)
		if not m.is_empty():
			out.append(m)
	return out


## A fact for event type `type` at playback frame `frame`, or [] when
## playback does not tell that kind.
static func fact_of(frame: int, type: StringName, data: Dictionary) -> Array:
	return [frame, type, data] if FACT_TYPES.has(type) else []


## `fact` as `holders` (the squads seen that frame) may know it: [] when it
## names none of them, else a copy with the unseen squads written as -1.
static func fact_seen(fact: Array, holders: Dictionary) -> Array:
	if not mark_seen(fact, holders):
		return []
	var d: Dictionary = (fact[2] as Dictionary).duplicate()
	for k: String in MARK_SQUAD_KEYS:
		if d.has(k) and int(d[k]) >= 0 and not holders.has(int(d[k])):
			d[k] = -1
	return [fact[0], fact[1], d]


static func sample_readying(st: BattleState) -> PackedInt64Array:
	var t := st.abilities
	var out := PackedInt64Array([st.tick])
	for row in t.count():
		if t.ready_at[row] >= 0 and t.on[row] == 1:
			out.append_array([t.squad[row], t.ability[row], t.since[row], t.ready_at[row], t.target[row], t.tx[row], t.ty[row]])
	return out


static func sample_melee(st: BattleState) -> PackedInt64Array:
	var out := PackedInt64Array([st.tick])
	if st.rules.melee_reach < 0:
		return out
	var sq := st.squads
	for row in sq.count():
		if sq.is_active(row) and sq.alive[row] > 0 and MeleeContact.locked(st, row):
			out.append_array([sq.id_at(row), sq.lock_foe[row]])
	return out


## `sample` (sample_readying or sample_melee, `stride` ints an entry) cut to
## the entries whose first squad is in `holders`.
static func filter_rows(sample: PackedInt64Array, stride: int, holders: Dictionary) -> PackedInt64Array:
	if sample.is_empty():
		return sample
	var out := PackedInt64Array([sample[0]])
	for o in range(1, sample.size(), stride):
		if holders.has(int(sample[o])):
			out.append_array(sample.slice(o, o + stride))
	return out


## The wind-ups of a sample (sample_readying): [{"squad", "ability" (ID),
## "name", "share" (0..1 of the wind-up done), "left_s", "target", "point"
## (m, point abilities, else null)}].
static func readying(rules: BattleRules, sample: PackedInt64Array) -> Array:
	var out := []
	if sample.is_empty():
		return out
	var tick := sample[0]
	for o in range(1, sample.size(), READY_STRIDE):
		var ab := int(sample[o + 1])
		var total := maxi(int(sample[o + 3] - sample[o + 2]), 1)
		var done := clampi(int(tick - sample[o + 2]), 0, total)
		var pt: Variant = null
		if ab >= 0 and ab < rules.ab_ids.size() and (sample[o + 5] != 0 or sample[o + 6] != 0):
			pt = Vector2(sample[o + 5], sample[o + 6]) / float(Fixed.ONE)
		out.append({"squad": int(sample[o]), "ability": String(rules.ab_ids[ab]) if ab >= 0 and ab < rules.ab_ids.size() else "",
			"name": String(rules.ab_names[ab]) if ab >= 0 and ab < rules.ab_names.size() else "",
			"share": float(done) / total, "left_s": maxf(float(sample[o + 3] - tick) / rules.tps, 0.0),
			"target": int(sample[o + 4]), "point": pt})
	return out


## The melee holds of a sample (sample_melee): [{"squad", "foe"}].
static func melee(sample: PackedInt64Array) -> Array:
	var out := []
	for o in range(1, sample.size(), MELEE_STRIDE):
		out.append({"squad": int(sample[o]), "foe": int(sample[o + 1])})
	return out


## A mark for event `e` (a SimEvent's to_dict, or its type and data) at
## playback frame `frame`, or [] when it is not a drawn kind.
static func mark_of(frame: int, type: StringName, data: Dictionary) -> Array:
	return [frame, type, data] if MARK_TYPES.has(type) else []


## Whether `mark` names a squad in `holders` (fog).
static func mark_seen(mark: Array, holders: Dictionary) -> bool:
	var d: Dictionary = mark[2]
	for k: String in MARK_SQUAD_KEYS:
		if d.has(k) and holders.has(int(d[k])):
			return true
	return false


static func sample_ground(st: BattleState) -> PackedInt64Array:
	var out := PackedInt64Array([st.tick])
	var cells := st.terrain_overlay.keys()
	cells.sort()
	for cell: int in cells:
		var rec: Array = st.terrain_overlay[cell]
		out.append_array([cell, int(rec[1]), int(rec[4]), int(rec[0]), int(rec[3])])
	return out


## Bundle `b` of `rules` for drawing: {"id", "name", "kind" ("field",
## "buff", "debuff" or "" for one not worth drawing: instant), "radius" (m,
## fields), "affects" ("enemies", "allies" or "all"), "element" (a damage
## type it deals, "" none)}.
static func describe(rules: BattleRules, b: int) -> Dictionary:
	var key := rules.fx.get_instance_id()
	if not _cache.has(key):
		_cache[key] = {}
	var known: Dictionary = _cache[key]
	if known.has(b):
		return known[b]
	var out := {"id": "", "name": "", "kind": "", "radius": 0.0, "affects": "all", "element": "", "ward": 0.0, "reflect": false}
	if b >= 0 and b < rules.fx.bundles.size():
		var bd: Dictionary = rules.fx.bundles[b]
		# A ward it raises (sw-l1su.113): its reach and whether it reflects.
		var w: Dictionary = bd.get("ward", {})
		if not w.is_empty():
			out["ward"] = float(w.get("radius", 0)) / Fixed.ONE
			out["reflect"] = String(w.get("mode", "block")) == "reflect"
		out["id"] = bd["id"]
		out["name"] = bd["name"]
		var tags: PackedStringArray = bd["tags"]
		var harm := tags.has("debuff")
		var radius := 0.0
		for e: Dictionary in bd["effects"]:
			var sel: Dictionary = e["target"]
			var lasting: bool = e["when"] in ["while", "every"]
			if lasting and not sel.is_empty() and int(sel["within"]) > 0:
				radius = maxf(radius, float(sel["within"]) / Fixed.ONE)
				var s := String(sel["select"])
				out["affects"] = "enemies" if s == "enemies" else ("allies" if s == "allies" else "all")
			if int(e["dtype"]) >= 0 and String(out["element"]).is_empty():
				var dt := String(rules.fx.damage_types[int(e["dtype"])]) if int(e["dtype"]) < rules.fx.damage_types.size() else ""
				out["element"] = "" if dt == "kinetic" else dt
			if e["op"] == "damage" and e["when"] == "every" and sel.is_empty():
				harm = true
			if e["op"] == "modify" and int(e["amount"]) < 0 and not tags.has("buff"):
				harm = true
		out["radius"] = radius
		# A status (sw-l1su.21) gets an icon; a weather's bundle, which every
		# squad holds while it lasts, is drawn once as the weather overlay.
		out["status"] = tags.has("status")
		if bd["instant"] or rules.weather_bundle.has(b):
			out["kind"] = ""
		elif radius > 0.0 or tags.has("field"):
			out["kind"] = "field"
		else:
			out["kind"] = "debuff" if harm else "buff"
	known[b] = out
	return out


## The effects of a sample (sample_effects) worth drawing: [{"squad",
## "bundle", "name", "kind", "radius", "affects", "element", "left_s" (-1:
## lasts the battle), "share" (0..1 of its time left; 1 when lasting)}],
## in sample order.
static func effects(rules: BattleRules, sample: PackedInt64Array) -> Array:
	var out := []
	if sample.is_empty():
		return out
	var tick := sample[0]
	for o in range(1, sample.size(), EFFECT_STRIDE):
		var d := describe(rules, int(sample[o]))
		if String(d["kind"]).is_empty():
			continue
		var expires := sample[o + 3]
		var total := maxi(int(expires - sample[o + 2]), 1)
		var left := int(expires - tick)
		var it := d.duplicate()
		it["squad"] = int(sample[o + 1])
		it["bundle"] = int(sample[o])
		it["left_s"] = -1.0 if expires < 0 else maxf(float(left) / rules.tps, 0.0)
		it["share"] = 1.0 if expires < 0 else clampf(float(left) / total, 0.0, 1.0)
		out.append(it)
	return out


## The runtime terrain of a sample (sample_ground), one entry per group of
## cells: [{"feature" (ID), "cells" (PackedInt64Array), "left_s" (-1:
## lasts), "hp" (0 unbreakable)}], groups in first-cell order.
static func ground(rules: BattleRules, sample: PackedInt64Array) -> Array:
	var out := []
	if sample.is_empty():
		return out
	var tick := sample[0]
	var at := {}
	for o in range(1, sample.size(), GROUND_STRIDE):
		var feature := int(sample[o + 1])
		var group := int(sample[o + 3])
		var gk := "%d:%d" % [group, feature] if group >= 0 else "c%d" % sample[o]
		if not at.has(gk):
			at[gk] = out.size()
			var expire := int(sample[o + 2])
			out.append({"feature": String(rules.feature_ids[feature]) if feature < rules.feature_ids.size() else "",
				"cells": PackedInt64Array(), "hp": int(sample[o + 4]),
				"left_s": -1.0 if expire < 0 else maxf(float(expire - tick) / rules.tps, 0.0)})
		var g: Dictionary = out[at[gk]]
		var cells: PackedInt64Array = g["cells"]
		cells.append(sample[o])
		g["cells"] = cells
	return out
