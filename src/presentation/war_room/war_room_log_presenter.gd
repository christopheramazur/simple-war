class_name WarRoomLogPresenter
extends RefCounted
## The war room's log presenter (sw-4upn.10): it reads what this player saw
## happen each turn into the EventFeed, and shows that and the mission's outcome.

## The events that matter (EventFeed.KINDS), by type.
const MATTERS: Dictionary = {&"battle_started": "start", &"battle_resolved": "end", &"squads_lost": "alert", &"commander_defeated": "alert"}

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
		var plot := room.contexts.battle_plot(eid)
		for e: Dictionary in bobs.get("events", []):
			if StringName(e["type"]) == &"zone_captured":
				room.feed.tell(room._log_turn, Words.say("battle.feed", {"battle": room.battle_name(eid),
					"line": ZoneText.captured(e["data"], bobs)}), "", eid, plot)
				continue
			var victim := int((e.get("data", {}) as Dictionary).get("squad", -1))
			if told.has(victim):
				continue
			var line := MapNames.sentence(EventText.battle_line(e, names))
			if not line.is_empty():
				told[victim] = true
				room.feed.tell(room._log_turn, line, "", eid, plot)


## One overworld event: a dialogue to play, a trigger's message, or a line about
## a battle or a hex.
func _tell(e: Dictionary) -> void:
	var type := StringName(e["type"])
	var d: Dictionary = e.get("data", e)
	if type == &"dialogue_started":
		if int(d.get("player", 0)) in [0, room.player]:
			room.queue_dialogue(String(d.get("dialogue", "")))
	elif type in [&"trigger_message", &"mission_ended"]:
		room.feed.tell(room._log_turn, WarRoom._say(String(d.get("key", "")), String(d.get("text", ""))))
	elif EventText.in_feed(type):
		var line := EventText.describe(e, room.client.names, room.player)
		if line.is_empty():
			return
		var eid := int(d.get("engagement", -1))
		var watched := eid >= 0 and room.contexts.focus == eid
		var kind := String(MATTERS.get(type, ""))
		# A repeated production is told again in full ("has 3 rifle squads ready"),
		# worded by the names of the moment the panel is drawn (sw-nlv4.17).
		var render := Callable()
		if type == &"squad_produced" and d.has("tmpl"):
			render = func(n: int) -> String: return EventText.describe(e, room.client.names, room.player, n)
		room.feed.tell(room._log_turn, line, kind, eid, int(d.get("plot", -1)), watched, render)
		if kind == "alert" and not watched:
			SoundDeck.play("note")


## Draws the feed's lines as they are (no new events are read), and says beside
## the panel's title how many are new.
func draw_log() -> void:
	room.feed.seen(room.contexts.focus)
	room._events.show_model(UiPanel.spec("events"), room.feed.model(room.contexts.battles(), float(GameSettings.value("alert_seconds")) <= 0.0))
	if room.layout != null and room.layout.frames != null:
		var n := room.feed.new_count()
		room.layout.frames.set_note("events", Words.count("events.new", n) if n > 0 else "")


## What was told in turn `turn` has been new for long enough.
func grow_old(turn: int) -> void:
	room.feed.seen_until(turn)
	draw_log()


## The event feed (sw-ip8.7): what this player saw happen each turn
## (EventText), trigger messages, and the mission's outcome.
func refresh_log() -> void:
	if room.client.turns_resolved() != room._log_turn:
		room._log_turn = room.client.turns_resolved()
		for e: Dictionary in room._obs().get("events", []):
			_tell(e)
		battle_feed()
		var seconds := float(GameSettings.value("alert_seconds"))
		if room.feed.new_count() > 0 and seconds > 0.0:
			room.get_tree().create_timer(seconds).timeout.connect(grow_old.bind(room._log_turn))
	draw_log()
	var outcome: Dictionary = room._obs().get("outcome", {})
	# The banner says the result once the results screen is closed, never
	# behind it (sw-nlv4.15, R2).
	room._banner.visible = not outcome.is_empty() and not (is_instance_valid(room.results) and room.results.is_inside_tree() and not room.results.is_queued_for_deletion())
	if not outcome.is_empty():
		var won: bool = outcome["outcome"] == "won"
		if outcome.has("winner"):  # a built-in win condition names its winner
			won = int(outcome["winner"]) == room.player
		var result := "won" if won else ("drew" if outcome["outcome"] == "drew" else "lost")
		var reason := ResultsScreen.reason_for(outcome, room.player, WarRoom._say(String(outcome["key"]), String(outcome["text"])))
		var told := "mission" if room.ai.is_empty() else "match"
		room._banner_text.text = Words.say("warroom.over.%s.%s" % [told, result], {"reason": reason})
		room._banner_text.theme_type_variation = {"won": &"HeadingGoodLabel", "lost": &"HeadingBadLabel"}.get(result, &"HeadingLabel")
		if not room._results_shown and not room.playing():
			room._results_shown = true
			room._open_results(result, reason)
