class_name ArenaCreatures
extends RefCounted
## Creature Arena (sw-l1su.11; arena 01 §3.3, gap G1): every creature template
## compiles into a one-unit squad template, so the creature is the unit and
## "the squad fainted" is "the creature fainted". The rows are appended after
## the core units and squads, so no core template index moves and core
## battles hash as before with the arena package loaded.
##
## A creature borrows its `unit`'s movement and defence; its hp is its own.
## Its damaging moves fire in battle through the strike op (ArenaMoveFire,
## sw-mg7p); when none can fire, its body's weapon is its Basic attack. Its
## "strike" (first damaging move) names its attack on the team preview.
## A creature without a `unit` is not compiled and cannot enter a battle.

const DEFAULT_SIGHT_M: int = 40
## A grade the creature does not give (arena 06 §3).
const MID_GRADE: int = 3
## A creature starts fresh: Stamina above its Neutral, which it runs down.
const STAMINA_START_PCT: int = 90
const STAMINA_NEUTRAL_PCT: int = 60
## Pace classes by body run speed (m/s), when a creature gives none.
const FAST_RUN_MPS := 8.0
const SLOW_RUN_MPS := 4.0


static func compile(r: BattleRules, t: TemplateTable, ids: PackedStringArray, mv: Dictionary, df: Dictionary, wp: Dictionary, ab: Dictionary) -> void:
	var jt := judgement(t) if not ids.is_empty() else {}
	for tid in ids:
		var v := t.values_of(tid)
		for mid: String in v.get("moves", []):
			if t.has(mid) and not r.move_info.has(mid):
				var m := t.values_of(mid)
				r.move_info[mid] = {"name": str(m.get("name", mid)), "element": str(m.get("element", "")),
					"class": str(m.get("class", ""))}
				if t.kind_of(mid) == "move":
					ArenaMoveFire.compile_move(r, r.move_info[mid], m)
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
		if v.has("demolish_per_s"):
			uv["demolish_per_s"] = v["demolish_per_s"]
		if v.has("size_class"):
			uv["size_class"] = v["size_class"]
		var ui := BattleUnitProfiles.compile_unit(r, tid, uv, mv, df, wp)
		r.ut_matchup[ui] = matchups(r, types_of(v))
		var sv := {
			"name": v.get("name", tid), "value": int(v["value"]),
			"sight": v.get("sight", DEFAULT_SIGHT_M),
			"formation": {"shape": "blob", "spacing": 2},
			"members": [{"unit": tid, "count": 1}],
			"keywords": ["creature", "pace_" + pace_of(t, v), "el_" + str(v.get("element", ""))] + Array(v.get("keywords", [])),
			"abilities": v.get("abilities", []),
		}
		var arch := archetype_of(t, v)
		_temperament(sv, v, arch, jt)
		# Learnable abilities (sw-l1su.99) come last, so the default list keeps
		# its order and indices; they spawn only when a loadout names them.
		var learn := PackedStringArray()
		var abl: Array = (sv["abilities"] as Array).duplicate()
		for a: String in v.get("learnable", []):
			if not abl.has(a):
				abl.append(a)
				learn.append(a)
		sv["abilities"] = abl
		var st := r.squad_ids.size()
		BattleSquadProfiles.compile_squad(r, t, tid, sv, {tid: ui}, ab)
		if not learn.is_empty():
			var only := PackedInt64Array()
			for a in learn:
				if ab.has(a):
					only.append(int(ab[a]))
			r.sq_learn_only[st] = only
		var moves := PackedStringArray(v.get("moves", []))
		r.creature_of[st] = {"id": tid, "element": str(v.get("element", "")), "types": types_of(v), "value": int(v["value"]),
			"moves": moves, "strike": _strike(r, moves), "fire_moves": ArenaMoveFire.fire_moves(r, moves),
			"attack": int(v.get("attack", ArenaStrike.BASE_STAT)), "defence": int(v.get("defence", ArenaStrike.BASE_STAT)),
			"archetype": str(v.get("archetype", "")), "simpl": grades(v), "training": int(v.get("training", MID_GRADE))}


## The creature's types (arena 04 §2.3): its element, then its element2 if any.
static func types_of(v: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in ["element", "element2"]:
		var el := str(v.get(k, ""))
		if not el.is_empty() and not out.has(el):
			out.append(el)
	return out


## Base matchup percent per damage type against a creature of `types`
## (sw-l1su.17, arena 04 R2.3.1): the product of the chart's single matchups,
## divided by 100 each time. Chart values are 0, 50, 100 or 200, so every
## product is whole and an immunity in either slot makes the whole thing 0.
static func matchups(r: BattleRules, types: PackedStringArray) -> PackedInt64Array:
	var out := PackedInt64Array()
	for dt in r.damage_types:
		var p := 100
		var row: Dictionary = r.arena_chart.get(dt, {})
		for t in types:
			p = p * int(row.get(t, ArenaFormula.NEUTRAL)) / ArenaFormula.NEUTRAL
		out.append(p)
	return out


## A creature's pace class (sw-l1su.71): its own `pace`, else from its
## body's run speed: FAST_RUN_MPS or more is fast, SLOW_RUN_MPS or less slow.
## Its squad carries the keyword pace_<class>, and el_<element>, for effect
## selectors (fields that favour the slow, or one element).
static func pace_of(t: TemplateTable, v: Dictionary) -> String:
	if v.has("pace"):
		return str(v["pace"])
	var body := str(v.get("unit", ""))
	if not t.has(body):
		return "medium"
	var mv := str(t.values_of(body).get("movement", ""))
	var run := float(t.values_of(mv).get("run", 6)) if t.has(mv) else 6.0
	return "fast" if run >= FAST_RUN_MPS else ("slow" if run <= SLOW_RUN_MPS else "medium")


## The creature's archetype values (arena 06 §2), or {} when it names none.
static func archetype_of(t: TemplateTable, v: Dictionary) -> Dictionary:
	var a := str(v.get("archetype", ""))
	return t.values_of(a) if not a.is_empty() and t.has(a) and t.kind_of(a) == "archetype" else {}


## The package's judgement table (the first "judgement" template by ID), or {}.
static func judgement(t: TemplateTable) -> Dictionary:
	var ids := Array(t.ids())
	ids.sort()
	for id: String in ids:
		if t.kind_of(id) == "judgement":
			return t.values_of(id)
	return {}


## The creature's SIMPL grades (1-5; MID_GRADE where it gives none).
static func grades(v: Dictionary) -> Dictionary:
	var g: Dictionary = v.get("simpl", {})
	var out := {}
	for k: String in ["stamina", "instinct", "morale", "prowess"]:
		out[k] = clampi(int(g.get(k, MID_GRADE)), 1, 5)
	return out


## Squad values from the creature's temperament (sw-l1su.58, arena 06 §3):
## its archetype's maneuver and evolution join its abilities (after its own,
## so its active ability stays first); its archetype names its Legend
## archetype; its SIMPL grades set Stamina (capacity, recovery, a fresh
## start above Neutral), Morale (start and Neutral) and fire discipline;
## its archetype's behaviours are its squad's.
static func _temperament(sv: Dictionary, v: Dictionary, arch: Dictionary, jt: Dictionary) -> void:
	var abl: Array = (sv["abilities"] as Array).duplicate()
	for k: String in ["maneuver", "evolution"]:
		if arch.has(k) and not abl.has(arch[k]):
			abl.append(arch[k])
	sv["abilities"] = abl
	if arch.has("legend"):
		sv["legend_archetype"] = arch["legend"]
	if arch.has("behaviours"):
		sv["behaviours"] = arch["behaviours"]
	if jt.is_empty() or not v.has("simpl"):
		return
	var g := grades(v)
	var s: int = g["stamina"] - 1
	var m: int = g["morale"] - 1
	sv["pools"] = {
		"stamina": {"capacity": int(jt["stamina_capacity"][s]), "start_pct": STAMINA_START_PCT,
			"neutral_pct": STAMINA_NEUTRAL_PCT, "drift_pct_per_s": "%d.%d" % [int(jt["stamina_recovery_tenths"][s]) / 10, int(jt["stamina_recovery_tenths"][s]) % 10]},
		"morale": {"start_pct": int(jt["morale_pct"][m]), "neutral_pct": int(jt["morale_pct"][m])},
	}
	sv["fire"] = {"discipline_pct": int(jt["discipline_pct"][g["prowess"] - 1])}


## The creature's first move that deals damage (not a support move), or "".
static func _strike(r: BattleRules, moves: PackedStringArray) -> String:
	for mid in moves:
		if r.move_info.has(mid) and r.move_info[mid]["class"] != "support":
			return mid
	return ""
