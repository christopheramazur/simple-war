class_name CreatureUtility
extends RefCounted
## The integer utility scorer for creature arena decisions (docs/design/arena/03
## section 2.4, build step 2; sw-l1su.4). Pure: a function of its arguments,
## with no state and no floats. Considerations, weights, gates and trait
## multipliers are permille (0 to 1000). A raw score is in milli-points:
## sum over i of W_i x C_i, which is the design's (W_i / 1000) x C_i in
## points kept exact (the worked example's 588.3 is 588300).
##
## Ties go to the earliest candidate. The caller lists candidates in the fixed
## order of section 2.4 step 1 (hold first), so the same inputs give the same
## choice on every machine. Rounding is half up, and `div_round` is the only
## division.

const PERMILLE := 1000
## The last choice's bonus (step 7), in permille of its score.
const STICK_PERMILLE := 100
## A trait's strength is a percentage, 0 to 150.
const STRENGTH_PERCENT := 100


## n / d rounded half up, d > 0. Works for negative n: -1.5 rounds to -1.
static func div_round(n: int, d: int) -> int:
	assert(d > 0, "CreatureUtility.div_round: d must be positive")
	return _floor_div(2 * n + d, 2 * d)


static func _floor_div(a: int, b: int) -> int:
	return (a - posmod(a, b)) / b


## The trait multiplier scaled by strength (step 3):
## trait' = 1000 + (trait - 1000) x strength / 100. No trait is 1000.
static func trait_multiplier(trait_mult: int, strength: int) -> int:
	return PERMILLE + div_round((trait_mult - PERMILLE) * strength, STRENGTH_PERCENT)


## The effective weight W (step 3): temperament x trait' x gate / 1000 x 1000,
## each product divided by 1000 and rounded half up. No trait is trait_mult
## 1000 with strength 0; no gate is 1000.
static func weight(temperament: int, trait_mult: int, strength: int, gate: int) -> int:
	var t := div_round(temperament * trait_multiplier(trait_mult, strength), PERMILLE)
	return div_round(t * gate, PERMILLE)


## A gate value (permille) from a piecewise-linear curve over an integer
## condition. points is [[x, y], ...] with ascending x, flat beyond both ends,
## and interpolation rounds half up. The integer form of SimCriteria.curve.
static func curve(points: Array, x: int) -> int:
	if x <= int(points[0][0]):
		return int(points[0][1])
	for i in range(1, points.size()):
		var x0 := int(points[i - 1][0])
		var x1 := int(points[i][0])
		if x <= x1:
			var y0 := int(points[i - 1][1])
			if x1 == x0:
				return y0
			return y0 + div_round((int(points[i][1]) - y0) * (x - x0), x1 - x0)
	return int(points[points.size() - 1][1])


## The raw score in milli-points (step 4): sum of W_i x C_i. considerations
## and weights are parallel arrays of permille values.
static func raw(considerations: Array, weights: Array) -> int:
	assert(considerations.size() == weights.size(), "CreatureUtility.raw: one weight per consideration")
	var total := 0
	for i in considerations.size():
		total += int(weights[i]) * int(considerations[i])
	return total


## The distance factor (step 5): score x 1000 / (1000 + 3 x d / reach), with
## d and reach in the same fixed units (`UtilityBattle._gain`'s rule).
static func distance_scaled(score: int, distance: int, reach: int) -> int:
	assert(reach > 0 and distance >= 0, "CreatureUtility.distance_scaled: reach > 0, distance >= 0")
	return div_round(score * PERMILLE * reach, PERMILLE * reach + 3 * distance)


## Stickiness (step 7): the last choice's score gains 10%, so a near tie does
## not flip from turn to turn. The bonus grows the magnitude of the score, so
## it always helps the candidate, whatever its sign.
static func sticky(score: int) -> int:
	return score + div_round(absi(score) * STICK_PERMILLE, PERMILLE)


## Integer fuzz (section 2.9 rule 4): score + next_below(2F + 1) - F, with F
## (the spread, in milli-points) from the seeded rng. A spread of 0 changes
## nothing and draws nothing.
static func fuzzed(score: int, spread: int, rng: SimRng) -> int:
	if spread <= 0:
		return score
	return score + rng.next_below(2 * spread + 1) - spread


## The index of the best score. A later score replaces the best only when it
## is strictly better, so the earliest of equal scores wins. -1 for no scores.
static func best(scores: Array) -> int:
	var at := -1
	for i in scores.size():
		if at < 0 or int(scores[i]) > int(scores[at]):
			at = i
	return at
