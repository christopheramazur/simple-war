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
	var out := {"id": "", "name": "", "kind": "", "radius": 0.0, "affects": "all", "element": ""}
	if b >= 0 and b < rules.fx.bundles.size():
		var bd: Dictionary = rules.fx.bundles[b]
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
		if bd["instant"]:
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
