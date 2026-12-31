extends SceneTree
## Plays the same battles under one patch of the ruleset and prints how they
## went, to compare two sets of rules (sw-ln92.1: 10 against 20 ticks per
## second, accumulator against projectile). Run it once per variant, side by
## side; every time is in seconds, so variants at different rates compare.
##
##   hx godot run res://src/tools/compare_fights.gd -- [--set '{"ticks_per_second": 20}'] [--label A] [--seeds 6] [--from 1] [--rows 1] [--only core,arena]
##
## Core: the crossroads duel, zone profile on both seats, with deployment
## jitter so that seeds differ. Arena: 2v2 between the four team sheets, both
## sides on autoplay. Printed per group: the first engagement and first kill,
## battle length, hit rate, damage per side, and the share of all damage each
## archetype dealt. Fights vary a lot by seed: for a difference to trust, run
## blocks of seeds side by side (--from) with --rows 1, which prints one JSON
## line per battle to pool.

const TEAMS := ["team_starter", "team_skirmishers", "team_wall", "team_duel"]
const JITTER := 6

var _o := {"set": "{}", "label": "rules", "seeds": "6", "from": "1", "rows": "0", "only": "core,arena"}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(0, args.size() - 1, 2):
		_o[args[i].trim_prefix("--")] = args[i + 1]
	var patch: Dictionary = JSON.parse_string(String(_o["set"]))
	var only := String(_o["only"]).split(",")
	if only.has("core"):
		_core(patch)
	if only.has("arena"):
		_arena(patch)
	quit(0)


## `l`'s templates with `patch` over the "standard" ruleset, which every
## other ruleset inherits.
static func patched(l: PackageLoader, patch: Dictionary) -> TemplateTable:
	var defs := l.defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "standard":
			for k: String in patch:
				if typeof(patch[k]) == TYPE_DICTIONARY:
					d["values"][k] = (d["values"].get(k, {}) as Dictionary).merged(patch[k], true)
				else:
					d["values"][k] = patch[k]
	var t := TemplateTable.build(defs)
	assert(t.is_valid(), "\n".join(t.errors))
	return t


func _core(patch: Dictionary) -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var t := patched(l, patch)
	var runs := []
	for sd in range(int(_o["from"]), int(_o["from"]) + int(_o["seeds"])):
		var s := BattleSession.create(t, l.data_hash, "duel_crossroads", sd, null, JITTER)
		var w := Watch.new()
		var ctl := {}
		for p in s.players():
			ctl[p] = ProfileController.new(p, SimVariant.builtin("zone"), sd)
		s.sim.tick_hook = w.tick
		HeadlessDuel.play(s, ctl, 30)
		runs.append(w)
	_report("core", runs)


func _arena(patch: Dictionary) -> void:
	var l := BattleCatalog.arena().loader
	l.templates = patched(l, patch)
	var runs := []
	for sd in range(int(_o["from"]), int(_o["from"]) + int(_o["seeds"])):
		var i := (sd - 1) % TEAMS.size()
		var j := (i + 1 + (sd - 1) / TEAMS.size()) % TEAMS.size()
		var m := ArenaMatch.create("format_2v2", PackedStringArray(l.templates.values_of(TEAMS[i])["team"]),
			PackedStringArray(l.templates.values_of(TEAMS[j])["team"]), sd)
		m.autoplay = true
		m.playback = false
		var why := ""
		for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
			why += m.prepare_ai(p, "default", true)
		if not why.is_empty() or not m.start():
			print("SKIP arena seed %d: %s %s" % [sd, why, m.error])
			continue
		var w := Watch.new()
		var guard := 0
		while not m.is_over() and guard < 30 and m.play_turn({}):
			guard += 1
			w.turn(m.run.state)
		runs.append(w)
	_report("arena", runs)


func _report(group: String, runs: Array) -> void:
	var n := maxi(runs.size(), 1)
	var sum := {"contact": 0.0, "kill": 0.0, "length": 0.0, "turns": 0.0, "shots": 0.0, "hits": 0.0, "kills": 0.0}
	var by := {}
	var total := 0.0
	var wins := {}
	var fought := 0
	var killed := 0
	for w: Watch in runs:
		if int(_o["rows"]) > 0:
			print("ROW ", JSON.stringify({"label": _o["label"], "group": group, "contact": w.contact, "kill": w.kill, "length": w.seconds,
				"shots": w.shots, "hits": w.hits, "kills": w.kills, "winner": w.winner, "damage": w.damage}))
		# -1 is never: it counts in neither mean.
		fought += int(w.contact >= 0.0)
		killed += int(w.kill >= 0.0)
		sum["contact"] += maxf(w.contact, 0.0)
		sum["kill"] += maxf(w.kill, 0.0)
		sum["length"] += w.seconds
		sum["turns"] += w.turns
		sum["shots"] += w.shots
		sum["hits"] += w.hits
		sum["kills"] += w.kills
		wins[w.winner] = int(wins.get(w.winner, 0)) + 1
		for k: String in w.damage:
			by[k] = float(by.get(k, 0.0)) + w.damage[k]
			total += w.damage[k]
	print("FIGHTS %s %s: %d battles, first contact %.2f s, first kill %.2f s, length %.0f s (%.1f turns), kills %.1f" % [
		_o["label"], group, runs.size(), sum["contact"] / maxi(fought, 1), sum["kill"] / maxi(killed, 1), sum["length"] / n, sum["turns"] / n, sum["kills"] / n])
	print("FIGHTS %s %s: shots %.0f, hit rate %.1f%%, damage %.0f a battle, wins %s" % [
		_o["label"], group, sum["shots"] / n, 100.0 * sum["hits"] / maxf(sum["shots"], 1.0), total / n, wins])
	var keys := by.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k: String in keys:
		parts.append("%s %.1f%%" % [k, 100.0 * by[k] / maxf(total, 1.0)])
	print("FIGHTS %s %s: damage by archetype: %s" % [_o["label"], group, ", ".join(parts)])


## What one battle did, read from its events.
class Watch:
	extends RefCounted
	var contact: float = -1.0
	var kill: float = -1.0
	var seconds: float = 0.0
	var turns: int = 0
	var shots: int = 0
	var hits: int = 0
	var kills: int = 0
	var winner: int = 0
	var damage := {}  # archetype -> hit points dealt to foes
	var _seen: int = 0

	## A BattleSim tick hook: also called once after each turn resolves.
	func tick(st: BattleState) -> void:
		_read(st, st.turn_log, _seen)
		_seen = st.turn_log.size()
		if st.turn != turns:
			turns = st.turn
			_seen = 0
		_state(st)

	## A whole turn, after it was played.
	func turn(st: BattleState) -> void:
		_read(st, st.turn_log, 0)
		turns = st.turn
		_state(st)

	func _state(st: BattleState) -> void:
		seconds = float(st.tick) / st.rules.tps
		winner = int(st.result.get("winner", 0)) if not st.result.is_empty() else 0

	func _read(st: BattleState, events: Array, from: int) -> void:
		var sq := st.squads
		for i in range(mini(from, events.size()), events.size()):
			var e: SimEvent = events[i]
			var at := float(e.tick) / st.rules.tps
			match e.type:
				&"engagement":
					contact = at if contact < 0.0 else contact
				&"unit_killed":
					kills += 1
					kill = at if kill < 0.0 else kill
				&"squad_fired":
					shots += int(e.data["shots"])
					hits += int(e.data["hits"])
				&"shots_landed":
					hits += int(e.data["hits"])
				&"squad_damaged":
					var a := sq.row_of(int(e.data["squad"]))
					var b := sq.row_of(int(e.data["target"]))
					if a >= 0 and b >= 0 and sq.player[a] != sq.player[b]:
						var k := _archetype(st, sq.tmpl[a])
						damage[k] = float(damage.get(k, 0.0)) + float(e.data["damage"]) / Fixed.ONE

	static func _archetype(st: BattleState, tmpl: int) -> String:
		var c: Dictionary = st.rules.creature_of.get(tmpl, {})
		if not String(c.get("role", "")).is_empty():
			return String(c["role"])
		var a := BattleRules.ARCHETYPES[st.rules.sq_archetype[tmpl]]
		return a if not a.is_empty() else "none"
