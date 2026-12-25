extends RefCounted
class_name PkgCopyHelper
## Copies a package into user:// for a test to edit (sw-yxd2).
## The directory name carries this process's OS id, because several Godot
## processes run GUT scripts at the same time (hx godot test splits them into
## chunks), and they share user:// when they share APPDATA: one run's
## before_each delete could hit another run's copy mid-read.

static func copy(from: String, to: String) -> void:
	remove(to)
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	for f in d.get_files():
		if not f.ends_with(".import"):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		copy(from.path_join(sub), to.path_join(sub))


static func remove(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		remove(path.path_join(sub))
	DirAccess.remove_absolute(path)


## A fixed path made unique to this process: user://<name>[_<pid>].
## `name` may carry the user:// scheme (as the const paths do); it is kept.
static func unique(name: String) -> String:
	var tail := name.trim_prefix("user://")
	return "user://%s_%d" % [tail, OS.get_process_id()]