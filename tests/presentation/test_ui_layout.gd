extends GutTest
## Screen layouts as data (sw-ijp.3): the war room's panels are placed by
## data/ui/layouts/war_room.json, a player's own layout can move them, and
## a broken layout is refused with reasons.

const ROOM := "res://src/presentation/war_room/war_room.tscn"
const SETTINGS := "user://test_settings_layout.cfg"
const USER_DIR := "user://test_ui_layouts"


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS
	UiLayout.user_dir = USER_DIR
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	DirAccess.remove_absolute(USER_DIR + "/war_room.json")


func after_all() -> void:
	DirAccess.remove_absolute(USER_DIR + "/war_room.json")
	DirAccess.remove_absolute(USER_DIR)
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	UiLayout.user_dir = "user://ui_layouts"


func _room() -> WarRoom:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	add_child_autofree(w)
	return w


func _panels(ids: Array) -> Dictionary:
	var out := {}
	for id: String in ids:
		var c := Label.new()
		c.name = id
		out[id] = c
	return out


func test_the_war_room_is_laid_out_from_its_file() -> void:
	var w := _room()
	assert_eq(w.layout.source, "res://data/ui/layouts/war_room.json")
	var fr := w.layout.frames
	assert_not_null(fr, "the war room's panels float over the view (GDD 08 §8.3a)")
	assert_eq(fr.frame_of("battles").id(), "battles")
	assert_true(fr.frame("battles").is_ancestor_of(w._battles))
	assert_true(fr.frame("events").is_ancestor_of(w._events), "events have their own panel")
	assert_true(fr.frame("selection").is_ancestor_of(w._selection))
	assert_true(fr.frame("squad").is_ancestor_of(w._battle_box))
	assert_true(w.layout.regions["stage"].is_ancestor_of(w._end_button), "End turn is in the top bar (GDD 08 §8.3)")
	assert_true(w.layout.regions["stage"].is_ancestor_of(fr), "the panels sit over the stage")
	await wait_process_frames(1)
	var stage: Control = w.layout.regions["stage"]
	assert_almost_eq(stage.size.x, w.size.x, 1.0, "the view has the whole width")
	w._refresh()
	assert_false(fr.frame("squad").visible, "the squad panel waits for a battle")


## A title that is a key of locales/en.csv must have its words there.
func test_every_shipped_frame_has_a_title_in_words() -> void:
	for f in DirAccess.get_files_at("res://data/ui/layouts"):
		if not f.ends_with(".json"):
			continue
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui/layouts/" + f))
		for fd: Dictionary in data.get("frames", []):
			for page: Dictionary in fd.get("pages", [fd]):
				var title := String(page.get("title", ""))
				assert_false(title.is_empty(), "%s: %s has a title" % [f, fd["id"]])
				assert_false(Words.say(title).contains("."), "%s: '%s' is said in words" % [f, title])


func test_a_players_layout_moves_panels() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui/layouts/war_room.json"))
	# The player grouped Events into Battles as a tab.
	var frames: Array = data["frames"]
	var events: Dictionary = frames.filter(func(f: Dictionary) -> bool: return f["id"] == "events")[0]
	var battles: Dictionary = frames.filter(func(f: Dictionary) -> bool: return f["id"] == "battles")[0]
	frames.erase(events)
	battles["pages"] = [{"title": "Battles", "panels": battles["panels"]}, {"title": "Events", "panels": events["panels"]}]
	battles.erase("panels")
	battles.erase("title")
	var f := FileAccess.open(USER_DIR + "/war_room.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	var w := _room()
	assert_eq(w.layout.source, USER_DIR + "/war_room.json")
	assert_eq(w.layout.frames.frame_of("events").id(), "battles", "events now a tab of the battles panel")
	assert_true(w.layout.frames.frame("battles").is_ancestor_of(w._events))


func _saved(data: Dictionary) -> void:
	var f := FileAccess.open(USER_DIR + "/war_room.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()


func _shipped_frame(id: String) -> Dictionary:
	return (UiLayout.shipped("war_room")["frames"] as Array).filter(func(f: Dictionary) -> bool: return f["id"] == id)[0]


## An update may move panels, resize them or add one: a player who folded one
## panel keeps that fold and gets the rest.
func test_only_what_the_player_changed_is_theirs() -> void:
	_saved({"id": "war_room", "frames": [{"id": "events", "folded": true}, {"id": "gone", "folded": true}]})
	var w := _room()
	assert_eq(w.layout.source, USER_DIR + "/war_room.json")
	var fr := w.layout.frames
	assert_true(fr.frame("events").is_folded())
	assert_eq(fr.frame("events").spec["at"], _shipped_frame("events")["at"], "where the game puts it")
	assert_null(fr.frame("gone"), "a frame the game no longer has")
	assert_eq(fr.frames.size(), (UiLayout.shipped("war_room")["frames"] as Array).size(), "no panel is lost")


## A layout saved by an earlier version, whole, before there was a minimap (and
## with a panel there no longer is): the player's panels stay where they put
## them, and the minimap goes where there is room.
func test_a_layout_from_before_a_panel_existed_keeps_its_places() -> void:
	_saved({"id": "war_room", "row": [{"id": "stage", "kind": "stage", "layers": ["map"]}], "frames": [
		{"id": "commanders", "pages": [{"title": "Commanders", "panels": ["commanders"]}], "corner": "top_left", "at": [8, 52], "size": [232, 200], "views": ["overworld"]},
		{"id": "squad", "pages": [{"title": "Squad", "panels": ["battle_panel"]}], "corner": "top_left", "at": [8, 52], "size": [296, 440], "views": ["battle"], "folded": true},
		{"id": "events", "pages": [{"title": "Events", "panels": ["old_alerts", "events"]}], "corner": "bottom_left", "at": [8, 36], "size": [300, 176]},
		{"id": "battles", "pages": [{"title": "Battles", "panels": ["battles"]}], "corner": "top_right", "at": [0, 40], "size": [256, 200]},
		{"id": "selection", "pages": [{"title": "Selection", "panels": ["commander"]}], "corner": "bottom_right", "at": [0, 216], "size": [280, 264], "views": ["overworld"], "after": ""},
		{"id": "orders", "pages": [{"title": "Orders", "panels": ["orders", "reactions"]}], "corner": "bottom_right", "at": [0, 64], "size": [280, 152]},
		{"id": "replay", "pages": [{"title": "Replay", "panels": ["replay_controls"]}], "corner": "bottom_right", "at": [8, 36], "size": [440, 64]}]})
	var w := _room()
	assert_eq(w.layout.source, USER_DIR + "/war_room.json")
	var fr := w.layout.frames
	assert_eq(fr.frame("selection").spec["at"], [0.0, 216.0], "theirs")
	assert_true(fr.frame("squad").is_folded())
	assert_eq(fr.frame_of("minimap").id(), "minimap", "the new panel is there")
	assert_true(w.layout.regions["stage"].is_ancestor_of(w._top_bar), "the rest of the screen is the game's")
	var room := Vector2(1280, 720)
	var on_map := fr.frames.map(func(f: UiFrame) -> Dictionary: return f.spec).filter(func(s: Dictionary) -> bool:
		return (s.get("views", []) as Array).is_empty() or (s["views"] as Array).has("overworld"))
	var boxes := UiFrames.boxes(on_map, room)
	assert_true(Rect2(Vector2.ZERO, room).encloses(boxes["minimap"]), str(boxes["minimap"]))
	for id: String in boxes:
		assert_true(id == "minimap" or not (boxes["minimap"] as Rect2).intersects(boxes[id]), "the minimap does not lie on %s" % id)


func test_saving_writes_only_the_changes_and_none_when_undone() -> void:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	w.use_settings = true
	add_child_autofree(w)
	var path := USER_DIR + "/war_room.json"
	w.layout.frames.frame("selection").set_folded(true)
	assert_eq(JSON.parse_string(FileAccess.get_file_as_string(path)), {"id": "war_room", "frames": [{"id": "selection", "folded": true}]})
	w.layout.frames.frame("selection").set_folded(false)
	assert_false(FileAccess.file_exists(path), "as shipped again: nothing to keep")


## A whole layout of the player's own still replaces the shipped one, unless a
## panel would be lost.
func test_a_whole_layout_replaces_the_shipped_one() -> void:
	var data := UiLayout.shipped("war_room")
	data["whole"] = true
	_saved(data)
	assert_eq(UiLayout.spec("war_room", _war_room_panels())["source"], USER_DIR + "/war_room.json")
	(data["frames"] as Array).remove_at(0)
	_saved(data)
	assert_eq(UiLayout.spec("war_room", _war_room_panels())["source"], "res://data/ui/layouts/war_room.json", "the shipped layout, so no panel is lost")


func _war_room_panels() -> Array:
	return _room().layout.frames.panels.keys()


func test_a_broken_players_layout_falls_back_to_the_shipped_one() -> void:
	var f := FileAccess.open(USER_DIR + "/war_room.json", FileAccess.WRITE)
	f.store_string("{\"row\": [{\"id\": \"x\", \"kind\": \"column\", \"scroll\": [\"no_such_panel\"]}]}")
	f.close()
	var w := _room()
	assert_eq(w.layout.source, "res://data/ui/layouts/war_room.json")


func test_validation_says_what_is_wrong() -> void:
	var ids := ["a", "b"]
	assert_eq(UiLayout.validate({"row": [{"id": "c", "kind": "column", "scroll": ["a"], "footer": ["b"]}]}, ids).size(), 0)
	var errs := "\n".join(UiLayout.validate({"row": [
		{"id": "c", "kind": "column", "scroll": ["a", "zz"], "colour": 1},
		{"id": "c", "kind": "stage", "layers": [{"id": "a", "anchor": "middle"}]},
		{"id": "d", "kind": "grid"}]}, ids))
	assert_string_contains(errs, "no panel 'zz'")
	assert_string_contains(errs, "unknown key 'colour'")
	assert_string_contains(errs, "unique ('c')")
	assert_string_contains(errs, "placed twice")
	assert_string_contains(errs, "unknown anchor 'middle'")
	assert_string_contains(errs, "kind must be")
	assert_eq(UiLayout.validate([], ids).size(), 1)


func test_build_places_skips_and_keeps_the_rest() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var panels := _panels(["a", "b", "c"])
	panels["gone"] = null
	var lay := UiLayout.build({"row": [
		{"id": "left", "kind": "column", "width": 100, "scroll": ["a", "gone"], "footer": ["b"], "views": ["battle"]},
		{"id": "stage", "kind": "stage", "layers": []}]}, panels, host)
	assert_true(lay.regions["left"].is_ancestor_of(panels["a"]))
	assert_true(lay.regions["left"].is_ancestor_of(panels["b"]))
	assert_false(panels["c"].is_visible_in_tree(), "left out: kept, hidden")
	assert_true(host.is_ancestor_of(panels["c"]))
	lay.set_view("overworld")
	assert_false(lay.regions["left"].visible)
	lay.set_view("battle")
	assert_true(lay.regions["left"].visible)


func test_a_column_keeps_its_width_whatever_it_shows() -> void:
	# sw-7m6: a wide panel must not widen its column, or the stage shifts
	# under the cursor and a hover flickers on and off.
	var host := Control.new()
	add_child_autofree(host)
	var panels := _panels(["a"])
	var lay := UiLayout.build({"row": [
		{"id": "left", "kind": "column", "width": 100, "scroll": ["a"]},
		{"id": "stage", "kind": "stage", "layers": []}]}, panels, host)
	var col: Control = lay.regions["left"]
	var before := col.get_combined_minimum_size().x
	(panels["a"] as Label).custom_minimum_size.x = 600
	assert_eq(col.get_combined_minimum_size().x, before, "the column's width is the layout's, not its content's")


func test_the_squad_panel_does_not_grow_for_a_squad_card() -> void:
	var w := _room()
	var frame := w.layout.frames.frame("squad")
	var before := frame.spec_size().x
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := BattleSession.create(l.templates, l.data_hash, "duel_crossroads", 11)
	var q: Dictionary = s.observe(1)["squads"][0]
	w.layout.set_view("battle")
	w._battle_box.show_battle("T", s.observe(1), q, s.inspect(1, q["id"]), 1, 10)
	await wait_process_frames(2)
	assert_eq(frame.size.x, before, "showing a card keeps the panel's width")
	var widest := 0.0
	for c: Node in w._battle_box.find_children("*", "Control", true, false):
		widest = maxf(widest, (c as Control).get_combined_minimum_size().x)
	var room := (w._battle_box as Control).get_parent_control().size.x
	assert_true(room <= 0.0 or widest <= room + 0.5, "the card fits the panel (widest %d, room %d)" % [widest, room])


## A panel folds to its title; with the player's settings the fold is
## saved and outlasts the room.
func test_a_folded_panel_is_remembered() -> void:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	w.use_settings = true
	add_child_autofree(w)
	w.layout.frames.frame("events").set_folded(true)
	assert_true(FileAccess.file_exists(USER_DIR + "/war_room.json"))
	var again: WarRoom = load(ROOM).instantiate()
	again.record_match = false
	add_child_autofree(again)
	assert_true(again.layout.frames.frame("events").is_folded(), "remembered")
	again.layout.reset_frames()
	assert_false(again.layout.frames.frame("events").is_folded(), "Reset puts it back as shipped")


## sw-nlv4.3: the squad card column folds for a narrow window so the battle
## view gets the width; a squad's card opens it unless the player folded it.
func test_the_card_column_folds_and_reveals() -> void:
	UiLayout.folded.erase("left")
	UiLayout.chosen.erase("left")
	var host := Control.new()
	add_child_autofree(host)
	var lay := UiLayout.build({"row": [
		{"id": "left", "kind": "column", "width": 100, "scroll": ["a"], "views": ["battle"], "collapse": true, "collapse_title": "card"},
		{"id": "stage", "kind": "stage", "layers": []}]}, _panels(["a"]), host)
	lay.set_folded("left", true)
	lay.set_view("battle")
	var col: Control = lay.regions["left"]
	var strip := col.get_parent().find_child("LeftFold", false, false) as Button
	assert_not_null(strip, "a fold strip beside the column")
	assert_false(col.visible, "folded")
	assert_true(strip.visible)
	lay.reveal("left")
	assert_true(col.visible, "a card reveals a column the layout folded")
	strip.button_pressed = false  # the player folds it
	assert_false(col.visible)
	lay.reveal("left")
	assert_false(col.visible, "the player's choice stands")
	lay.set_view("overworld")
	assert_false(strip.visible, "no strip outside its view")
	UiLayout.folded.erase("left")
	UiLayout.chosen.erase("left")


## F10 (the arrange_panels action) arranges; Esc ends it; the view's keys
## pause meanwhile (GDD 08 §8.3a).
func test_the_arrange_key_reaches_the_war_rooms_panels() -> void:
	var w := _room()
	var a: GUIDEAction = w.keys.actions[&"arrange_panels"]
	a.just_triggered.emit()
	a.completed.emit()
	assert_true(w.arranging_panels(), "a tap of F10 arranges")
	assert_false(w._keys_free(), "the view's keys pause")
	w.keys.actions[&"cancel"].triggered.emit()
	assert_false(w.arranging_panels(), "Esc ends it")
	assert_true(w._keys_free())
