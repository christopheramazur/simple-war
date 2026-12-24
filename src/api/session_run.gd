class_name SessionRun
extends WorkshopRun
## A WorkshopRun played through a BattleSession (sw-l1su.95.4): the battle
## is built and placed as the workshop builds it, then adopted by a session
## (BattleSession.adopt), and every turn goes through the Game API any
## battle uses: submit_orders and submit_handler per player, then ready
## until Planning comes round again. The run's recording (playback frames,
## probes, events, hashes) rides on the session's sim, so a viewer reads it
## as it reads a workshop run. A played Creature Arena match runs on it.
##
## Same scenario and commands give the same battle as WorkshopRun's
## execute (the tests check the hashes).

## The session the battle plays in.
var session: BattleSession


## A placed run on a session that has played no turn yet; add turns with
## play_next. `with_playback` records playback frames.
static func begin_session(sc: WorkshopScenario, with_playback: bool = true) -> SessionRun:
	var run := SessionRun.new()
	run.record_playback = with_playback
	run.scenario = sc
	if not sc.is_valid():
		run.errors.append_array(sc.errors)
		return run
	var setup := sc.resolved(WorkshopScenario.BASE)
	if setup.is_empty() or not run._build(setup["squads"]):
		if run.errors.is_empty():
			run.errors.append("%s: no base variant" % sc.path)
		return run
	run.session = BattleSession.adopt(run.rules, run.state, sc.map, sc.seed_value, run.data_hash)
	run._sim = run.session.sim
	run._begin()
	run.final_hash = run.state.state_hash_hex()
	return run


## Plays the next turn with `list` (WorkshopScenario's read form, as
## WorkshopRun.play_next): each player's orders and handler commands are
## submitted to the session, then every player readies. False when the
## battle is over or the session refuses an order (errors); a refused
## handler command is a refusal, as in WorkshopRun.
func play_next(list: Array) -> bool:
	if recorder == null or session == null or state.is_over():
		return false
	var t := turns_run + 1
	if not submit_to(session, list, "turn %d" % t, refusals):
		return false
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
	for p in st.players:
		orders[p] = []
		commands[p] = []
	for e: Dictionary in list:
		if e.has("deploy"):
			continue  # placements: submitted below (sw-4upn.18)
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
