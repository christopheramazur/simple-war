class_name TargetPolicy
extends RefCounted
## Which unit a shot goes to, and whether queued damage already covers a unit
## (GDD 02 §2.6 Fire distribution, sw-txnj.1). Static only: the fire pass, the
## read model and the workshop probes ask the same question the same way.
## Range and sight come from CombatSystem.shot_gate, so this file never
## re-derives them.
##
## The policy is data: the ruleset's fire.policy (DataSchema.FIRE_POLICIES),
## which a squad's fire_policy column may override (sw-pd2l.4).
## - nearest (default): the nearest unit in reach. Spread: a target whose
##   queued damage already covers its HP is skipped while another is in
##   reach; a covered target is only the fallback.
## - focus: kill priority. Remaining HP = HP minus the expected damage queued
##   this volley. A hit that can finish a unit goes to the one it overshoots
##   least (best fit); otherwise to the lowest remaining HP; ties go to the
##   lowest unit ID, so the whole squad agrees. A fire mode with an area
##   picks the victim whose radius holds the most units the hit would finish,
##   then the most useful damage (damage up to each unit's remaining HP).
##   With nothing uncovered in reach it falls back to nearest.
## - prowess: focus, as good as the squad's fire discipline (GDD 02 §2.8
##   Prowess, sw-pd2l.5). Efficacy e = Prowess / Neutral, 0 up to
##   capacity / Neutral. Focus quality q = discipline x e, 0-1: the unit fires
##   at the nearest of the first K candidates in kill priority (area modes:
##   in area score), K = 1 + (1 - q) x (candidates - 1), the fraction of K
##   carried by the unit's acc_focus. Coordination c = coordination x e
##   (datalink: no e), 0-100%: each unit volley adds c to acc_coord; at 100
##   the unit sees the squad's queued hits this volley (and follows the area
##   plan), else it sees only HP already lost and may overkill. q = 1 and
##   c = 100% (Surging, by default) is exactly focus.
##
## Area plan (focus): one splash finishing five units can strand a tougher
## unit that needs two. So at the start of a volley the squad's ready
## area-mode shooters are planned together: greedy in row order, then each
## shot is moved to the best victim given the others' splashes while that
## raises the volley's kills (then useful damage), at most PLAN_PASSES rounds.
## The plan assumes every planned shot hits (a miss changes nothing).
##
## Cost per shooter: one pass over the targets, the range test before
## anything else, the shot gate (and its line of sight) only for a candidate
## that beats the best so far. Area modes read the splash sets the Volley
## builds once per radius (O(|T|^2) per volley). Expected damage comes from
## DamagePipeline.preview, memoised in the rules for unmodified units, so a
## pick costs about one nearest pass (perf gate: CombatSystem within +15% of
## nearest on duel_crossroads).

const NEAREST: int = 0
const FOCUS: int = 1
const PROWESS: int = 2
const _PCT: int = 100 * Fixed.ONE
const PLAN_PASSES: int = 1
## Area score: kills above this bit, useful damage (fixed) below it.
const _KILL_SHIFT: int = 40


## One squad's volley this tick: its policy, the area splash sets and the
## area plan (shooter unit row -> victim unit row). Built by begin_volley.
class Volley extends RefCounted:
	var policy: int = NEAREST
	var plan: Dictionary = {}
	## radius -> {victim row: PackedInt64Array of the living target rows its
	## splash reaches, itself first}. Hits apply after fire, so the set of
	## living targets is fixed for the volley.
	var near: Dictionary = {}
	## Expected damage memo of this tick's volley (see _expected_memo).
	var ex: Dictionary = {}
	## Prowess: the squad's focus quality (fixed, 0-ONE) and coordination
	## (fixed percent), and whether the unit being resolved (view) sees the
	## squad's queued hits.
	var q: int = Fixed.ONE
	var coord: int = _PCT
	var sees: bool = true


## The area plan's score of every victim for one kind of hit (damage, type
## and radius), kept up to date as splashes are planned (sw-lo50). A score is
## the sum of its splash set's parts (_area_part), and the sets are symmetric
## (o is in near[v] exactly when v is in near[o]), so when a unit's part
## changes only the scores of near[o] move, by the same difference: always
## equal to _area_score, without summing again. Arrays are by unit row.
class AreaScores extends RefCounted:
	var near: Dictionary
	var hit := PackedInt64Array()
	var part := PackedInt64Array()
	var score := PackedInt64Array()

	func _init(state: BattleState, reach: Dictionary, dmg: int, dtype: int, planned: PackedInt64Array, ex: Dictionary) -> void:
		near = reach
		var hp := state.units.hp
		hit.resize(hp.size())
		part.resize(hp.size())
		score.resize(hp.size())
		for o: int in near:
			var e := TargetPolicy._expected_memo(state, ex, o, dmg, dtype)
			hit[o] = e
			part[o] = TargetPolicy._area_part(e, hp[o] - planned[o])
		for v: int in near:
			var sum := 0
			var splash: PackedInt64Array = near[v]
			for o in splash:
				sum += part[o]
			score[v] = sum

	## Takes in a change of the planned damage on the units of `splash`.
	func update(hp: PackedInt64Array, planned: PackedInt64Array, splash: PackedInt64Array) -> void:
		for o in splash:
			var rem := hp[o] - planned[o]
			var e := hit[o]
			# _area_part, inlined: this is the plan's innermost loop.
			var now := 0 if rem <= 0 else ((1 << _KILL_SHIFT) + rem if e >= rem else e)
			var diff := now - part[o]
			if diff == 0:
				continue
			part[o] = now
			var around: PackedInt64Array = near[o]
			for v in around:
				score[v] += diff


## The targeting policy of the squad at row: its fire_policy override, else
## the ruleset's fire.policy.
static func squad_policy(state: BattleState, row: int) -> int:
	var p := state.squads.fire_policy[row]
	return p if p >= 0 else state.rules.fire_policy


## Starts the volley of the squad at row against `targets` (the engaged
## squad's unit rows; nothing queued yet).
static func begin_volley(state: BattleState, row: int, targets: PackedInt64Array) -> Volley:
	var v := Volley.new()
	v.policy = squad_policy(state, row)
	if v.policy == PROWESS:
		v.q = focus_quality(state, row)
		v.coord = coordination(state, row)
	if v.policy != NEAREST:
		_plan_area(state, row, targets, v)
	return v


## Prowess efficacy of the squad at row (fixed): Prowess / Neutral, from 0
## up to capacity / Neutral (it rises above 1, unlike Instinct's).
static func prowess_efficacy(state: BattleState, row: int) -> int:
	return Pools.efficacy(state, row, BattleSquads.PROWESS, 0, Pools.headroom(state, row, BattleSquads.PROWESS))


## Focus quality q of the squad at row (fixed, 0-ONE): discipline x efficacy.
static func focus_quality(state: BattleState, row: int) -> int:
	var st := state.squads.tmpl[row]
	var disc := Stats.squad(state, row, &"squad.fire.discipline_pct", state.rules.sq_fire_discipline[st])
	return Fixed.clamp_fixed(Fixed.mul_ratio(disc, prowess_efficacy(state, row), _PCT), 0, Fixed.ONE)


## Coordination c of the squad at row (fixed percent, 0-100): coordination
## x efficacy, or the stat alone for a datalinked squad.
static func coordination(state: BattleState, row: int) -> int:
	var st := state.squads.tmpl[row]
	var c := Stats.squad(state, row, &"squad.fire.coordination_pct", state.rules.sq_fire_coordination[st])
	if state.rules.sq_fire_datalink[st] == 0:
		c = Fixed.mul(c, prowess_efficacy(state, row))
	return Fixed.clamp_fixed(c, 0, _PCT)


## What the shooter at urow sees of the squad's queued damage this volley:
## `pending` itself, or (prowess, an uncoordinated volley) nothing. Call once
## per unit volley, before its first pick: under prowess it advances the
## unit's acc_coord. Other policies always see pending.
static func view(state: BattleState, urow: int, pending: Dictionary, volley: Volley) -> Dictionary:
	if volley == null or volley.policy != PROWESS:
		return pending
	var u := state.units
	var col: PackedInt64Array = u.take_column(&"acc_coord")
	col[urow] += volley.coord
	volley.sees = col[urow] >= _PCT
	if volley.sees:
		col[urow] -= _PCT
	u.put_column(&"acc_coord", col)
	return pending if volley.sees else {}


## The victim for the shooter at urow among `targets` (unit rows of one
## squad), or -1 if none is in reach. Without a volley the shooter's squad
## policy is resolved and nothing is planned (read models, tests).
static func pick(state: BattleState, urow: int, targets: PackedInt64Array, w: int, m: int, pending: Dictionary, volley: Volley = null) -> int:
	var policy := volley.policy if volley != null else squad_policy(state, state.squads.row_of(state.units.squad[urow]))
	if policy == NEAREST:
		return nearest(state, urow, targets, w, m, pending)
	var r := state.rules
	if policy == PROWESS:
		var q := volley.q if volley != null else focus_quality(state, state.squads.row_of(state.units.squad[urow]))
		if q < Fixed.ONE:
			return _prowess(state, urow, targets, w, m, pending, q, volley)
	if r.md_aoe[m] <= 0:
		return _focus(state, urow, targets, w, m, pending)
	var dmg := hit_damage(state, urow, m)
	var reach := _reach(state, volley, targets, r.md_aoe[m])
	if volley != null and volley.plan.has(urow) and volley.sees:
		var pv: int = volley.plan[urow]
		if reach.has(pv) and _area_useful(state, reach[pv], dmg, r.wp_type[w], pending, volley.ex):
			return pv
	var best := _best_area(state, _area_cands(state, urow, targets, w, m), w, dmg, pending, reach, _ex(volley))
	return best if best >= 0 else nearest(state, urow, targets, w, m, pending)


## Nearest living target in range and sight, preferring ones whose queued
## damage doesn't already cover their HP. -1 if none in reach. The shot gate
## (and its line of sight) runs only for a target nearer than the best so far
## (sw-arse): both tests must pass for a target to be taken, so testing the
## cheap one first picks the same unit with fewer traces.
static func nearest(state: BattleState, urow: int, targets: PackedInt64Array, w: int, m: int, pending: Dictionary) -> int:
	var u := state.units
	var best := -1
	var best_d := 1 << 62
	var fallback := -1
	var fallback_d := 1 << 62
	for t in targets:
		if u.hp[t] <= 0:
			continue
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
		var is_covered := covered(u, t, pending)
		if (is_covered and d >= fallback_d) or (not is_covered and d >= best_d):
			continue
		if CombatSystem.shot_gate(state, urow, t, w, m, d) != CombatSystem.GATE_OK:
			continue
		if is_covered:
			fallback_d = d
			fallback = t
		else:
			best_d = d
			best = t
	return best if best >= 0 else fallback


## True when the expected damage already queued on the unit covers its HP.
## `pending` holds each queued hit through the victim's defences without
## evasion and block (DamagePipeline.preview), so armour counts (sw-pd2l.3).
static func covered(u: BattleUnits, t: int, pending: Dictionary) -> bool:
	return int(pending.get(t, 0)) >= u.hp[t]


## The shooter's next hit, fixed: the mode's damage after modifiers, plus the
## crit bonus when its next hit is the every-Nth crit (predictable, R5Q5).
## The same sum CombatSystem._fire_squad queues.
static func hit_damage(state: BattleState, urow: int, m: int) -> int:
	var r := state.rules
	var dmg := Stats.unit(state, urow, &"weapon.modes.*.damage", r.md_damage[m])
	if r.md_crit_every[m] > 0 and (state.units.hits[urow] + 1) % r.md_crit_every[m] == 0:
		dmg += Fixed.round_div(dmg * r.md_crit_bonus[m], 100)
	return dmg


## Kill priority with the best-fit tie-break (single-target modes). The
## range test (cheap) runs before the expected damage; the full shot gate
## (line of sight) only for a candidate that beats the best so far. With no
## pick, the nearest fallback runs only over the targets skipped before the
## gate (covered, or no damage through): every other one in range failed it.
static func _focus(state: BattleState, urow: int, targets: PackedInt64Array, w: int, m: int, pending: Dictionary) -> int:
	var u := state.units
	var r := state.rules
	var dmg := -1  # hit_damage, once a target is in range
	var dtype := r.wp_type[w]
	var best := -1
	var best_fin := false
	var best_key := 0
	var best_id := 0
	var skipped := PackedInt64Array()
	for t in targets:
		if u.hp[t] <= 0:
			continue
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
		if not _in_range(r, w, d, u.x[urow], u.y[urow], u.x[t], u.y[t]):
			continue
		var rem := u.hp[t] - int(pending.get(t, 0))
		if rem <= 0:
			skipped.append(t)
			continue
		if dmg < 0:
			dmg = hit_damage(state, urow, m)
		var e := _expected(state, t, dmg, dtype)
		if e <= 0:
			skipped.append(t)
			continue
		var fin := e >= rem
		# Lower is better: the overshoot of a finishing hit, else what is left.
		var key := e - rem if fin else rem
		var id := u.id_at(t)
		if best >= 0:
			if best_fin and not fin:
				continue
			if fin == best_fin and (key > best_key or (key == best_key and id >= best_id)):
				continue
		if CombatSystem.shot_gate(state, urow, t, w, m, d) != CombatSystem.GATE_OK:
			continue
		best = t
		best_fin = fin
		best_key = key
		best_id = id
	if best >= 0 or skipped.is_empty():
		return best
	return nearest(state, urow, skipped, w, m, pending)


## Prowess below full focus quality: the nearest of the first K candidates
## in kill priority (single-target: finishing hits by least overshoot, then
## lowest remaining HP; area: area score), ties to the lowest unit ID. A
## candidate is a living target in reach (range and shot gate) on which the
## hit does useful damage. K = 1 + (1 - q) x (N - 1); its fraction is carried
## by acc_focus, advanced only with a volley (read models peek). With no
## candidate, nearest over the targets skipped as covered or immune.
static func _prowess(state: BattleState, urow: int, targets: PackedInt64Array, w: int, m: int, pending: Dictionary, q: int, volley: Volley) -> int:
	var u := state.units
	var r := state.rules
	var dtype := r.wp_type[w]
	var area := r.md_aoe[m] > 0
	var dmg := -1
	var reach := {}
	var cands: Array = []  # [priority key, unit id, distance, row]
	var skipped := PackedInt64Array()
	for t in targets:
		if u.hp[t] <= 0:
			continue
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
		if not _in_range(r, w, d, u.x[urow], u.y[urow], u.x[t], u.y[t]):
			continue
		if dmg < 0:
			dmg = hit_damage(state, urow, m)
			if area:
				reach = _reach(state, volley, targets, r.md_aoe[m])
		var key := 0
		if area:
			var score := _area_score(state, reach[t], dmg, dtype, pending, _ex(volley))
			if score <= 0:
				skipped.append(t)
				continue
			key = -score
		else:
			var rem := u.hp[t] - int(pending.get(t, 0))
			var e := _expected(state, t, dmg, dtype) if rem > 0 else 0
			if e <= 0:
				skipped.append(t)
				continue
			# Finishing hits first (by overshoot), then by what is left.
			key = (e - rem) if e >= rem else (1 << 50) + rem
		if CombatSystem.shot_gate(state, urow, t, w, m, d) != CombatSystem.GATE_OK:
			continue
		cands.append([key, u.id_at(t), d, t])
	var n := cands.size()
	if n == 0:
		return -1 if skipped.is_empty() else nearest(state, urow, skipped, w, m, pending)
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var kf := Fixed.ONE + (Fixed.ONE - q) * (n - 1)
	var k := kf / Fixed.ONE
	var frac := kf % Fixed.ONE
	if frac > 0:
		var acc := u.acc_focus[urow] + frac
		if acc >= Fixed.ONE:
			k += 1
			acc -= Fixed.ONE
		if volley != null:
			var col: PackedInt64Array = u.take_column(&"acc_focus")
			col[urow] = acc
			u.put_column(&"acc_focus", col)
	k = mini(k, n)
	var best := 0
	for i in range(1, k):
		if cands[i][2] < cands[best][2]:
			best = i
	return cands[best][3]


## The range half of CombatSystem.shot_gate (no line of sight): the
## shooter at (ax, ay), the target at (bx, by) (height, 05 R7.2).
static func _in_range(r: BattleRules, w: int, d: int, ax: int, ay: int, bx: int, by: int) -> bool:
	return d <= r.reach(w, ax, ay, bx, by) and d >= r.wp_min_range[w]


## Area modes: the victim whose radius holds the most units the hit would
## finish, then the most useful damage, then the lowest unit ID; -1 if no
## victim in reach does useful damage. The splash set is the one
## CombatSystem._fire_squad queues: every living target within the radius of
## the victim, the victim included.
static func _best_area(state: BattleState, cands: PackedInt64Array, w: int, dmg: int, pending: Dictionary, reach: Dictionary, ex: Dictionary) -> int:
	var u := state.units
	var dtype := state.rules.wp_type[w]
	var best := -1
	var best_score := 0
	var best_id := 0
	for v in cands:
		var score := _area_score(state, reach[v], dmg, dtype, pending, ex)
		if score <= 0 or (best >= 0 and score < best_score):
			continue
		# The unit ID only matters on a tie with the best so far (lowest wins).
		var id := u.id_at(v)
		if best >= 0 and score == best_score and id >= best_id:
			continue
		best = v
		best_score = score
		best_id = id
	return best


## The targets a shot from urow with weapon w in mode m can take (see
## _best_area): the living ones in range whose shot gate is open, in target
## order. The gate is pure, so the set is fixed for the plan's passes. The
## gate already holds the range tests (reach, then minimum range), so it
## alone decides; it is the same set as the range half plus the gate.
static func _area_cands(state: BattleState, urow: int, targets: PackedInt64Array, w: int, m: int) -> PackedInt64Array:
	var u := state.units
	var out := PackedInt64Array()
	var sx := u.x[urow]
	var sy := u.y[urow]
	for v in targets:
		if u.hp[v] <= 0:
			continue
		var d := Fixed.distance(sx, sy, u.x[v], u.y[v])
		if CombatSystem.shot_gate(state, urow, v, w, m, d) != CombatSystem.GATE_OK:
			continue
		out.append(v)
	return out


## (kills << _KILL_SHIFT) + useful damage of one hit on victim v: kills are
## the units in the radius the hit finishes, useful damage its expected
## damage on each uncovered unit, up to that unit's remaining HP.
static func _area_score(state: BattleState, splash: PackedInt64Array, dmg: int, dtype: int, pending: Dictionary, ex: Dictionary) -> int:
	var u := state.units
	var sum := 0
	for o in splash:
		var rem := u.hp[o] - int(pending.get(o, 0))
		if rem > 0:
			sum += _area_part(_expected_memo(state, ex, o, dmg, dtype), rem)
	return sum


## Whether _area_score is above 0: some unit in the splash is uncovered and
## the hit does damage to it. Stops at the first.
static func _area_useful(state: BattleState, splash: PackedInt64Array, dmg: int, dtype: int, pending: Dictionary, ex: Dictionary) -> bool:
	for o in splash:
		if state.units.hp[o] > int(pending.get(o, 0)) and _expected_memo(state, ex, o, dmg, dtype) > 0:
			return true
	return false


## One unit's part of an area score: a hit of expected damage e on a unit
## with rem HP left uncovered.
static func _area_part(e: int, rem: int) -> int:
	if rem <= 0:
		return 0
	return (1 << _KILL_SHIFT) + rem if e >= rem else e


## The best victim among cands by the plan's running scores: _best_area's
## choice (highest score above 0, then lowest unit ID).
static func _best_scored(u: BattleUnits, cands: PackedInt64Array, score: PackedInt64Array) -> int:
	var best := -1
	var best_score := 0
	for v in cands:
		var sc := score[v]
		if sc > best_score or (best >= 0 and sc == best_score and u.id_at(v) < u.id_at(best)):
			best = v
			best_score = sc
	return best


## Adds (sign 1) or removes (sign -1) a hit of `by` on `victim` in `planned`
## and brings every score table up to date.
static func _splash(hp: PackedInt64Array, by: AreaScores, victim: int, sign: int, planned: PackedInt64Array, tables: Array[AreaScores]) -> void:
	var splash: PackedInt64Array = by.near[victim]
	var hit := by.hit
	for o in splash:
		planned[o] += sign * hit[o]
	for t in tables:
		t.update(hp, planned, splash)


## Each living target's splash set for one radius (see Volley.near), built
## once per volley and radius; without a volley, built for the call.
static func _reach(state: BattleState, volley: Volley, targets: PackedInt64Array, radius: int) -> Dictionary:
	if volley != null and volley.near.has(radius):
		return volley.near[radius]
	var u := state.units
	# Each set is [v, then the other living targets in target order]. Within is
	# symmetric, so each pair is tested once (i < j) and appended to both sets:
	# a set's lower-index neighbours come first, then its higher ones, the same
	# order as scanning targets for every v.
	var alive := PackedInt64Array()
	for v in targets:
		if u.hp[v] > 0:
			alive.append(v)
	var sets: Array = []
	for i in alive.size():
		sets.append(PackedInt64Array([alive[i]]))
	for i in alive.size():
		var v := alive[i]
		for j in range(i + 1, alive.size()):
			var o := alive[j]
			if _within(u.x[o] - u.x[v], u.y[o] - u.y[v], radius):
				var sv: PackedInt64Array = sets[i]
				sv.append(o)
				sets[i] = sv
				var so: PackedInt64Array = sets[j]
				so.append(v)
				sets[j] = so
	var out := {}
	for i in alive.size():
		out[alive[i]] = sets[i]
	if volley != null:
		volley.near[radius] = out
	return out


## The area plan (see the file header): the squad's ready area-mode shooters
## (the readiness test CombatSystem._fire_squad makes), greedy, then
## coordinate descent on (kills, useful damage). Only for two or more such
## shooters: a lone shooter's greedy pick is already its best.
static func _plan_area(state: BattleState, row: int, targets: PackedInt64Array, volley: Volley) -> void:
	var u := state.units
	var r := state.rules
	var shooters := PackedInt64Array()
	var ws := PackedInt64Array()
	var ms := PackedInt64Array()
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] <= 0 or u.weapon[urow] < 0 or u.reload[urow] > 0 or u.cooldown[urow] > 0:
			continue
		if not _has_area(r, u.weapon[urow]):
			continue
		var m := CombatSystem.fire_mode(state, urow, CombatSystem.fires_moving(state, urow))
		if m < 0 or r.md_aoe[m] <= 0:
			continue
		shooters.append(urow)
		ws.append(u.weapon[urow])
		ms.append(m)
	var n := shooters.size()
	if n < 2:
		return
	var hp := u.hp
	var planned := PackedInt64Array()
	planned.resize(hp.size())
	var choice := PackedInt64Array()
	var cands: Array[PackedInt64Array] = []
	# One score table per kind of hit; a mortar team shares one.
	var tables: Array[AreaScores] = []
	var kinds := {}
	var by: Array[AreaScores] = []
	for i in n:
		var dmg := hit_damage(state, shooters[i], ms[i])
		var kind := [dmg, r.wp_type[ws[i]], r.md_aoe[ms[i]]]
		if not kinds.has(kind):
			var reach := _reach(state, volley, targets, r.md_aoe[ms[i]])
			kinds[kind] = AreaScores.new(state, reach, dmg, r.wp_type[ws[i]], planned, volley.ex)
			tables.append(kinds[kind])
		by.append(kinds[kind])
		cands.append(_area_cands(state, shooters[i], targets, ws[i], ms[i]))
		choice.append(_best_scored(u, cands[i], by[i].score))
		if choice[i] >= 0:
			_splash(hp, by[i], choice[i], 1, planned, tables)
	for p in PLAN_PASSES:
		var changed := false
		for i in n:
			if choice[i] < 0:
				continue
			# The last shooter picked with every other shot planned, so its
			# pick still stands unless one of them has moved.
			if p == 0 and i == n - 1 and not changed:
				break
			_splash(hp, by[i], choice[i], -1, planned, tables)
			var alt := _best_scored(u, cands[i], by[i].score)
			if alt >= 0 and by[i].score[alt] > by[i].score[choice[i]]:
				choice[i] = alt
				changed = true
			_splash(hp, by[i], choice[i], 1, planned, tables)
		if not changed:
			break
	for i in n:
		if choice[i] >= 0:
			volley.plan[shooters[i]] = choice[i]


## True when one of weapon w's fire modes has an area (a cheap test before
## the unit's fire mode is resolved).
static func _has_area(r: BattleRules, w: int) -> bool:
	for m in range(r.wp_mode_start[w], r.wp_mode_start[w] + r.wp_mode_count[w]):
		if r.md_aoe[m] > 0:
			return true
	return false


## The expected damage of one hit on t, through the volley's memo `ex` (key:
## damage, type and unit row, packed as DamagePipeline.preview packs them).
static func _expected_memo(state: BattleState, ex: Dictionary, t: int, dmg: int, dtype: int) -> int:
	var key := (dmg << 24) | (dtype << 16) | t
	var e: Variant = ex.get(key)
	if e == null:
		e = _expected(state, t, dmg, dtype)
		ex[key] = e
	return e


## The volley's memo, or a throwaway one for a call outside a volley.
static func _ex(volley: Volley) -> Dictionary:
	return volley.ex if volley != null else {}


## Whether (x, y) is within r (r >= 0) of the origin, without the root:
## Fixed.length is isqrt_round(x*x + y*y), which is <= r exactly when the
## squared sum is <= r*r + r.
static func _within(x: int, y: int, r: int) -> bool:
	return x * x + y * y <= r * r + r


## Expected effective damage of one hit on unit row t (DamagePipeline.preview,
## which memoises unmodified units in the rules).
static func _expected(state: BattleState, t: int, dmg: int, dtype: int) -> int:
	return DamagePipeline.preview(state, t, dmg, dtype)
