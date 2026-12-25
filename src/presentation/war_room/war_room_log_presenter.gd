class_name WarRoomLogPresenter
extends RefCounted
## The war room's log presenter (sw-4upn.10): the battle feed, alerts and the
## turn log. The keys that tell whether the log changed stay on the host.

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


## The battle lines of this turn (sw-pd2l.10): each battle this player fights
## in, its visible events (BattleProjection.observe's "events") through
## EventText.battle_line, one line per victim squad per turn, so a squad that
## loses several units to one volley reads once. Names: the squads' display
## names in view. A battle that ends this turn is already gone from the session
## (its final turn's lines are not shown).
func battle_feed() -> void:
	for eid: int in room.client.battle_ids():
		var bobs := room._obs_battle(eid)
		if bobs.is_empty():
			continue
		var names := {}
		for sq: Dictionary in bobs.get("squads", []):
			names[int(sq["id"])] = String(sq["name"]) if room.client.view.full(int(sq["player"])) \
				else WarRoom._tr("names.squad.enemy").format({"kind": MapNames.within(sq["name"])})
		var told := {}
		for e: Dictionary in bobs.get("events", []):
			if StringName(e["type"]) == &"zone_captured":
				room.messages.append("T%d · %s" % [room._log_turn, WarRoom._tr("battle.feed").format({"battle": room.battle_name(eid),
					"line": ZoneText.captured(e["data"], bobs)})])
				continue
			var victim := int((e.get("data", {}) as Dictionary).get("squad", -1))
			if told.has(victim):
				continue
			var line := MapNames.sentence(EventText.battle_line(e, names))
			if not line.is_empty():
				told[victim] = true
				room.messages.append("T%d · %s" % [room._log_turn, line])


## Battle start/end and losses go to the persistent alert panel (sw-9un).
func alert_from(e: Dictionary, d: Dictionary, line: String) -> void:
	var kind := ""
	match StringName(e["type"]):
		&"battle_started":
			kind = "start"
		&"battle_resolved":
			kind = "end"
		&"squads_lost", &"commander_defeated":
			kind = "alert"
	if kind.is_empty():
		return
	var eid := int(d.get("engagement", -1))
	room._alerts.add(kind, line, eid, room._log_turn, room.contexts.focus == eid)


## Draws the feed's lines as they are (no new events are read).
func draw_log() -> void:
	var log_key := hash(room.messages)
	if log_key != room._log_key or room._log_box.get_child_count() == 0 and not room.messages.is_empty():
		room._log_key = log_key
		room._clear(room._log_box)
		if room.messages.is_empty():
			room._log_box.add_child(UiTheme.label(WarRoom._tr("warroom.log.empty"), "SmallDimLabel", true))
		else:
			# Newest first; a line repeated in one turn reads once with a
			# count (GDD 08 §8.3), and every line has one type size.
			for g: Array in WarRoom.feed_groups(room.messages, WarRoom.FEED_KEEP):
				var l := room._title(String(g[0]) if int(g[1]) == 1 else "%s  ×%d" % [g[0], g[1]])
				l.theme_type_variation = &"SmallLabel"
				room._log_box.add_child(l)


## The event feed (sw-ip8.7): what this player saw happen each turn
## (EventText), trigger messages, and the mission's outcome.
func refresh_log() -> void:
	if room.client.turns_resolved() != room._log_turn:
		room._log_turn = room.client.turns_resolved()
		var obs := room._obs()
		for e: Dictionary in obs.get("events", []):
			var d: Dictionary = e["data"] if e.has("data") else e
			if e["type"] == &"dialogue_started":
				if int(d.get("player", 0)) in [0, room.player]:
					room.queue_dialogue(String(d.get("dialogue", "")))
			elif e["type"] in [&"trigger_message", &"mission_ended"]:
				room.messages.append(WarRoom._say(String(d.get("key", "")), String(d.get("text", ""))))
			elif EventText.in_feed(e["type"]):
				var line := EventText.describe(e, room.client.names, room.player)
				if not line.is_empty():
					room.messages.append("T%d · %s" % [room._log_turn, line])
					alert_from(e, d, line)
		battle_feed()
	draw_log()
	var outcome: Dictionary = room._obs().get("outcome", {})
	# The banner says the result once the results screen is closed, never
	# behind it (sw-nlv4.15, R2).
	room._banner.visible = not outcome.is_empty() and not (is_instance_valid(room.results) and room.results.is_inside_tree() and not room.results.is_queued_for_deletion())
	if not outcome.is_empty():
		var won: bool = outcome["outcome"] == "won"
		if outcome.has("winner"):  # a built-in win condition names its winner
			won = int(outcome["winner"]) == room.player
		var head := "✔ Mission won — " if won else ("✖ Mission lost — " if outcome["outcome"] != "drew" else "Draw — ")
		if not room.ai.is_empty():
			head = "✔ Victory — " if won else ("✖ Defeat — " if outcome["outcome"] != "drew" else "Draw — ")
		var reason := ResultsScreen.reason_for(outcome, room.player, WarRoom._say(String(outcome["key"]), String(outcome["text"])))
		room._banner_text.text = head + reason
		room._banner_text.theme_type_variation = &"HeadingGoodLabel" if won else &"HeadingBadLabel"
		if not room._results_shown and not room.playing():
			room._results_shown = true
			room._open_results("won" if won else ("drew" if outcome["outcome"] == "drew" else "lost"), reason)
