class_name HealthSystem
extends SimSystem
## Owns unit HP (E2Q2, E4Q1). Applies every hit queued this tick, after all
## fire, in canonical order (shooter unit ID, then queue order). A unit killed
## earlier in the drain takes no further hits; the hit that killed it gets the
## kill. Negative entries heal. Each depth-0 hit reports hit / damaged / kill
## / casualty to Effects; hits those hooks queue are drained in the same tick. Then: squad HP lost, Stamina sink for HP lost (R4Q5), Legend floats
## for archetypal damage (R5Q6), kills, Value score (each as far as
## Health.AFTER says it follows a hit from there), and a `squad_damaged`
## event per (attacker, target) pair. That event also carries the fire
## accounting (U1 D1): `raw` (positive damage queued, before any defence),
## `wasted_hits` / `wasted_damage` (queued on a unit already dead), `overkill`
## (post-defence damage past the HP a killing hit needed) and `mitigation`
## (raw minus what got through the defence; evasion and cover are mitigation). For
## every live hit, raw = mitigation + damage + overkill.
## A `unit_killed` event carries `one_volley`: the unit was at full HP when
## this tick's hits began (sw-pd2l.8, the first volley that landed killed it).


func system_name() -> StringName:
	return &"health"


## Per-pair tally slots ("attacker|target" -> Array of these).
const T_DEALT := 0
const T_KILLS := 1
const T_RAW := 2
const T_WASTED_HITS := 3
const T_WASTED := 4
const T_OVERKILL := 5
const T_MITIGATION := 6
const T_FRIENDLY := 7
const T_SLOTS := 8


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	# "attacker|target" -> [T_* slots]; first-seen order kept for events.
	var tally := {}
	var pairs: Array[String] = []
	# Victim unit row -> it was at full HP when this tick's hits began.
	var full := {}
	# "healer|target" -> HP restored (fixed); told after the damage (sw-iqz6.12).
	var heals := {}
	while not state.damage_queue.is_empty():
		var q := state.damage_queue
		state.damage_queue = PackedInt64Array()
		_drain(state, q, tally, pairs, full, heals)
	for key in pairs:
		var ids := key.split("|")
		var t: Array = tally[key]
		var told := {"squad": int(ids[0]), "target": int(ids[1]),
			"damage": t[T_DEALT], "kills": t[T_KILLS], "raw": t[T_RAW],
			"wasted_hits": t[T_WASTED_HITS], "wasted_damage": t[T_WASTED],
			"overkill": t[T_OVERKILL], "mitigation": t[T_MITIGATION]}
		if t[T_FRIENDLY] > 0:
			told["friendly"] = true  # its own side's shots
		state.events.push(&"squad_damaged", told, state.tick)
	for key: String in heals:
		var hs := key.split("|")
		state.events.push(&"squad_healed", {"squad": int(hs[0]), "target": int(hs[1]), "amount": heals[key]}, state.tick)


func _drain(state: BattleState, q: PackedInt64Array, tally: Dictionary, pairs: Array[String], full: Dictionary, heals: Dictionary) -> void:
	var n := q.size() / Health.STRIDE
	var order: Array[int] = []
	order.resize(n)
	for i in n:
		order[i] = i
	order.sort_custom(func(a: int, b: int) -> bool:
		var ua := q[a * Health.STRIDE + Health.Q_BY_UNIT]
		var ub := q[b * Health.STRIDE + Health.Q_BY_UNIT]
		return ua < ub if ua != ub else a < b)
	var r := state.rules
	var sq := state.squads
	var u := state.units
	for i in order:
		var o := i * Health.STRIDE
		var victim := u.row_of(q[o + Health.Q_VICTIM])
		var by_squad := q[o + Health.Q_BY_SQUAD]
		var row := sq.row_of(by_squad)
		var trow := sq.row_of(q[o + Health.Q_VICTIM_SQUAD])
		# Who it came from decides what follows (Health.AFTER).
		var from := Health.From.NOBODY
		if q[o + Health.Q_FLAGS] & Health.F_FRIENDLY_FIRE != 0:
			from = Health.From.FRIENDLY_FIRE
		elif row >= 0:
			from = Health.From.ENEMY if trow >= 0 and sq.player[row] != sq.player[trow] else Health.From.OWN
		var raw: int = q[o + Health.Q_DAMAGE]
		if victim < 0 or trow < 0 or u.hp[victim] <= 0:
			# Queued on a unit already dead (or gone): wasted fire (U1 D1).
			if raw > 0 and row >= 0 and trow >= 0:
				var wt := _slots(tally, pairs, by_squad, q[o + Health.Q_VICTIM_SQUAD])
				wt[T_WASTED_HITS] += 1
				wt[T_WASTED] += raw
				wt[T_RAW] += raw
			continue
		var depth := q[o + Health.Q_DEPTH]
		if raw < 0:
			var healed := _heal(state, victim, -raw)
			if healed > 0:
				# hp_lost is the squad's current deficit, so a heal pays it back
				# (sw-l1su.77: hp_below_pct and the AI read it after a heal).
				var lost_h: PackedInt64Array = sq.take_column(&"hp_lost")
				lost_h[trow] = maxi(lost_h[trow] - healed, 0)
				sq.put_column(&"hp_lost", lost_h)
				var hk := "%d|%d" % [by_squad, q[o + Health.Q_VICTIM_SQUAD]]
				heals[hk] = int(heals.get(hk, 0)) + healed
			if healed > 0 and Health.follows(from, Health.After.HEAL_LEGEND):
				_legend_per_10(state, row, &"healed", healed, -1)
			continue
		if not full.has(victim):
			full[victim] = u.hp[victim] >= u.hp_max[victim]
		var dtype := q[o + Health.Q_TYPE]
		var cover := r.f_cover_evasion[r.feature_at(u.x[victim], u.y[victim])]
		var res := DamagePipeline.apply(state, victim, raw, dtype, cover, q[o + Health.Q_FLAGS])
		var dealt: int = res["to_hp"] + res["to_temp"]
		var killed: bool = res["killed"]
		# Post-defence damage past what a killing hit needed (U1 D1 overkill).
		var through: int = res["through"]
		var overkill := maxi(through - dealt, 0) if killed else 0
		if dealt > 0:
			var lost: PackedInt64Array = sq.take_column(&"hp_lost")
			lost[trow] += res["to_hp"]
			sq.put_column(&"hp_lost", lost)
			var stam := Fixed.from_ratio(res["to_hp"] * 100 * r.sink("stamina_per_hp_lost_pct"), maxi(sq.hp_max[trow], 1))
			Pools.flow(state, trow, BattleSquads.STAMINA, -stam, &"hp_lost")
			if Health.follows(from, Health.After.DEALER_LEGEND):
				_legend_per_10(state, row, &"dmg_dealt", dealt, dtype)
			if Health.follows(from, Health.After.VICTIM_LEGEND):
				_legend_per_10(state, trow, &"dmg_taken", dealt, dtype)
		var vid := u.id_at(victim)
		var tid := sq.id_at(trow)
		var by_unit := q[o + Health.Q_BY_UNIT]
		if state.trace_shots and dealt > 0:
			state.hit_trace.append_array(PackedInt64Array([state.tick, vid, dealt, by_unit]))
		if killed:
			state.commands.despawn(&"unit", vid)
			if Health.follows(from, Health.After.SCORE):
				var killer := sq.player[row]
				state.value_score[killer] = int(state.value_score[killer]) + Fixed.round_div(r.sq_value[sq.tmpl[trow]], r.sq_members[sq.tmpl[trow]].size())
			state.events.push(&"unit_killed", {"unit": vid, "squad": tid, "by": by_squad, "one_volley": bool(full[victim])}, state.tick)
			_count_loss(state, trow)
		if dealt > 0:
			_hurt(state, from, "damaged", tid, vid, by_squad, by_unit, dealt, depth, dtype, q[o + Health.Q_FLAGS])
			if Health.follows(from, Health.After.DEALER_HOOKS):
				Effects.on_event(state, "hit", by_squad, by_unit, tid, vid, Fixed.ONE, depth, -1, q[o + Health.Q_FLAGS])
			if Health.follows(from, Health.After.MOMENTUM):
				Pools.hit_landed(state, row)  # momentum (sw-l1su.41, R-MO1)
			if depth == 0:
				ArenaField.react(state, victim, trow, by_squad, dtype, dealt)  # sw-l1su.24
		if killed:
			_hurt(state, from, "casualty", tid, vid, by_squad, by_unit, Fixed.ONE, depth)
			if Health.follows(from, Health.After.DEALER_HOOKS):
				Effects.on_event(state, "kill", by_squad, by_unit, tid, vid, Fixed.ONE, depth)
		if row < 0:
			continue
		var t := _slots(tally, pairs, by_squad, tid)
		t[T_DEALT] += dealt
		t[T_KILLS] += 1 if killed else 0
		t[T_RAW] += raw
		t[T_OVERKILL] += overkill
		t[T_MITIGATION] += raw - through
		t[T_FRIENDLY] += 1 if from == Health.From.FRIENDLY_FIRE else 0


## Tells the victim's effects and abilities that it was hurt: its hooks, and what
## being hurt ends.
func _hurt(state: BattleState, from: int, event: String, tid: int, vid: int, by_squad: int, by_unit: int, amount: int, depth: int, dtype: int = -1, flags: int = 0) -> void:
	if Health.follows(from, Health.After.VICTIM_HOOKS):
		Effects.on_event(state, event, tid, vid, by_squad, by_unit, amount, depth, dtype, flags)  # ends what it must too
	elif Health.follows(from, Health.After.ENDS):
		Effects.end_on(state, event, tid, depth, dtype)
	if Health.follows(from, Health.After.ENDS):
		Abilities.on_event(state, event, tid, by_squad)


## The tally slots for one (attacker, target) pair, created on first use.
func _slots(tally: Dictionary, pairs: Array[String], by_squad: int, tid: int) -> Array:
	var key := "%d|%d" % [by_squad, tid]
	if not tally.has(key):
		tally[key] = [0, 0, 0, 0, 0, 0, 0, 0]
		pairs.append(key)
	return tally[key]


## Heals `victim` by up to `amount`; returns what it healed.
func _heal(state: BattleState, victim: int, amount: int) -> int:
	var u := state.units
	var hp: PackedInt64Array = u.take_column(&"hp")
	var before := hp[victim]
	hp[victim] = mini(hp[victim] + amount, u.hp_max[victim])
	u.put_column(&"hp", hp)
	return hp[victim] - before


func _count_loss(state: BattleState, trow: int) -> void:
	var sq := state.squads
	var alive: PackedInt64Array = sq.take_column(&"alive")
	alive[trow] -= 1
	var gone := alive[trow] <= 0
	sq.put_column(&"alive", alive)
	if gone:
		var d: PackedByteArray = sq.take_column(&"destroyed")
		d[trow] = 1
		sq.put_column(&"destroyed", d)
		state.events.push(&"squad_destroyed", {"squad": sq.id_at(trow), "player": sq.player[trow]}, state.tick)


## Legend for archetypal damage: dealers on damage dealt, sappers on damage of
## a sapper_legend type dealt (sw-686e), tanks on damage taken, supports on healing given (counter
## "healed", kept in dmg_dealt: a support earns nothing from damage; only a
## ruleset that names legend_support_per_10_healed floats it, sw-l1su.58);
## one float per 10 points (R5Q6).
func _legend_per_10(state: BattleState, row: int, counter: StringName, amount: int, dtype: int) -> void:
	var r := state.rules
	var sq := state.squads
	var arche := BattleRules.ARCHETYPES[r.sq_archetype[sq.tmpl[row]]]
	var key := ""
	if counter == &"dmg_dealt" and arche == "damage":
		key = "legend_damage_per_10_dealt"
	elif counter == &"dmg_dealt" and arche == "sapper" and r.is_sapper_legend(dtype):
		key = "legend_sapper_per_10_dealt"
	elif counter == &"dmg_taken" and arche == "tank":
		key = "legend_tank_per_10_taken"
	elif counter == &"healed" and arche == "support":
		key = "legend_support_per_10_healed"
		counter = &"dmg_dealt"
	if key.is_empty() or r.flt(key) == 0:
		return
	var col: PackedInt64Array = sq.take_column(counter)
	col[row] += amount
	var ten := 10 * Fixed.ONE  # damage is fixed-point (E3Q1)
	var tens := col[row] / ten
	col[row] -= tens * ten
	sq.put_column(counter, col)
	if tens > 0:
		Pools.flow(state, row, BattleSquads.LEGEND, Fixed.from_int(tens * r.flt(key)), StringName("legend_" + arche))
