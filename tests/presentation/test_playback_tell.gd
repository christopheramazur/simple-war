extends GutTest
## PlaybackTell (sw-iqz6.12): a scripted turn's record gives the right
## callouts at the right frames and the same facts in the log; nothing the
## fog hid appears; the log keeps earlier turns.

const ONE := Fixed.ONE
const NAMES := {1: "Emberpup", 2: "Tidecrab", 3: "Mossling", "flame_dash": "Flame Dash", "burn": "Burned"}


## One turn (frames 0..29) and the start of the next (30..): 1 uses Flame
## Dash on 2, strikes it effectively for 34, burns it; 2 misses 1; 3 dodges;
## 2 faints. A fogged fact (-1) and an unseen strike come last.
func _rec() -> Dictionary:
	return {"facts": [
		[2, &"move_used", {"squad": 1, "target": 2, "move": "flame_dash"}],
		[3, &"strike", {"squad": 1, "target": 2, "hit": true, "crit": false, "type_pm": 2000, "damage": 34}],
		[4, &"squad_damaged", {"squad": 1, "target": 2, "damage": 34 * ONE, "kills": 0}],
		[4, &"effect_applied", {"effect": "burn", "bundle": "burn", "squad": 2, "unit": 7, "source": 1}],
		[8, &"strike", {"squad": 2, "target": 1, "hit": false, "damage": 0}],
		[35, &"squad_destroyed", {"squad": 2, "player": 2}],
		[36, &"squad_damaged", {"squad": -1, "target": -1, "damage": 5 * ONE}],
	], "marks": [
		[12, &"sidestep", {"squad": 3, "dx": ONE, "dy": 0}],
	]}


func _at(callouts: Array, kind: String) -> Array:
	return callouts.filter(func(c: Dictionary) -> bool: return c["kind"] == kind)


func test_callouts_at_their_frames() -> void:
	var t := PlaybackTell.build(_rec(), NAMES)
	var c: Array = t["callouts"]
	var move := _at(c, "move")
	assert_eq(move.size(), 1)
	assert_eq([move[0]["frame"], move[0]["squad"], move[0]["text"]], [2, 1, "Flame Dash"], "the move's name on its user as it starts")
	var dmg := _at(c, "damage")
	assert_eq(dmg.size(), 1, "one damage callout; the fogged blow has none")
	assert_eq([dmg[0]["frame"], dmg[0]["squad"], dmg[0]["text"]], [4, 2, "-34 Effective"], "the damage where it lands, effective by element")
	assert_eq(dmg[0]["rank"], PlaybackTell.RANK_BIG)
	var st := _at(c, "status")
	assert_eq([st[0]["frame"], st[0]["squad"], st[0]["text"]], [4, 2, "+Burned"], "the status gained")
	assert_eq([_at(c, "miss")[0]["frame"], _at(c, "miss")[0]["squad"]], [8, 2], "the miss on the striker")
	assert_eq([_at(c, "dodge")[0]["frame"], _at(c, "dodge")[0]["squad"]], [12, 3], "the dodge")
	var faint := _at(c, "faint")
	assert_eq([faint[0]["frame"], faint[0]["squad"], faint[0]["text"]], [35, 2, "Fainted"])
	for x: Dictionary in c:
		assert_true(int(x["squad"]) >= 0, "no callout for a squad the fog hid")


func test_log_tells_the_same_facts() -> void:
	var lines: Array = PlaybackTell.build(_rec(), NAMES)["log"]
	var texts := lines.map(func(l: Dictionary) -> String: return l["text"])
	assert_has(texts, "Emberpup used Flame Dash on Tidecrab.")
	assert_has(texts, "Emberpup hit Tidecrab for 34 (effective).")
	assert_has(texts, "Tidecrab is under Burned.")
	assert_has(texts, "Tidecrab missed Emberpup.")
	assert_has(texts, "Mossling sidestepped.")
	assert_has(texts, "Tidecrab fainted.")
	for s: String in texts:
		assert_false(s.contains("Mossling") and not s.contains("sidestepped"), "only what was seen")
	var hit: Dictionary = lines.filter(func(l: Dictionary) -> bool: return String(l["text"]).contains("34"))[0]
	assert_eq(hit["squads"], [1, 2] as Array[int], "a line names whom it is about")
	var fogged := lines.filter(func(l: Dictionary) -> bool: return int(l["frame"]) == 36)
	for l: Dictionary in fogged:
		assert_eq((l["squads"] as Array).size(), 0, "a fogged line names nobody")


func test_log_keeps_earlier_turns() -> void:
	var lines: Array = PlaybackTell.build(_rec(), NAMES)["log"]
	var by_35 := PlaybackTell.told(lines, 35.0)
	assert_true(by_35.any(func(l: Dictionary) -> bool: return int(l["frame"]) == 2), "turn 1's lines stay in turn 2")
	assert_eq(by_35[-1]["text"], "Tidecrab fainted.")
	assert_eq(PlaybackTell.told(lines, 3.0).size(), 1, "a line appears when it happens, not before")
	assert_eq(PlaybackTell.latest(lines, 10.0, 1), "Tidecrab missed Emberpup.", "what a creature was last in")


func test_density_and_importance() -> void:
	var c: Array = PlaybackTell.build(_rec(), NAMES)["callouts"]
	assert_eq(PlaybackTell.shown(c, 4.0, "off").size(), 0, "off shows none")
	var all := PlaybackTell.shown(c, 4.0, "all")
	assert_eq(all.size(), 3, "move, damage and status live at frame 4")
	assert_eq(all[0]["kind"], "move", "the move outranks the hit")
	var few := PlaybackTell.shown(c, 4.0, "few")
	assert_eq(few.map(func(x: Dictionary) -> String: return x["kind"]), ["move", "damage"], "one per creature, the important one")
	assert_eq(PlaybackTell.shown(c, 40.0, "all")[0]["kind"], "faint", "a faint wins")
	assert_eq(PlaybackTell.shown(c, 4.0 + PlaybackTell.LIFE, "all").filter(func(x: Dictionary) -> bool: return x["frame"] == 4).size(), 0, "callouts fade after their life")
