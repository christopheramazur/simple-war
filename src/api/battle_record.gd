class_name BattleRecord
extends RefCounted
## What a battle's playback is made of, recorded one way for every host
## (sw-ln92.15): an overworld battle's turn, a session's, a workshop run. The
## sim's traces (BattleState.trace_shots) and events become one unfiltered
## record; BattleProjection.entry cuts it to what a viewer saw, and BattleFx
## draws it. Nothing in it is estimated: a flight is the path the shot flew.
##
## The record: {"rules", "players", "owners", "frames" (BattleProjection.frame
## per frame), "volleys", "hits", "flights", "abilities", "marks", "facts",
## and BattleOngoing.FRAME_KEYS, a sample per frame}.
##   volleys    [[frame, shooter unit, victim unit aimed at, hit (hit-roll
##              rules only), covered]]
##   hits       [[frame, victim unit, damage (fixed), by unit]]
##   flights    [[launch frame, end frame, shooter, from, to (metres), victim
##              or -1, lobbed, area radius (m), step (m per tick, 0 instant),
##              covered, how it ended (ENDS), player]]. A shot still in
##              the air when the record ends has its end after the last frame.
##   abilities  [[frame, user squad, ability ID, target squad or -1, point
##              (metres) or null, radius (m), affects, flying]]

## How a flight ends, by BattleState.END_*.
const ENDS: PackedStringArray = ["hit", "miss", "wall", "ward", "met", "aloft"]

## Per frame: BattleProjection.frame, and BattleOngoing's samples.
var frames: Array[PackedInt64Array] = []
var lasting: Dictionary = {}
## Per frame, the battle's tick.
var ticks := PackedInt64Array()
## Per frame, player -> FogSide.shown; empty without fog.
var fog: Array[Dictionary] = []
## Per frame, unit ID -> BattleProjection.parts; empty where no unit has any.
var parts: Array[Dictionary] = []
## The ground as it was: [[first frame, BattleRules]], one more whenever it
## changes; and with fog the same by player, as each knew it.
var grounds: Array = []
var known_grounds: Dictionary = {}
var _learnt: Dictionary = {}


## Takes the state as it stands as the next frame.
func sample(st: BattleState) -> void:
	frames.append(BattleProjection.frame(st))
	ticks.append(st.tick)
	_sample_ground(st)
	BattleOngoing.sample_frame(st, lasting)
	if st.rules.has_plans:
		var of := {}
		for row in st.units.count():
			if st.rules.ut_plan[st.units.tmpl[row]] != null and st.units.hp[row] > 0 and st.squads.is_active(st.squads.row_of(st.units.squad[row])):
				of[st.units.id_at(row)] = BattleProjection.parts(st, row)
		parts.append(of)
	if st.fog != null:
		var of := {}
		for p: int in st.fog.sides:
			of[p] = st.fog.side(p).shown(st.rules)
			# Most frames show nothing new: they share the frame before's.
			if not fog.is_empty() and fog[-1][p] == of[p]:
				of[p] = fog[-1][p]
		fog.append(of)


func _sample_ground(st: BattleState) -> void:
	var f := frames.size() - 1
	if grounds.is_empty() or grounds[-1][1] != st.rules:
		# Held here too, so the battle's next change is made on a copy.
		st.rules.terrain_shared = true
		grounds.append([f, st.rules])
	if st.fog == null:
		return
	for p: int in st.fog.sides:
		var learnt := st.fog.side(p).learnt.size()
		if _learnt.get(p, -1) == learnt:
			continue
		_learnt[p] = learnt
		(known_grounds.get_or_add(p, []) as Array).append([f, KnownGround.rules(st, p)])


## The ground a record (or a view's entry of it) shows at frame `f`.
static func ground_at(rec: Dictionary, f: int) -> BattleRules:
	var out: BattleRules = rec["rules"]
	for g: Array in rec.get("grounds", []):
		if int(g[0]) > f:
			break
		out = g[1]
	return out


## Starts `state`'s traces afresh.
static func open(state: BattleState) -> void:
	state.trace_shots = true
	state.shot_trace = PackedInt64Array()
	state.hit_trace = PackedInt64Array()
	state.flight_trace = PackedInt64Array()


## Stops them and lets them go.
static func close(state: BattleState) -> void:
	open(state)
	state.trace_shots = false


## The record. `frame_of` (Callable(tick) -> frame, -1 outside the record)
## gives the frame that shows the state after a tick; `log` is the events as
## [[frame, type, data]].
func build(state: BattleState, frame_of: Callable, events: Array) -> Dictionary:
	var one := float(Fixed.ONE)
	var volleys := []
	var t := state.shot_trace
	for o in range(0, t.size(), BattleState.SHOT_STRIDE):
		var f: int = frame_of.call(t[o])
		if f >= 0:
			volleys.append([f, t[o + 1], t[o + 2], t[o + 3] == 1, t[o + 4] == 1])
	var hits := []
	t = state.hit_trace
	for o in range(0, t.size(), BattleState.HIT_STRIDE):
		var f: int = frame_of.call(t[o])
		if f >= 0:
			hits.append([f, t[o + 1], t[o + 2], t[o + 3]])
	var flights := []
	t = state.flight_trace.duplicate()
	t.append_array(ProjectileSystem.in_flight(state))
	for o in range(0, t.size(), BattleState.FLIGHT_STRIDE):
		# From its end when that is in the record, else from its launch: the
		# other may lie in a turn before or after it.
		var end: int = frame_of.call(t[o + 1])
		var launch: int = frame_of.call(t[o])
		if end < 0 and launch < 0:
			continue
		var ticks := t[o + 1] - t[o]
		if end < 0:
			end = launch + ticks
		if launch < 0:
			launch = end - ticks
		flights.append([launch, end, t[o + 2], Vector2(t[o + 3], t[o + 4]) / one, Vector2(t[o + 5], t[o + 6]) / one,
			t[o + 7], t[o + 8] == 1, t[o + 9] / one, t[o + 10] / one, t[o + 11] == 1, ENDS[t[o + 12]], t[o + 13]])
	var out := {"rules": state.rules, "players": state.players.duplicate(), "owners": BattleProjection.owners(state),
		"frames": frames, "ticks": ticks, "grounds": grounds, "volleys": volleys, "hits": hits, "flights": flights, "abilities": [], "marks": [], "facts": []}
	for e: Array in events:
		var m := BattleOngoing.mark_of(e[0], e[1], e[2])
		if not m.is_empty():
			out["marks"].append(m)
		var fact := BattleOngoing.fact_of(e[0], e[1], e[2])
		if not fact.is_empty():
			out["facts"].append(fact)
		if e[1] == &"ability_used":
			out["abilities"].append(_ability(state.rules, e[0], e[2]))
	out.merge(lasting)
	if not parts.is_empty():
		out["parts"] = parts
	if state.fog != null:
		out["fog"] = fog
		var known := {}
		for p: int in state.fog.sides:
			known[p] = KnownGround.rules(state, p)
		out["known"] = known  # player -> the rules its view is drawn from
		out["known_grounds"] = known_grounds
	return out


static func _ability(r: BattleRules, frame: int, d: Dictionary) -> Array:
	var ai := r.ab_ids.find(String(d["ability"]))
	var at: Variant = Vector2(int(d["x"]), int(d["y"])) / float(Fixed.ONE) if d.has("x") else null
	return [frame, int(d["squad"]), String(d["ability"]), int(d.get("target", -1)), at,
		float(r.ab_radius[ai]) / Fixed.ONE if ai >= 0 else 0.0, r.ab_affects[ai] if ai >= 0 else "all", bool(d.get("flying", false))]
