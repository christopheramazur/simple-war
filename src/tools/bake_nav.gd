extends SceneTree
## Bakes the navigation data of every core and arena battlefield into its
## package's `nav` folder (BattleNav, GDD 02 §2.14), and removes the files no
## battlefield uses any more. Run it after changing a battle map, a terrain
## feature or a movement profile:
## `hx godot run res://src/tools/bake_nav.gd`. A map without a current file
## still works: it is baked when first used, which costs about a second.


func _init() -> void:
	var made := 0
	for dir in BattleNav.SHIPPED:
		var used := {}
		for want: Array in BattleNav.wanted(dir.get_base_dir()):
			var name := BattleNav.key_of(want[0], want[1], want[2], want[3]) + ".nav"
			if used.has(name):
				continue
			used[name] = true
			if BattleNav.read(dir.path_join(name), want[2], want[3]) == null:
				made += 1
				if not BattleNav.bake(want[0], want[1], want[2], want[3]).write(dir.path_join(name)):
					push_error("can't write " + dir.path_join(name))
		if DirAccess.dir_exists_absolute(dir):
			for f in DirAccess.get_files_at(dir):
				if f.ends_with(".nav") and not used.has(f):
					DirAccess.remove_absolute(dir.path_join(f))
					print("removed ", f)
		print("%s: %d files" % [dir, used.size()])
	print("baked %d" % made)
	quit()
