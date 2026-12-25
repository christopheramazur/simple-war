class_name BattleReactions
extends RefCounted
## The battle screen's reactions controller (sw-4upn.9, out of war_room.gd):
## the reaction window's opportunities, the radial on the battlefield, the
## reactions queue panel and the reactions sent.
##
## Owns: the reaction queued per opportunity this turn, and the opportunity
## the radial is open for. Reaches the game only through screen.seat.

var screen: BattleScreen
## key(opportunity) -> the reaction queued for it this turn
var reacted: Dictionary = {}
## The opportunity the radial is open for.
var radial_opp: Dictionary = {}


func _init(s: BattleScreen) -> void:
	screen = s


## A new turn: no reaction queued.
func new_turn() -> void:
	reacted = {}


## Own squads with an opportunity in battle eid -> the reaction queued for
## them ("" = none yet). Empty outside the reaction window.
func reactable(eid: int) -> Dictionary:
	var out := {}
	for o: Dictionary in screen.seat.reaction_opportunities():
		if o["engagement"] == eid:
			out[o["squad"]] = reacted.get(key(o), out.get(o["squad"], ""))
	return out


## Own squads with an opportunity in battle eid -> the enemy squads that
## trigger them (all visible: hidden enemies give no opportunity).
func triggers(eid: int) -> Dictionary:
	var out := {}
	for o: Dictionary in screen.seat.reaction_opportunities():
		if o["engagement"] == eid:
			var list: Array = out.get(o["squad"], [])
			if not list.has(o["trigger"]):
				list.append(o["trigger"])
			out[o["squad"]] = list
	return out


static func key(o: Dictionary) -> String:
	return "%d,%d,%d" % [o["engagement"], o["squad"], o["trigger"]]


## Opens the radial on the squad for its opportunity in battle eid.
func open_radial(eid: int, squad: int) -> void:
	for o: Dictionary in screen.seat.reaction_opportunities():
		if o["engagement"] == eid and o["squad"] == squad:
			radial_opp = o
			var sq := screen.squad_obs(eid, squad)
			var at := screen.view.to_view(Vector2(sq.get("x", 0) / ContextView.ONE, sq.get("y", 0) / ContextView.ONE))
			screen.radial.open(at, o["reactions"], reacted.get(key(o), ""))
			return


func on_reaction_chosen(r: String) -> void:
	react(radial_opp, r)


## Sends reaction r for opportunity o (refused while a turn plays out).
func react(o: Dictionary, r: String) -> void:
	if o.is_empty() or screen.refused_in_playback():
		return
	var err := screen.seat.submit_reaction(o["engagement"], o["squad"], r, o["trigger"])
	if err.is_empty():
		reacted[key(o)] = r
	screen.noted.emit("reaction %s for squad %d in %s%s" % [r, int(o["squad"]) & 0xffff, screen.seat.battle_name(o["engagement"]),
		"" if err.is_empty() else " - refused: %s" % err])
	screen.refresh_requested.emit()


## The reaction queue: every opportunity across battles, scrollable.
func refresh_panel(box: Container) -> void:
	BattleScreen.clear(box)
	var opps := screen.seat.reaction_opportunities()
	if opps.is_empty():
		return
	box.add_child(screen.title("Reactions (%d)" % opps.size()))
	for o: Dictionary in opps:
		var line := VBoxContainer.new()
		var head := Button.new()
		var queued: String = reacted.get(key(o), "")
		head.text = tr("battle.reaction.row").format({"squad": screen.squad_name(o["engagement"], o["squad"]),
			"foe": MapNames.within(screen.squad_name(o["engagement"], o["trigger"])), "battle": screen.seat.battle_name(o["engagement"]),
			"queued": "" if queued.is_empty() else "  ✓ " + queued.capitalize()})
		head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.flat = true
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.pressed.connect(jump_to_reaction.bind(o))
		line.add_child(head)
		var row := HFlowContainer.new()
		for r: String in o["reactions"]:
			var b := Button.new()
			b.text = "%s %s" % [ReactionRadial.glyph(r), r.capitalize()]
			b.toggle_mode = true
			b.button_pressed = r == queued
			if screen.is_playing():
				b.disabled = true
				b.tooltip_text = BattleScreen.PLANNING_ONLY_NOTE
			b.pressed.connect(react.bind(o, r))
			row.add_child(b)
		line.add_child(row)
		box.add_child(line)


## Focuses the opportunity's battle, selects its squad and opens the radial.
func jump_to_reaction(o: Dictionary) -> void:
	screen.focus_requested.emit(o["engagement"])
	screen.planning.planner(o["engagement"]).select([o["squad"]])
	open_radial.call_deferred(o["engagement"], o["squad"])
