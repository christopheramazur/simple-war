class_name ResultsScreen
extends UiWindow
## The results screen (sw-ll4.11): shown over the war room when the match
## ends. Says who won and why, how long it took and what each side lost
## (MatchDriver.stats), and offers to play again, go to the menu, or look
## at the map. Presentation only.

signal play_again
signal main_menu

## `result`: "won", "lost" or "drew" for the viewer. `reason`: the outcome's
## text. `stats`: MatchDriver.stats. `offer`: {"replay": show "Play again",
## "menu": show "Main menu", "note": a line under the tallies}.
static func open_over(parent: Node, result: String, reason: String, stats: Dictionary, viewer: int, offer: Dictionary = {}) -> ResultsScreen:
	var r := ResultsScreen.new()
	r.id = &"results"
	r._build(result, reason, stats, viewer, offer)
	UiRoot.of(parent).open(r)
	SoundDeck.play({"won": "victory", "lost": "defeat"}.get(result, "fell"))
	return r


## The outcome's reason in the viewer's words (sw-nlv4.15): a built-in
## elimination names who won and which side has no commanders left ("You
## win: the enemy has no commanders left."). Anything else keeps
## `fallback` (a story trigger's own text).
static func reason_for(outcome: Dictionary, viewer: int, fallback: String) -> String:
	if String(outcome.get("key", "")) != "elimination" or not outcome.has("winner"):
		return fallback
	var winner := int(outcome["winner"])
	var losers: Array = outcome.get("losers", [])
	if winner <= 0:
		return Words.say("results.nobody")
	var sides := losers.size() + 1
	var head := Words.say("results.wins", {"side": MapNames.side_of(winner, viewer, sides)})
	if winner == viewer:
		head = Words.say("results.wins.you")
	elif viewer > 0 and not losers.is_empty() and viewer not in losers:
		head = Words.say("results.wins.ally")
	var tail := Words.say("results.out.all")
	if losers.size() == 1:
		var p := int(losers[0])
		tail = Words.say("results.out.you") if p == viewer else Words.say("results.out", {"side": MapNames.side_of(p, viewer, sides)})
	return MapNames.sentence(Words.say("results.reason", {"wins": head, "out": tail}))


func _build(result: String, reason: String, stats: Dictionary, viewer: int, offer: Dictionary) -> void:
	var note := String(offer.get("note", ""))
	var col := dialog(520)
	var title := Label.new()
	title.name = "Title"
	title.text = Words.say("results.title." + result)
	title.theme_type_variation = {"won": &"HeroGoodLabel", "lost": &"HeroBadLabel"}.get(result, &"HeroAccentLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var why := Label.new()
	why.name = "Reason"
	why.text = reason
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	why.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	why.custom_minimum_size = Vector2(470, 0)
	col.add_child(why)
	col.add_child(HSeparator.new())
	var turns := int(stats.get("turns", 0))
	var battles := int(stats.get("battles", 0))
	col.add_child(_dim(Words.say("results.length", {"turns": turns, "ts": "" if turns == 1 else "s", "battles": battles, "bs": "" if battles == 1 else "s"})))
	var grid := GridContainer.new()
	grid.name = "Stats"
	grid.columns = 4
	grid.theme_type_variation = &"StatsGap"
	grid.add_child(_dim(""))
	for head: String in ["squads_lost", "commanders_lost", "features_taken"]:
		grid.add_child(_dim(Words.say("results." + head)))
	var players: Dictionary = stats.get("players", {})
	var ids: Array = players.keys()
	ids.sort()
	for p: int in ids:
		var row: Dictionary = players[p]
		var who := _dim(MapNames.sentence(MapNames.side_of(p, viewer, ids.size())))
		if TeamPalette.has(p):  # a side's colour is its identity, not a theme's
			who.add_theme_color_override("font_color", TeamPalette.text_color(p))
		grid.add_child(who)
		for key: String in ["squads_lost", "commanders_lost", "features_taken"]:
			var n := Label.new()
			n.text = str(int(row.get(key, 0)))
			n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			grid.add_child(n)
	col.add_child(grid)
	if not note.is_empty():
		var l := _dim(note)
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.custom_minimum_size = Vector2(470, 0)
		l.theme_type_variation = &"CaptionDimLabel"
		col.add_child(l)
	var row := actions()
	if bool(offer.get("replay", false)):
		var again := _button("Again", Words.say("results.again"), play_again.emit)
		again.theme_type_variation = &"PrimaryButton"  # the main choice, though not focused
		row.add_child(again)
	if bool(offer.get("menu", false)):
		row.add_child(_button("Menu", Words.say("results.menu"), main_menu.emit))
	var look := _button("Look", Words.say("results.look"), close_screen)
	# Focus stays on the harmless choice: a player still pressing Space to end
	# turns must not start a new match by accident (sw-nlv4.15, R1).
	focus_target = look
	row.add_child(look)


func close_screen() -> void:
	close()


func _button(node_name: String, text: String, on: Callable) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(on)
	return b


func _dim(text: String) -> Label:
	return UiTheme.label(text, "DimLabel")
