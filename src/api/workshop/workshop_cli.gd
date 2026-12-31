extends SceneTree
## Runs behaviour-workshop scenarios headless (sw-tho3.3, U1 B3):
##
##   Godot_console --headless --path . -s res://src/api/workshop/workshop_cli.gd -- \
##       --scenario <id|path|all> [--variant <name>] [--json] [--verbose]
##   ... -- --grid <id|path> [--part <i>/<n>]   (every n-th run from the i-th, to share a grid between processes)
##       [--cost]   (adds the time the movement system took, ms per tick: this machine's, so no part of a result)
##
## Text: one header line per scenario, then each probe or comparison that is
## not a plain pass (all with --verbose). --json prints one JSON document
## ({"schema", "ok", "scenarios": [report]}, data/sim/workshop/README.md)
## between the lines WORKSHOP_JSON_BEGIN and WORKSHOP_JSON_END.
## A grid (sw-ln92.2) prints a table, a row per run with its hash; one run of
## it is the scenario "<grid>#<cell>".
## Exit code: 0 when every scenario passed its gate checks; 1 when a gate
## check failed or a scenario could not load or run (pending checks never
## fail); 2 on bad arguments.


func _initialize() -> void:
	var args := CliArgs.read()
	if args.has("grid"):
		quit(_grid(args["grid"], args.get("part", "0/1"), args.has("cost")))
		return
	var which: String = args.get("scenario", "")
	if which == "":
		printerr("workshop_cli: --scenario <id|path|all> is required")
		quit(2)
		return
	var paths := WorkshopScenario.list() if which == "all" else PackedStringArray([WorkshopScenario.path_of(which)])
	var out := WorkshopReport.run_all(paths, args.get("variant", ""))
	if args.has("json"):
		print("WORKSHOP_JSON_BEGIN")
		print(JSON.stringify(out, "", false))
		print("WORKSHOP_JSON_END")
	else:
		for rep: Dictionary in out["scenarios"]:
			for line in WorkshopReport.text(rep, args.has("verbose")):
				print(line)
	quit(0 if out["ok"] else 1)


static func _grid(which: String, part: String = "0/1", cost: bool = false) -> int:
	var g := WorkshopGrid.load_file(which if which.ends_with(".json") else WorkshopGrid.DIR.path_join(which + ".json"))
	if not g.is_valid():
		for e in g.errors:
			printerr("workshop_cli: ", e)
		return 1
	var names := []
	for i in g.cells.size():
		if i % maxi(int(part.get_slice("/", 1)), 1) == int(part.get_slice("/", 0)):
			names.append(g.cells.keys()[i])
	g.timed = cost
	var rows := names.map(g.run_cell)
	for line in g.table(rows):
		print(line)
	return 0 if rows.all(func(r: Dictionary) -> bool: return r["passed"]) else 1
