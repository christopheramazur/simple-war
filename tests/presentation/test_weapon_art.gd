extends GutTest
## Weapon art as kit layers (sw-0u28): every humanity weapon that a squad
## fights with has a sprite_layer, so its soldiers animate at near zoom with
## their own weapon instead of falling back to the still icon. The layers are
## placeholders until each weapon is painted (see the bead notes).

const CORE := "res://data/packages/core"

## Weapon template -> the humanity unit that carries it.
const CARRIERS := {
	"lmg": "gunner",
	"marksman_rifle": "marksman",
	"shotgun": "breacher",
	"rocket_launcher": "rocketeer",
	"mortar": "mortarman",
}


func _loader() -> PackageLoader:
	return PackageLoader.load_dirs(PackedStringArray([CORE]))


func test_each_weapon_has_a_layer_with_all_three_anims() -> void:
	var l := _loader()
	assert_true(l.is_valid(), "\n".join(l.errors))
	for weapon: String in CARRIERS:
		var layer: Variant = l.templates.values_of(weapon).get("sprite_layer")
		assert_typeof(layer, TYPE_DICTIONARY, "%s has a sprite_layer" % weapon)
		if typeof(layer) != TYPE_DICTIONARY:
			continue
		assert_eq(layer.get("slot"), "weapon", "%s is the weapon slot" % weapon)
		var anims: Dictionary = layer.get("anims", {})
		for anim: String in ["idle", "move", "attack"]:
			assert_true(String(anims.get(anim, "")) != "", "%s has %s art" % [weapon, anim])


func test_each_carrier_draws_its_own_weapon_at_near_zoom() -> void:
	var l := _loader()
	var art := ArtSet.from_loader(l)
	for weapon: String in CARRIERS:
		var unit: String = CARRIERS[weapon]
		var layer_ids := []
		for layer: Dictionary in ArtSet.kit_layers(l.templates, unit):
			if layer.get("slot") == "weapon":
				layer_ids.append(layer["anims"]["idle"])
		var want := String(l.templates.values_of(weapon)["sprite_layer"]["anims"]["idle"])
		assert_eq(layer_ids, [want], "%s carries its %s layer" % [unit, weapon])
		assert_not_null(art.sprite(unit), "%s animates (not its icon)" % unit)
