class_name BattleSession
extends RefCounted
## The Game API for one battle: the single interface used by the human UI, AI
## controllers, the network layer, tests and the AI factory (R7Q14).
##
## Inputs:   submit_orders, submit_handler (player commands: switch, forfeit),
##           submit_deployment, ready, submit_reaction, advance(ms);
##           submit_picks in a Creature Arena preview (before Turn 1).
## Outputs:  observe(player) - visibility-filtered state and events;
##           inspect(player, squad) - inspection window data (stats with
##           traces, effects, abilities);
##           bus.published  - presentation feed (read-only).
## Clock:    advance(ms) drives timers; Execute is never timed and runs at
##           full speed headless (`execute_turn` is synchronous).
## Records:  every input is logged with the turn and phase it arrived in, so
##           initial snapshot + input log rebuilds any later state (R8Q5).

const SAVE_VERSION: int = 1

## Why the last load_save / rebuild returned null (empty on success).
static var last_error: String = ""

var scenario_id: String
var seed_value: int
var data_hash: String
var rules: BattleRules
var state: BattleState
var sim: BattleSim
var clock: PulseClock
var bus: PulseBus
## [{"turn", "phase", "player", "kind", "payload"}]
## Seeded deployment jitter in cells (0 = the standard deployment); harness runs only.
var deploy_jitter: int = 0
var input_log: Array = []
## The team sheets the battle was created with (sw-l1su.47; [] none).
var team_sheets: Array = []
var initial_snapshot: Dictionary = {}

var _orders: Dictionary = {}
## Handler commands this turn (HandlerCommands): player -> Array. Held until the
## end of Execute, so a save taken in the reaction window keeps them.
var _handler: Dictionary = {}
## Deployment placements this Planning: player -> Array (BattleDeploy).
var _deploys: Dictionary = {}
var _opportunities: Array = []
var _telegraphs: Array = []
var _execute_pending: bool = false
var _replaying: bool = false
## The last forecast() per player (sw-bafi.4): the contacts relation() joins
## in Planning. Cleared on that player's draft change and at Reveal.
var _forecasts: Dictionary = {}
## The reaction forecast's turn (sw-kd5): {"hash" (state_hash when forecast),
## "state" (the turn's result on a copy)}, kept as the real turn when nothing
## changed by Execute. {} when there is none.
var _turn_ahead: Dictionary = {}
## Creature Arena preview (sw-l1su.11; arena 01 §1.2, §2.3): the valid picks
## so far (player -> {"lead", "roster"?}), hidden until the preview ends; the
## preview time used (ms, from logged advance inputs); who is ready.
var _picks: Dictionary = {}
var _preview_elapsed: int = 0
var _preview_ready: Dictionary = {}


## Creates a session at turn 1, Planning. Returns null if the data is invalid.
## `sheets`: team sheets from outside the scenario (sw-l1su.47;
## BattleRules.compile), as players bring saved teams; kept in the save.
static func create(templates: TemplateTable, hash_hex: String, scenario: String, seed_in: int, clock_config: ClockConfig = null, jitter: int = 0,
		sheets: Array = []) -> BattleSession:
	var r := BattleRules.compile(templates, scenario, hash_hex, sheets)
	if not r.is_valid():
		push_error("BattleSession: %s" % "; ".join(r.errors))
		return null
	var s := BattleSession.new()
	s.team_sheets = sheets.duplicate(true)
	s._setup(r, scenario, seed_in, hash_hex, clock_config, jitter)
	if not s.state.previewing:  # a preview starts Turn 1 when it ends
		s.clock.start()
		s._pump()
	return s


## A session on a battle already built and placed (sw-l1su.95.4): `given`
## (on `r`) is played from here at turn 1, Planning, through the same API
## as any session. For a battle set up outside a scenario's own sides, as
## a played Creature Arena match places its lineups (SessionRun). Its save
## loads from the snapshot; rebuild() cannot place it again.
static func adopt(r: BattleRules, given: BattleState, scenario: String, seed_in: int, hash_hex: String, clock_config: ClockConfig = null) -> BattleSession:
	var s := BattleSession.new()
	s._setup(r, scenario, seed_in, hash_hex, clock_config, 0, given)
	if not s.state.previewing:
		s.clock.start()
		s._pump()
	return s


## A scratch copy of this session as it stands (sw-4upn.6): a clone of the
## state, the clock where it is, and this phase's submitted inputs, on the
## same rules, with its own sim and bus. Inputs and turns played on it go
## through the same Reveal, Reaction and Execute as this session's, so its
## next turn is exactly the turn this session would play with the same
## inputs; this session never changes. For exact forecasts (a played Creature
## Arena match's planning forecast). Its input log starts empty.
func fork() -> BattleSession:
	var s := BattleSession.new()
	s.scenario_id = scenario_id
	s.seed_value = seed_value
	s.data_hash = data_hash
	s.deploy_jitter = deploy_jitter
	s.team_sheets = team_sheets
	s.rules = rules
	s.state = state.clone()
	s.sim = BattleSim.new()
	s.bus = PulseBus.new()
	s.bus.register_context(s.state)
	TransferSystem.new().attach(s.bus)
	s.clock = PulseClock.new(clock.config)
	for p in s.state.players:
		s.clock.add_player(p)
		s.clock.set_battles(p, 1)
	s.clock.restore(clock.snapshot())
	s.clock.phase_changed.connect(s._on_phase)
	s.clock.pulse_point.connect(s._on_pulse)
	s.initial_snapshot = initial_snapshot
	s._orders = _orders.duplicate(true)
	s._handler = _handler.duplicate(true)
	s._deploys = _deploys.duplicate(true)
	s._picks = _picks.duplicate(true)
	s._preview_elapsed = _preview_elapsed
	s._preview_ready = _preview_ready.duplicate()
	s._opportunities = _opportunities.duplicate(true)
	s._telegraphs = _telegraphs.duplicate(true)
	return s


func _setup(r: BattleRules, scenario: String, seed_in: int, hash_hex: String, clock_config: ClockConfig, jitter: int = 0,
		given: BattleState = null) -> void:
	deploy_jitter = jitter
	rules = r
	scenario_id = scenario
	seed_value = seed_in
	data_hash = hash_hex
	sim = BattleSim.new()
	if given != null:
		state = given
	else:
		state = BattleSetup.create(1, rules, seed_in, jitter)
		state.deploying = rules.deployment_open
	bus = PulseBus.new()
	bus.register_context(state)
	TransferSystem.new().attach(bus)
	clock = PulseClock.new(clock_config if clock_config != null else ClockConfig.new())
	for p in state.players:
		clock.add_player(p)
		clock.set_battles(p, 1)
	clock.phase_changed.connect(_on_phase)
	clock.pulse_point.connect(_on_pulse)
	VisionSystem.new().run(state)
	state.turn_log.append_array(state.events.drain())
	initial_snapshot = state.snapshot()


func players() -> PackedInt64Array:
	return state.players.duplicate()


func is_over() -> bool:
	return state.is_over()


## Turns resolved so far (a change means a new turn began).
func turns_resolved() -> int:
	return state.turn


func phase_name() -> String:
	if state.previewing:
		return "PREVIEW"
	return PulseClock.Phase.keys()[clock.phase]


# --- inputs ----------------------------------------------------------------

## Replaces the player's orders for this turn (Planning only). Returns errors;
## valid orders are kept even if others in the list were rejected.
func submit_orders(player: int, orders: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	if clock.phase != PulseClock.Phase.PLANNING or is_over():
		errors.append("orders are only accepted during planning")
		return errors
	if not state.players.has(player):
		errors.append("unknown player")
		return errors
	var kept := []
	for i in orders.size():
		var err := BattleOrders.validate(state, player, orders[i])
		if err.is_empty():
			kept.append((orders[i] as Dictionary).duplicate(true))
		else:
			errors.append("order %d: %s" % [i, err])
	var plan_err := BattleOrders.validate_plan(state, player, kept)
	if not plan_err.is_empty():
		errors.append("plan: " + plan_err)
		kept = []
	_orders[player] = kept
	_forecasts.erase(player)
	_log(player, "orders", kept)
	return errors


## How the battle would take one order of `player`'s now, without keeping
## it (sw-4upn.3; BattleOrders.checked): {"order": the basic order it stands
## for ({} refused), "why": the refusal}. Intents resolve; a refused
## fall-back holds. For planning UIs and controllers of any battle.
func check_order(player: int, o: Variant) -> Dictionary:
	if not state.players.has(player):
		return {"order": {}, "why": "unknown player"}
	return BattleOrders.checked(state, player, o)


## Replaces the player's handler commands for this turn (Planning only):
## `switch` and `forfeit` (arena 01 §1.3, gaps G14 and G15), checked by
## HandlerCommands. Not keyed by squad and not an order: nothing changes the
## state until Reveal, and a forfeit ends the battle at the end of Execute.
## Returns errors; valid commands are kept. [] clears the turn's commands.
func submit_handler(player: int, commands: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	if clock.phase != PulseClock.Phase.PLANNING or is_over():
		errors.append("handler commands are only accepted during planning")
		return errors
	if not state.players.has(player):
		errors.append("unknown player")
		return errors
	var c := HandlerCommands.check(state, player, commands)
	_handler[player] = c["kept"]
	_log(player, "handler", c["kept"])
	return c["errors"]


## Replaces the player's deployment placements (Planning, while the battle
## is deploying; BattleDeploy): [{squad, x, y, facing}]. Returns errors;
## valid placements are kept. They apply at Reveal; squads not placed keep
## their automatic places.
func submit_deployment(player: int, placements: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	if clock.phase != PulseClock.Phase.PLANNING or is_over() or not state.deploying:
		errors.append("deployment is only accepted during planning while the battle is deploying")
		return errors
	if not state.players.has(player):
		errors.append("unknown player")
		return errors
	var c := BattleDeploy.check(state, player, placements)
	_deploys[player] = c["kept"]
	_forecasts.erase(player)
	clock.set_deploying(player, 1 if not (c["kept"] as Array).is_empty() else 0)
	_log(player, "battle_deploy", c["kept"])
	return c["errors"]


## A handler's pick in the preview (arena 01 §1.2, §2.3): {"lead": [creature
## IDs in slot order], "roster": [creature IDs] (only when the format picks)}.
## Hidden from the other handler until the preview ends. A valid pick replaces
## the last one; a refused pick clears it, so the default applies unless a
## valid one follows (ArenaPreview.pick_error). Returns errors.
func submit_picks(player: int, pick: Variant) -> PackedStringArray:
	var errors := PackedStringArray()
	if not state.previewing or is_over():
		errors.append("picks are only accepted during the preview")
		return errors
	if not state.rules.teams.has(player):
		errors.append("unknown player")
		return errors
	var err := ArenaPreview.pick_error(state.rules, state.rules.teams[player], pick)
	if err.is_empty():
		_picks[player] = (pick as Dictionary).duplicate(true)
	else:
		_picks.erase(player)
		errors.append(err)
	_log(player, "picks", pick)
	return errors


## The preview time left (ms): -1 untimed or after the preview.
func preview_remaining_ms() -> int:
	if not state.previewing or clock.config.untimed:
		return -1
	return maxi(state.rules.preview_ms - _preview_elapsed, 0)


## The end of the preview: every handler's pick, or the default for one with
## no valid pick (logged as "preview_default", which a replay skips because
## it derives it again), is applied; then Turn 1 starts.
func _end_preview() -> void:
	var r := state.rules
	for p: int in state.players:
		if not r.teams.has(p):
			continue
		var team: PackedStringArray = r.teams[p]
		var was_default := not _picks.has(p)
		var pick := ArenaPreview.default_pick(r, team) if was_default else ArenaPreview.normalized(r, team, _picks[p])
		if was_default:
			_log(p, "preview_default", {"roster": Array(pick["roster"]), "lead": Array(pick["lead"])})
		ArenaPreview.apply(state, p, pick, was_default)
	state.previewing = false
	_picks.clear()
	_preview_ready.clear()
	Centroids.update(state)
	VisionSystem.new().run(state)
	state.turn_log.append_array(state.events.drain())
	clock.start()
	_pump()


## Sets a player's auto-off rule for a toggle ability (R8Q2); see
## Abilities.set_auto_off. A match input: logged and replayed. Returns an
## error text, "" if accepted.
func set_auto_off(player: int, ability_id: String, rule: Dictionary) -> String:
	if is_over():
		return "match is over"
	var err := Abilities.set_auto_off(state, player, ability_id, rule)
	if err.is_empty():
		_log(player, "auto_off", {"ability": ability_id, "rule": rule})
	return err


func ready(player: int) -> void:
	if not state.players.has(player) or is_over():
		return
	_log(player, "ready", null)
	if state.previewing:
		_preview_ready[player] = true
		if _preview_ready.size() >= state.players.size():
			_end_preview()
		return
	clock.mark_ready(player)
	_pump()


## Feeds elapsed time (ms). Headless drivers may skip it entirely and rely on
## `ready`; timers then never expire.
func advance(ms: int) -> void:
	if ms <= 0 or is_over():
		return
	_log(0, "advance", ms)
	if state.previewing:
		# The preview timer; time past its end is not carried into Turn 1.
		_preview_elapsed += ms
		if not clock.config.untimed and _preview_elapsed >= state.rules.preview_ms:
			_end_preview()
		return
	clock.advance(ms)
	_pump()


## The planning forecast for intent ghosts (IntentForecast): the coming
## turn with these drafted orders, as the player knows the battle. Nothing
## is submitted or changed. Planning only ({} otherwise).
func forecast(player: int, orders: Array) -> Dictionary:
	if clock.phase != PulseClock.Phase.PLANNING or not state.players.has(player):
		return {}
	var fc := IntentForecast.run(state, sim, player, orders, _deploys.get(player, []))
	_forecasts[player] = fc
	return fc


## Facts between two squads, as `player` sees them (sw-bafi.4, U1 C4):
## SquadRelation.facts, plus in Planning the `contact` fact from the player's
## last forecast() (cleared on a draft change; carries IntentForecast.CAVEAT),
## and in the reaction window the `reaction` fact (RelationFacts). [] in
## Execute, for a player not in the battle, or when either squad is unseen.
func relation(player: int, a: int, b: int) -> Array:
	if clock.phase == PulseClock.Phase.EXECUTE or not state.players.has(player):
		return []
	var fc: Dictionary = _forecasts.get(player, {})
	return RelationFacts.facts(state, player, a, b, clock.phase, fc.get("contacts", []), reaction_opportunities(player))


## Reaction opportunities for the player during the reaction window.
func reaction_opportunities(player: int) -> Array:
	if clock.phase != PulseClock.Phase.REACTION:
		return []
	return _opportunities.filter(func(o: Dictionary) -> bool: return o["player"] == player)


## Enemy attack telegraphs for the reaction window (sw-7o7): each committed
## enemy attack on one of the player's squads, with the damage the sim
## predicts if orders stand: [{"attacker", "target", "damage" (fixed),
## "kills", "tick"}]. Only attackers the player sees; [] outside REACTION.
func telegraphs(player: int) -> Array:
	if clock.phase != PulseClock.Phase.REACTION:
		return []
	return _telegraphs.filter(func(t: Dictionary) -> bool: return t["player"] == player)


func submit_reaction(player: int, squad: int, reaction: String, trigger: int) -> String:
	if clock.phase != PulseClock.Phase.REACTION:
		return "reactions are only accepted in the reaction window"
	var ok := false
	for o: Dictionary in _opportunities:
		if o["player"] == player and o["squad"] == squad and o["trigger"] == trigger and reaction in o["reactions"]:
			ok = true
			break
	if not ok:
		return "no such reaction opportunity"
	var err := Reactions.queue(state, squad, reaction, trigger)
	if err.is_empty():
		_log(player, "reaction", {"squad": squad, "reaction": reaction, "trigger": trigger})
	return err


# --- clock hooks -----------------------------------------------------------

func _on_phase(phase: PulseClock.Phase, _turn: int) -> void:
	match phase:
		PulseClock.Phase.PLANNING:
			_cap_forced_planning()
		PulseClock.Phase.REVEAL:
			_forecasts.clear()
			_fill_forced_defaults()
			_reveal_handler()
			BattleDeploy.reveal(state, _deploys)
			_deploys.clear()
			for p in state.players:
				BattleOrders.apply(state, p, _orders.get(p, []))
			_orders.clear()
			_reveal_switches()
		PulseClock.Phase.REACTION:
			var fc: Dictionary
			if sim.tick_hook.is_valid():
				fc = Reactions.forecast_all(state, sim)  # a hook (replay recorder) must see the real turn
			else:
				var run := Reactions.forecast_run(state, sim)
				_turn_ahead = {"hash": state.state_hash(), "state": run["state"]}
				fc = run["forecast"]
			_opportunities = fc["opportunities"]
			_telegraphs = fc["telegraphs"]
		PulseClock.Phase.EXECUTE:
			_execute_pending = true


func _on_pulse(point: StringName, _turn: int) -> void:
	bus.flush(point)


## Runs work the clock asked for, outside the clock's own call stack.
func _pump() -> void:
	while _execute_pending:
		_execute_pending = false
		_opportunities = []
		_telegraphs = []
		var ahead := _turn_ahead
		_turn_ahead = {}
		if not ahead.is_empty() and not sim.tick_hook.is_valid() and ahead["hash"] == state.state_hash():
			state.copy_from(ahead["state"])  # the forecast already ran this turn (sw-kd5)
		else:
			sim.execute_turn(state)
		if not state.rules.teams.is_empty():
			ArenaPreview.reveal_fired(state)  # moves revealed on first use
		_end_handler_turn()
		clock.execute_finished()


## A side with a forced switch pending (arena 01 §2.8 rule 5) has its Planning
## capped at the format's forced timer: a per-phase timer override (G11).
func _cap_forced_planning() -> void:
	for p: int in state.players:
		if not BattleSwitch.forced_slots(state, p).is_empty():
			clock.set_planning_cap(p, state.rules.forced_ms)


## Planning has ended: each forced slot a handler left empty (no choice in
## time, or readied without one) gets the roster-order default (arena 01 §2.8
## rule 6). The default is held with the turn's commands and logged as
## "forced_default"; a replay skips it and derives it again, as it does for
## preview_default. A forfeiting handler gets none.
func _fill_forced_defaults() -> void:
	var quitting := HandlerCommands.forfeiting(_handler)
	for p: int in state.players:
		if quitting.has(p):
			continue
		var held: Array = _handler.get(p, [])
		var defaults := BattleSwitch.forced_defaults(state, p, held)
		if defaults.is_empty():
			continue
		_handler[p] = held + defaults
		_log(p, "forced_default", defaults)


## Reveal: the turn's handler commands become public (events, visible to both
## sides). A forfeit is accepted; a switch is "executed" when it runs after the
## orders (_reveal_switches), or dropped when the same handler forfeits (the
## forfeit overrides a same-turn switch; arena 01 §7.2 B5).
func _reveal_handler() -> void:
	var quitting := HandlerCommands.forfeiting(_handler)
	for p: int in _sorted_players():
		for c: Dictionary in _handler[p]:
			var status := "accepted"
			if c["type"] == HandlerCommands.TYPE_SWITCH:
				status = "dropped" if quitting.has(p) else "executed"
			var data := {"player": p, "type": c["type"], "status": status}
			if c.get("default", false):
				data["default"] = true  # the forced-switch timeout default (sw-l1su.12)
			state.events.push(&"handler_command", data, state.tick)


## Reveal, after the orders: the turn's switches are executed (BattleSwitch),
## unless the same handler forfeits. A switch is checked again here, so a
## refused one never changes the state (sw-l1su.10).
func _reveal_switches() -> void:
	var quitting := HandlerCommands.forfeiting(_handler)
	for p: int in _sorted_players():
		if quitting.has(p):
			continue
		for c: Dictionary in _handler[p]:
			if c["type"] == HandlerCommands.TYPE_SWITCH and BattleSwitch.refusal(state, p, c, 0).is_empty():
				BattleSwitch.execute(state, p, c)


## The end of Execute: a forfeit that is still standing ends the battle with
## reason "forfeit" (unless the turn already ended it). Then the turn's
## handler commands are cleared.
func _end_handler_turn() -> void:
	var quitting := HandlerCommands.forfeiting(_handler)
	if not quitting.is_empty():
		if state.is_over():
			for p: int in quitting:
				state.events.push(&"handler_command", {"player": p, "type": HandlerCommands.TYPE_FORFEIT, "status": "dropped", "reason": "battle_over"}, state.tick)
		else:
			TurnResolution.forfeit(state, quitting)
		state.turn_log.append_array(state.events.drain())
	_handler.clear()


func _sorted_players() -> Array:
	var keys := _handler.keys()
	keys.sort()
	return keys


# --- observation -----------------------------------------------------------

## What `player` may know: own squads in full, enemy squads only while seen,
## public scores and zones, and this turn's events that involve what they see.
## Own squads carry "fire" ({enemy id: "shot" | "blocked"}, enemies within
## reach: LineOfFire) and "sees" (enemy ids in its own sight; other visible
## enemies are spotted by allies).
## Every squad carries "activity" (BattleActivity.Squad) and "target" (the
## engaged squad id, -1 none); for enemies both are behaviour-only: no orders
## leak, and the target shows only while it is seen and the squad is firing.
## Own units also carry the weapon report (BattleActivity.unit_report):
## "hold" reason, weapon, ammo/magazine, reload/cooldown left, current victim
## and its distance. Enemy units never carry it (fog).
func observe(player: int) -> Dictionary:
	var d := observe_state(state, player)
	d["phase"] = phase_name()
	d["remaining_ms"] = preview_remaining_ms() if state.previewing else clock.remaining_ms(player)
	d["reserve_ms"] = clock.reserve_ms(player)
	return d


## The clock-free part of observe, for any battle state (also battles run by
## the overworld session on the shared pulse).
## While the battle is deploying, squads of players other than `player` and
## its `allies` are left out even if seen (BattleDeploy.hides).
static func observe_state(state: BattleState, player: int, allies: PackedInt64Array = PackedInt64Array()) -> Dictionary:
	var rules := state.rules
	var sq := state.squads
	var u := state.units
	var all_seeing := player <= 0  # player 0 sees every active squad (replays)
	var me := 0 if all_seeing else BattleSquads.bit(player)
	var squads := []
	var visible := {}
	var by_id := {}
	for row in sq.count():
		var sid := sq.id_at(row)
		var own := sq.player[row] == player
		if not own and (not sq.is_active(row) or (not all_seeing and sq.seen_by[row] & me == 0)
				or BattleDeploy.hides(state, player, row, allies)):
			continue
		visible[sid] = true
		var d := {
			"id": sid, "player": sq.player[row], "template": rules.squad_ids[sq.tmpl[row]],
			"x": sq.cx[row], "y": sq.cy[row], "alive": sq.alive[row],
			"destroyed": sq.destroyed[row] == 1, "withdrawn": sq.withdrawn[row] == 1,
			"name": rules.sq_names[sq.tmpl[row]], "size": rules.sq_members[sq.tmpl[row]].size(),
			"facing": sq.facing[row], "range": 0, "sight": rules.sq_sight[sq.tmpl[row]],
		}
		by_id[sid] = d
		if own:
			d["activity"] = BattleActivity.squad(state, row)
			d["target"] = sq.engaged[row]
			d["order"] = BattleOrders.TYPES.find_key(sq.order[row])
			d["engaged"] = sq.engaged[row]
			d["hp_lost"] = sq.hp_lost[row]
			d["hp_max"] = sq.hp_max[row]
			d["locked"] = state.pinned.has(sid)  # the scenario places it (BattleDeploy)
			# An arena creature waiting on the bench (never fielded, or recalled
			# by a switch, keeping its last field point): not on the battlefield.
			# One switched in and still landing is not on the bench here.
			d["bench"] = sq.slot[row] == BattleSquads.BENCH and not sq.is_arriving(row)
			d["abilities"] = Abilities.view(state, sid)
			var pools := {}
			for p in 5:
				pools[DataSchema.SIMPL[p]] = {
					"value": Pools.value(state, row, p), "capacity": Pools.capacity(state, row, p),
					"band": DataSchema.BANDS[Pools.band(state, row, p)],
						# Net flow per source over the battle (sw-1jy.6).
						"ledger": state.ledger_of(sid, p),
				}
			# Registry pools the squad keeps (sw-l1su.3): value, capacity, ledger.
			for p in rules.pools_squad:
				pools[rules.pool_ids[p]] = {
					"value": Pools.value(state, row, p), "capacity": Pools.capacity(state, row, p),
					"band": DataSchema.BANDS[Pools.band(state, row, p)], "ledger": state.ledger_of(sid, p),
				}
			d["pools"] = pools
			# The compiled band floors (read-only), so pool meters can place
			# their threshold ticks without owning the thresholds (sw-1jy.3).
			d["band_floor_pct"] = Array(rules.band_floor_pct)
		else:
			d["activity"] = BattleActivity.squad_seen(state, row)
			# A seen enemy's HP is public to its opponents (GDD 02 §2.6; arena 03 gap G12).
			d["hp_lost"] = sq.hp_lost[row]
			d["hp_max"] = sq.hp_max[row]
			var et := sq.engaged[row]
			var trow := sq.row_of(et)
			if d["activity"] == BattleActivity.Squad.ENGAGED and trow >= 0 \
					and sq.is_active(trow) and (all_seeing or sq.seen_by[trow] & me != 0):
				d["target"] = et
		squads.append(d)
	var units := []
	for row in u.count():
		if not visible.has(u.squad[row]):
			continue
		var ut := u.tmpl[row]
		var ud := {"id": u.id_at(row), "squad": u.squad[row], "x": u.x[row], "y": u.y[row], "hp": u.hp[row],
			"hp_max": u.hp_max[row], "tmpl": rules.unit_ids[ut] if ut >= 0 and ut < rules.unit_ids.size() else "",
			"body": rules.ut_body[ut] if ut >= 0 and ut < rules.ut_body.size() else 0,
			"acts": activity(state, row)}
		if by_id[u.squad[row]]["player"] == player:
			ud.merge(BattleActivity.unit_report(state, row))
		units.append(ud)
		# A squad's range is its longest weapon's among living units.
		var w := u.weapon[row]
		if w >= 0 and rules.wp_range[w] > by_id[u.squad[row]]["range"]:
			by_id[u.squad[row]]["range"] = rules.wp_range[w]
	# Own squads: what each can do about every visible enemy (sw-kys.7):
	# "fire" {enemy: "shot" | "blocked"} for enemies within reach, and "sees"
	# the enemies inside its own sight (the rest are spotted by allies).
	for row in sq.count():
		if sq.player[row] != player or not sq.is_active(row) or sq.alive[row] == 0:
			continue
		var fire := {}
		var sees := []
		for t in sq.count():
			var tid := sq.id_at(t)
			if sq.player[t] == player or not visible.has(tid):
				continue
			match LineOfFire.check(state, row, t):
				LineOfFire.SHOT:
					fire[tid] = "shot"
				LineOfFire.BLOCKED:
					fire[tid] = "blocked"
			if LineOfFire.own_sight(state, row, t):
				sees.append(tid)
		by_id[sq.id_at(row)]["fire"] = fire
		by_id[sq.id_at(row)]["sees"] = sees
	var zones := []
	for z in rules.zone_ids.size():
		zones.append({"id": rules.zone_ids[z], "x": rules.zn_x[z], "y": rules.zn_y[z], "radius": rules.zn_radius[z],
			"owner": state.zone_owner[z], "amount": state.zone_amount[z], "threshold": rules.zn_threshold[z],
			"locked": state.zone_locked.size() > z and state.zone_locked[z] == 1})
	var scores := {}
	for p in state.players:
		scores[p] = {"influence": state.influence[p], "value": state.value_score[p]}
	# The viewer's handler pools (sw-l1su.3, 02 G-4): shared by its squads.
	var handler_pools := {}
	for p in rules.pools_handler:
		handler_pools[rules.pool_ids[p]] = {"value": Pools.handler_value(state, player, p),
			"capacity": Pools.handler_capacity(state, player, p), "ledger": state.ledger_of_player(player, p)}
	var events := []
	for e in state.turn_log:
		if _event_visible(e, player, visible):
			events.append(e.to_dict())
	return {
		"player": player, "turn": state.turn + 1,
		"width": rules.width, "height": rules.height,
		"squads": squads, "units": units, "zones": zones, "scores": scores, "events": events,
		"handler_pools": handler_pools, "result": state.result.duplicate(true),
		"deploying": state.deploying, "areas": deploy_areas(state), "area": deploy_area_of(state, player),
		# Creature Arena team cards (ArenaPreview.cards; [] without teams).
		"previewing": state.previewing, "teams": ArenaPreview.cards(state, player) if not rules.teams.is_empty() else [],
		# What lasts (sw-l1su.94; BattleOngoing samples): effects on the squads
		# the player sees, and the runtime terrain (public).
		"ongoing": BattleOngoing.filter_effects(BattleOngoing.sample_effects(state), visible),
		"ground": BattleOngoing.sample_ground(state),
		# Wind-ups (a public tell, sw-l1su.116) and melee holds (sw-l1su.114)
		# of the squads the player sees.
		"readying": BattleOngoing.filter_rows(BattleOngoing.sample_readying(state), BattleOngoing.READY_STRIDE, visible),
		"melee": BattleOngoing.filter_rows(BattleOngoing.sample_melee(state), BattleOngoing.MELEE_STRIDE, visible),
		"weather": BattleOngoing.sample_weather(state),
		# Own switch-ins in flight (sw-l1su.108); all of them for a replay.
		"arriving": BattleOngoing.sample_arriving(state) if all_seeing else BattleOngoing.own_arriving(BattleOngoing.sample_arriving(state), player),
	}


## Every side's deployment area (public scenario data): [{player, facing,
## deploy: [x, y, w, h]}].
static func deploy_areas(state: BattleState) -> Array:
	var out := []
	for side: Dictionary in state.rules.sides:
		out.append({"player": int(side["player"]), "facing": int(side["facing"]),
			"deploy": Array(side["deploy"] as PackedInt64Array)})
	return out


## The player's own deployment area [x, y, w, h] ([] for replays and players
## with no side in the battle).
static func deploy_area_of(state: BattleState, player: int) -> Array:
	if player <= 0:
		return []
	return Array(BattleDeploy.area(state, player))


## Activity bits of observed units and playback frames (sw-aba).
const ACT_MOVING: int = 1
const ACT_ATTACKING: int = 2
const ACT_RELOADING: int = 4


## A unit's activity bits: moving this tick, attacking (fired this tick or
## waiting out its cooldown) and reloading.
static func activity(st: BattleState, row: int) -> int:
	var u := st.units
	var a := 0
	if u.moving[row] == 1:
		a |= ACT_MOVING
	if u.reload[row] > 0:
		a |= ACT_RELOADING
	elif u.cooldown[row] > 0 or u.fired_tick[row] == st.tick:
		a |= ACT_ATTACKING
	return a


## The inspection window's data for one squad (Inspection), in any phase.
## Visible means inspectable (E2Q12): own squads always, enemy squads only
## while `player` sees them; {} otherwise. Enemy pools and abilities stay
## hidden, and their deception-tagged effects show their disguise.
func inspect(player: int, squad_id: int) -> Dictionary:
	var row := state.squads.row_of(squad_id)
	if row < 0:
		return {}
	var own := state.squads.player[row] == player
	if not own and (state.squads.seen_by[row] & BattleSquads.bit(player) == 0 or not state.squads.is_active(row)
			or BattleDeploy.hides(state, player, row)):
		return {}
	return Inspection.squad(state, squad_id, player)


static func _event_visible(e: SimEvent, player: int, visible: Dictionary) -> bool:
	var d := e.data
	if e.type == &"trigger_message":
		return d["to"] == 0 or d["to"] == player
	if d.has("player") and not d.has("squad"):
		return true
	if e.type in [&"squad_revealed", &"squad_hidden"]:
		return d["player"] == player and (visible.has(d["squad"]) or e.type == &"squad_hidden")
	for key in ["squad", "target", "by", "trigger"]:
		if d.has(key) and visible.has(d[key]):
			return true
	return false


# --- persistence (R8Q5) ---------------------------------------------------

## A save: snapshot at a pulse boundary + the full input log + data identity.
func save() -> PackedByteArray:
	assert(clock.phase != PulseClock.Phase.EXECUTE, "BattleSession.save: not during execute")
	var data := {
		"version": SAVE_VERSION, "scenario": scenario_id, "seed": seed_value, "jitter": deploy_jitter, "data_hash": data_hash,
		"clock_config": _config_dict(clock.config), "initial": initial_snapshot, "inputs": input_log.duplicate(true),
		"state": state.snapshot(), "clock": clock.snapshot(), "orders": _orders.duplicate(true), "deploys": _deploys.duplicate(true),
		"handler": _handler.duplicate(true), "team_sheets": team_sheets.duplicate(true),
		"preview": {"picks": _picks.duplicate(true), "elapsed": _preview_elapsed, "ready": _preview_ready.duplicate()},
		"opportunities": _opportunities.duplicate(true), "telegraphs": _telegraphs.duplicate(true), "hash": state.state_hash().hex_encode(),
	}
	return var_to_bytes(data).compress(FileAccess.COMPRESSION_GZIP)


## Loads a save. Fails (null) if the data hash differs from the save's.
static func load_save(bytes: PackedByteArray, templates: TemplateTable, hash_hex: String) -> BattleSession:
	last_error = ""
	var data: Variant = _decode(bytes)
	if typeof(data) != TYPE_DICTIONARY or data.get("version") != SAVE_VERSION:
		last_error = "unreadable save"
		return null
	if data["data_hash"] != hash_hex:
		last_error = "content differs from the save's (different mods or version)"
		return null
	var sheets: Array = data.get("team_sheets", [])
	var r := BattleRules.compile(templates, data["scenario"], hash_hex, sheets)
	var s := BattleSession.new()
	s.team_sheets = sheets.duplicate(true)
	s._setup(r, data["scenario"], data["seed"], hash_hex, _config_from(data["clock_config"]), int(data.get("jitter", 0)))
	s._restore(data)
	return s


## Loads a save of this same battle into this session, keeping its rules
## (sw-4upn.6): for a battle built outside a scenario's own sides (adopt),
## whose rules load_save could not compile again. Returns "" when loaded,
## else why not (unreadable, other content, another battle, or a state that
## no longer hashes as saved); the session is unchanged then.
func restore_save(bytes: PackedByteArray) -> String:
	var data: Variant = _decode(bytes)
	if typeof(data) != TYPE_DICTIONARY or data.get("version") != SAVE_VERSION:
		return "unreadable save"
	if data["data_hash"] != data_hash:
		return "content differs from the save's (different mods or version)"
	if data["scenario"] != scenario_id or int(data["seed"]) != seed_value:
		return "a save of another battle"
	var probe := state.clone()
	probe.restore(data["state"])
	if probe.state_hash().hex_encode() != data["hash"]:
		return "the saved battle no longer loads as saved"
	_restore(data)
	return ""


## Restores a decoded save's state, clock and pending inputs (load_save,
## restore_save).
func _restore(data: Dictionary) -> void:
	initial_snapshot = data["initial"]
	state.restore(data["state"])
	Centroids.update(state)
	clock.restore(data["clock"])
	_orders = data["orders"]
	_deploys = data.get("deploys", {})
	_handler = data.get("handler", {})
	var pv: Dictionary = data.get("preview", {})
	_picks = (pv.get("picks", {}) as Dictionary).duplicate(true)
	_preview_elapsed = int(pv.get("elapsed", 0))
	_preview_ready = (pv.get("ready", {}) as Dictionary).duplicate()
	_opportunities = data["opportunities"]
	_telegraphs = data.get("telegraphs", [])
	input_log = data["inputs"]


## Rebuilds the save's state by re-simulating its input log from the start,
## without trusting its snapshot (e.g. a damaged save). Returns null if the
## inputs no longer reproduce the recorded hash.
static func rebuild(bytes: PackedByteArray, templates: TemplateTable, hash_hex: String) -> BattleSession:
	last_error = ""
	var data: Variant = _decode(bytes)
	if typeof(data) != TYPE_DICTIONARY or data.get("data_hash") != hash_hex:
		last_error = "unreadable save or different content"
		return null
	var s := create(templates, hash_hex, data["scenario"], data["seed"], _config_from(data["clock_config"]), int(data.get("jitter", 0)),
		data.get("team_sheets", []))
	if s == null:
		last_error = "the saved battle no longer compiles"
		return null
	s.replay_inputs(data["inputs"])
	if s.state.state_hash().hex_encode() != data["hash"]:
		last_error = "inputs did not reproduce the saved state"
		return null
	return s


## Re-applies logged inputs in order (replays and rebuilds).
func replay_inputs(inputs: Array) -> void:
	_replaying = true
	for i: Dictionary in inputs:
		match i["kind"]:
			"orders":
				submit_orders(i["player"], i["payload"])
			"ready":
				ready(i["player"])
			"handler":
				submit_handler(i["player"], i["payload"])
			"picks":
				submit_picks(i["player"], i["payload"])
			"battle_deploy", "deploy":  # "deploy": logs from before sw-bafi.11
				submit_deployment(i["player"], i["payload"])
			"advance":
				advance(i["payload"])
			"auto_off":
				set_auto_off(i["player"], i["payload"]["ability"], i["payload"]["rule"])
			"reaction":
				var p: Dictionary = i["payload"]
				submit_reaction(i["player"], p["squad"], p["reaction"], p["trigger"])
	_replaying = false


func _log(player: int, kind: String, payload: Variant) -> void:
	input_log.append({"turn": state.turn + 1, "phase": clock.phase, "player": player, "kind": kind,
		"payload": payload.duplicate(true) if payload is Array or payload is Dictionary else payload})


static func _decode(bytes: PackedByteArray) -> Variant:
	var raw := bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	if raw.is_empty():
		return null
	return bytes_to_var(raw)


static func _config_dict(c: ClockConfig) -> Dictionary:
	var out := {}
	for p: Dictionary in c.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p["name"]] = c.get(p["name"])
	return out


static func _config_from(d: Dictionary) -> ClockConfig:
	var c := ClockConfig.new()
	for k: String in d:
		c.set(k, d[k])
	return c
