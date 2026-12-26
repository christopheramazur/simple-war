@tool
class_name PackageArtExport
extends EditorExportPlugin
## Puts the raw art of the content packages into an export (sw-kys.10).
##
## data/packages/<package>/art carries a .gdignore so that Godot does not
## import the pictures: PackageLoader reads them raw, as it does for mods
## (sw-kys.5). An export skips a .gdignored folder whatever the preset's
## include_filter says, so a build had no pictures and drew units, sites and
## commanders as plain shapes. This plugin adds every file under those folders
## with add_file, under the same res:// path, so the loader finds them as it
## does in the editor. The folders are found by listing each root, so a package
## added later is covered without changing this script. tests/fixtures holds
## the frozen rules-fixture package, which the workshop loads from the build
## too, so its pictures ship the same way (its defs already ship).

const ART_ROOTS: PackedStringArray = ["res://data/packages", "res://tests/fixtures"]
const ART_FOLDER := "art"


func _get_name() -> String:
	return "SimpleWarPackageArt"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	for file in list_all_art_files():
		add_file(file, FileAccess.get_file_as_bytes(file), false)


## Every art file of every art root, as res:// paths.
static func list_all_art_files() -> PackedStringArray:
	var out := PackedStringArray()
	for root in ART_ROOTS:
		out.append_array(list_art_files(root))
	return out


## Every file under <root>/<package>/art/, at any depth, as res:// paths.
## Hidden files (such as the .gdignore marker) are left out.
static func list_art_files(root: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(root)
	if d == null:
		return out
	for package in d.get_directories():
		var art := root.path_join(package).path_join(ART_FOLDER)
		if DirAccess.open(art) != null:
			_collect(art, out)
	return out


static func _collect(dir_path: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir_path)
	for sub in d.get_directories():
		_collect(dir_path.path_join(sub), out)
	for file in d.get_files():
		if not file.begins_with("."):
			out.append(dir_path.path_join(file))
