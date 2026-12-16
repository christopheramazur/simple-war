class_name ArenaHandler
extends RefCounted
## The "arena_handler" battle process (sw-4upn.4): what one seat's handler and
## its creatures decide each turn, data-driven by the seat's controller
## profile (its battle section's params: tuning_from), which the seat's
## ProfileController makes (ProfileController.arena_handler). Any seat
## can run it: the AI's every turn, the human's when it plays itself
## (autoplay), and the human's ordered creatures for their judgement and
## their own ability calls.
##
## It decides from the seat's BattleView only, and changes nothing. Its
## results are plain data the match applies: the script entries to give the
## battle, each creature's reading (ArenaJudgement), the creatures' memory
## (insistence: remember) and the lines for the turn notes. The match owns
## that memory (it is saved and shown); the process only says what it becomes.
##
## The parts:
## - judge / remember: a creature's reading of its order (ArenaJudgement) and
##   how insistence counts on from it.
## - own_call / free_use: a creature fighting freely uses one of its
##   abilities when it sees a use and its pools allow (sw-l1su.70, .71).
## - prefers / rank_foes / preferred_foe / trap_near: what the creature aims at.
## - orders (an ordered seat) and commands (a seat playing itself: its
##   creatures fight freely, forced fills and at most one switch, ArenaAI).
## - fills (an ordered seat's forced fills and switch), landing_spot (where
##   a switch-in lands) and prepare (leads and loadouts at preview).

## Features a breaker's sweep clears (traps), and the roles the "casters"
## preference picks out.
const TRAP_FEATURES: Array[String] = ["scree", "rime", "bramble", "cinder_bed", "static_ground", "dust_drift",
	"murk", "caltrops", "rot_mire", "mirage", "glass_field"]
const CASTER_ROLES: Array[String] = ["support", "controller", "disruptor"]

## The handler params a profile may set, with their fallback defaults
## (today's values). The package's handler_ai template carries the same keys
## as data, and defaults() reads them from there (sw-4upn.8).
## heal_below_pct: the AI heals an ally below this share of its HP.
## buff_within_m: the AI buffs itself or its side when a foe is this close (m).
## switch_below_pct / switch_into_pct: the AI switches a creature out below
## the first share of its HP, for a bench creature with at least the second.
## low_hp_pct / field_within_m: a creature's own call (sw-l1su.71): an ability
## tagged low_hp waits until under low_hp_pct; a field or a buff centred on
## itself goes up when a foe is this close (m).
## repeat_max: how many times a team may repeat a creature.
const DEFAULTS: Dictionary = {"heal_below_pct": 60, "buff_within_m": 18.0,
	"switch_below_pct": 35, "switch_into_pct": 60, "low_hp_pct": 40,
	"field_within_m": 45.0, "repeat_max": 2}

## The trait dial's range (percent): 0 plays as if there were no trait, 100
## as written; up to 150 pushes past it (arena 03 §3.8, assist).
const ASSIST_MAX := 150
## At or above this strength a trait's switches (bools, names: burst_centre,
## a placement bundle, a fire policy) are on; below it they are off.
const ASSIST_SWITCH := 50
const _PCT_KEYS: Array[String] = ["heal_below_pct", "switch_below_pct", "switch_into_pct", "low_hp_pct"]

## The controller_profile template this process was made from.
var profile_id: String = ""
## Its battle params (DEFAULTS's keys), its trait's over them by the dial.
var params: Dictionary = {}
## Its handler trait (sw-l1su.33): the handler_trait template ID ("" none),
## its values, and the strength dial (assist, percent).
var trait_id: String = ""
var trait_values: Dictionary = {}
var assist: int = 100


## A process playing by battle `params_in` (a controller profile's battle
## section params; DEFAULTS's keys, the rest ignored) over the
## defaults, with handler trait `trait_in` (a handler_trait template ID;
## "" or unknown: none) laid over them at strength `assist_in` (percent).
## ProfileController.arena_handler makes it for a seat's profile.
func _init(params_in: Dictionary = {}, id: String = "", trait_in: String = "", assist_in: int = 100) -> void:
	profile_id = id
	params = tuning_from(params_in)
	var t := BattleCatalog.arena().loader.templates
	if not trait_in.is_empty() and t.has(trait_in) and t.kind_of(trait_in) == "handler_trait":
		trait_id = trait_in
		trait_values = t.values_of(trait_in)
		assist = clampi(assist_in, 0, ASSIST_MAX)
		params = with_trait(params, trait_values.get("params", {}), assist)


## Whether this handler plays a trait (at a strength above 0).
func has_trait() -> bool:
	return not trait_id.is_empty() and assist > 0


## The trait's doctrine overrides (handler_ai blocks; ArenaAI.doctrine scales
## them by assist over the format's doctrine), or {} without a trait.
func trait_doctrine() -> Dictionary:
	return trait_values.get("doctrine", {}) if has_trait() else {}


## The trait's utility weights (arena 03 §3.7 mult) at this strength
## (CreatureUtility.trait_multiplier), or {} without a trait. Kept for the
## utility scorer; the threshold AI plays by params and doctrine.
func trait_mults() -> Dictionary:
	var out := {}
	if has_trait():
		var m: Dictionary = trait_values.get("mult", {})
		for k: String in m:
			out[k] = CreatureUtility.trait_multiplier(int(m[k]), assist)
	return out


## What this seat's creatures are placed with (a workshop squad patch:
## bundle, fire_policy; ArenaScenario), or {} without a trait or below
## ASSIST_SWITCH on the dial (a stat bundle is all or nothing).
func placement_patch() -> Dictionary:
	var out := {}
	if not has_trait():
		return out
	var st: Dictionary = trait_values.get("stats", {})
	if assist >= ASSIST_SWITCH:
		for k: String in ["bundle", "fire_policy"]:
			if st.has(k):
				out[k] = String(st[k])
	return out


## Handler params `base` with a trait's `over` laid on at strength `strength`
## (dial per key; percents clamped to 0..100, distances to >= 0,
## repeat_max to >= 1). Keys not in DEFAULTS are ignored.
static func with_trait(base: Dictionary, over: Dictionary, strength: int) -> Dictionary:
	var out := base.duplicate()
	for k: String in over:
		if not out.has(k):
			continue
		var v: Variant = dial(out[k], over[k], strength)
		if out[k] is float:
			out[k] = maxf(float(v), 0.0)
		elif k in _PCT_KEYS:
			out[k] = clampi(int(v), 0, 100)
		else:
			out[k] = maxi(int(v), 1 if k == "repeat_max" else 0)
	return out


## Value `to` at strength `strength` (percent) from `from`: from + (to -
## from) * strength / 100, in whole numbers (a float in thousandths, so the
## result is the same everywhere); the type follows `from` (an int stays an
## int). A bool, a string or anything else is `to` at ASSIST_SWITCH and up.
static func dial(from: Variant, to: Variant, strength: int) -> Variant:
	var num := func(x: Variant) -> bool: return x is int or x is float
	if not (num.call(from) and num.call(to)):
		return to if strength >= ASSIST_SWITCH else from
	if from is int and (to is int or float(to) == float(int(to))):
		return int(from) + CreatureUtility.div_round((int(to) - int(from)) * strength, 100)
	var a := roundi(float(from) * 1000.0)
	var b := roundi(float(to) * 1000.0)
	var r := a + CreatureUtility.div_round((b - a) * strength, 100)
	return float(r) / 1000.0 if from is float else roundi(float(r) / 1000.0)


## Doctrine block `base` with a trait's `over` laid on by the dial, key by key
## (nested blocks such as loadout.roles in turn; a key `base` lacks counts
## from 0, or is set at ASSIST_SWITCH when not a number).
static func dial_block(base: Dictionary, over: Dictionary, strength: int) -> Dictionary:
	var out := base.duplicate(true)
	for k: String in over:
		var b: Variant = base.get(k)
		if over[k] is Dictionary:
			out[k] = dial_block(b if b is Dictionary else {}, over[k], strength)
		elif b == null:
			var zero: Variant = 0 if over[k] is int else (0.0 if over[k] is float else null)
			if zero == null:
				if strength >= ASSIST_SWITCH:
					out[k] = over[k]
			else:
				out[k] = dial(zero, over[k], strength)
		else:
			out[k] = dial(b, over[k], strength)
	return out


## The handler params the package plays by when a profile sets none: DEFAULTS,
## each key the package's handler_ai template gives (its value, typed as the
## default is) over.
static func defaults() -> Dictionary:
	var out := DEFAULTS.duplicate()
	var src := ArenaAI.handler_values(BattleCatalog.arena().loader.templates)
	for k: String in DEFAULTS:
		if src.has(k):
			out[k] = float(src[k]) if DEFAULTS[k] is float else int(src[k])
	return out


## Battle `params_in` over defaults(), each taking its default's type; keys
## not in DEFAULTS are ignored.
static func tuning_from(params_in: Dictionary) -> Dictionary:
	var out := defaults()
	for k: String in params_in:
		if out.has(k):
			out[k] = float(params_in[k]) if out[k] is float else int(params_in[k])
	return out


## The process of controller profile `id` (its seat's ProfileController's
## arena_handler; an unknown profile plays the defaults).
static func for_profile(id: String) -> ArenaHandler:
	return ProfileController.new(0, BattleCatalog.arena().profile_values(id)).arena_handler()


# --- a seat's turn ------------------------------------------------------------

## An ordered seat's creature entries this turn (the human's): each creature
## on the field judges its order in `wants` (squad key -> order; none: AUTO)
## and carries any ability use the order names ("ability": {"none": true}
## holds one back); a creature fighting freely makes its own call. Returns
## {"entries", "readings" (key -> reading), "memory" (key -> remember()),
## "notes" (Array of lines)}.
func orders(v: BattleView, wants: Dictionary) -> Dictionary:
	var out := _result()
	for c: Dictionary in v.own_on_field():
		var key := String(c["key"])
		var want: Dictionary = wants.get(key, {"type": ArenaMatch.AUTO})
		var o := _judged(v, key, want, "", out)
		if o.is_empty():
			continue
		# An ability chosen for it (or held back with "none"); a creature
		# fighting freely makes its own call (sw-l1su.70).
		if want.has("ability") and want["ability"] is Dictionary:
			if not (want["ability"] as Dictionary).get("none", false):
				_use(v, o, want["ability"], out["notes"], false)
		elif String(want.get("type", ArenaMatch.AUTO)) == ArenaMatch.AUTO:
			own_call(v, o, out["notes"])
		(out["entries"] as Array).append(o)
	return out


## A seat playing itself (the AI's, or the human's under autoplay): each
## creature on the field fights by its temperament (ArenaAI.order_for),
## judged, and makes its own ability call; forced slots take the healthiest
## bench creature; else at most one voluntary switch by the handler's
## doctrine (ArenaAI.plan_switch: badly hurt, or losing its matchup). The
## result as orders() gives it.
func commands(v: BattleView) -> Dictionary:
	var out := _result()
	var human := v.player == ArenaMatch.HUMAN
	var whose := "Your " if human else "The opponent's "
	var given := []
	for c: Dictionary in v.own_on_field():
		var key := String(c["key"])
		# Its order by its temperament (ArenaAI.order_for, sw-l1su.64): fight
		# freely, or guard an ally after a balk.
		var o := _judged(v, key, ArenaAI.order_for(v, key), whose, out)
		if not o.is_empty():
			given.append(o)
	for o: Dictionary in given:
		own_call(v, o, out["notes"])
	var entries: Array = out["entries"]
	entries.append_array(given)
	var who := "You" if human else "The opponent"
	var s := "" if human else "s"
	var sent := {}
	for slot: int in v.forced_slots():
		var into := _healthiest_bench(v, sent)
		if not into.is_empty():
			sent[into] = true
			entries.append(_landing(v, {"handler": v.player, "type": "switch", "slot": slot, "in": into}, landing_spot(v)))
			(out["notes"] as Array).append("%s send%s in %s." % [who, s, v.name_of(into)])
	if not sent.is_empty():
		return out
	# A voluntary switch by the handler's doctrine (ArenaAI.plan_switch,
	# sw-l1su.35): a badly hurt creature, or one losing its matchup.
	var sw := ArenaAI.plan_switch(v)
	if sw.is_empty():
		return out
	var leaving := String(sw["out"])
	(out["notes"] as Array).append("%s recall%s %s for %s." % [who, s, v.name_of(leaving), v.name_of(sw["in"])])
	entries.append(_landing(v, {"handler": v.player, "type": "switch", "slot": int(v.creature(leaving)["slot"]), "in": String(sw["in"])},
		landing_spot(v, leaving)))
	return out


## An ordered seat's switch entries this turn (the human's): each field slot
## a faint emptied (forced_slots) takes `wanted[slot]` when that is a bench
## creature it may send, else the first on its bench in roster order (arena
## 01 §2.8, the timeout default), landing at `wanted["at_<slot>"]`; then
## `switch` ({} or {"slot", "in", "at"}) unless a fill already sends it.
## Forced fills are free of the one-switch limit.
static func fills(v: BattleView, wanted: Dictionary, switch: Dictionary) -> Array:
	var entries := []
	var sent := {}
	for slot: int in v.forced_slots():
		var into := String(wanted.get(slot, ""))
		if not _can_send(v, into, sent):
			into = _first_bench(v, sent)
		if not into.is_empty():
			sent[into] = true
			entries.append(_landing(v, {"handler": v.player, "type": "switch", "slot": slot, "in": into}, wanted.get("at_%d" % slot)))
	if not switch.is_empty() and not sent.has(String(switch["in"])):
		entries.append(_landing(v, {"handler": v.player, "type": "switch", "slot": int(switch["slot"]), "in": String(switch["in"])},
			switch.get("at")))
	return entries


## How the handler readies its side at preview (sw-l1su.78, .104), before
## the first turn: its leads chosen against the foe's public sheet
## (ArenaAI.pick_leads; `leads` false keeps roster order) and each
## creature's loadout by `loadout_mode` (ArenaAI.DEFAULT: its own abilities;
## PICK: ArenaAI.pick_loadout against the foe sheet; RANDOM: drawn by the
## seed). Returns {"team": the lineup in its new order, "loadouts": creature
## key -> ability ids (a key missing: its own abilities)}; the match applies it.
static func prepare(v: BattleView, loadout_mode: String = ArenaAI.PICK, leads: bool = true) -> Dictionary:
	var foe_sheet := v.foe_sheet()
	var team := v.own_team()
	if leads:
		team = ArenaAI.pick_leads(team, foe_sheet, v.active(), v.format_id, v.handler())
	var keys := v.own_keys()
	var loadouts := {}
	for i in team.size():
		match loadout_mode:
			ArenaAI.PICK:
				loadouts[keys[i]] = ArenaAI.pick_loadout(team[i], foe_sheet, v.active(), v.format_id, v.handler())
			ArenaAI.RANDOM:
				loadouts[keys[i]] = ArenaAI.random_loadout(team[i], v.seed_value, keys[i])
	return {"team": team, "loadouts": loadouts}


## Where the seat's handler lands a switch-in (sw-l1su.72): in the place of
## the creature it recalls (`out`), or for a fill beside its creatures still
## on the field, pulled into its deploy arc; null (the slot's stand) when it
## has none on the field. The newcomer takes up the fight where it is, as a
## switch-in takes its slot's place in a turn-based battle.
static func landing_spot(v: BattleView, out: String = "") -> Variant:
	var at := Vector2(-1, -1)
	if not out.is_empty() and v.creature(out)["on_field"]:
		at = v.pos(out)
	else:
		var n := 0
		var sum := Vector2.ZERO
		for c: Dictionary in v.own_on_field():
			sum += v.pos(c["key"])
			n += 1
		if n == 0:
			return null
		at = sum / n
	var arc := v.deploy_arc()
	var r: float = arc["radius"]
	if r <= 0.0:
		return null
	var c: Vector2 = arc["centre"]
	if at.distance_to(c) > r - 1.0:
		at = c + (at - c).normalized() * (r - 1.0)
	var field: Vector2 = arc["field"]
	at = Vector2(clampf(roundf(at.x), 0.0, field.x - 1.0), clampf(roundf(at.y), 0.0, field.y - 1.0))
	return at if v.in_deploy_arc(at) else null


func _result() -> Dictionary:
	return {"entries": [], "readings": {}, "memory": {}, "notes": []}


## Creature `key` judges order `want` into `out` (its reading, its memory,
## its line with `prefix`); the entry to give, a copy ({} none).
func _judged(v: BattleView, key: String, want: Dictionary, prefix: String, out: Dictionary) -> Dictionary:
	# The creature judges its order (ArenaJudgement): obedience, its
	# archetype's intent and how its SIMPL pools fuzz it.
	var rd := judge(v, key, want)
	out["readings"][key] = rd
	out["memory"][key] = remember(v, key, want, rd)
	if not String(rd["say"]).is_empty():
		(out["notes"] as Array).append(prefix + String(rd["say"]))
	# The reading keeps the order alone; an ability rides on a copy.
	var o: Dictionary = rd["entry"]
	return {} if o.is_empty() else o.duplicate(true)


## A switch entry `e` landing at `at` (Vector2 m inside the seat's deploy
## arc; null or outside: the slot's stand).
static func _landing(v: BattleView, e: Dictionary, at: Variant) -> Dictionary:
	if at is Vector2 and v.in_deploy_arc(at):
		e["x"] = roundi((at as Vector2).x)
		e["y"] = roundi((at as Vector2).y)
	return e


## The seat's bench creature with the most HP not in `taken` (and not still
## arriving), or "".
static func _healthiest_bench(v: BattleView, taken: Dictionary) -> String:
	var best := ""
	var best_hp := -1
	for c: Dictionary in v.own_lineup():
		if not c["on_field"] and not c["fainted"] and not c.get("arriving", false) and not taken.has(c["key"]) and int(c["hp"]) > best_hp:
			best_hp = int(c["hp"])
			best = c["key"]
	return best


## The first creature on the seat's bench in roster order not in `taken`, or "".
static func _first_bench(v: BattleView, taken: Dictionary = {}) -> String:
	for c: Dictionary in v.own_lineup():
		if not c["on_field"] and not c["fainted"] and not taken.has(c["key"]):
			return c["key"]
	return ""


## Whether `key` is one of the seat's creatures on the bench, alive, not in `taken`.
static func _can_send(v: BattleView, key: String, taken: Dictionary) -> bool:
	if not v.own_keys().has(key) or taken.has(key):
		return false
	var c := v.creature(key)
	return not c["on_field"] and not c["fainted"]


# --- judgement and memory -------------------------------------------------------

## Creature `key`'s reading of order `want` this turn (ArenaJudgement.judge).
func judge(v: BattleView, key: String, want: Dictionary) -> Dictionary:
	return ArenaJudgement.judge(v, key, want)


## The creature's memory after its reading `rd` of order `want`:
## {"insistence": turns running it balked at the order its handler keeps
## giving (0: none, start again), "last_order": the order as insistence
## compares it (ArenaJudgement.order_key)}.
static func remember(v: BattleView, key: String, want: Dictionary, rd: Dictionary) -> Dictionary:
	var k := ArenaJudgement.order_key(want)
	var n := 0
	if String(rd.get("obey", "")) == "balks":
		n = (v.insistence(key) + 1) if v.last_order(key) == k else 1
	return {"insistence": n, "last_order": k}


# --- a creature's own ability call (sw-l1su.55, .70, .71) ----------------------

## A creature fighting freely uses one of its active abilities when it sees
## a use and its pools allow (spends_freely). Its abilities are tried in its
## loadout's order, its priority (sw-l1su.71), and the first with a use the
## battle takes goes on entry `o` (its "abilities"), with a line in `notes`.
## One tagged low_hp waits until it is under the profile's low_hp_pct of its
## HP; a field it already holds is not cast again. True when one went.
func own_call(v: BattleView, o: Dictionary, notes: Array) -> bool:
	var key := String(o["squad"])
	for info: Dictionary in v.abilities(key):
		if not info["ready"] or not v.spends_freely(key, info):
			continue
		if (info["tags"] as PackedStringArray).has("low_hp") and v.hp_pct(key) >= int(params["low_hp_pct"]):
			continue
		if info["field"] and info["held"]:
			continue
		var use := free_use(v, key, info)
		if use.is_empty():
			continue
		use["id"] = info["id"]
		if _use(v, o, use, notes, true):
			return true
	return false


## Adds ability use `use` to entry `o` when the battle takes it (the seat's
## BattleView.ability_use), with a line in `notes`; true when added. One that
## cannot go is dropped, named in `notes` for the human's own orders unless
## `quiet`.
func _use(v: BattleView, o: Dictionary, use: Dictionary, notes: Array, quiet: bool) -> bool:
	var key := String(o["squad"])
	var r := v.ability_use(o, use)
	var info: Dictionary = r["info"]
	var who := v.name_of(key)
	var human := v.player == ArenaMatch.HUMAN
	if not String(r["why"]).is_empty():
		if human and not quiet:
			notes.append("%s: %s not used (%s)" % [who, String(info.get("name", use.get("id", "ability"))), r["why"]])
		return false
	o["abilities"] = r["abilities"]
	var on := String(use.get("target", ""))
	notes.append("%s %s uses %s%s." % ["Your" if human else "The opponent's", who, info["name"],
		"" if on.is_empty() or on == key or info["aim"] == "self" else " on %s" % v.name_of(on)])
	return true


## What a creature's own call does with ability `info` now ({} no use, else a
## use as an order's "ability"): heal the most hurt ally under heal_below_pct;
## buff when a foe is near (a field or a buff centred on itself when one is
## within field_within_m; a taunt or howl centred on itself when one is within
## its radius); a trap on the foes' landing ground when they have a creature
## on the bench and it is in reach; a breaker on the foe holding a field
## (then a buff) in reach, or a trap near it; else strike, burst or place
## terrain on its preferred foe in reach (rank_foes), or with no preferences
## the foe it would hurt most (the element chart).
func free_use(v: BattleView, key: String, info: Dictionary) -> Dictionary:
	var tags: PackedStringArray = info["tags"]
	var act: Dictionary = v.templates().values_of(String(info["id"])).get("activation", {})
	# A follow-up strike from a state it is in (Burrow Strike from underground,
	# sw-l1su.119) is cast on approach at the nearest foe: it goes off when the
	# creature, closing in (ArenaAI.closing_reach), comes in reach.
	if ArenaAI.closing_reach(v, key) > 0.0 and not String(act.get("requires_tag", "")).is_empty():
		var prey := nearest_foe(v, key)
		return {} if prey.is_empty() else {"target": prey, "approach": true}
	var targeting := String(act.get("targeting", "self"))
	var reach := float(info["range"]) + float(info["radius"])
	match String(info["aim"]):
		"ally":
			var target := _most_hurt_ally(v)
			if target.is_empty() and v.nearest_foe_m(key) <= float(params["buff_within_m"]):
				target = key
			if target.is_empty() or _is_heal(v, String(info["id"])) and target == key and v.hp_pct(key) >= int(params["heal_below_pct"]):
				return {}
			return {"target": target}
		"self":
			var near := v.nearest_foe_m(key)
			if targeting == "point":
				var affects := String(act.get("affects", "all"))
				if near > (float(info["radius"]) if affects == "enemies" else float(params["field_within_m"])):
					return {}
			elif info["field"]:
				if near > float(params["field_within_m"]):
					return {}
				if not ArenaAI.field_worth(v, key, String(info["id"])):
					return {}
			elif not tags.has("low_hp") and near > maxf(float(params["buff_within_m"]), v.reach_m(key) + 4.0):
				return {}
			return {"target": key}
	if tags.has("aim_landing"):
		var p := v.landing_point(key)
		if p.x < 0.0 or not v.foe_has_bench() or v.pos(key).distance_to(p) > float(info["range"]):
			return {}
		return {"x": roundi(p.x), "y": roundi(p.y)}
	if tags.has("breaker"):
		var holder := field_holder(v, key, reach)
		if not holder.is_empty():
			return {"target": holder}
		if targeting == "point":
			var trap := trap_near(v, key, float(info["range"]))
			return {} if trap.x < 0.0 else {"x": roundi(trap.x), "y": roundi(trap.y)}
	# Terrain and walls only once the fight is close (ArenaAI.ground_now,
	# sw-l1su.79): two creatures walling a standoff never meet.
	if String(info["aim"]) == "ground" and not ArenaAI.ground_now(v, key):
		return {}
	var target := ArenaAI.landing_target(v, key)
	if not target.is_empty() and v.pos(key).distance_to(v.pos(target)) <= reach:
		return {"target": target}
	target = ""
	if not prefers(v, key).is_empty():
		var ranked := rank_foes(v, key, ability_element(v, String(info["id"])), reach)
		target = ranked[0] if not ranked.is_empty() else ""
	else:
		target = _best_foe(v, key, String(info["id"]))
		if not target.is_empty() and v.pos(key).distance_to(v.pos(target)) > reach:
			target = ""
	if target.is_empty():
		return {}
	# A burst is centred to catch more than one foe, by the creature's own
	# judgement of its size (ArenaAI.burst_point, sw-l1su.117).
	if targeting == "point" and String(info["aim"]) == "foe" and float(info["radius"]) > 0.0:
		var p := ArenaAI.burst_point(v, key, target, float(info["radius"]), float(info["range"]))
		if p != v.pos(target):
			return {"target": target, "x": roundi(p.x), "y": roundi(p.y)}
	return {"target": target}


## The seat's creature on the field with the lowest HP share under the
## profile's heal_below_pct (a heal goes there), or "".
func _most_hurt_ally(v: BattleView) -> String:
	var best := ""
	var low := int(params["heal_below_pct"])
	for c: Dictionary in v.own_on_field():
		var pct := v.hp_pct(c["key"])
		if pct < low:
			low = pct
			best = c["key"]
	return best


static func _is_heal(v: BattleView, id: String) -> bool:
	var t := v.templates()
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		if String(e.get("op", "")) == "heal":
			return true
	return false


## The element of ability `id`'s strikes ("" none).
static func ability_element(v: BattleView, id: String) -> String:
	var t := v.templates()
	var el := ""
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		el = String(e.get("element", el))
	return el


## The foe on the field the ability's element hurts most (the chart), nearer
## first on a tie, or "".
static func _best_foe(v: BattleView, key: String, ability_id: String) -> String:
	var t := v.templates()
	var el := ability_element(v, ability_id)
	var me := v.pos(key)
	var best := ""
	var best_score := -INF
	for c: Dictionary in v.foes_on_field():
		var mult := 1000
		if not el.is_empty():
			var foe_el := String(t.values_of(c["creature"]).get("element", ""))
			mult = int((v.rules().arena_chart.get(el, {}) as Dictionary).get(foe_el, 1000))
		var score := float(mult) - me.distance_to(v.pos(c["key"]))
		if score > best_score:
			best_score = score
			best = c["key"]
	return best


## The foe on the field within `within` m of `key` holding a field (else a
## buff), nearest first, then by key; "" none.
static func field_holder(v: BattleView, key: String, within: float) -> String:
	var best := ""
	var best_score := 0
	var best_d := INF
	for c: Dictionary in v.foes_on_field():
		var d := v.pos(key).distance_to(v.pos(c["key"]))
		if d > within:
			continue
		var score := v.holds(String(c["key"]), "field") * 2 + v.holds(String(c["key"]), "buff")
		if score > best_score or (score == best_score and score > 0 and d < best_d):
			best = c["key"]
			best_score = score
			best_d = d
	return best


## The centre (m) of the trap cell (TRAP_FEATURES) nearest `key` within
## `within` m, lowest cell on a tie; (-1, -1) none.
static func trap_near(v: BattleView, key: String, within: float) -> Vector2:
	var r := v.rules()
	var overlay := v.state().terrain_overlay
	var me := v.pos(key)
	var best := Vector2(-1, -1)
	var best_d := INF
	var cells := overlay.keys()
	cells.sort()
	for cell: int in cells:
		var f: int = (overlay[cell] as Array)[1]
		if not String(r.feature_ids[f]) in TRAP_FEATURES:
			continue
		var p := Vector2(cell % r.width + 0.5, cell / r.width + 0.5)
		var d := me.distance_to(p)
		if d <= within and d < best_d:
			best = p
			best_d = d
	return best


# --- targeting preferences (sw-l1su.71) --------------------------------------------

## The key of the foe on the field the seat knows of nearest `key`, or "".
static func nearest_foe(v: BattleView, key: String) -> String:
	var me := v.pos(key)
	var best := ""
	var best_d := INF
	for c: Dictionary in v.foes_on_field():
		var d := me.distance_squared_to(v.pos(c["key"]))
		if d < best_d:
			best_d = d
			best = c["key"]
	return best


## Creature `key`'s targeting preferences, most important first ([] none).
static func prefers(v: BattleView, key: String) -> Array:
	return v.templates().values_of(String(v.creature(key)["creature"])).get("prefers", [])


## The foes on the field the seat knows of (within `within` m of `key`; -1
## any distance) ranked by `key`'s preferences, best first
## (DataSchema.PREFERENCES); ties go to the next preference, then to the
## squad key, so the order is deterministic. `element` is the element it hits
## with (an ability's; "" its own).
static func rank_foes(v: BattleView, key: String, element: String = "", within: float = -1.0) -> PackedStringArray:
	var t := v.templates()
	var mine := t.values_of(String(v.creature(key)["creature"]))
	var my_el := String(mine.get("element", ""))
	var hit_el := element if not element.is_empty() else my_el
	var chart := v.rules().arena_chart
	var me := v.pos(key)
	var rows := []
	for c: Dictionary in v.foes_on_field():
		var d := me.distance_to(v.pos(c["key"]))
		if within >= 0.0 and d > within:
			continue
		var fv := t.values_of(String(c["creature"]))
		var foe_el := String(fv.get("element", ""))
		var s := []
		for p: String in mine.get("prefers", []):
			match p:
				"wounded":
					s.append(-1000 * int(c["hp"]) / maxi(int(c["hp_max"]), 1))
				"element_edge":
					s.append(ArenaFormula.type_multiplier(chart, hit_el, foe_el))
				"nearest":
					s.append(-roundi(d * 10.0))
				"threat":
					s.append(int(fv.get("attack", ArenaStrike.BASE_STAT)) * ArenaFormula.type_multiplier(chart, foe_el, my_el) / 1000)
				"casters":
					s.append(v.holds(String(c["key"]), "field") * 2 + (1 if String(fv.get("role", "")) in CASTER_ROLES else 0))
				_:
					s.append(0)
		rows.append([s, String(c["key"])])
	rows.sort_custom(func(a: Array, b: Array) -> bool:
		for i in (a[0] as Array).size():
			if a[0][i] != b[0][i]:
				return a[0][i] > b[0][i]
		return a[1] < b[1])
	var out := PackedStringArray()
	for row: Array in rows:
		out.append(row[1])
	return out


## The foe creature `key` would pick by its preferences (rank_foes), aiming
## ability `ability_id` (its element) or fighting (""), within `within` m
## (-1 any); "" none, or no preferences.
static func preferred_foe(v: BattleView, key: String, ability_id: String = "", within: float = -1.0) -> String:
	if prefers(v, key).is_empty():
		return ""
	var ranked := rank_foes(v, key, ability_element(v, ability_id) if not ability_id.is_empty() else "", within)
	return ranked[0] if not ranked.is_empty() else ""
