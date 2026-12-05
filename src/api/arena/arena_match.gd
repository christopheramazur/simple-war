class_name ArenaMatch
extends RefCounted
## A playable Creature Arena match (sw-l1su.52): the player's lineup against
## an AI handler's, turn by turn. Each turn the player gives per-creature
## orders and at most one switch; the AI answers; the battle (a WorkshopRun of
## a scenario built in memory) plays one more turn. `commands` keeps every
## turn's commands, so scenario(n) is the whole match as one workshop
## scenario: battles are deterministic, and one run of it gives the same
## battle (the tests check this).
##
## Player 1 is the human (west), player 2 the AI (east). Lineups are in
## roster order: the first `active` creatures start on the field (slot 1 is
## the lead), the rest wait on the bench. A lineup may hold the same creature
## more than once; each copy is its own creature.

const PACKAGE := "arena"
const HUMAN := 1
const AI := 2
## Order kinds the player can give a creature on the field.
const AUTO := "auto"
const ATTACK := "attack"
const HOLD := "hold"
## The AI switches a creature out below this share of its HP...
const AI_SWITCH_BELOW_PCT := 35
## ... for a bench creature with at least this share.
const AI_SWITCH_INTO_PCT := 60

## format id -> the arena scenario template that plays it.
const SCENARIO_OF: Dictionary = {
	"format_1v1": "arena_format_1v1",
	"format_2v2": "arena_format_2v2",
	"format_3v3": "arena_format_3v3",
}

var format_id: String = "format_1v1"
var seed_value: int = 1
## Creature template IDs in roster order, by player (HUMAN, AI).
var teams: Dictionary = {}
## Squad key per roster place, by player: "p1_0", "p2_3" ...
var keys: Dictionary = {}
## Field slots per side (the format's `active`).
var active: int = 1
var turn_limit: int = 20
## Turns played so far.
var turn: int = 0
## Commands so far, as a workshop script: "<turn>" -> [orders and handler commands].
var commands: Dictionary = {}
## The latest run (turn 0: placed, not played).
var run: WorkshopRun
## What went wrong ("" when fine).
var error: String = ""
## Lines about the last turn: refused orders and switches, the AI's switch.
var notes: PackedStringArray = PackedStringArray()


## The arena package's loader (shared with the workshop).
static func loader() -> PackageLoader:
	return WorkshopRun.loader_for(PACKAGE)


## Creature template IDs a lineup can draw from, in file order.
static func roster() -> PackedStringArray:
	var out := PackedStringArray()
	var t := loader().templates
	for id in t.ids():
		if t.kind_of(id) == "creature" and not t.is_abstract(id) and t.values_of(id).has("unit"):
			out.append(id)
	return out


## The formats a match can be played in: [{"id", "name", "active", "brought"}].
static func formats() -> Array:
	var out := []
	var t := loader().templates
	for id: String in SCENARIO_OF:
		if t.has(id) and t.has(SCENARIO_OF[id]):
			var v := t.values_of(id)
			out.append({"id": id, "name": String(v.get("name", id)), "active": int(v["active"]), "brought": int(v["brought"])})
	return out


## The AI's lineup: `size` creatures drawn from `pool` by `seed_value`
## (deterministic), each species at most twice while the pool allows it.
static func ai_team(pool: PackedStringArray, size: int, seed_value: int) -> PackedStringArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["arena_ai_team", seed_value])
	var out := PackedStringArray()
	var used := {}
	var guard := 0
	while out.size() < size and not pool.is_empty() and guard < 200:
		guard += 1
		var id := pool[rng.randi_range(0, pool.size() - 1)]
		if int(used.get(id, 0)) >= 2 and guard < 100:
			continue
		used[id] = int(used.get(id, 0)) + 1
		out.append(id)
	return out


## A new match; `start` places it. `mine` is the player's lineup.
static func create(fmt: String, mine: PackedStringArray, theirs: PackedStringArray, seed_number: int = 1) -> ArenaMatch:
	var m := ArenaMatch.new()
	m.format_id = fmt
	m.seed_value = seed_number
	m.teams = {HUMAN: mine, AI: theirs}
	var t := loader().templates
	if t.has(fmt):
		m.active = int(t.values_of(fmt)["active"])
		m.turn_limit = int((t.values_of(fmt).get("victory", {}) as Dictionary).get("turn_limit", 20))
	for p: int in [HUMAN, AI]:
		var ks := PackedStringArray()
		for i in (m.teams[p] as PackedStringArray).size():
			ks.append("p%d_%d" % [p, i])
		m.keys[p] = ks
	return m


## Places both lineups (turn 0). False (and `error`) when it cannot.
func start() -> bool:
	if not SCENARIO_OF.has(format_id):
		error = "no arena format '%s'" % format_id
		return false
	for p: int in [HUMAN, AI]:
		if (teams[p] as PackedStringArray).size() < active:
			error = "a lineup needs at least %d creatures for this format" % active
			return false
	var sc := WorkshopScenario.from_dict(scenario(), "arena_match")
	if not sc.is_valid():
		error = "\n".join(sc.errors)
		return false
	run = WorkshopRun.begin(sc)
	if not run.is_ok():
		error = "\n".join(run.errors)
		return false
	return true


## The match as a workshop scenario: the format's turn limit, and every
## command so far as its script.
func scenario() -> Dictionary:
	var t := loader().templates
	var stands: Array = t.values_of(format_id)["stands"]
	var field := t.values_of(String(t.values_of(SCENARIO_OF[format_id])["map"]))
	var w := int(field["width"])
	var h := int(field["height"])
	var squads := []
	for p: int in [HUMAN, AI]:
		var team: PackedStringArray = teams[p]
		var bench_i := 0
		for i in team.size():
			var s := {"key": keys[p][i], "player": p, "squad": team[i], "facing": 0 if p == HUMAN else 180}
			if i < active:
				# On its format stand; the AI's is the stand's half-turn
				# (ArenaPreview.stand), as a switch-in lands.
				var x := int(stands[i]["x"]) if i < stands.size() else 4
				var y := int(stands[i]["y"]) if i < stands.size() else 2 + 4 * i
				s["at"] = [x, y] if p == HUMAN else [w - 1 - x, h - 1 - y]
				s["slot"] = i + 1
			else:
				s["at"] = [1 if p == HUMAN else w - 2, 2 + 3 * bench_i]
				s["bench"] = true
				bench_i += 1
			squads.append(s)
	var sc := commands.duplicate(true)
	return {"id": "arena_match", "component": "arena", "doc": "A played Creature Arena match.", "status": "explore",
		"package": PACKAGE, "map": SCENARIO_OF[format_id], "seed": seed_value, "turns": maxi(turn_limit, 1),
		"squads": squads, "script": sc, "probes": []}


func state() -> BattleState:
	return run.state if run != null else null


func is_over() -> bool:
	return run != null and (run.state.is_over() or turn >= turn_limit)


## The winner (HUMAN, AI, or 0 for a draw); -1 while the match runs.
func winner() -> int:
	if run == null:
		return -1
	if run.state.is_over() and String(run.state.result.get("reason", "")) != "turn_limit":
		return int(run.state.result.get("winner", 0))
	return _score_at_cap() if is_over() else -1


## How the match ended, in words ("" while it runs).
func result_reason() -> String:
	if run == null or not is_over():
		return ""
	if run.state.is_over() and String(run.state.result.get("reason", "")) != "turn_limit":
		return String(run.state.result.get("reason", ""))
	var a := standing(HUMAN)
	var b := standing(AI)
	return "turn limit: %s" % ("more creatures standing" if a[0] != b[0] else ("more HP left" if winner() != 0 else "even"))


## One creature of the lineup as the UI shows it: {"key", "player",
## "creature", "slot" (0 = bench), "hp", "hp_max" (whole HP), "fainted", "on_field"}.
func creature(key: String) -> Dictionary:
	var p := HUMAN if key.begins_with("p1_") else AI
	var i := int(key.get_slice("_", 1))
	var d := {"key": key, "player": p, "creature": teams[p][i], "slot": 0, "hp": 0, "hp_max": 1, "fainted": false, "on_field": false}
	if run == null or not run.sids.has(key):
		return d
	var sq := run.state.squads
	var row := sq.row_of(run.sids[key])
	if row < 0:
		return d
	d["slot"] = maxi(int(sq.slot[row]), 0)
	d["hp_max"] = maxi(int(sq.hp_max[row]) / Fixed.ONE, 1)
	d["hp"] = maxi(ceili(float(int(sq.hp_max[row]) - int(sq.hp_lost[row])) / Fixed.ONE), 0)
	d["fainted"] = sq.destroyed[row] == 1 or sq.alive[row] <= 0
	d["on_field"] = sq.is_active(row)
	return d


## Every creature of `player`'s lineup, in roster order (creature()).
func lineup(player: int) -> Array:
	var out := []
	for k: String in keys[player]:
		out.append(creature(k))
	return out


## Plays the next turn. `orders`: squad key -> {"type": AUTO | ATTACK | HOLD,
## "target": enemy key}; a creature on the field without one fights freely
## (AUTO). `switch`: {} or {"slot": field slot, "in": bench key}. `fills`:
## slot -> bench key for the slots a faint emptied (forced_slots); a slot
## without one gets the first creature on the bench in roster order (arena 01
## §2.8, the timeout default). Forced fills are free of the one-switch limit.
## Orders and switches the battle refuses are dropped and named in `notes`.
## False (and `error`) when the turn could not be played at all.
func play_turn(orders: Dictionary, switch: Dictionary = {}, fills: Dictionary = {}) -> bool:
	notes = PackedStringArray()
	error = ""
	if run == null or is_over():
		error = "the match is over"
		return false
	var t := turn + 1
	var entries := []
	for c: Dictionary in lineup(HUMAN):
		if c["on_field"]:
			var o := _order(HUMAN, c["key"], orders.get(c["key"], {"type": AUTO}))
			if not o.is_empty():
				entries.append(o)
	var sent := {}
	for slot: int in forced_slots(HUMAN):
		var into := String(fills.get(slot, ""))
		if not _can_send(HUMAN, into, sent):
			into = _first_bench(HUMAN, sent)
		if not into.is_empty():
			sent[into] = true
			entries.append({"handler": HUMAN, "type": "switch", "slot": slot, "in": into})
	if not switch.is_empty() and not sent.has(String(switch["in"])):
		entries.append({"handler": HUMAN, "type": "switch", "slot": int(switch["slot"]), "in": String(switch["in"])})
	entries.append_array(_ai_commands())
	# The run goes on from where it stands (WorkshopRun.play_next): orders in
	# its read form, metres in fixed point.
	var read := []
	for e: Dictionary in entries:
		var r := e.duplicate()
		for k: String in ["x", "y"]:
			if r.has(k):
				r[k] = int(r[k]) * Fixed.ONE
		read.append(r)
	var errs := run.errors.size()
	if not run.play_next(read):
		error = "\n".join(run.errors.slice(errs)) if run.errors.size() > errs else "the battle is over"
		run.errors.resize(errs)
		return false
	commands[str(t)] = entries
	for r: Dictionary in run.refusals:
		if int(r.get("turn", 0)) == t:
			notes.append("%s switch refused: %s" % ["Your" if int(r["player"]) == HUMAN else "The opponent's", r["reason"]])
	turn = t
	return true


## The first frame of turn `t` in the latest run (its playback).
func turn_start_frame(t: int) -> int:
	if run == null:
		return 0
	for f in run.frame_turn.size():
		if run.frame_turn[f] == t:
			return maxi(f - 1, 0)
	return maxi(run.frame_turn.size() - 1, 0)


## One creature's order as a script entry, or {} (no foe on the field, or
## refused: notes). AUTO attacks the nearest foe on the field; an attack on a
## foe the creature cannot see yet becomes an attack-move to where the foe
## stands, so it closes in.
func _order(player: int, key: String, o: Dictionary) -> Dictionary:
	if not run.sids.has(key):
		return {}
	var kind := String(o.get("type", AUTO))
	if kind == HOLD:
		return _checked(player, {"squad": key, "type": HOLD})
	var target := String(o.get("target", ""))
	if kind == AUTO or not creature(target).get("on_field", false):
		target = _nearest_foe(player, key)
	if target.is_empty():
		return {}
	var e := _checked(player, {"squad": key, "type": ATTACK, "target": target}, false)
	if not e.is_empty():
		return e
	var at := _pos(target)
	return _checked(player, {"squad": key, "type": "attack_move", "x": roundi(at.x), "y": roundi(at.y)})


## `e` when the battle would accept it (BattleOrders.validate on the state the
## turn starts from), else {} and, when `say`, a note. One bad order never
## stops the run.
func _checked(player: int, e: Dictionary, say: bool = true) -> Dictionary:
	var check := e.duplicate()
	check["squad"] = run.sids[e["squad"]]
	if check.has("target"):
		check["target"] = run.sids[check["target"]]
	for k: String in ["x", "y"]:
		if check.has(k):
			check[k] = int(check[k]) * Fixed.ONE
	var err := BattleOrders.validate(run.state, player, check)
	if err.is_empty():
		return e
	if say and player == HUMAN:
		notes.append("%s: order not given (%s)" % [_name(e["squad"]), err])
	return {}


## The squad's position in metres.
func _pos(key: String) -> Vector2:
	var sq := run.state.squads
	var row := sq.row_of(run.sids[key])
	return Vector2(float(sq.cx[row]), float(sq.cy[row])) / Fixed.ONE


## The key of the foe on the field nearest to `key`, or "".
func _nearest_foe(player: int, key: String) -> String:
	var me := _pos(key)
	var best := ""
	var best_d := INF
	for c: Dictionary in lineup(AI if player == HUMAN else HUMAN):
		if c["on_field"]:
			var d := me.distance_squared_to(_pos(c["key"]))
			if d < best_d:
				best_d = d
				best = c["key"]
	return best


## The AI handler's commands for the next turn: each creature on the field
## attacks its nearest foe; and it switches out its most hurt field creature
## below AI_SWITCH_BELOW_PCT for its healthiest bench creature at or above
## AI_SWITCH_INTO_PCT (one switch a turn).
func _ai_commands() -> Array:
	var out := []
	for c: Dictionary in lineup(AI):
		if c["on_field"]:
			var o := _order(AI, c["key"], {"type": AUTO})
			if not o.is_empty():
				out.append(o)
	var sent := {}
	for slot: int in forced_slots(AI):
		var into := _healthiest_bench(AI, sent)
		if not into.is_empty():
			sent[into] = true
			out.append({"handler": AI, "type": "switch", "slot": slot, "in": into})
			notes.append("The opponent sends in %s." % _name(into))
	if not sent.is_empty():
		return out
	var worst := {}
	var best := {}
	for c: Dictionary in lineup(AI):
		if c["fainted"]:
			continue
		var pct := 100 * int(c["hp"]) / int(c["hp_max"])
		if c["on_field"] and pct < AI_SWITCH_BELOW_PCT and (worst.is_empty() or pct < worst["pct"]):
			worst = {"slot": c["slot"], "pct": pct, "key": c["key"]}
		elif not c["on_field"] and pct >= AI_SWITCH_INTO_PCT and (best.is_empty() or pct > best["pct"]):
			best = {"pct": pct, "key": c["key"]}
	if worst.is_empty() or best.is_empty() or int(worst["slot"]) < 1:
		return out
	notes.append("The opponent recalls %s for %s." % [_name(worst["key"]), _name(best["key"])])
	out.append({"handler": AI, "type": "switch", "slot": int(worst["slot"]), "in": String(best["key"])})
	return out


## `player`'s field slots that a faint emptied and the bench can fill.
func forced_slots(player: int) -> PackedInt64Array:
	return BattleSwitch.forced_slots(run.state, player) if run != null else PackedInt64Array()


## Whether `key` is one of `player`'s creatures on the bench, alive, not in `taken`.
func _can_send(player: int, key: String, taken: Dictionary) -> bool:
	if not (keys[player] as PackedStringArray).has(key) or taken.has(key):
		return false
	var c := creature(key)
	return not c["on_field"] and not c["fainted"]


## The first creature on `player`'s bench in roster order not in `taken`, or "".
func _first_bench(player: int, taken: Dictionary = {}) -> String:
	for c: Dictionary in lineup(player):
		if not c["on_field"] and not c["fainted"] and not taken.has(c["key"]):
			return c["key"]
	return ""


## The bench creature with the most HP not in `taken`, or "".
func _healthiest_bench(player: int, taken: Dictionary = {}) -> String:
	var best := ""
	var best_hp := -1
	for c: Dictionary in lineup(player):
		if not c["on_field"] and not c["fainted"] and not taken.has(c["key"]) and int(c["hp"]) > best_hp:
			best_hp = int(c["hp"])
			best = c["key"]
	return best


## [creatures standing, HP left, HP in all] of `player`'s lineup.
func standing(player: int) -> Array:
	var n := 0
	var hp := 0
	var total := 0
	for c: Dictionary in lineup(player):
		total += int(c["hp_max"])
		if not c["fainted"]:
			n += 1
			hp += int(c["hp"])
	return [n, hp, total]


## The format's turn-limit rule, count_then_hp (arena 01 §4): more creatures
## standing wins; then the larger share of HP left; else a draw. Used when
## the battle itself has not decided at the cap (its own arena win conditions
## are sw-l1su.14).
func _score_at_cap() -> int:
	var a := standing(HUMAN)
	var b := standing(AI)
	if a[0] != b[0]:
		return HUMAN if a[0] > b[0] else AI
	# Compare HP shares without division: a.hp / a.total vs b.hp / b.total.
	var lhs: int = a[1] * maxi(b[2], 1)
	var rhs: int = b[1] * maxi(a[2], 1)
	if lhs != rhs:
		return HUMAN if lhs > rhs else AI
	return 0


func _name(key: String) -> String:
	var c := creature(key)
	return String(loader().templates.values_of(c["creature"]).get("name", c["creature"]))
