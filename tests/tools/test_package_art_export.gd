extends GutTest
## Every file under data/packages/*/art reaches an export (sw-kys.10). The
## expected list is walked here on its own, so a package added later is checked
## without changing this test. The preset must keep the test folders and GUT out
## of the build, and must not keep out the packages' own folders.

const ROOTS: Array[String] = ["res://data/packages", "res://tests/fixtures"]


func test_export_lists_every_art_file() -> void:
	var expected := _walk_art()
	assert_gt(expected.size(), 100, "the packages carry their art")
	var listed := PackageArtExport.list_all_art_files()
	listed.sort()
	expected.sort()
	assert_eq(listed, expected)


func test_export_skips_the_gdignore_marker() -> void:
	for file in PackageArtExport.list_all_art_files():
		assert_false(file.get_file().begins_with("."), file)


func test_preset_keeps_tests_and_gut_out_of_the_build() -> void:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load("res://export_presets.cfg"), OK)
	var filter: String = cfg.get_value("preset.0", "exclude_filter", "")
	for pattern in ["tests/api/*", "tests/presentation/*", "tests/sim/*", "tests/support/*", "tests/tools/*", "addons/gut/*"]:
		assert_true(filter.contains(pattern), "exclude_filter names %s" % pattern)


## Every file under <package>/art of every package folder of every root, at any depth.
func _walk_art() -> PackedStringArray:
	var out := PackedStringArray()
	for root in ROOTS:
		var packages := DirAccess.open(root)
		assert_not_null(packages, "%s opens" % root)
		if packages == null:
			continue
		for package in packages.get_directories():
			_walk(root.path_join(package).path_join("art"), out)
	return out


func _walk(dir_path: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for sub in d.get_directories():
		_walk(dir_path.path_join(sub), out)
	for file in d.get_files():
		if not file.begins_with("."):
			out.append(dir_path.path_join(file))
