class_name ArenaForecast
extends RefCounted
## A match's turn forecast (sw-l1su.66, out of ArenaMatch in sw-4upn.7):
## how the next turn will play with the orders being planned, played on a
## fork of the battle's session, and the guess at the opponent's orders the
## player is shown. It changes nothing of the match.

## Path samples, every this many ticks.
## Beats (tenths of a second) between path samples.
const SAMPLE_BEATS := 3


## How match `m`'s next turn will play if fought now with these orders, switch and
## fills (sw-l1su.66): the same judged entries play_turn would give, for both
## sides, played on a fork of the battle's session (BattleSession.fork), so
## it is exact. Nothing of the
## match changes. {"paths": key -> PackedVector2Array (metres: where it
## stands now, then every SAMPLE_BEATS), "hp": key -> [before, after],
## "fainted": [keys], "shots": [{"from" (key), "to" (metres: where the shot
## ended), "victim" (key or ""), "lobbed", "aoe" (m), "tick"}], "abilities":
## [{"key", "ability", "target" (key or ""), "point" (metres or null),
## "radius", "affects", "tick"}], "entries": the judged entries, "predicted":
## the opponent's keys whose orders were guessed} or {}.
##
## Fog of intent (sw-l1su.82): unless `exact`, the opponent's real plan
## (its judged orders, ability calls and switches) is not used: each of its
## creatures on the field is predicted to fight freely, unjudged, with no
## ability and no switch (`predicted`), from what the player can see.
## Own creatures stay exact against that guess. `exact` (tools, tests) runs
## the turn as it will play. Under autoplay both sides are the AI's, exact.
static func of(m: ArenaMatch, orders: Dictionary, switch: Dictionary = {}, fills: Dictionary = {}, exact: bool = false) -> Dictionary:
	if m.run == null or m.is_over():
		return {}
	var kept := [m.readings.duplicate(true), m.notes.duplicate(), m.insistence.duplicate(), m.last_order.duplicate()]
	var entries := m.turn_entries(orders, switch, fills)
	var guessed := PackedStringArray()
	if not exact and not m.autoplay:
		entries = entries.filter(func(e: Dictionary) -> bool: return not _is_side(e, ArenaMatch.AI))
		var guess := predicted(m, ArenaMatch.AI)
		for e: Dictionary in guess:
			guessed.append(String(e["squad"]))
		entries.append_array(guess)
	m.readings = kept[0]
	m.notes = kept[1]
	m.insistence = kept[2]
	m.last_order = kept[3]
	var read := []
	for e: Dictionary in entries:
		read.append(ArenaOrders.read_form(e))
	# The turn plays on a fork of the battle's session (sw-4upn.6): the same
	# submit, Reveal, Reaction and Execute as play_turn's, so it is the turn
	# that plays (sw-l1su.112).
	var f := m.run.session.fork()
	var st := f.state
	st.flight_trace = PackedInt64Array()
	st.trace_shots = true
	var errs := m.run.errors.size()
	if not m.run.submit_to(f, read, "forecast", []):
		m.run.errors.resize(errs)
		return {}
	var key_of := {}
	var unit_key := {}
	var out := {"paths": {}, "hp": {}, "fainted": [], "shots": [], "abilities": [], "entries": entries, "predicted": Array(guessed)}
	var before := {}
	var start := [-1]
	# Execute begins after Reveal (orders, switches) and Reaction: who is on
	# the field then, and each creature's units by id, taken now: a shooter
	# or victim that faints in the turn has no unit row left to look up after.
	f.clock.phase_changed.connect(func(phase: PulseClock.Phase, _t: int) -> void:
		if phase != PulseClock.Phase.EXECUTE or start[0] >= 0:
			return
		start[0] = st.tick
		for k: String in m.run.sids:
			key_of[m.run.sids[k]] = k
			var row := st.squads.row_of(m.run.sids[k])
			if row < 0:
				continue
			for urow in Centroids.units_of(st, row):
				unit_key[st.units.id_at(urow)] = k
			if st.squads.is_active(row):
				out["paths"][k] = PackedVector2Array([m.pos_in(st, k)])
				before[k] = m.creature(k)["hp"])
	var last := [-1]
	f.sim.tick_hook = func(s: BattleState) -> void:
		# Once per tick (the hook runs again after the turn resolves).
		if start[0] >= 0 and s.tick != last[0] and (s.tick - start[0]) % (SAMPLE_BEATS * s.rules.beat_ticks) == 0:
			last[0] = s.tick
			for k: String in out["paths"]:
				var p: PackedVector2Array = out["paths"][k]
				p.append(m.pos_in(s, k))
				out["paths"][k] = p
	SessionRun.play_out(f)
	if start[0] < 0:
		return {}
	for k: String in out["paths"]:
		# Rounded as ArenaMatch.creature() shows it, so the forecast reads as the turn
		# then shows (sw-l1su.112: per-unit rounding was a point off).
		var row := st.squads.row_of(m.run.sids[k])
		var hp := ArenaMatch.hp_in(st, row) if row >= 0 else 0
		out["hp"][k] = [before[k], hp]
		if hp <= 0:
			(out["fainted"] as Array).append(k)
	var ft := st.flight_trace
	for o in range(0, ft.size(), BattleState.FLIGHT_STRIDE):
		(out["shots"] as Array).append({"from": String(unit_key.get(ft[o + 2], "")),
			"to": Vector2(ft[o + 5], ft[o + 6]) / float(Fixed.ONE),
			"victim": String(unit_key.get(ft[o + 7], "")) if ft[o + 7] >= 0 else "",
			"lobbed": ft[o + 8] == 1, "aoe": float(ft[o + 9]) / Fixed.ONE, "tick": ft[o + 1] - start[0]})
	for e: SimEvent in st.turn_log:
		if e.type != &"ability_used" or e.tick < start[0]:
			continue
		var ai := st.rules.ab_ids.find(String(e.data["ability"]))
		(out["abilities"] as Array).append({"key": key_of.get(int(e.data["squad"]), ""), "ability": String(e.data["ability"]),
			"target": key_of.get(int(e.data.get("target", -1)), ""),
			"point": Vector2(int(e.data["x"]), int(e.data["y"])) / float(Fixed.ONE) if e.data.has("x") else null,
			"radius": float(st.rules.ab_radius[ai]) / Fixed.ONE if ai >= 0 else 0.0,
			"affects": st.rules.ab_affects[ai] if ai >= 0 else "all", "tick": e.tick - start[0]})
	return out


## The guess at `player`'s next orders that a forecast shows its opponent
## (sw-l1su.82): each of its creatures on the field fights freely (its
## preferred or nearest foe), unjudged, with no ability call; no switch or
## fill. Built only from what is on the field, never from its handler's plan.
static func predicted(m: ArenaMatch, player: int) -> Array:
	var out := []
	for c: Dictionary in m.lineup(player):
		if not c["on_field"]:
			continue
		var o := m.view(player).order(String(c["key"]), {"type": ArenaMatch.AUTO})
		if not o.is_empty():
			out.append(o)
	return out


## Whether script entry `e` is `player`'s: a creature's order or a handler command.
static func _is_side(e: Dictionary, player: int) -> bool:
	if e.has("handler"):
		return int(e["handler"]) == player
	return String(e.get("squad", "")).begins_with("p%d_" % player)
