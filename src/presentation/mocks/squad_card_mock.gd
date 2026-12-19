extends RefCounted
## Mock (sw-1jy.3, sw-ll4.27.3): the squad card's segmented SIMPL meters —
## five countable segments per pool, ticks at the band floors the ruleset
## compiles, band icon + word, exact percent only at higher verbosity — and
## the activity line and per-weapon status: what the squad is doing, why its
## guns are silent (glossary words), ammo, timers, the range band against the
## target's distance, shots / hits, and the card following a playback moment.
## Live data from BattleSession.observe / inspect; the pools are flowed to
## chosen percentages so every band shows on one contact sheet. Render with
## `hx godot mock res://src/presentation/mocks/squad_card_mock.gd`.


static func build() -> Control:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := BattleSession.create(l.templates, l.data_hash, "duel_crossroads", 11)
	var mine := -1
	for q: Dictionary in s.observe(1)["squads"]:
		if q["template"] == "rifle_squad":
			mine = q["id"]
			break
	var row := s.state.squads.row_of(mine)
	var floors: Array = _squad(s, mine)["band_floor_pct"]
	var ctx := _ctx(s, l.templates)
	var root := Control.new()
	root.custom_minimum_size = Vector2(1380, 1420)
	root.add_child(UiTheme.backdrop("ScreenBackgroundPanel"))
	var sheet := VBoxContainer.new()
	sheet.theme_type_variation = &"ListGap"
	sheet.position = Vector2(24, 18)
	root.add_child(sheet)
	sheet.add_child(UiTheme.label("Squad card: SIMPL meters, activity and weapon status", "SubheadLabel"))
	var marks := PackedStringArray()
	for f in floors.slice(1):
		marks.append(str(f))
	sheet.add_child(UiTheme.label("Five segments per pool; ticks at the compiled band floors (%s), read from the observation, never the UI. "
		% " / ".join(marks) + "Band icon + word always, never colour alone; the exact percent only at higher verbosity. "
		+ "Live BattleSession.observe data, pools flowed to the shown percentages.", "SmallDimLabel", true))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 24)
	sheet.add_child(line)
	line.add_child(_variant(s, row, mine, _mid_band(floors), false, ctx, "One band per pool",
		"Broken through Surging, top to bottom. Each segment spans one band."))
	var edges := []
	for b in range(1, floors.size()):
		edges.append(int(floors[b]))
	edges.append(100)
	line.add_child(_variant(s, row, mine, edges, false, ctx, "Fills ending on a threshold",
		"Each fill stops exactly at a tick: the segment edge and the band floor agree."))
	line.add_child(_variant(s, row, mine, _mid_band(floors), true, ctx, "Higher verbosity",
		"Adds value / capacity and the exact percent."))
	# Activity and weapon status (sw-ll4.27.3), live inspection data.
	sheet.add_child(UiTheme.label("Activity and weapon status: the glossary's words for the simulation's codes; "
		+ "every number is the simulation's. The playback card follows the shown moment (engaged, its volley's "
		+ "victim and distance), not the end of the turn.", "SmallDimLabel", true))
	var line2 := HBoxContainer.new()
	line2.add_theme_constant_override("separation", 24)
	sheet.add_child(line2)
	line2.add_child(_wrap("Holding position", "The hold-position order still fires: HOLDING is not 'holding fire'. "
		+ "Units with identical state share one line ('Troopers 1-7: ...'); a unit that differs keeps its own. "
		+ "The Order line is gone while the activity already says Holding position.",
		SquadCard.build(_squad(s, mine), s.inspect(1, mine), 1, s.state.rules.tps, false, ctx)))
	# The status row shows a squad that took casualties: two troopers down,
	# so the card also reads its strength at less than full.
	var st := s.state
	var enemy := -1
	for r in st.squads.count():
		if st.squads.player[r] == 2 and st.squads.is_active(r):
			enemy = st.squads.id_at(r)
			break
	var us := Centroids.units_of(st, row)
	for i in [6, 7]:
		Health.queue(st, -1, enemy, st.units.id_at(us[i]), mine, 99 * Fixed.ONE, 0)
	HealthSystem.new().run(st)
	st.commands.apply(st)
	Centroids.update(st)
	us = Centroids.units_of(st, row)
	st.units.set_value(st.units.id_at(us[0]), &"reload", 12)
	st.units.set_value(st.units.id_at(us[1]), &"cooldown", 25)
	line2.add_child(_wrap("Held fire: timers", "Reloading and cooling down, in words and seconds (ticks / tps), "
		+ "with the progress already done. Reload and cooldown tick together: the wait is the longer one, "
		+ "and the bar tracks it. Higher verbosity adds the exact tick counts.",
		SquadCard.build(_squad(s, mine), s.inspect(1, mine), 1, st.rules.tps, false, ctx)))
	line2.add_child(_playback_variant(s, mine, ctx))
	return root


## One card per meter variant: flow every pool to its percent, re-observe.
static func _variant(s: BattleSession, row: int, mine: int, percents: Array, verbose: bool, ctx: Dictionary,
		title: String, note: String) -> Control:
	var st := s.state
	for p in 5:
		var cap := Pools.capacity(st, row, p)
		Pools.flow(st, row, p, Fixed.round_div(int(percents[p]) * cap, 100) - Pools.value(st, row, p), &"mock")
	return _wrap(title, note, SquadCard.build(_squad(s, mine), {}, 1, st.rules.tps, verbose, ctx))


static func _wrap(title: String, note: String, card: Control) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"BattleColumnPanel"
	panel.custom_minimum_size = Vector2(420, 0)
	var col := VBoxContainer.new()
	col.theme_type_variation = &"CardGap"
	panel.add_child(col)
	col.add_child(UiTheme.label(title, "CardHeadLabel"))
	col.add_child(UiTheme.label(note, "CaptionDimLabel", true))
	col.add_child(card)
	return panel


## The card at a playback moment: what the moment's observation and inspection
## say (GameClient.playback_moment, playback_inspect), by hand, with the shots
## and hits the turn's record adds (SquadCard.tally).
static func _playback_variant(s: BattleSession, mine: int, ctx: Dictionary) -> Control:
	var units := []
	for i in 2:
		var u: Dictionary = (s.inspect(1, mine)["units"] as Array)[i].duplicate(true)
		u.merge({"id": i + 1, "ammo": 29 + i, "magazine": 30, "reload": 0, "cooldown": 0,
			"hold": BattleActivity.Hold.NONE, "victim": 99 if i == 0 else -1, "victim_dist": 39 * Fixed.ONE if i == 0 else 0}, true)
		units.append(u)
	var squad := _squad(s, mine).duplicate()
	squad.merge({"id": 101, "alive": 2, "size": 2, "activity": BattleActivity.Squad.ENGAGED, "target": 202}, true)
	var rec := {"volleys": [[1, 1, 99, true]], "hits": [[1, 99, 3 * Fixed.ONE, 1]]}
	var insp := SquadCard.tally(rec, 1, {"id": 101, "activity": BattleActivity.Squad.ENGAGED, "target": 202, "units": units})
	var pctx := ctx.duplicate()
	pctx["target_name"] = "Enemy squad"
	return _wrap("Playback moment", "The shown frame, not the end of the turn: engaged, the volley's victim at "
		+ "39 m against the range band, ammo spent, 1 shot / 1 hit so far.",
		SquadCard.build(squad, insp, 1, s.state.rules.tps, false, pctx))


static func _ctx(s: BattleSession, t: TemplateTable) -> Dictionary:
	var names := {}
	for wid: String in s.state.rules.weapon_index:
		names[wid] = String(t.values_of(wid).get("name", wid))
	return {"rules": s.state.rules, "weapon_names": names, "glossary": Glossary.from_templates(t)}


static func _squad(s: BattleSession, mine: int) -> Dictionary:
	for q: Dictionary in s.observe(1)["squads"]:
		if q["id"] == mine:
			return q
	return {}


## A percent safely inside each band, derived from the compiled floors.
static func _mid_band(floors: Array) -> Array:
	var out := []
	for b in floors.size():
		var hi := int(floors[b + 1]) if b + 1 < floors.size() else 100
		out.append((int(floors[b]) + hi) / 2)
	return out
