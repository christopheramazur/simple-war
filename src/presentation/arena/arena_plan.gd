class_name ArenaPlan
extends RefCounted
## The Creature Arena's order vocabulary for one seat (sw-4upn.21): what the
## handler has planned for the coming turn and how that turn is played. The
## ArenaSeat owns one and hands it to whatever screen hosts the battle
## (BattleSeat.order_vocabulary), so the shared BattleScreen can end an arena
## turn without knowing arena orders.
##
## - `plan`: squad key -> ArenaMatch order ({"type", "target", "x", "y"},
##   plus "ability" {"id", "target"|"x","y"}, "maneuver" and "when" [triggers]).
##   Orders stand until changed; an ability use and a maneuver are for one turn.
## - `plan_switch`: the one switch of the turn ({"slot", "in"}, "at" where it lands).
## - `plan_fills`: forced fills (slot -> key, "at_<slot>" where it lands).
##
## What an order does is the API's (ArenaMatch.play_turn and its judgement).

var arena: ArenaMatch
var plan: Dictionary = {}
var plan_switch: Dictionary = {}
var plan_fills: Dictionary = {}
## Why the last play() refused ("" when it played).
var error: String = ""


func _init(m: ArenaMatch = null) -> void:
	arena = m


## Forgets every planned order, the switch and the fills.
func reset() -> void:
	plan = {}
	plan_switch = {}
	plan_fills = {}
	error = ""


## Sets `key`'s order (an ability use it had planned stays unless `o` names one).
func order(key: String, o: Dictionary) -> void:
	var next := o.duplicate(true)
	var now: Dictionary = plan.get(key, {})
	if not next.has("ability") and now.has("ability") and String(next.get("type", "")) != ArenaMatch.USE:
		next["ability"] = now["ability"]
	if not next.has("when") and now.has("when"):
		next["when"] = now["when"]
	plan[key] = next


## Gives order `o` to every own creature on the field; their planned ability
## uses stay.
func order_everyone(o: Dictionary) -> void:
	if arena == null:
		return
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if not c["on_field"]:
			continue
		var now: Dictionary = plan.get(c["key"], {})
		var next := o.duplicate()
		if now.has("ability"):
			next["ability"] = now["ability"]
		plan[c["key"]] = next


## The trigger in slot `i` of `key`'s plan ({} none).
func when_of(key: String, i: int) -> Dictionary:
	var w: Array = (plan.get(key, {}) as Dictionary).get("when", [])
	return w[i] if i < w.size() and w[i] is Dictionary else {}


## Sets trigger slot `i` of `key`'s plan to `row` ({} clears it). Empty slots
## stay as {} so each picker keeps its slot; the judgement drops them.
func set_when(key: String, i: int, row: Dictionary) -> void:
	var next: Dictionary = (plan.get(key, {"type": ArenaMatch.AUTO}) as Dictionary).duplicate(true)
	var w: Array = next.get("when", [])
	while w.size() <= i:
		w.append({})
	w[i] = row
	var kept := w.filter(func(t: Variant) -> bool: return t is Dictionary and not (t as Dictionary).is_empty())
	if kept.is_empty():
		next.erase("when")
	else:
		next["when"] = w
	plan[key] = next


## A trigger in words ("a foe winds up within 15 m").
static func trigger_words(id: String, n: int) -> String:
	match id:
		"foe_winds_up":
			return "a foe winds up within %d m" % n
		"shot_incoming":
			return "a shot will hit within %d ticks" % n
		"foe_lands":
			return "a foe lands"
		"ally_below_pct":
			return "an ally drops below %d%% HP" % n
		"foe_in_reach":
			return "a foe comes into reach"
		"foe_ward_down":
			return "a foe's ward goes down"
	return id.replace("_", " ")


## Plays the coming turn (ArenaMatch.play_turn) with the plan, the switch and
## the fills. On success the switch and fills are spent, one-turn parts of
## orders dropped (ability uses, maneuvers; a USE order fights freely next)
## and orders of creatures no longer on the field forgotten. False, with
## `error`, when the match refused.
func play() -> bool:
	error = ""
	if arena == null or arena.is_over():
		error = "no match to play"
		return false
	if not arena.play_turn(plan, plan_switch, plan_fills):
		error = arena.error
		return false
	plan_switch = {}
	plan_fills = {}
	for k: String in plan.keys():
		if not arena.creature(k)["on_field"]:
			plan.erase(k)
		else:
			(plan[k] as Dictionary).erase("ability")
			(plan[k] as Dictionary).erase("maneuver")
			if String((plan[k] as Dictionary).get("type", "")) == ArenaMatch.USE:
				plan[k] = {"type": ArenaMatch.AUTO}
	return true
