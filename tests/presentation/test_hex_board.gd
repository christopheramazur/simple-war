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
	var mine := b.place("commander", 3)
	var mark := b.place("commander", 9)
	assert_gt(Vector2(mine["at"]).distance_to(mark["at"]), 2.0 * float(mine["radius"]), "side by side")
	assert_true(mark["last_seen"])
	assert_false(b.place("band", 3).is_empty(), "a band's ID is its own, not a commander's")
	assert_lt(float(mine["radius"]), float(b.place("band", 3)["radius"]), "two on a hex are drawn smaller than one")
	assert_true(b.mover_at(0, Vector2(mark["at"]) * K, S), "a mark is over what lies under it")


## The viewer's own stand first (on the left), so in a battle's hex the sides
## face each other; and what does not fit the row is counted.
func test_the_viewers_own_forces_stand_first() -> void:
	var b := _board()
	_sync(b, _obs({0: _plot(0)}, {"player": 2, "commanders": [{"id": 1, "player": 1, "plot": 0}, {"id": 5, "player": 2, "plot": 0}],
		"detachments": [{"id": 8, "player": 1, "plot": 0}, {"id": 9, "player": 2, "plot": 0}]}))
	var x := func(kind: String, id: int) -> float: return Vector2(b.place(kind, id)["at"]).x
	assert_lt(x.call("commander", 5), x.call("band", 9))
	assert_lt(x.call("band", 9), x.call("commander", 1))
	assert_true(b.place("band", 8).is_empty(), "no room for a fourth")
	assert_eq(int(b.more[0]["n"]), 1)
	# However many of one's own are there, the enemy among them is shown.
	_sync(b, _obs({0: _plot(0)}, {"player": 2, "commanders": [{"id": 5, "player": 2, "plot": 0}],
		"detachments": [{"id": 6, "player": 2, "plot": 0}, {"id": 7, "player": 2, "plot": 0}, {"id": 8, "player": 1, "plot": 0}]}))
	assert_lt(x.call("commander", 5), x.call("band", 6))
	assert_lt(x.call("band", 6), x.call("band", 8))
	assert_true(b.place("band", 7).is_empty(), "the second band of one's own waits")


## A walking force stands in neither hex. It sets off from where it stood and
## arrives where it will stand, and those it leaves or joins move over as it
## goes, so nothing ever jumps.
func test_a_walker_goes_from_its_place_to_the_next() -> void:
	var b := _board()
	var cam := HexCamera.new()
	cam.width = 5
	cam.height = 2
	var a := {"id": 1, "player": 1, "plot": 0}
	var c := {"id": 2, "player": 1, "plot": 0}
	var there := {"id": 3, "player": 1, "plot": 1}
	var plots := {0: _plot(0), 1: _plot(1)}
	_sync(b, _obs(plots, {"commanders": [a, c, there]}))
	var stood := b.place("commander", 2).duplicate()
	var other := b.place("commander", 1).duplicate()
	var greets := b.place("commander", 3).duplicate()
	var walk := {"kind": "commander", "record": c, "from": 0, "to": 1, "part": 0.0, "alpha": 1.0}
	var obs := _obs(plots, {"commanders": [a, c, there]})
	_sync(b, obs, [walk])
	assert_true(b.place("commander", 2).is_empty(), "it stands nowhere")
	assert_almost_eq(HexBoard.walker_point(b.walking[0], cam, K), cam.centre(0) + Vector2(stood["at"]) * K, Vector2(0.01, 0.01))
	assert_almost_eq(Vector2(b.place("commander", 1)["at"]), Vector2(other["at"]), Vector2(0.01, 0.01), "nobody has moved yet")
	assert_almost_eq(Vector2(b.place("commander", 3)["at"]), Vector2(greets["at"]), Vector2(0.01, 0.01))
	walk["part"] = 1.0
	_sync(b, obs, [walk])
	var arrives := HexBoard.walker_point(b.walking[0], cam, K)
	var size: float = b.walking[0]["to_radius"]
	var made_room := b.place("commander", 3).duplicate()
	var arrived := c.duplicate()
	arrived["plot"] = 1
	_sync(b, _obs(plots, {"commanders": [a, there, arrived]}))
	assert_almost_eq(arrives, cam.centre(1) + Vector2(b.place("commander", 2)["at"]) * K, Vector2(0.01, 0.01))
	assert_almost_eq(size, float(b.place("commander", 2)["radius"]), 0.01, "at the size it will stand in")
	assert_almost_eq(Vector2(made_room["at"]), Vector2(b.place("commander", 3)["at"]), Vector2(0.01, 0.01), "and the other had moved over")
	assert_true(b.walking.is_empty())
