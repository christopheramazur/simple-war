extends GutTest
## The competitive lineup (sw-l1su.71, docs/design/arena/08-lineup.md): 28
## original creatures in defs/lineup.json built from the team archetypes of
## research/competitive-teams.md, and the first 26 brought to the same depth
## (sw-l1su.73, 10-roster-upgrade.md). Every one of the 54 compiles and enters
## a battle with its two or three active abilities, each of which validates
## and can be used;
## a plan's ability choice names which one; targeting preferences change the
## foe a creature picks; fields end when a breaker reaches the setter; and the
## workshop's team sheets name real creatures.

const TEAMS := "res://data/sim/arena_teams.json"
const LINEUP := "res://data/packages/arena/defs/lineup.json"


func _lineup_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for t: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(LINEUP)) as Dictionary)["templates"]:
		if t["kind"] == "creature":
			out.append(String(t["id"]))
	return out


func _sheets() -> Array:
	return (JSON.parse_string(FileAccess.get_file_as_string(TEAMS)) as Dictionary)["teams"]


func _match(mine: Array, theirs: Array, fmt: String = "format_1v1", seed_number: int = 5) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	assert_true(m.start(), m.error)
	return m


## The key of `player`'s first creature on the field ("" none).
func _on_field(m: ArenaMatch, player: int) -> String:
	for c: Dictionary in m.lineup(player):
		if c["on_field"]:
			return c["key"]
	return ""


func test_the_lineup_is_28_creatures_in_the_package() -> void:
	var ids := _lineup_ids()
	assert_eq(ids.size(), 28)
	var roster := BattleCatalog.arena().roster()
	assert_eq(roster.size(), 64, "26 earlier creatures, the 28 of the lineup and 10 of the new elements")
	assert_eq(BattleCatalog.arena().loader.errors, PackedStringArray(), "the package loads cleanly")
	var t := BattleCatalog.arena().loader.templates
	for id: String in ids:
		assert_true(roster.has(id), "%s can be recruited" % id)
		var v := t.values_of(id)
		var n := (v.get("abilities", []) as Array).size()
		assert_true(n >= 2 and n <= 3, "%s has two or three active abilities" % id)
		assert_false((v.get("prefers", []) as Array).is_empty(), "%s has targeting preferences" % id)
		assert_true(v.has("sprite"), "%s reuses a painted sprite" % id)
		for aid: String in v["abilities"]:
			var av := t.values_of(aid)
			assert_true((av.get("tags", []) as Array).has("creature_active"), aid)
			assert_gt(String(av.get("text", "")).length(), 30, "%s says what it does" % aid)
			var act: Dictionary = av["activation"]
			var ready := float(act.get("ready_s", 0))
			assert_true(ready >= 0.3 and ready <= 1.0, "%s winds up 0.3 to 1.0 s" % aid)
			for pool: String in act.get("costs", {}):
				assert_true(pool in ["stamina", "instinct", "prowess"], "%s costs the creature's own %s" % [aid, pool])


## The first 26 (sw-l1su.73) carry what a lineup creature carries: a pace,
## preferences, and two or three abilities that say all they do and wind up
## 0.3 to 1.0 s (Stone Barrier and Boulder Toss stay instant for the 05
## terrain timings).
func test_the_first_26_have_the_lineup_depth() -> void:
	var lineup := _lineup_ids()
	var t := BattleCatalog.arena().loader.templates
	var n := 0
	for id: String in BattleCatalog.arena().roster():
		if lineup.has(id) or String(t.values_of(id).get("element", "")) in ["alloy", "blight", "dream", "brawn", "dawn"]:
			continue
		n += 1
		var v := t.values_of(id)
		assert_true(String(v.get("pace", "")) in ["fast", "medium", "slow"], "%s has a pace" % id)
		assert_false((v.get("prefers", []) as Array).is_empty(), "%s has targeting preferences" % id)
		var abl: Array = v.get("abilities", [])
		assert_true(abl.size() >= 2 and abl.size() <= 3, "%s has two or three active abilities" % id)
		for aid: String in abl:
			var av := t.values_of(aid)
			assert_true((av.get("tags", []) as Array).has("creature_active"), aid)
			assert_gt(String(av.get("text", "")).length(), 50, "%s says what it does" % aid)
			var act: Dictionary = av["activation"]
			var ready := float(act.get("ready_s", 0))
			if not aid in ["stone_barrier", "boulder_toss", "burrow"]:  # Burrow: its 2 s dig is the wind-up (sw-l1su.119)
				assert_true(ready >= 0.3 and ready <= 1.0, "%s winds up 0.3 to 1.0 s" % aid)
			for pool: String in act.get("costs", {}):
				assert_true(pool in ["stamina", "instinct", "prowess"], "%s costs the creature's own %s" % [aid, pool])
	assert_eq(n, 26)


func test_every_creature_enters_a_battle_with_all_its_abilities() -> void:
	var ids := BattleCatalog.arena().roster()
	var t := BattleCatalog.arena().loader.templates
	for i in range(0, ids.size(), 3):
		var mine := [ids[i], ids[mini(i + 1, ids.size() - 1)], ids[mini(i + 2, ids.size() - 1)]]
		var m := _match(mine, mine, "format_3v3")
		for c: Dictionary in m.lineup(ArenaMatch.HUMAN):
			var want: Array = t.values_of(c["creature"])["abilities"]
			var got := m.moves().abilities(c["key"])
			assert_eq(got.size(), want.size(), "%s knows all its abilities in battle" % c["creature"])
			for k in got.size():
				var a: Dictionary = got[k]
				assert_eq(a["id"], want[k], "in its template's order")
				assert_true(a["aim"] in ["foe", "ally", "self", "ground"], a["id"])
				assert_gt(float(a["cooldown_s"]), 0.0)
				# A follow-up such as Burrow Strike (sw-l1su.119) needs its user
				# underground first: free, and not ready at the start.
				if (t.values_of(a["id"]).get("activation", {}) as Dictionary).has("requires_tag"):
					continue
				assert_gt(int(a["cost"]), 0, "%s has a cost" % a["id"])
				assert_true(a["ready"], "%s is ready at the start" % a["id"])
			assert_eq(m.moves().ability(c["key"])["id"], want[0], "ability() is the first")


## Each ability of each of the 54 creatures, ordered once in a 1v1 against a
## sturdy foe: the creature closes in until it is in reach, then uses it.
func test_each_ability_can_be_used() -> void:
	var t := BattleCatalog.arena().loader.templates
	for id: String in BattleCatalog.arena().roster():
		var m := _match([id, id, id], ["shellguard", "shellguard", "shellguard"], "format_1v1", 7)
		for aid: String in t.values_of(id)["abilities"]:
			var name := String(t.values_of(aid)["name"])
			var used := false
			var guard := 0
			# 30 turns (was 14): since sw-l1su.72 Blusterhorn (a Warden, band
			# 13.5-18 m) holds outside Crosswind Nip's 10 m reach for about 15
			# turns before Shellguard closes, after Rout Gale has had its turns.
			while not used and not m.is_over() and guard < 30:
				guard += 1
				var me := _on_field(m, ArenaMatch.HUMAN)
				var foe := _on_field(m, ArenaMatch.AI)
				if me.is_empty() or foe.is_empty():
					# A faint left a slot empty: this turn fills it.
					assert_true(m.play_turn({}), m.error)
					continue
				var info := m.moves().ability(me, aid)
				var reach := float(info["range"]) + float(info["radius"])
				var target := foe if info["aim"] in ["foe", "ground"] else ("" if info["aim"] == "self" else me)
				var close: bool = info["aim"] != "foe" or reach < 0.0 or m.pos(me).distance_to(m.pos(foe)) <= reach - 0.2
				var o := {"type": ArenaMatch.ATTACK, "target": foe}
				if info["ready"] and close:
					o["ability"] = {"id": aid, "target": target}
				else:
					o["ability"] = {"none": true}
				assert_true(m.play_turn({me: o}), m.error)
				used = ", ".join(m.notes).contains("uses %s" % name)
			assert_true(used, "%s used %s" % [id, name])


func test_a_plan_names_which_ability_to_use() -> void:
	var m := _match(["cragbulk"], ["shellguard"])
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"id": "bedrock_brace", "target": ""}}}), m.error)
	var said := ", ".join(m.notes)
	assert_true(said.contains("uses Bedrock Brace"), said)
	assert_false(said.contains("Rockfall Slam"), "only the named one")
	assert_true(m.moves().ability("p1_0", "quake_stomp")["ready"], "the others do not")
	assert_true(m.moves().ability("p1_0", "bedrock_brace")["held"], "it holds the brace")
	# The older form, without an id, is the first ability.
	var n := _match(["cragbulk"], ["shellguard"])
	assert_true(n.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"target": "p2_0"}}}), n.error)
	assert_true(", ".join(n.notes).contains("Rockfall Slam not used"), "the first ability, out of reach: " + ", ".join(n.notes))
	var held := _match(["cragbulk"], ["shellguard"])
	assert_true(held.play_turn({"p1_0": {"type": ArenaMatch.AUTO, "ability": {"none": true}}}), held.error)
	assert_false(", ".join(held.notes).contains("Your Cragbulk uses"), "held back")
	assert_eq(m.moves().ability("p1_0", "no_such"), {}, "an unknown id is none")


## Preferences rank the foes (rank_foes) and set the target a creature picks
## on its own call (fighting freely and aiming abilities), deterministically.
func test_preferences_change_the_chosen_target() -> void:
	var m := _match(["nightrender", "granitusk"], ["tidewisp", "glacierback"], "format_2v2")
	var st := m.run.state
	# Wound the farther foe of Nightrender to a fifth of its HP.
	var near := m.nearest_foe(ArenaMatch.HUMAN, "p1_0")
	var far := "p2_1" if near == "p2_0" else "p2_0"
	# HP left is the unit's own HP (sw-l1su.72: hp_lost never shows a heal).
	var row := st.squads.row_of(m.run.sids[far])
	var hp: PackedInt64Array = st.units.take_column(&"hp")
	for urow in Centroids.units_of(st, row):
		hp[urow] = st.units.hp_max[urow] / 5
	st.units.put_column(&"hp", hp)
	assert_eq(ArenaHandler.prefers(m.view(ArenaMatch.HUMAN), "p1_0"), ["wounded", "nearest"])
	assert_eq(ArenaHandler.rank_foes(m.view(ArenaMatch.HUMAN), "p1_0")[0], far, "the wounded foe first, though farther")
	assert_eq(ArenaHandler.preferred_foe(m.view(ArenaMatch.HUMAN), "p1_0"), far)
	var e := m.order_book().order(ArenaMatch.HUMAN, "p1_0", {"type": ArenaMatch.AUTO})
	if e.has("target"):
		assert_eq(String(e["target"]), far, "fighting freely it goes for the wounded one")
	else:
		assert_eq(Vector2(e["x"], e["y"]), Vector2(roundi(m.pos(far).x), roundi(m.pos(far).y)),
			"fighting freely it closes on the wounded one, unseen yet")
	# Granitusk prefers its element's edge: Stone is strong against Frost
	# (Glacierback) and resisted by Tide (Tidewisp), whatever their wounds.
	var frost := "p2_1" if m.creature("p2_1")["creature"] == "glacierback" else "p2_0"
	assert_eq(ArenaHandler.preferred_foe(m.view(ArenaMatch.HUMAN), "p1_1"), frost)
	# Ranking is the same every time it is asked.
	assert_eq(ArenaHandler.rank_foes(m.view(ArenaMatch.HUMAN), "p1_0"), ArenaHandler.rank_foes(m.view(ArenaMatch.HUMAN), "p1_0"))


## A field is held by its setter; a breaker that reaches it ends it (the
## dispel op): Clearwing's Clearing Squall on Gloamshell's Undertime.
func test_a_breaker_ends_the_setters_field() -> void:
	var m := _match(["clearwing"], ["gloamshell"], "format_1v1", 3)
	var guard := 0
	while not m.moves().ability("p2_0", "undertime")["held"] and guard < 12:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ADVANCE, "ability": {"none": true}}}), m.error)
		guard += 1
	assert_true(m.moves().ability("p2_0", "undertime")["held"], "the AI set its field when Clearwing came near")
	assert_eq(ArenaHandler.field_holder(m.view(ArenaMatch.HUMAN), "p1_0", 999.0), "p2_0", "the field's holder")
	guard = 0
	while m.pos("p1_0").distance_to(m.pos("p2_0")) > 28.0 and guard < 12:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0", "ability": {"none": true}}}), m.error)
		guard += 1
	assert_true(m.moves().ability("p2_0", "undertime")["held"], "still up before the squall")
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0", "ability": {"id": "clearing_squall", "target": "p2_0"}}}), m.error)
	assert_true(", ".join(m.notes).contains("uses Clearing Squall on Gloamshell"), ", ".join(m.notes))
	assert_false(m.moves().ability("p2_0", "undertime")["held"], "the squall ended the field")


## The dispel op on its own: it ends the instances whose bundles carry its
## tags and leaves the rest.
func test_dispel_ends_only_the_tagged_effects() -> void:
	var m := _match(["gloamshell"], ["shellguard"])
	var st := m.run.state
	var sid: int = m.run.sids["p1_0"]
	var field := Effects.apply(st, st.rules.fx.index_of("undertime_fx"), sid)
	var brace := Effects.apply(st, st.rules.fx.index_of("bedrock_brace_fx"), sid)
	assert_true(field >= 0 and brace >= 0)
	Effects.dispel(st, sid, PackedStringArray(["field"]))
	assert_lt(st.effects.row_of(field), 0, "the field ended")
	assert_gte(st.effects.row_of(brace), 0, "the buff stays")
	var text := RulesText.bundle_lines(st.rules.fx, st.rules.fx.index_of("unweave_fx"), st.rules.stats, st.rules.tps)
	assert_false(" ".join(text).contains("fx.dispel"), "dispel has rules text: %s" % " ".join(text))


## The catalog's team sheets (sw-4upn.12): every sheet carries its loadouts
## as one array per roster place (the editor's team-sheet form reads them),
## aligned with the roster-filtered team; the shipped sheets bring defaults.
func test_team_sheets_expose_one_loadout_entry_per_creature() -> void:
	var catalog := BattleCatalog.arena()
	assert_eq(catalog.loader.errors, PackedStringArray(), "the package loads with the loadouts schema")
	var sheets := catalog.team_sheets()
	assert_false(sheets.is_empty(), "the arena package has team sheets")
	for s: Dictionary in sheets:
		var lo: Array = s["loadouts"]
		assert_eq(lo.size(), (s["team"] as PackedStringArray).size(), "%s: one loadout per creature" % s["id"])
		for i in lo.size():
			assert_true(lo[i] is PackedStringArray, "%s: loadouts are ability id lists" % s["id"])
			assert_eq(catalog.loadout_error((s["team"] as PackedStringArray)[i], lo[i]), "",
				"%s: the loadout is one its creature can bring" % s["id"])


## A team sheet with saved loadouts (sw-4upn.12) reads back through a catalog
## made over the package: edits run on a copy of the arena package (with its
## core dependency) in user://, the way tests/tools/test_data_tools.gd edits
## the core package.
const PKG_ROOT := "user://test_sw4upn_pkg"


func _copy_pkg(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	for f in d.get_files():
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy_pkg(from.path_join(sub), to.path_join(sub))


func _rmtree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rmtree(path.path_join(sub))
	DirAccess.remove_absolute(path)


func test_saved_loadouts_read_off_a_copied_package() -> void:
	_rmtree(PKG_ROOT)
	_copy_pkg("res://data/packages/core", PKG_ROOT.path_join("core"))
	_copy_pkg("res://data/packages/arena", PKG_ROOT.path_join("arena"))
	var live := BattleCatalog.arena()
	var teams_path := PKG_ROOT.path_join("arena/defs/teams.json")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(teams_path))
	var injected := ""
	for t: Dictionary in data["templates"]:
		if t["kind"] == "team_sheet" and injected.is_empty():
			injected = String(t["id"])
			var lo: Array = []
			for c: String in (t["values"] as Dictionary)["team"]:
				lo.append({"abilities": Array(live.default_loadout(c))})
			(t["values"] as Dictionary)["loadouts"] = lo
	var f := FileAccess.open(teams_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	var loader := PackageLoader.load_dirs(PackedStringArray([PKG_ROOT.path_join("core"), PKG_ROOT.path_join("arena")]))
	assert_eq(loader.errors, PackedStringArray(), "the copied package loads with the saved loadouts")
	var cat := BattleCatalog.new(loader)
	var sheet: Dictionary = {}
	for s: Dictionary in cat.team_sheets():
		assert_eq((s["loadouts"] as Array).size(), (s["team"] as PackedStringArray).size(), "%s: one loadout per place" % s["id"])
		if s["id"] == injected:
			sheet = s
	assert_false(sheet.is_empty(), "the injected sheet is there")
	var team: PackedStringArray = sheet["team"]
	for i in (sheet["loadouts"] as Array).size():
		assert_eq(sheet["loadouts"][i], live.default_loadout(team[i]), "%s place %d brings its defaults" % [injected, i])
	var trimmed := cat.skirmish_loadouts(injected, "format_2v2")
	assert_eq(trimmed.size(), cat.brought("format_2v2"), "skirmish_loadouts trims to the format")
	for i in trimmed.size():
		assert_eq(trimmed[i], live.default_loadout(team[i]), "the %dth place keeps its loadout" % i)
	assert_eq(cat.skirmish_loadouts(BattleCatalog.RANDOM_TEAM, "format_2v2"), [], "a random draw has no loadouts")
	assert_eq(cat.skirmish_loadouts("no_such_sheet", "format_2v2"), [], "an unknown choice has none")
	_rmtree(PKG_ROOT)


func test_team_sheets_name_six_real_creatures_each() -> void:
	var roster := BattleCatalog.arena().roster()
	var sheets := _sheets()
	var ids := []
	var covered := {}
	for s: Dictionary in sheets:
		ids.append(String(s["id"]))
		assert_false(String(s.get("plan", "")).is_empty(), "%s has a plan" % s["id"])
		var cs: Array = s["creatures"]
		assert_eq(cs.size(), 6, "%s brings six" % s["id"])
		var seen := {}
		for c: String in cs:
			assert_true(roster.has(c), "%s: %s is a creature" % [s["id"], c])
			assert_false(seen.has(c), "%s lists %s once" % [s["id"], c])
			seen[c] = true
			covered[c] = true
	assert_eq(ids, ["A", "B", "C", "D", "E", "F", "counters"])
	for id: String in _lineup_ids():
		assert_true(covered.has(id), "%s is on a team sheet" % id)
	# A sheet plays: team A against team B in a 2v2.
	var m := _match(sheets[0]["creatures"], sheets[1]["creatures"], "format_2v2")
	for i in 3:
		assert_true(m.play_turn({}), m.error)


## The sim addition for speed control (sw-l1su.71): a shot's cooldown reads
## weapon.modes.*.cooldown_ticks, so Slipstream's -33% lets a creature shoot
## more often over the same turn; with no modifier nothing changes.
func test_fire_rate_follows_the_cooldown_stat() -> void:
	var m := _match(["glintwing"], ["shellguard"])
	var guard := 0
	while m.pos("p1_0").distance_to(m.pos("p2_0")) > 20.0 and guard < 12:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0", "ability": {"none": true}}}), m.error)
		guard += 1
	var counts := []
	for fast: bool in [false, true]:
		var f := m.run.fork()
		var st := f.state
		var sid: int = f.sids["p1_0"]
		if fast:
			Effects.apply(st, st.rules.fx.index_of("slipstream_fx"), sid)
		st.flight_trace = PackedInt64Array()
		st.trace_shots = true
		assert_true(f.apply_orders([{"squad": "p1_0", "type": "hold"}, {"squad": "p2_0", "type": "hold"}]))
		BattleSim.new().execute_turn(st)
		BattleSim.new().execute_turn(st)
		var mine := {}
		for urow in Centroids.units_of(st, st.squads.row_of(sid)):
			mine[st.units.id_at(urow)] = true
		var n := 0
		for o in range(0, st.flight_trace.size(), BattleState.FLIGHT_STRIDE):
			if mine.has(st.flight_trace[o + 2]):
				n += 1
		counts.append(n)
	assert_gt(int(counts[0]), 0, "it shoots")
	assert_gt(int(counts[1]), int(counts[0]), "faster under Slipstream: %s" % [counts])


## The first 26's new mechanics (sw-l1su.73), built from existing ops: a
## thorny hide hurts whatever bites it (a "damaged" hook on the other party),
## a coil field sparks the nearest foe every second, a draining strike heals
## its user and a reckless one hurts it.
func test_retaliation_sparks_drain_and_recoil() -> void:
	var m := _match(["thornback", "thornback"], ["sparkhound", "sparkhound"], "format_1v1", 3)
	var guard := 0
	while m.pos("p1_0").distance_to(m.pos("p2_0")) > 12.0 and guard < 20:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ADVANCE, "ability": {"none": true}}}), m.error)
		guard += 1
	assert_true(m.creature("p1_0")["on_field"] and m.creature("p2_0")["on_field"], "both still up")
	var orders := [{"squad": "p1_0", "type": "hold"}, {"squad": "p2_0", "type": "attack", "target": "p1_0"}]
	var biter := []
	var sparked := []
	for on: bool in [false, true]:
		var f := m.run.fork()
		if on:
			Effects.apply(f.state, f.state.rules.fx.index_of("barbed_hide_fx"), f.sids["p1_0"])
		assert_true(f.apply_orders(orders))
		BattleSim.new().execute_turn(f.state)
		biter.append(_hp(f, "p2_0"))
		var g := m.run.fork()
		if on:
			Effects.apply(g.state, g.state.rules.fx.index_of("storm_sentinel_fx"), g.sids["p1_0"])
		assert_true(g.apply_orders([{"squad": "p1_0", "type": "hold"}, {"squad": "p2_0", "type": "hold"}]))
		BattleSim.new().execute_turn(g.state)
		sparked.append(_hp(g, "p2_0"))
	assert_lt(biter[1], biter[0], "biting the barbed hide hurt the biter")
	assert_lt(sparked[1], sparked[0], "the coil field sparked the nearest foe")
	# Sap Draw heals its user; Reckless Rake hurts its user: against the same
	# two ticks played without them.
	var left := {}
	for bundle: String in ["", "sap_draw_fx", "reckless_rake_fx"]:
		var f := m.run.fork()
		var st := f.state
		var me: int = f.sids["p1_0"]
		var hp: PackedInt64Array = st.units.take_column(&"hp")
		for urow in Centroids.units_of(st, st.squads.row_of(me)):
			hp[urow] = st.units.hp_max[urow] - Fixed.from_int(20)
		st.units.put_column(&"hp", hp)
		assert_true(f.apply_orders([{"squad": "p1_0", "type": "hold"}, {"squad": "p2_0", "type": "hold"}]))
		var sim := BattleSim.new()
		st.begin_turn()
		if not bundle.is_empty():
			Effects.apply(st, st.rules.fx.index_of(bundle), f.sids["p2_0"], -1, me)
		sim.runner.step(st)
		sim.runner.step(st)
		left[bundle] = _hp(f, "p1_0")
	assert_gt(left["sap_draw_fx"], left[""], "Sap Draw healed its user")
	assert_lt(left["reckless_rake_fx"], left[""], "Reckless Rake hurt its user")


## The HP left of creature `key` in run `f` (its units' own HP).
func _hp(f: WorkshopRun, key: String) -> int:
	var st := f.state
	var n := 0
	for urow in Centroids.units_of(st, st.squads.row_of(f.sids[key])):
		n += st.units.hp[urow]
	return n
