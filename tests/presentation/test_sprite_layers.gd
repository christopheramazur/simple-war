extends GutTest
## Soldiers from parts (sw-iqil): a body sheet with its weapon and wargear
## as layers baked over it once, chosen by the unit's weapon and defense,
## and the battle view's detail by zoom.

const W := 4
const H := 2


## An 8-facing sheet of one frame filled with `col` at pixel `at`.
func _sheet(col: Color, at: Vector2i, w: int = W, h: int = H) -> Image:
	var img := Image.create(w, h * ArtSprite.DIRS.size(), false, Image.FORMAT_RGBA8)
	img.set_pixelv(at, col)
	return img


func _loader(images: Dictionary) -> Callable:
	return func(ref: String) -> Image: return images.get(ref)


func test_layers_are_baked_over_the_body_in_z_order() -> void:
	var images := {
		"body": _sheet(Color.RED, Vector2i(0, 0)),
		"gun": _sheet(Color.GREEN, Vector2i(1, 0)),
		"pack": _sheet(Color.BLUE, Vector2i(1, 0)),
		"odd": _sheet(Color.WHITE, Vector2i(2, 0), W + 1),
	}
	var block := {"anims": {"idle": "body"}, "w": W, "h": H, "ax": 2, "ay": 2}
	var layers := [{"slot": "weapon", "anims": {"idle": "gun"}, "z": 1},
		{"slot": "pack", "anims": {"idle": "pack"}}, {"slot": "odd", "anims": {"idle": "odd"}}]
	var s := ArtSprite.from_block(block, _loader(images), layers)
	assert_not_null(s)
	var img: Image = (s.sheets["idle"] as CanvasTexture).diffuse_texture.get_image()
	assert_eq(img.get_pixel(0, 0), Color.RED, "the body")
	assert_eq(img.get_pixel(1, 0), Color.GREEN, "the gun (z 1) over the pack (z 0)")
	assert_eq(img.get_pixel(2, 0).a, 0.0, "a layer of another size is left out")
	assert_true(img.has_mipmaps(), "mipmaps for far zooms")
	assert_eq((s.sheets["idle"] as CanvasTexture).texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
	assert_eq(images["body"].get_pixel(1, 0).a, 0.0, "the body's own image is untouched")


func _table() -> TemplateTable:
	var body := {"anims": {"idle": "body"}, "w": W, "h": H, "ax": 2, "ay": 2,
		"layers": [{"slot": "weapon", "anims": {"idle": "rifle_l"}}, {"slot": "pack", "anims": {"idle": "pack_l"}}]}
	return TemplateTable.build([
		{"id": "rifle", "kind": "weapon", "values": {"range": 40, "sprite_layer": {"slot": "weapon", "anims": {"idle": "rifle_l"}}}},
		{"id": "lmg", "kind": "weapon", "values": {"range": 50, "sprite_layer": {"slot": "weapon", "anims": {"idle": "lmg_l"}}}},
		{"id": "mortar", "kind": "weapon", "values": {"range": 90}},
		{"id": "plates", "kind": "defense", "values": {"sprite_layer": {"slot": "armour", "anims": {"idle": "plates_l"}}}},
		{"id": "trooper", "kind": "unit", "values": {"sprite": body, "weapon": "rifle"}},
		{"id": "gunner", "parent": "trooper", "values": {"weapon": "lmg"}},
		{"id": "mortarman", "parent": "trooper", "values": {"weapon": "mortar"}},
		{"id": "breacher", "parent": "trooper", "values": {"defense": "plates"}},
		{"id": "sergeant", "parent": "trooper", "values": {"icon": "badge"}},
	])


func _ids(layers: Array) -> Array:
	var out := []
	for l: Dictionary in layers:
		out.append(l["anims"]["idle"])
	out.sort()
	return out


func test_a_variant_soldier_takes_its_weapon_and_armour_layers() -> void:
	var t := _table()
	assert_eq(_ids(ArtSet.kit_layers(t, "trooper")), ["pack_l", "rifle_l"])
	assert_eq(_ids(ArtSet.kit_layers(t, "gunner")), ["lmg_l", "pack_l"], "the LMG replaces the rifle")
	assert_eq(_ids(ArtSet.kit_layers(t, "mortarman")), ["pack_l", "rifle_l"], "a weapon without art keeps the default")
	assert_eq(_ids(ArtSet.kit_layers(t, "breacher")), ["pack_l", "plates_l", "rifle_l"], "armour adds its slot")


func test_units_with_the_same_look_share_one_sheet() -> void:
	var l := PackageLoader.new()
	l.templates = _table()
	var art := ArtSet.from_loader(l)
	var images := {}
	for ref: String in ["body", "rifle_l", "lmg_l", "pack_l", "plates_l"]:
		images[ref] = _sheet(Color.RED, Vector2i(0, 0))
	art._img = images
	var trooper := art.sprite("trooper")
	assert_not_null(trooper)
	assert_same(art.sprite("sergeant"), trooper, "same body and kit: one baked sheet")
	assert_ne(art.sprite("gunner"), trooper)
	assert_null(art.sprite("mortarman"), "its mortar has no art: its icon, not a rifleman")


func test_detail_follows_the_zoom() -> void:
	assert_eq(ContextView.lod_for(3.0), ContextView.LOD_FAR, "a 300 m field fitted to a window")
	assert_eq(ContextView.lod_for(6.0), ContextView.LOD_MID)
	assert_eq(ContextView.lod_for(12.0), ContextView.LOD_NEAR)


func _errors(layer: Dictionary) -> Array:
	var t := TemplateTable.build([{"id": "w", "kind": "weapon", "values": {"range": 40, "damage_type": "kinetic",
		"modes": {"aimed": {"shots": 1, "cooldown_ticks": 10, "accuracy": "0.6", "damage": 3}}, "sprite_layer": layer}}])
	return Array(DataSchema.validate(t)).filter(func(e: String) -> bool: return e.contains("sprite_layer"))


func test_the_schema_takes_kit_layers() -> void:
	assert_eq(_errors({"slot": "weapon", "anims": {"idle": "a"}, "z": 1}), [])
	assert_gt(_errors({"anims": {"idle": "a"}}).size(), 0, "a layer names its slot")
	assert_gt(_errors({"slot": "weapon", "anims": {"run": "a"}}).size(), 0, "only idle, move and attack")


## sw-txnj.21: a unit is drawn at its body size (data) times the zoom, never
## sized by its neighbours; only a uniform zoom clamp; nearer squads last.
func test_units_are_drawn_at_their_data_size() -> void:
	assert_eq(ContextView._unit_px(10.0, 2.6), 26.0, "a medium body at 10 px per metre")
	assert_eq(ContextView._unit_px(10.0, 3.4), 34.0, "a large one is larger")
	assert_eq(ContextView._unit_px(10.0), ContextView._unit_px(10.0, ContextView.UNIT_M), "unknown: the default")
	assert_eq(ContextView._unit_px(0.5, 2.6), ContextView.UNIT_PX_MIN, "legible far out")
	assert_eq(ContextView._unit_px(500.0, 2.6), ContextView.UNIT_PX_MAX)
	var near := {"id": 1, "c": Vector2(0, 50)}
	var far := {"id": 2, "c": Vector2(0, 10)}
	var out := [near, far]
	out.sort_custom(ContextView._front_after)
	assert_eq(out[0], far, "the squad further up the screen draws first")


## sw-iqz6.9: one height in metres for a creature. Its still icon and its
## animated sprite stand the same height just either side of the detail line,
## in every activity, and the feet stay on the cell (no lift for the level).
func _tall_sprite() -> ArtSprite:
	var images := {"body": _sheet(Color.RED, Vector2i(0, 0))}
	var block := {"anims": {ArtSprite.IDLE: "body", ArtSprite.MOVE: "body", ArtSprite.ATTACK: "body"}, "w": W, "h": H, "ax": 2, "ay": H}
	return ArtSprite.from_block(block, _loader(images))


func test_height_in_metres_is_the_same_either_side_of_the_detail_line() -> void:
	var spr := _tall_sprite()
	assert_not_null(spr)
	var below := (ContextView.LOD_NEAR_PX - 0.5) / ContextView.UNIT_M
	var above := (ContextView.LOD_NEAR_PX + 0.5) / ContextView.UNIT_M
	assert_eq(ContextView.lod_for(below), ContextView.LOD_MID, "the still icon below the line")
	assert_eq(ContextView.lod_for(above), ContextView.LOD_NEAR, "the animated sprite above it")
	for body: float in [2.0, 2.6, 3.4, 4.8]:
		for k: float in [below, above]:
			var sz := ContextView._unit_px(k, body)
			assert_almost_eq(ContextView.still_rect(Vector2.ZERO, sz, Vector2(8, 16)).size.y / k, body, 0.001, "still icon, %s m" % body)
			var scale := ContextView.sprite_scale(sz, spr.h)
			for anim: String in [ArtSprite.IDLE, ArtSprite.MOVE, ArtSprite.ATTACK]:
				assert_almost_eq(spr.rect_at(Vector2.ZERO, scale).size.y / k, body, 0.001, "%s, %s m" % [anim, body])


func test_feet_stay_on_the_cell() -> void:
	var cell := Vector2(120, 80)
	var sz := ContextView._unit_px(12.0, 2.6)
	var still := ContextView.still_rect(cell, sz, Vector2(8, 16))
	assert_almost_eq(still.end.y, cell.y, 1.0, "the still icon's feet are its bottom edge, on the cell")
	var spr := _tall_sprite()
	var r := spr.rect_at(cell, ContextView.sprite_scale(sz, spr.h))
	assert_almost_eq(r.end.y, cell.y, 1.0, "the animated feet are its anchor, on the cell")


func test_small_medium_and_large_keep_their_proportion() -> void:
	var k := 10.0  # above the legibility floor for every size class
	var medium := ContextView._unit_px(k, 2.6)
	assert_almost_eq(ContextView._unit_px(k, 2.0) / medium, 2.0 / 2.6, 0.001, "small")
	assert_almost_eq(ContextView._unit_px(k, 3.4) / medium, 3.4 / 2.6, 0.001, "large")


func test_the_battle_observation_carries_each_units_body_size() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var r := BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	var s := BattleState.new(1, r, 1)
	BattleSetup.spawn_squad(s, 1, r.squad_index("rifle_squad"), 60 * Fixed.ONE, 100 * Fixed.ONE, 0)
	var obs := BattleSession.observe_state(s, 1)
	assert_gt((obs["units"] as Array).size(), 0)
	for u: Dictionary in obs["units"]:
		assert_eq(int(u["body"]), r.body["medium"], "troopers are medium")
