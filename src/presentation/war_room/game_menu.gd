class_name GameMenu
extends RefCounted
## The war room's game menu (sw-nlv4.1, GDD 08 §8.3 and §8.5): Esc on the
## overworld, or the top bar's Menu button. It holds what is used now and
## then (save, controls, options, leaving), so the side panel's footer no
## longer carries a save field and four buttons. It holds no state: it calls
## the room's public methods and shows what they return.

## The menu's width at base resolution (GDD 08 §8.2: dialogs 440-640 px).
const WIDTH := 440.0


## Builds the menu for `room` (open it with room.ui.open or ui.toggle).
static func window(room: WarRoom) -> UiWindow:
	var w := UiWindow.new()
	w.id = &"game_menu"
	var col := w.dialog(WIDTH)
	col.add_child(UiTheme.label("Menu", "TitleLabel"))
	# Save: an optional name, then Save; the result shows under it.
	col.add_child(UiTheme.label("Save the game", "AccentLabel"))
	var row := HBoxContainer.new()
	row.theme_type_variation = &"MenuGap"
	var slot := LineEdit.new()
	slot.name = "SaveName"
	slot.placeholder_text = "Name (optional)"
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.custom_minimum_size.y = 36
	row.add_child(slot)
	var save := Button.new()
	save.name = "Save"
	save.text = "Save"
	save.custom_minimum_size = Vector2(96, 36)
	row.add_child(save)
	col.add_child(row)
	var said := UiTheme.label("Load it later from the main menu (Load game).", "SmallDimLabel", true)
	said.name = "Said"
	col.add_child(said)
	var why := save_blocked(room)
	slot.editable = why.is_empty()
	save.disabled = not why.is_empty()
	save.tooltip_text = why if not why.is_empty() else "Save the game as it is now"
	if not why.is_empty():
		said.text = why
	var do_save := func(_t: String = "") -> void:
		if save.disabled:
			return
		var path := room.save_game(slot.text)
		said.text = ("Saved as \"%s\"." % path.get_file().get_basename()) if not path.is_empty() else ("Could not save: %s" % MatchDriver.last_error)
	save.pressed.connect(do_save)
	slot.text_submitted.connect(do_save)
	# Reference and settings: each replaces the menu (no modal over a modal).
	var controls := _wide("Controls", "Every key and button, by task")
	controls.name = "Controls"
	controls.pressed.connect(func() -> void:
		w.close()
		room.toggle_help())
	col.add_child(controls)
	var options := _wide("Options", "Display, turn playback, colours")
	options.name = "Options"
	options.pressed.connect(func() -> void:
		w.close()
		room.open_options())
	col.add_child(options)
	var arrange := _wide(KeyBindings.fill("Arrange panels ({key.arrange_panels})"), "Move, resize and group the panels over the map")
	arrange.name = "ArrangePanels"
	arrange.pressed.connect(func() -> void:
		w.close()
		room.toggle_arranging())
	col.add_child(arrange)
	var resume := w.add_action("Resume", w.close, "Resume")
	if room.has_main_menu():
		w.add_action("Main menu", room.to_main_menu, "MainMenu")
	w.focus_target = resume
	return w


## Why saving is not possible now ("" when it is).
static func save_blocked(room: WarRoom) -> String:
	if room.replay != null:
		return "A replay can't be saved."
	if room.playing():
		return "Wait for the turn to finish playing out."
	return ""


static func _wide(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.custom_minimum_size.y = 36
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b
