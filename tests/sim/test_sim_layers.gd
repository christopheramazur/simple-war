extends GutTest
## The sim is free of presentation code (GDD 04; AGENTS.md §5, layer cake):
## nothing under src/sim names the presentation layer, extends a Node, or
## reads the scene tree, input, the wall clock or engine randomness.

## What a sim script may not contain (comments left out). Profiling reads
## Time.get_ticks_usec, which no rule may use for a result.
const BANNED: Array[String] = [
	"src/presentation", "extends Node", "extends Control", "extends CanvasItem", "get_tree\\(", "\\bInput\\.",
	"\\bRenderingServer\\b", "\\bTween\\b", "\\brandf?i?_?(range)?\\(", "RandomNumberGenerator",
	"Time\\.get_(?!ticks_usec)",
]


static func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir + "/" + d))
	return out


func test_no_sim_script_uses_the_presentation_layer() -> void:
	var scripts := _scripts("res://src/sim")
	assert_gt(scripts.size(), 80, "found the sim")
	var res: Array = BANNED.map(func(p: String) -> RegEx: return RegEx.create_from_string(p))
	var bad := PackedStringArray()
	for path in scripts:
		var n := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			var code := line.get_slice("#", 0)
			for i in res.size():
				if (res[i] as RegEx).search(code) != null:
					bad.append("%s:%d: %s" % [path, n, BANNED[i]])
	assert_eq(bad, PackedStringArray())
