class_name BattleSeat
extends RefCounted
## One player's seat in one or more battles, as the battle screen sees it
## (sw-4upn.9): the only way BattleScreen and its controllers reach the game.
## Battles are named by an id (the engagement id in the war room; a fixed id
## for a lone BattleSession). This base is the port and plays nothing: every
## query is empty and every input refused. Adapters: GameClientSeat (the war
## room's battles through the overworld's GameClient) and SessionSeat (one
## BattleSession, e.g. the screen run standalone).

const NO_SEAT: String = "no battle here"

## The seat's player (Perspective.NO_PLAYER: watching as no one player).
var player: int = Perspective.NO_PLAYER


func has_battle(_eid: int) -> bool:
	return false


func battle_ids() -> PackedInt64Array:
	return PackedInt64Array()


func is_planning() -> bool:
	return false


func is_reaction() -> bool:
	return false


func phase_name() -> String:
	return ""


## Turns resolved so far; a change means a new turn started.
func turns_resolved() -> int:
	return 0


## The battle as this player sees it ({} none).
func observe(_eid: int) -> Dictionary:
	return {}


## The battle's public rules (battlefield and terrain), or null.
func rules_of(_eid: int) -> BattleRules:
	return null


func telegraphs(_eid: int) -> Array:
	return []


func submit_orders(_eid: int, _orders: Array) -> PackedStringArray:
	return PackedStringArray([NO_SEAT])


func submit_deployment(_eid: int, _placements: Array) -> PackedStringArray:
	return PackedStringArray([NO_SEAT])


## Placements of squads arriving in the battle (planner display IDs).
func submit_arrival(_eid: int, _placements: Array) -> PackedStringArray:
	return PackedStringArray([NO_SEAT])


## The intent forecast of these drafted orders, computed now.
func forecast(_eid: int, _orders: Array) -> Dictionary:
	return {}


## The same forecast as a job safe to run on a worker thread (invalid = none).
func forecast_job(_eid: int, _orders: Array) -> Callable:
	return Callable()


## [{"engagement", "squad", "trigger", "reactions"}] across the seat's battles.
func reaction_opportunities() -> Array:
	return []


func submit_reaction(_eid: int, _squad: int, _reaction: String, _trigger: int) -> String:
	return NO_SEAT


## Per commander of the player in the battle, its reserves (GameClient.reserves).
func reserves(_eid: int) -> Array:
	return []


func reinforce(_commander: int, _squad: int) -> String:
	return NO_SEAT


## A squad template's display name by template index.
## The seat's own order vocabulary (sw-4upn.21), or null when the battle takes
## the shared planner's orders. A seat with one (ArenaSeat: ArenaPlan) plans
## and plays its turns through it; BattleScreen.end_turn calls end_turn().
func order_vocabulary() -> RefCounted:
	return null


## Plays the coming turn with the seat's own vocabulary; false, with nothing
## changed, for a seat whose turns another driver ends (or that refused).
func end_turn() -> bool:
	return false


## Overlay items a seat draws over its battle (sw-3kdx), merged by
## BattleScreen.show_battle; {} for a seat with nothing of its own. Keys the
## battle view knows ("forecast", "deploy", "terrain", "telegraphs") replace
## the screen's own; "intents" and "grounds" go to the screen's
## JudgementLayer; anything else ("chips", "ground", "readings": the arena's)
## stays in BattleScreen.overlay for the host's panels. `playing`: a resolved
## turn is playing out.
func overlay_items(_eid: int, _playing: bool) -> Dictionary:
	return {}


## The perspectives the seat may watch through now (BattleScreen.view_pick
## offers them); [] while it has only its own.
func perspectives() -> Array[Perspective]:
	return []


## Player ID -> name for the perspective picker.
func perspective_names() -> Dictionary:
	return {}


## The perspective the seat observes through (null: its player's own).
func perspective() -> Perspective:
	return null


## Observes through `view` from now on; false (nothing changed) when refused.
func view_as(_view: Perspective) -> bool:
	return false


func squad_name(_tmpl: int) -> String:
	return ""


## What the player calls a battle, and a commander in it.
func battle_name(eid: int) -> String:
	return "Battle %d" % ((eid & 0xffffffff) + 1)


func commander_name(_cid: int) -> String:
	return ""
