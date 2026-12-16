extends RefCounted
## Mock: the pair-relation tooltip (sw-bafi.7). Our mortar team is selected;
## each tooltip is what hovering an enemy squad shows, from the sim's own
## relation facts (SquadRelation, through RelationText and RelationTip): the
## enemy in range, an enemy out of range, and a mortar falling back from the
## enemy it can reach. The tooltips sit on the right, as a hover shows them.
## Render with
## `hx godot mock res://src/presentation/mocks/relation_tooltip_mock.gd`.

const ONE := Fixed.ONE


static func build() -> Control:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var r := BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	var glossary := Glossary.from_templates(l.templates)
	var s := BattleSetup.create(1, r, 5)
	var col: PackedByteArray = s.squads.take_column(&"withdrawn")
	for row in s.squads.count():
		col[row] = 1
	s.squads.put_column(&"withdrawn", col)
	var m := BattleSetup.spawn_squad(s, 1, r.squad_index("mortar_team"), 70 * ONE, 50 * ONE, 0)
	BattleSetup.spawn_squad(s, 1, r.squad_index("scout_team"), 125 * ONE, 66 * ONE, 0)
	var near := BattleSetup.spawn_squad(s, 2, r.squad_index("rifle_squad"), 140 * ONE, 50 * ONE, 32768)
	var far := BattleSetup.spawn_squad(s, 2, r.squad_index("heavy_weapons_team"), 170 * ONE, 50 * ONE, 32768)
	Centroids.update(s)
	VisionSystem.new().run(s)
	# Each row: the caption, the enemy's template, its tooltip.
	var rows := [
		["In range", "rifle_squad", RelationTip.from_facts(SquadRelation.facts(s, 1, m, near), glossary)],
		["Out of range", "heavy_weapons_team", RelationTip.from_facts(SquadRelation.facts(s, 1, m, far), glossary)],
	]
	# Falling back from the nearest enemy in reach: the own order, as the
	# sim keeps it, then read the relation and put the order back.
	var row := s.squads.row_of(m)
	var order := s.squads.order[row]
	s.squads.order[row] = BattleSquads.Order.FALL_BACK
	rows.append(["Falling back", "rifle_squad", RelationTip.from_facts(SquadRelation.facts(s, 1, m, near), glossary)])
	s.squads.order[row] = order

	var obs := BattleSession.observe_state(s, 1)
	var root := Control.new()
	root.custom_minimum_size = Vector2(1000, 640)
	var v := ContextView.new()
	v.art = ArtSet.core()
	v.terrain_colors = ContextView.feature_colors(l.templates)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_right = -320.0
	root.add_child(v)
	v.show_battle(obs, {"selected": [m], "terrain": r})
	v.set_camera(1.5, Vector2(110, 55))
	var tips := VBoxContainer.new()
	tips.position = Vector2(700, 24)
	tips.add_theme_constant_override("separation", 14)
	root.add_child(tips)
	for entry: Array in rows:
		var caption := Label.new()
		caption.text = "%s: %s x %s" % [entry[0], EventText.squad_name("mortar_team"), EventText.squad_name(entry[1])]
		caption.custom_minimum_size = Vector2(GlossaryTooltip.WIDTH, 0)
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tips.add_child(caption)
		var tip := GlossaryTooltip.new()
		tips.add_child(tip)
		tip.show_tip(entry[2] as Dictionary)
	return root
