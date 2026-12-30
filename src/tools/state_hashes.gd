extends SceneTree
## Plays a fixed set of battles and prints their state hashes, to prove that a
## change to the sim or its data changes no result (Round MF1, sw-ln92.1).
##
##   hx godot run res://src/tools/state_hashes.gd -- [--out FILE] [--against FILE] [--only core,fixture,arena1,arena2,arena3,overworld] [--tps 10]
##
## --tps runs every battle at that tick rate in place of its ruleset's.
## The groups are independent: run one process per group, side by side.
##
## --out writes {battle: [hash per turn]} as JSON; --against compares with such
## a file and exits 1 on the first difference per battle. The battles run
## through the Game API with the shipped controllers: the duel and Angelfall
## on core and on the frozen test rules, a match of each arena format on
## autoplay, and an overworld game that fights battles.

const TEAMS := ["team_starter", "team_skirmishers", "team_wall", "team_duel"]
const CORE := "res://data/packages/core"
const FIXTURE := "res://tests/fixtures/rules"

var _out := {}
## The --tps option; 0 keeps the ruleset's rate.
var _tps := 0


func _initialize() -> void:
	var opts := {"out": "", "against": "", "only": "core,fixture,arena1,arena2,arena3,overworld", "tps": "0"}
	var args := OS.get_cmdline_user_args()
	for i in range(0, args.size() - 1, 2):
		opts[args[i].trim_prefix("--")] = args[i + 1]
	_tps = int(opts["tps"])
	var only := String(opts["only"]).split(",")
	if only.has("core"):
		_duels("core", CORE)
	if only.has("fixture"):
		_duels("fixture", FIXTURE)
	for n: String in ["1", "2", "3"]:
		if only.has("arena" + n):
			_arena("format_%sv%s" % [n, n])
	if only.has("overworld"):
		_overworld()
	var bad := 0
	if not String(opts["against"]).is_empty():
		var was: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(opts["against"]))
		for k: String in _out:
			bad += _compare(k, was.get(k, []), _out[k])
	if not String(opts["out"]).is_empty():
		var f := FileAccess.open(opts["out"], FileAccess.WRITE)
		f.store_string(JSON.stringify(_out, "\t"))
		f.close()
	for k: String in _out:
		print("HASH %s turns=%d last=%s" % [k, _out[k].size(), _out[k][-1] if not _out[k].is_empty() else "-"])
	print("HASHES battles=%d differing=%d" % [_out.size(), bad])
	quit(1 if bad > 0 else 0)


## `l`'s templates at the --tps rate; every ruleset inherits "standard".
func _at_rate(l: PackageLoader) -> TemplateTable:
	if _tps == 0:
		return l.templates
	var defs := l.defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "standard":
			d["values"]["ticks_per_second"] = _tps
	return TemplateTable.build(defs)


func _compare(k: String, was: Array, now: Array) -> int:
	for i in maxi(was.size(), now.size()):
		if i >= was.size() or i >= now.size() or was[i] != now[i]:
			print("DIFF %s at turn %d" % [k, i + 1])
			return 1
	return 0


func _duels(label: String, dir: String) -> void:
	var l := PackageLoader.load_dirs(PackedStringArray([dir]))
	for scenario: String in ["duel_crossroads", "angelfall_spaceport"]:
		for sd: int in [1, 2]:
			var s := BattleSession.create(_at_rate(l), l.data_hash, scenario, sd)
			if s == null:
				print("SKIP %s/%s" % [label, scenario])
				continue
			var hashes := []
			var ctl := {}
			for p in s.players():
				ctl[p] = ProfileController.new(p, SimVariant.builtin("zone"), sd)
			# The hook fires after each tick and once more after the turn resolves.
			var n := [0]
			s.sim.tick_hook = func(st: BattleState) -> void:
				n[0] += 1
				if n[0] % (st.rules.ticks_per_turn + 1) == 0:
					hashes.append(st.state_hash_hex().left(16))
			HeadlessDuel.play(s, ctl, 12)
			_out["%s/%s/%d" % [label, scenario, sd]] = hashes


func _arena(fmt: String) -> void:
	var l := BattleCatalog.arena().loader
	l.templates = _at_rate(l)
	var t := l.templates
	for i in TEAMS.size():
		var a := _team(t, TEAMS[i])
		var b := _team(t, TEAMS[(i + 1) % TEAMS.size()])
		var m := ArenaMatch.create(fmt, a, b, i + 1)
		m.autoplay = true
		m.playback = false
		var why := ""
		for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
			why += m.prepare_ai(p, "default", true)
		if not why.is_empty() or not m.start():
			print("SKIP %s/%s: %s %s" % [fmt, TEAMS[i], why, m.error])
			continue
		var hashes := []
		while not m.is_over() and hashes.size() < 20 and m.play_turn({}):
			hashes.append(m.run.state.state_hash_hex().left(16))
		_out["arena/%s/%s" % [fmt, TEAMS[i]]] = hashes


static func _team(t: TemplateTable, id: String) -> PackedStringArray:
	var v := t.values_of(id)
	for k: String in ["creatures", "team", "roster"]:
		if v.has(k):
			var out := PackedStringArray()
			for c: Variant in v[k]:
				out.append(String(c["creature"]) if typeof(c) == TYPE_DICTIONARY else String(c))
			return out
	return PackedStringArray()


func _overworld() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray([FIXTURE]))
	for sd: int in [7, 8]:
		var s := OverworldSession.create(_at_rate(l), l.data_hash, "test_vale", sd)
		s.parallel_battles = false
		HeadlessOverworld.play(s, {1: ExpandController.new(1), 2: ExpandController.new(2)}, 8)
		_out["overworld/test_vale/%d" % sd] = Array(s.turn_hashes)
