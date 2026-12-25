class_name BattlePlanning
extends RefCounted
## The battle screen's planning controller (sw-4upn.9, out of war_room.gd):
## a BattlePlanner per battle, the drafts sent as orders, deployment and
## arrival placements, intent forecasts on worker threads, orders queued
## outside Planning, the battlefield's pointer and command input, and the
## orders and reserves panel.
##
## Owns: planners, forecasts, forecast jobs, pending (queued drafts), the
## armed attack-move. Reaches the game only through screen.seat; what the host
## must hear goes up as BattleScreen signals.

var screen: BattleScreen
## eid -> BattlePlanner
var planners: Dictionary = {}
## eid -> the last finished IntentForecast for its drafts
var forecasts: Dictionary = {}
## eid -> {"task", "token", "out", "again"}: forecasts running on a worker
## thread ("again": the drafts changed meanwhile, forecast once more).
var forecast_jobs: Dictionary = {}
var _forecast_token: int = 0
## False: forecasts run on the calling thread (tests, captures).
var threaded_forecasts: bool = true
## eid -> true: drafts drawn outside Planning, sent when Planning returns.
var pending: Dictionary = {}
## Attack-move (A) armed: the next right click moves attacking.
var attack_armed: bool = false
## Hash of what the orders panel last showed (refresh_panel); null = rebuild.
var _panel_key: Variant = null
## The seat's own order vocabulary this listens to (BattleSeat.order_vocabulary,
## sw-3gop; null: the battle takes the squad planner's orders). One with
## command rings and keys (ArenaPlan: ring, ring_title, command_keys,
## key_pressed) drives creatures through open_ring and creature_key.
var vocabulary: Variant = null
## The command ring open for a creature of the vocabulary: {"key", "items"}.
var ring_for: Dictionary = {}


func _init(s: BattleScreen) -> void:
	screen = s


# --- a seat's own order vocabulary (sw-3gop) ------------------------------------

## Follows the seat's vocabulary: its command keys go on while the screen is
## in the tree (the host leaves its squad PlanningInput off meanwhile: the
## keys overlap) and their presses go up as BattleScreen.creature_key.
func listen_vocabulary() -> void:
	var v: Variant = screen.seat.order_vocabulary() if screen.seat != null else null
	if v == vocabulary:
		return
	quiet_vocabulary()
	vocabulary = v
	if v == null or not v.has_method("command_keys"):
		return
	v.key_pressed.connect(screen.creature_key.emit)
	if screen.is_inside_tree():
		v.command_keys().enable(screen)


## Stops listening to the vocabulary's command keys.
func quiet_vocabulary() -> void:
	if vocabulary != null and vocabulary.has_method("command_keys"):
		if vocabulary.key_pressed.is_connected(screen.creature_key.emit):
			vocabulary.key_pressed.disconnect(screen.creature_key.emit)
		if screen.is_inside_tree():
			vocabulary.command_keys().disable(screen)
	vocabulary = null
	ring_for = {}


## Opens the vocabulary's command ring for creature `key` about `target` (a
## creature key; itself for its own ring) or battlefield point `point`, at
## `at` in the radial's parent coordinates, "click" or "hold"
## (ReactionRadial.mode). False when the seat has no rings or nothing to say.
func open_ring(key: String, target: String, point: Variant, at: Vector2, how: String, origin: Vector2 = Vector2.ZERO) -> bool:
	listen_vocabulary()
	if vocabulary == null or not vocabulary.has_method("ring") or screen.refused_in_playback():
		return false
	var list: Array = vocabulary.ring(key, target, point)
	if list.is_empty():
		return false
	ring_for = {"key": key, "items": list}
	screen.radial.open_ring(at, list, vocabulary.ring_title(key, target), how, origin)
	return true


## A wedge of the open command ring picked: its act goes up to the host
## (BattleScreen.creature_acted), which carries it out.
func on_ring_picked(i: int) -> void:
	var list: Array = ring_for.get("items", [])
	if i < 0 or i >= list.size():
		return
	var key := String(ring_for["key"])
	ring_for = {}
	screen.creature_acted.emit(key, list[i]["act"])


## The planner for one of the player's battles (made on first use).
func planner(eid: int) -> BattlePlanner:
	if not planners.has(eid):
		var pl := BattlePlanner.new(screen.seat.player)
		pl.rules = screen.seat.rules_of(eid)
		pl.sync(screen.observe_battle(eid))
		pl.changed.connect(on_order.bind(eid))
		pl.deploy_changed.connect(on_deploy.bind(eid))
		pl.selection_changed.connect(on_selection.bind(eid))
		planners[eid] = pl
	return planners[eid]


## The focused battle's planner (null outside a battle).
func focused() -> BattlePlanner:
	var eid := screen.focus()
	return null if eid < 0 else planner(eid)


## Drops the planners and forecasts of battles the seat no longer has.
func prune() -> void:
	for eid: int in planners.keys():
		if not screen.seat.has_battle(eid):
			planners.erase(eid)
			forecasts.erase(eid)


## Everything planned dropped (a replay seek, a new view).
func reset() -> void:
	planners = {}
	forecasts = {}


## The next refresh_panel rebuilds the orders panel whatever it shows.
func forget_panel() -> void:
	_panel_key = null


## The selection changed. In Planning it goes through the drafts as it always
## has (submit and forecast, which keeps the forecast warm); elsewhere it only
## redraws, so a selection never queues orders (sw-bafi.2).
func on_selection(eid: int) -> void:
	SoundDeck.play("select")
	if not screen.is_playing() and screen.seat.is_planning():
		on_draft(eid)
	else:
		screen.refresh_requested.emit()


## The player gave or changed an order: it goes out, and is heard.
func on_order(eid: int) -> void:
	SoundDeck.play("radio" if screen.seat.order_vocabulary() == null else "order")
	on_draft(eid)


## Drafts changed: submit them and refresh the forecast. Outside Planning
## the game takes no orders: the drafts are kept, marked pending, and sent
## when Planning returns (sw-ip8.7).
func on_draft(eid: int) -> void:
	var seat := screen.seat
	if not seat.has_battle(eid):
		return
	if screen.observe_battle(eid).get("arrival", false):
		screen.refresh_requested.emit()  # a joiner gives no orders before Reveal, only placements
		return
	var orders: Array = planner(eid).orders()
	if seat.is_planning():
		pending.erase(eid)
		var errs := seat.submit_orders(eid, orders)
		forecast(eid, orders)
		screen.noted.emit("%s orders: %s%s" % [screen.seat.battle_name(eid), orders_text(orders), "" if errs.is_empty() else " - refused: " + "; ".join(errs)])
	else:
		pending[eid] = true
		screen.hud_noted.emit("moves are locked until Planning: your drawn orders are queued")
		screen.noted.emit("%s orders drawn in the %s phase (queued for Planning): %s" % [screen.seat.battle_name(eid), seat.phase_name(), orders_text(orders)])
	screen.refresh_requested.emit()


## Whether the player can place squads in the focused battle now: Planning
## of a deploying battle with an own area, not watching a replay or playback.
func deploying_now(pl: BattlePlanner) -> bool:
	return pl != null and pl.can_deploy() and not screen.is_replay() and not screen.is_playing() \
		and screen.seat.is_planning()


## The battle view's deployment overlay ({} unless deploying_now).
func deploy_overlay(pl: BattlePlanner) -> Dictionary:
	if not deploying_now(pl):
		return {}
	return {"player": screen.seat.player, "areas": pl.areas, "own": pl.placeable(), "snap": pl.snap}


## Deployment placements changed: submit them. Battle squads' placements go
## through submit_deployment while the battle deploys, arriving squads'
## through submit_arrival (their only ways to the game). The draft stays in
## the planner either way.
func on_deploy(eid: int) -> void:
	var seat := screen.seat
	var pl: BattlePlanner = planners.get(eid)
	if pl == null or not seat.has_battle(eid) or not seat.is_planning():
		return
	var errs := PackedStringArray()
	var parts := PackedStringArray()
	if pl.deploying and pl.area.size != Vector2.ZERO:
		var placements := pl.deployment()
		var e := seat.submit_deployment(eid, placements)
		errs.append_array(e)
		parts.append("deployment: %s%s" % [placements_text(placements), "" if e.is_empty() else " - refused: " + "; ".join(e)])
	if pl.arrival_area.size != Vector2.ZERO:
		var placements := pl.arrival()
		var e := seat.submit_arrival(eid, placements)
		errs.append_array(e)
		parts.append("arrival: %s%s" % [placements_text(placements), "" if e.is_empty() else " - refused: " + "; ".join(e)])
	if not screen.observe_battle(eid).get("arrival", false):
		forecast(eid, pl.orders())  # the ghosts start from the placed squads (sw-bafi.17)
	screen.answer("" if errs.is_empty() else "placement refused: " + "; ".join(errs))
	screen.noted.emit("%s %s" % [screen.seat.battle_name(eid), "; ".join(parts)])
	screen.refresh_requested.emit()


static func placements_text(placements: Array) -> String:
	if placements.is_empty():
		return "automatic"
	var parts := PackedStringArray()
	for d: Dictionary in placements:
		parts.append("squad %d at (%.0f, %.0f) facing %d°" % [int(d["squad"]) & 0xffff, float(d["x"]) / ContextView.ONE,
			float(d["y"]) / ContextView.ONE, roundi(float(d["facing"]) / Fixed.ANGLE_FULL * 360.0)])
	return ", ".join(parts)


## A squad (or the selected group) dragged in the battle view while deploying.
func on_deploy_dragged(ids: Array, anchor: int, delta: Vector2) -> void:
	var pl := focused()
	if deploying_now(pl):
		pl.drag(ids, anchor, delta)


## The facing handle dragged while deploying.
func on_deploy_faced(ids: Array, toward: Vector2) -> void:
	var pl := focused()
	if deploying_now(pl):
		pl.face(ids, toward)


## "Reset to automatic": the focused battle's placements dropped.
func reset_deployment() -> void:
	var pl := focused()
	if deploying_now(pl):
		pl.reset_deployment()


## Forecasts a battle's drafts on a worker thread; the ghosts show when it
## is done. A forecast already running for the battle runs once more
## afterwards, with the drafts as they are then.
func forecast(eid: int, orders: Array) -> void:
	if not threaded_forecasts:
		forecasts[eid] = screen.seat.forecast(eid, orders)
		return
	if forecast_jobs.has(eid):
		forecast_jobs[eid]["again"] = true
		return
	PerfRecorder.begin(&"forecast_snapshot")
	var job := screen.seat.forecast_job(eid, orders)
	PerfRecorder.end(&"forecast_snapshot")
	if not job.is_valid():
		forecasts.erase(eid)
		return
	_forecast_token += 1
	var token := _forecast_token
	var out := {}
	var task := WorkerThreadPool.add_task(func() -> void:
		out["result"] = job.call()
		_forecast_done.call_deferred(eid, token), false, "intent forecast")
	forecast_jobs[eid] = {"task": task, "token": token, "out": out, "again": false}


## A forecast finished: its ghosts show, and if the drafts changed while it
## ran, the battle is forecast again.
func _forecast_done(eid: int, token: int) -> void:
	var j: Dictionary = forecast_jobs.get(eid, {})
	if j.is_empty() or j["token"] != token:
		return  # already collected by wait_forecasts
	forecast_jobs.erase(eid)
	WorkerThreadPool.wait_for_task_completion(j["task"])
	if not screen.seat.has_battle(eid) or not screen.seat.is_planning():
		return
	forecasts[eid] = j["out"].get("result", {})
	if j["again"] and planners.has(eid):
		forecast(eid, (planners[eid] as BattlePlanner).orders())
	screen.redraw_requested.emit()


## Waits for every running forecast and keeps its result. The turn must not
## resolve while one runs, and tests use it to see the ghosts at once.
func wait_forecasts() -> void:
	for eid: int in forecast_jobs.keys():
		var j: Dictionary = forecast_jobs[eid]
		forecast_jobs.erase(eid)
		WorkerThreadPool.wait_for_task_completion(j["task"])
		var seat := screen.seat
		if seat != null and seat.has_battle(eid) and seat.is_planning():
			forecasts[eid] = j["out"].get("result", {})


## A new turn: forecasts start over; drafts too, except those queued while
## orders were locked.
func new_turn() -> void:
	for eid: int in planners:
		if not pending.has(eid):
			(planners[eid] as BattlePlanner).drafts = {}
	forecasts = {}


## Sends drafts queued outside Planning, now that Planning is back.
func flush_pending() -> void:
	if not screen.seat.is_planning():
		return
	for eid: int in pending.keys():
		if screen.seat.has_battle(eid):
			screen.noted.emit("sending the queued orders for " + screen.seat.battle_name(eid))
			on_draft(eid)
		else:
			pending.erase(eid)


static func orders_text(orders: Array) -> String:
	if orders.is_empty():
		return "none"
	var parts := PackedStringArray()
	for o: Dictionary in orders:
		var t := String(o.get("type", "?"))
		if o.has("x"):
			t += " to (%.0f, %.0f)" % [float(o["x"]) / ContextView.ONE, float(o["y"]) / ContextView.ONE]
		if o.has("target"):
			t += " squad %d" % (int(o["target"]) & 0xffff)
		parts.append("squad %d %s" % [int(o["squad"]) & 0xffff, t])
	return ", ".join(parts)


## A press on the battlefield (ContextView.battle_pressed).
func on_battle_pressed(at: Vector2, button: int, shift: bool, ctrl: bool, alt: bool, double: bool) -> void:
	var pl := focused()
	if pl == null:
		return
	var hit := screen.view.squad_at(at)
	if button == MOUSE_BUTTON_LEFT and (hit >= 0 or not (shift or ctrl)):
		screen.squad_clicked.emit(hit)  # any squad in sight: its card (empty ground closes it)
	if screen.is_playing():
		# Playback: selection and inspection, never orders (sw-bafi.2). The
		# card is for the moment shown, so it is built now (sw-bafi.1).
		if button == MOUSE_BUTTON_LEFT:
			playback_click(pl, hit, shift, ctrl)
		elif button == MOUSE_BUTTON_RIGHT:
			# The comparison menu (sw-bafi.8): the squad under the cursor against
			# the anchor. It issues no order, so nothing is refused here.
			screen.compare_requested.emit(hit)
		else:
			refuse_orders()
		screen.card_refresh_requested.emit()
		return
	if screen.seat.is_reaction():
		if button == MOUSE_BUTTON_LEFT and hit >= 0:
			if pl.own_squads().has(hit):
				pl.select([hit])  # highlights what it would react to
			screen.reactions.open_radial(screen.focus(), hit)
		return
	if not screen.seat.is_planning():
		return
	if button == MOUSE_BUTTON_LEFT:
		if hit >= 0 and pl.own_squads().has(hit):
			if double:
				pl.select_type(hit, Rect2(Vector2.ZERO, Vector2(1e9, 1e9)), shift)
			else:
				pl.select([hit], shift, ctrl)
		elif hit < 0 and not shift and not ctrl:
			pl.deselect()
		return
	if button != MOUSE_BUTTON_RIGHT:
		return
	if pl.selection.is_empty():
		screen.deselect_requested.emit()
		return
	if hit >= 0 and not pl.own_squads().has(hit):
		pl.attack(hit)
	else:
		pl.move_to(at, alt, attack_armed)
	attack_armed = false


## A box dragged on the battlefield (ContextView.battle_box).
func on_battle_box(rect: Rect2, add: bool) -> void:
	var pl := focused()
	if pl == null:
		return
	if screen.is_playing():
		# Playback: the squads drawn inside the box (their metres are the
		# moment's, not the planner's last Planning).
		pl.select(screen.view.squads_in(rect), add)
	elif screen.seat.is_planning():
		pl.select_box(rect, add)


## A left click on the battlefield during playback selects like Planning does:
## an own squad (shift adds, ctrl toggles), empty ground clears (sw-bafi.2).
func playback_click(pl: BattlePlanner, hit: int, shift: bool, ctrl: bool) -> void:
	if hit >= 0:
		if selectable(pl).has(hit):
			pl.select([hit], shift, ctrl)
	elif not shift and not ctrl:
		pl.deselect()


## The own squads a selection may take now. In playback, only those drawn at
## the moment shown: a squad that died this turn stays in the planner's list
## until the next Planning (sw-bafi.2).
func selectable(pl: BattlePlanner) -> Array[int]:
	if not screen.is_playing():
		return pl.own_squads()
	var drawn := screen.view.drawn_ids()
	var out: Array[int] = []
	for id: int in pl.own_squads():
		if drawn.has(id):
			out.append(id)
	return out


## An order action during playback is refused, with the reason shown in the
## status line (sw-bafi.2).
func refuse_orders() -> void:
	screen.answer(BattleScreen.ORDERS_LOCKED_NOTE)
	screen.refresh_requested.emit()


## A battle command (PlanningInput, the orders panel's buttons); view
## commands such as bookmarks stay with the host.
func on_command(name: StringName, arg: int) -> void:
	var pl := focused()
	if pl == null:
		return
	if name == &"recall_group":
		pl.recall_group(arg)  # a selection, not an order: any time (sw-bafi.2)
		return
	if screen.is_playing():
		refuse_orders()
		return
	if not screen.seat.is_planning():
		return
	match name:
		&"hold", &"fall_back", &"withdraw":
			pl.order(String(name))
		&"attack_move":
			attack_armed = not pl.selection.is_empty()
			screen.refresh_requested.emit()
		&"run":
			pl.toggle_run()
		&"abilities":
			screen.refresh_requested.emit()
		&"rotate", &"rotate_back":
			# Deploying it turns the placements; in battle, the facing the
			# selection's orders end on.
			pl.rotate(pl.selection, arg)
		&"assign_group":
			pl.assign_group(arg)
		&"add_group":
			pl.assign_group(arg, true)


## How many more squads the player can send into battle `eid` this turn.
func reserves_ready(eid: int) -> int:
	var n := 0
	for g: Dictionary in screen.seat.reserves(eid):
		var ready := (g["squads"] as Array).filter(func(q: Dictionary) -> bool: return not q["sent"] and String(q["why"]).is_empty())
		n += mini(int(g["open"]), ready.size())
	return n


## The reserves panel's view model (read-only): per commander a title and a
## row per squad with its text, whether it is disabled and the ids to send.
func reserves_model(eid: int) -> Dictionary:
	var groups := []
	for g: Dictionary in screen.seat.reserves(eid):
		var cid: int = g["commander"]
		var open: int = g["open"]
		var squads := []
		for q: Dictionary in g["squads"]:
			var what := "%s  %d/%d" % [screen.seat.squad_name(int(q["tmpl"])), int(q["alive"]), int(q["size"])]
			var why := String(q["why"])
			var text := "%s: %s" % [what, why]
			if q["sent"]:
				text = "✓ %s: joins next battle turn" % what
			elif why.is_empty():
				text = "Send in %s" % what
			squads.append({"text": text, "disabled": q["sent"] or not why.is_empty(), "commander": cid, "squad": int(q["squad"])})
		groups.append({"title": "%s: reserves (%s)" % [screen.seat.commander_name(cid),
			"battleforce full" if open == 0 else "room for %d more" % open], "squads": squads})
	return {"groups": groups}


## Actions by id from data-driven panels.
func _on_panel_action(action: String, args: Array) -> void:
	if action == "send_reserve":
		send_reserve(int(args[0]), int(args[1]))


## Sends a squad from the commander's army into its battle.
func send_reserve(cid: int, squad: int) -> String:
	if screen.refused_in_playback():
		return BattleScreen.PLANNING_ONLY_NOTE
	var err := screen.seat.reinforce(cid, squad)
	screen.answer(err)
	screen.noted.emit("%s: send in squad %d%s" % [screen.seat.commander_name(cid), squad & 0xffff, "" if err.is_empty() else " - refused: " + err])
	screen.refresh_requested.emit()
	return err


## "Hold (H)": a button's name with the key its action has now.
static func _with_key(what: String, action: StringName) -> String:
	var key := KeyBindings.key_of(action)
	return what if key.is_empty() else "%s (%s)" % [what, key]


## Rebuilds the orders panel: reserves, deployment, orders and abilities of
## the focused battle in Planning (empty otherwise). The nodes are kept while
## what they show is unchanged (sw-w8x); the planner itself is in the key
## because the buttons call it.
func refresh_panel(box: Container) -> void:
	var pl := focused()
	var planning := pl != null and screen.seat.is_planning()
	var reserves := reserves_model(screen.focus()) if planning else {}
	var shown := [box, planning]
	if planning:
		shown.append_array([pl, pl.selection, pl.ability_menu(), deploying_now(pl), pl.deploying,
			pl.placements, reserves])
	var key := shown.hash()
	if _panel_key == key:
		return
	_panel_key = key
	BattleScreen.clear(box)
	if not planning:
		return
	var panel := UiPanel.build("reserves", reserves)
	panel.action_invoked.connect(_on_panel_action)
	box.add_child(panel)
	if deploying_now(pl):
		var what := "Deployment" if pl.deploying else "Arrival"
		box.add_child(screen.title("%s (%d placed)" % [what, pl.placements.size()]))
		var reset := Button.new()
		reset.name = "ResetDeployment"
		reset.text = "Reset to automatic"
		reset.tooltip_text = "Put every squad back in its automatic place in your %s area" % what.to_lower()
		reset.disabled = pl.placements.is_empty()
		reset.pressed.connect(reset_deployment)
		box.add_child(reset)
	box.add_child(screen.title("Orders (%d selected)" % pl.selection.size()))
	if pl.selection.is_empty():
		return
	var row := HFlowContainer.new()
	for order: StringName in [&"hold", &"attack_move", &"fall_back", &"withdraw", &"run"]:
		var b := Button.new()
		b.text = _with_key(OrderTips.name_of(order), order)
		b.tooltip_text = OrderTips.tip(order)
		b.pressed.connect(on_command.bind(order, 0))
		row.add_child(b)
	box.add_child(row)
	var menu := pl.ability_menu()
	if menu.is_empty():
		return
	var abt := screen.title(_with_key("Abilities", &"abilities"))
	abt.tooltip_text = OrderTips.tip("abilities")
	box.add_child(abt)
	var abl := HFlowContainer.new()
	for m: Dictionary in menu:
		var b := Button.new()
		var state := ""
		if m["toggle"]:
			state = " · on" if m["on"] else " · off"
		b.text = "%s ×%d%s" % [m["name"], (m["squads"] as Array).size(), state]
		b.pressed.connect(pl.use_ability.bind(m["id"]))
		abl.add_child(b)
	box.add_child(abl)
