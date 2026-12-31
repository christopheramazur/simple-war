class_name DataSchema
extends RefCounted
## Field schemas for every template kind, and a validator for flattened
## templates. GDD 03 §3.2-3.5, R6Q25.
##
## Field types:
##   "int", "bool", "string", "fixed" (int or decimal string, e.g. "1.25"),
##   "dict" (free-form object), "ref:<kind>" (id of a template of that kind),
##   "list:<type>" (array of that type), "map:<type>" (object of that type),
##   "obj:<name>" (object checked against OBJECTS[name]).
## Spec keys: type, required (default false), min, max (ints), enum (strings),
## keys (allowed keys of a map), unit (display unit of a stat), stat (false
## keeps a numeric field out of the stat registry; see StatRegistry), look (true:
## only how it looks or sounds; the content hash leaves it out, look_fields).

## The core damage types. Damage types are data (tags flagged damage_type, O1Q10);
## this list only fixes the order of the core four so type indexes stay stable.
## Use damage_types(table) for the types a loaded package set actually defines.
const DAMAGE_TYPES: Array[String] = ["kinetic", "energy", "explosive", "magic"]
## Schema sentinel: an enum or key set resolved from the damage_type tags.
const DYN_DAMAGE_TYPES := "@damage_types"
static var _active_damage_types: Array[String] = DAMAGE_TYPES
## The five SIMPL pressure pools: the first five entries of every battle's
## pool registry (BattleRules.pool_ids), in this order (sw-l1su.3).
const SIMPL: Array[String] = ["stamina", "instinct", "morale", "prowess", "legend"]
## Schema sentinel: a key set or enum resolved to the pool registry, the five
## SIMPL pools then the loaded "pool" templates (pool_ids).
const DYN_POOLS := "@pools"
static var _active_pools: Array[String] = SIMPL
## Pool scopes (02 §3.2): squad (a creature's own pool) or handler (one pool
## per player, shared by the player's squads).
const POOL_SCOPES: Array[String] = ["squad", "handler"]
const BANDS: Array[String] = ["broken", "fraying", "neutral", "primed", "surging"]

## Effect language vocabulary (GDD 02 §2.13). Closed: engine-provided.
## dispel (sw-l1su.71): ends the target's effect instances whose bundles
## carry one of the effect's `tags`.
## stage (sw-l1su.18): moves a stat stage (STAGE_STATS) by `amount` steps.
## lock (sw-l1su.22): while held, the holder cannot fire (`what` "fire"), or
## cannot fire, move or use abilities ("act"); "confuse" turns every third
## volley on a friend in reach. shield (sw-l1su.27): temporary HP, less for
## each repeat in a row. set_weather (sw-l1su.23): the battle's weather from
## the next turn.
const EFFECT_OPS: Array[String] = ["modify", "damage", "heal", "pool_flow", "apply_bundle", "order", "strike", "place_terrain", "dispel",
	"stage", "lock", "shield", "set_weather", "ward", "pierce", "push", "altitude"]
const STAGE_STATS: Array[String] = ["attack", "defence", "speed", "accuracy", "evasion"]
const LOCKS: Array[String] = ["fire", "act", "confuse", "hide"]
## Orders an "order" effect gives its holder (reactions, E3Q7). "attack"
## attacks the first squad the effect's target selector picks.
const ORDERS: Array[String] = ["hold", "fall_back", "attack"]
## Battle orders a squad template names a behaviour for (GDD 02 §2.15 Squad
## behaviours), in BattleSquads.Order order: the index is the order's value.
## Unit size classes (03 §3.2); separation radius per class (ruleset separation_m).
const SIZE_CLASSES: Array[String] = ["small", "medium", "large", "huge"]
const BATTLE_ORDERS: Array[String] = ["hold", "move", "attack_move", "attack", "fall_back", "withdraw"]
## Intent orders (BattleIntents, sw-l1su.95.1): resolved into one of
## BATTLE_ORDERS at the start of the turn, so they carry no behaviour of their own.
const INTENT_ORDERS: Array[String] = ["engage", "advance", "high_ground", "guard"]
## The closed behaviour vocabulary (GDD 02 §2.15, U1Q12, U1Q29, sw-txnj.9):
## component name -> its parameters, in vocabulary (evaluation) order. A
## behaviour template lists components as {"c": name, <params>}; mods compose
## them and never add any. BattleRules compiles them to bh_* arrays.
const BEHAVIOUR_COMPONENTS: Dictionary = {
	## Each armed unit seeks a firing position within coherency of the anchor.
	## coherency_m replaces the formation's radius; extra_m adds to it (not
	## both). stand_off_m: margin kept beyond a minimum range. cadence_ticks:
	## re-evaluation interval. hysteresis_s: how long a unit lacks a position
	## before a stopped anchor moves again.
	"firing_position": {
		"coherency_m": {"type": "fixed", "min": 0},
		"extra_m": {"type": "fixed"},
		"stand_off_m": {"type": "fixed", "min": 0},
		"cadence_s": {"type": "fixed", "unit": "s", "min": 0},
		"hysteresis_s": {"type": "fixed", "unit": "s", "min": 0},
	},
	## Keep the engaged squad between min_m and max_m metres (either optional).
	"keep_distance": {
		"min_m": {"type": "fixed", "min": 0},
		"max_m": {"type": "fixed", "min": 0},
	},
	## How far past the order point an engaged squad may close.
	"leash": {
		"chase_m": {"type": "fixed", "required": true, "min": 0},
	},
	## Whether moving fire modes may fire under this order.
	"fire_on_move": {
		"allow": {"type": "bool", "required": true},
	},
	## Stand still while weapons fire (units with a shot stay put) and/or
	## while any unit reloads.
	"stand_while": {
		"firing": {"type": "bool"},
		"reloading": {"type": "bool"},
	},
	## Separation radius from units of other squads (GDD 02 §2.14).
	"separate": {
		"radius_m": {"type": "fixed", "required": true, "min": 0},
	},
}
## A cell's facing in a battle map; stored per cell as index + 1 (0 = none).
## In clockwise order, so a quarter turn is +1.
const FACINGS: Array[String] = ["n", "e", "s", "w"]
const MOD_KINDS: Array[String] = ["flat", "increased", "more", "override"]
## When an effect acts. "while" = continuously (modify); "apply"/"expire" =
## once; "every" = periodically; hooks = on that event (depth 1, E2Q5);
## "accumulator" = when the bundle's accumulator reaches its threshold.
const EFFECT_WHEN: Array[String] = ["while", "apply", "expire", "every", "attack", "hit", "damaged", "kill", "casualty", "accumulator"]
const HOOK_EVENTS: Array[String] = ["attack", "hit", "damaged", "kill", "casualty"]
const ACC_EVENTS: Array[String] = ["second", "attack", "hit", "damaged", "casualty", "distance"]
const SELECTS: Array[String] = ["self", "source", "other", "allies", "enemies", "squads"]
const STACKING: Array[String] = ["refresh", "stack", "independent", "strongest"]
## Targeting policies (ruleset fire.policy, GDD 02 §2.6 Fire distribution):
## nearest (the default), focus (kill priority, sw-pd2l.4) and prowess
## (focus quality and coordination scaled by Prowess efficacy, sw-pd2l.5).
## TargetPolicy dispatches on the index.
const FIRE_POLICIES: Array[String] = ["nearest", "focus", "prowess"]
const FIRE_RESOLUTIONS: Array[String] = ["accumulator", "projectile"]
const HIT_ORDERS: Array[String] = ["entry", "centre"]
## What loses a readying or readied ability state (E3Q6).
## "recalled" (arena 01 §2.10 rule 4, G9): the holder was switched out.
const LOSE_EVENTS: Array[String] = ["move", "attack", "damaged", "casualty", "recalled"]

## Creature Arena (docs/design/arena, sw-l1su.2). Handler commands a format
## may accept (01 §3.1); the arena's move classes; and the only
## percentages an element chart may hold (04 §3.3: 200 strong, 50 resisted,
## 100 neutral, 0 immune). Unlisted pairs of a chart are neutral (100).
const HANDLER_COMMANDS: Array[String] = ["switch", "forfeit"]
const ARENA_CLASSES: Array[String] = ["standard", "support", "signature"]
const CHART_VALUES: Array[int] = [0, 50, 100, 200]
## A creature's targeting preferences (sw-l1su.71, ArenaMatch.rank_foes):
## wounded (lowest HP share), element_edge (its element hits hardest),
## nearest, threat (hits it hardest: attack x element), casters (support,
## controller and disruptor roles, and foes holding a field).
const PREFERENCES: Array[String] = ["wounded", "element_edge", "nearest", "threat", "casters"]
## A creature learns up to this many abilities beyond its own and takes up to
## LOADOUT_MAX of them all into a battle (arena 02 R-M1, sw-l1su.19, sw-l1su.99).
const LEARNABLE_MAX := 12
const LOADOUT_MAX := 4
## Contact moves reach at most this far (02 §3.8), in metres.
const CONTACT_RANGE_MAX_M := "2.5"

## Overworld (GDD 02 §2.9). Activities need a commander's route to end on
## the plot; "stable" outcomes resolve during planning, "uncertain" ones at
## the start of a turn with an uncontested commander (R6Q14).
const HEX_ACTIVITIES: Array[String] = ["refit", "recruit", "battle", "convert", "hire"]
const HEX_INTERACTIONS: Array[String] = ["none", "stable", "uncertain"]
## What a feature's owner may do with it without a commander (U1Q24): buy
## one of its recruits or sells, set its rally point, choose its output,
## hire one of its commanders.
const HEX_OWNER_ACTIONS: Array[String] = ["buy", "rally", "output", "hire"]
## Hex feature drawing layers (U1Q20); default "site".
const HEX_LAYERS: Array[String] = ["ground", "path", "site"]
## Map generation passes (R3Q13), applied in order with the map's seed.
const MAP_PASSES: Array[String] = ["fill", "rect", "place", "line", "scatter"]
## Overworld stats a band's payload may raise (U1Q27, OverworldStats).
const BAND_STATS: Array[String] = ["sight", "movement_points", "survey"]

## Object shapes (`obj:<name>`), merged from the domain schemas (core,
## overworld, arena). A name in two domains is a schema bug (see _merge).
static var OBJECTS: Dictionary = _merge([CoreSchema.OBJECTS, OverworldSchema.OBJECTS, ArenaSchema.OBJECTS])
## Field schemas per template kind, merged from the domain schemas.
static var KINDS: Dictionary = _merge([CoreSchema.KINDS, OverworldSchema.KINDS, ArenaSchema.KINDS])


## Merges domain tables into one. Keys are unique across domains.
static func _merge(tables: Array) -> Dictionary:
	var out := {}
	for table: Dictionary in tables:
		for key: String in table:
			assert(not out.has(key), "duplicate schema key: %s" % key)
			out[key] = table[key]
	return out


## The damage types a template table defines: tags flagged damage_type. The
## core four come first in their fixed order, any others follow sorted, so a
## type's index is stable and deterministic.
static func damage_types(table: TemplateTable) -> Array[String]:
	var flagged := {}
	for tid in table.ids():
		if not table.is_abstract(tid) and table.kind_of(tid) == "tag" and table.values_of(tid).get("damage_type", false):
			flagged[tid] = true
	var out: Array[String] = []
	for dt in DAMAGE_TYPES:
		if flagged.has(dt):
			out.append(dt)
	var extra: Array[String] = []
	for tid: String in flagged:
		if not DAMAGE_TYPES.has(tid):
			extra.append(tid)
	extra.sort()
	out.append_array(extra)
	return out


## The pool registry's names for a template table: the five SIMPL pools,
## then every "pool" template sorted by id (sw-l1su.3). A pool index is its
## position here.
static func pool_names(table: TemplateTable) -> Array[String]:
	var out: Array[String] = SIMPL.duplicate()
	var extra: Array[String] = []
	for tid in table.ids():
		if not table.is_abstract(tid) and table.kind_of(tid) == "pool" and not SIMPL.has(tid):
			extra.append(tid)
	extra.sort()
	out.append_array(extra)
	return out


## Allowed keys of a map spec: its list, or the damage types or pools for a
## sentinel.
static func keys_of(fs: Dictionary, types: Array[String] = _active_damage_types, pools: Array[String] = _active_pools) -> Array:
	var k: Variant = fs.get("keys", [])
	return _resolve(k, types, pools)


## Allowed values of a string spec: its enum, or the damage types or pools
## for a sentinel.
static func enum_of(fs: Dictionary, types: Array[String] = _active_damage_types, pools: Array[String] = _active_pools) -> Array:
	var e: Variant = fs.get("enum", [])
	return _resolve(e, types, pools)


static func _resolve(v: Variant, types: Array[String], pools: Array[String]) -> Variant:
	if typeof(v) == TYPE_STRING:
		if v == DYN_DAMAGE_TYPES:
			return types
		if v == DYN_POOLS:
			return pools
	return v


## The fields of a `kind` that say only how it looks or sounds ("look").
static func look_fields(kind: String) -> Array:
	var fields: Dictionary = KINDS.get(kind, {})
	return fields.keys().filter(func(f: String) -> bool: return bool((fields[f] as Dictionary).get("look", false)))


## Validates every non-abstract template. Returns error strings.
static func validate(table: TemplateTable) -> PackedStringArray:
	var errors := PackedStringArray()
	_active_damage_types = damage_types(table)
	_active_pools = pool_names(table)
	for tid in table.ids():
		if table.is_abstract(tid):
			continue
		var kind := table.kind_of(tid)
		if not KINDS.has(kind):
			errors.append("%s: unknown kind '%s'" % [tid, kind])
			continue
		_check_object(table.values_of(tid), KINDS[kind], tid, "", table, errors)
		if kind == "dialogue":
			for e in Dialogue.problems(table.values_of(tid)):
				errors.append("%s: %s" % [tid, e])
		elif kind == "behaviour":
			_check_behaviour(table.values_of(tid), tid, table, errors)
		elif kind == "battle_map":
			_check_map_elevation(table.values_of(tid), tid, errors)
		elif kind == "battle_format":
			_check_format(table.values_of(tid), tid, table, errors)
		elif kind == "creature":
			_check_creature(table.values_of(tid), tid, table, errors)
		elif kind == "move":
			_check_move(table.values_of(tid), tid, table, errors)
		elif kind == "element_chart":
			_check_element_chart(table.values_of(tid), tid, table, errors)
		elif kind == "pool":
			_check_pool(table.values_of(tid), tid, errors)
		elif kind == "judgement":
			_check_judgement(table.values_of(tid), tid, errors)
		elif kind == "archetype":
			_check_archetype(table.values_of(tid), tid, errors)
	return errors


## A registry pool (sw-l1su.3): never a SIMPL name (00-overview: no arena pool
## borrows a main-track pool's name); start within capacity.
static func _check_pool(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	if SIMPL.has(tid):
		errors.append("%s: a pool template may not reuse a SIMPL pool's name" % tid)
	var cap: Variant = values.get("capacity")
	var start: Variant = values.get("start", 0)
	if typeof(cap) == TYPE_INT and typeof(start) == TYPE_INT and start > cap:
		errors.append("%s: 'start' (%d) is above 'capacity' (%d)" % [tid, start, cap])


## The ids of the element tags (tag templates with element: true), sorted.
static func element_tags(table: TemplateTable) -> PackedStringArray:
	var out := PackedStringArray()
	for tid in table.ids():
		if not table.is_abstract(tid) and table.kind_of(tid) == "tag" and table.values_of(tid).get("element", false) == true:
			out.append(tid)
	out.sort()
	return out


## A cell with elevation paints no feature and stamps nothing (05 §3.2).
static func _check_map_elevation(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	var cells: Variant = values.get("cells", [])
	if typeof(cells) != TYPE_ARRAY:
		return  # reported by the field check
	for i in (cells as Array).size():
		var c: Variant = cells[i]
		if typeof(c) != TYPE_DICTIONARY or not (c as Dictionary).has("elevation"):
			continue
		if (c as Dictionary).has("feature") or (c as Dictionary).has("stamp"):
			errors.append("%s: cells/%d sets 'elevation' and also 'feature' or 'stamp'; use one entry per shape" % [tid, i])


## A format's bench and stands (01 §3.1, step 1): active fits in brought and
## roster, the roster fits in brought, one stand per active slot (slots 1 to
## active, each once), and every stand on the format's map, on its own cell.
static func _check_format(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var brought: Variant = values.get("brought")
	var roster: Variant = values.get("roster")
	var active: Variant = values.get("active")
	if typeof(brought) == TYPE_INT and typeof(active) == TYPE_INT and active > brought:
		errors.append("%s: 'active' (%d) is above 'brought' (%d)" % [tid, active, brought])
	if typeof(roster) == TYPE_INT and typeof(active) == TYPE_INT and active > roster:
		errors.append("%s: 'active' (%d) is above 'roster' (%d)" % [tid, active, roster])
	if typeof(brought) == TYPE_INT and typeof(roster) == TYPE_INT and roster > brought:
		errors.append("%s: 'roster' (%d) is above 'brought' (%d)" % [tid, roster, brought])
	var stands: Variant = values.get("stands", [])
	if typeof(stands) != TYPE_ARRAY:
		return  # reported by the field check
	if typeof(active) == TYPE_INT and (stands as Array).size() != active:
		errors.append("%s: needs one stand per active slot (%d), has %d" % [tid, active, (stands as Array).size()])
	var map_id: Variant = values.get("map")
	var width := -1
	var height := -1
	if typeof(map_id) == TYPE_STRING and table.has(map_id) and table.kind_of(map_id) == "battle_map":
		width = int(table.values_of(map_id).get("width", -1))
		height = int(table.values_of(map_id).get("height", -1))
	var slots := {}
	var cells := {}
	for i in (stands as Array).size():
		var s: Variant = stands[i]
		if typeof(s) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var slot: Variant = s.get("slot")
		if typeof(slot) == TYPE_INT:
			if slots.has(slot):
				errors.append("%s: stands/%d repeats slot %d" % [tid, i, slot])
			slots[slot] = true
			if typeof(active) == TYPE_INT and (slot > active or slot < 1):
				errors.append("%s: stands/%d slot %d is outside 1..%d" % [tid, i, slot, active])
		var x: Variant = s.get("x")
		var y: Variant = s.get("y")
		if typeof(x) != TYPE_INT or typeof(y) != TYPE_INT:
			continue
		if width >= 0 and (x >= width or y >= height):
			errors.append("%s: stands/%d at (%d, %d) is off the %dx%d map" % [tid, i, x, y, width, height])
		var cell := Vector2i(x, y)
		if cells.has(cell):
			errors.append("%s: stands/%d shares cell (%d, %d) with another stand" % [tid, i, x, y])
		cells[cell] = true


## A creature names an element tag and one to four moves (02 §3.8).
static func _check_creature(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var element: Variant = values.get("element")
	if typeof(element) == TYPE_STRING and not element_tags(table).has(element):
		errors.append("%s: 'element' '%s' is not an element tag (element: true)" % [tid, element])
	var moves: Variant = values.get("moves", [])
	if typeof(moves) == TYPE_ARRAY and ((moves as Array).size() < 1 or (moves as Array).size() > 4):
		errors.append("%s: 'moves' needs one to four moves, has %d" % [tid, (moves as Array).size()])
	var learn: Variant = values.get("learnable", [])
	var own: Variant = values.get("abilities", [])
	if typeof(learn) == TYPE_ARRAY:
		if (learn as Array).size() > LEARNABLE_MAX:
			errors.append("%s: 'learnable' holds at most %d abilities, has %d" % [tid, LEARNABLE_MAX, (learn as Array).size()])
		var seen := {}
		for a: Variant in learn:
			if seen.has(a):
				errors.append("%s: 'learnable' names '%s' twice" % [tid, a])
			elif typeof(own) == TYPE_ARRAY and (own as Array).has(a):
				errors.append("%s: '%s' is in both 'abilities' and 'learnable'" % [tid, a])
			seen[a] = true


## Every judgement table has one entry per grade (five).
static func _check_judgement(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	for k: String in ["instinct_error_pct", "fray_error_pct", "discipline_pct", "stamina_capacity",
			"stamina_recovery_tenths", "morale_pct", "training_nerve"]:
		var a: Variant = values.get(k, [])
		if typeof(a) == TYPE_ARRAY and (a as Array).size() != 5:
			errors.append("%s: '%s' needs five entries (grades 1-5), has %d" % [tid, k, (a as Array).size()])


## An archetype's band is empty or [min, max] percent, 0 <= min <= max; a
## maneuver comes with its use.
static func _check_archetype(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	var b: Variant = values.get("band_pct", [])
	if typeof(b) == TYPE_ARRAY and not (b as Array).is_empty():
		if (b as Array).size() != 2 or int(b[0]) < 0 or int(b[0]) > int(b[1]):
			errors.append("%s: 'band_pct' is [min, max] percent with min <= max" % tid)
	if values.has("maneuver") != values.has("maneuver_use"):
		errors.append("%s: 'maneuver' and 'maneuver_use' go together" % tid)


## A move's element is an element tag. A standard or signature move deals
## damage, so its power is above zero. A contact move reaches at most 2.5 m.
static func _check_move(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var element: Variant = values.get("element")
	if typeof(element) == TYPE_STRING and not element_tags(table).has(element):
		errors.append("%s: 'element' '%s' is not an element tag (element: true)" % [tid, element])
	var cls: Variant = values.get("class")
	var power: Variant = values.get("power")
	if cls in ["standard", "signature"] and typeof(power) == TYPE_INT and power <= 0:
		errors.append("%s: a %s move needs 'power' above 0" % [tid, cls])
	if values.get("contact", false) == true and values.has("range_m") and to_fixed(values["range_m"]) > to_fixed(CONTACT_RANGE_MAX_M):
		errors.append("%s: a contact move has 'range_m' above %s" % [tid, CONTACT_RANGE_MAX_M])


## An element chart (04 §3.3). Every attacker and every named defender is an
## element tag; every value is 0, 50, 100 or 200; every element has one row;
## every attacker has at least two strong entries (200) and one resisted
## entry (under 100); every element is hit for 200 and resisted by some attacker.
static func _check_element_chart(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var elements := element_tags(table)
	if elements.is_empty():
		errors.append("%s: no element tags (element: true) to chart" % tid)
		return
	var rows: Variant = values.get("rows", [])
	if typeof(rows) != TYPE_ARRAY:
		return  # reported by the field check
	var by_attack := {}  # attacker -> {defender: value}
	for i in (rows as Array).size():
		var row: Variant = rows[i]
		if typeof(row) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var attack: Variant = row.get("attack")
		if typeof(attack) != TYPE_STRING or not elements.has(attack):
			errors.append("%s: rows/%d attacks with '%s', which is not an element tag" % [tid, i, attack])
			continue
		if by_attack.has(attack):
			errors.append("%s: rows/%d repeats the row for '%s'" % [tid, i, attack])
			continue
		var against: Variant = row.get("against", {})
		if typeof(against) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var entries := {}
		for defender: Variant in against:
			var v: Variant = against[defender]
			if not elements.has(defender):
				errors.append("%s: rows/%d names '%s', which is not an element tag" % [tid, i, defender])
			if typeof(v) != TYPE_INT or not CHART_VALUES.has(v):
				errors.append("%s: rows/%d '%s' is %s; chart values are 0, 50, 100 or 200" % [tid, i, defender, v])
				continue
			entries[defender] = v
		by_attack[attack] = entries
	for e in elements:
		if not by_attack.has(e):
			errors.append("%s: element '%s' has no row" % [tid, e])
			continue
		var strong := 0
		var resisted := 0
		for d: String in by_attack[e]:
			if by_attack[e][d] == 200:
				strong += 1
			elif by_attack[e][d] < 100:
				resisted += 1
		if strong < 2:
			errors.append("%s: attacker '%s' has %d strong entries; needs at least 2" % [tid, e, strong])
		if resisted < 1:
			errors.append("%s: attacker '%s' has no resisted entry" % [tid, e])
	for d in elements:
		var hit_strong := false
		var resisted_by := false
		for a: String in by_attack:
			var v: Variant = by_attack[a].get(d, 100)
			hit_strong = hit_strong or v == 200
			resisted_by = resisted_by or v < 100
		if not hit_strong:
			errors.append("%s: '%s' is never hit for 200 by any element" % [tid, d])
		if not resisted_by:
			errors.append("%s: '%s' is never resisted by any element" % [tid, d])


## A behaviour's components (sw-txnj.9): each a known component, at most once,
## with only its own parameters, each of the right type.
static func _check_behaviour(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var list: Variant = values.get("components", [])
	if typeof(list) != TYPE_ARRAY:
		return  # reported by the field check
	var seen := {}
	for i in (list as Array).size():
		var entry: Variant = list[i]
		var path := "components/%d" % i
		if typeof(entry) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var c: Variant = entry.get("c")
		if typeof(c) != TYPE_STRING or not BEHAVIOUR_COMPONENTS.has(c):
			errors.append("%s: '%s' has unknown behaviour component '%s' (allowed: %s)" % [tid, path, c, BEHAVIOUR_COMPONENTS.keys()])
			continue
		if seen.has(c):
			errors.append("%s: '%s' repeats behaviour component '%s'" % [tid, path, c])
		seen[c] = true
		var spec: Dictionary = BEHAVIOUR_COMPONENTS[c]
		var params := {}
		for key: Variant in entry:
			if key == "c":
				continue
			if not spec.has(key):
				errors.append("%s: '%s' (%s) has unknown parameter '%s' (allowed: %s)" % [tid, path, c, key, spec.keys()])
				continue
			params[key] = entry[key]
		_check_object(params, spec, tid, path, table, errors)
		if c == "firing_position" and params.has("coherency_m") and params.has("extra_m"):
			errors.append("%s: '%s' (firing_position) sets both coherency_m and extra_m; use one" % [tid, path])
		if c == "keep_distance" and params.has("min_m") and params.has("max_m") \
				and to_fixed(params["min_m"]) > to_fixed(params["max_m"]):
			errors.append("%s: '%s' (keep_distance) min_m is above max_m" % [tid, path])


static func _check_object(values: Dictionary, spec: Dictionary, tid: String, path: String, table: TemplateTable, errors: PackedStringArray) -> void:
	for key: Variant in values:
		if not spec.has(key):
			errors.append("%s: unknown field '%s'" % [tid, _join(path, str(key))])
	for field: String in spec:
		var fs: Dictionary = spec[field]
		var p := _join(path, field)
		if not values.has(field):
			if fs.get("required", false):
				errors.append("%s: missing required field '%s'" % [tid, p])
			continue
		_check_value(values[field], fs, tid, p, table, errors)


static func _check_value(v: Variant, fs: Dictionary, tid: String, path: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var t: String = fs["type"]
	if t.begins_with("list:"):
		if typeof(v) != TYPE_ARRAY:
			errors.append("%s: '%s' must be a list" % [tid, path])
			return
		var inner := fs.duplicate()
		inner["type"] = t.substr(5)
		for i in (v as Array).size():
			_check_value(v[i], inner, tid, "%s/%d" % [path, i], table, errors)
		return
	if t.begins_with("map:"):
		if typeof(v) != TYPE_DICTIONARY:
			errors.append("%s: '%s' must be an object" % [tid, path])
			return
		var inner := fs.duplicate()
		inner["type"] = t.substr(4)
		inner.erase("keys")
		for key: Variant in v:
			var allowed := keys_of(fs)
			if fs.has("keys") and not allowed.has(key):
				errors.append("%s: '%s' has unknown key '%s' (allowed: %s)" % [tid, path, key, allowed])
			_check_value(v[key], inner, tid, _join(path, str(key)), table, errors)
		return
	if t.begins_with("obj:"):
		if typeof(v) != TYPE_DICTIONARY:
			errors.append("%s: '%s' must be an object" % [tid, path])
			return
		_check_object(v, OBJECTS[t.substr(4)], tid, path, table, errors)
		return
	if t.begins_with("ref:"):
		var want := t.substr(4)
		if typeof(v) != TYPE_STRING or not table.has(v) or table.kind_of(v) != want:
			errors.append("%s: '%s' must reference a %s template (got %s)" % [tid, path, want, v])
		return
	match t:
		"int":
			if typeof(v) != TYPE_INT:
				errors.append("%s: '%s' must be an integer" % [tid, path])
				return
			if fs.has("min") and int(v) < int(fs["min"]):
				errors.append("%s: '%s' below minimum %d" % [tid, path, fs["min"]])
			if fs.has("max") and int(v) > int(fs["max"]):
				errors.append("%s: '%s' above maximum %d" % [tid, path, fs["max"]])
		"fixed":
			var fv := 0
			if typeof(v) == TYPE_INT:
				fv = Fixed.from_int(v)
			elif typeof(v) == TYPE_STRING and Fixed.parse_decimal(v).ok:
				fv = Fixed.parse_decimal(v).value
			else:
				errors.append("%s: '%s' must be an integer or decimal string" % [tid, path])
				return
			if fs.has("min") and fv < Fixed.from_int(fs["min"]):
				errors.append("%s: '%s' below minimum %d" % [tid, path, fs["min"]])
			if fs.has("max") and fv > Fixed.from_int(fs["max"]):
				errors.append("%s: '%s' above maximum %d" % [tid, path, fs["max"]])
		"bool":
			if typeof(v) != TYPE_BOOL:
				errors.append("%s: '%s' must be true or false" % [tid, path])
		"string":
			if typeof(v) != TYPE_STRING:
				errors.append("%s: '%s' must be a string" % [tid, path])
			elif fs.has("enum") and not enum_of(fs).has(v):
				errors.append("%s: '%s' must be one of %s" % [tid, path, enum_of(fs)])
		"dict":
			if typeof(v) != TYPE_DICTIONARY:
				errors.append("%s: '%s' must be an object" % [tid, path])
		_:
			errors.append("schema bug: unknown type '%s' at %s" % [t, path])


## Reads a "fixed" field (int or decimal string) as a raw fixed value.
static func to_fixed(v: Variant, default_value: int = 0) -> int:
	if v == null:
		return default_value
	if typeof(v) == TYPE_INT:
		return Fixed.from_int(v)
	var r := Fixed.parse_decimal(str(v))
	return r.value if r.ok else default_value


static func _join(path: String, key: String) -> String:
	return key if path.is_empty() else path + "/" + key
