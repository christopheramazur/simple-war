extends RefCounted
## Mock: status marks (sw-ll4.27.6). Our mortar team selected, with its units
## in the states the marks name: one firing (crosshair), one cooling down
## (hourglass, no crosshair), one holding fire out of range (filled square),
## one moving; an enemy unit reloading. The tooltips of the marks sit on the
## right, as a hover shows them. Render with
## `hx godot mock res://src/presentation/mocks/status_marks_mock.gd`.

const ONE := Fixed.ONE


static func build() -> Control:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var r := BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	var s := BattleSetup.create(1, r, 5)
	var col: PackedByteArray = s.squads.take_column(&"withdrawn")
	for row in s.squads.count():
		col[row] = 1
	s.squads.put_column(&"withdrawn", col)
	var m := BattleSetup.spawn_squad(s, 1, r.squad_index("mortar_team"), 70 * ONE, 50 * ONE, 0)
	BattleSetup.spawn_squad(s, 1, r.squad_index("scout_team"), 125 * ONE, 66 * ONE, 0)
	BattleSetup.spawn_squad(s, 2, r.squad_index("rifle_squad"), 150 * ONE, 50 * ONE, 32768)
	BattleSetup.spawn_squad(s, 2, r.squad_index("heavy_weapons_team"), 150 * ONE, 25 * ONE, 32768)
	Centroids.update(s)
	VisionSystem.new().run(s)
	var obs := BattleSession.observe_state(s, 1)
	_set_states(obs, m)
	var root := Control.new()
	root.custom_minimum_size = Vector2(900, 520)
	var v := ContextView.new()
	v.art = ArtSet.core()
	v.terrain_colors = ContextView.feature_colors(l.templates)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_right = -300.0
	root.add_child(v)
	v.show_battle(obs, {"selected": [m], "terrain": r})
	v.set_camera(6.0, Vector2(70, 50))
	var tips := VBoxContainer.new()
	tips.position = Vector2(596, 24)
	tips.add_theme_constant_override("separation", 10)
	root.add_child(tips)
	for mark: Dictionary in _samples():
		var tip := GlossaryTooltip.new()
		tips.add_child(tip)
		tip.show_tip(StatusMarks.mark_tip(mark))
	return root


## Patches the mortar team's units into the states the marks name, and one
## enemy unit into reloading. Units are taken in order of the squad's roster.
static func _set_states(obs: Dictionary, squad: int) -> void:
	var mine: Array = []
	var enemy: Dictionary = {}
	for u: Dictionary in obs["units"]:
		if u["squad"] == squad:
			mine.append(u)
		elif enemy.is_empty() and not u.has("hold"):  # only own units carry a hold reason
			enemy = u
	if mine.size() >= 3:
		# Cooling down after a shot: the sim's ACT_ATTACKING bit is set, but
		# no crosshair (the unit did not fire this tick).
		mine[0]["acts"] = BattleSession.ACT_ATTACKING
		mine[0]["hold"] = BattleActivity.Hold.COOLDOWN
		mine[0]["cooldown"] = 3
		mine[0]["fired"] = false
		# Fired on the last tick: the crosshair (the observation's fired flag).
		mine[1]["acts"] = BattleSession.ACT_ATTACKING
		mine[1]["hold"] = BattleActivity.Hold.NONE
		mine[1]["fired"] = true
		# Holding fire: its target is beyond its range.
		mine[2]["hold"] = BattleActivity.Hold.OUT_OF_RANGE
		mine[2]["acts"] = 0
		# Moving under orders as well: a unit can walk and hold fire at once.
		mine[mini(3, mine.size() - 1)]["acts"] = BattleSession.ACT_MOVING
	if not enemy.is_empty():
		enemy["acts"] = BattleSession.ACT_RELOADING


## One sample per mark kind the tooltips can show, for the legend column.
static func _samples() -> Array:
	return [
		{"kind": StatusMarks.ENGAGED, "own": true, "target": "Rifle squad"},
		{"kind": StatusMarks.COOLDOWN, "own": true, "hold": BattleActivity.Hold.COOLDOWN, "seconds": 0.3},
		{"kind": StatusMarks.HOLDING, "own": true, "hold": BattleActivity.Hold.OUT_OF_RANGE},
		{"kind": StatusMarks.RELOADING, "own": false},
		{"kind": StatusMarks.HEALTH, "own": true, "value": 0.62},
		{"kind": StatusMarks.SPOTTED, "own": false},
	]
