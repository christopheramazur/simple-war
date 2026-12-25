class_name WarRoomHudPresenter
extends RefCounted
## The war room's HUD presenter (sw-4upn.10): the top bar, the purse, the phase
## banner and the playback side line, projected from the client's observation.
## It holds no state; the host keeps the nodes it writes into.

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


## Overworld playback leaves the side lists open (sw-bafi.9): they show the
## selection as it is now, to inspect, with every planning control disabled
## and the reason on it. The event log waits for the end of the playback. A
## battle's playback keeps the side panels covered and as they were (C1).
func refresh_playback_side() -> void:
	if room.contexts.focus != ViewContexts.OVERWORLD:
		return
	room._refresh_menu()
	room._refresh_commanders()
	room.battle.refresh_panels()
	room._commander_box.locked_reason = WarRoom.PLANNING_ONLY_NOTE
	room._commander_box.show_selection(room.client, room.orders.own_selected(), room.contexts.selected_plot, room.orders.own_detachment(), room.contexts.selected_feature)


## The status line and what the mouse and keys do right now.
func refresh_hud() -> void:
	if room._turn_slider != null:
		room._turn_slider.set_value_no_signal(room.client.turns_resolved() + 1)
	var where := WarRoom._tr("warroom.status.overworld") if room.contexts.focus == ViewContexts.OVERWORLD else room.battle_name(room.contexts.focus)
	# While a turn plays out the bar names that turn, not the one planned next.
	var status := WarRoom._tr("warroom.status.line").format({"turn": room.playback.turn if room.playing() else room.client.turns_resolved() + 1,
		"phase": WarRoom._tr("warroom.status.playing") if room.playing() else room.client.phase_name().capitalize(), "where": where})
	if room.contexts.followed >= 0:
		status += WarRoom._tr("warroom.status.following").format({"name": room.client.names.commander(room.contexts.followed)})
	room._status.text = status
	room._status.tooltip_text = status
	refresh_purse()
	# The bottom line: the last note (a refusal, a save), then the controls.
	room._hud.text = room.hints() if room._hud_note.is_empty() else "%s\n%s" % [room._hud_note, room.hints()]


## The top bar's Value (GDD 08 §8.3): in every context, and while a turn plays
## out what was held when it began, so it never tells the turn's end early. A
## replay view of several players lists each one's.
func refresh_purse() -> void:
	room._purse.text = WarRoom.purse_text(room.shown_obs())
	room._purse.visible = not room._purse.text.is_empty()
	room._purse.tooltip_text = WarRoom._tr("warroom.purse.tip")


## The phase banner: during a reaction window, what the player can and
## can't do (sw-ip8.7).
func refresh_phase_banner() -> void:
	# As wide as fits between the panels beside it.
	room._phase_text.custom_minimum_size.x = clampf(room.size.x - 640.0, 220.0, 600.0)
	var ph := room.client.phase()
	if room.client.outcome().is_empty() and room.deploying_now(room._focused_planner()):
		room._phase_banner.visible = true
		room._phase_text.text = WarRoom._tr(WarRoom.DEPLOY_BANNER_KEY) if room._focused_planner().deploying else WarRoom._tr(WarRoom.ARRIVAL_BANNER_KEY)
		return
	room._phase_banner.visible = ph == PulseClock.Phase.REACTION and room.client.outcome().is_empty()
	if room._phase_banner.visible:
		room._phase_text.text = WarRoom._tr("warroom.banner.reaction")
		room._phase_text.tooltip_text = WarRoom._tr("warroom.banner.reaction.tip")
