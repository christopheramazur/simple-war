class_name ArenaMoveFire
extends RefCounted
## A creature's moves in battle (sw-mg7p; arena 02 §2.1-2.5, §2.8). A
## creature whose `moves` name damaging `move` templates fires them through
## the strike op (ArenaStrike) instead of its body's weapon:
## - When the body weapon is ready (CombatSystem's readiness gate), the
##   creature fires the first move in its list that has points left (R-MP1,
##   -1 unlimited, R-MP2), is off cooldown and has a living creature of the
##   engaged squad within range_m and line of fire (R-P2: range is checked at
##   fire time). Its power, element, accuracy and contact come from the move.
## - A creature fires at most one move a turn: a move is an order, one a
##   turn, that fires once (02 §2.4, W-C1, W-T4), so after a move none fires
##   for ticks_per_turn ticks. Each move's own cooldown is cooldown_turns
##   turns, counted in real time from when it fired (02 §2.4: content writes
##   turns; ticks_per_turn turns them into ticks).
## - Firing a move paces the body weapon as a shot (CombatSystem._after_fire).
## - When no move can fire, the body weapon fires: the creature's Basic attack
##   (unlimited, R-MP2), as before this bead.
## - Costs (arena_energy) are paid when a move is ordered (R-W1); auto-fired
##   moves are not ordered, so they cost nothing here. Ordering moves, aim and
##   area shapes (02 §2.3) are later beads.
## Per-move state is BattleState.move_state (squad ID -> HEAD ints, then
## STRIDE ints per fire move); only this file writes it. It is hashed and saved only when
## non-empty, so a battle with no creature moves hashes as before.

## The squad's own ints first: the first tick any move may fire again.
const HEAD: int = 1
const STRIDE: int = 2
const S_READY: int = 0  ## the first tick the move may fire again
const S_USED: int = 1   ## points spent this battle


## Fills a move's battle values into its `info` (BattleRules.move_info) from
## its template values `m`.
static func compile_move(r: BattleRules, info: Dictionary, m: Dictionary) -> void:
	var el := str(m.get("element", ""))
	info["power"] = int(m.get("power", 0))
	info["accuracy_pm"] = int(m.get("accuracy_pm", ArenaFormula.NEUTRAL))
	info["contact"] = bool(m.get("contact", false))
	info["dtype"] = r.damage_types.find(el) if not el.is_empty() else -1
	info["range"] = int(Fixed.parse_decimal(str(m.get("range_m", 0))).get("value", 0))
	info["points"] = int(m.get("points", -1))
	info["cooldown_turns"] = int(m.get("cooldown_turns", 0))


## The creature's moves that fire as strikes, in list order: compiled move
## templates that deal damage (not support, power above 0).
static func fire_moves(r: BattleRules, moves: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for mid in moves:
		var info: Dictionary = r.move_info.get(mid, {})
		if info.has("power") and info["class"] != "support" and int(info["power"]) > 0:
			out.append(mid)
	return out


## The strike effect of move `mid`, as EffectRules compiles a strike.
static func effect(r: BattleRules, mid: String) -> Dictionary:
	var info: Dictionary = r.move_info[mid]
	return {"op": "strike", "when": "apply", "power": info["power"], "element": info["element"],
		"accuracy_pm": info["accuracy_pm"], "dtype": maxi(int(info["dtype"]), 0), "contact": info["contact"]}


## Points left of the `i`-th fire move of squad `sid` (-1 unlimited).
static func points_left(state: BattleState, sid: int, mid: String, i: int) -> int:
	var pts := int(state.rules.move_info[mid]["points"])
	if pts < 0:
		return -1
	var st: PackedInt64Array = state.move_state.get(sid, PackedInt64Array())
	return maxi(pts - (st[HEAD + i * STRIDE + S_USED] if st.size() > HEAD + i * STRIDE else 0), 0)


## Whether the `i`-th fire move of squad `sid` is cooling down this tick.
static func cooling(state: BattleState, sid: int, i: int) -> bool:
	var st: PackedInt64Array = state.move_state.get(sid, PackedInt64Array())
	return st.size() > HEAD + i * STRIDE and state.tick < st[HEAD + i * STRIDE + S_READY]


## Whether squad `sid` fired a move less than a turn ago.
static func paced(state: BattleState, sid: int) -> bool:
	var st: PackedInt64Array = state.move_state.get(sid, PackedInt64Array())
	return not st.is_empty() and state.tick < st[0]


## Fires one move of the creature in squad row `row` (its unit row `urow`) at
## squad row `trow`, if one can fire. Returns {} when none can (the caller
## fires the body weapon), else {"move", "victim" (unit row), "damage"}.
static func fire(state: BattleState, row: int, urow: int, trow: int, targets: PackedInt64Array) -> Dictionary:
	var r := state.rules
	var sq := state.squads
	var att: Dictionary = r.creature_of.get(sq.tmpl[row], {})
	var fm: PackedStringArray = att.get("fire_moves", PackedStringArray())
	if fm.is_empty() or not r.creature_of.has(sq.tmpl[trow]):
		return {}
	var sid := sq.id_at(row)
	if paced(state, sid):
		return {}
	for i in fm.size():
		var mid := fm[i]
		if points_left(state, sid, mid, i) == 0 or cooling(state, sid, i):
			continue
		var victim := _victim(state, urow, targets, int(r.move_info[mid]["range"]))
		if victim < 0:
			continue
		_spend(state, sid, fm.size(), i, int(r.move_info[mid]["cooldown_turns"]) * r.ticks_per_turn)
		state.events.push(&"move_used", {"squad": sid, "target": sq.id_at(trow), "move": mid}, state.tick)
		var dmg := ArenaStrike.strike(state, sid, sq.id_at(trow), state.units.id_at(victim), effect(r, mid), 0, true)
		return {"move": mid, "victim": victim, "damage": dmg}
	return {}


## The nearest living unit of `targets` within `reach` of unit row `urow` and
## in its line of fire (ties: the earlier row), or -1.
static func _victim(state: BattleState, urow: int, targets: PackedInt64Array, reach: int) -> int:
	var u := state.units
	var r := state.rules
	var best := -1
	var best_d := 0
	for t in targets:
		if u.hp[t] <= 0:
			continue
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
		if d > reach or (best >= 0 and d >= best_d):
			continue
		if not r.los(u.x[urow], u.y[urow], u.x[t], u.y[t]):
			continue
		best = t
		best_d = d
	return best


## Spends a point of the `i`-th of `n` fire moves of squad `sid` and starts
## its cooldown of `cd_ticks`; no move fires for the next turn.
static func _spend(state: BattleState, sid: int, n: int, i: int, cd_ticks: int) -> void:
	var st: PackedInt64Array = state.move_state.get(sid, PackedInt64Array())
	if st.size() < HEAD + n * STRIDE:
		st.resize(HEAD + n * STRIDE)
	st[0] = state.tick + state.rules.ticks_per_turn
	st[HEAD + i * STRIDE + S_READY] = state.tick + cd_ticks
	st[HEAD + i * STRIDE + S_USED] += 1
	state.move_state[sid] = st
