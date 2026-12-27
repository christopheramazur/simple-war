class_name OverworldSessionClock
extends RefCounted
## The session's clock (sw-4upn.16): what each phase does, the pump that
## runs the turn, and the battles' turns. Static functions on an
## OverworldSession, which owns all the state.


static func _on_phase(s: OverworldSession, phase: PulseClock.Phase, _turn: int) -> void:
	match phase:
		PulseClock.Phase.REVEAL:
			s._forecasts.clear()
			_reveal_battles(s)
			s.clock.config.reaction_enabled = s._reactions_allowed and not s.battles.is_empty()
		PulseClock.Phase.REACTION:
			s._opportunities = {}
			s._telegraphs = {}
			s._turn_ahead = {}
			var ids: Array = s.battles.keys()
			ids.sort()
			var forecasts := {}  # eid -> forecast job on a worker thread (sw-bwnd)
			var threads := _threads_ok(s) and s.reuse_forecast_turn
			for eid: int in ids:
				if not Reactions.any_reactions((s.battles[eid] as OverworldBattle).state):
					s._opportunities[eid] = []  # nothing to react with: no forecast turn (sw-kd5)
					continue  # telegraphs() forecasts lazily for a battle that is looked at (sw-pcl)
				if threads:
					forecasts[eid] = _start_forecast_task((s.battles[eid] as OverworldBattle).state)
					continue
				var fc := _forecast(s, eid)
				s._opportunities[eid] = fc["opportunities"]
				s._telegraphs[eid] = fc["telegraphs"]
			for eid: int in ids:
				if not forecasts.has(eid):
					continue
				var job: Dictionary = forecasts[eid]
				WorkerThreadPool.wait_for_task_completion(job["task"])
				var run: Dictionary = job["run"]
				s.threaded_turns += 1
				_keep_forecast(s, eid, s.battles[eid], run)
				s._opportunities[eid] = run["forecast"]["opportunities"]
				s._telegraphs[eid] = run["forecast"]["telegraphs"]
			s._auto_ready = true
		PulseClock.Phase.EXECUTE:
			s._execute_pending = true


## Runs work the clock asked for, outside the clock's own call stack.
static func _pump(s: OverworldSession) -> void:
	while s._execute_pending or s._auto_ready:
		if s._auto_ready:
			s._auto_ready = false
			for p in s._players:
				if s.clock.phase == PulseClock.Phase.REACTION and OverworldSessionInputs.reaction_opportunities(s, p).is_empty():
					s.clock.mark_ready(p)
			continue
		s._execute_pending = false
		s._opportunities = {}
		s._telegraphs = {}
		PerfRecorder.begin(&"sim_battles")
		_run_battles(s)
		s._turn_ahead = {}
		PerfRecorder.end(&"sim_battles")
		PerfRecorder.begin(&"sim_overworld")
		s.last_events = OverworldTurn.resolve(s.state)
		PerfRecorder.end(&"sim_overworld")
		s.state.events.at = OverworldTurn.AFTER_MOVEMENT
		_start_battles(s)
		_plan_arrivals(s)
		if s.rules.triggers != null:
			s.rules.triggers.run(s.state, s.state.events.all(), false)  # battles starting, guards dispersed
		_count_battles(s)
		s.last_events.append_array(s.state.events.drain())
		s.state.events.at = 0
		var h := s.state_hash_hex()
		var i := s.turn_hashes.size()
		s.turn_hashes.append(h)
		if s._diverged < 0 and i < s._expected.size() and s._expected[i] != h:
			s._diverged = i + 1
		s.clock.execute_finished()


## Reveal: reinforcements join every battle, the neutral side (guards,
## Angels) gets its orders from GuardController, and every side's orders
## apply.
static func _reveal_battles(s: OverworldSession) -> void:
	var ids: Array = s.battles.keys()
	ids.sort()
	for eid: int in ids:
		var b: OverworldBattle = s.battles[eid]
		BattleDeploy.reveal(b.state, b.deploys)
		b.deploys = {}
		OverworldBattles.reinforce(s.state, b)
		var n := OverworldBattles.NEUTRAL
		if b.state.players.has(n):
			b.orders[n] = GuardController.orders(BattleSession.observe_state(b.state, n), b.rules, n)
		for p in b.state.players:
			BattleOrders.apply(b.state, p, b.orders.get(p, []))
		b.orders = {}


## Planning starts: fix where each joining side arrives (C12).
static func _plan_arrivals(s: OverworldSession) -> void:
	var ids: Array = s.battles.keys()
	ids.sort()
	for eid: int in ids:
		OverworldBattles.plan_arrivals(s.state, s.battles[eid])


## Each player's battle count drives its bonus time (R3Q1).
static func _count_battles(s: OverworldSession) -> void:
	for p in s._players:
		var n := 0
		for eid: int in s.battles:
			if (s.battles[eid] as OverworldBattle).state.players.has(p):
				n += 1
		s.clock.set_battles(p, n)


## One battle turn in every battle, then finished battles are applied.
static func _run_battles(s: OverworldSession) -> void:
	var ids: Array = s.battles.keys()
	ids.sort()
	var done := []
	s._playback = {}
	var threaded := []  # WorkerThreadPool tasks of turns on worker threads (sw-bwnd)
	var threads := _threads_ok(s)
	for eid: int in ids:
		var b: OverworldBattle = s.battles[eid]
		var ahead: Dictionary = s._turn_ahead.get(eid, {})
		if _turn_kept(s, b, ahead):
			s.kept_turns += 1
			b.state.copy_from(ahead["state"])  # the forecast already ran this turn (sw-kd5)
			if s.keep_playback:
				s._playback[eid] = ahead["record"]
				s._playback[eid]["links"] = b.links
		elif s.keep_playback:
			_record_turn(s, eid, b)
		elif threads:
			threaded.append(_start_turn_task(b.state))
		else:
			s._battle_sim.execute_turn(b.state)
	for task: int in threaded:
		WorkerThreadPool.wait_for_task_completion(task)
	s.threaded_turns += threaded.size()
	for eid: int in ids:
		var b: OverworldBattle = s.battles[eid]
		OverworldSessionQueries._record_bands(s, eid, b)
		if b.state.is_over():
			done.append(eid)
	for eid: int in done:
		var b: OverworldBattle = s.battles[eid]
		OverworldBattles.finish(s.state, b)
		s.bus.unregister_context(b.context_id)
		s.battles.erase(eid)
		s._band_history.erase(eid)


## Reaction forecast for battle `eid` (Reactions.forecast_all's result). Its
## run is the coming turn on a copy, kept in _turn_ahead so Execute can use
## it instead of running the turn again (sw-kd5). Not kept while a tick hook
## watches the sim: the hook must see the real turn.
static func _forecast(s: OverworldSession, eid: int) -> Dictionary:
	var b: OverworldBattle = s.battles[eid]
	if not s.reuse_forecast_turn or s._battle_sim.tick_hook.is_valid():
		return Reactions.forecast_all(b.state, s._battle_sim)
	var turn := Callable()
	if s.keep_playback:
		turn = func(sim: BattleSim, st: BattleState) -> Dictionary: return record_turn(sim, st)
	var run := Reactions.forecast_run(b.state, s._battle_sim, turn)
	_keep_forecast(s, eid, b, run)
	return run["forecast"]


## Keeps a forecast's copy of battle eid's turn as the coming real turn (sw-kd5).
static func _keep_forecast(s: OverworldSession, eid: int, b: OverworldBattle, run: Dictionary) -> void:
	s._turn_ahead[eid] = {"hash": b.state.state_hash(), "state": run["state"], "record": run["record"], "playback": s.keep_playback}


## Starts one battle turn on a worker thread and returns its task (sw-bwnd).
## The shared lookup tables and the battle's route and stat caches are built
## here, on the caller's thread, before the task reads them (Stats.warm,
## Fixed.warm, BattleRoute.warm). The sim is made here too, so the task only
## runs it.
static func _start_turn_task(state: BattleState) -> int:
	_warm_for(state)
	var sim := BattleSim.new()
	return WorkerThreadPool.add_task(func() -> void: sim.execute_turn(state), false, "battle turn")


## Starts a reaction forecast (Reactions.forecast_run) of one battle on a
## worker thread (sw-bwnd). The job's "run" is set when its "task" finishes.
static func _start_forecast_task(state: BattleState) -> Dictionary:
	_warm_for(state)
	var sim := BattleSim.new()
	var job := {"run": {}}
	job["task"] = WorkerThreadPool.add_task(func() -> void: job["run"] = Reactions.forecast_run(state, sim), false, "reaction forecast")
	return job


## Builds what a worker thread reads from shared tables, on the caller's thread.
static func _warm_for(state: BattleState) -> void:
	Stats.warm(state.rules)
	Fixed.warm()
	state.rules.routes.warm(state.rules)


## Whether battle turns and forecasts may run on worker threads now (sw-bwnd):
## parallel_battles is on, no tick hook watches the sim, no playback is kept,
## and the sim is the plain BattleSim. A subclass (the capture recorder,
## CaptureSim) overrides execute_turn, and the worker's fresh BattleSim would
## skip that override, so those stay serial, as do the others above (they
## read the shared sim or record in order).
static func _threads_ok(s: OverworldSession) -> bool:
	return s.parallel_battles and not s.keep_playback and not s._battle_sim.tick_hook.is_valid() 		and s._battle_sim.get_script() == BattleSim


## Whether the forecast's turn `ahead` is this battle's real turn: forecast
## with the same playback setting, no tick hook now, and the battle unchanged
## since (no reaction queued: same state hash).
static func _turn_kept(s: OverworldSession, b: OverworldBattle, ahead: Dictionary) -> bool:
	return not ahead.is_empty() and ahead["playback"] == s.keep_playback and not s._battle_sim.tick_hook.is_valid() 		and ahead["hash"] == b.state.state_hash()


static func _record_turn(s: OverworldSession, eid: int, b: OverworldBattle) -> void:
	s._playback[eid] = record_turn(s._battle_sim, b.state)
	s._playback[eid]["links"] = b.links


static func record_turn(sim: BattleSim, state: BattleState) -> Dictionary:
	var frames: Array[PackedInt64Array] = []
	# What lasts, per frame (sw-l1su.94, .114, .116): BattleOngoing samples.
	var lasting := {}
	var first_tick := state.tick
	var ticks := state.rules.ticks_per_turn
	var was := sim.tick_hook
	# The turn's start, orders applied, and keyframes, for BattleCursor
	# (sw-tho3.7).
	var start := BattleCursor.capture(state)
	var capture := func(st: BattleState) -> void:
		if was.is_valid():
			was.call(st)
		if frames.size() <= ticks:
			frames.append(BattleProjection.frame(st))
			BattleOngoing.sample_frame(st, lasting)
			BattleCursor.keyframe(start, st, frames.size() - 1)
	frames.append(BattleProjection.frame(state))
	BattleOngoing.sample_frame(state, lasting)
	sim.tick_hook = capture
	state.trace_shots = true
	state.shot_trace = PackedInt64Array()
	state.hit_trace = PackedInt64Array()
	sim.execute_turn(state)
	state.trace_shots = false
	sim.tick_hook = was
	BattleCursor.seal(start, state)
	var last := frames.size() - 1
	var shots := []
	for e in state.turn_log:
		if e.type == &"squad_fired":
			shots.append([clampi(e.tick - first_tick + 1, 0, last), int(e.data["squad"]), int(e.data["target"])])
	# Frame i holds the state after tick first_tick + i - 1, so what happened
	# in a tick shows from the frame after it.
	var volleys := []
	var st := state.shot_trace
	for o in range(0, st.size(), BattleState.SHOT_STRIDE):
		volleys.append([clampi(st[o] - first_tick + 1, 0, last), st[o + 1], st[o + 2], st[o + 3] == 1, st[o + 4] == 1])
	var hits := []
	var ht := state.hit_trace
	for o in range(0, ht.size(), BattleState.HIT_STRIDE):
		hits.append([clampi(ht[o] - first_tick + 1, 0, last), ht[o + 1], ht[o + 2], ht[o + 3]])
	state.shot_trace = PackedInt64Array()
	state.hit_trace = PackedInt64Array()
	var out := {"rules": state.rules, "players": state.players.duplicate(), "owners": BattleProjection.owners(state), "frames": frames,
		"shots": shots, "volleys": volleys, "hits": hits, "start": start,
		"marks": BattleOngoing.marks_of_log(state.turn_log, first_tick, last),
		"facts": BattleOngoing.facts_of_log(state.turn_log, first_tick, last)}
	out.merge(lasting)
	return out


## Battles begin at the start of a turn (R2Q1): every engagement without one
## gets it now, or ends at once if nobody opposes.
static func _start_battles(s: OverworldSession) -> void:
	for eid in s.state.engagements.ids():
		if s.battles.has(eid) or not s.state.engagements.is_alive(eid):
			continue
		var before := s.errors.size()
		var b := OverworldBattles.build(s.templates, s.data_hash, s.state, eid, s._next_context,
			(s.seed_value * 7919 + s._next_context) & 0x7fffffff, s.errors)
		if b == null:
			if s.errors.size() > before:
				push_warning("OverworldSession: %s" % s.errors[s.errors.size() - 1])
			OverworldBattles.finish_unopposed(s.state, eid)
			continue
		s._next_context += 1
		s.battles[eid] = b
		s.bus.register_context(b.state)
		OverworldSessionQueries._record_bands(s, eid, b)
