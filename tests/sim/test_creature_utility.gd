extends GutTest
## The integer creature utility scorer (CreatureUtility, docs/design/arena/03
## section 2.4, build step 2; sw-l1su.4). The golden numbers are the worked
## example in section 2.4: Cindermole (Bold) against Brinehorn. Raw scores are
## milli-points, so 588.3 points is 588300.

# Bold's temperament weights: damage_share, safety, wait, resource_left.
const BOLD := [900, 300, 500, 150]
const NEUTRAL := 1000
# Considerations in the example, in permille.
const SAFETY := 762
const RESOURCE_FULL := 1000  # stamina 100 with no cost
const RESOURCE_AFTER_BURST := 800  # Cinder Burst costs 20 of 100


func _weights() -> Array:
	var w := []
	for t: int in BOLD:
		w.append(CreatureUtility.weight(t, NEUTRAL, 0, NEUTRAL))
	return w


# --- the worked example (golden) --------------------------------------------

func test_bold_weights_are_the_temperament_with_no_trait_or_gate() -> void:
	assert_eq(_weights(), BOLD)


func test_turn_one_attack_and_hold_match_the_worked_example() -> void:
	# Ember Jet: damage_share 233 (3.5 / 15), safety 762, wait 0, full resource.
	var attack := CreatureUtility.raw([233, SAFETY, 0, RESOURCE_FULL], _weights())
	# Hold: no damage, safety 762, wait 400 (Cinder Burst's 6 on 15 HP), full resource.
	var hold := CreatureUtility.raw([0, SAFETY, 400, RESOURCE_FULL], _weights())
	assert_eq(attack, 588300, "588.3 points")
	assert_eq(hold, 578600, "578.6 points")
	assert_eq(CreatureUtility.best([hold, attack]), 1, "turn 1: the attack beats hold, by a small margin")


func test_turn_two_ability_attack_and_hold_match_the_worked_example() -> void:
	# Cinder Burst is ready: damage_share 400 (6 / 15), safety 762, wait 0, resource 800.
	var burst := CreatureUtility.raw([400, SAFETY, 0, RESOURCE_AFTER_BURST], _weights())
	var attack := CreatureUtility.raw([233, SAFETY, 0, RESOURCE_FULL], _weights())
	var hold := CreatureUtility.raw([0, SAFETY, 0, RESOURCE_FULL], _weights())
	assert_eq(burst, 708600, "708.6 points")
	assert_eq(attack, 588300, "588.3 points")
	assert_eq(hold, 378600, "378.6 points")
	assert_eq(CreatureUtility.best([attack, hold, burst]), 2, "turn 2: the ability wins")


func test_the_worked_example_is_exact_in_integers() -> void:
	# Each term is an exact product, so no rounding enters the table.
	assert_eq(900 * 233, 209700)
	assert_eq(300 * 762, 228600)
	assert_eq(150 * 800, 120000)


# --- stickiness and ties ----------------------------------------------------

func test_stickiness_keeps_the_last_choice_in_a_near_tie() -> void:
	# Hold (578.6) with a 10% bonus is 636.46, which beats the attack (588.3).
	var hold := CreatureUtility.raw([0, SAFETY, 400, RESOURCE_FULL], _weights())
	var attack := CreatureUtility.raw([233, SAFETY, 0, RESOURCE_FULL], _weights())
	assert_eq(CreatureUtility.sticky(hold), 636460)
	assert_eq(CreatureUtility.best([CreatureUtility.sticky(hold), attack]), 0)


func test_stickiness_does_not_hold_a_clearly_worse_choice() -> void:
	# A hold at 100 stays at 110; a 300 attack beats it.
	assert_eq(CreatureUtility.best([CreatureUtility.sticky(100), 300]), 1)


func test_stickiness_grows_a_negative_score_towards_zero() -> void:
	assert_eq(CreatureUtility.sticky(-1000), -900)


func test_ties_go_to_the_earliest_candidate() -> void:
	assert_eq(CreatureUtility.best([5, 5, 3]), 0, "the first of equal best scores")
	assert_eq(CreatureUtility.best([3, 5, 5]), 1)
	assert_eq(CreatureUtility.best([7, 7, 7]), 0)


func test_best_of_nothing_is_minus_one() -> void:
	assert_eq(CreatureUtility.best([]), -1)


# --- weights, trait and gates -----------------------------------------------

func test_trait_multiplier_scales_with_strength() -> void:
	assert_eq(CreatureUtility.trait_multiplier(1500, 100), 1500, "full strength")
	assert_eq(CreatureUtility.trait_multiplier(1500, 50), 1250, "half strength")
	assert_eq(CreatureUtility.trait_multiplier(1500, 0), 1000, "no strength is no trait")
	assert_eq(CreatureUtility.trait_multiplier(1500, 150), 1750, "150% strength")


func test_trait_multiplier_rounds_half_up() -> void:
	# 5 x 50 / 100 = 2.5, which rounds up to 3.
	assert_eq(CreatureUtility.trait_multiplier(1005, 50), 1003)
	# 1 x 1 / 100 = 0.01, which rounds to 0.
	assert_eq(CreatureUtility.trait_multiplier(1001, 1), 1000)


func test_weight_applies_temperament_trait_and_gate_in_order() -> void:
	# 900 x 1500 / 1000 = 1350; 1350 x 500 / 1000 = 675.
	assert_eq(CreatureUtility.weight(900, 1500, 100, 500), 675)
	# 333 x 500 / 1000 = 166.5, rounds up to 167.
	assert_eq(CreatureUtility.weight(333, NEUTRAL, 0, 500), 167)


func test_div_round_is_half_up_for_negative_numbers_too() -> void:
	assert_eq(CreatureUtility.div_round(5, 10), 1, "0.5 rounds up")
	assert_eq(CreatureUtility.div_round(4, 10), 0)
	assert_eq(CreatureUtility.div_round(-5, 10), 0, "-0.5 rounds up to 0")
	assert_eq(CreatureUtility.div_round(-15, 10), -1, "-1.5 rounds up to -1")


func test_curve_interpolates_and_stays_flat_beyond_the_ends() -> void:
	var pts := [[0, 1000], [500, 0]]
	assert_eq(CreatureUtility.curve(pts, -50), 1000)
	assert_eq(CreatureUtility.curve(pts, 100), 800)
	assert_eq(CreatureUtility.curve(pts, 250), 500)
	assert_eq(CreatureUtility.curve(pts, 900), 0)


func test_curve_rounds_half_up() -> void:
	# From 0 to 3 over [0, 2]: at x=1 the value is 1.5, which rounds to 2.
	assert_eq(CreatureUtility.curve([[0, 0], [2, 3]], 1), 2)


# --- distance, fuzz ---------------------------------------------------------

func test_distance_factor_is_one_at_zero_distance() -> void:
	assert_eq(CreatureUtility.distance_scaled(588300, 0, 1000), 588300)


func test_distance_factor_matches_one_over_one_plus_three_d_over_reach() -> void:
	# 1000 / (1000 + 3 x 1000 / 1000) = 1000 / 1003 for d equal to reach.
	assert_eq(CreatureUtility.distance_scaled(588300, 1000, 1000), 586540, "586540.38 rounds to 586540")


func test_zero_spread_draws_nothing_and_changes_nothing() -> void:
	var a := SimRng.new(9)
	var b := SimRng.new(9)
	assert_eq(CreatureUtility.fuzzed(4321, 0, a), 4321)
	assert_eq(a.next_below(1000), b.next_below(1000), "the rng was not advanced")


func test_fuzz_stays_within_its_spread_and_is_seeded() -> void:
	var a := SimRng.new(3)
	var b := SimRng.new(3)
	for i in 50:
		var x := CreatureUtility.fuzzed(10000, 40, a)
		assert_true(x >= 9960 and x <= 10040, "within the spread: %d" % x)
		assert_eq(x, CreatureUtility.fuzzed(10000, 40, b), "the same seed gives the same draw")
