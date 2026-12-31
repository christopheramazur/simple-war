extends RefCounted
## Mock: fog of war in a battle (sw-ln92.12). Two squads of player 1 have
## walked into the crossroads: black is unknown, dim was seen, bright is in
## sight. Render with
## `hx godot mock res://src/presentation/mocks/battle_fog_mock.gd`.

const ONE := Fixed.ONE


static func build() -> Control:
	var d := BattleDriver.start("duel_crossroads_fog", 5, 1)
	var s := d.battle_session()
	for turn in 4:
		var orders := []
		for q: Dictionary in s.observe(1)["squads"]:
			if int(q["player"]) == 1 and bool(q.get("on_field", true)):
				orders.append({"squad": q["id"], "type": "move", "x": (110 + 20 * (orders.size() % 3)) * ONE, "y": (30 + 22 * orders.size()) * ONE, "run": true})
		s.submit_orders(1, orders.slice(0, 3))
		d.end_turn()
	var root := Control.new()
	root.custom_minimum_size = Vector2(1200, 640)
	var v := ContextView.new()
	v.art = ArtSet.core()
	v.terrain_colors = ContextView.feature_colors(WorkshopRun.loader_for("core").templates)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(v)
	v.show_battle(s.observe(1), {"terrain": s.known_rules(1)})
	return root
