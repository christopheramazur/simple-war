extends GutTest
## Zones in words (ZoneText, GDD 08 §8.3): the name from the data, who holds
## it for the one who looks, and the feed's line when one is taken.

const NAMES := {"west": "the west post", "centre": "the crossroads"}


func _zone(owner: int, amount: int, more: Dictionary = {}) -> Dictionary:
	return {"id": "centre", "name": "the crossroads", "owner": owner, "amount": amount, "threshold": 10}.merged(more)


func _obs(player: int, sides: int = 2) -> Dictionary:
	var scores := {}
	for p in sides:
		scores[p + 1] = {}
	return {"player": player, "scores": scores}


func test_a_zone_says_who_holds_it_to_the_one_who_looks() -> void:
	var me := _obs(1)
	assert_eq(ZoneText.line(_zone(0, 0), me), "The crossroads  ·  unheld")
	assert_eq(ZoneText.line(_zone(1, 7), me), "The crossroads  ·  you are taking it (7 of 10)")
	assert_eq(ZoneText.line(_zone(2, 7), me), "The crossroads  ·  the enemy is taking it (7 of 10)")
	assert_eq(ZoneText.line(_zone(1, 10), me), "The crossroads  ·  yours")
	assert_eq(ZoneText.line(_zone(2, 10), me), "The crossroads  ·  the enemy's")
	assert_eq(ZoneText.line(_zone(2, 10), _obs(1, 3)), "The crossroads  ·  enemy P2's", "which enemy, where there are several")
	assert_eq(ZoneText.line(_zone(2, 10), _obs(Perspective.NO_PLAYER)), "The crossroads  ·  P2's", "told to a spectator")
	assert_eq(ZoneText.line(_zone(0, 0, {"locked": true}), me), "The crossroads  ·  locked")


func test_the_panel_also_tells_the_holders_reserve() -> void:
	assert_eq(ZoneText.line(_zone(1, 16), _obs(1), true), "The crossroads  ·  yours  ·  6 in reserve")
	assert_eq(ZoneText.line(_zone(1, 10), _obs(1), true), "The crossroads  ·  yours")
	assert_eq(ZoneText.line(_zone(1, 7), _obs(1), true), "The crossroads  ·  you are taking it (7 of 10)")


func test_the_content_names_its_zones_and_the_feed_tells_of_a_capture() -> void:
	var loader := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := BattleState.new(1, BattleRules.compile(loader.templates, "duel_crossroads", loader.data_hash))
	var obs := BattleProjection.observe(s, 1)
	var called := {}
	for z: Dictionary in obs["zones"]:
		called[z["id"]] = z["name"]
	assert_eq(called, NAMES.merged({"east": "the east post"}))
	assert_eq(ZoneText.captured({"zone": "centre", "player": 1}, obs), "You took the crossroads.")
	assert_eq(ZoneText.captured({"zone": "west", "player": 2}, obs), "The enemy took the west post.")


func test_a_zone_without_a_name_goes_by_its_id_in_words() -> void:
	assert_eq(ZoneText.title({"id": "hangar_a"}), "Hangar A")
