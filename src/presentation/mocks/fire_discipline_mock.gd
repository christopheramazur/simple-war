extends RefCounted
## Mock (sw-pd2l.8, U1 D8): fire discipline at work. The squad card's "Fire
## discipline: focus K of N, coordination c%" line for one rifle squad under
## the prowess policy at three Prowess levels, engaged with an enemy squad;
## the line's tooltip (the glossary term with the same live value); and the
## event line for a unit killed by the first volley that landed on it. Live
## BattleSession data: every number is Inspection.fire, i.e. TargetPolicy's.
## Render with `hx godot mock res://src/presentation/mocks/fire_discipline_mock.gd`.

const LEVELS: Array = [[20, "Fraying Prowess"], [50, "Neutral Prowess"], [95, "Surging Prowess"]]


static func build() -> Control:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := BattleSession.create(l.templates, l.data_hash, "duel_crossroads", 11)
	var st := s.state
	var mine := -1
	var enemy := -1
	for row in st.squads.count():
		if st.squads.player[row] == 1 and mine < 0 and st.rules.squad_ids[st.squads.tmpl[row]] == "rifle_squad":
			mine = st.squads.id_at(row)
		elif st.squads.player[row] == 2 and enemy < 0:
			enemy = st.squads.id_at(row)
	var row := st.squads.row_of(mine)
	var g := Glossary.from_templates(l.templates)
	var ctx := {"rules": st.rules, "glossary": g, "target_name": "Enemy squad"}
	st.squads.set_value(mine, &"fire_policy", TargetPolicy.PROWESS)
	st.squads.set_value(mine, &"engaged", enemy)
	var root := Control.new()
	root.custom_minimum_size = Vector2(1380, 700)
	root.add_child(UiTheme.backdrop("ScreenBackgroundPanel"))
	var sheet := VBoxContainer.new()
	sheet.theme_type_variation = &"ListGap"
	sheet.position = Vector2(24, 18)
	root.add_child(sheet)
	sheet.add_child(UiTheme.label("Fire discipline: focus K of N, coordination c%", "SubheadLabel"))
	sheet.add_child(UiTheme.label("The prowess policy at three Prowess levels, engaged. K = 1 + (1 - q)(N - 1): each "
		+ "shooter takes the nearest of the K best targets in kill priority; N is the engaged squad's living units "
		+ "(per volley the sim's N is those in reach, at most this). Values from Inspection.fire, the numbers "
		+ "TargetPolicy fires with. The tooltip is the glossary term with the same value.", "SmallDimLabel", true))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 24)
	sheet.add_child(line)
	var tip_text := ""
	for lv: Array in LEVELS:
		var cap := Pools.capacity(st, row, BattleSquads.PROWESS)
		Pools.flow(st, row, BattleSquads.PROWESS, Fixed.round_div(int(lv[0]) * cap, 100) - Pools.value(st, row, BattleSquads.PROWESS), &"mock")
		var insp := s.inspect(1, mine)
		var squad := _squad(s, mine)
		var model := SquadCard.model(squad, insp, 1, st.rules.tps, false, ctx)
		var tip := g.tooltip("term_fire_discipline", {"inspection": insp})
		tip_text = "%s: %s\n%s\nSee: %s" % [tip["title"], tip["text"], tip["value"], ", ".join(PackedStringArray(tip["see"]))]
		line.add_child(_wrap("%s (%d%%)" % [lv[1], lv[0]], "Inspection.fire: q %s, coordination %s%%, N %d, K %s." % [
			Fixed.to_display(int(insp["fire"]["q"]) * 100) + "%", Fixed.to_display(insp["fire"]["coord"]),
			int(insp["fire"]["n"]), Fixed.to_display(insp["fire"]["k"])], UiPanel.build("squad_card", _head(model))))
	var line2 := HBoxContainer.new()
	line2.add_theme_constant_override("separation", 24)
	sheet.add_child(line2)
	line2.add_child(_wrap("Tooltip on the line (Surging)", "Hover the Fire discipline line: term, definition, the live value, "
		+ "and the terms it leans on.", UiTheme.label(tip_text, "SmallLabel", true)))
	var ev := {"type": &"unit_killed", "data": {"unit": 1, "squad": enemy, "by": mine, "one_volley": true}}
	var names := {mine: "Rifle squad", enemy: "Enemy squad"}
	line2.add_child(_wrap("Event: first-volley kill", "unit_killed carries one_volley when the unit was at full HP as "
		+ "the tick's hits began; EventText.battle_line words it.", UiTheme.label(EventText.battle_line(ev, names), "SmallAccentLabel", true)))
	return root


## The card's top through the Fire discipline line and the first weapon head.
static func _head(model: Dictionary) -> Dictionary:
	var items: Array = []
	for it: Dictionary in model["items"]:
		if it.get("head", "") == "Weapons":
			break
		items.append(it)
	return {"items": items}


static func _squad(s: BattleSession, sid: int) -> Dictionary:
	for q: Dictionary in s.observe(1)["squads"]:
		if int(q["id"]) == sid:
			return q
	return {}


static func _wrap(title: String, note: String, body: Control) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"BattleColumnPanel"
	panel.custom_minimum_size = Vector2(420, 0)
	var col := VBoxContainer.new()
	col.theme_type_variation = &"CardGap"
	panel.add_child(col)
	col.add_child(UiTheme.label(title, "CardHeadLabel"))
	col.add_child(UiTheme.label(note, "CaptionDimLabel", true))
	col.add_child(body)
	return panel
