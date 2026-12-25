extends SceneTree
## Sound tour (GDD 08 §8.9): plays real turns in real time and records what a
## player would hear, behind the mix and the limiter. For measuring the mix and
## for judging it without sitting through a match; a headless run makes no
## noise itself.
##
##   hx godot run res://src/presentation/capture/sound_tour.gd -- --out DIR \
##       [--only menu,map,battle,arena] [--seconds 40]
##
## Writes <out>/<section>.wav, and prints how many of each cue were started
## (a cue the limiter held back is not counted).

const SETTINGS := "user://sound_tour_settings.cfg"
const MENU := "res://src/presentation/main_menu/main_menu.tscn"

var _out: String = ""
var _seconds: float = 40.0
var _rec := AudioEffectRecord.new()


func _initialize() -> void:
	var args := CliArgs.read()
	_out = String(args.get("out", ""))
	_seconds = float(args.get("seconds", "40"))
	if _out.is_empty():
		printerr("sound_tour: --out DIR is missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	GameSettings.path = SETTINGS  # the shipped volumes, not the owner's
	GameSettings._loaded_from = ""
	UiLayout.user_dir = "user://sound_tour_layouts"
	_run.call_deferred(String(args.get("only", "menu,map,battle,arena")).split(","))


func _run(sections: PackedStringArray) -> void:
	await process_frame
	UiMotion.still = false  # somebody listens: the recording
	SoundDeck.apply_levels()
	AudioServer.add_bus_effect(0, _rec)
	for s in sections:
		SoundDeck.started = {}
		_rec.set_recording_active(true)
		await call("_" + s)
		_rec.set_recording_active(false)
		var wav := _rec.get_recording()
		if wav != null:
			wav.save_to_wav(_out.path_join(s + ".wav"))
			print("sound_tour: %s %.1f s; %s" % [s, wav.get_length(), SoundDeck.started])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	quit(0)


## The menu and what its buttons, windows and settings sound like.
func _menu() -> void:
	change_scene_to_file(MENU)
	await _secs(3.0)
	var menu := current_scene as MainMenu
	var o := OptionsScreen.open_over(menu)
	await _secs(0.8)
	for i in OptionsScreen.TABS.size():
		(o.find_child("Tabs", true, false) as TabBar).grab_focus()
		o.show_tab(i)
		await _secs(0.35)
	o.close()
	await _secs(0.8)
	for cue: String in ["press", "pick", "on", "off", "select", "order", "radio", "order_off", "note", "refuse", "commit"]:
		SoundDeck.play(cue)
		await _secs(0.6)


## Turns of a skirmish on the overworld, the AI playing both sides.
func _map() -> void:
	var w := _war_room()
	await _secs(1.0)
	await _turns(w, _seconds, func() -> void: pass)


## Turns of a battle, watched in full.
func _battle() -> void:
	var w := _war_room()
	w.turn_seconds = 0.0
	for i in 60:
		if not w.contexts.battles().is_empty():
			break
		w.end_turn_requested.emit()
		await process_frame
	if w.contexts.battles().is_empty():
		print("sound_tour: no battle came about")
		return
	SoundDeck.started = {}
	_rec.set_recording_active(false)
	_rec.set_recording_active(true)  # from here on
	w.turn_seconds = 5.0
	await _turns(w, _seconds, func() -> void:
		var there := w.contexts.battles()
		if not there.is_empty() and w.contexts.focus not in there:
			w.contexts.focus_battle(there[0]))


## A Creature Arena match.
func _arena() -> void:
	change_scene_to_file(MENU)
	await _secs(0.3)
	(current_scene as MainMenu).start_creature_arena()
	await _secs(0.5)
	var a := current_scene as CreatureArena
	if a == null:
		print("sound_tour: no arena")
		return
	a.seed_value = 5
	a.set_format("format_2v2")
	for id: String in ["cragbulk", "sparkhound", "puddlefin"]:
		a.recruit(id)
	a.start_battle()
	var until := Time.get_ticks_msec() + int(_seconds * 1000.0)
	while Time.get_ticks_msec() < until and not a.arena.is_over():
		a.order_everyone({"type": ArenaMatch.AUTO})
		a.fight_turn()
		while a.playing and Time.get_ticks_msec() < until:
			await process_frame
		await _secs(0.4)


func _war_room() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", MainMenu.FACTORY_MAP, 1)
	w.record_match = false
	w.autosave = false
	var old := current_scene
	root.add_child(w)
	current_scene = w
	if old != null:
		old.queue_free()
	w.driver.seat_everyone("profile_utility", 1)
	w.turn_seconds = 5.0
	return w


func _turns(w: WarRoom, seconds: float, before: Callable) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until and w.results == null:
		before.call()
		w.end_turn_requested.emit()
		while w.playing() and Time.get_ticks_msec() < until:
			await process_frame
		await _secs(0.5)


func _secs(t: float) -> void:
	await create_timer(t).timeout
