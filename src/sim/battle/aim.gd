class_name Aim
extends RefCounted
## Where a unit's weapon points, as state that moves (GDD 02 §2.16, sw-ln92.6).
##
## All angles are measured from the omniscient aim, the direction that hits
## (`lead`):
## - The speculative aim is where the unit believes the target is and will be,
##   and so where it wants its shots (`belief`). It follows from the squad's
##   Instinct and Prowess and the target alone: while those stand still, so
##   does it.
## - The effective aim, `aim_e`, is how far off true a shot really goes.
## - `aim_b` is where its last correction brought the weapon to rest. The unit
##   judges its shot by the gap between the two: how far it has been knocked
##   off since. Lobbed fire has the same pair along the line (aim_r, aim_rb),
##   as a share of the distance.
##
## - Growth (AimSystem, and each shot): recoil, metres walked, the body turning
##   under a limited arc, and the target changing course, which moves the true
##   direction at once and the unit's only after it reacts.
## - Corrections come at a steady pace. An accumulator of `truth` says which
##   head toward true; the others go back to where the unit misreads the target
##   to be, and that stays put for as long as it has that target. `close` says
##   how much of the way one covers; where it ends is off by the weapon's own
##   spread, which the unit doesn't see.
## - A new target resets it all, or carries over (fire.aim.on_new_target).
##
## No dice (R2Q6): every spread is the unit's next point of
## ProjectileSystem.PATTERN.

enum { OFF, SETTLE, FIRE, LOST, SWING, CHARGE }
const PHASES: PackedStringArray = ["off", "settling", "firing", "lost", "swinging", "charging"]

## The least a misread is off by, in thousandths of its size: a unit that
## misreads a target does so by something.
const MISREAD_LEAST := 500
const PROFICIENCY: StringName = &"unit.proficiency_pct"


## The omniscient aim at unit `t`: where a shot of `step` metres a tick from
## (sx, sy) meets it. The longer the flight, the more it goes by the target's
## usual course rather than the one of the moment: what zigzags is not led to
## where this leg would take it.
static func lead(state: BattleState, sx: int, sy: int, t: int, step: int) -> Array:
	var u := state.units
	if step <= 0:
		return [u.x[t], u.y[t]]
	var v := course(state, t, Fixed.div(Fixed.distance(sx, sy, u.x[t], u.y[t]), step))
	return ProjectileSystem.lead_by(state, sx, sy, u.x[t], u.y[t], v[0], v[1], step)


## Unit `t`'s movement a tick as a shot that flies `flight` ticks (fixed) leads it.
static func course(state: BattleState, t: int, flight: int) -> PackedInt64Array:
	var u := state.units
	if state.rules.offsets != null:
		return PackedInt64Array([u.aim_vx[t], u.aim_vy[t]])  # simple aim: as it moves now
	var usual := Fixed.ONE - now_share(state.rules.aim, flight)
	return PackedInt64Array([u.aim_vx[t] + Fixed.mul(u.aim_ux[t] - u.aim_vx[t], usual), u.aim_vy[t] + Fixed.mul(u.aim_uy[t] - u.aim_vy[t], usual)])


## How much of it is the course of the moment (fixed).
static func now_share(a: AimRules, flight: int) -> int:
	return Fixed.div(a.trust_ticks * Fixed.ONE, a.trust_ticks * Fixed.ONE + flight)


## The pools of squad `row` as skills (AimRules).
static func skills(state: BattleState, row: int) -> PackedInt64Array:
	var i := level(state, row, BattleSquads.INSTINCT)
	var p := level(state, row, BattleSquads.PROWESS)
	var s := level(state, row, BattleSquads.STAMINA)
	var key := i << 16 | p << 8 | s
	var memo := state.rules.aim_memo
	if not memo.has(key):
		memo[key] = state.rules.aim.skills_at(i, p, s)
	return memo[key]


## How much of a pool the squad has, by the ruleset's ordinary pool: 0 none,
## 100 an ordinary squad's Neutral, 200 an ordinary pool full, and no more above
## that. It counts points, not the share of the squad's own pool: a squad at 80
## of 160 aims better than one at 52 of 100, though both stand at Neutral.
static func level(state: BattleState, row: int, pool: int) -> int:
	var v := Pools.value(state, row, pool)
	var n := state.rules.aim.pool_neutral[pool]
	if v <= n:
		return Fixed.round_div(v * 100, n)
	return mini(100 + Fixed.round_div((v - n) * 100, state.rules.aim.pool_full[pool] - n), 200)


## What holds the weapon of unit `urow` (AimRules.SUPPORT bits): its own and its
## user's; bracing counts once the unit has stood long enough.
static func support(state: BattleState, urow: int) -> int:
	var u := state.units
	var a := state.rules.aim
	var bits := a.wp_support[u.weapon[urow]] | a.ut_support[u.tmpl[urow]]
	return bits & ~AimRules.BRACED if u.aim_still[urow] < a.still_ticks else bits


## The most a unit of template `ui` can be off by with weapon `w`.
static func cap(a: AimRules, ui: int, w: int) -> int:
	return mini(a.wp_cap[w] * a.ut_cap[ui] / 100, a.cap)


## The kick of one shot of mode `m`: one sigma of the pattern.
static func recoil(state: BattleState, urow: int, m: int, sk: PackedInt64Array) -> int:
	var u := state.units
	var a := state.rules.aim
	var k := a.wp_recoil[u.weapon[urow]] * a.md_recoil_pct[m] * a.ut_recoil[u.tmpl[urow]] / 10000
	return k * a.support[support(state, urow) * AimRules.S_COUNT + AimRules.S_RECOIL] / 1000 * sk[AimRules.FATIGUE] / 1000


## Where a correction ends for mode `m`, one sigma: the mode's own spread, by
## the squad's Prowess and the unit's proficiency.
static func settled(state: BattleState, urow: int, m: int, sk: PackedInt64Array) -> int:
	var r := state.rules
	var prof := Fixed.from_int(r.ut_proficiency[state.units.tmpl[urow]])
	if Stats.unit_has_mods(state, urow, PROFICIENCY):
		prof = Stats.unit(state, urow, PROFICIENCY, prof)
	return Fixed.mul_ratio(r.md_spread[m] * sk[AimRules.SETTLED] / 1000, 100 * Fixed.ONE, maxi(prof, Fixed.ONE))


## Where unit `urow` misreads unit `t` to be, from true: [angle, share of the
## distance]. Its place and, by the time the shot takes, its heading.
static func misread(state: BattleState, urow: int, t: int, m: int, sk: PackedInt64Array) -> Vector2i:
	var r := state.rules
	if r.offsets != null:
		return AimOffsets.speculative(state, urow, t)
	var u := state.units
	var i := posmod(u.aim_read[urow], ProjectileSystem.PATTERN.size() / 2) * 2
	var px := off(ProjectileSystem.PATTERN[i])
	var py := off(ProjectileSystem.PATTERN[i + 1])
	var own := r.aim.ut_misread[u.tmpl[urow]]
	var b := sk[AimRules.MISREAD] * py / 1000
	var step := Fixed.round_div(r.md_speed[m], r.tps)
	if step > 0 and (u.aim_vx[t] != 0 or u.aim_vy[t] != 0 or u.aim_ux[t] != 0 or u.aim_uy[t] != 0):
		# Metres the target crosses while the shot flies, as an angle: the
		# distance cancels out.
		var dx := u.x[t] - u.x[urow]
		var dy := u.y[t] - u.y[urow]
		var d := maxi(Fixed.length(dx, dy), 1)
		var v := course(state, t, Fixed.div(d, step))
		var across := Fixed.div(Fixed.mul(dx, v[1]) - Fixed.mul(dy, v[0]), d)
		b += Fixed.div(across, step) * sk[AimRules.MISLEAD] / 1000 * px / 1000
	var along := Fixed.ONE * sk[AimRules.MISRANGE] / 1000 * px / 1000 if r.md_lobbed[m] == 1 else 0
	return Vector2i(b * own / 100, along * own / 100)


## Pattern value `p` as a misread: never nothing.
static func off(p: int) -> int:
	return clampi(p, -2000, 2000) + (MISREAD_LEAST if p >= 0 else -MISREAD_LEAST)


## How far off unit `urow` thinks its shot at `d` metres lands (fixed m).
static func seen_miss(u: BattleUnits, urow: int, d: int) -> int:
	return Fixed.mul(maxi(absi(u.aim_e[urow] - u.aim_b[urow]), absi(u.aim_r[urow] - u.aim_rb[urow])), d)


## How far off it accepts when it begins to fire at unit `t` with mode `m`.
static func steady(state: BattleState, urow: int, t: int, m: int, sk: PackedInt64Array) -> int:
	var r := state.rules
	var half := r.ut_hit[state.units.tmpl[t]] / 2 + r.md_aoe[m]
	return half * sk[AimRules.STEADY] / 1000 * r.aim.md_steady_pct[m] * r.aim.ut_steady[state.units.tmpl[urow]] / 10000


## The fire mode unit `urow` gets most from at `d` metres on a target that is
## `half` wide from its middle: damage a second by how much of its spread the
## target covers, from the values its aim moves by. -1: none for that motion.
static func best_mode(state: BattleState, urow: int, is_moving: bool, d: int, half: int, sk: PackedInt64Array) -> int:
	var r := state.rules
	var w := state.units.weapon[urow]
	var first := r.pick_mode(w, is_moving)
	if first < 0 or r.wp_mode_count[w] == 1:
		return first
	var best := first
	var best_v := -1
	for m in range(r.wp_mode_start[w], r.wp_mode_start[w] + r.wp_mode_count[w]):
		if r.md_moving[m] != r.md_moving[first]:
			continue
		var every := maxi(r.md_cooldown[m] + r.aim.md_charge[m], 1)
		var off_by := Fixed.mul(wide(state, urow, m, sk), d)
		var share := Fixed.ONE if off_by <= half else Fixed.div(half, off_by)
		var v := Fixed.mul(r.md_damage[m] * r.md_shots[m] / every, share)
		if v > best_v:
			best_v = v
			best = m
	return best


## How wide the shots of mode `m` go in the long run, one sigma: where
## corrections end, the kicks that pile up before they are taken out, and scatter.
static func wide(state: BattleState, urow: int, m: int, sk: PackedInt64Array) -> int:
	if state.rules.offsets != null:
		return AimOffsets.wide(state, urow, m)
	var a := state.rules.aim
	var per := Fixed.from_int(state.rules.md_shots[m]) / maxi(state.rules.md_cooldown[m] + a.md_charge[m], 1)
	var out := maxi(a.corrections * sk[AimRules.CLOSE] / 1000, 1)
	return settled(state, urow, m, sk) + Fixed.mul(recoil(state, urow, m, sk), Fixed.fsqrt(Fixed.div(per, out))) + a.md_scatter[m]


## The speculative aim of unit `urow` at unit `t`, from true: [angle, share of
## the distance]. What its corrections head for when they don't find true.
static func belief(state: BattleState, urow: int, t: int) -> Vector2i:
	if state.rules.offsets != null:
		return AimOffsets.speculative(state, urow, t)
	var u := state.units
	var most := cap(state.rules.aim, u.tmpl[urow], u.weapon[urow])
	var at := misread(state, urow, t, u.aim_mode[urow], skills(state, state.squads.row_of(u.squad[urow])))
	return Vector2i(clampi(at.x, -most, most), clampi(at.y, -most, most))


## The three aims of unit `urow` at its target, for whoever shows them: {phase,
## true (binary angle), e, r (effective), b, rb (speculative; null once its
## target is gone), distance, x, y (the muzzle),
## shot (how far off true it fired on the last tick, null: it did not)}; {} when it aims at nothing.
static func view(state: BattleState, urow: int) -> Dictionary:
	var u := state.units
	var r := state.rules
	if r.aim == null or u.hp[urow] <= 0 or u.weapon[urow] < 0 or u.aim_state[urow] == OFF:
		return {}
	var t := u.row_of(u.aim_t[urow])
	var ax := u.aim_x[urow]
	var ay := u.aim_y[urow]
	var want: Variant = null
	if t >= 0:
		want = belief(state, urow, t)
		var at := lead(state, u.x[urow], u.y[urow], t, Fixed.round_div(r.md_speed[u.aim_mode[urow]], r.tps))
		ax = at[0]
		ay = at[1]
	var off := Vector2i(u.aim_e[urow], u.aim_r[urow])
	if r.offsets != null:
		off = AimOffsets.total(state, urow, t)
	var from := Muzzle.point(state, urow, u.weapon[urow], ax, ay)
	return {"phase": u.aim_state[urow], "true": Fixed.atan2(ay - from[1], ax - from[0]), "e": off.x, "b": null if want == null else want.x,
		"r": off.y, "rb": null if want == null else want.y, "distance": Fixed.distance(from[0], from[1], ax, ay), "x": from[0], "y": from[1],
		"shot": u.aim_shot[urow] if BattleActivity.fired_last_tick(u.fired_tick[urow], state.tick) else null}


## Why the unit's aim keeps it from firing, as AimFire left it
## (BattleActivity.Hold).
static func hold(state: BattleState, urow: int) -> int:
	var in_lane := FireLanes.hold(state, urow)
	if in_lane != BattleActivity.Hold.NONE:
		return in_lane
	return phase_hold(state, urow)


## The same for its aim alone, whoever stands in its lane.
static func phase_hold(state: BattleState, urow: int) -> int:
	match state.units.aim_state[urow] if state.rules.aim != null else OFF:
		SETTLE:
			return BattleActivity.Hold.SETTLING
		SWING:
			return BattleActivity.Hold.SWINGING
		CHARGE:
			return BattleActivity.Hold.CHARGING
		LOST:
			return BattleActivity.Hold.KILL_UNSEEN
	return BattleActivity.Hold.NONE


static func put(u: BattleUnits, column: StringName, row: int, v: int) -> void:
	var c: PackedInt64Array = u.take_column(column)
	c[row] = v
	u.put_column(column, c)
