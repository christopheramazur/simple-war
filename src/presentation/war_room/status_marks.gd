class_name StatusMarks
extends RefCounted
## Status marks on the battle area (sw-ll4.27.6): which marks a unit shows,
## what a point over one means, and the tooltip each mark shows. Pure: no
## drawing and no state. ContextView draws the marks and records where each
## one sits; this file decides what they say.
##
## The crosshair means the unit fired. The sim's ACT_ATTACKING bit is also
## set while a unit waits out its cooldown, so it never draws the crosshair
## on its own: playback reads the shot from the volleys at the shown frame,
## the live view from "attacking and no hold reason" (live_fired).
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

## The unit-tray kinds, in the order they sit in the tray.
const TRAY: Array = [MOVING, ENGAGED, RELOADING, HOLDING, COOLDOWN]


## True when a live (observed) own unit fired on the last completed tick:
## attacking, and no hold reason. BattleActivity.hold is NONE only after a
## shot or when nothing blocks; attacking with nothing blocking can only be
## a shot, because a cooling unit reports COOLDOWN.
static func live_fired(acts: int, hold: int) -> bool:
	return acts & BattleSession.ACT_ATTACKING != 0 and hold == BattleActivity.Hold.NONE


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
## (BattleActivity.Hold or -1), "ticks" (turns left of the hold reason),
## "target" (the squad it fires at, "" if unknown), "value" (health 0..1).
static func mark_tip(mark: Dictionary) -> Dictionary:
	var kind := String(mark.get("kind", ""))
	var own := bool(mark.get("own", false))
	var hold := int(mark.get("hold", -1))
	var ticks := int(mark.get("ticks", 0))
	var text := ""
	var value := ""
	match kind:
		MOVING:
			text = Glossary.activity_text(BattleActivity.Squad.MOVING)
		ENGAGED:
			var target := String(mark.get("target", ""))
			text = Glossary.activity_text(BattleActivity.Squad.ENGAGED, target if not target.is_empty() else "the enemy")
		RELOADING:
			text = Glossary.hold_text(BattleActivity.Hold.RELOADING, ticks) if own \
				else Glossary._t("mark.reloading_enemy", "Its weapon is reloading")
		HOLDING:
			if holding_fire(hold):
				text = Glossary.hold_text(hold, ticks)
		COOLDOWN:
			text = Glossary.hold_text(BattleActivity.Hold.COOLDOWN, ticks)
		HEALTH:
			text = Glossary._t("mark.health_text", "Share of its hit points left")
			value = "%d%% HP" % roundi(float(mark.get("value", 0.0)) * 100.0)
		REACTION:
			text = Glossary._t("mark.reaction_text",
				"It can react once orders are revealed. The glyph is its queued reaction; ! means none is queued yet.")
		SPOTTED:
			text = Glossary._t("mark.spotted_text", "Seen through an ally's spotting, not by this squad's own sight.")
		IN_RANGE:
			text = Glossary._t("mark.in_range_text", "One of our units has a shot at it: in range, with a line of fire.")
		NO_LOS:
			text = Glossary.hold_text(BattleActivity.Hold.NO_LOS)
		RANGE:
			text = Glossary._t("mark.range_text", "The reach of this squad's longest weapon.")
		_:
			return {}
	return {"title": Glossary._t("mark." + kind, kind.capitalize()), "text": text, "value": value,
		"change": 0, "see": []}
