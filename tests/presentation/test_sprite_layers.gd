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
