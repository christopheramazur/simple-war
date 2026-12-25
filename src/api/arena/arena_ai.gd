class_name ArenaAI
extends RefCounted
## The arena AI handler's choices before and between turns (sw-l1su.104,
## .78, .79, .35): each creature's loadout and the side's leads at preview,
## when to switch, and the landing-window target. Its numbers are the
## package's `handler_ai` template (defs/handler_ai.json, doctrine()), so a
## controller profile can carry them; this file is pure reading and scoring.
##
## What it may know: its own lineup, and of the foe only the public team
## sheet (creature kinds, so their element, role and pace) and what is on
## the field. Never the foe's loadout or its lead order: the foe sheet is
## read as a sorted set. Every choice is deterministic: ties go to roster
## order, and the one random mode (random_loadout) hashes seed and key.
##
## Doctrine blocks (all optional; the defaults below apply):
## - switch: the HP thresholds are the side's controller profile's
##   (ArenaMatch.tuning: switch_below_pct, switch_into_pct); below_pct_delta
##   moves the first for a format (1v1 switches later), matchup_below_pm (also switch out a
##   creature whose matchup against the foes on the field is under this, in
##   log2 steps in permille: -1000 is one resisted side), matchup_gain_pm (only for one at least
##   this much better), matchup_min_hp_pct (the bench creature's HP share for
##   a matchup switch).
## - leads: matchup, field_fit (permille weights), role {role: bonus permille}.
## - loadout: own_pm (a creature's own abilities), repeat_pm (each further
##   pick of one class), area_per_extra_foe_pm, charge_pm (lost if hit),
##   once_pm (one charge), reach_mismatch_pm (a foe-aimed move that falls
##   short of where the creature fights from, fight_distance),
##   classes {class: [library kinds]}, roles {role: {class: weight}},
##   cast_order [classes]: the loadout's priority order (fighting freely tries
##   it in this order, so the conditional calls come first).
## - targeting: landing_within_m (a foe still landing from the bench within
##   reach plus this is fought first).
## - temperament: guard_max_training (order_for; 0 off).
## - formats: format ID -> overrides of the blocks above.

const DEFAULTS := {
	"switch": {"below_pct_delta": 0, "matchup_below_pm": -99000, "matchup_gain_pm": 99000,
		"matchup_min_hp_pct": 50},
	"leads": {"matchup": 1000, "field_fit": 1000, "role": {}},
	"loadout": {"own_pm": 1000, "repeat_pm": 1000, "area_per_extra_foe_pm": 0, "charge_pm": 1000, "once_pm": 1000,
		"reach_mismatch_pm": 1000, "classes": {}, "roles": {}, "cast_order": []},
	"targeting": {"landing_within_m": -1.0, "burst_centre": false, "burst_error_pm": 1000,
		"ground_within_m": -1.0},
	"temperament": {"guard_max_training": 0},
	"fields": {"min_fit_pm": -99000},
}
## Loadout modes (the tournament's --loadouts).
const DEFAULT := "default"
const PICK := "ai"
const RANDOM := "random"

static var _doc_cache: Dictionary = {}


## The values of the package's first handler_ai template by ID (ArenaHandler
## reads its battle params from it too), or {}.
static func handler_values(t: TemplateTable) -> Dictionary:
	var ids := Array(t.ids())
	ids.sort()
	for id: String in ids:
		if t.kind_of(id) == "handler_ai" and not t.is_abstract(id):
			return t.values_of(id)
	return {}


## The doctrine for format `fmt`: the package's first handler_ai template
## by ID over DEFAULTS, with its `formats[fmt]` overrides on top, and handler
## `h`'s trait doctrine laid over that by its dial (sw-l1su.33,
## ArenaHandler.dial_block). Without a trait it is the plain doctrine.
static func doctrine(fmt: String = "", h: ArenaHandler = null) -> Dictionary:
	if h != null and not h.trait_doctrine().is_empty():
		var tk := "%d|%s|%s|%d" % [BattleCatalog.arena().loader.templates.get_instance_id(), fmt, h.trait_id, h.assist]
		if _doc_cache.has(tk):
			return _doc_cache[tk]
		var plain := doctrine(fmt)
		var over: Dictionary = h.trait_doctrine()
		var traited := plain.duplicate(true)
		for block: String in over:
			if plain.has(block) and over[block] is Dictionary:
				traited[block] = ArenaHandler.dial_block(plain[block], over[block], h.assist)
		_doc_cache[tk] = traited
		return traited
	var t := BattleCatalog.arena().loader.templates
	var ck := "%d|%s" % [t.get_instance_id(), fmt]
	if _doc_cache.has(ck):
		return _doc_cache[ck]
	var src := handler_values(t)
	var out := {}
	for block: String in DEFAULTS:
		var d: Dictionary = (DEFAULTS[block] as Dictionary).duplicate(true)
		d.merge(src.get(block, {}), true)
		if not fmt.is_empty():
			d.merge(((src.get("formats", {}) as Dictionary).get(fmt, {}) as Dictionary).get(block, {}), true)
		out[block] = d
	if _doc_cache.size() > 16:
		_doc_cache.clear()
	_doc_cache[ck] = out
	return out


# --- matchups ------------------------------------------------------------------------

## log2 of a chart value: 2000 -> 1, 1000 -> 0, 500 -> -1, 0 -> -2.
static func _steps(pm: int) -> float:
	if pm <= 0:
		return -2.0
	return log(float(pm) / 1000.0) / log(2.0)


## How creature kind `id` fares against the foe kinds `foes` by element: the
## mean of what it deals (log2 of the chart) less the mean of what it takes.
static func matchup(chart: Dictionary, id: String, foes: PackedStringArray) -> float:
	if foes.is_empty():
		return 0.0
	var t := BattleCatalog.arena().loader.templates
	var el := String(t.values_of(id).get("element", ""))
	var s := 0.0
	for f in foes:
		var fe := String(t.values_of(f).get("element", ""))
		s += _steps(ArenaFormula.type_multiplier(chart, el, fe)) - _steps(ArenaFormula.type_multiplier(chart, fe, el))
	return s / foes.size()


static func chart() -> Dictionary:
	return ArenaFormula.compile_chart(BattleCatalog.arena().loader.templates)


# --- loadouts (sw-l1su.104) -------------------------------------------------------------

## The library kind of ability `id` ("mv_<element>_<kind>"), else "".
static func library_kind(id: String) -> String:
	if not id.begins_with("mv_"):
		return ""
	var parts := id.split("_")
	return parts[parts.size() - 1] if parts.size() >= 3 else ""


## The class of ability `id` (doctrine loadout.classes for a library move;
## else read from its tags and bundle): damage, buff, support, control,
## breaker, field or ground.
static func ability_class(id: String, doc: Dictionary) -> String:
	var kind := library_kind(id)
	var classes: Dictionary = doc["loadout"].get("classes", {})
	if not kind.is_empty():
		for c: String in classes:
			if (classes[c] as Array).has(kind):
				return c
	var t := BattleCatalog.arena().loader.templates
	var v := t.values_of(id)
	var tags: Array = v.get("tags", [])
	if tags.has("breaker"):
		return "breaker"
	if tags.has("field"):
		return "field"
	if tags.has("aim_landing"):
		return "ground"
	var ops := {}
	for e: Dictionary in t.values_of(String(v.get("bundle", ""))).get("effects", []):
		ops[String(e.get("op", ""))] = true
	if ops.has("strike") or ops.has("damage"):
		return "damage"
	if ops.has("heal"):
		return "support"
	if ops.has("place_terrain"):
		return "ground"
	if ops.has("order"):
		return "control"
	var act: Dictionary = v.get("activation", {})
	if tags.has("aim_self") or String(act.get("targeting", "self")) == "self" or String(act.get("affects", "")) == "allies":
		return "buff"
	return "control"


## Total strike power of ability `id` (every strike in its bundle) and its element.
static func _power(id: String) -> Array:
	var t := BattleCatalog.arena().loader.templates
	var p := 0
	var el := ""
	for e: Dictionary in t.values_of(String(t.values_of(id).get("bundle", ""))).get("effects", []):
		if String(e.get("op", "")) == "strike":
			p += int(e.get("power", 0))
			el = String(e.get("element", el))
	return [p, el]


## The worth of bringing ability `id` on creature kind `cid` against the foe
## kinds `foes`, in format with `active` creatures a side, before the
## repeat discount (permille-scaled float; higher is better).
static func ability_value(id: String, cid: String, foes: PackedStringArray, active: int, doc: Dictionary, ch: Dictionary) -> float:
	var t := BattleCatalog.arena().loader.templates
	var cv := t.values_of(cid)
	var v := t.values_of(id)
	var lo: Dictionary = doc["loadout"]
	var cls := ability_class(id, doc)
	var role := String(cv.get("role", ""))
	var weights: Dictionary = (lo.get("roles", {}) as Dictionary).get(role, {})
	var w := float(weights.get(cls, 500)) / 1000.0
	var act: Dictionary = v.get("activation", {})
	var val := 1.0
	if cls == "damage":
		var pe := _power(id)
		var power := float(pe[0])
		if power <= 0.0:
			power = 18.0  # harm over time or a damaging field: a fair standard hit
		var el := String(pe[1]) if not String(pe[1]).is_empty() else String(cv.get("element", ""))
		var mult := 0.0
		for f in foes:
			mult += float(ArenaFormula.type_multiplier(ch, el, String(t.values_of(f).get("element", "")))) / 1000.0
		mult = mult / foes.size() if not foes.is_empty() else 1.0
		if el == String(cv.get("element", "")):
			mult *= 1.25
		var cd := maxf(float(act.get("cooldown_s", 3)), 3.0)
		val = power / 30.0 * mult * (0.5 + 0.5 * 3.0 / cd)
		if float(act.get("radius", 0)) > 0.0:
			val *= 1.0 + float(lo["area_per_extra_foe_pm"]) / 1000.0 * float(maxi(active - 1, 0))
		if (act.get("lose_on", []) as Array).size() > 0:
			val *= float(lo["charge_pm"]) / 1000.0
		if int(act.get("charges", 0)) > 0:
			val *= float(lo["once_pm"]) / 1000.0
	elif cls == "field":
		val = 0.6 + 0.4 * _field_fit(id, PackedStringArray([cid]), foes, 1)
	# A move aimed at a foe that reaches less far than the creature fights
	# from is seldom cast fighting freely (it does not close in for it).
	if cls in ["damage", "control", "breaker"] and _move_reach(act) < fight_distance(cid) - 1.0:
		val *= float(lo["reach_mismatch_pm"]) / 1000.0
	if (cv.get("abilities", []) as Array).has(id):
		val *= float(lo["own_pm"]) / 1000.0
	return maxf(val * w, 0.0)


## How far from a foe an aimed ability lands (m): its range plus its burst
## radius, or for one centred on itself its radius.
static func _move_reach(act: Dictionary) -> float:
	var targeting := String(act.get("targeting", "self"))
	if targeting == "self":
		return float(act.get("radius", 0)) if float(act.get("radius", 0)) > 0.0 else 999.0
	return float(act.get("range", 0)) + float(act.get("radius", 0))


## How far creature kind `cid` stands from the foe it fights (m): the near
## edge of its archetype's band of its weapon's reach, else its reach.
static func fight_distance(cid: String) -> float:
	var t := BattleCatalog.arena().loader.templates
	var cv := t.values_of(cid)
	var unit := String(cv.get("unit", ""))
	var weapon := String(t.values_of(unit).get("weapon", "")) if t.has(unit) else ""
	var reach := float(t.values_of(weapon).get("range", 4)) if t.has(weapon) else 4.0
	var band: Array = ArenaCreatures.archetype_of(t, cv).get("band_pct", [])
	return reach * float(band[0]) / 100.0 if band.size() == 2 else reach


## The AI's loadout for creature kind `cid` against the foe kinds `foes`:
## up to DataSchema.LOADOUT_MAX of its learnable() abilities, greedy by
## ability_value with each class discounted by repeat_pm per earlier pick,
## then its own abilities first in their order and library moves in the
## doctrine's cast order. Deterministic.
static func pick_loadout(cid: String, foes: PackedStringArray, active: int, fmt: String = "", h: ArenaHandler = null) -> PackedStringArray:
	var doc := doctrine(fmt, h)
	var ch := chart()
	var pool := BattleCatalog.arena().learnable(cid)
	var scored := []
	for i in pool.size():
		scored.append([ability_value(pool[i], cid, foes, active, doc, ch), i, ability_class(pool[i], doc)])
	var picked := []
	var per_class := {}
	var repeat := float(doc["loadout"]["repeat_pm"]) / 1000.0
	while picked.size() < mini(DataSchema.LOADOUT_MAX, pool.size()):
		var best := -1
		var best_v := -1.0
		for j in scored.size():
			var row: Array = scored[j]
			if picked.has(row):
				continue
			var v: float = row[0] * pow(repeat, int(per_class.get(row[2], 0)))
			if v > best_v:
				best_v = v
				best = j
		if best < 0:
			break
		picked.append(scored[best])
		per_class[scored[best][2]] = int(per_class.get(scored[best][2], 0)) + 1
	# Its own abilities first, in the designer's order (a signature move such
	# as Hushclaw's Unweave is what its kit is built around), then library
	# moves in the doctrine's cast order.
	var order: Array = doc["loadout"].get("cast_order", [])
	var own: Array = BattleCatalog.arena().loader.templates.values_of(cid).get("abilities", [])
	picked.sort_custom(func(a: Array, b: Array) -> bool:
		var oa := own.find(pool[a[1]])
		var ob := own.find(pool[b[1]])
		if (oa >= 0) != (ob >= 0):
			return oa >= 0
		if oa >= 0:
			return oa < ob
		var ra := order.find(a[2])
		var rb := order.find(b[2])
		if ra != rb:
			return ra < rb
		return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out := PackedStringArray()
	for row: Array in picked:
		out.append(pool[row[1]])
	return out


## A random loadout for creature kind `cid` (the tournament's balance runs:
## every learnable move gets fielded): LOADOUT_MAX distinct learnable
## abilities drawn by a hash of `seed_value` and `key`, in drawn order.
static func random_loadout(cid: String, seed_value: int, key: String) -> PackedStringArray:
	var pool := BattleCatalog.arena().learnable(cid)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["arena_random_loadout", seed_value, key, cid])
	var out := PackedStringArray()
	while out.size() < mini(DataSchema.LOADOUT_MAX, pool.size()):
		var j := rng.randi_range(0, pool.size() - 1)
		out.append(pool[j])
		pool.remove_at(j)
	return out


## A full loadout for creature kind `cid` drawn by `seed_value` (the recruit
## window's Random lineup, sw-mv0m.2): its own abilities, then library moves up
## to DataSchema.LOADOUT_MAX. Each is drawn with a chance that follows its worth
## (ability_value against no foe in particular, every class discounted by
## repeat_pm for each pick of it), so a creature comes with other moves each
## time and still with moves that suit it. Deterministic.
static func drawn_loadout(cid: String, seed_value: int, active: int, fmt: String = "") -> PackedStringArray:
	var doc := doctrine(fmt)
	var ch := chart()
	var catalog := BattleCatalog.arena()
	var out := catalog.default_loadout(cid).slice(0, DataSchema.LOADOUT_MAX)
	var pool := catalog.learnable(cid)
	var repeat := float(doc["loadout"]["repeat_pm"]) / 1000.0
	var per_class := {}
	for id: String in out:
		var cls := ability_class(id, doc)
		per_class[cls] = int(per_class.get(cls, 0)) + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["arena_drawn_loadout", seed_value, cid])
	while out.size() < mini(DataSchema.LOADOUT_MAX, pool.size()):
		var left := PackedStringArray()
		var weights := PackedInt64Array()
		var total := 0
		for id: String in pool:
			if out.has(id):
				continue
			var worth := ability_value(id, cid, PackedStringArray(), active, doc, ch)
			var w := maxi(roundi(worth * pow(repeat, int(per_class.get(ability_class(id, doc), 0))) * 1000.0), 1)
			left.append(id)
			weights.append(w)
			total += w
		var roll := rng.randi_range(0, total - 1)
		var at := 0
		while roll >= weights[at]:
			roll -= weights[at]
			at += 1
		var cls := ability_class(left[at], doc)
		per_class[cls] = int(per_class.get(cls, 0)) + 1
		out.append(left[at])
	return out


# --- leads (sw-l1su.78) -------------------------------------------------------------------

## What a field or ally-wide buff does for whom: {"pace_fast", "pace_slow"}
## (+1 helped, -1 hindered, 0 untouched: read from the sign of its movement
## changes), "boost" (elements that hit harder or move faster in it),
## "weaken" (elements resisted in it), "allies" (it helps only its side).
static func field_profile(id: String) -> Dictionary:
	var t := BattleCatalog.arena().loader.templates
	var v := t.values_of(id)
	var out := {"pace_fast": 0, "pace_slow": 0, "boost": PackedStringArray(), "weaken": PackedStringArray(),
		"allies": String((v.get("activation", {}) as Dictionary).get("affects", "")) == "allies"}
	for e: Dictionary in t.values_of(String(v.get("bundle", ""))).get("effects", []):
		var stat := String(e.get("stat", ""))
		var amount := int(e.get("amount", 0))
		var tags: Array = (e.get("target", {}) as Dictionary).get("tags", [])
		if stat == "movement.walk":
			for p: String in ["pace_fast", "pace_slow"]:
				if tags.has(p):
					out[p] = signi(amount)
			for tag: String in tags:
				if tag.begins_with("el_") and amount > 0 and not (out["boost"] as PackedStringArray).has(tag.substr(3)):
					(out["boost"] as PackedStringArray).append(tag.substr(3))
		elif stat.begins_with("defense.resist_pct."):
			var el := stat.get_slice(".", 2)
			var into: PackedStringArray = out["boost"] if amount < 0 else out["weaken"]
			if not into.has(el):
				into.append(el)
		elif stat == "weapon.modes.*.damage" and amount > 0:
			for tag: String in tags:
				if tag.begins_with("el_") and not (out["boost"] as PackedStringArray).has(tag.substr(3)):
					(out["boost"] as PackedStringArray).append(tag.substr(3))
	return out


## Whether ability `id` is a field or ally-wide buff worth reading at preview.
static func _is_field(id: String) -> bool:
	var v := BattleCatalog.arena().loader.templates.values_of(id)
	var tags: Array = v.get("tags", [])
	return tags.has("field") or (tags.has("aim_self") and String((v.get("activation", {}) as Dictionary).get("affects", "")) == "allies")


## How well the field of ability `id` suits the leads `mine` against the
## foe sheet `foes` with `active` on the field: + for each lead it helps
## (by pace or element), - for each it hinders; a field that touches
## either side also counts the foes it would touch, at their share of the
## sheet times `active`. Roughly -2 .. +2.
static func _field_fit(id: String, mine: PackedStringArray, foes: PackedStringArray, active: int) -> float:
	var t := BattleCatalog.arena().loader.templates
	var fp := field_profile(id)
	var s := 0.0
	var fit := func(cid: String) -> float:
		var cv := t.values_of(cid)
		var x := 0.0
		var pace := "pace_" + String(cv.get("pace", "medium"))
		if fp.has(pace):
			x += float(fp[pace])
		var el := String(cv.get("element", ""))
		if (fp["boost"] as PackedStringArray).has(el):
			x += 0.5
		if (fp["weaken"] as PackedStringArray).has(el):
			x -= 0.5
		return x
	for c in mine:
		s += fit.call(c)
	if fp["allies"]:
		s += 0.5 * mine.size()  # a buff for its own side only
	elif not foes.is_empty():
		var f := 0.0
		for c in foes:
			f += fit.call(c)
		s -= f / foes.size() * active
	return s / maxf(float(mine.size()), 1.0)


## The score of leading `leads` (creature kinds) against the foe sheet.
static func lead_score(leads: PackedStringArray, foes: PackedStringArray, active: int, doc: Dictionary, ch: Dictionary) -> float:
	var t := BattleCatalog.arena().loader.templates
	var ld: Dictionary = doc["leads"]
	var roles: Dictionary = ld.get("role", {})
	var s := 0.0
	for c in leads:
		s += matchup(ch, c, foes) * float(ld["matchup"]) / 1000.0
		s += float(roles.get(String(t.values_of(c).get("role", "")), 0)) / 1000.0
		for a: String in t.values_of(c).get("abilities", []):
			if _is_field(a):
				s += _field_fit(a, leads, foes, active) * float(ld["field_fit"]) / 1000.0
	return s


## `team` (creature kinds in roster order) reordered so its best `active`
## leads against the foe sheet `foes` come first (lead_score over every
## choice of `active`; ties to the earliest in roster order), the rest after
## in roster order.
static func pick_leads(team: PackedStringArray, foes: PackedStringArray, active: int, fmt: String = "", h: ArenaHandler = null) -> PackedStringArray:
	var n := team.size()
	if active <= 0 or n <= active:
		return team.duplicate()
	var doc := doctrine(fmt, h)
	var ch := chart()
	var set := foes.duplicate()
	set.sort()
	var best: Array = []
	var best_s := -INF
	for combo: Array in _choose(n, active):
		var leads := PackedStringArray()
		for i: int in combo:
			leads.append(team[i])
		var s := lead_score(leads, set, active, doc, ch)
		if s > best_s + 0.0001:
			best_s = s
			best = combo
	var out := PackedStringArray()
	for i: int in best:
		out.append(team[i])
	for i in n:
		if not best.has(i):
			out.append(team[i])
	return out


## Every choice of `k` indices of `n`, in lexicographic order.
static func _choose(n: int, k: int) -> Array:
	var out := []
	var idx := []
	for i in k:
		idx.append(i)
	while true:
		out.append(idx.duplicate())
		var i := k - 1
		while i >= 0 and idx[i] == n - k + i:
			i -= 1
		if i < 0:
			break
		idx[i] += 1
		for j in range(i + 1, k):
			idx[j] = idx[j - 1] + 1
	return out


# --- in battle (sw-l1su.79, .35, .64) -------------------------------------------------------
## Each reads the battle through one seat's BattleView (sw-4upn.2): its own
## side in full, and only the foes it knows of.

## The order the handler gives creature `key` this turn, by its temperament
## (sw-l1su.64): fight freely ({"type": AUTO}), which a drilled creature is
## held to (the same order again adds insistence nerve, ArenaJudgement); but
## a creature that balked last turn with training at or under
## temperament.guard_max_training guards its nearest ally on the field
## instead (a passive order it will obey, so it fights beside the ally
## rather than falling back to its edge). Its own ability calls go on.
static func order_for(v: BattleView, key: String) -> Dictionary:
	var auto := {"type": ArenaMatch.AUTO}
	var cap := int(doctrine(v.format_id, v.handler())["temperament"]["guard_max_training"])
	if cap < 1 or String(v.reading(key).get("obey", "")) != "balks":
		return auto
	var t := BattleCatalog.arena().loader.templates
	if int(t.values_of(String(v.creature(key)["creature"])).get("training", 3)) > cap:
		return auto
	var me := v.pos(key)
	var ally := ""
	var best := INF
	for c: Dictionary in v.own_on_field():
		if c["key"] != key and me.distance_to(v.pos(c["key"])) < best:
			best = me.distance_to(v.pos(c["key"]))
			ally = c["key"]
	return auto if ally.is_empty() else {"type": ArenaMatch.GUARD, "target": ally}



## The foe on the field that is still landing from the bench (it cannot act
## yet) or landed in the turn just played, nearest `key` within its reach plus
## targeting.landing_within_m, or "". A switch-in lands and recovers within
## its own turn, before the foe's handler can answer, so the next turn's
## first ticks are the window to catch it (the landing-window kills of
## 09-tournament-workshop.md). A landing is public: everyone sees it.
static func landing_target(v: BattleView, key: String) -> String:
	var within := float(doctrine(v.format_id, v.handler())["targeting"]["landing_within_m"])
	if within < 0.0:
		return ""
	var me := v.pos(key)
	var reach := v.reach_m(key) + within
	var best := ""
	var best_d := INF
	for c: Dictionary in v.landing_foes():
		var d := me.distance_to(v.pos(c["key"]))
		if d <= reach and d < best_d:
			best_d = d
			best = c["key"]
	return best


## Whether creature `key` (of the view's seat) should cast its field `id` now
## (sw-l1su.115): the field's fit (_field_fit) for its side's creatures on the
## field against the foes on the field, x1000, at least the doctrine's
## fields.min_fit_pm. A time-bending field that would speed the foe's slow
## creatures and slow its own fast partner is held.
static func field_worth(v: BattleView, key: String, id: String) -> bool:
	var floor_pm := int(doctrine(v.format_id, v.handler())["fields"]["min_fit_pm"])
	if floor_pm <= -99000:
		return true
	var mine := PackedStringArray()
	for c: Dictionary in v.own_on_field():
		mine.append(String(c["creature"]))
	var foes := _kinds(v.foes_on_field())
	if mine.is_empty():
		mine.append(String(v.creature(key)["creature"]))
	return _field_fit(id, mine, foes, foes.size()) * 1000.0 >= float(floor_pm)


## Whether creature `key` (of the view's seat) places terrain or a wall now
## (sw-l1su.79): only when its nearest foe on the field is within its weapon
## reach plus the doctrine's targeting.ground_within_m (negative: always).
## A 1v1 mirror whose creatures walled the space between them stood off to
## the turn limit.
static func ground_now(v: BattleView, key: String) -> bool:
	var within := float(doctrine(v.format_id, v.handler())["targeting"]["ground_within_m"])
	if within < 0.0:
		return true
	return v.nearest_foe_m(key) <= v.reach_m(key) + within


## The reach (m) of a follow-up strike creature `key` holds ready that needs
## a state it is in now (an ability with requires_tag, such as Burrow Strike
## from underground; sw-l1su.119), else 0: it closes to strike.
static func closing_reach(v: BattleView, key: String) -> float:
	var t := BattleCatalog.arena().loader.templates
	for info: Dictionary in v.abilities(key):
		if not info["ready"]:
			continue
		if String((t.values_of(String(info["id"])).get("activation", {}) as Dictionary).get("requires_tag", "")).is_empty():
			continue
		return maxf(float(info["range"]) - 0.5, 0.5)
	return 0.0


## How far off (percent, signed) creature `key` judges an area's size when
## it aims a burst this turn (sw-l1su.117, the AI half of sw-l1su.62): the
## ruleset's fire.lead_error_pct for its Instinct grade, times the
## doctrine's burst_error_pm, times a value in -1..1 from the sim's fixed
## aim pattern picked by the turn and the squad, so it needs no dice.
static func burst_error_pct(v: BattleView, key: String) -> int:
	var st := v.state()
	var r := st.rules
	if r.lead_error_pct.is_empty():
		return 0
	var sid := v.sid(key)
	var row := st.squads.row_of(sid)
	var info: Dictionary = r.creature_of.get(st.squads.tmpl[row], {})
	var g := clampi(int((info.get("simpl", {}) as Dictionary).get("instinct", ArenaCreatures.MID_GRADE)), 1, r.lead_error_pct.size())
	var pat := ProjectileSystem.PATTERN
	var aim: int = clampi(pat[posmod(st.turn * 7 + sid * 5 + 3, pat.size())], -2000, 2000)
	var scale := int(doctrine(v.format_id, v.handler())["targeting"]["burst_error_pm"])
	return r.lead_error_pct[g - 1] * aim / 2000 * scale / 1000


## Where creature `key` (of the view's seat) centres a burst of `radius` m aimed at
## foe `target` (sw-l1su.117): the spot that catches the most foes on the
## field by its own judgement of the radius (burst_error_pct: a dull
## creature over- or underestimates it), among the target and the midpoints
## between the target and each other foe it thinks it can catch with it;
## ties to the target. A misjudged midpoint can catch neither. Within
## `reach` m of the creature, else the target's position.
static func burst_point(v: BattleView, key: String, target: String, radius: float, reach: float) -> Vector2:
	var at := v.pos(target)
	if radius <= 0.0 or not bool(doctrine(v.format_id, v.handler())["targeting"]["burst_centre"]):
		return at
	var judged := radius * float(100 + burst_error_pct(v, key)) / 100.0
	var foes: Array[Vector2] = []
	for c: Dictionary in v.foes_on_field():
		foes.append(v.pos(c["key"]))
	var me := v.pos(key)
	var best := at
	var best_n := 0
	for p: Vector2 in foes:
		if p.distance_to(at) <= 0.01:
			continue
		if p.distance_to(at) > 2.0 * judged:
			continue
		var mid := at.lerp(p, 0.5)
		if me.distance_to(mid) > reach:
			continue
		var n := 0
		for q: Vector2 in foes:
			if q.distance_to(mid) <= judged:
				n += 1
		if n > best_n:
			best_n = n
			best = mid
	var n_at := 0
	for q: Vector2 in foes:
		if q.distance_to(at) <= judged:
			n_at += 1
	return best if best_n > n_at else at


## How creature `key` fares against the foes on the field now (matchup()
## over their kinds; 0 with none).
static func field_matchup(v: BattleView, key: String, ch: Dictionary) -> float:
	return matchup(ch, String(v.creature(key)["creature"]), _kinds(v.foes_on_field()))


## The creature kinds of lineup entries `cs`.
static func _kinds(cs: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for c: Dictionary in cs:
		out.append(String(c["creature"]))
	return out


## The handler's voluntary switch for the view's seat this turn: {"out": key,
## "in": key, "why": "hurt" or "matchup"} or {}. Hurt: its most hurt field
## creature under its profile's switch_below_pct (plus the doctrine's
## below_pct_delta) for its healthiest bench creature at or over
## switch_into_pct. Matchup: else a field creature whose field_matchup is under
## matchup_below_pm for the bench creature (at or over matchup_min_hp_pct) with
## the best matchup, at least matchup_gain_pm better.
static func plan_switch(v: BattleView) -> Dictionary:
	var sw: Dictionary = doctrine(v.format_id, v.handler())["switch"]
	var tune := v.tuning()
	var below := int(tune["switch_below_pct"]) + int(sw["below_pct_delta"])
	var into_pct := int(tune["switch_into_pct"])
	var worst := {}
	var best := {}
	var bench := []
	for c: Dictionary in v.own_lineup():
		if c["fainted"]:
			continue
		var pct := 100 * int(c["hp"]) / maxi(int(c["hp_max"]), 1)
		if c["on_field"]:
			if int(c["slot"]) >= 1 and pct < below and (worst.is_empty() or pct < worst["pct"]):
				worst = {"pct": pct, "key": c["key"]}
		else:
			bench.append({"pct": pct, "key": c["key"]})
			if pct >= into_pct and (best.is_empty() or pct > best["pct"]):
				best = {"pct": pct, "key": c["key"]}
	if not worst.is_empty() and not best.is_empty():
		return {"out": worst["key"], "in": best["key"], "why": "hurt"}
	if int(sw["matchup_below_pm"]) <= -99000 or bench.is_empty():
		return {}
	var ch := chart()
	var out := {}
	for c: Dictionary in v.own_lineup():
		if c["on_field"] and int(c["slot"]) >= 1 and not c["fainted"]:
			var mu := field_matchup(v, c["key"], ch)
			if mu < float(sw["matchup_below_pm"]) / 1000.0 and (out.is_empty() or mu < out["mu"]):
				out = {"key": c["key"], "mu": mu}
	if out.is_empty():
		return {}
	var into := {}
	for b: Dictionary in bench:
		if int(b["pct"]) < int(sw["matchup_min_hp_pct"]):
			continue
		var mu := field_matchup(v, b["key"], ch)
		if mu >= float(out["mu"]) + float(sw["matchup_gain_pm"]) / 1000.0 and (into.is_empty() or mu > into["mu"]):
			into = {"key": b["key"], "mu": mu}
	if into.is_empty():
		return {}
	return {"out": out["key"], "in": into["key"], "why": "matchup"}
