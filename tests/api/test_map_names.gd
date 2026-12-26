extends GutTest
## What a viewer reads (MapNames, EventText; GDD 08 §8.3): names and directions,
## never an ID, and a grid reference only far from every known place.

const ASHFORD: int = 55  ## (5,5) on a map 10 hexes wide


func _rules(sides: int = 2) -> OverworldRules:
	var r := OverworldRules.new()
	r.width = 10
	r.height = 10
	for p in sides:
		r.starts.append({"player": p + 1, "commander": 0, "plot": 0, "called": ""})
	r.squad_ids = PackedStringArray(["rifle_squad", "civilian_group", "jeff_squad"])
	r.sq_names = PackedStringArray(["Rifle squad", "Civilians", "Jeff and the stragglers"])
	r.commander_ids = PackedStringArray(["outrider"])
	r.cm_names = PackedStringArray(["Outrider"])
	r.hf_names = PackedStringArray(["Mine"])
	return r


func _names(sides: int = 2) -> MapNames:
	var n := MapNames.new(_rules(sides))
	n.learn({"names": {"commanders": {1: "Voss", 2: "Jeff"}, "places": {ASHFORD: "Ashford"}}})
	return n


func test_a_hex_is_told_from_the_nearest_known_place() -> void:
	var n := _names()
	assert_eq(n.at(ASHFORD), "at Ashford")
	assert_eq([n.at(56), n.at(54)], ["east of Ashford", "west of Ashford"])
	assert_eq([n.at(46), n.at(45), n.at(66), n.at(65)], ["north-east of Ashford", "north-west of Ashford", "south-east of Ashford", "south-west of Ashford"],
		"an odd row lies half a hex to the right")
	assert_eq([n.at(35), n.at(75)], ["2 hexes north of Ashford", "2 hexes south of Ashford"])
	assert_eq([n.place(ASHFORD), n.place(56), n.place(35)], ["Ashford", "the hex east of Ashford", "the hex 2 north of Ashford"])
	assert_eq([n.heading(ASHFORD), n.heading(56), n.heading(35)], ["Ashford", "East of Ashford", "2 hexes north of Ashford"])


func test_far_from_every_known_place_a_hex_has_its_grid_reference() -> void:
	var n := MapNames.new(_rules())
	assert_eq([n.at(25), n.place(25), n.heading(25)], ["at (5,2)", "hex (5,2)", "Hex (5,2)"])
	n.learn({"names": {"places": {0: "Farholt"}}})
	assert_eq(n.at(99), "at (9,9)", "too far to steer by")
	assert_eq(n.at(25), "6 hexes east of Farholt", "a place learnt later is steered by")


func test_a_battle_is_named_once_after_the_place_it_was_fought_near() -> void:
	var n := _names()
	n.learn({"battles": [{"engagement": 7, "plot": 35}]})
	assert_eq(n.battle(7), "Battle of Ashford")
	n.learn({"names": {"places": {35: "Elmwick"}}, "battles": [{"engagement": 7, "plot": 35}]})
	assert_eq(n.battle(7), "Battle of Ashford", "a nearer place found later does not rename it")
	n.learn({"battles": range(8, 12).map(func(e: int) -> Dictionary: return {"engagement": e, "plot": ASHFORD})})
	assert_eq(range(8, 12).map(n.battle), ["Second battle of Ashford", "Third battle of Ashford", "4th battle of Ashford", "5th battle of Ashford"])


func test_sides_are_told_from_where_the_viewer_stands() -> void:
	var two := _names()
	assert_eq([two.side(1, 1), two.whose(1, 1), two.side(2, 1), two.whose(2, 1)], ["you", "your", "the enemy", "the enemy's"])
	var three := _names(3)
	assert_eq([three.side(3, 1), three.whose(3, 1)], ["enemy P3", "enemy P3's"])
	assert_eq([three.side(3, Perspective.NO_PLAYER), three.side(Perspective.NEUTRAL, 1)], ["P3", "the guards"])


func test_squads_by_number_or_by_their_commander() -> void:
	var n := _names()
	assert_eq(n.squad({"tmpl": 0, "nth": 2, "led_by": -1}), "2nd Rifle squad")
	assert_eq(n.squad({"tmpl": 0, "nth": 0, "led_by": 1}), "Voss's rifle squad")
	assert_eq(n.squad({"tmpl": 2, "nth": 0, "led_by": 2}), "Jeff and the stragglers", "already his by name")
	assert_eq(n.squad({"tmpl": 0}), "Rifle squad")


func test_a_commander_named_after_its_kind_is_just_a_commander() -> void:
	var n := _names()
	n.learn({"names": {"commanders": {3: "Outrider"}}})
	assert_eq([n.rank(0, 1), n.rank(0, 3), n.rank(0), n.rank(-1)], ["Outrider", "commander", "Outrider", "commander"],
		"Voss is an outrider; one called Outrider is not told twice")


func test_small_words() -> void:
	assert_eq([1, 2, 3, 4, 11, 12, 13, 21, 22, 103, 111].map(MapNames.ordinal),
		["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "103rd", "111th"])
	assert_eq(["Rifle squad", "Outrider", "Civilians", "CR-0 patrol"].map(MapNames.a), ["a rifle squad", "an outrider", "civilians", "a CR-0 patrol"])
	assert_eq(MapNames.sentence("the enemy won"), "The enemy won")


func test_another_view_starts_with_no_names() -> void:
	var c := MatchDriver.new(MatchDriver.demo_session(), 1).client(1)
	c.observe()
	assert_false(c.names.commanders.is_empty())
	c.view_as(Perspective.of_player(1))
	assert_false(c.names.commanders.is_empty(), "the same view keeps them")
	if c.view_as(Perspective.of_player(2)):
		assert_true(c.names.commanders.is_empty())


# --- events -----------------------------------------------------------------------

func _tell(type: StringName, data: Dictionary, viewer: int = 1) -> String:
	return EventText.describe({"type": type, "data": data}, _names(), viewer)


func test_events_read_as_sentences() -> void:
	assert_eq(_tell(&"feature_captured", {"player": 1, "from": 2, "plot": ASHFORD, "feature_tmpl": 0}), "You took the mine at Ashford from the enemy.")
	assert_eq(_tell(&"feature_captured", {"player": 2, "from": 0, "plot": ASHFORD, "feature_tmpl": 0}), "The enemy took the mine at Ashford.")
	assert_eq(_tell(&"commander_defeated", {"commander": 1, "player": 1, "plot": 56, "scattered": 3}),
		"Your commander Voss was defeated east of Ashford, and an army of 3 squads scattered.")
	assert_eq(_tell(&"commander_hired", {"commander": 1, "player": 1, "plot": ASHFORD, "tmpl": "outrider"}), "You hired Voss, an outrider, at Ashford.")
	assert_eq(_tell(&"battle_resolved", {"plot": ASHFORD, "winner": 2, "reason": "withdrawal"}), "The enemy won the battle at Ashford: the other side withdrew.")
	assert_eq(_tell(&"battle_resolved", {"plot": ASHFORD, "winner": 0, "reason": "turn_limit"}), "The battle at Ashford ended with no winner.")
	assert_eq(_tell(&"battle_resolved", {"plot": ASHFORD}), "The battle at Ashford is over.", "all that is public")
	assert_eq(_tell(&"squads_lost", {"player": 1, "plot": ASHFORD, "count": 2, "squads": PackedStringArray(["rifle_squad", "rifle_squad"]),
		"nth": PackedInt64Array([1, 4])}), "You lost 2 squads in the battle at Ashford: 1st Rifle squad, 4th Rifle squad.")


func test_a_plan_that_failed_says_why() -> void:
	assert_eq(_tell(&"owner_action_cancelled", {"player": 1, "plot": ASHFORD, "option": "rifle_squad", "reason": OverworldOwnerActions.CONTESTED}),
		"Your order for a rifle squad at Ashford was cancelled: the hex is contested.")
	assert_eq(_tell(&"activity_cancelled", {"commander": 1, "plot": ASHFORD, "activity": "recruit", "reason": OverworldOwnerActions.ARMY_FULL}),
		"Voss could not recruit at Ashford: the army is full.")
	for code: String in (OverworldOwnerActions as Script).get_script_constant_map().values():
		assert_ne(EventText.why(code), code, "%s has words" % code)
	assert_eq(EventText.why("not enough Value (costs 5, you have 4)"), "not enough Value (costs 5, you have 4)", "a text stays as it is")


func test_a_band_whose_squads_were_picked_up_is_not_told_twice() -> void:
	assert_eq(_tell(&"detachment_disbanded", {"player": 1, "plot": ASHFORD, "reason": "picked_up"}), "")


## Events a player may be told, and the feed shows, that have no sentence: a
## message or a panel tells of them.
const WORDLESS: Array[StringName] = [&"interaction_offered", &"offer_answered", &"feature_added", &"feature_removed"]


func test_every_event_of_the_feed_has_a_sentence() -> void:
	for type: StringName in OverworldVision._EVENT_FIELDS:
		if EventText.in_feed(type) and type not in WORDLESS:
			assert_ne(_tell(type, {}), "", "%s has a sentence" % type)


func test_every_sentence_has_its_fields_filled_in() -> void:
	var f := FileAccess.open("res://locales/en.csv", FileAccess.READ)
	var fields := EventText._fields({}, _names(), 1)
	var checked := 0
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() == 2 and row[0].begins_with("event.ow."):
			checked += 1
			assert_false(row[1].format(fields).contains("{"), "%s: %s" % [row[0], row[1].format(fields)])
	assert_gt(checked, 40)


func test_the_plural_of_a_squad_name() -> void:
	assert_eq(["Rifle squad", "Sentry", "Day", "Box", "Dress", "Civilians", "Jeff and the stragglers", ""].map(MapNames.plural),
		["Rifle squads", "Sentries", "Days", "Boxes", "Dresses", "Civilians", "Jeff and the stragglers", ""])


func _produced(plot: int) -> Dictionary:
	return {"type": &"squad_produced", "data": {"player": 1, "plot": plot, "feature_tmpl": 0, "tmpl": "rifle_squad"}}


func test_a_counted_production_names_the_place_and_the_plural() -> void:
	assert_eq(EventText.describe(_produced(ASHFORD), _names(), 1, 1), "Your mine at Ashford has a rifle squad ready.", "one is told as before")
	assert_eq(EventText.describe(_produced(ASHFORD), _names(), 1, 3), "Your mine at Ashford has 3 rifle squads ready.")


func test_a_counted_production_far_from_every_place_has_its_grid_reference() -> void:
	assert_eq(EventText.describe(_produced(25), MapNames.new(_rules()), 1, 3), "Your mine at (5,2) has 3 rifle squads ready.")
