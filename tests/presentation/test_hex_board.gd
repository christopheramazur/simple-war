extends GutTest
## HexBoard (GDD 04 §4.8): what stands where on the overworld as it is drawn
## and picked: explored and surveyed hexes, standing and walking forces, marks
## of forces last seen. (Layouts of single hexes: test_context_view_hex.gd.)

const NAMES := ["hex_plains", "hex_village", "hex_forest"]
const VALUES := {
	"hex_plains": {"layer": "ground", "draw_order": 0, "color": "5d6b4c"},
	"hex_forest": {"layer": "ground", "draw_order": 2, "color": "3f5a40"},
	"hex_village": {"layout_priority": 3, "name": "Village"},
}
const S := 64.0
const K := S / 1000.0


func _plot(p: int, extra: Array = [], visible: bool = true) -> Dictionary:
	return {"visible": visible, "turn": 1, "features": [{"id": 100 + p, "tmpl": 0, "owner": 0}] + extra}


func _village(p: int, owner: int = 0) -> Dictionary:
	return {"id": 200 + p, "tmpl": 1, "owner": owner}


func _obs(plots: Dictionary, more: Dictionary = {}) -> Dictionary:
	var out := {"width": 5, "height": 2, "plots": plots}
	out.merge(more)
	return out


func _board() -> HexBoard:
	var b := HexBoard.new()
	for id: String in VALUES:
		b.feature_info[id] = HexBoard.info(id, VALUES[id])
	return b


func _sync(b: HexBoard, obs: Dictionary, walkers: Array = []) -> void:
	b.sync(obs, PackedStringArray(NAMES), walkers)


func test_a_surveyed_hex_is_laid_out_and_picked_like_an_explored_one() -> void:
	var b := _board()
	_sync(b, _obs({0: _plot(0)}, {"surveyed": {1: {"features": [{"id": 101, "tmpl": 2, "owner": 0}, _village(1, -1)]}}}))
	assert_true(b.is_surveyed(1))
	assert_false(b.is_surveyed(0))
	assert_eq(int(b.layout(1)["ground"]), 2)
	var at := Vector2(b.layout(1)["lay"]["points"][0]) * K
	assert_eq(b.site_at(1, at, S), 201)
	assert_eq(b.site_at(2, Vector2.ZERO, S), -1, "nothing is known of hex 2")
	# Walked up to: the same hex, now explored.
	_sync(b, _obs({0: _plot(0), 1: _plot(1, [_village(1, 2)])}))
	assert_false(b.is_surveyed(1))
	assert_eq(int(b.layout(1)["ground"]), 0, "as it is known now")


func test_a_hex_no_longer_known_is_dropped() -> void:
	var b := _board()
	_sync(b, _obs({0: _plot(0), 1: _plot(1)}))
	_sync(b, _obs({0: _plot(0)}))
	assert_true(b.layout(1).is_empty())
	assert_true(b.known(1).is_empty())


func test_the_ground_texture_follows_the_ground() -> void:
	var b := _board()
	_sync(b, _obs({0: _plot(0)}))
	b.ground_field()
	var plains := b._field.get_pixel(0, 0)  # headless Godot does not carry a texture's updates
	_sync(b, _obs({0: _plot(0, [{"id": 7, "tmpl": 2, "owner": 0}])}))
	assert_ne(b._field.get_pixel(0, 0), plains, "a forest now")
	assert_eq(b._field.get_pixel(4, 1), plains, "unknown hexes are bare")


func test_forces_and_last_seen_marks_share_a_hexs_lane() -> void:
	var b := _board()
	_sync(b, _obs({0: _plot(0)}, {"commanders": [{"id": 3, "player": 1, "plot": 0}],
		"contacts": [{"kind": "commander", "id": 9, "player": 2, "plot": 0, "turn": 1}, {"kind": "band", "id": 3, "player": 2, "plot": 4, "turn": 1}]}))
	assert_ne(b.slot("commander", 3), b.slot("commander", 9), "side by side")
	assert_gte(b.slot("band", 3), 0, "a band's ID is its own, not a commander's")
	assert_eq(int(b.crowd[0]), 2)
	assert_lt(b.token_radius(0, K), b.token_radius(4, K), "two on a hex are drawn smaller than one")
	assert_true(b.mover_at(0, b.lane_point(0, b.slot("commander", 9), K), S), "a mark is over what lies under it")


## A walking force stands in neither hex. It sets off from the slot it stood
## in and arrives in the one that is free, so it never jumps.
func test_a_walker_goes_from_its_slot_to_the_free_one() -> void:
	var b := _board()
	var cam := HexCamera.new()
	cam.width = 5
	cam.height = 2
	var a := {"id": 1, "player": 1, "plot": 0}
	var c := {"id": 2, "player": 1, "plot": 0}
	var there := {"id": 3, "player": 1, "plot": 1}
	var plots := {0: _plot(0), 1: _plot(1)}
	_sync(b, _obs(plots, {"commanders": [a, c, there]}))
	var stood := b.lane_point(0, b.slot("commander", 2), K)
	assert_ne(stood, b.lane_point(0, b.slot("commander", 1), K))
	var walk := {"kind": "commander", "record": c, "from": 0, "to": 1, "part": 0.0, "alpha": 1.0}
	_sync(b, _obs(plots, {"commanders": [a, c, there]}), [walk])
	assert_eq(b.slot("commander", 2), -1)
	assert_eq(int(b.crowd[0]), 1)
	assert_almost_eq(b.walker_point(walk, cam, K), cam.centre(0) + stood, Vector2(0.01, 0.01))
	walk["part"] = 1.0
	var arrives := b.walker_point(walk, cam, K)
	var size := b.walker_radius(walk, K)
	var arrived := c.duplicate()
	arrived["plot"] = 1
	_sync(b, _obs(plots, {"commanders": [a, there, arrived]}))
	assert_almost_eq(arrives, cam.centre(1) + b.lane_point(1, b.slot("commander", 2), K), Vector2(0.01, 0.01))
	assert_almost_eq(size, b.token_radius(1, K), 0.01, "at the size it will stand in")
