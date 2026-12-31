class_name StatusMarks
extends RefCounted
## Status marks on the battle area (sw-ll4.27.6): which marks a unit shows,
## what a point over one means, and the tooltip each mark shows. Pure: no
## drawing and no state. ContextView draws the marks and records where each
## one sits; this file decides what they say.
##
## The crosshair means the unit fired on the last tick. The sim's ACT_ATTACKING
## bit is also set while a unit waits out its cooldown, so it never draws the
## crosshair on its own: playback reads the shot from the volleys at the shown
## frame, the live view from the observation's per-unit "fired" flag (sw-ckf4,
## the sim's own fire record, shown for enemy units too).
## Hold reasons are own-units only (fog): enemies never get a holding-fire
## or cooling-down mark, and their tooltips are behaviour-only.

const MOVING := "moving"
const ENGAGED := "engaged"
const RELOADING := "reloading"
const HOLDING := "holding"
const COOLDOWN := "cooldown"
const HEALTH := "health"
const REACTION := "reaction"
const SPOTTED := "spotted"
const IN_RANGE := "in_range"
const NO_LOS := "no_los"
const RANGE := "range"
## A squad that can't get to where it is sent (BattleActivity BLOCKED, or the
## forecast says it will be).
const BLOCKED := "blocked"

## The unit-tray kinds, in the order they sit in the tray.
const TRAY: Array = [MOVING, ENGAGED, RELOADING, HOLDING, COOLDOWN]


## True when an own unit's hold reason means it is holding fire. Not firing
## for no reason (NONE), unarmed units, reloading and cooling down (their own
## marks) do not count.
static func holding_fire(hold: int) -> bool:
	if hold < 0:
		return false
	return hold not in [BattleActivity.Hold.NONE, BattleActivity.Hold.UNARMED,
		BattleActivity.Hold.RELOADING, BattleActivity.Hold.COOLDOWN]


## The activity marks a unit shows, in tray order. `acts` is the unit's
## BattleSession.ACT_* bits, `hold` its BattleActivity.Hold (own units; -1
## when unknown or for enemies), `fired` whether it shot at the shown moment.
static func unit_kinds(own: bool, acts: int, hold: int, fired: bool) -> PackedStringArray:
	var out := PackedStringArray()
	if acts & BattleSession.ACT_MOVING != 0:
		out.append(MOVING)
	if fired:
		out.append(ENGAGED)
	if acts & BattleSession.ACT_RELOADING != 0:
		out.append(RELOADING)
	if own:
		if hold == BattleActivity.Hold.COOLDOWN:
			out.append(COOLDOWN)
		elif holding_fire(hold):
			out.append(HOLDING)
	return out


## The mark under `at` (a view-space point), or {} when none is. `marks` is
## the list ContextView records while it draws: {"kind", "rect", ...}. The
## first mark that contains the point wins, so the tray sits above the bars.
static func mark_at(marks: Array, at: Vector2) -> Dictionary:
	for m: Dictionary in marks:
		if (m["rect"] as Rect2).has_point(at):
			return m
	return {}


## The tooltip of one mark, in GlossaryTooltip's show_tip format ({title,
## text, value, change, see}). Activity and hold wording comes from the
## Glossary helpers verbatim. A mark's keys: "kind", "own" (bool), "hold"
## (BattleActivity.Hold or -1), "seconds" (left of the hold reason),
## "target" (the squad it fires at, "" if unknown), "value" (health 0..1).
static func mark_tip(mark: Dictionary) -> Dictionary:
	var kind := String(mark.get("kind", ""))
	var own := bool(mark.get("own", false))
	var hold := int(mark.get("hold", -1))
	var seconds := float(mark.get("seconds", 0.0))
	var text := ""
	var value := ""
	match kind:
		MOVING:
			text = Glossary.activity_text(BattleActivity.Squad.MOVING)
		ENGAGED:
			var target := String(mark.get("target", ""))
			text = Glossary.activity_text(BattleActivity.Squad.ENGAGED, target if not target.is_empty() else "the enemy")
		RELOADING:
			text = Glossary.hold_text(BattleActivity.Hold.RELOADING, seconds) if own \
				else Glossary._w("mark.reloading_enemy")
		HOLDING:
			if holding_fire(hold):
				text = Glossary.hold_text(hold, seconds)
		COOLDOWN:
			text = Glossary.hold_text(BattleActivity.Hold.COOLDOWN, seconds)
		HEALTH:
			text = Glossary._w("mark.health_text")
			value = "%d%% HP" % roundi(float(mark.get("value", 0.0)) * 100.0)
		REACTION:
			text = Glossary._w("mark.reaction_text")
		SPOTTED:
			text = Glossary._w("mark.spotted_text")
		IN_RANGE:
			text = Glossary._w("mark.in_range_text")
		NO_LOS:
			text = Glossary.hold_text(BattleActivity.Hold.NO_LOS)
		RANGE:
			text = Glossary._w("mark.range_text")
		BLOCKED:
			text = Glossary._w("mark.blocked_text")
		_:
			return {}
	return {"title": Glossary._t("mark." + kind, kind.capitalize()), "text": text, "value": value,
		"change": 0, "see": []}
