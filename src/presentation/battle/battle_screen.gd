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
## A seat with its own order vocabulary (sw-3gop, the arena): a command ring
## wedge was picked for creature `key`; the host carries out `act` (ArenaPlan
## ring acts: an order, an ability use, a maneuver, everyone, or an aim).
signal creature_acted(key: String, act: Dictionary)
## A command key of the seat's vocabulary went (ArenaPlan.key_pressed); the
## host resolves it against its selection and pointer (ArenaPlan.key_act).
signal creature_key(cmd: StringName, arg: int)
## The perspective picker changed whose view the seat observes (sw-3kdx);
## the host redraws (and rewatches a turn playing out).
signal perspective_changed(view: Perspective)

## An order action refused during playback (sw-bafi.2).
const ORDERS_LOCKED_NOTE: String = "Orders open in Planning"
## A planning action refused while a turn plays out (sw-bafi.9 U1 C8).
const PLANNING_ONLY_NOTE: String = "Available in Planning"

## Standalone only: the scenario and seat played.
@export var scenario: String = "duel_crossroads"
@export var player: int = 1
@export var seed_value: int = 1
## A host gives the seat later (the arena, at each match): no standalone
## battle starts without one.
var hosted: bool = false

var seat: BattleSeat
## The battlefield view the controllers read hits from and draw to.
var view: ContextView
var glossary: Glossary
var planning: BattlePlanning
var reactions: BattleReactions
var orders_box: VBoxContainer
var reactions_box: VBoxContainer
var radial: ReactionRadial
## Whose view is shown (sw-3kdx): offered while the seat has more than its
## own (BattleSeat.perspectives, the arena once the match is over); the host
## places it in its layout.
var view_pick: PerspectivePicker
## The seat's intents, ground tags and command marks over the view
## (BattleSeat.overlay_items; made by draw_into/attach).
var layer: JudgementLayer
## The seat's overlay items of the last show_battle ({} none): its panels'
## extras ("chips", "ground", "readings") are read from here.
var overlay: Dictionary = {}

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
var _driver: BattleDriver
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
	radial.picked.connect(planning.on_ring_picked)
	view_pick = PerspectivePicker.new()
	view_pick.tooltip_text = "Whose view of the battle is shown"
	view_pick.visible = false
	view_pick.picked.connect(pick_perspective)


func _ready() -> void:
	if seat == null and not hosted:
		_start_standalone()
	planning.listen_vocabulary()


func _exit_tree() -> void:
	planning.wait_forecasts()
	planning.quiet_vocabulary()


func _notification(what: int) -> void:
	# The parts a host never placed (the arena places view_pick and radial;
	# a lone screen in a test none) go with the screen.
	if what == NOTIFICATION_PREDELETE:
		_free_unplaced(orders_box)
		_free_unplaced(reactions_box)
		_free_unplaced(radial)
		_free_unplaced(view_pick)


## Frees part `n` unless it is gone already or a host placed it (a test may
## have freed it first, so it is checked untyped).
static func _free_unplaced(n: Variant) -> void:
	if is_instance_valid(n) and (n as Node).get_parent() == null:
		(n as Node).free()


## Wires the battlefield view's pointer signals to the planning controller.
func attach(v: ContextView) -> void:
	draw_into(v)
	view.battle_pressed.connect(planning.on_battle_pressed)
	view.battle_box.connect(planning.on_battle_box)
	view.deploy_dragged.connect(planning.on_deploy_dragged)
	view.deploy_faced.connect(planning.on_deploy_faced)


## Draws into view `v` (the seat's layer over it) without taking its pointer:
## a host that keeps its own battlefield input (the arena: its creature
## commands are not BattlePlanning's squad orders).
func draw_into(v: ContextView) -> void:
	view = v
	if layer != null and layer.get_parent() != null:
		layer.get_parent().remove_child(layer)
		layer.queue_free()
	layer = JudgementLayer.new()
	layer.name = "Judgement"
	layer.view = v
	v.add_child(layer)
	v.draw.connect(layer.queue_redraw)
	v.texts_from = [layer.say]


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


## A squad's name as the player sees it ("a squad" when out of sight).
func squad_name(eid: int, squad: int) -> String:
	return String(squad_obs(eid, squad).get("name", tr("names.squad.unknown")))


## A planning action while a turn plays out: refused, with the reason in the
## status line. True if refused; nothing in the game or the drafts changes.
func refused_in_playback() -> bool:
	if not is_playing():
		return false
	answer(PLANNING_ONLY_NOTE)
	refresh_requested.emit()
	return true


## What came of something the player asked for: `err` shows in the status line
## ("" clears it), and a refusal is heard.
func answer(err: String) -> void:
	hud_noted.emit(err)
	SoundDeck.play("order" if err.is_empty() else "refuse")


# --- drawing -------------------------------------------------------------------

## Draws battle eid with the planning overlays into the view; `inspected`
## is the squad whose card is open (-1 none).
func show_battle(eid: int, inspected: int = -1) -> void:
	var obs := observe_battle(eid)
	var pl := planning.planner(eid)
	pl.sync(obs)
	var fc: Dictionary = planning.forecasts.get(eid, {})
	# The seat's own overlay (sw-3kdx): its deploy arcs replace the planner's.
	overlay = seat.overlay_items(eid, is_playing())
	var deploy: Dictionary = overlay["deploy"] if overlay.has("deploy") else planning.deploy_overlay(pl)
	if not deploy.is_empty() and not overlay.has("deploy"):
		obs = pl.deploy_view(obs)
	var marks := {"deploy": deploy, "selected": pl.selection, "drafts": pl.drafts, "ghosts": fc.get("ghosts", {}),
		"contacts": fc.get("contacts", []), "blocked": fc.get("blocked", PackedInt64Array()), "reactable": reactions.reactable(eid), "inspected": inspected,
		"triggers": reactions.triggers(eid), "telegraphs": seat.telegraphs(eid), "terrain": seat.rules_of(eid),
		"pending": planning.pending.has(eid)}
	for k: String in ["forecast", "telegraphs", "terrain"]:
		if overlay.has(k):
			marks[k] = overlay[k]
	view.show_battle(obs, marks)
	_show_layer(overlay)
	sync_perspectives()


## Draws playback of record `rec` at `t` (0..1) of battle eid with the
## seat's observation `obs` of that moment ({}: observe_battle): the seat's
## layer items stay off while a turn plays out.
func show_frame(eid: int, rec: Dictionary, t: float, obs: Dictionary = {}, inspected: int = -1) -> void:
	var pl := planning.planner(eid)
	view.show_playback(rec, t, obs if not obs.is_empty() else observe_battle(eid), inspected, pl.selection)
	overlay = seat.overlay_items(eid, true)
	_show_layer(overlay)
	sync_perspectives()


## Sets the battle's selection (squad ids) the view rings and the panels follow.
func select_squads(eid: int, sids: Array) -> void:
	var sel: Array[int] = []
	for s: int in sids:
		sel.append(s)
	planning.planner(eid).selection = sel


## The command marks on the layer: the picked creature, an aim's targets and
## area ({} none; JudgementLayer.command).
func show_command(cmd: Dictionary) -> void:
	if layer != null:
		layer.show_command(cmd)


## Whether the layer draws the judgement bands and the opponent's intents.
func set_show_judgement(on: bool) -> void:
	if layer != null:
		layer.set_show_judgement(on)


func _show_layer(items: Dictionary) -> void:
	if layer == null:
		return
	layer.show_items(items.get("intents", []))
	layer.show_grounds(items.get("grounds", []))


## Offers the seat's perspectives on view_pick (hidden while it has only its own).
func sync_perspectives() -> void:
	if seat == null:
		return
	var offered := seat.perspectives()
	view_pick.visible = not offered.is_empty()
	if offered.is_empty():
		return
	if offered.size() != view_pick.views.size():
		view_pick.offer(offered, seat.perspective_names())
	var now := seat.perspective()
	if now != null:
		view_pick.show_view(now)


## Watches through `to` (the picker's choice) when the seat allows it.
func pick_perspective(to: Perspective) -> void:
	if seat == null or not seat.view_as(to):
		return
	view_pick.show_view(to)
	perspective_changed.emit(to)


## Rebuilds the orders panel and the reactions queue.
func refresh_panels() -> void:
	planning.refresh_panel(orders_box)
	reactions.refresh_panel(reactions_box)


## Hides the radial outside the reaction window (a seat's own command ring
## stays: it is planning); follows the seat's vocabulary.
func sync_radial() -> void:
	planning.listen_vocabulary()
	if not seat.is_reaction() and planning.ring_for.is_empty():
		radial.hide()


## Opens the seat vocabulary's command ring (BattlePlanning.open_ring) for
## creature `key` about `target` or battlefield point `point`, at `at`.
## `origin` is the view's offset in the radial's parent (ReactionRadial.open_ring).
func open_creature_ring(key: String, target: String, point: Variant, at: Vector2, how: String = "click", origin: Vector2 = Vector2.ZERO) -> bool:
	return planning.open_ring(key, target, point, at, how, origin)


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


## A lone battle on a fresh BattleSession (BattleDriver: the other seats on
## AI), the screen in its own layout.
func _start_standalone() -> void:
	_driver = BattleDriver.start(scenario, seed_value, player)
	if _driver == null:
		push_error("BattleScreen: cannot start scenario %s: %s" % [scenario, BattleSession.last_error])
		return
	_standalone = SessionSeat.new(_driver.battle_session(), player)
	seat = _standalone
	glossary = Glossary.from_templates(WorkshopRun.loader_for("core").templates)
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
	if seat.turns_resolved() != _turn_seen:
		_turn_seen = seat.turns_resolved()
		new_turn()
	sync_radial()
	var over := not seat.has_battle(_standalone.eid)
	_status.text = "Turn %d · %s%s" % [_turn_seen + 1, seat.phase_name(), "  (battle over)" if over else ""]
	if not over:
		show_battle(_standalone.eid)
		refresh_panels()


## Standalone: the player's window is done; the battle runs on to their next
## decision (BattleDriver.end_turn).
func end_turn() -> void:
	# A seat with its own vocabulary plays its own turns (sw-4upn.21: the arena).
	if seat != null and seat.order_vocabulary() != null:
		seat.end_turn()
		return
	if _driver == null:
		return
	planning.wait_forecasts()
	_driver.end_turn()
	_standalone_refresh()
