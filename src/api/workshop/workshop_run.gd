class_name WorkshopRun
extends RefCounted
## Runs one variant of a WorkshopScenario headless (sw-tho3.3, U1 B3, GDD 05
## §5.7) and records it: a per-tick frame in playback format (ReplayRecorder),
## a BattleProbe snapshot every `probe_stride` ticks (and wherever an `at`
## probe looks), the events and shot traces, and the state hash per turn.
##
## The battle is the package's battle scenario `map` with its sides emptied
## (BattleSetup.create), the score target off and the turn limit past the
## run, so only annihilation or withdrawal ends it early. Squads are placed
## with ScenarioBuilder; scripted orders go through BattleOrders.validate,
## the check BattleSession.submit_orders makes, and are applied per player
## at the turn's start as the session's Reveal does. There is no reaction
## window. The sim runs at full speed; the hooks only read.
##
## Same scenario + variant + data = same hash on every machine.

static var _loaders: Dictionary = {}

var scenario: WorkshopScenario
var variant: String = WorkshopScenario.BASE
var errors: PackedStringArray = PackedStringArray()
var data_hash: String = ""
## The content the run plays: the package's, with the scenario's `tune` in it.
var templates: TemplateTable
var rules: BattleRules
var state: BattleState
## Playback frames (frames, events per frame) for viewers.
var recorder: ReplayRecorder
## Per frame: the turn and the tick within it. Frame 0 is the start (turn 0);
## tick -1 is "after the turn resolved".
var frame_turn: PackedInt64Array = PackedInt64Array()
var frame_tick: PackedInt64Array = PackedInt64Array()
## Per frame: the absolute sim tick just finished (-1 for non-tick frames).
var frame_abs: PackedInt64Array = PackedInt64Array()
## frame -> BattleProbe.snapshot (omniscient).
var snapshots: Dictionary = {}
## Events per frame (SimEvent dicts), as the turn log grew.
var events: Array[Array] = []
## squad key -> squad ID; unit ID -> squad key.
var sids: Dictionary = {}
## Handler commands the workshop refused (sw-l1su.10): {turn, player, reason}.
var refusals: Array = []
## Forced-switch defaults the Planning timeout filled (sw-l1su.48): {turn,
## player, slot, in (squad key)}.
var forced_defaults: Array = []
## frame -> BattleState.pool_store as it stood there (registry pools only,
## sw-l1su.42): "p<player>" handler pools and "s<squad id>" squad pools, each
## the values (fixed) then the capacities, indexed by BattleRules pool index.
var pool_frames: Dictionary = {}
var unit_key: Dictionary = {}
## squad key -> per frame armed living units and how many fired that tick.
var duty_armed: Dictionary = {}
var duty_fired: Dictionary = {}
var turn_hashes: PackedStringArray = PackedStringArray()
var final_hash: String = ""
## Turns actually run (fewer when the battle ended early).
var turns_run: int = 0
## When set before play, every frame also gets a WorkshopDebug frame
## (frame -> Dictionary of plain data) for the debug overlay.
var debug: bool = false
## Whose view the debug frames are (WorkshopDebug.capture).
var debug_view: Perspective = Perspective.omniscient()
## Whether playback frames are recorded (debug runs, played matches).
var record_playback: bool = false
var debug_frames: Dictionary = {}
## How the squads moved, when a probe measures it (else null).
var motion: WorkshopMotion
## The debug capture's own route planner (the battle's cache is untouched).
var _debug_routes: BattleRoute
## With `record_playback`, what is played back and inspected
## (sw-tho3.8): per frame a BattleProjection.frame, and per turn
## a BattleCursor record (BattleCursor.capture, keyframed, with its mid-turn
## order batches, and sealed).
var playback_frames: Array[PackedInt64Array] = []
## Per playback frame, what lasts (sw-l1su.88): BattleOngoing.sample_effects
## and sample_ground of the state the frame shows.
var ongoing_frames: Array[PackedInt64Array] = []
var ground_frames: Array[PackedInt64Array] = []
## Per playback frame, wind-ups and melee holds (sw-l1su.114, .116):
## BattleOngoing.sample_readying / sample_melee.
var readying_frames: Array[PackedInt64Array] = []
var melee_frames: Array[PackedInt64Array] = []
var arriving_frames: Array[PackedInt64Array] = []
var weather_frames: Array[PackedInt64Array] = []
var cursor_records: Dictionary = {}
var _cursors: Dictionary = {}
var _start: Dictionary = {}
var _moment: Dictionary = {}
var _moment_key: String = ""

var _turn: int = 0
var _k: int = 0
var _seen: int = 0
var _last_tick: int = -1
var _want: Dictionary = {}
## Vector2i(turn, tick) -> orders given after that many ticks of the turn.
var _timed: Dictionary = {}
## The sim the run plays on (execute's `sim`; a fresh BattleSim by default).
var _sim: BattleSim
## A read-only observer called every tick after the run's own sampling
## (SimMetrics.observe, sw-l1su.36): it must never change the state.
var watch: Callable = Callable()


## The package's loader, cached per process (content is read-only).
static func loader_for(package: String) -> PackageLoader:
	if not _loaders.has(package):
		var dirs := PackedStringArray([WorkshopScenario.PACKAGES[package]])
		for need: String in WorkshopScenario.PACKAGE_NEEDS.get(package, []):
			dirs.append(WorkshopScenario.PACKAGES[need])
		_loaders[package] = PackageLoader.load_dirs(dirs)
	return _loaders[package]


## Forgets the loaded packages: content was written to disk (the workshop's
## promotion, the map painter), so the next run reads it again.
static func forget() -> void:
	_loaders.clear()
	WorkshopTuning.forget()


## Builds the battle and, when `play`, runs it (false: placed, not run).
## `with_debug` records a WorkshopDebug frame per frame (debug_frames), as
## `view` (a Perspective or a player's ID; null: omniscient) sees the battle.
## `with_playback` records only the playback frames (playback()), as a played
## match needs (ArenaMatch); `with_debug` records them too.
## `sim` (optional) is the BattleSim to play on: the capture runner passes
## one that records playback (CaptureSim, sw-tho3.9); its tick hook is
## replaced by the run's.
static func execute(sc: WorkshopScenario, variant_name: String = WorkshopScenario.BASE, play: bool = true,
		with_debug: bool = false, sim: BattleSim = null, with_playback: bool = false,
		view: Variant = null) -> WorkshopRun:
	var run := WorkshopRun.new()
	run._sim = sim
	run.record_playback = with_playback or with_debug
	run.scenario = sc
	run.variant = variant_name
	run.debug = with_debug
	if view != null:
		run.debug_view = Perspective.of(view)
	if not sc.is_valid():
		run.errors.append_array(sc.errors)
		return run
	var setup := sc.resolved(variant_name)
	if setup.is_empty():
		run.errors.append("%s: no variant '%s' (%s)" % [sc.path, variant_name, ", ".join(sc.variant_names())])
		return run
	# Autoplay seats (sw-l1su.126): an arena battle whose handlers play
	# themselves, turn by turn over a session (ArenaWorkshop).
	if play and not (setup["autoplay"] as Dictionary).is_empty():
		return ArenaWorkshop.execute(sc, variant_name, with_debug, with_playback, view)
	if run._build(setup["squads"]) and play:
		run._play(setup["script"])
	return run


func is_ok() -> bool:
	return errors.is_empty()


func _err(msg: String) -> void:
	errors.append("%s [%s]: %s" % [scenario.path, variant, msg])


func _build(squads: Array) -> bool:
	var loader := loader_for(scenario.package)
	if not loader.is_valid():
		_err("package '%s': %s" % [scenario.package, "; ".join(loader.errors)])
		return false
	var content := WorkshopTuning.content(scenario.package, scenario.tune_of(variant))
	if not content.errors.is_empty():
		_err("tune: " + "; ".join(content.errors))
		return false
	data_hash = content.data_hash
	templates = content.templates
	if not templates.has(scenario.map) or templates.kind_of(scenario.map) != "scenario":
		_err("map: '%s' is not a battle scenario in package '%s'" % [scenario.map, scenario.package])
		return false
	rules = BattleRules.compile(templates, scenario.map, data_hash)
	if not rules.is_valid():
		_err("map '%s': %s" % [scenario.map, "; ".join(rules.errors)])
		return false
	rules.score_target = 0
	rules.turn_limit = scenario.turns + 1
	# A match's turn length (sw-iqz6.11) over the map's own.
	if scenario.turn_ms > 0:
		if scenario.turn_ms * rules.tps % 1000 != 0:
			_err("turn_s: %s s is not whole ticks at %d per second" % [String.num(scenario.turn_ms / 1000.0), rules.tps])
			return false
		rules.ticks_per_turn = scenario.turn_ms * rules.tps / 1000
	var off := scenario.settle(rules.tps)
	if not off.is_empty():
		_err(off)
		return false
	for side: Dictionary in rules.sides:
		side["squads"] = PackedInt64Array()
		side.erase("alive")
		side.erase("gear")
	if scenario.open:
		var ground := rules.feature_ids.find("open")
		if ground < 0:
			_err("open: package '%s' has no 'open' feature" % scenario.package)
			return false
		rules.terrain.fill(ground)
		rules.clear_los_memo()
		rules.facing.fill(0)
	state = BattleSetup.create(1, rules, scenario.seed_value)
	for p: int in scenario.handlers:
		BattleSwitch.set_command(state, p, int((scenario.handlers[p] as Dictionary).get("command", 3)))
	# An arena battle deploys in turn-1 Planning, into each side's deploy arc
	# (sw-4upn.18): its "deploy" entries apply at turn 1's Reveal (_deploy).
	state.deploying = BattleDeploy.arc_battle(state) and rules.deployment_open
	for i in squads.size():
		var d: Dictionary = squads[i]
		var f := "squads[%d] (%s)" % [i, d["key"]]
		if not state.players.has(d["player"]):
			_err("%s.player: %d is not a side of '%s' (%s)" % [f, d["player"], scenario.map, state.players])
			return false
		var lo: PackedStringArray = d.get("loadout", PackedStringArray())
		var st := rules.squad_index(d["squad"])
		if st >= 0 and not lo.is_empty():
			var why := Abilities.loadout_error(rules, st, lo)
			if not why.is_empty():
				_err("%s.loadout: %s" % [f, why])
				return false
		var sid := ScenarioBuilder.place(state, d["player"], d["squad"], d["x"], d["y"], d["facing"], lo)
		if sid < 0:
			_err("%s.squad: no squad template '%s' in package '%s'" % [f, d["squad"], scenario.package])
			return false
		sids[d["key"]] = sid
		if d["bench"]:
			state.squads.set_value(sid, &"slot", BattleSquads.BENCH)
		elif d["slot"] > 0:
			state.squads.set_value(sid, &"slot", d["slot"])
		var dummy: Dictionary = d["dummy"]
		if not dummy["armed"]:
			ScenarioBuilder.disarm(state, sid)
		if dummy["hp"] > 0:
			ScenarioBuilder.set_hp(state, sid, dummy["hp"])
		_patch(sid, d["patch"])
		for urow in Centroids.units_of(state, state.squads.row_of(sid)):
			unit_key[state.units.id_at(urow)] = d["key"]
		duty_armed[d["key"]] = PackedInt64Array()
		duty_fired[d["key"]] = PackedInt64Array()
	Centroids.update(state)
	VisionSystem.new().run(state)
	state.turn_log.append_array(state.events.drain())
	state.trace_shots = true
	return true


## Patch stats: hp (every unit, and its maximum), ammo (every armed unit),
## fire_policy (the squad's targeting policy override), pin (pools that
## ignore every flow, a bitmask), bundle (an effect bundle the squad holds
## from the start, without a duration), pools (raises the cap when the value
## is above it).
func _patch(sid: int, patch: Dictionary) -> void:
	var row := state.squads.row_of(sid)
	for k: String in patch:
		if k == "bundle":
			var bi := state.rules.fx.index_of(String(patch[k]))
			if bi < 0:
				_err("patch.bundle: no bundle '%s' in package '%s'" % [patch[k], scenario.package])
			else:
				Effects.apply(state, bi, sid)
			continue
		var v: int = patch[k]
		match k:
			"hp":
				ScenarioBuilder.set_hp(state, sid, v)
			"fire_policy":
				state.squads.set_value(sid, &"fire_policy", v)
			"pin":
				state.squads.set_value(sid, &"pinned", v)
			"ammo":
				for urow in Centroids.units_of(state, row):
					if state.units.weapon[urow] >= 0:
						state.units.set_value(state.units.id_at(urow), &"ammo", v)
			_:
				var p := ["stamina", "instinct", "morale", "prowess", "legend"].find(k)
				state.squads.set_value(sid, BattleSquads.POOLS[p], v)
				if v > state.squads.get_value(sid, BattleSquads.CAPS[p]):
					state.squads.set_value(sid, BattleSquads.CAPS[p], v)


func _play(script: Dictionary) -> void:
	for p: Dictionary in scenario.probes:
		if p.has("at") and p["at"]["tick"] >= 0:
			_want["%d:%d" % [p["at"]["turn"], p["at"]["tick"]]] = true
	_timed = {}
	for k: Variant in script:
		if typeof(k) != TYPE_VECTOR2I:
			continue
		var at: Vector2i = k
		if at.y * rules.tps % 1000 != 0 or at.y * rules.tps / 1000 >= rules.ticks_per_turn:
			_err("script %d@%ss: not a whole tick inside a turn of %s s" % [at.x, String.num(at.y / 1000.0),
				String.num(float(rules.ticks_per_turn) / rules.tps)])
			return
		_timed[Vector2i(at.x, at.y * rules.tps / 1000)] = script[k]
	_begin()
	for t in range(1, scenario.turns + 1):
		if state.is_over():
			break
		if not _turn_with(t, script.get(t, []), "script turn %d" % t):
			return
	final_hash = state.state_hash_hex()


## Starts recording: the recorder, frame 0 and the turn-0 snapshot.
func _begin() -> void:
	recorder = ReplayRecorder.new()
	recorder.rules = rules
	recorder.players = state.players.duplicate()
	if WorkshopMotion.wanted(scenario):
		motion = WorkshopMotion.new()
	_frame(state, 0, -1, -1)
	_snapshot(0, state)
	if _sim == null:
		_sim = BattleSim.new()
	_sim.tick_hook = _on_tick
	_sim.start_hook = _on_turn_start


## Applies turn `t`'s orders and handler commands (WorkshopScenario's read
## form) and runs the turn. False when an order is refused (errors).
func _turn_with(t: int, list: Array, label: String) -> bool:
	if not _orders(label, list, {}, true):
		return false
	_turn = t
	_k = 0
	_seen = 0
	_sim.execute_turn(state)
	turns_run = t
	turn_hashes.append(state.state_hash_hex())
	return true


## A scratch copy of this run's battle as it stands (sw-l1su.66): it shares
## the scenario, rules and keys, and owns a clone of the state, so orders and
## turns applied to it never touch this run. For forecasts.
func fork() -> WorkshopRun:
	var f := WorkshopRun.new()
	f.scenario = scenario
	f.variant = variant
	f.rules = rules
	f.state = state.clone()
	f.sids = sids
	f.unit_key = unit_key
	return f


## Applies `list` (orders and handler commands, read form) to this run's
## state without playing it; false when an order is refused (errors).
func apply_orders(list: Array) -> bool:
	return _orders("forecast", list)


## Plays the next turn of a begun run with `list` (orders and handler
## commands in WorkshopScenario's read form: squad keys, metres in fixed
## point). False when the battle is over or an order is refused (errors).
func play_next(list: Array) -> bool:
	if recorder == null or state.is_over():
		return false
	var t := turns_run + 1
	if not _turn_with(t, list, "turn %d" % t):
		return false
	final_hash = state.state_hash_hex()
	return true


## Validates a batch of orders as BattleSession.submit_orders does, then
## applies them per player in player order, as its Reveal does. `label`
## names the batch in errors. An order with `unchecked` (cross-check only)
## is validated as if its squad saw the target: 01's table B runs set orders
## without the sight check, and this is how the workshop reproduces them.
## `batch` (optional) receives what was applied (BattleCursor.order_batch),
## for a cursor to replay the mid-turn orders.
func _orders(label: String, list: Array, batch: Dictionary = {}, fill_forced: bool = false) -> bool:
	var by_player := {}
	var grants := []
	for i in list.size():
		if (list[i] as Dictionary).has("handler") or (list[i] as Dictionary).has("deploy"):
			continue  # handler commands: _handler_commands; placements: _deploy
		var o: Dictionary = (list[i] as Dictionary).duplicate(true)
		o["squad"] = sids[o["squad"]]
		if o.has("target"):
			o["target"] = sids[o["target"]]
		# A squad-targeted ability names its target by squad key too (sw-l1su.55).
		for a: Variant in o.get("abilities", []):
			if typeof(a) == TYPE_DICTIONARY and typeof((a as Dictionary).get("target")) == TYPE_STRING:
				a["target"] = sids.get(a["target"], -1)
		var player := state.squads.player[state.squads.row_of(o["squad"])]
		if o.get("unchecked", false) and o.has("target"):
			_grant_sight(o["target"], player)
			grants.append([o["target"], player])
		o.erase("unchecked")
		var err := BattleOrders.validate(state, player, o)
		if not err.is_empty():
			_err("%s, order %d (%s): %s" % [label, i, list[i]["squad"], err])
			return false
		if not by_player.has(player):
			by_player[player] = []
		by_player[player].append(o)
	for p in state.players:
		if by_player.has(p):
			var plan_err := BattleOrders.validate_plan(state, p, by_player[p])
			if not plan_err.is_empty():
				_err("%s, player %d: %s" % [label, p, plan_err])
				return false
	_deploy(list)
	for p in state.players:
		if by_player.has(p):
			BattleOrders.apply(state, p, by_player[p])
	batch.merge(BattleCursor.order_batch(grants, by_player), true)
	_handler_commands(list, fill_forced)
	return true


## A deploying battle's placements (sw-4upn.18), as BattleSession's Reveal
## applies them: after the orders are checked and before they apply
## (BattleDeploy.reveal, which ends deploying). Does nothing otherwise.
func _deploy(list: Array) -> void:
	if not state.deploying:
		return
	BattleDeploy.reveal(state, deploy_inputs(state, sids, list))


## A batch's deploy entries (read form) as BattleDeploy placements by player:
## player -> [{squad, x, y, facing}], each squad keeping its facing.
static func deploy_inputs(st: BattleState, keys: Dictionary, list: Array) -> Dictionary:
	var out := {}
	for e: Dictionary in list:
		if not e.has("deploy"):
			continue
		var sid := int(keys.get(e["squad"], -1))
		var row := st.squads.row_of(sid)
		var facing := st.squads.facing[row] if row >= 0 else 0
		var p := int(e["deploy"])
		if not out.has(p):
			out[p] = []
		(out[p] as Array).append({"squad": sid, "x": int(e["x"]), "y": int(e["y"]), "facing": facing})
	return out


## A batch's handler commands (sw-l1su.10), as BattleSession does: every
## handler's commands are checked against the state (HandlerCommands.check),
## then the accepted switches run after the orders (BattleSwitch.execute). A
## refusal goes to `refusals` (turn, player, reason): a result to check, not a
## run error.
func _handler_commands(list: Array, fill_forced: bool = false) -> void:
	var by_player := {}
	for e: Variant in list:
		if not (e as Dictionary).has("handler"):
			continue
		var p: int = e["handler"]
		if not by_player.has(p):
			by_player[p] = []
		var c := {"type": e["type"], "slot": e["slot"], "in": sids[e["in"]]}
		if (e as Dictionary).has("x"):
			c["x"] = int(e["x"])
			c["y"] = int(e["y"])
		(by_player[p] as Array).append(c)
	var players: Array = state.players.duplicate() if fill_forced else by_player.keys()
	players.sort()
	var kept := {}
	for p: int in players:
		var checked := HandlerCommands.check(state, p, by_player.get(p, []))
		for err: String in checked["errors"]:
			refusals.append({"turn": state.turn + 1, "player": p, "reason": err})
		kept[p] = checked["kept"]
		# A turn's start is the end of Planning: a forced slot the handler's kept
		# commands leave empty gets the roster-order default
		# (BattleSession._fill_forced_defaults, A8).
		if fill_forced:
			for c: Dictionary in BattleSwitch.forced_defaults(state, p, kept[p]):
				forced_defaults.append({"turn": state.turn + 1, "player": p, "slot": int(c["slot"]),
					"in": _key_of_sid(int(c["in"]))})
				(kept[p] as Array).append(c)
	for p: int in players:
		for c: Dictionary in kept[p]:
			BattleSwitch.execute(state, p, c)


## The viewer-0 probe snapshot of frame `f`, and, when the ruleset keeps
## registry pools, a copy of their store (pool_frames, read by the `pool` probe).
func _snapshot(f: int, st: BattleState) -> void:
	snapshots[f] = BattleProbe.snapshot(st)
	if not st.pool_store.is_empty():
		pool_frames[f] = st.pool_store.duplicate(true)


func _key_of_sid(sid: int) -> String:
	for k: String in sids:
		if sids[k] == sid:
			return k
	return ""


## Marks `target` as seen by `player` for the order check (cross-check only).
## Vision runs again on the next tick, so this is not carried into the sim.
func _grant_sight(target: int, player: int) -> void:
	BattleCursor.grant_sight(state, target, player)


## A turn is about to run, its orders applied: what state_at replays it from.
func _on_turn_start(st: BattleState) -> void:
	_start = BattleCursor.capture(st) if record_playback else {}


func _on_tick(st: BattleState) -> void:
	if st.tick != _last_tick:
		var f := _frame(st, _turn, _k, st.tick - 1)
		if _k % scenario.probe_stride == 0 or _want.has("%d:%d" % [_turn, _k]):
			_snapshot(f, st)
		_k += 1
		BattleCursor.keyframe(_start, st, _k)
		# Mid-turn orders: given once _k ticks of this turn have run.
		var due := Vector2i(_turn, _k)
		if _timed.has(due):
			var batch := {}
			_orders("script turn %d@%d" % [_turn, _k], _timed[due], batch)
			BattleCursor.add_orders(_start, _k, batch)
	else:
		var f := _frame(st, _turn, -1, -1)
		_snapshot(f, st)
		if record_playback:  # the turn has resolved
			BattleCursor.seal(_start, st)
			cursor_records[_turn] = _start
	if watch.is_valid():
		watch.call(st)


func _frame(st: BattleState, turn: int, tick: int, abs_tick: int) -> int:
	_last_tick = st.tick
	recorder.capture(st)
	var f := frame_turn.size()
	if debug:
		if _debug_routes == null:
			_debug_routes = BattleRoute.new()
		debug_frames[f] = WorkshopDebug.capture(st, _debug_routes, debug_view, debug_frames.get(f - 1, {}))
	if motion != null:
		motion.sample(st, sids)
	if record_playback:
		playback_frames.append(BattleProjection.frame(st))
		ongoing_frames.append(BattleOngoing.sample_effects(st))
		ground_frames.append(BattleOngoing.sample_ground(st))
		readying_frames.append(BattleOngoing.sample_readying(st))
		melee_frames.append(BattleOngoing.sample_melee(st))
		arriving_frames.append(BattleOngoing.sample_arriving(st))
		weather_frames.append(BattleOngoing.sample_weather(st))
	frame_turn.append(turn)
	frame_tick.append(tick)
	frame_abs.append(abs_tick)
	var evs: Array = []
	for i in range(_seen, st.turn_log.size()):
		evs.append(st.turn_log[i].to_dict())
	_seen = st.turn_log.size()
	events.append(evs)
	# Duty: armed living units, and those that fired on the tick just run.
	var armed := {}
	var fired := {}
	var u := st.units
	for row in u.count():
		var key: Variant = unit_key.get(u.id_at(row))
		if key == null or u.weapon[row] < 0 or u.hp[row] <= 0:
			continue
		armed[key] = int(armed.get(key, 0)) + 1
		if abs_tick >= 0 and u.fired_tick[row] == abs_tick:
			fired[key] = int(fired.get(key, 0)) + 1
	for key: String in duty_armed:
		# Packed arrays come out of a Dictionary as copies: put them back.
		var a: PackedInt64Array = duty_armed[key]
		var b: PackedInt64Array = duty_fired[key]
		a.append(int(armed.get(key, 0)) if abs_tick >= 0 else 0)
		b.append(int(fired.get(key, 0)))
		duty_armed[key] = a
		duty_fired[key] = b
	return f


## The whole run as one playback entry (BattleProjection.entry) as `view` saw
## it (a Perspective or a player's ID; needs `record_playback`): every frame, the squads' shots and each volley and hit landing
## at the frame that shows the state after its tick. {} without frames.
func playback(view: Variant) -> Dictionary:
	if playback_frames.is_empty():
		return {}
	var at_tick := {}
	for f in frame_abs.size():
		if frame_abs[f] >= 0:
			at_tick[frame_abs[f]] = f
	var shots := []
	for f in events.size():
		for e: Dictionary in events[f]:
			if e["type"] == &"squad_fired":
				shots.append([f, int(e["data"]["squad"]), int(e["data"]["target"])])
	var volleys := []
	var st := state.shot_trace
	for o in range(0, st.size(), BattleState.SHOT_STRIDE):
		if at_tick.has(st[o]):
			volleys.append([at_tick[st[o]], st[o + 1], st[o + 2], st[o + 3] == 1, st[o + 4] == 1])
	var hits := []
	var ht := state.hit_trace
	for o in range(0, ht.size(), BattleState.HIT_STRIDE):
		if at_tick.has(ht[o]):
			hits.append([at_tick[ht[o]], ht[o + 1], ht[o + 2], ht[o + 3]])
	# Simulated projectiles (sw-l1su.65, .67): each flight from launch to end,
	# [launch frame, end frame, shooter, from, to (metres), victim or -1,
	# lobbed, area radius (m)].
	var flights := []
	var ft := state.flight_trace
	for o in range(0, ft.size(), BattleState.FLIGHT_STRIDE):
		if not at_tick.has(ft[o + 1]):
			continue
		var end: int = at_tick[ft[o + 1]]
		var launch: int = at_tick.get(ft[o], maxi(end - (ft[o + 1] - ft[o]), 0))
		flights.append([launch, end, ft[o + 2], Vector2(ft[o + 3], ft[o + 4]) / float(Fixed.ONE),
			Vector2(ft[o + 5], ft[o + 6]) / float(Fixed.ONE), ft[o + 7], ft[o + 8] == 1, float(ft[o + 9]) / Fixed.ONE])
	# Abilities used (sw-l1su.67): [frame, user squad, ability ID, target squad
	# or -1, point (metres) or null, radius (m), affects].
	var used := []
	var marks := []
	var facts := []
	for f in events.size():
		for e: Dictionary in events[f]:
			var m := BattleOngoing.mark_of(f, e["type"], e["data"])
			if not m.is_empty():
				marks.append(m)
			var fa := BattleOngoing.fact_of(f, e["type"], e["data"])
			if not fa.is_empty():
				facts.append(fa)
			if e["type"] != &"ability_used":
				continue
			var d: Dictionary = e["data"]
			var ai := rules.ab_ids.find(String(d["ability"]))
			var pt: Variant = Vector2(int(d["x"]), int(d["y"])) / float(Fixed.ONE) if d.has("x") else null
			used.append([f, int(d["squad"]), String(d["ability"]), int(d.get("target", -1)), pt,
				float(rules.ab_radius[ai]) / Fixed.ONE if ai >= 0 else 0.0, rules.ab_affects[ai] if ai >= 0 else "all", bool(d.get("flying", false))])
	return BattleProjection.entry({"rules": rules, "players": state.players, "owners": BattleProjection.owners(state), "frames": playback_frames, "shots": shots,
		"volleys": volleys, "hits": hits, "flights": flights, "abilities": used,
		"ongoing": ongoing_frames, "ground": ground_frames, "readying": readying_frames, "melee": melee_frames, "arriving": arriving_frames, "weather": weather_frames,
		"marks": marks, "facts": facts}, view)


## The full battle state frame `f` shows, re-simulated on a private copy by
## the turn's BattleCursor (one per turn, made on first use); null when the
## frame's turn has no usable cursor (see cursor_reason). Read-only use: the
## next call may change or replace it. Frame 0 is turn 1 at tick 0 (its
## start orders applied: same positions); a tick frame (turn t, tick k) is
## the state after k + 1 ticks, unresolved; a turn's last frame is the
## resolved end.
func state_at(f: int) -> BattleState:
	var c := cursor_of(f)
	if c == null or not c.available():
		return null
	var k := frame_tick[f]
	if frame_turn[f] == 0:
		return c.seek_unresolved(0)
	if k < 0:
		return c.seek(c.ticks)
	return c.seek_unresolved(k + 1)


## What `view` (a Perspective, or a player's ID) knew at frame `f`, as the live
## battle showed it then (BattleProjection.observe on state_at, without the
## lines of fire); {} when the frame has no exact state. The last one made is
## kept: read-only for callers.
func moment(view: Variant, f: int) -> Dictionary:
	var v := Perspective.of(view)
	var key := "%s:%d:%d" % [v.key(), f, frame_turn.size()]
	if key != _moment_key:
		var st := state_at(f)
		_moment = BattleProjection.observe(st, v, PackedInt64Array(), false) if st != null else {}
		_moment_key = key
	return _moment


## The BattleCursor for frame `f`'s turn (null when out of range).
func cursor_of(f: int) -> BattleCursor:
	if f < 0 or f >= frame_turn.size():
		return null
	var t := maxi(frame_turn[f], 1)
	if not _cursors.has(t):
		_cursors[t] = BattleCursor.new(cursor_records.get(t, {}), rules)
	return _cursors[t]


## The ground as squad `sid` meets it, for the clearance overlay: {w, h,
## clearance (tenths of a metre per cell, 0 where it cannot walk), needs
## (tenths: what its whole formation takes, FormationFit)}. The router's own
## baked data.
func ground_of(sid: int) -> Dictionary:
	var row := state.squads.row_of(sid)
	if row < 0:
		return {}
	var tmpl := state.squads.tmpl[row]
	var nav := (_debug_routes if _debug_routes != null else BattleRoute.new()).nav(rules, rules.sq_route_class[tmpl])
	return {"w": nav.w, "h": nav.h, "clearance": nav.clearance, "needs": FormationFit.room_needed(rules, tmpl) * 10 / Fixed.ONE}


## Why frame `f` has no cursor state ("" when it has one).
func cursor_reason(f: int) -> String:
	var c := cursor_of(f)
	if c == null:
		return "no such frame"
	return c.reason


## The frame at (turn, tick); "end" (turn -1) = the last frame; -1 if the
## run never got there.
func frame_at(turn: int, tick: int) -> int:
	if turn < 0:
		return frame_turn.size() - 1
	for f in frame_turn.size():
		if frame_turn[f] == turn and frame_tick[f] == tick:
			return f
	return -1


## Tick frames inside a window {t0, k0, t1, k1} (inclusive; k1 -1 = to the
## turn's end).
func frames_over(w: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	for f in frame_turn.size():
		var t := frame_turn[f]
		var k := frame_tick[f]
		if k < 0 or t < w["t0"] or t > w["t1"]:
			continue
		if t == w["t0"] and k < w["k0"]:
			continue
		if t == w["t1"] and w["k1"] >= 0 and k > w["k1"]:
			continue
		out.append(f)
	return out
