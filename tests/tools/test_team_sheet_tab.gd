extends GutTest
## The War Data panel's Team sheets tab (sw-4upn.12): it lists the package's
## sheets, edits one through the shared TeamSheetForm, and Apply writes the
## loadouts back into the package in the file's own shape (a list aligned with
## "team", left out when nothing is brought). A package without sheets shows
## the empty state. Edits run on a copy of the arena package in user://, beside
## a copy of core (arena depends on it; the editor finds it in the same folder).

const ARENA := "res://data/packages/arena"
const ROOT := "user://test_pkg_arena_sheets"
const COPY := "user://test_pkg_arena_sheets/arena"
const CORE := "res://data/packages/core"


func before_each() -> void:
	_remove(ROOT)
	_copy(CORE, ROOT.path_join("core"))
	_copy(ARENA, COPY)


func after_all() -> void:
	_remove(ROOT)


func _copy(from: String, to: String) -> void:
	_remove(to)
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	for f in d.get_files():
		if not f.ends_with(".import"):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy(from.path_join(sub), to.path_join(sub))


func _remove(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _panel(dir := COPY) -> WarDataPanel:
	var p := WarDataPanel.new()
	p.package_dir = dir
	add_child_autofree(p)
	return p


func _def(p: WarDataPanel, id: String) -> Dictionary:
	var f := FileAccess.open(COPY.path_join("defs/teams.json"), FileAccess.READ)
	var file: Dictionary = JSON.parse_string(f.get_as_text())
	for def: Dictionary in file["templates"]:
		if def["id"] == id:
			return def
	return {}


## A learnable ability of cindermole beyond its defaults (the first place's
## creature on the starter sheet).
func _spare(p: WarDataPanel) -> String:
	var live := BattleCatalog.new(p.model.loader)
	for a: String in live.learnable("cindermole"):
		if not live.default_loadout("cindermole").has(a):
			return a
	return ""


func test_the_arena_package_opens_with_its_core() -> void:
	var e := PackageEditor.open(COPY)
	assert_eq(e.errors, PackedStringArray(), "no missing dependency")
	assert_true(e.ids_of("team_sheet").has("team_starter"), "the package's own sheets")
	assert_false(e.ids_of("weapon").has("old_revolver"), "core's templates are context, not listed")


func test_the_tab_lists_the_sheets_and_opens_one() -> void:
	var p := _panel()
	assert_eq(p._sheets.item_count, PackageEditor.open(COPY).ids_of("team_sheet").size(), "one entry per sheet")
	assert_false(p._sheet_empty.visible)
	p.open_team_sheet("team_starter")
	assert_true(p._sheet_form.visible)
	assert_eq(p._sheet_id, "team_starter")
	assert_eq((p._sheet_form.find_child("SheetName", true, false) as LineEdit).text,
		String(p.model.templates.values_of("team_starter")["name"]))
	assert_eq(Array(p._sheet_form.sheet()["team"]), _def(p, "team_starter")["values"]["team"],
		"the whole team as written in the file, not the catalog's roster-filtered one")


func test_apply_writes_the_loadouts_back_in_the_file_shape() -> void:
	var p := _panel()
	var spare := _spare(p)
	assert_ne(spare, "")
	p.open_team_sheet("team_starter")
	(p._sheet_form.find_child("Loadout_0", true, false) as Button).pressed.emit()
	var picker: LoadoutPicker = p._sheet_form.find_child("RowLoadout", true, false)
	(picker.find_child("Learn_" + spare, true, false) as CheckBox).button_pressed = true
	assert_eq(p._sheet_form.sheet()["loadouts"][0], PackedStringArray([spare]))
	assert_eq(p.apply_team_sheet(), PackedStringArray(), "the copy stays valid")
	var def := _def(p, "team_starter")
	var team: Array = def["values"]["team"]
	var los: Array = def["values"]["loadouts"]
	assert_eq(los.size(), team.size(), "one loadout per place, aligned")
	assert_eq(los[0]["abilities"], [spare], "the tick is on disk")
	for i in team.size():
		if i > 0:
			assert_true((los[i]["abilities"] as Array).is_empty(), "the others stay empty")
	var cat := BattleCatalog.new(PackageEditor.open(COPY).loader)
	for s: Dictionary in cat.team_sheets():
		if s["id"] == "team_starter":
			assert_eq(s["loadouts"][0], PackedStringArray([spare]), "and the catalog reads it back")


func test_apply_leaves_the_loadouts_out_when_nothing_is_brought() -> void:
	var p := _panel()
	p.open_team_sheet("team_wall")
	assert_eq(p.apply_team_sheet(), PackedStringArray())
	var def := _def(p, "team_wall")
	assert_false((def["values"] as Dictionary).has("loadouts"), "no key at all")
	assert_eq((def["values"] as Dictionary).get("handler", ""), p.model.templates.values_of("team_wall").get("handler", ""),
		"what was not edited is untouched")


func test_a_package_without_sheets_says_so() -> void:
	var p := _panel(CORE)
	assert_eq(p._sheets.item_count, 0)
	assert_true(p._sheet_empty.visible, "the empty state points at the Template tab")
	assert_false(p._sheet_form.visible)
	assert_eq(p.apply_team_sheet(), PackedStringArray(), "with nothing open, Apply does nothing")