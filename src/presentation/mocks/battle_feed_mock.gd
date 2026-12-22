extends RefCounted
## Mock (sw-pd2l.10): battle lines in the war room's event feed. The feed as a
## player sees it after a turn in which one of their squads dropped an enemy
## unit in one volley (EventText.battle_line), plus the same turn's second
## first-volley kill of the same victim squad, which the feed leaves out (one
## line per victim squad per turn). Names are the squads' display names.
## Render with `hx godot mock res://src/presentation/mocks/battle_feed_mock.gd`.


static func build() -> Control:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := BattleSession.create(l.templates, l.data_hash, "duel_crossroads", 11)
	var st := s.state
	var mine := -1
	var enemy := -1
	for row in st.squads.count():
		if st.squads.player[row] == 1 and mine < 0:
			mine = st.squads.id_at(row)
		elif st.squads.player[row] == 2 and enemy < 0:
			enemy = st.squads.id_at(row)
	var names := {}
	for sq: Dictionary in s.observe(1)["squads"]:
		names[int(sq["id"])] = String(sq["name"])
	var feed: Array[String] = []
	var told := {}
	for ev: Dictionary in [
			{"type": &"unit_killed", "data": {"unit": 1, "squad": enemy, "by": mine, "one_volley": true}},
			{"type": &"unit_killed", "data": {"unit": 2, "squad": enemy, "by": mine, "one_volley": true}},
			{"type": &"unit_killed", "data": {"unit": 3, "squad": enemy, "by": mine, "one_volley": false}}]:
		var victim := int((ev["data"] as Dictionary)["squad"])
		var line := EventText.battle_line(ev, names)
		if line.is_empty() or told.has(victim):
			continue
		told[victim] = true
		feed.append("T1 · " + line)
	var root := PanelContainer.new()
	root.theme_type_variation = &"BattleColumnPanel"
	root.custom_minimum_size = Vector2(520, 0)
	var col := VBoxContainer.new()
	col.theme_type_variation = &"CardGap"
	root.add_child(col)
	col.add_child(UiTheme.label("Events", "CardHeadLabel"))
	for line in feed:
		col.add_child(UiTheme.label(line, "SmallAccentLabel", true))
	return root
