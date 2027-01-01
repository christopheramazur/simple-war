class_name SimMetrics
extends RefCounted
## The metrics library (GDD 05 §5.2, R7Q17, B1Q10): what a harness run
## measures, for balance, feel and performance analysis and the AI
## factory's scoring (SimCriteria). Read-only: it watches through the battle
## sim's tick hook and reads states, events and input logs; it never changes
## them (the state hash is unchanged by measuring).
##
## Rows: {"metric", "player" (0 = the whole run), "value"}.
## Every run: won, drew, lost, forfeited (per player, 0 or 1); idle_turns
##   (turns with no order but "ready"); forfeit_turn (-1 = none); turn_cap
##   (the turn limit, set by the runner).
## Battles: vp (influence), value_destroyed, value_destroyed.<victim>
##   (player / neutral / civilian, B1Q7), value_lost, units_lost,
##   squads_lost, force_start; zone_ticks (ticks holding an unlocked zone);
##   band.<pool>.<band>: squad-ticks spent in each pressure band;
##   surges.<pool>, breaks.<pool>, band_changes.<pool>: band crossings
##   (Pressure Lab, GDD 05 §5.3); first_break_tick (any Morale break);
##   ledger.<pool>: net SIMPL flow (the per-battle ledger, R6Q3);
##   first_contact_tick, first_casualty_tick, first_capture_turn
##   (milestones, -1 = never; player 0 for the run, and per player);
##   perf.<system>_usec (per-system time).
##   fire.* (U1 D1), per attacking player (every attacker's fire, friendly
##   fire included): volleys, shots, hits, victims (distinct units damaged
##   per volley), victims_per_volley (victims / volleys); raw (queued damage
##   before defence), dealt (HP and temp HP lost), overkill (post-defence
##   damage past what a killing hit needed), mitigation (raw - through the
##   defence), wasted_hits / wasted_damage (queued on a unit already dead),
##   kills (enemy units killed), wipes (enemy kills that took half or more
##   of a squad's start members in one tick: the volley wipe, U1 D6).
##   Per battle: fire.first_kill_s (battles only, not summed: seconds from
##   the player's first engagement to its first kill of an enemy, -1 = none;
##   player 0 = the whole battle).
##   arena.* (arena 03 §7.2, G10, G17; any battle, zero where nothing
##   happens): damage_share (own fire.dealt / all players' fire.dealt, 0..1),
##   status_stack_turns (stacks of "status"-tagged bundles on the player's
##   enemies, summed over turn ends), switches / forced_switches (switches
##   that took effect: chosen, or filling a fallen creature's slot),
##   fall_backs (squad-turns with a FALL_BACK order at any tick),
##   distance_moved (metres the player's squad centres moved on the field).
## Overworld runs: value, value_earned, hexes_explored, fog_revealed_pct,
##   features_owned, feature_turns (features held, summed over turns),
##   commanders_start, commanders_alive, force (Value of squads held);
##   battles (run and per player), first_battle_turn, first_capture_turn,
##   first_contact_turn (run and per player); every battle's metrics summed
##   per player under
##   "battle." (battle.vp, battle.value_destroyed.player, battle.band...);
##   feel.*: what players knew when planning against what then happened
##   (OverworldFeel: blind steps, backtracking, surprises).
## Series (`series`, {"metric", "player", "turn", "value"}), sampled at the
##   end of every turn: battles vp, force, zones, contact (0/1); overworld
##   value, force, enemy_force_seen, features_owned, hexes_explored,
##   status_stacks (enemy status stacks at the turn's end, as
##   arena.status_stack_turns sums); overworld value, force, enemy_force_seen,
##   features_owned, hexes_explored,
##   fog_pct, contact (0/1), threat (the worst ratio of hostile Value within
##   THREAT_RANGE hexes of an own commander to that commander's army
##   Value). The schedule gates (SimCriteria, hx fitness) read these.

const NEUTRAL := 30  # OverworldBattles.NEUTRAL: guards and Angels
const VICTIMS := ["player", "neutral", "civilian"]
const THREAT_RANGE := 2
## Fire counters summed per attacking player (fire.<name>, U1 D1).
const FIRE := ["volleys", "shots", "hits", "victims", "raw", "dealt", "overkill",
	"mitigation", "wasted_hits", "wasted_damage", "kills", "wipes"]
## Arena counters summed per player (arena.<name>, arena 03 §7.2).
const ARENA := ["status_stack_turns", "switches", "forced_switches", "fall_backs", "distance_moved"]
## The bundle tag that marks a status (G10).
const STATUS_TAG := "status"

var rows: Array = []
## Per-turn series rows: {"metric", "player", "turn", "value"}.
var series: Array = []
var _watch: _BattleWatch = null
var _forfeits: Dictionary = {}  # player -> turn
# Overworld runs.
var _x: OverworldSession = null
var _sim: BattleSim = null
var _watches: Dictionary = {}  # BattleState instance ID -> _BattleWatch
var _ow_battles: Dictionary = {}  # engagement ID -> [OverworldBattle, _BattleWatch]
var _events: Array = []
var _first: Dictionary = {}  # "kind|player" -> turn (player 0 = the run)
var _feature_turns: Dictionary = {}
var _commanders_start: Dictionary = {}
var _battles_of: Dictionary = {}  # player -> battles fought
var _feel: OverworldFeel = null


## Records that a player left the game (forfeit, B1Q4): kept apart from
## withdrawing a battleforce (leave_battle), which is a legitimate move.
func forfeit(player: int, turn: int) -> void:
	if not _forfeits.has(player):
		_forfeits[player] = turn


## Starts watching a battle: samples bands every tick.
func watch_battle(state: BattleState, sim: BattleSim) -> void:
	_profile(sim)
	_watch = _BattleWatch.new(state, true)
	sim.tick_hook = func(st: BattleState) -> void: _watch.sample(st, series)


## Starts watching a battle whose tick hook another owner holds (a
## WorkshopRun's `watch`, as the arena tourney plays): returns the per-tick
## sampler to call. No perf profiling.
func observe(state: BattleState) -> Callable:
	_watch = _BattleWatch.new(state, true)
	return func(st: BattleState) -> void: _watch.sample(st, series)


func _profile(sim: BattleSim) -> void:
	sim.runner.profiling = true
	sim.runner.profile = {}


## Battle metrics once it has ended (or stopped). `input_log` is the
## session's (BattleSession.input_log), for idle turns.
func battle(state: BattleState, sim: BattleSim, prefix: String = "", input_log: Array = []) -> Array:
	var acc := {}
	if _watch == null:
		_watch = _BattleWatch.new(state, true)
	_watch.finish(state, series)
	_watch.add_rows(state, acc)
	_ratios(acc)
	var out := _flush(acc, prefix)
	var w := _watch
	out.append(_row(prefix + "first_break_tick", 0, w.first_break))
	out.append(_row(prefix + "turns", 0, state.turn))
	out.append(_row(prefix + "first_contact_tick", 0, w.first_contact))
	out.append(_row(prefix + "first_casualty_tick", 0, w.first_casualty))
	out.append(_row(prefix + "first_capture_turn", 0, w.first_capture))
	out.append(_row(prefix + "fire.first_kill_s", 0, _seconds(state, w.kill_gap(0))))
	for p in state.players:
		out.append(_row(prefix + "first_contact_tick", p, w.contact.get(p, -1)))
		out.append(_row(prefix + "first_capture_turn", p, w.capture.get(p, -1)))
		out.append(_row(prefix + "fire.first_kill_s", p, _seconds(state, w.kill_gap(p))))
	var winner := int(state.result.get("winner", 0)) if state.is_over() else 0
	out.append_array(_results(state.players, winner, state.turn))
	out.append_array(_idle(input_log, state.players, state.turn))
	out.append_array(_perf(sim, prefix))
	return out


## Starts watching an overworld session: its battles are measured through
## the battle sim they run on. Call after_turn() after every resolved turn.
func watch_overworld(x: OverworldSession) -> void:
	_x = x
	_sim = x.battle_sim()
	_profile(_sim)
	_sim.tick_hook = _overworld_tick
	for p in x.players():
		_commanders_start[p] = _commanders(x.state, p)
	_feel = OverworldFeel.new()
	_feel.before_turn(x)
	_pick_up_battles()


func _overworld_tick(st: BattleState) -> void:
	var id := st.get_instance_id()
	if not _watches.has(id):
		_watches[id] = _BattleWatch.new(st, false)
	(_watches[id] as _BattleWatch).sample(st, series)


func _pick_up_battles() -> void:
	for eid: int in _x.battles:
		if _ow_battles.has(eid):
			continue
		var b: OverworldBattle = _x.battles[eid]
		var id := b.state.get_instance_id()
		if not _watches.has(id):
			_watches[id] = _BattleWatch.new(b.state, false)
		_ow_battles[eid] = [b, _watches[id]]
		for p in b.state.players:
			_battles_of[p] = int(_battles_of.get(p, 0)) + 1
			_mark("battle", p, _x.turns_resolved())
			_mark("contact", p, _x.turns_resolved())


func _mark(kind: String, player: int, turn: int) -> void:
	for k in ["%s|%d" % [kind, player], "%s|0" % kind]:
		if not _first.has(k):
			_first[k] = turn


## After each resolved overworld turn: events, series and new battles.
func after_turn(x: OverworldSession) -> void:
	var turn := x.turns_resolved()
	for e in x.last_events:
		var d := e.to_dict()
		d["turn"] = turn
		_events.append(d)
		if e.type == &"feature_captured":
			_mark("capture", int(e.data["player"]), turn)
	var s := x.state
	_pick_up_battles()
	var plots := maxi(s.rules.plot_count(), 1)
	for p in x.players():
		var owned := _features(s, p)
		_feature_turns[p] = int(_feature_turns.get(p, 0)) + owned
		var seen := _enemy_force_seen(s, p)
		if seen > 0:
			_mark("contact", p, turn)
		var explored := (s.memory.get(p, {}) as Dictionary).size()
		for kv: Array in [["value", s.value_of(p)], ["force", force_of(s, p)], ["enemy_force_seen", seen],
				["features_owned", owned], ["hexes_explored", explored], ["fog_pct", 100.0 * explored / plots],
				["contact", 1 if _first.has("contact|%d" % p) else 0], ["threat", threat(s, p)]]:
			series.append({"metric": kv[0], "player": p, "turn": turn, "value": float(kv[1])})
	if _feel != null:
		_feel.after_turn(x)
		_feel.before_turn(x)


## Overworld metrics for a played session. `events` is only needed when
## the session was not watched turn by turn (after_turn).
func overworld(x: OverworldSession, events: Array = []) -> Array:
	var s := x.state
	var out := []
	var earned := {}
	var battles := 0
	var all := _events if _x != null else events
	for e: Dictionary in all:
		match StringName(e["type"]):
			&"value_changed":
				if int(e["data"]["amount"]) > 0:
					var p := int(e["data"]["player"])
					earned[p] = int(earned.get(p, 0)) + int(e["data"]["amount"])
			&"battle_started":
				battles += 1
				if _x == null:
					_mark("battle", 0, int(e["turn"]))
			&"feature_captured":
				_mark("capture", int(e["data"]["player"]), int(e["turn"]))
	var plots := s.rules.plot_count()
	var bought := {}  # remote buys made, from the session log (sw-63wt.11)
	for entry: Dictionary in x.input_log:
		if entry["kind"] == "owner_action" and String(entry["payload"].get("action", "")) in ["buy", "hire"]:
			bought[int(entry["player"])] = int(bought.get(int(entry["player"]), 0)) + 1
	for p in x.players():
		var explored: int = (s.memory.get(p, {}) as Dictionary).size()
		out.append(_row("owner_buys", p, bought.get(p, 0)))
		out.append(_row("value", p, s.value_of(p)))
		out.append(_row("value_earned", p, earned.get(p, 0)))
		out.append(_row("hexes_explored", p, explored))
		out.append(_row("fog_revealed_pct", p, 100.0 * explored / maxi(plots, 1)))
		out.append(_row("features_owned", p, _features(s, p)))
		out.append(_row("feature_turns", p, _feature_turns.get(p, 0)))
		out.append(_row("commanders_start", p, _commanders_start.get(p, _commanders(s, p))))
		out.append(_row("commanders_alive", p, _commanders(s, p)))
		out.append(_row("force", p, force_of(s, p)))
		out.append(_row("battles", p, _battles_of.get(p, 0)))
		for k in ["battle", "capture", "contact"]:
			out.append(_row("first_%s_turn" % k, p, _first.get("%s|%d" % [k, p], -1)))
	out.append(_row("turns", 0, s.turn))
	out.append(_row("battles", 0, battles))
	if _feel != null:
		out.append_array(_feel.rows())
	for k in ["battle", "capture", "contact"]:
		out.append(_row("first_%s_turn" % k, 0, _first.get("%s|0" % k, -1)))
	# Every battle fought, summed per player (G2).
	var acc := {}
	for eid: int in _ow_battles:
		var pair: Array = _ow_battles[eid]
		(pair[1] as _BattleWatch).add_rows((pair[0] as OverworldBattle).state, acc)
	_ratios(acc)
	out.append_array(_flush(acc, "battle."))
	out.append_array(_results(x.players(), _overworld_winner(x), s.turn))
	out.append_array(_idle(x.input_log, x.players(), s.turn))
	if _sim != null:
		out.append_array(_perf(_sim, "battle."))
	return out


## The winner of an overworld run, 0 = none (yet) or a draw. A built-in
## win condition names its winner; a story mission's outcome is the
## campaign player's (player 1): won or lost.
static func _overworld_winner(x: OverworldSession) -> int:
	if x.state.outcome.has("winner"):
		return int(x.state.outcome["winner"])
	var o := String(x.state.outcome.get("outcome", ""))
	var ps := x.players()
	if o == "won":
		return 1
	if o == "lost":
		for p in ps:
			if p != 1:
				return p
		return -1  # lost with nobody else to win
	return 0


## won / drew / lost / forfeited per player. A forfeit is a loss below a
## loss (B1Q4): its player forfeited, every other player won.
func _results(players: Variant, winner: int, _turns: int) -> Array:
	var out := []
	var quitter := -1
	for p in players:
		if _forfeits.has(p):
			quitter = p
			break
	for p in players:
		var r := {"won": 0, "drew": 0, "lost": 0, "forfeited": 0}
		if quitter >= 0:
			r["forfeited" if p == quitter else "won"] = 1
		elif winner == 0:
			r["drew"] = 1
		else:
			r["won" if p == winner else "lost"] = 1
		for k: String in r:
			out.append(_row(k, p, r[k]))
	out.append(_row("forfeit_turn", 0, _forfeits.get(quitter, -1) if quitter >= 0 else -1))
	return out


## Turns in which a player gave no order but "ready" (G7, a stall guard).
static func _idle(input_log: Array, players: Variant, turns: int) -> Array:
	var active := {}
	for i: Dictionary in input_log:
		var kind := String(i["kind"])
		if kind in ["ready", "advance"]:
			continue
		var pl: Variant = i["payload"]
		if kind in ["orders", "battle_orders"]:
			var list: Array = pl if pl is Array else (pl as Dictionary).get("orders", [])
			if list.is_empty():
				continue
		active["%d|%d" % [int(i["player"]), int(i["turn"])]] = true
	var out := []
	for p in players:
		var n := 0
		for t in range(1, turns + 1):
			if not active.has("%d|%d" % [p, t]):
				n += 1
		out.append(_row("idle_turns", p, n))
	return out


static func _perf(sim: BattleSim, prefix: String) -> Array:
	var out := []
	var keys: Array = sim.runner.profile.keys()
	keys.sort()
	for k: String in keys:
		out.append(_row(prefix + "perf.%s_usec" % k, 0, sim.runner.profile[k]))
	return out


## Summed "metric|player" -> value as rows, in a stable order.
static func _flush(acc: Dictionary, prefix: String) -> Array:
	var keys: Array = acc.keys()
	keys.sort()
	var out := []
	for k: String in keys:
		out.append(_row(prefix + k.get_slice("|", 0), int(k.get_slice("|", 1)), acc[k]))
	return out


static func _features(s: OverworldState, p: int) -> int:
	var n := 0
	for row in s.features.count():
		if s.features.owner[row] == p:
			n += 1
	return n


static func _commanders(s: OverworldState, p: int) -> int:
	var n := 0
	for row in s.commanders.count():
		if s.commanders.player[row] == p:
			n += 1
	return n


## The owner of an overworld squad row: its commander's or detachment's.
static func squad_owner(s: OverworldState, row: int) -> int:
	var sq := s.squads
	if sq.holder[row] >= 0:
		var c := s.commanders.row_of(sq.holder[row])
		return s.commanders.player[c] if c >= 0 else 0
	var d := s.detachments.row_of(sq.detachment[row])
	return s.detachments.player[d] if d >= 0 else 0


## Where an overworld squad row is: its commander's or detachment's plot.
static func squad_plot(s: OverworldState, row: int) -> int:
	var sq := s.squads
	if sq.holder[row] >= 0:
		var c := s.commanders.row_of(sq.holder[row])
		return s.commanders.plot[c] if c >= 0 else -1
	var d := s.detachments.row_of(sq.detachment[row])
	return s.detachments.plot[d] if d >= 0 else -1


static func _squad_value(s: OverworldState, row: int) -> int:
	var sq := s.squads
	return s.rules.sq_value[sq.tmpl[row]] * sq.alive[row] / maxi(sq.size[row], 1)


## Value of the squads a player holds (armies and detachments).
static func force_of(s: OverworldState, p: int) -> int:
	var v := 0
	for row in s.squads.count():
		if squad_owner(s, row) == p:
			v += _squad_value(s, row)
	return v


## The worst threat to a player's commanders: hostile Value within
## THREAT_RANGE hexes of an own commander over that commander's army Value
## (0 = none; > 1 = outmatched). Omniscient: a harness measure.
static func threat(s: OverworldState, p: int) -> float:
	var r := s.rules
	var worst := 0.0
	for c in s.commanders.count():
		if s.commanders.player[c] != p:
			continue
		var at := s.commanders.plot[c]
		var cid := s.commanders.id_at(c)
		var own := 0
		var foe := 0
		for row in s.squads.count():
			if s.squads.holder[row] == cid:
				own += _squad_value(s, row)
				continue
			var o := squad_owner(s, row)
			var there := squad_plot(s, row)
			if o > 0 and s.hostile(p, o) and there >= 0 and Hex.plot_distance(at, there, r.width) <= THREAT_RANGE:
				foe += _squad_value(s, row)
		worst = maxf(worst, float(foe) / maxi(own, 1))
	return worst


## Value of hostile squads on plots the player sees now.
static func _enemy_force_seen(s: OverworldState, p: int) -> int:
	var sight := OverworldVision.sight(s, p)
	var v := 0
	for row in s.squads.count():
		var o := squad_owner(s, row)
		var at := squad_plot(s, row)
		if o > 0 and s.hostile(p, o) and at >= 0 and sight[at] != 0:
			v += _squad_value(s, row)
	return v


## `ticks` as seconds at the battle's rate; -1 (never) stays -1.
static func _seconds(state: BattleState, ticks: int) -> float:
	return -1.0 if ticks < 0 else ticks / float(state.rules.tps)


static func _row(metric: String, player: int, value: Variant) -> Dictionary:
	return {"metric": metric, "player": player, "value": float(value)}


## One battle's tick-by-tick observations.
class _BattleWatch extends RefCounted:
	var band_ticks: Dictionary = {}  # "player|pool|band" -> squad-ticks
	var crossings: Dictionary = {}  # "player|kind|pool" -> count
	var zone_ticks: Dictionary = {}  # player -> ticks holding unlocked zones
	var victim: Dictionary = {}  # "player|class" -> Value destroyed
	var contact: Dictionary = {}  # player -> first engagement tick
	var capture: Dictionary = {}  # player -> first capture turn
	var force_start: Dictionary = {}
	var fire: Dictionary = {}  # "player|metric" -> fire counter (U1 D1)
	var fire_engage: Dictionary = {}  # player -> first engagement tick of its squads
	var fire_kill: Dictionary = {}  # player -> first kill of an enemy unit by its squads
	var tick_kills: Dictionary = {}  # "tick|squad" -> enemy units killed in that tick (fire.wipes)
	var arena: Dictionary = {}  # "player|metric" -> arena counter (ARENA)
	var fell_back: Dictionary = {}  # squad ID -> player: FALL_BACK at some tick of this turn
	var last_pos: Dictionary = {}  # squad ID -> Vector2i (fixed) where it stood on the last sample
	var last_alive: Dictionary = {}  # squad ID -> living units at that sample
	var turn_counted := -1  # the last turn whose end the per-turn counters took
	var first_contact := -1
	var first_casualty := -1
	var first_capture := -1
	var first_break := -1
	var log_seen := 0
	var turn_seen := 0
	var with_series := false
	## Status stack series points, joined to the run's series by _series.
	var stack_series: Array = []

	func _init(state: BattleState, series_on: bool) -> void:
		with_series = series_on
		turn_seen = state.turn
		for p in state.players:
			force_start[p] = SimMetrics.battle_force(state, p)

	func sample(state: BattleState, series: Array) -> void:
		if state.turn > turn_seen:
			_turn_end(state, turn_seen)
			if with_series:
				_series(state, series, turn_seen)
		turn_seen = state.turn
		var sq := state.squads
		for row in sq.count():
			if not sq.is_active(row) or sq.alive[row] <= 0:
				last_pos.erase(sq.id_at(row))
				continue
			_track(state, row)
			for p in 5:
				var key := "%d|%s|%s" % [sq.player[row], DataSchema.SIMPL[p], DataSchema.BANDS[Pools.band(state, row, p)]]
				band_ticks[key] = int(band_ticks.get(key, 0)) + 1
		if state.turn_log.size() < log_seen:
			log_seen = 0  # a new turn's log
		for i in range(log_seen, state.turn_log.size()):
			_event(state, state.turn_log[i])
		log_seen = state.turn_log.size()
		for z in state.zone_owner.size():
			var o := state.zone_owner[z]
			if o == 0 or (state.zone_locked.size() > z and state.zone_locked[z] != 0):
				continue
			zone_ticks[o] = int(zone_ticks.get(o, 0)) + 1
			if first_capture < 0:
				first_capture = state.turn
			if not capture.has(o):
				capture[o] = state.turn

	## Per-tick arena sampling of an active squad: movement and fall-backs.
	func _track(state: BattleState, row: int) -> void:
		var sq := state.squads
		var sid := sq.id_at(row)
		var p := sq.player[row]
		var at := Vector2i(sq.cx[row], sq.cy[row])
		if last_alive.get(sid, -1) != sq.alive[row]:
			last_pos.erase(sid)  # the centre of fewer units is elsewhere: nobody walked there
			last_alive[sid] = sq.alive[row]
		if last_pos.has(sid):
			var was: Vector2i = last_pos[sid]
			if was != at:
				var d := Vector2(float(at.x - was.x), float(at.y - was.y)) / float(Fixed.ONE)
				_add_arena(p, "distance_moved", d.length())
		last_pos[sid] = at
		if sq.order[row] == BattleSquads.Order.FALL_BACK:
			fell_back[sid] = p

	## A turn's end (`turn` the turn that ended; once each): status stacks on
	## each player's enemies, and the squads that fell back during it.
	func _turn_end(state: BattleState, turn: int) -> void:
		if turn <= turn_counted:
			return
		turn_counted = turn
		for p: int in fell_back.values():
			_add_arena(p, "fall_backs", 1.0)
		fell_back.clear()
		var held := SimMetrics.status_stacks(state)
		for p in state.players:
			var n := 0
			for q: int in held:
				if q != p:
					n += int(held[q])
			_add_arena(p, "status_stack_turns", float(n))
			if with_series:
				stack_series.append({"metric": "status_stacks", "player": p, "turn": turn, "value": float(n)})

	func _add_arena(player: int, metric: String, v: float) -> void:
		var k := "%d|%s" % [player, metric]
		arena[k] = float(arena.get(k, 0.0)) + v

	func _event(state: BattleState, e: SimEvent) -> void:
		var sq := state.squads
		match e.type:
			&"switch":
				_add_arena(int(e.data["player"]), "forced_switches" if bool(e.data.get("forced", false)) else "switches", 1.0)
			&"engagement":
				if first_contact < 0:
					first_contact = e.tick
				for k in ["squad", "target"]:
					var row := sq.row_of(int(e.data.get(k, -1)))
					if row >= 0 and not contact.has(sq.player[row]):
						contact[sq.player[row]] = e.tick
				var arow := sq.row_of(int(e.data["squad"]))
				if arow >= 0 and not fire_engage.has(sq.player[arow]):
					fire_engage[sq.player[arow]] = e.tick
			&"unit_killed":
				if first_casualty < 0:
					first_casualty = e.tick
				var vrow := sq.row_of(int(e.data["squad"]))
				var krow := sq.row_of(int(e.data.get("by", -1)))
				if vrow >= 0 and krow >= 0 and sq.player[krow] != sq.player[vrow]:
					var st := sq.tmpl[vrow]
					var cls := "player"
					if state.rules.sq_keywords[st].has("civilian"):
						cls = "civilian"
					elif sq.player[vrow] == SimMetrics.NEUTRAL:
						cls = "neutral"
					var key := "%d|%s" % [sq.player[krow], cls]
					victim[key] = int(victim.get(key, 0)) + Fixed.round_div(state.rules.sq_value[st], state.rules.sq_members[st].size())
					if not fire_kill.has(sq.player[krow]):
						fire_kill[sq.player[krow]] = e.tick
					_add_fire(sq.player[krow], "kills", 1)
					var skey := "%d|%d" % [e.tick, int(e.data["squad"])]
					var n := int(tick_kills.get(skey, 0)) + 1
					tick_kills[skey] = n
					if (n - 1) * 2 < state.rules.sq_members[sq.tmpl[vrow]].size() and n * 2 >= state.rules.sq_members[sq.tmpl[vrow]].size():
						_add_fire(sq.player[krow], "wipes", 1)
			&"squad_fired":
				var frow := sq.row_of(int(e.data["squad"]))
				if frow >= 0:
					var fp := sq.player[frow]
					_add_fire(fp, "volleys", 1)
					_add_fire(fp, "shots", int(e.data["shots"]))
					_add_fire(fp, "hits", int(e.data["hits"]))
					_add_fire(fp, "victims", int(e.data.get("victims", 0)))
			&"shots_landed":  # projectiles count as hits where they land
				var lrow := sq.row_of(int(e.data["squad"]))
				if lrow >= 0:
					_add_fire(sq.player[lrow], "hits", int(e.data["hits"]))
			&"squad_damaged":
				# The event's "squad" is the ATTACKER (HealthSystem's "attacker|target" key);
				# "target" is the damaged squad. Fire counters credit the attacker (U1 D1).
				var arow := sq.row_of(int(e.data["squad"]))
				if arow >= 0 and not e.data.get("friendly", false):  # no credit for hitting friends
					var ap := sq.player[arow]
					_add_fire(ap, "raw", int(e.data["raw"]), true)
					_add_fire(ap, "dealt", int(e.data["damage"]), true)
					_add_fire(ap, "overkill", int(e.data["overkill"]), true)
					_add_fire(ap, "mitigation", int(e.data["mitigation"]), true)
					_add_fire(ap, "wasted_hits", int(e.data["wasted_hits"]))
					_add_fire(ap, "wasted_damage", int(e.data["wasted_damage"]), true)
			&"pool_surge", &"pool_break", &"pool_band":
				var row := sq.row_of(int(e.data["squad"]))
				var p := sq.player[row] if row >= 0 else 0
				var kind := {&"pool_surge": "surges", &"pool_break": "breaks", &"pool_band": "band_changes"}[e.type] as String
				var key := "%d|%s|%s" % [p, kind, e.data["pool"]]
				crossings[key] = int(crossings.get(key, 0)) + 1
				if e.type == &"pool_break" and e.data["pool"] == "morale" and first_break < 0:
					first_break = e.tick

	## Adds to a fire counter. Damage arrives fixed-point and is reported in
	## display points (like the ledger); counts arrive as plain ints.
	func _add_fire(player: int, metric: String, v: int, damage: bool = false) -> void:
		var k := "%d|%s" % [player, metric]
		var amount: float = Fixed.to_display(v).to_float() if damage else float(v)
		fire[k] = float(fire.get(k, 0.0)) + amount

	## Ticks from a player's first engagement to its first enemy kill, -1 if
	## either never happened. Player 0: the whole battle (earliest of each).
	func kill_gap(p: int) -> int:
		var e: int = fire_engage.get(p, -1) if p > 0 else _earliest(fire_engage)
		var k: int = fire_kill.get(p, -1) if p > 0 else _earliest(fire_kill)
		return k - e if e >= 0 and k >= 0 else -1

	static func _earliest(ticks: Dictionary) -> int:
		var best := -1
		for p in ticks:
			if best < 0 or int(ticks[p]) < best:
				best = int(ticks[p])
		return best

	func _series(state: BattleState, series: Array, turn: int) -> void:
		var zones := {}
		for z in state.zone_owner.size():
			if state.zone_owner[z] != 0:
				zones[state.zone_owner[z]] = int(zones.get(state.zone_owner[z], 0)) + 1
		for p in state.players:
			for kv: Array in [["vp", state.influence[p]], ["force", SimMetrics.battle_force(state, p)], ["zones", zones.get(p, 0)],
					["contact", 1 if contact.has(p) else 0]]:
				series.append({"metric": kv[0], "player": p, "turn": turn, "value": float(kv[1])})
		series.append_array(stack_series)
		stack_series.clear()

	## The last turn's series point (a battle can end mid-turn).
	func finish(state: BattleState, series: Array) -> void:
		_turn_end(state, state.turn)
		if with_series:
			_series(state, series, state.turn)
			with_series = false

	## Adds this battle's per-player totals to `acc` ("metric|player").
	func add_rows(state: BattleState, acc: Dictionary) -> void:
		var r := state.rules
		var sq := state.squads
		var put := func(m: String, p: int, v: float) -> void: acc["%s|%d" % [m, p]] = float(acc.get("%s|%d" % [m, p], 0.0)) + v
		for row in sq.count():
			var p := sq.player[row]
			var st := sq.tmpl[row]
			var start := r.sq_members[st].size()
			var gone := start - sq.alive[row]
			put.call("units_lost", p, gone)
			put.call("value_lost", p, r.sq_value[st] * gone / maxi(start, 1))
			if sq.destroyed[row] == 1:
				put.call("squads_lost", p, 1)
		for p in state.players:
			for m: String in FIRE:
				put.call("fire." + m, p, fire.get("%d|%s" % [p, m], 0.0))
			for m: String in SimMetrics.ARENA:
				put.call("arena." + m, p, arena.get("%d|%s" % [p, m], 0.0))
			put.call("vp", p, state.influence[p])
			put.call("value_destroyed", p, state.value_score[p])
			put.call("force_start", p, force_start.get(p, 0))
			put.call("zone_ticks", p, zone_ticks.get(p, 0))
			for c: String in SimMetrics.VICTIMS:
				put.call("value_destroyed." + c, p, victim.get("%d|%s" % [p, c], 0))
		for k: String in band_ticks:
			var parts := k.split("|")
			put.call("band.%s.%s" % [parts[1], parts[2]], int(parts[0]), band_ticks[k])
		for k: String in state.ledger:
			var parts := k.split("|")
			var owner := 0
			if parts[0].begins_with("P"):
				owner = int(parts[0].substr(1))  # a handler pool (sw-l1su.3)
			else:
				var row := sq.row_of(int(parts[0]))
				owner = sq.player[row] if row >= 0 else 0
			put.call("ledger." + state.rules.pool_ids[int(parts[1])], owner,
				Fixed.to_display(int(state.ledger[k])).to_float())
		for k: String in crossings:
			var parts := k.split("|")
			put.call("%s.%s" % [parts[1], parts[2]], int(parts[0]), crossings[k])


## Adds the derived fire means to a summed acc (after every battle is in):
## victims_per_volley and arena.damage_share are ratios of sums, so they
## are never summed themselves.
static func _ratios(acc: Dictionary) -> void:
	var dealt := 0.0
	for k: String in acc.keys():
		if k.begins_with("fire.dealt|"):
			dealt += float(acc[k])
	for k: String in acc.keys():
		if k.begins_with("fire.dealt|"):
			acc["arena.damage_share|" + k.get_slice("|", 1)] = float(acc[k]) / dealt if dealt > 0.0 else 0.0
	for k: String in acc.keys():
		if k.begins_with("fire.volleys|"):
			var p := k.get_slice("|", 1)
			var n := float(acc[k])
			acc["fire.victims_per_volley|" + p] = float(acc.get("fire.victims|" + p, 0.0)) / n if n > 0.0 else 0.0


## Stacks of "status"-tagged bundle instances on each player's squads
## (player -> stacks; players holding none are left out).
static func status_stacks(state: BattleState) -> Dictionary:
	var out := {}
	var fx := state.effects
	var bundles: Array = state.rules.fx.bundles
	for row in fx.count():
		var b := fx.bundle[row]
		if b < 0 or b >= bundles.size() or not (bundles[b]["tags"] as PackedStringArray).has(STATUS_TAG):
			continue
		var srow := state.squads.row_of(fx.holder_squad[row])
		if srow < 0:
			continue
		var p := state.squads.player[srow]
		out[p] = int(out.get(p, 0)) + fx.stacks[row]
	return out


## Value of a side's living units in a battle.
static func battle_force(state: BattleState, p: int) -> int:
	var r := state.rules
	var sq := state.squads
	var v := 0
	for row in sq.count():
		if sq.player[row] == p and sq.alive[row] > 0:
			v += r.sq_value[sq.tmpl[row]] * sq.alive[row] / maxi(r.sq_members[sq.tmpl[row]].size(), 1)
	return v
