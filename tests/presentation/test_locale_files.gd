extends GutTest
## Locale data (sw-ll4.9.1): the English strings that used to sit in code
## as fallback tables live in locales/en.csv, registered in project.godot
## [internationalization] and loaded at startup. These tests check that the
## file loads under the test runner, that every row resolves through
## TranslationServer to its string, and that the call sites (Glossary,
## RulesText) still render the English they rendered before.

const CSV := "res://locales/en.csv"
## Keys that were in the removed const EN tables (glossary.gd, rules_text.gd)
## and the ledger source table: each must be in the file with its old text.
const FORMER := {
	"glossary.see": "See also: {terms}",
	"glossary.value.bad_hit": "({hp} HP)",
	"activity.engaged": "Firing at {target}",
	"hold.reloading": "Reloading ({n} ticks left)",
	"hold.moving_to_fire": "Moving to its firing position",
	"fx.damage": "Deals {amount} {damage_type} damage",
	"fx.event_one.casualty": "casualty",
	"fx.when.accumulator": "Every {threshold} {event}: {text}",
	"ab.or": " or ",
	"stat.unit.hp": "Max HP",
	"stat.defense.resist_pct.kinetic": "Kinetic Resistance",
	"ledger.source.drift": "Drift toward rest",
	"ledger.source.effect_capacity": "Capacity change",
	"ledger.prefix.legend": "Legend: {name}",
	"ledger.prefix.ability": "Ability: {name}",
	"ledger.prefix.effect": "Effect: {name}",
}

var _locale := ""


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_each() -> void:
	TranslationServer.set_locale(_locale)


## Every (key, text) row of the CSV, header skipped.
func _rows() -> Array:
	var f := FileAccess.open(CSV, FileAccess.READ)
	assert_not_null(f, "locales/en.csv opens")
	var out: Array = []
	if f == null:
		return out
	var header := f.get_csv_line()
	assert_eq(Array(header), ["keys", "en"], "header is keys,en")
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() == 2 and not row[0].is_empty():
			out.append([row[0], row[1]])
	return out


## `{key.follow}` in a text, of the locale file or the code, is the player's
## key for that action (KeyBindings.fill): some screen must bind it.
func test_every_key_a_text_names_is_an_action() -> void:
	var known := {}
	var planning := PlanningInput.new()
	for set: Object in [DefaultKeys.war_room(), DefaultKeys.arena(), DefaultKeys.arena_commands(), DefaultKeys.replay(), DefaultKeys.workshop(), planning]:
		known.merge(set.get(&"actions"))
	planning.free()
	var named := RegEx.create_from_string("\\{key\\.([^}]*)\\}")
	var fixed := RegEx.create_from_string("\\((Space|Esc|Tab|F10|[A-Z])\\)")
	for row: Array in _rows():
		for m in named.search_all(row[1]):
			assert_true(known.has(StringName(m.get_string(1))), "%s: no action %s" % [row[0], m.get_string(1)])
		if not String(row[0]).begins_with("options."):  # Esc always closes a window
			assert_null(fixed.search(row[1]), "%s names a key the player may have moved: %s" % row)
	var in_code := RegEx.create_from_string("\\{key\\.([a-z_0-9]+)\\}")
	var found := 0
	for path: String in _scripts("res://src"):
		for m in in_code.search_all(FileAccess.get_file_as_string(path)):
			found += 1
			assert_true(known.has(StringName(m.get_string(1))), "%s: no action %s" % [path, m.get_string(1)])
	assert_gt(found, 0)


static func _scripts(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out


func test_csv_loads_at_startup() -> void:
	assert_eq(TranslationServer.translate("glossary.see"), "See also: {terms}",
		"the translation registered in project.godot is live under the test runner")


func test_csv_has_every_former_key_with_its_text() -> void:
	var rows := {}
	for r: Array in _rows():
		rows[r[0]] = r[1]
	for key: String in FORMER:
		assert_true(rows.has(key), "%s is in en.csv" % key)
		assert_eq(rows.get(key, ""), FORMER[key], "%s text" % key)
	assert_gte(rows.size(), 139, "every former table entry is a row")


func test_every_row_is_one_key_and_one_text() -> void:
	## A comma outside quotes cuts the text short on screen without an error.
	var f := FileAccess.open(CSV, FileAccess.READ)
	var seen := {}
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() == 1 and row[0].is_empty():
			continue
		assert_eq(row.size(), 2, "one text: %s" % ",".join(row))
		assert_false(seen.has(row[0]), "%s is there once" % row[0])
		seen[row[0]] = true


func test_every_row_resolves_through_translation_server() -> void:
	var rows := _rows()
	assert_gt(rows.size(), 0, "the CSV has rows")
	for r: Array in rows:
		assert_eq(String(TranslationServer.translate(r[0])), r[1], "%s resolves" % r[0])


func test_call_sites_still_render_english() -> void:
	assert_eq(Glossary._f("glossary.see", {"terms": "Cover, Morale"}), "See also: Cover, Morale")
	assert_eq(Glossary._w("hold.no_los"), "No line of fire")
	assert_eq(Glossary.ledger_source_text("drift"), "Drift toward rest")
	assert_eq(Glossary.ledger_source_text("legend_zed_guard"), "Legend: Zed Guard")
	assert_eq(Glossary.ledger_source_text("ability_flare"), "Ability: Flare")
	assert_eq(Glossary.ledger_source_text("effect:bleed"), "Effect: Bleed")
	assert_eq(Glossary.ledger_source_text("unknown_tag"), "Unknown Tag")
	assert_eq(RulesText.stat_name("unit.hp"), "Max HP")
	assert_eq(RulesText.stat_name("defense.resist_pct.kinetic"), "Kinetic Resistance")
	assert_eq(RulesText._f("fx.damage", {"amount": 3, "damage_type": "kinetic"}), "Deals 3 kinetic damage")


func test_other_locale_falls_back_to_english() -> void:
	## An OS on a locale with no table yet (fr) must still show the English rows.
	TranslationServer.set_locale("fr")
	assert_eq(Glossary._f("glossary.see", {"terms": "Cover"}), "See also: Cover")
	assert_eq(RulesText.stat_name("unit.hp"), "Max HP")


func test_untranslated_keys_fall_back_without_english_tables() -> void:
	assert_eq(Glossary._w("glossary.no_such_key"), "glossary.no_such_key")
	assert_eq(RulesText._w("fx.no_such_leaf"), "no_such_leaf")
	assert_eq(Glossary.ledger_source_text("made_up_tag"), "Made Up Tag")
