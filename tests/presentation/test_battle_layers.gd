extends GutTest
## What the workshop shows, any battle can (sw-ln92.15, AGENTS.md §5.7): a
## plain skirmish battle against the AI, recorded by the war room's own
## recorder, drawn with the shared layers over it. No workshop class is used.

var _view: ContextView
var _state: BattleState
var _rec: Dictionary


## Plays the standalone battle screen's battle until somebody fires, and shows
## that turn as the war room does.
func before_each() -> void:
	var driver := BattleDriver.start("duel_crossroads", 1, 1)
	assert_not_null(driver, BattleSession.last_error)
	_state = driver.battle_session().state
	for row in _state.squads.count():
		if _state.squads.player[row] != 1:
			BattleOrders.set_order(_state, 0, BattleSquads.Order.ATTACK_MOVE, _state.squads.cx[row], _state.squads.cy[row], -1, 0)
			BattleOrders.set_order(_state, row, BattleSquads.Order.ATTACK_MOVE, _state.squads.cx[0], _state.squads.cy[0], -1, 0)
	var sim := BattleSim.new()
	for _t in 12:
		_rec = BattleProjection.entry(OverworldSessionClock.record_turn(sim, _state), Perspective.omniscient())
		if not (_rec["flights"] as Array).is_empty():
			break
	_view = ContextView.new()
	_view.size = Vector2(900, 700)
	add_child_autofree(_view)


func test_every_layer_draws_over_an_ordinary_battle() -> void:
	var overlay := DebugOverlay.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.add_child(overlay)
	overlay.attach(_view)
	for layer in DebugOverlay.LAYERS:
		overlay.set_layer(layer, true)
	_view.show_playback(_rec, 1.0)
	var frame := BattleLayers.capture(_state, BattleRoute.new(), Perspective.omniscient())
	overlay.show_frame(frame)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_gt((frame["units"] as Array).size(), 0)
	assert_gt(overlay.draws, 0, "the overlay drew")
	assert_eq(overlay.view, _view)


func test_shots_are_drawn_where_the_battle_had_them() -> void:
	assert_gt((_rec["flights"] as Array).size(), 0, "somebody fired within twelve turns")
	var fx := BattleFx.from_playback(_rec)
	var fl: Array = (_rec["flights"] as Array).filter(func(f: Array) -> bool: return float(f[8]) > 0.0)[0]
	var way: Vector2 = (fl[4] - fl[3]).normalized()
	var drawn := fx.projectiles(float(fl[0]) - 0.5).filter(func(p: Dictionary) -> bool: return p["shooter"] == fl[2])
	assert_gt(drawn.size(), 0, "in the air half a tick after it left")
	assert_true(drawn.any(func(p: Dictionary) -> bool:
		return (p["at"] as Vector2).distance_to(fl[3] + way * float(fl[8]) * 0.5) < 0.01), "half a step out of its own muzzle")
