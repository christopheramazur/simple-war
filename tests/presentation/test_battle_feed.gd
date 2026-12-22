extends GutTest
## Battle lines in the war room's event feed (sw-pd2l.10): a one-volley kill in
## a battle the player fights in reads through EventText.battle_line, one line
## per victim squad per turn, with squad display names.

const ROOM := "res://src/presentation/war_room/war_room.tscn"
const SETTINGS := "user://test_battle_feed.cfg"


func before_each() -> void:
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	GameSettings._loaded_from = ""


## The demo room: player 1 in two battles.
func _demo() -> WarRoom:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	add_child_autofree(w)
	return w


## The first battle of the demo room: its id and state, one own squad in view
## and one enemy squad of the battle (enemies may be out of sight: the feed
## then says "the enemy").
func _battle_squads(w: WarRoom) -> Dictionary:
	var eid: int = w.driver.session.battles.keys()[0]
	var st: BattleState = (w.driver.session.battles[eid] as OverworldBattle).state
	var own := -1
	var enemy := -1
	for sq: Dictionary in w.driver.session.observe_battle(1, eid)["squads"]:
		if int(sq["player"]) == 1 and own < 0:
			own = int(sq["id"])
	for row in st.squads.count():
		if st.squads.player[row] != 1 and enemy < 0:
			enemy = st.squads.id_at(row)
	return {"eid": eid, "own": own, "enemy": enemy, "state": st}


## Appends one unit_killed event to the battle's current turn, as the health
## system would record it.
func _kill(st: BattleState, by: int, victim: int, one_volley: bool) -> void:
	st.turn_log.append(SimEvent.new(&"unit_killed", {"unit": 0, "squad": victim, "by": by, "one_volley": one_volley}))


## Rebuilds the feed from the session as if a new turn had just resolved.
func _feed(w: WarRoom) -> PackedStringArray:
	w._log_turn = -1
	w.messages = PackedStringArray()
	w._refresh_log()
	return w.messages


func test_a_one_volley_kill_in_a_war_room_battle_shows_its_line() -> void:
	var w := _demo()
	var b := _battle_squads(w)
	assert_true(b["enemy"] >= 0 and b["own"] >= 0, "the battle has both sides")
	_kill(b["state"], b["own"], b["enemy"], true)
	var names := {}
	for sq: Dictionary in w.driver.session.observe_battle(1, b["eid"])["squads"]:
		names[int(sq["id"])] = String(sq["name"])
	var line := "%s dropped a unit of %s in one volley." % [names[b["own"]], names.get(b["enemy"], "the enemy")]
	var feed := _feed(w)
	var found := false
	for m in feed:
		if m.ends_with(line):
			found = true
	assert_true(found, "the feed has the first-volley line: " + str(feed))


func test_a_kill_that_was_not_a_first_volley_shows_nothing() -> void:
	var w := _demo()
	var b := _battle_squads(w)
	_kill(b["state"], b["own"], b["enemy"], false)
	var found := false
	for m in _feed(w):
		if m.contains("in one volley"):
			found = true
	assert_false(found)


func test_one_line_per_victim_squad_per_turn() -> void:
	var w := _demo()
	var b := _battle_squads(w)
	_kill(b["state"], b["own"], b["enemy"], true)
	_kill(b["state"], b["own"], b["enemy"], true)
	var lines := 0
	for m in _feed(w):
		if m.contains("in one volley"):
			lines += 1
	assert_eq(lines, 1, "a squad that loses several units to one volley reads once")
