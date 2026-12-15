class_name BattleScreen
extends Control
## The battle view's controls (sw-4upn.9, out of war_room.gd): planning
## (BattlePlanning) and reactions (BattleReactions) over a battlefield
## ContextView, with the orders panel, the reactions queue and the reaction
## radial. It reaches the game only through a BattleSeat, never the overworld.
##
## Hosted: the war room makes one, gives it a GameClientSeat, its ContextView
## (attach) and the queries below, places orders_box, reactions_box and radial
## in its own layout, and listens to the signals. Standalone (F6, no seat
## given): it plays `scenario` as `player` on a SessionSeat over a fresh
## BattleSession against a ProfileController, in its own layout.
##
## Signals go up to the host; the screen changes nothing of the host's.

## Panels or the view need rebuilding (the host's queued refresh).
signal refresh_requested
## Only the battlefield needs redrawing (a forecast landed).
signal redraw_requested
## A UI action for the match log.
signal noted(text: String)
## The status line's note ("" clears it).
signal hud_noted(text: String)
## A left click on the battlefield: the squad hit (-1 = empty ground) to inspect.
signal squad_clicked(squad: int)
## A right click in playback: compare the squad hit with the anchor (sw-bafi.8).
signal compare_requested(squad: int)
## A playback click changed what the squad card shows.
signal card_refresh_requested
## The host should focus battle eid (jump to a reaction).
signal focus_requested(eid: int)
## A right click with nothing selected: the host clears its selection.
signal deselect_requested

## An order action refused during playback (sw-bafi.2).
const ORDERS_LOCKED_NOTE: String = "Orders open in Planning"
## A planning action refused while a turn plays out (sw-bafi.9 U1 C8).
const PLANNING_ONLY_NOTE: String = "Available in Planning"

## Standalone only: the scenario and seat played.
@export var scenario: String = "duel_crossroads"
@export var player: int = 1
@export var seed_value: int = 1

var seat: BattleSeat
## The battlefield view the controllers read hits from and draw to.
var view: ContextView
var glossary: Glossary
var planning: BattlePlanning
var reactions: BattleReactions
var orders_box: VBoxContainer
var reactions_box: VBoxContainer
var radial: ReactionRadial

## Host queries (defaults: a lone battle with no playback or replay).
## () -> int: the focused battle's id, -1 outside a battle.
var focus_of: Callable
## () -> bool: a resolved turn is playing out (orders refused).
var playing: Callable
## () -> bool: a recorded match is watched.
var replaying: Callable
## (eid) -> Dictionary: the battle observation (default seat.observe; the
## war room's is cached per refresh).
var observer: Callable = Callable()

var _standalone: SessionSeat
var _opponents: Dictionary = {}
var _status: Label
var _turn_seen: int = -1


func _init() -> void:
	focus_of = _standalone_eid
	playing = func() -> bool: return false
	replaying = func() -> bool: return false
	planning = BattlePlanning.new(self)
	reactions = BattleReactions.new(self)
	orders_box = VBoxContainer.new()
	orders_box.name = "Orders"
	reactions_box = VBoxContainer.new()
	reactions_box.name = "Reactions"
	reactions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	radial = ReactionRadial.new()
	radial.hide()
	radial.chosen.connect(reactions.on_reaction_chosen)


func _ready() -> void:
	if seat == null:
		_start_standalone()


func _exit_tree() -> void:
	planning.wait_forecasts()


## Wires the battlefield view's pointer signals to the planning controller.
func attach(v: ContextView) -> void:
	view = v
	view.battle_pressed.connect(planning.on_battle_pressed)
	view.battle_box.connect(planning.on_battle_box)
	view.deploy_dragged.connect(planning.on_deploy_dragged)
	view.deploy_faced.connect(planning.on_deploy_faced)


# --- queries -------------------------------------------------------------------

func focus() -> int:
	return focus_of.call()


func is_playing() -> bool:
	return playing.call()


func is_replay() -> bool:
	return replaying.call()


func observe_battle(eid: int) -> Dictionary:
	return observer.call(eid) if observer.is_valid() else seat.observe(eid)


## One squad of a battle's observation ({} unseen).
func squad_obs(eid: int, squad: int) -> Dictionary:
	for sq: Dictionary in observe_battle(eid).get("squads", []):
		if sq["id"] == squad:
			return sq
	return {}


static func battle_name(eid: int) -> String:
	return "Battle %d" % ((eid & 0xffffffff) + 1)


## A planning action while a turn plays out: refused, with the reason in the
## status line. True if refused; nothing in the game or the drafts changes.
func refused_in_playback() -> bool:
	if not is_playing():
		return false
	hud_noted.emit(PLANNING_ONLY_NOTE)
	refresh_requested.emit()
	return true


# --- drawing -------------------------------------------------------------------

## Draws battle eid with the planning overlays into the view; `inspected`
## is the squad whose card is open (-1 none).
func show_battle(eid: int, inspected: int = -1) -> void:
	var obs := observe_battle(eid)
	var pl := planning.planner(eid)
	pl.sync(obs)
	var fc: Dictionary = planning.forecasts.get(eid, {})
	var deploy := planning.deploy_overlay(pl)
	if not deploy.is_empty():
		obs = pl.deploy_view(obs)
	view.show_battle(obs, {"deploy": deploy, "selected": pl.selection, "drafts": pl.drafts, "ghosts": fc.get("ghosts", {}),
		"contacts": fc.get("contacts", []), "reactable": reactions.reactable(eid), "inspected": inspected,
		"triggers": reactions.triggers(eid), "telegraphs": seat.telegraphs(eid), "terrain": seat.rules_of(eid),
		"pending": planning.pending.has(eid)})


## Rebuilds the orders panel and the reactions queue.
func refresh_panels() -> void:
	planning.refresh_panel(orders_box)
	reactions.refresh_panel(reactions_box)


## Hides the radial outside the reaction window.
func sync_radial() -> void:
	if not seat.is_reaction():
		radial.hide()


## A new turn: forecasts and reactions start over; drafts too, except those
## queued while orders were locked.
func new_turn() -> void:
	planning.new_turn()
	reactions.new_turn()


## A panel heading; defined terms in it are hoverable.
func title(text: String) -> GlossaryLabel:
	var l := GlossaryLabel.new()
	l.glossary = glossary
	l.theme_type_variation = &"DimLabel"
	l.set_linked(text)
	return l


static func clear(parent: Node) -> void:
	for c in parent.get_children():
		parent.remove_child(c)
		c.queue_free()


# --- standalone (F6) -----------------------------------------------------------

func _standalone_eid() -> int:
	return _standalone.eid if _standalone != null else -1


## A lone battle on a fresh BattleSession, the screen in its own layout.
func _start_standalone() -> void:
	var l := WorkshopRun.loader_for("core")
	var session := BattleSession.create(l.templates, l.data_hash, scenario, seed_value)
	if session == null:
		push_error("BattleScreen: cannot start scenario %s: %s" % [scenario, BattleSession.last_error])
		return
	_standalone = SessionSeat.new(session, player)
	seat = _standalone
	glossary = Glossary.from_templates(l.templates)
	for p: int in session.players():
		if p != player:
			var c := ProfileController.new(p, {}, seed_value)
			c.set_battle_rules(session.rules)
			_opponents[p] = c
	_turn_seen = seat.turns_resolved()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(row)
	var v := ContextView.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.art = ArtSet.core()
	row.add_child(v)
	attach(v)
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(320, 0)
	row.add_child(side)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_status)
	side.add_child(orders_box)
	side.add_child(reactions_box)
	var end := Button.new()
	end.name = "EndTurn"
	end.text = "End turn"
	end.pressed.connect(end_turn)
	side.add_child(end)
	add_child(radial)
	refresh_requested.connect(_standalone_refresh)
	redraw_requested.connect(_standalone_refresh)
	hud_noted.connect(func(t: String) -> void: _status.tooltip_text = t)
	noted.connect(func(t: String) -> void: print(t))
	squad_clicked.connect(func(_s: int) -> void: _standalone_refresh())
	_standalone_refresh.call_deferred()


func _standalone_refresh() -> void:
	if _standalone == null or not is_inside_tree():
		return
	var s := _standalone.session
	if seat.turns_resolved() != _turn_seen:
		_turn_seen = seat.turns_resolved()
		new_turn()
	sync_radial()
	_status.text = "Turn %d · %s%s" % [s.state.turn + 1, seat.phase_name(), "  (battle over)" if s.is_over() else ""]
	if seat.has_battle(_standalone.eid):
		show_battle(_standalone.eid)
		refresh_panels()


## Standalone: the player's turn is done. The opponents order and react,
## everyone readies, and the battle runs to the next Planning (or its end).
func end_turn() -> void:
	if _standalone == null:
		return
	planning.wait_forecasts()
	var s := _standalone.session
	var start_turn := s.state.turn
	var guard := 0
	while not s.is_over() and guard < 8:
		guard += 1
		match s.clock.phase:
			PulseClock.Phase.PLANNING:
				for p: int in _opponents:
					var c: ProfileController = _opponents[p]
					if s.state.deploying and c.has_method("deploy"):
						var placements: Array = c.call("deploy", s.observe(p))
						if not placements.is_empty():
							s.submit_deployment(p, placements)
					s.submit_orders(p, (_opponents[p] as ProfileController).orders(s.observe(p)))
			PulseClock.Phase.REACTION:
				for p: int in _opponents:
					for re: Dictionary in (_opponents[p] as ProfileController).reactions(s.reaction_opportunities(p)):
						s.submit_reaction(p, re["squad"], re["reaction"], re["trigger"])
			PulseClock.Phase.INTERMISSION:
				pass
			_:
				break
		for p: int in s.players():
			s.ready(p)
		# The player's own reaction window waits for them.
		if s.clock.phase == PulseClock.Phase.REACTION and not seat.reaction_opportunities().is_empty():
			break
		if s.clock.phase == PulseClock.Phase.PLANNING and s.state.turn != start_turn:
			break
	_standalone_refresh()
