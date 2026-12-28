extends GutTest
## Hiring commanders from afar (GDD 02 §2.9 owner actions): an owned hex with
## the hire action takes the order without a commander standing on it. Here
## the village sells an outrider for 10 Value, 13 from afar (25% more,
## rounded up), and takes one purchase a turn.

const Bed := preload("res://tests/support/overworld_bed.gd")
const CHANGES := {"hex_village": {"owner_actions": ["buy", "hire"]}}

static var _rules_cache: OverworldRules


func _s(value: int = 30) -> OverworldState:
	if _rules_cache == null:
		_rules_cache = Bed.rules(CHANGES)
	var s := Bed.state(_rules_cache)
	s.value = {1: value}
	return s


func test_a_commander_is_hired_without_one_there() -> void:
	var s := _s()
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "hire", "outrider"), "")
	var ev := OverworldTurn.resolve(s)
	var hired := Bed.of(ev, &"commander_hired")
	assert_eq(hired.size(), 1)
	var cid: int = hired[0].data["commander"]
	assert_eq(s.commanders.get_value(cid, &"plot"), Bed.plot(3, 6), "it stands on the village")
	assert_eq(s.commanders.get_value(cid, &"player"), 1)
	assert_eq(OverworldArmies.view(s, cid).size(), 2, "with its own squad and its starting army")
	assert_eq([hired[0].data["cost"], hired[0].data["feature"], hired[0].data["by"]], [13, village, -1])
	assert_eq(s.value_of(1), 30 - 13 + 2, "paid with the markup; the village produced")
	assert_true(s.owner_orders.is_empty(), "the order is used up")


## U1Q35: there is no per-turn buy cap, and a hire is not a buy from stock, so
## a hire leaves the village free to take a buy the same turn.
func test_a_hire_does_not_take_a_buy_slot() -> void:
	var s := _s()
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "hire", "outrider"), "")
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "buy", "rifle_squad"), "")


func test_what_is_refused() -> void:
	var s := _s(12)
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	var barracks := Bed.feature(s, "hex_barracks", 5, 6, 1)
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "hire", "outrider"), "buying outrider costs 13 Value, you have 12")
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "hire", "siege_captain"), "this feature does not hire out 'siege_captain'")
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "buy", "outrider"), "this feature does not sell 'outrider'")
	assert_eq(OverworldOrders.set_owner_action(s, 1, barracks, "hire", "siege_captain"), "this feature does not allow hire")
	assert_eq(OverworldOrders.set_owner_action(s, 2, village, "hire", "outrider"), "not your feature")


func test_a_village_lost_on_the_way_hires_nobody() -> void:
	var s := _s()
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	var foe := Bed.commander(s, 2, 4, 6)
	assert_eq(OverworldOrders.set_owner_action(s, 1, village, "hire", "outrider"), "")
	assert_eq(OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(3, 6)])), "")
	var ev := OverworldTurn.resolve(s)
	assert_eq(Bed.of(ev, &"commander_hired").size(), 0)
	var off := Bed.of(ev, &"owner_action_cancelled")
	assert_eq(off.size(), 1)
	assert_eq([off[0].data["action"], off[0].data["reason"]], ["hire", OverworldOwnerActions.NOT_YOURS])
	assert_eq(s.value_of(1), 30, "nothing is paid")


## sw-am9y: a player whose last commander fell keeps earning and hires one
## back through the AI's own planner (OwnerBuys.plan, what UtilityOverworld's
## economy and ExpandController feed to HeadlessOverworld.plan_for): with a
## village and the Value it produces, a new commander stands on it within a
## few turns, at the remote markup.
func test_a_commanderless_player_hires_one_back() -> void:
	var s := _s(30)
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	assert_eq(s.commanders.count(), 0, "the player has no commanders")
	var hired_turn := -1
	for turn in range(1, 7):
		var plan := OwnerBuys.plan(OverworldVision.observe(s, 1), _rules_cache)
		for b: Dictionary in plan:
			var option := String(b["option"])
			assert_eq(OverworldOrders.set_owner_action(s, 1, b["feature"], _rules_cache.purchase_action(option), option), "",
				"the planned hire is accepted by the planning API")
		OverworldTurn.resolve(s)
		if s.commanders.count() > 0:
			hired_turn = turn
			break
	assert_gt(hired_turn, 0, "a commander is hired back within a few turns")
	assert_lt(hired_turn, 4, "and soon: 30 Value in hand, the 13 remote hire fits the reserve")
	var cid: int = s.commanders.ids()[0]
	assert_eq(s.commanders.get_value(cid, &"player"), 1, "it is the player's own")
	assert_eq(s.commanders.get_value(cid, &"plot"), s.features.get_value(village, &"plot"), "standing on the village")
	assert_eq(OverworldArmies.view(s, cid).size(), 2, "with its own squad and its starting army")
	assert_eq(s.value_of(1), 30 + 2 * hired_turn - 13, "paid at the remote markup; the village produced")


## sw-libn: the stall in the stranded soak (seed 2, players 2 and 4). A side with
## no commander held 17 to 18 Value; the outrider hire costs 13 and passes
## KEEP_SHARE only at 26 held; and the squads the AI bought from the bank every
## turn kept it below 26 for 80 turns. While it has no commander it keeps the
## Value for the hire: the stocked squads wait, and the hire comes once the bank
## covers it (the Value here grows 2 a turn, as the village produces).
func test_a_commanderless_side_saves_its_value_for_the_hire() -> void:
	var s := _s(17)
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	s.stock[village] = {_rules_cache.squad_index("rifle_squad"): 3}
	assert_true(OwnerBuys.plan(OverworldVision.observe(s, 1), _rules_cache).is_empty(),
		"17 Value: the squads wait, the 13 hire needs 26 held")
	var hired_turn := -1
	for turn in range(1, 11):
		var plan := OwnerBuys.plan(OverworldVision.observe(s, 1), _rules_cache)
		var hires := plan.filter(func(b: Dictionary) -> bool: return _rules_cache.purchase_action(String(b["option"])) == "hire")
		if hires.is_empty():
			assert_true(plan.is_empty(), "turn %d: no squad is bought while the side saves for its hire" % turn)
		for b: Dictionary in plan:
			var option := String(b["option"])
			assert_eq(OverworldOrders.set_owner_action(s, 1, b["feature"], _rules_cache.purchase_action(option), option), "")
		OverworldTurn.resolve(s)
		if s.commanders.count() > 0:
			hired_turn = turn
			break
	assert_gt(hired_turn, 0, "the side hires back once the bank covers the hire")
	assert_lt(hired_turn, 7, "by turn 6 at this village's output (17 + 2 a turn reaches 26 on turn 6)")


## sw-libn: with the hire price held (26 Value, twice the 13 hire) the side hires
## in the one turn: the reserve is met, and the hire is planned first.
func test_a_commanderless_side_with_the_price_held_hires_in_one_turn() -> void:
	var s := _s(26)
	var village := Bed.feature(s, "hex_village", 3, 6, 1)
	s.stock[village] = {_rules_cache.squad_index("rifle_squad"): 3}
	var plan := OwnerBuys.plan(OverworldVision.observe(s, 1), _rules_cache)
	var hires := plan.filter(func(b: Dictionary) -> bool: return _rules_cache.purchase_action(String(b["option"])) == "hire")
	assert_eq(hires.size(), 1, "the outrider is planned at 26 Value")
	for b: Dictionary in plan:
		var option := String(b["option"])
		assert_eq(OverworldOrders.set_owner_action(s, 1, b["feature"], _rules_cache.purchase_action(option), option), "")
	OverworldTurn.resolve(s)
	assert_eq(s.commanders.count(), 1, "one commander after one turn")


## Content that offers the action without anyone to hire is a mistake the
## compile step reports, like a buy with nothing to sell.
func test_the_action_needs_hires() -> void:
	var loader := PackageLoader.load_dirs(PackedStringArray([Bed.FIXTURE]))
	var defs := loader.defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "hex_depot":
			d["values"]["owner_actions"] = ["hire"]
	var r := OverworldRules.compile(TemplateTable.build(defs), "test_vale", loader.data_hash)
	assert_string_contains("; ".join(r.errors), "hex_depot: the hire owner action needs 'hires'")
