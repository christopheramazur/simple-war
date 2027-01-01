class_name LaneRules
extends RefCounted
## The numbers of lane discipline (ruleset fire.lane_discipline, GDD 02 §2.16;
## sw-ln92.7), compiled from the ruleset's `fire.lanes`. Read-only once built.
## As in AimRules, a number that depends on a pool is a triple: its value with
## the pool empty, at an ordinary squad's Neutral, and full.

## Skills, in the order of SKILLS: shares in permille, lengths fixed metres,
## times in thousandths of a tick.
enum { CARE, AHEAD, PAST, ACT, THROUGH, RECALL, SENSE, SKILL_COUNT }
const SKILLS: Array = [
	["care_pct", AimRules.Pool.PROWESS, "pct"],
	["ahead_s", AimRules.Pool.INSTINCT, "s"],
	["past_m", AimRules.Pool.BOTH, "m"],
	["act_s", AimRules.Pool.BOTH, "s"],
	["through_s", AimRules.Pool.BOTH, "s"],
	["recall_s", AimRules.Pool.BOTH, "s"],
	["sense_m", AimRules.Pool.BOTH, "m"],
]

var table: PackedInt64Array = PackedInt64Array()
## What acting takes while the unit walks, percent.
var moving_act_pct: int = 100
## Ticks between two looks at a lane that was blocked, and between two looks
## for friends out of sight.
var recheck_ticks: int = 1
var look_ticks: int = 1
## Ticks until it looks for a way out again after it found none.
var search_ticks: int = 1
## How many of the nearest other targets it considers.
var targets: int = 1
## How far one side-step goes (fixed m).
var step: int = 0
## Per weapon, percent of the ordinary time to act.
var wp_act: PackedInt64Array = PackedInt64Array()


static func compile(r: BattleRules, fire: Dictionary) -> LaneRules:
	var l := LaneRules.new()
	if r.aim == null or not r.friendly_fire:
		r.errors.append("ruleset: fire.lane_discipline needs fire.friendly_fire and fire.aim_model persistent")
	var v: Dictionary = fire.get("lanes", {})
	for s: Array in SKILLS:
		var ends: Variant = v.get(s[0])
		if not ends is Array or (ends as Array).size() != 3:
			r.errors.append("ruleset: fire.lanes.%s needs three values: pool empty, at Neutral, full" % s[0])
			ends = [0, 0, 0]
		for end: Variant in ends:
			var x := DataSchema.to_fixed(end)
			match s[2]:
				"pct":
					l.table.append(Fixed.round_div(x * 10, Fixed.ONE))
				"s":
					l.table.append(Fixed.round_div(x * 1000 * r.tps, Fixed.ONE))
				"m":
					l.table.append(x)
	for k: String in ["moving_act_pct", "recheck_s", "search_s", "look_s", "step_m", "targets"]:
		if not v.has(k):
			r.errors.append("ruleset: fire.lane_discipline needs fire.lanes.%s" % k)
	l.moving_act_pct = int(v.get("moving_act_pct", 100))
	l.recheck_ticks = maxi(Timing.ticks(v.get("recheck_s", 0), r.tps, "ruleset fire.lanes.recheck_s", r.errors), 1)
	l.search_ticks = maxi(Timing.ticks(v.get("search_s", 0), r.tps, "ruleset fire.lanes.search_s", r.errors), 1)
	l.look_ticks = maxi(Timing.ticks(v.get("look_s", 0), r.tps, "ruleset fire.lanes.look_s", r.errors), 1)
	l.targets = int(v.get("targets", 1))
	l.step = DataSchema.to_fixed(v.get("step_m", 0))
	return l


func add_weapon(v: Dictionary) -> void:
	wp_act.append(int((v.get("handling", {}) as Dictionary).get("lane_act_pct", 100)))


## The lane skills of squad `row` as its pools stand.
func skills(state: BattleState, row: int) -> PackedInt64Array:
	var i := Aim.level(state, row, BattleSquads.INSTINCT)
	var p := Aim.level(state, row, BattleSquads.PROWESS)
	var key := i << 8 | p
	var memo := state.rules.lane_memo
	if not memo.has(key):
		var out := PackedInt64Array()
		for k in SKILL_COUNT:
			var at := (i + p) / 2
			if SKILLS[k][1] != AimRules.Pool.BOTH:
				at = i if SKILLS[k][1] == AimRules.Pool.INSTINCT else p
			out.append(AimRules.between(table, k, at))
		memo[key] = out
	return memo[key]
