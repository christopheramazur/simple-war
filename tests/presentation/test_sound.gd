extends GutTest
## The game's sounds (GDD 08 §8.9): the table is whole (every cue has files and
## every file a cue, and whatever the game does resolves to one), its rules, the
## limiter, the deck, and what is heard of controls, the map and a battle.
## Nobody listens to a test run, so what would have sounded is in
## SoundDeck.heard.

const PACKAGES: Array[String] = ["res://data/packages/core", "res://data/packages/arena"]
## Battle events that are heard as something else or not at all.
const SILENT_MARKS: Array[StringName] = [&"entry", &"target_lost", &"ability_hit", &"trigger", &"trigger_failed"]
const SETTINGS := "user://test_settings_sound.cfg"

static var _loader: PackageLoader


func before_all() -> void:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(PACKAGES))


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""
	SoundDeck.flush()
	SoundDeck.heard.clear()


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	SoundDeck.apply_levels()


func _heard() -> Array:
	SoundDeck.flush()
	return Array(SoundDeck.heard_cues())


# --- the table ------------------------------------------------------------------

## Every cue the table names outside `cues`: [where, cue].
func _named() -> Array:
	var out := []
	for part: String in ["controls", "map", "battle", "marks"]:
		var d := SoundTable.part(part)
		for k: String in d:
			if k != "_doc":
				out.append(["%s.%s" % [part, k], String(d[k])])
	var places := SoundTable.part("places")
	for place: String in places:
		if place != "_doc":
			for layer: Dictionary in places[place]["layers"]:
				out.append(["places.%s" % place, String(layer["cue"])])
	var events := SoundTable.part("events")
	for e: String in events:
		if events[e] is Dictionary:
			for who: String in events[e]:
				out.append(["events.%s.%s" % [e, who], String(events[e][who])])
	for list: String in ["weapons", "abilities"]:
		for rule: Dictionary in SoundTable.rules(list):
			for k: String in rule:
				if k != "when" and not String(rule[k]).begins_with("@"):
					out.append(["%s %s" % [list, rule["when"]], String(rule[k])])
	for g: String in SoundTable.groups():
		out.append(["groups.%s" % g, String(SoundTable.groups()[g]["sample"])])
	return out


func test_every_cue_has_files_and_every_file_a_cue() -> void:
	var used := {}
	for id in SoundTable.cue_ids():
		var files := SoundTable.files(id)
		assert_gt(files.size(), 0, "cue '%s' has a file" % id)
		for f in files:
			used[f.get_file()] = true
	for f in DirAccess.get_files_at(SoundTable.FOLDER):
		if f.ends_with(".wav"):
			assert_true(used.has(f), "%s belongs to a cue" % f)


func test_every_cue_is_heard_for_something() -> void:
	var uses := SoundBoard.uses_of()
	for id in SoundTable.cue_ids():
		assert_true(uses.has(id), "'%s' is heard for something the table or `what` names" % id)


func test_the_sound_board_plays_a_cue_and_writes_the_mix() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child_autofree(host)
	var b := SoundBoard.open_over(host)
	_heard()
	SoundDeck.heard.clear()
	(b.find_child("Taken", true, false).find_child("Play", true, false) as Button).pressed.emit()
	assert_eq(_heard(), ["taken"])
	var was := float(SoundTable.cue("taken")["db"])
	(b.find_child("Taken", true, false).find_child("Level", true, false) as LevelSlider).slider.value = -20.0
	assert_eq(b.changes, {"taken": -20.0})
	assert_eq(float(SoundTable.cue("taken")["db"]), -20.0, "heard at once")
	SoundTable.set_db("taken", was)
	const COPY := "user://test_sound_mix.json"
	DirAccess.copy_absolute(ProjectSettings.globalize_path(SoundTable.PATH), ProjectSettings.globalize_path(COPY))
	assert_eq(SoundTable.save_mix({"taken": -20.0, "rifle": -9.5}, COPY), "")
	var now: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(COPY))
	assert_eq(float(now["cues"]["taken"]["db"]), -20.0)
	assert_eq(float(now["cues"]["rifle"]["db"]), -9.5)
	now["cues"]["taken"]["db"] = was
	now["cues"]["rifle"]["db"] = float(SoundTable.cue("rifle")["db"])
	assert_eq(now, JSON.parse_string(FileAccess.get_file_as_string(SoundTable.PATH)), "nothing else changed")
	assert_ne(SoundTable.save_mix({"no_such": -1.0}, COPY), "")
	DirAccess.remove_absolute(COPY)


func test_everything_the_table_names_is_a_cue() -> void:
	for n: Array in _named():
		assert_true(SoundTable.has(n[1]), "%s: '%s'" % n)
	for rule: Dictionary in SoundTable.rules("abilities"):
		if String(rule["cue"]) == "@element":
			for e: String in rule["when"]["element"]:
				assert_true(SoundTable.has(e), "element %s has a cue" % e)


func test_every_group_is_a_setting_with_a_row_and_its_help() -> void:
	for g: String in SoundTable.groups():
		var key := String(SoundTable.groups()[g]["setting"])
		assert_true(GameSettings.DEFAULTS.has(key), key)
		assert_has(GameSettings.SOUND_KEYS, key)
		for row: String in ["options.row.volume_" + g, "options.help.volume_" + g]:
			assert_ne(tr(row), row, "%s has its text" % row)
	for id in SoundTable.cue_ids():
		assert_true(SoundTable.groups().has(SoundTable.cue(id)["group"]), "%s is in a group" % id)


func test_every_mark_is_heard_or_known_to_be_silent() -> void:
	var marks := SoundTable.part("marks")
	for t in BattleOngoing.MARK_TYPES:
		if t != &"ability_landed":  # the ability's own cue
			assert_true(marks.has(String(t)) != (t in SILENT_MARKS), "%s: a cue, or on the list of silent ones" % t)


func test_every_weapon_and_ability_of_the_packages_has_a_cue() -> void:
	assert_true(_loader.is_valid(), "\n".join(_loader.errors))
	var s := SoundSet.from_loader(_loader)
	var by := {}
	for id in _loader.templates.ids():
		var cue := ""
		match _loader.templates.kind_of(id):
			"weapon":
				var w := s.weapon(id)
				cue = String(w["fire"])
				assert_true(String(w["land"]).is_empty() or SoundTable.has(w["land"]), id)
			"ability":
				cue = s.ability(id)
			_:
				continue
		assert_true(SoundTable.has(cue), "%s sounds like something ('%s')" % [id, cue])
		by[cue] = (by.get(cue, []) as Array) + [id]
	for cue: String in by:
		gut.p("%s (%d): %s" % [cue, (by[cue] as Array).size(), ", ".join((by[cue] as Array).slice(0, 8))])
	assert_gt(by.size(), 25, "content is told apart by ear")


func test_weapons_sound_like_what_they_do() -> void:
	var s := SoundSet.from_loader(_loader)
	for e: Array in [["rifle", "rifle", ""], ["carbine", "rifle", ""], ["lmg", "gun", ""], ["marksman_rifle", "marksman", ""],
			["rocket_launcher", "rocket", "blast"], ["shotgun", "shotgun", ""], ["mortar", "mortar", "blast"], ["old_revolver", "pistol", ""],
			["arc_carbine", "arc", ""], ["choir_light", "light", ""], ["radiant_lance", "swing", ""], ["fangs", "bite", ""],
			["spines", "spit", ""], ["lob", "lob", "splat"], ["storm_mortar", "mortar", "burst"], ["spore_puff", "puff", ""],
			["glare_beam", "beam", ""], ["spark_dart", "arc", ""]]:
		assert_eq(s.weapon(e[0]), {"fire": e[1], "land": e[2]}, e[0])


# --- rules, limiter ----------------------------------------------------------------

func test_conditions_compare_values_lists_and_ranges() -> void:
	var facts := {"arc": "lobbed", "range": 18, "op": ["heal", "modify"], "indirect": true}
	assert_true(SoundTable.meets({}, facts), "no condition")
	assert_true(SoundTable.meets({"arc": "lobbed", "range": {"max": 18}}, facts))
	assert_false(SoundTable.meets({"range": {"min": 19}}, facts))
	assert_true(SoundTable.meets({"op": ["dispel", "heal"]}, facts), "one of a list is one of a list")
	assert_false(SoundTable.meets({"op": ["dispel"]}, facts))
	assert_true(SoundTable.meets({"indirect": true}, facts))
	assert_false(SoundTable.meets({"speed_mps": {"max": 100}}, facts), "a missing fact meets nothing")
	var rules := [{"when": {"arc": "direct"}, "cue": "a"}, {"when": {"element": ["ember", "nothing"]}, "cue": "@element"}, {"when": {}, "cue": "c"}]
	assert_eq(SoundTable.first_match(rules, facts), {"cue": "c"})
	assert_eq(SoundTable.first_match(rules, {"element": "ember"}), {"cue": "ember"}, "the cue called like the element")
	assert_eq(SoundTable.first_match(rules, {"element": "nothing"}), {"cue": "c"}, "no such cue: the next rule")


func test_the_limiter_spaces_a_cue_and_counts_its_voices() -> void:
	var l := SoundLimiter.new()
	var cue := {"gap": 0.1, "voices": 2}
	assert_true(l.admit("a", cue, 0.0, 1.0))
	assert_false(l.admit("a", cue, 0.05, 1.0), "too soon after the last")
	assert_true(l.admit("b", cue, 0.05, 1.0), "another cue is another matter")
	assert_true(l.admit("a", cue, 0.2, 1.0))
	assert_false(l.admit("a", cue, 0.4, 1.0), "two of them still sound")
	assert_true(l.admit("a", cue, 1.1, 1.0), "the first is over")


# --- the deck ------------------------------------------------------------------------

func test_of_the_interface_only_the_weightiest_cue_of_a_frame_is_heard() -> void:
	SoundDeck.play("press")
	SoundDeck.play("refuse")
	SoundDeck.play("order")
	SoundDeck.play("taken", Vector2(10, 20))
	SoundDeck.play("lost")
	assert_eq(_heard(), ["taken", "lost", "refuse"], "effects all sound, the interface once")
	assert_eq(SoundDeck.heard[0]["at"], Vector2(10, 20), "where it was")


func test_loops_sound_while_asked_for_and_the_volumes_set_the_buses() -> void:
	var deck := SoundDeck._on
	assert_not_null(deck, "the autoload is there")
	UiMotion.still = false
	SoundDeck.hold("march")
	deck._process(0.1)
	assert_true(deck._loops.has("march"), "it begins")
	SoundDeck.hold("march")
	deck._process(0.1)
	assert_almost_eq(float(deck._loops["march"]["level"]), 0.8, 0.01, "and swells")
	deck._process(0.1)
	assert_almost_eq(float(deck._loops["march"]["level"]), 0.4, 0.01, "nobody asks: it fades")
	deck._process(0.2)
	assert_false(deck._loops.has("march"), "and is gone")
	SoundDeck.play("rifle")
	assert_eq(SoundDeck.heard.size(), 0, "when somebody listens it is played, not noted")
	assert_gt(deck._flat.size(), 0)
	UiMotion.still = true
	assert_almost_eq(SoundDeck.level_db(1.0), 0.0, 0.001)
	assert_almost_eq(SoundDeck.level_db(0.5), linear_to_db(0.25), 0.001, "half way is about half as loud")
	GameSettings.set_value("volume_effects", 0.5)
	SoundDeck.apply_levels()
	assert_almost_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("effects")), linear_to_db(0.25) + float(SoundTable.groups()["effects"]["db"]), 0.01)
	GameSettings.set_value("volume", 0.0)
	SoundDeck.apply_levels()
	assert_lt(AudioServer.get_bus_volume_db(0), -79.0, "off is silent")


# --- controls ----------------------------------------------------------------------

func test_controls_are_heard_by_their_kind_and_their_style() -> void:
	var box := VBoxContainer.new()
	add_child_autofree(box)
	var plain := Button.new()
	var main := Button.new()
	main.theme_type_variation = &"PrimaryButton"
	var check := CheckBox.new()
	var own := Button.new()
	own.set_meta(UiSounds.CUE, "order")
	var quiet := Button.new()
	quiet.set_meta(UiSounds.CUE, "")
	for b: Button in [plain, main, check, own, quiet]:
		box.add_child(b)
	for e: Array in [[plain, "press"], [main, "press"], [own, "order"]]:
		(e[0] as Button).pressed.emit()
		assert_eq(_heard(), [e[1]])
		SoundDeck.heard.clear()
	check.button_pressed = true
	assert_eq(_heard(), [], "set by code: silent")
	check.pressed.emit()
	assert_eq(_heard(), ["on"])
	quiet.pressed.emit()
	assert_eq(_heard(), ["on"], "a control may be silent")


func test_every_ordinary_control_is_one_press_at_one_pitch() -> void:
	# Ordinary clicks must sound the same every time: one cue, no pitch variation.
	assert_eq(float(SoundTable.cue("press")["pitch"]), 0.0, "press has no pitch variation")
	for style: String in ["", "PrimaryButton", "CompactButton", "RowButton", "FeedButton", "FeedNewButton", "FeedBadButton", "FoldButton"]:
		var b := Button.new()
		add_child_autofree(b)
		b.theme_type_variation = StringName(style)
		assert_eq(UiSounds.cue_of(b, "Button"), "press", "style %s" % style)
	for kind: String in ["TabBar", "chosen"]:
		var k := Button.new()
		add_child_autofree(k)
		assert_eq(UiSounds.cue_of(k, kind), "press", "kind %s" % kind)
	var compact := Button.new()
	compact.theme_type_variation = &"CompactButton"
	add_child_autofree(compact)
	compact.pressed.emit()
	assert_eq(_heard(), ["press"], "a compact button is pressed like any other")


func test_a_slider_is_heard_in_the_hand_only() -> void:
	var s := HSlider.new()
	add_child_autofree(s)
	s.value = 10.0
	assert_eq(_heard(), [], "set by code")
	s.grab_focus()
	s.value = 20.0
	assert_eq(_heard(), ["slide"])


func test_a_dialog_opens_and_closes_with_a_sound() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child_autofree(host)
	var o := OptionsScreen.open_over(host)
	assert_eq(_heard(), ["open"])
	o.close()
	assert_eq(_heard(), ["open", "close"])


func test_the_sound_tab_sets_the_volumes_and_lets_them_be_heard() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child_autofree(host)
	var o := OptionsScreen.open_over(host)
	o.show_tab(OptionsScreen.TABS.find("sound"))
	_heard()
	SoundDeck.heard.clear()
	var level := o.find_child("VolumeEffects", true, false) as LevelSlider
	assert_true(level.is_visible_in_tree())
	assert_eq(level.value, 1.0)
	level.slider.value = 0.5
	assert_eq(float(GameSettings.value("volume_effects")), 0.5)
	assert_eq((level.find_child("Value", true, false) as Label).text, "50%")
	assert_almost_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("effects")), linear_to_db(0.25) + float(SoundTable.groups()["effects"]["db"]), 0.01)
	assert_eq(_heard(), ["rifle"], "its sample")
	level.slider.focus_entered.emit()
	assert_eq(o.help_text(), tr("options.help.volume_effects"))
	assert_not_null(o.find_child("BackgroundSound", true, false))


# --- the map -------------------------------------------------------------------------

func test_events_are_heard_by_whose_they_are() -> void:
	for e: Array in [
			[&"feature_captured", {"player": 1, "from": 0}, false, "taken"],
			[&"feature_captured", {"player": 2, "from": 1}, false, "lost"],
			[&"feature_captured", {"player": 2, "from": 0}, false, "flag"],
			[&"commander_defeated", {"player": 1}, false, "defeated"],
			[&"commander_defeated", {"player": 2}, false, "won"],
			[&"battle_started", {"engagement": 4}, false, "battle"],
			[&"battle_resolved", {"engagement": 4, "winner": 1}, true, "won"],
			[&"battle_resolved", {"engagement": 4, "winner": 2}, true, "fell"],
			[&"battle_resolved", {"engagement": 4, "winner": 2}, false, ""],
			[&"battle_resolved", {"engagement": 4, "winner": 0}, true, ""],
			[&"squad_produced", {"player": 1}, false, "raised"],
			[&"squad_produced", {"player": 2}, false, ""],
			[&"value_changed", {"player": 1}, false, ""]]:
		assert_eq(MapSounds.cue_of(e[0], e[1], 1, e[2]), e[3], "%s %s" % [e[0], e[1]])


func test_an_enemy_that_comes_into_sight_is_heard_once() -> void:
	var m := MapSounds.new()
	var us := {"id": 1, "player": 1, "plot": 5}
	var them := {"id": 9, "player": 2, "plot": 8}
	m.learn({"player": 1, "commanders": [us]})
	assert_eq(m.of([], {"player": 1, "commanders": [us]}), [])
	assert_eq(m.of([], {"player": 1, "commanders": [us, them]}), [["sighted", 8]])
	assert_eq(m.of([], {"player": 1, "commanders": [us, them]}), [], "it is known now")
	assert_eq(m.of([], {"player": 0, "commanders": [us, them]}), [], "nobody's eyes: nothing comes into sight")


func test_a_turn_that_is_not_played_out_is_heard_as_its_weightiest_event() -> void:
	var m := MapSounds.new()
	var obs := {"player": 1, "commanders": [{"id": 1, "player": 1, "plot": 5}], "battles": [{"engagement": 4, "plot": 5}]}
	var events := [{"type": "item_produced", "data": {"player": 1, "plot": 2}}, {"type": "feature_captured", "data": {"player": 1, "plot": 3}},
		{"type": "battle_started", "data": {"engagement": 4, "plot": 5}}]
	assert_eq(m.first_of(events, obs), ["battle", 5])
	assert_eq(m.first_of(events.slice(0, 2), obs), ["taken", 3])
	assert_eq(m.first_of([], obs), [])
	assert_eq(MapSounds.walking([], 1), 0.0)
	assert_eq(MapSounds.walking([{"record": {"player": 2}}], 1), 0.0, "not the enemy's")
	assert_gt(MapSounds.walking([{"record": {"player": 1}}], 1), 0.5)


# --- battles ---------------------------------------------------------------------------

func _rec(template: String) -> Dictionary:
	var frames := []
	for i in 12:
		frames.append({10: {"player": 1, "ids": [1], "units": [Vector2(10, 10)], "tmpls": [template]},
			20: {"player": 2, "ids": [2], "units": [Vector2(30, 10)], "tmpls": [template]}})
	return {"frames": frames, "width": 60, "height": 40, "hits": [[4, 2, 3 * Fixed.ONE, 1]], "volleys": [],
		"flights": [[1, 4, 1, Vector2(10, 10), Vector2(30, 10), 2, false, 0.0],
			[2, 8, 1, Vector2(10, 10), Vector2(30, 11), -1, true, 2.0]],
		"abilities": [], "marks": [[6, &"sidestep", {"squad": 20}]]}


func _a_unit_with(weapon: String) -> String:
	for id in _loader.templates.ids():
		if String(_loader.templates.values_of(id).get("weapon", "")) == weapon:
			return id
	return ""


func test_a_battle_turn_is_a_score_in_the_order_things_happen() -> void:
	var unit := _a_unit_with("rifle")
	assert_ne(unit, "")
	var fx := BattleFx.from_playback(_rec(unit))
	var score := BattleSounds.score(fx, SoundSet.from_loader(_loader))
	assert_eq(score.map(func(s: Array) -> String: return s[1]), ["rifle", "rifle", "hit", "swing", "whizz"])
	assert_eq(score[0][2], Vector2(10, 10), "a shot is heard where it is fired")
	assert_eq(score[4][2], Vector2(30, 11), "a miss where it goes by")
	for i in range(1, score.size()):
		assert_true(float(score[i - 1][0]) <= float(score[i][0]), "in order")


func test_a_view_plays_what_it_passes_and_a_jump_is_silent() -> void:
	var v := ContextView.new()
	v.size = Vector2(800, 500)
	v.art = ArtSet.from_loader(_loader)
	add_child_autofree(v)
	var rec := _rec(_a_unit_with("rifle"))
	var fx := BattleFx.from_playback(rec)
	v.sounds.battle(rec, fx, 0.0)
	v.sounds.battle(rec, fx, 1.5)
	assert_eq(_heard(), ["rifle", "rifle"], "both shots have left")
	v.sounds.battle(rec, fx, 11.0)
	assert_eq(_heard(), ["rifle", "rifle"], "moved there by hand: silent")
	v.sounds.battle(rec, fx, 0.0)
	v.sounds.battle(rec, fx, 2.0)
	assert_eq(_heard(), ["rifle", "rifle", "rifle"], "played again from the start")
	v.compact = true
	v.sounds.battle(rec, fx, 4.0)
	assert_eq(SoundDeck.heard.size(), 3, "small views are silent")


# --- packages ----------------------------------------------------------------------------

func test_looks_and_sounds_are_not_in_the_content_hash() -> void:
	var hash_with := func(values: Dictionary) -> String:
		return PackageLoader._hash(TemplateTable.build([{"id": "w", "kind": "weapon", "values": values}]))
	var plain: String = hash_with.call({"name": "W", "range": 10})
	assert_eq(hash_with.call({"name": "W", "range": 10, "sound": {"fire": "gun"}}), plain, "how it sounds")
	assert_ne(hash_with.call({"name": "W", "range": 11}), plain, "what it does")
	assert_has(DataSchema.look_fields("weapon"), "sound")
	assert_has(DataSchema.look_fields("unit"), "sprite")


# --- the war room --------------------------------------------------------------------------

func test_orders_and_a_turn_in_the_war_room_are_heard() -> void:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 5)
	w.record_match = false
	add_child_autofree(w)
	w.turn_seconds = 2.0
	var mine: Dictionary = w.driver.session.observe(1)["commanders"].filter(func(c: Dictionary) -> bool: return c["player"] == 1)[0]
	_heard()
	SoundDeck.heard.clear()
	w.orders.select_at(int(mine["plot"]))
	assert_eq(_heard(), ["select"])
	var reach: Dictionary = w.driver.session.reach(1, int(mine["id"]))["reach"]
	SoundDeck.heard.clear()
	assert_eq(w.route_to(reach.keys()[reach.size() - 1]), "")
	assert_eq(_heard(), ["order"])
	assert_ne(w.orders.set_activity("no_such_activity", ""), "")
	assert_eq(_heard(), ["order", "refuse"])
	SoundDeck.heard.clear()
	w.end_turn_requested.emit()
	assert_eq(_heard(), ["press"], "End turn is an ordinary press")
	assert_true(w.playing(), "the turn plays out")
	w._process(0.3)
	assert_gt(MapSounds.walking(w.playback.walkers(), 1), 0.0, "the commander is heard walking")
	SoundDeck.heard.clear()
	w.skip_playback()
	assert_eq(_heard(), ["turn"], "and it is the player's turn again")
