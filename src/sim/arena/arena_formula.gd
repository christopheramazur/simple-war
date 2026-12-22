class_name ArenaFormula
extends RefCounted
## Creature Arena damage formula (arena 02 §2.8, build step 1 and step 3;
## sw-l1su.16). Pure integers and fixed-point, no state, no draws.
##
## Owner decision (2026-12-01): there is no damage spread and no random draw.
## A move's damage comes from the creature's stats and from how it is doing
## at that moment (stages, statuses, pools), which reach this formula as the
## attack and defence values passed in. The spread factor is therefore fixed
## at 1000 and is not a parameter here.
##
## Permille throughout (1000 = 1.0). Intermediate products stay in Q16 and each
## multiplier is applied with one rounding step, so every worked example in
## §2.8 is exact to the half point.

const NEUTRAL: int = 1000
const SAME_ELEMENT: int = 1250
const CRIT: int = 1500
## Every sixteenth landed hit is a crit (R-D3).
const CRIT_EVERY: int = 16
## Accuracy accumulator threshold (R-A1): a move lands at 1.0.
const ACC_THRESHOLD: int = Fixed.ONE


## Damage of one hit, in whole hit points (rounded half up), for a move of
## `power` against a defender whose effective defence is `defence` (the crit
## rule's base is handled by crit_defence). `type_pm` is the element multiplier,
## `same_pm` the same-element bonus (NEUTRAL or SAME_ELEMENT) and `crit_pm` the
## crit multiplier (NEUTRAL or CRIT). A zero type multiplier is immunity: 0.
## A hit that would round to nothing against a weak type still does 1.
static func damage(power: int, attack: int, defence: int, type_pm: int, same_pm: int, crit_pm: int) -> int:
	if type_pm <= 0:
		return 0
	var d := maxi(defence, 1)
	# Q16 base: power * attack / defence, one rounding step.
	var base := Fixed.round_div(power * attack * Fixed.ONE, d)
	base = Fixed.round_div(base * type_pm, NEUTRAL)
	base = Fixed.round_div(base * same_pm, NEUTRAL)
	base = Fixed.round_div(base * crit_pm, NEUTRAL)
	var dmg := Fixed.round_div(base, Fixed.ONE)
	return maxi(dmg, 1)


## The defence a crit uses (R-D3): the base value, so a positive stage is
## ignored; a negative stage still applies (the lower of the two).
static func crit_defence(effective: int, base: int) -> int:
	return mini(effective, base)


## The accuracy accumulator after a move adds its accuracy (permille) and
## whether that lands the move. At the threshold the move hits and the
## threshold is taken away (R-A1). Returns [accumulator, landed].
static func accumulate(acc: int, accuracy_pm: int) -> Array:
	var next := acc + Fixed.mul_ratio(Fixed.ONE, accuracy_pm, NEUTRAL)
	if next >= ACC_THRESHOLD:
		return [next - ACC_THRESHOLD, true]
	return [next, false]


## Whether the n-th landed hit (1-based) is a crit.
static func is_crit(landed_hits: int) -> bool:
	return landed_hits > 0 and landed_hits % CRIT_EVERY == 0


## The element multiplier and same-element bonus for an attack of `element`
## on a defender of `defender_element`. An empty or unknown pair is neutral.
## `chart` is ArenaFormula.compile_chart's output.
static func type_multiplier(chart: Dictionary, element: String, defender_element: String) -> int:
	if element.is_empty() or defender_element.is_empty():
		return NEUTRAL
	var row: Dictionary = chart.get(element, {})
	return int(row.get(defender_element, NEUTRAL))


static func same_element_multiplier(element: String, creature_element: String) -> int:
	return SAME_ELEMENT if not element.is_empty() and element == creature_element else NEUTRAL


## The element chart as attacker -> defender -> permille. Chart rows in the
## package are percent of neutral (200 is a double, 50 a half, 0 immune), so
## each value is multiplied by 10 (overview: "the chart uses only the values
## 200, 50 and 0"). Pairs the chart does not name are neutral (absent).
static func compile_chart(table: TemplateTable) -> Dictionary:
	var out := {}
	for tid in table.ids():
		if table.is_abstract(tid) or table.kind_of(tid) != "element_chart":
			continue
		for row: Variant in table.values_of(tid).get("rows", []):
			if typeof(row) != TYPE_DICTIONARY:
				continue
			var by := {}
			var against: Dictionary = row.get("against", {})
			for defender: String in against:
				by[defender] = int(against[defender]) * 10
			out[str(row.get("attack", ""))] = by
	return out
