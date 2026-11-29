class_name TriggerEdit
extends RefCounted
## Edits to a trigger's definition made in the trigger form (sw-ll4.24,
## GDD 04 §4.9, 03 §3.5): its event, checks, actions, fire limit and delay,
## chosen from the closed vocabulary (TriggerRules), the same for every
## custom map. Each op changes a trigger's `values` in place and returns an
## error ("" = ok). What the form does not show (`where`, `text`, the inner
## checks of an `any`) is kept as written. PackageEditor validates the result
## before anything is written, so these ops do not have to be perfect about
## every rule; they only keep the form's own choices to the vocabulary.

const TURN_RESOLVED := "turn_resolved"
const LIST_KEYS: Array[String] = ["if", "do"]

## The events a trigger can listen to, per context: the events the sim's own
## modules emit (sim/battle and sim/overworld). Events triggers push for
## their own actions are left out: a trigger never sees those (no chains).
## test_trigger_edit checks each name against the source.
const EVENTS: Dictionary = {
	"overworld": ["activity_cancelled", "activity_performed", "army_refitted", "battle_joined",
		"battle_resolved", "battle_started", "battleforce_deployed", "battleforce_dropped",
		"cache_picked", "commander_defeated", "commander_engaged", "commander_hired",
		"commander_left_battle", "commander_moved", "convoy_arrived", "convoy_delivered",
		"convoy_halted", "convoy_moved", "convoy_rallied", "convoys_merged",
		"detachment_disbanded", "engagement_ended", "engagement_started", "feature_captured",
		"feature_converted", "guard_cleared", "guard_dispersed", "guard_returned",
		"interaction_offered", "item_bought", "item_equipped", "item_given", "item_produced",
		"item_unequipped", "items_picked", "items_seized", "items_taken", "mission_ended",
		"offer_answered", "owner_action_cancelled", "squad_bought", "squad_picked_up",
		"squad_produced", "squad_recruited", "squad_reinforced", "squad_transferred",
		"squads_lost", "value_changed"],
	"battle": ["ability_auto_off", "ability_ended", "ability_interrupted", "ability_ready",
		"ability_readying", "ability_used", "accumulator_fired", "ambush", "effect_applied",
		"effect_ended", "engagement", "intercept", "pool_band", "pool_break", "pool_surge",
		"reaction_triggered", "squad_damaged", "squad_destroyed", "squad_fired",
		"squad_hidden", "squad_revealed", "squad_withdrawn", "unit_killed"],
}

## Fields the form shows for each kind (TriggerRules' vocabulary). A check
## also takes "not" (true inverts it); every kind also accepts a "$field"
## value that reads the triggering event.
const CHECK_FIELDS: Dictionary = {
	"var": ["name", "op", "value"],
	"turn": ["op", "value"],
	"fired": ["trigger", "op", "value"],
	"value": ["player", "op", "value"],
	"owns": ["feature", "player", "op", "value"],
	"feature_at": ["feature", "col", "row"],
	"commander_at": ["col", "row", "player", "commander", "op", "value"],
	"zone_owner": ["zone", "player"],
	"zone_locked": ["zone"],
	"squad_alive": ["squad", "player", "op", "value"],
	"strength": ["player", "op", "value"],
	"squads_in_zone": ["zone", "squad", "player", "op", "value"],
}
const ACTION_FIELDS: Dictionary = {
	"set_var": ["name", "value"],
	"add_var": ["name", "value"],
	"message": ["key", "text", "player"],
	"start_dialogue": ["dialogue", "player"],
	"add_value": ["player", "amount"],
	"add_feature": ["feature", "col", "row", "owner"],
	"remove_feature": ["feature", "col", "row"],
	"end_mission": ["outcome", "key", "text"],
	"set_owner": ["feature", "col", "row", "owner"],
	"spawn_commander": ["commander", "player", "col", "row"],
	"give_squad": ["squad", "count", "target", "player", "col", "row"],
	"give_item": ["item", "count", "target", "player", "col", "row"],
	"start_engagement": ["col", "row"],
	"unlock_zone": ["zone"],
	"lock_zone": ["zone"],
	"end_battle": ["winner", "reason"],
	"apply_bundle": ["bundle", "player", "squad"],
	"reveal_area": ["player", "x", "y", "radius", "turns"],
	"spawn_squad": ["squad", "player", "x", "y"],
	"remove_squad": ["squad", "player"],
	"order_squad": ["squad", "player", "type", "x", "y", "run"],
	"add_score": ["player", "amount", "score"],
}


## The trigger's context for its owner's kind: an overworld map's triggers
## are "overworld", a scenario's are "battle"; "" for anything else.
static func context_of(owner_kind: String) -> String:
	match owner_kind:
		"overworld_map":
			return "overworld"
		"scenario":
			return "battle"
	return ""


## The check kinds the form offers in a context (no "any": its inner checks
## are edited in the Template tab).
static func check_kinds(context: String) -> Array[String]:
	var out: Array[String] = []
	for k: String in TriggerRules.COMMON_CHECKS:
		if k != "any":
			out.append(k)
	for k: String in TriggerRules.CHECKS.get(context, []):
		out.append(k)
	return out


## The action kinds the form offers in a context.
static func action_kinds(context: String) -> Array[String]:
	var out: Array[String] = []
	out.append_array(TriggerRules.COMMON_ACTIONS)
	out.append_array(TriggerRules.ACTIONS.get(context, []))
	return out


## The events a trigger in `context` may listen to (turn_resolved first).
static func event_kinds(context: String) -> Array[String]:
	var out: Array[String] = [TURN_RESOLVED]
	for e: String in EVENTS.get(context, []):
		out.append(e)
	return out


## The fields the form shows for one row of `list_key` ("if" or "do").
static func fields_of(list_key: String, kind: String) -> Array[String]:
	var table: Dictionary = CHECK_FIELDS if list_key == "if" else ACTION_FIELDS
	var out: Array[String] = []
	for f: String in table.get(kind, []):
		out.append(f)
	if list_key == "if":
		out.append("not")
	return out


## The kind of one row: its "check" (if) or "do" (do).
static func kind_of(list_key: String, row: Dictionary) -> String:
	return String(row.get("check" if list_key == "if" else "do", ""))


## Sets the event. "" = ok.
static func set_event(values: Dictionary, on: String, context: String) -> String:
	if not on in event_kinds(context):
		return "'%s' is not an event of %s triggers" % [on, context]
	values["on"] = on
	return ""


## Sets how often the trigger may fire (0 = no limit) and its delay in turns.
## The defaults (1 fire, no delay) are left out of the definition.
static func set_limits(values: Dictionary, max_fires: int, after_turns: int) -> String:
	if max_fires < 0 or after_turns < 0:
		return "fires and delay can't be negative"
	if max_fires == 1:
		values.erase("max_fires")
	else:
		values["max_fires"] = max_fires
	if after_turns == 0:
		values.erase("after_turns")
	else:
		values["after_turns"] = after_turns
	return ""


## Appends a check or action of `kind` to `list_key` (if or do).
static func add_row(values: Dictionary, list_key: String, kind: String, context: String) -> String:
	if not list_key in LIST_KEYS:
		return "'%s' is not a list of a trigger" % list_key
	var offered := check_kinds(context) if list_key == "if" else action_kinds(context)
	if not kind in offered:
		return "'%s' is not available in %s triggers" % [kind, context]
	var rows: Array = _list(values, list_key)
	rows.append({"check": kind} if list_key == "if" else {"do": kind})
	values[list_key] = rows
	return ""


## Removes row `index` of `list_key`.
static func remove_row(values: Dictionary, list_key: String, index: int) -> String:
	var rows: Array = _list(values, list_key)
	if index < 0 or index >= rows.size():
		return "no row %d" % index
	rows.remove_at(index)
	return ""


## Moves row `index` by `delta` (-1 up, +1 down) within `list_key`. Order
## matters for actions. A move past either end is a no-op.
static func move_row(values: Dictionary, list_key: String, index: int, delta: int) -> String:
	var rows: Array = _list(values, list_key)
	var to := index + delta
	if index < 0 or index >= rows.size():
		return "no row %d" % index
	if to < 0 or to >= rows.size():
		return ""
	var row: Variant = rows[index]
	rows[index] = rows[to]
	rows[to] = row
	return ""


## Sets one field of row `index`. Empty text removes the field. The text is
## read as JSON when it is one (a number, true, a list), otherwise it is the
## string itself, so "squad_name" and "$field" work as typed.
static func set_field(values: Dictionary, list_key: String, index: int, field: String, text: String) -> String:
	var rows: Array = _list(values, list_key)
	if index < 0 or index >= rows.size() or not rows[index] is Dictionary:
		return "no row %d" % index
	var row: Dictionary = rows[index]
	var t := text.strip_edges()
	if t.is_empty():
		row.erase(field)
	else:
		row[field] = parse(t)
	return ""


## What a field value is in the form: a string as itself, anything else as JSON.
static func text_of(value: Variant) -> String:
	if value == null:
		return ""
	if value is String:
		return value
	return JSON.stringify(value)


## The value of a typed field: JSON when the text is JSON (whole numbers
## become ints), else the text. "" is not parsed (see set_field).
static func parse(text: String) -> Variant:
	var t := text.strip_edges()
	var j := JSON.new()  # the instance does not log text that is not JSON
	if j.parse(t) != OK or j.data == null:
		return t
	return normalize(j.data)


## Whole-number floats become ints, so a written definition reads `1`, not `1.0`.
static func normalize(v: Variant) -> Variant:
	if v is float and is_equal_approx(v, roundf(v)):
		return int(v)
	if v is Array:
		var out := []
		for x: Variant in v:
			out.append(normalize(x))
		return out
	if v is Dictionary:
		var d := {}
		for k: Variant in v:
			d[k] = normalize(v[k])
		return d
	return v


## The list `list_key` of a trigger, created if missing.
static func _list(values: Dictionary, list_key: String) -> Array:
	if not values.get(list_key) is Array:
		values[list_key] = []
	return values[list_key]
