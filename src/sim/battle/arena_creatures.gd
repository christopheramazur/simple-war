class_name ArenaCreatures
extends RefCounted
## Creature Arena (sw-l1su.11; arena 01 §3.3, gap G1): every creature template
## compiles into a one-unit squad template, so the creature is the unit and
## "the squad fainted" is "the creature fainted". The rows are appended after
## the core units and squads, so no core template index moves and core
## battles hash as before with the arena package loaded.
##
## Moves do not run in the sim yet (the strike op is sw-l1su.16). Until then a
## creature borrows its `unit`'s movement, defence and weapon; its hp is its
## own. The borrowed weapon stands for the creature's first damaging move
## (its "strike"), which is the move revealed when it fires (ArenaPreview).
## A creature without a `unit` is not compiled and cannot enter a battle.

const DEFAULT_SIGHT_M: int = 40


static func compile(r: BattleRules, t: TemplateTable, ids: PackedStringArray, mv: Dictionary, df: Dictionary, wp: Dictionary, ab: Dictionary) -> void:
	for tid in ids:
		var v := t.values_of(tid)
		for mid: String in v.get("moves", []):
			if t.has(mid) and not r.move_info.has(mid):
				var m := t.values_of(mid)
				r.move_info[mid] = {"name": str(m.get("name", mid)), "element": str(m.get("element", "")),
					"class": str(m.get("class", ""))}
		var body := str(v.get("unit", ""))
		if body.is_empty():
			continue
		if not t.has(body) or t.kind_of(body) != "unit":
			r.errors.append("creature '%s': unit '%s' is not a unit template" % [tid, body])
			continue
		var uv := t.values_of(body).duplicate(true)
		uv["name"] = v.get("name", tid)
		uv["hp"] = v["hp"]
		uv["tags"] = []  # one unit: never a leader
		if v.has("demolish"):
			uv["demolish"] = v["demolish"]
		if v.has("size_class"):
			uv["size_class"] = v["size_class"]
		var ui := BattleUnitProfiles.compile_unit(r, tid, uv, mv, df, wp)
		var sv := {
			"name": v.get("name", tid), "value": int(v["value"]),
			"sight": v.get("sight", DEFAULT_SIGHT_M),
			"formation": {"shape": "blob", "spacing": 2},
			"members": [{"unit": tid, "count": 1}],
			"keywords": ["creature"],
			"abilities": v.get("abilities", []),
		}
		var st := r.squad_ids.size()
		BattleSquadProfiles.compile_squad(r, t, tid, sv, {tid: ui}, ab)
		var moves := PackedStringArray(v.get("moves", []))
		r.creature_of[st] = {"id": tid, "element": str(v.get("element", "")), "value": int(v["value"]),
			"moves": moves, "strike": _strike(r, moves),
			"attack": int(v.get("attack", ArenaStrike.BASE_STAT)), "defence": int(v.get("defence", ArenaStrike.BASE_STAT))}


## The creature's first move that deals damage (not a support move), or "".
static func _strike(r: BattleRules, moves: PackedStringArray) -> String:
	for mid in moves:
		if r.move_info.has(mid) and r.move_info[mid]["class"] != "support":
			return mid
	return ""
