class_name SessionRun
extends WorkshopRun
## A WorkshopRun played through a BattleSession (sw-l1su.95.4): the battle
## is built and placed as the workshop builds it, then adopted by a session
## (BattleSession.adopt), and every turn goes through the Game API any
## battle uses: submit_orders and submit_handler per player, then ready
## until Planning comes round again. The run's recording (playback frames,
## probes, events, hashes) rides on the session's sim, so a viewer reads it
## as it reads a workshop run. A played Creature Arena match and every
## workshop scenario (play_script) run on it.

## The session the battle plays in.
var session: BattleSession


## A placed run on a session that has played no turn yet; add turns with
## play_next. `with_playback` records playback frames.
static func begin_session(sc: WorkshopScenario, with_playback: bool = true) -> SessionRun:
	var run := SessionRun.new()
	run.record_playback = with_playback
	run.begin_on(sc)
	return run


## Builds and places `sc`'s variant `variant_name` (or `setup`, a resolved
## setup to place instead: {"squads", ...}) and adopts it into a new
## session, ready for play_next. Errors on the run when it cannot. The
## workshop's autoplay path (ArenaWorkshop) sets debug and the view first.
func begin_on(sc: WorkshopScenario, variant_name: String = WorkshopScenario.BASE, setup: Dictionary = {}, clock: ClockConfig = null) -> bool:
	scenario = sc
	variant = variant_name
	if not sc.is_valid():
		errors.append_array(sc.errors)
		return false
	if setup.is_empty():
		setup = sc.resolved(variant_name)
	if setup.is_empty() or not _build(setup["squads"]):
		if errors.is_empty():
			errors.append("%s: no variant '%s'" % [sc.path, variant_name])
		return false
	# Probes read at a tick want a snapshot there (as WorkshopRun._play).
	for p: Dictionary in sc.probes:
		if p.has("at") and p["at"]["tick"] >= 0:
			_want["%d:%d" % [p["at"]["turn"], p["at"]["tick"]]] = true
	session = BattleSession.adopt(rules, state, sc.map, sc.seed_value, data_hash, clock)
	if _sim != null:  # the caller's (the capture runner's)
		session.sim = _sim
	_sim = session.sim
	_begin()
	final_hash = state.state_hash_hex()
	return true


## Places the resolved `setup` of this run's scenario and variant and plays its
## script to the scenario's last turn, or the battle's end.
func play_script(setup: Dictionary) -> void:
	var script: Dictionary = setup["script"]
	# Nobody reacts to a script, so no turn is forecast for a reaction window.
	var clock := ClockConfig.new()
	clock.reaction_enabled = false
	if not begin_on(scenario, variant, setup, clock):
		return
	for k: Variant in script:
		if typeof(k) != TYPE_VECTOR2I:
			continue
		var at: Vector2i = k
		if at.y * rules.tps % 1000 != 0 or at.y * rules.tps / 1000 >= rules.ticks_per_turn:
			_err("script %d@%ss: not a whole tick inside a turn of %s s" % [at.x, String.num(at.y / 1000.0),
				String.num(float(rules.ticks_per_turn) / rules.tps)])
			return
		_timed[Vector2i(at.x, at.y * rules.tps / 1000)] = script[k]
	for t in range(1, scenario.turns + 1):
		if not play_next(script.get(t, [])):
			return


## Plays the next turn with `list` (WorkshopScenario's read form, as
## WorkshopRun.play_next): each player's orders and handler commands are
## submitted to the session, then every player readies. False when the
## battle is over or the session refuses an order (errors); a refused
## handler command is a refusal, as in WorkshopRun.
func play_next(list: Array) -> bool:
	if recorder == null or session == null or state.is_over():
		return false
	var t := turns_run + 1
	if not submit_to(session, list, "script turn %d" % t, refusals):
		return false
	for p in state.players:
		for c: Dictionary in session.forced_defaults(p):
			forced_defaults.append({"turn": t, "player": p, "slot": int(c["slot"]), "in": _key_of_sid(int(c["in"]))})
	_turn = t
	_k = 0
	_seen = 0
	play_out(session)
	turns_run = t
	turn_hashes.append(state.state_hash_hex())
	final_hash = state.state_hash_hex()
	return true


## Readies every player of `s` until its turn has played (Planning comes
## round again) or the battle ends: the run's own session, or a fork of it
## (an exact forecast, ArenaForecast.of).
static func play_out(s: BattleSession) -> void:
	for i in 4:
		for p in s.players():
			s.ready(p)
		if s.is_over() or s.clock.phase == PulseClock.Phase.PLANNING:
			break


## Hands one turn's orders and handler commands (read form, squad keys) to
## session `s` (the run's own, or a fork of it), per player in player order.
## A refused handler command goes to `refused` as a refusal ({"turn",
## "player", "reason"}). False (errors) when an order is refused.
func submit_to(s: BattleSession, list: Array, label: String, refused: Array) -> bool:
	var st := s.state
	var orders := {}
	var commands := {}
	if not _terrain(st, label, list):
		return false
	for p in st.players:
		orders[p] = []
		commands[p] = []
	for e: Dictionary in list:
		if e.has("deploy") or e.has("terrain"):
			continue  # placements: submitted below (sw-4upn.18); ground: made above
		if e.has("handler"):
			var c := {"type": e["type"], "slot": e["slot"], "in": sids[e["in"]]}
			if e.has("x"):
				c["x"] = int(e["x"])
				c["y"] = int(e["y"])
			(commands[int(e["handler"])] as Array).append(c)
			continue
		var o: Dictionary = e.duplicate(true)
		o["squad"] = sids[o["squad"]]
		if o.has("target"):
			o["target"] = sids[o["target"]]
		if o.get("unchecked", false) and o.has("target"):
			BattleCursor.grant_sight(st, o["target"], st.squads.player[st.squads.row_of(o["squad"])])
		o.erase("unchecked")
		for a: Variant in o.get("abilities", []):
			if typeof(a) == TYPE_DICTIONARY and typeof((a as Dictionary).get("target")) == TYPE_STRING:
				a["target"] = sids.get(a["target"], -1)
		var row := st.squads.row_of(o["squad"])
		(orders[st.squads.player[row]] as Array).append(o)
	var deploys := WorkshopRun.deploy_inputs(st, sids, list)
	for p: int in deploys:
		for err: String in s.submit_deployment(p, deploys[p]):
			refused.append({"turn": st.turn + 1, "player": p, "reason": "deploy: " + err})
	for p: int in orders:
		var errs := s.submit_orders(p, orders[p])
		if not errs.is_empty():
			_err("%s, player %d: %s" % [label, p, "; ".join(errs)])
			s.submit_orders(p, [])
			return false
	for p: int in commands:
		for err: String in s.submit_handler(p, commands[p]):
			refused.append({"turn": st.turn + 1, "player": p, "reason": err})
	return true
