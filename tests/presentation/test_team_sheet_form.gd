extends GutTest
## The shared team-sheet form and loadout picker (sw-4upn.12): the form
## reads a saved sheet and writes it back in BattleCatalog.team_sheets()'s
## shape, a place edit keeps "team" and "loadouts" aligned, the picker shows
## the place's creature with a box per learnable ability, and a past-the-cap
## pick is refused with the catalog's reason (what was taken stands).

const CREATURE := "cindermole"


func _form() -> TeamSheetForm:
	var f := TeamSheetForm.new()
	f.bind(BattleCatalog.arena())
	add_child_autofree(f)
	return f


func _sheet(id: String = "team_starter") -> Dictionary:
	for s: Dictionary in BattleCatalog.arena().team_sheets():
		if s["id"] == id:
			return s
	return {}


func test_the_form_reads_a_saved_sheet_back_in_the_catalog_shape() -> void:
	var f := _form()
	var s := _sheet()
	f.set_sheet(s)
	for n: String in ["SheetName", "SheetText", "SheetFormat", "SheetHandler", "RowLoadout"]:
		assert_not_null(f.find_child(n, true, false), n)
	for i in TeamSheetForm.PLACES:
		assert_not_null(f.find_child("Pick_%d" % i, true, false), "Place_%d" % i)
		assert_not_null(f.find_child("Loadout_%d" % i, true, false))
	var out := f.sheet()
	assert_eq(out["id"], "team_starter")
	assert_eq(out["name"], s["name"])
	assert_eq(out["text"], s["text"])
	assert_eq(out["team"], s["team"], "the places come back as they went in")
	assert_eq(out["format"], s["format"])
	assert_eq(out["handler"], s["handler"])
	assert_eq((out["loadouts"] as Array).size(), (out["team"] as PackedStringArray).size(), "one loadout per place")


func test_a_place_edit_moves_the_creature_and_emits_changed() -> void:
	var f := _form()
	f.set_sheet(_sheet())
	watch_signals(f)
	var pick := f.find_child("Pick_1", true, false) as OptionButton
	for i in pick.item_count:
		if String(pick.get_item_metadata(i)) == "glintwing":
			pick.select(i)
			pick.item_selected.emit(i)  # a click, which select() does not emit
	assert_signal_emitted(f, "changed")
	var out := f.sheet()
	assert_eq(out["team"][1], "glintwing", "the place holds the new creature")
	assert_eq((out["loadouts"] as Array).size(), (out["team"] as PackedStringArray).size(), "still aligned")


func test_the_loadout_row_shows_the_places_creature_and_takes_a_pick() -> void:
	var f := _form()
	var live := BattleCatalog.arena()
	var learn := live.learnable(CREATURE)
	f.set_sheet(_sheet())
	(f.find_child("Loadout_0", true, false) as Button).pressed.emit()
	var picker := f.find_child("RowLoadout", true, false) as LoadoutPicker
	assert_true(picker.visible, "the row opens")
	assert_string_contains((f.find_child("RowHead", true, false) as Label).text, "Cindermole", "whose loadout it is")
	for aid: String in learn:
		assert_not_null(picker.find_child("Learn_" + aid, true, false), "a box for %s" % aid)
		assert_not_null(picker.find_child("Terms_" + aid, true, false), "and its terms")
	assert_eq((picker.find_child("LoadoutHead", true, false) as Label).text, "Battle loadout: 0 of 4", "the starter sheet brings defaults")
	var last := learn[learn.size() - 1]
	watch_signals(f)
	(picker.find_child("Learn_" + last, true, false) as CheckBox).button_pressed = true
	assert_signal_emitted(f, "changed")
	assert_eq(f.sheet()["loadouts"][0], PackedStringArray([last]), "the tick is taken")
	(picker.find_child("Learn_" + last, true, false) as CheckBox).button_pressed = false
	assert_true(f.sheet()["loadouts"][0].is_empty(), "and unticked")


func test_a_past_the_cap_pick_is_refused_with_the_catalog_reason() -> void:
	var f := _form()
	var live := BattleCatalog.arena()
	var learn := live.learnable(CREATURE)
	assert_gt(learn.size(), DataSchema.LOADOUT_MAX, "cindermole can learn past the cap")
	var s := _sheet()
	s["loadouts"][0] = PackedStringArray(learn.slice(0, DataSchema.LOADOUT_MAX))
	f.set_sheet(s)
	(f.find_child("Loadout_0", true, false) as Button).pressed.emit()
	var picker := f.find_child("RowLoadout", true, false) as LoadoutPicker
	var fifth := ""
	for a: String in learn:
		if not (s["loadouts"][0] as PackedStringArray).has(a):
			fifth = a
	(picker.find_child("Learn_" + fifth, true, false) as CheckBox).button_pressed = true
	assert_string_contains((picker.find_child("LoadoutNote", true, false) as Label).text, "at most", "the catalog's reason")
	assert_eq(f.sheet()["loadouts"][0], PackedStringArray(learn.slice(0, DataSchema.LOADOUT_MAX)), "what was taken stands")
	assert_false((picker.find_child("Learn_" + fifth, true, false) as CheckBox).button_pressed, "the box snaps back unticked")


func test_clearing_a_place_drops_its_loadout_and_stays_aligned() -> void:
	var f := _form()
	var s := _sheet()
	s["loadouts"][0] = PackedStringArray([BattleCatalog.arena().learnable(CREATURE)[0]])
	f.set_sheet(s)
	assert_eq(f.sheet()["team"][0], CREATURE)
	var pick := f.find_child("Pick_0", true, false) as OptionButton
	for i in pick.item_count:
		if String(pick.get_item_metadata(i)).is_empty():
			pick.select(i)
			pick.item_selected.emit(i)
			break
	var out := f.sheet()
	assert_eq(out["team"][0], "tidewisp", "place 0 is empty, the rest move up")
	assert_eq((out["loadouts"] as Array).size(), (out["team"] as PackedStringArray).size(), "the dropped place's loadout goes with it")


func test_the_picker_head_carries_its_tail_words() -> void:
	var p := LoadoutPicker.new()
	p.catalog = BattleCatalog.arena()
	p.head_tail = "tick up to %d; fighting freely tries them in this order" % DataSchema.LOADOUT_MAX
	add_child_autofree(p)
	p.show_for(CREATURE, PackedStringArray())
	assert_eq((p.find_child("LoadoutHead", true, false) as Label).text,
		"Battle loadout: 0 of %d (tick up to %d; fighting freely tries them in this order)" % [DataSchema.LOADOUT_MAX, DataSchema.LOADOUT_MAX],
		"the arena's head, word for word")