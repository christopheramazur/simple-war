extends GutTest
## A map before a match on it (GDD 08 §8.5, sw-mv0m.5): what the preview says
## is what a match on that map and seed begins with, and it keeps to itself
## where the neutral sites are.

var _t: TemplateTable
var _hash: String


func before_all() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	assert_true(l.is_valid())
	_t = l.templates
	_hash = l.data_hash


func test_the_preview_is_what_a_match_on_that_seed_begins_with() -> void:
	for seed_value: int in [1, 7]:
		var m := MapPreview.of(_t, "skirmish_seeded", seed_value)
		var s := OverworldSession.create(_t, _hash, "skirmish_seeded", seed_value)
		assert_eq([m.width, m.height], [s.rules.width, s.rules.height])
		assert_eq(m.players, s.players())
		var stand := []
		for row in s.state.commanders.count():
			stand.append([s.state.commanders.plot[row], s.state.commanders.player[row]])
		assert_eq(m.starts, stand, "commanders start where the preview marks them")
		var f := s.state.features
		var sites := 0
		var owned := {}
		for p in m.width * m.height:
			var shown := ""
			var most := -1
			for row in s.state.features_at(p):
				var v := _t.values_of(s.rules.feature_ids[f.tmpl[row]])
				match String(v.get("layer", "site")):
					"site":
						sites += 1
						if f.owner[row] > 0:
							owned[p] = f.owner[row]
					"path":
						shown = s.rules.feature_ids[f.tmpl[row]]
						most = 1 << 30
					"ground":
						if int(v.get("draw_order", 0)) > most:
							most = int(v.get("draw_order", 0))
							shown = s.rules.feature_ids[f.tmpl[row]]
			var said := "" if m.ground[p] < 0 else m.feature_ids[m.ground[p]]
			if said != shown:
				assert_eq(said, shown, "plot %d, seed %d" % [p, seed_value])
				return
		assert_eq(m.site_count(), sites)
		assert_eq(m.owned, owned)
		assert_gt(sites, owned.size(), "there are neutral sites to find")


## A match hides neutral sites until they are scouted; the preview counts them
## and shows the ground they stand on.
func test_the_preview_does_not_tell_where_the_neutral_sites_are() -> void:
	var m := MapPreview.of(_t, "skirmish_seeded", 1)
	for p: int in m.owned:
		assert_gt(int(m.owned[p]), 0)
	for p in m.ground.size():
		if m.ground[p] >= 0:
			assert_ne(String(_t.values_of(m.feature_ids[m.ground[p]]).get("layer", "site")), "site", "plot %d shows its ground" % p)


func test_only_a_scattered_map_depends_on_the_seed() -> void:
	assert_true(MapPreview.depends_on_seed(_t, "skirmish_seeded"))
	assert_false(MapPreview.depends_on_seed(_t, "skirmish_mirror"))
	assert_false(MapPreview.depends_on_seed(_t, "no_such_map"))
	assert_eq(MapPreview.of(_t, "skirmish_seeded", 5).ground, MapPreview.of(_t, "skirmish_seeded", 5).ground)
	assert_ne(MapPreview.of(_t, "skirmish_seeded", 5).ground, MapPreview.of(_t, "skirmish_seeded", 6).ground)
	assert_eq(MapPreview.of(_t, "skirmish_mirror", 5).ground, MapPreview.of(_t, "skirmish_mirror", 6).ground)


func test_what_is_no_map_has_no_preview() -> void:
	assert_null(MapPreview.of(_t, "no_such_map", 1))
	assert_null(MapPreview.of(_t, "profile_utility", 1))
	assert_null(MapPreview.of(null, "skirmish_seeded", 1))
