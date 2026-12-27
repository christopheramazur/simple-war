extends GutTest
## The arena's playback log (sw-iqz6.12): lines appear as the playback reaches
## them, earlier turns stay with a heading each, there is no 8-line cut, a
## hovered or clicked line marks the creatures it names, and each card says
## what its creature was last seen doing while the turn plays.

const SCENE := "res://src/presentation/arena/creature_arena.tscn"
const FRAME := 1.0 / 60.0


func _arena() -> CreatureArena:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	a.set_format("format_1v1")
	a.recruit("cindermole")
	a.recruit("tidewisp")
	assert_true(a.start_battle())
	return a


func _play_out(a: CreatureArena) -> void:
	var frames := 0
	while a.playing and frames < 100000:
		a._process(FRAME)
		frames += 1


func _texts(a: CreatureArena) -> Array:
	return a._log.lines.map(func(l: Dictionary) -> String: return String(l["text"]))


## Fights and plays out turns until one has said something (at most 4).
func _until_said(a: CreatureArena) -> void:
	for t in 4:
		if a.arena.is_over() or a._log.lines.any(func(l: Dictionary) -> bool: return not bool(l.get("heading", false))):
			return
		assert_true(a.fight_turn())
		_play_out(a)


func test_lines_follow_the_playback() -> void:
	var a := _arena()
	var grew := false
	for t in 4:
		if a.arena.is_over() or grew:
			break
		assert_true(a.fight_turn())
		var at_start: int = a._log.lines.size()
		_play_out(a)
		grew = a._log.lines.size() > at_start + 1
	assert_true(grew, "lines are added as the turn plays, not all before it")
	assert_eq(_texts(a)[0], "Turn 1", "a quiet first turn still has its heading")


func test_earlier_turns_stay_without_a_cut() -> void:
	var a := _arena()
	for t in 3:
		if a.arena.is_over():
			break
		assert_true(a.fight_turn())
		_play_out(a)
	var texts := _texts(a)
	assert_has(texts, "Turn 1", "turn 1 is kept")
	assert_has(texts, "Turn 2", "and turn 2 follows it")
	assert_gt(texts.size(), CreatureArena.LOG_LINES, "no 8-line cut")


func test_a_line_marks_its_creatures() -> void:
	var a := _arena()
	_until_said(a)
	var i := -1
	for j in a._log.lines.size():
		if not (a._log.lines[j].get("squads", []) as Array).is_empty():
			i = j
			break
	assert_true(i >= 0, "some line names a creature")
	a._log.hover(i)
	assert_eq(a.log_marked, a._log.lines[i]["squads"], "hovering marks the creatures it names")
	a._log.hover(-1)
	assert_eq(a.log_marked, [], "off the line, the mark goes")
	a._log.pick(i)
	a._log.hover(-1)
	assert_eq(a.log_marked, a._log.lines[i]["squads"], "a click pins the mark")
	a._log.pick(i)
	assert_eq(a.log_marked, [], "a second click unpins it")


func test_cards_say_what_is_happening_now() -> void:
	var a := _arena()
	var said := false
	for t in 4:
		if a.arena.is_over() or said:
			break
		assert_true(a.fight_turn())
		var frames := 0
		while a.playing and frames < 100000:
			a._process(FRAME)
			frames += 1
			for key: String in a._intent_labels:
				if (a._intent_labels[key] as Label).text.contains("Now: "):
					said = true
		_play_out(a)
	assert_true(said, "a card told what its creature was last seen doing")
	for key: String in a._intent_labels:
		assert_false((a._intent_labels[key] as Label).text.contains("Now: "), "the line goes when the turn is over")
