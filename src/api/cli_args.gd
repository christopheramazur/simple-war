class_name CliArgs
extends RefCounted
## What a script run from the command line was given after `--`
## (`hx godot run script.gd -- --out DIR --quick`), for every tool alike.


## "--key value" pairs by key; a key with no value after it is `true`.
static func read(args: PackedStringArray = OS.get_cmdline_user_args()) -> Dictionary:
	var out := {}
	var i := 0
	while i < args.size():
		if args[i].begins_with("--"):
			var given := i + 1 < args.size() and not args[i + 1].begins_with("--")
			out[args[i].substr(2)] = args[i + 1] if given else true
			i += 1 if given else 0
		i += 1
	return out
