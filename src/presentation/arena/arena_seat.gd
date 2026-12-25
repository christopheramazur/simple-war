class_name ArenaSeat
extends SessionSeat
## The human handler's seat in a Creature Arena match (sw-4upn.11): the
## BattleSeat port the shared battle screen reads, over the match's
## BattleSession. Battle id 0.
##
## What differs from a plain SessionSeat: an arena turn is played by the
## match (ArenaMatch.play_turn: each creature judges its order, the AI handler
## answers), not by the session's own Planning, so orders are staged here as
## arena orders (`staged`, squad key -> order) for whoever plays the turn;
## deployment goes through ArenaMatch.set_deploy so the match keeps its
## drafts; the observation is the match's (the player's fog, as the arena
## draws it).

## Planner order types the arena has no counterpart for.
const NO_ARENA_ORDER: String = "creatures take no %s order"

var arena: ArenaMatch
## The handler's order vocabulary: the plan, the switch and the fills
## (sw-4upn.21); `staged` is its plan.
var orders: ArenaPlan
## Staged orders for the coming turn: squad key -> ArenaMatch order
## ({"type", "target", "x", "y"}); the same dictionary as orders.plan.
var staged: Dictionary:
	get:
		return orders.plan
	set(v):
		orders.plan = v
## The content the overlays name things by (sw-3kdx; default the arena catalogue's).
var templates: TemplateTable
## Whose view the seat observes through (sw-45su.8): its own, or once the
## match is over any perspective it offers (view_as).
var view: Perspective


func _init(m: ArenaMatch) -> void:
	super(m.battle_session(), ArenaMatch.HUMAN)
	arena = m
	orders = ArenaPlan.new(m)
	view = Perspective.of_player(ArenaMatch.HUMAN)


func order_vocabulary() -> RefCounted:
	return orders


## Plays the turn with the staged orders, the switch and the fills
## (ArenaPlan.play: ArenaMatch.play_turn).
func end_turn() -> bool:
	return orders.play()


func has_battle(id: int) -> bool:
	return id == eid and arena.run != null and not arena.is_over()


func is_planning() -> bool:
	return has_battle(eid)


func is_reaction() -> bool:
	return false


func phase_name() -> String:
	return "PLANNING" if is_planning() else "OVER"


func turns_resolved() -> int:
	return arena.turn


func observe(id: int) -> Dictionary:
	return observe_frame(id, -1)


## The battle as `view` saw it at playback frame `frame` (-1: now), the
## creatures under their display names (ArenaOverlays.named). Before the first
## turn the seat's own stand where they were placed: the battle keeps drafts
## hidden until turn 1's Reveal, so only this seat's picture moves them.
func observe_frame(id: int, frame: int) -> Dictionary:
	if id != eid:
		return {}
	var obs := ArenaOverlays.named(arena, _templates(), arena.observe(view, frame))
	if frame >= 0 or arena.turn > 0:
		return obs
	var at := {}
	for sq: Dictionary in obs.get("squads", []):
		var key := arena.key_of(int(sq["id"]))
		if arena.deploy.has(key) and arena.side_of(key) == player:
			at[int(sq["id"])] = {"x": roundi(arena.deploy[key].x) * Fixed.ONE, "y": roundi(arena.deploy[key].y) * Fixed.ONE,
				"facing": int(sq.get("facing", 0))}
	return BattlePlanner.placed_view(obs, at)


## The arena draws no telegraphs (its forecast is ArenaForecast's marks).
func telegraphs(_id: int) -> Array:
	return []


## The arena's overlay items for BattleScreen.show_battle (sw-3kdx,
## ArenaOverlays.items): forecast marks, deploy arcs and pins, intents,
## ground tags and matchup chips.
func overlay_items(id: int, playing: bool) -> Dictionary:
	return ArenaOverlays.items(arena, orders, _templates(), playing) if id == eid else {}


## Every side's view once the match is over; only its own before.
func perspectives() -> Array[Perspective]:
	if not arena.is_over():
		return []
	return PerspectivePicker.offered([ArenaMatch.HUMAN, ArenaMatch.AI])


## Their names on the picker.
func perspective_names() -> Dictionary:
	return {ArenaMatch.HUMAN: "you", ArenaMatch.AI: "opponent"}


func perspective() -> Perspective:
	return view


## Observes through `to` from now on; refused (false) while the match runs
## (ArenaMatch.may_view).
func view_as(to: Perspective) -> bool:
	if not arena.may_view(to):
		return false
	view = to
	return true


func _templates() -> TemplateTable:
	if templates == null:
		templates = BattleCatalog.arena().loader.templates
	return templates


## Stages the planner's drafts as arena orders (orders_to_arena); the
## refusals name the squads and orders the arena has no counterpart for.
func submit_orders(id: int, orders: Array) -> PackedStringArray:
	if id != eid:
		return PackedStringArray([NO_SEAT])
	var res := orders_to_arena(arena, orders)
	for k: String in res["orders"]:
		staged[k] = res["orders"][k]
	return res["refused"]


## Placements as ArenaMatch.set_deploy points (metres); a point outside the
## deploy arc, or a squad that is not a starter of this seat, is refused.
func submit_deployment(id: int, placements: Array) -> PackedStringArray:
	if id != eid:
		return PackedStringArray([NO_SEAT])
	var out := PackedStringArray()
	var key_of := _keys()
	for p: Dictionary in placements:
		var key := String(key_of.get(int(p.get("squad", -1)), ""))
		if not key.begins_with("p%d_" % player):
			out.append("squad %d is not yours" % int(p.get("squad", -1)))
			continue
		var at := Vector2(float(p.get("x", 0)), float(p.get("y", 0))) / Fixed.ONE
		if not arena.set_deploy(key, at):
			out.append("%s cannot land there" % key)
	return out


## The arena does not forecast through the session's Planning (its forecast
## is ArenaForecast, over the judged turn).
func forecast(_id: int, _orders: Array) -> Dictionary:
	return {}


func forecast_job(_id: int, _orders: Array) -> Callable:
	return Callable()


func reaction_opportunities() -> Array:
	return []


func submit_reaction(_id: int, _squad: int, _reaction: String, _trigger: int) -> String:
	return "creatures react on their own"


## BattlePlanner orders ({"squad": sid, "type", "x"/"y" fixed point,
## "target": sid}) as ArenaMatch orders by squad key: {"orders": {key: order},
## "refused": PackedStringArray}. move -> MOVE (metres), attack -> ATTACK,
## attack_move -> ADVANCE, hold -> HOLD, fall_back -> FALL_BACK; anything
## else, or a squad not in the match, is refused.
static func orders_to_arena(m: ArenaMatch, orders: Array) -> Dictionary:
	var key_of := {}
	for k: String in m.run.sids:
		key_of[int(m.run.sids[k])] = k
	var out := {}
	var refused := PackedStringArray()
	for o: Dictionary in orders:
		var key := String(key_of.get(int(o.get("squad", -1)), ""))
		var type := String(o.get("type", ""))
		if key.is_empty():
			refused.append("no creature %d" % int(o.get("squad", -1)))
			continue
		match type:
			"move":
				out[key] = {"type": ArenaMatch.MOVE, "x": roundi(float(o["x"]) / Fixed.ONE), "y": roundi(float(o["y"]) / Fixed.ONE)}
			"attack":
				var target := String(key_of.get(int(o.get("target", -1)), ""))
				if target.is_empty():
					refused.append("%s: no creature to attack" % key)
				else:
					out[key] = {"type": ArenaMatch.ATTACK, "target": target}
			"attack_move":
				out[key] = {"type": ArenaMatch.ADVANCE}
			"hold":
				out[key] = {"type": ArenaMatch.HOLD}
			"fall_back":
				out[key] = {"type": ArenaMatch.FALL_BACK}
			_:
				refused.append("%s: %s" % [key, NO_ARENA_ORDER % type])
	return {"orders": out, "refused": refused}


func _keys() -> Dictionary:
	var key_of := {}
	for k: String in arena.run.sids:
		key_of[int(arena.run.sids[k])] = k
	return key_of
