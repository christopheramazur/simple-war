extends SceneTree
## Creature Arena tournament shard (sw-l1su.72): plays lineups against each
## other with both sides on autoplay (ArenaMatch.autoplay: every creature
## fights freely and makes its own ability calls; both handlers switch and
## fill by the AI's rules) and writes one JSON line per match. `hx arena
## tourney` runs the shards in parallel and builds the report
## (docs/design/arena/09-tournament-workshop.md). By hand:
##   hx godot run res://src/tools/arena_tournament.gd -- --format format_2v2
##     --mode teams --seeds 1-10 --shard 0/1 --out C:/tmp/shard0.jsonl
## Options:
##   --format ID      format_1v1, format_2v2 (default) or format_3v3
##   --mode M         teams: every ordered pairing of --teams (both sides,
##                    mirrors included); pool: --matches random lineups of six
##                    drawn per seed from the lineup creatures (defs/lineup.json)
##   --teams A,B,..   team sheet IDs in the sheets file (default A-F)
##   --sheets PATH    the team sheets (default res://data/sim/arena_teams.json)
##   --seeds S        N (1..N), A-B or a,b,c (default 10)
##   --matches N      pool mode: matches per seed (default 20)
##   --pool P         pool mode: lineup (default) or all (lineup + roster)
##   --shard i/n      play only the work items with index % n == i
##   --out PATH       the JSON lines file (default: print)
##   --limit N        override the format's turn limit (0: keep)
##   --turn-s S       seconds of battle per turn, one of the format's turn_lengths
##                    (20, 30 or 50; 0: the format's default) (sw-iqz6.11)
##   --loadouts L     default (each creature's own abilities), ai (the AI
##                    handler picks against the foe sheet, ArenaAI) or random
##                    (drawn from its learnable list by the seed) (sw-l1su.104)
##   --leads L        sheet (roster order leads), ai (each AI handler picks
##                    its leads against the foe sheet at preview, sw-l1su.78)
##                    or p1 (only side 1 picks; side 2 keeps roster order)
##   --set JSON       patches templates of the arena's content, as a workshop
##                    scenario's "tune" does, e.g. the MF1 movement model:
##                    {"arena_rules": {"movement": {"model": "momentum"}}}

const TEAMS_PATH := "res://data/sim/arena_teams.json"
const LINEUP_PATH := "res://data/packages/arena/defs/lineup.json"

var _opts := {"format": "format_2v2", "mode": "teams", "teams": "A,B,C,D,E,F", "seeds": "10",
	"matches": "20", "pool": "lineup", "shard": "0/1", "out": "", "limit": "0", "sheets": TEAMS_PATH,
	"loadouts": "default", "leads": "sheet", "turn-s": "0", "set": ""}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := args[i]
		if a.begins_with("--") and i + 1 < args.size():
			_opts[a.substr(2)] = args[i + 1]
			i += 2
		else:
			i += 1
	if not String(_opts["set"]).is_empty():
		var tune: Variant = JSON.parse_string(String(_opts["set"]))
		var bad := WorkshopRun.retune("arena", tune) if tune is Dictionary else PackedStringArray(["--set is not a JSON object"])
		if not bad.is_empty():
			printerr("SCRIPT ERROR: arena_tournament --set: " + "; ".join(bad))
			quit(1)
			return
	var items := _work()
	var shard := String(_opts["shard"]).split("/")
	var si := int(shard[0])
	var sn := maxi(int(shard[1]), 1)
	var f: FileAccess = null
	if not String(_opts["out"]).is_empty():
		f = FileAccess.open(String(_opts["out"]), FileAccess.WRITE)
	var n := 0
	for idx in items.size():
		if idx % sn != si:
			continue
		var rec := play(items[idx])
		var line := JSON.stringify(rec)
		if f != null:
			f.store_line(line)
			f.flush()
		else:
			print(line)
		n += 1
	if f != null:
		f.close()
	print("TOURNEY shard %d/%d: %d matches" % [si, sn, n])
	quit(0)


## The work items: {"a": team id, "b": team id, "p1": [ids], "p2": [ids], "seed"}.
func _work() -> Array:
	var seeds := _seeds(String(_opts["seeds"]))
	var out := []
	if String(_opts["mode"]) == "pool":
		var pool := _pool()
		for s: int in seeds:
			for k in int(_opts["matches"]):
				var rng := RandomNumberGenerator.new()
				rng.seed = hash(["arena_tourney_pool", s, k])
				out.append({"a": "pool", "b": "pool", "p1": _draw(pool, rng), "p2": _draw(pool, rng), "seed": s * 1000 + k})
		return out
	var sheets := {}
	for t: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(String(_opts["sheets"]))) as Dictionary)["teams"]:
		sheets[String(t["id"])] = PackedStringArray(t["creatures"])
	var ids := String(_opts["teams"]).split(",")
	for s: int in seeds:
		for a: String in ids:
			for b: String in ids:
				out.append({"a": a, "b": b, "p1": sheets[a], "p2": sheets[b], "seed": s})
	return out


func _pool() -> PackedStringArray:
	var out := PackedStringArray()
	for t: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(LINEUP_PATH)) as Dictionary)["templates"]:
		if String(t.get("kind", "")) == "creature" and (t.get("values", {}) as Dictionary).has("unit"):
			out.append(String(t["id"]))
	if String(_opts["pool"]) == "all":
		for id in BattleCatalog.arena().roster():
			if not out.has(id):
				out.append(id)
	return out


## Six distinct creatures from `pool`.
static func _draw(pool: PackedStringArray, rng: RandomNumberGenerator) -> PackedStringArray:
	var left := pool.duplicate()
	var out := PackedStringArray()
	while out.size() < 6 and not left.is_empty():
		var j := rng.randi_range(0, left.size() - 1)
		out.append(left[j])
		left.remove_at(j)
	return out


static func _seeds(s: String) -> Array:
	var out := []
	if "," in s:
		for p in s.split(","):
			out.append(int(p))
	elif "-" in s:
		for v in range(int(s.get_slice("-", 0)), int(s.get_slice("-", 1)) + 1):
			out.append(v)
	else:
		for v in range(1, int(s) + 1):
			out.append(v)
	return out


## One match: both sides on autoplay, to the end. The record: teams,
## lineups, seed, winner (1, 2, 0 draw), turns, reason, cap (ended on the
## turn limit), the turns with damage, the last turn with damage, per
## creature {id, side, fielded, fainted}, every switch-in {side, in,
## forced, turn, act_tick, faint_tick (-1 survived)}, and "arena": the
## SimMetrics arena counters by side.
func play(w: Dictionary) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var m := ArenaMatch.create(String(_opts["format"]), w["p1"], w["p2"], int(w["seed"]))
	m.autoplay = true
	m.playback = false
	if int(_opts["limit"]) > 0:
		m.turn_limit = int(_opts["limit"])
	if float(_opts["turn-s"]) > 0.0 and not m.set_turn_s(float(_opts["turn-s"])):
		return {"a": w["a"], "b": w["b"], "seed": w["seed"], "error": m.error}
	var rec := {"a": w["a"], "b": w["b"], "seed": w["seed"], "format": _opts["format"], "p1": w["p1"], "p2": w["p2"],
		"loadouts": _opts["loadouts"], "leads": _opts["leads"], "turn_s": m.turn_s}
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		var picks := String(_opts["leads"]) == "ai" or (String(_opts["leads"]) == "p1" and p == ArenaMatch.HUMAN)
		var why := m.prepare_ai(p, String(_opts["loadouts"]), picks)
		if not why.is_empty():
			rec["error"] = why
			return rec
	if not m.start():
		rec["error"] = m.error
		return rec
	rec["ticks"] = m.run.rules.ticks_per_turn
	# The arena counters (SimMetrics arena.*, arena 03 §7.2), read-only.
	var sm := SimMetrics.new()
	m.run.watch = sm.observe(m.run.state)
	var key_of := {}
	for k: String in m.run.sids:
		key_of[int(m.run.sids[k])] = k
	var fielded := {}
	var fainted := {}
	var swaps := []
	var open := {}  # key -> index in swaps while it is on the field after a switch-in
	var damage_turns := 0
	var first_damage := -1
	var last_damage := 0
	var damage_by := {1: 0, 2: 0}
	var uses := {}  # key -> {ability id: times used}
	for c: Dictionary in m.lineup(ArenaMatch.HUMAN) + m.lineup(ArenaMatch.AI):
		if c["on_field"]:
			fielded[c["key"]] = 1
	var hp_before := _hp(m)
	while not m.is_over():
		if not m.play_turn({}):
			rec["error"] = m.error
			break
		for e: SimEvent in m.run.state.turn_log:
			if e.type == &"ability_used":
				var uk := String(key_of.get(int(e.data["squad"]), ""))
				var by: Dictionary = uses.get(uk, {})
				by[String(e.data["ability"])] = int(by.get(String(e.data["ability"]), 0)) + 1
				uses[uk] = by
			elif e.type == &"switch":
				var k := String(key_of.get(int(e.data["in"]), ""))
				fielded[k] = 1
				open[k] = swaps.size()
				swaps.append({"side": int(e.data["player"]), "in": k, "forced": bool(e.data.get("forced", false)),
					"turn": m.turn, "tick": e.tick, "act_tick": int(e.data["can_act_tick"]), "faint_tick": -1})
			elif e.type == &"squad_destroyed":
				var k := String(key_of.get(int(e.data["squad"]), ""))
				fainted[k] = m.turn
				if open.has(k):
					swaps[open[k]]["faint_tick"] = e.tick
					open.erase(k)
		var hp_now := _hp(m)
		var lost := {1: hp_before[1] - hp_now[1], 2: hp_before[2] - hp_now[2]}
		if lost[1] > 0 or lost[2] > 0:
			damage_turns += 1
			last_damage = m.turn
			if first_damage < 0:
				first_damage = m.turn
		damage_by[1] += lost[2]
		damage_by[2] += lost[1]
		hp_before = hp_now
	var creatures := []
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in m.lineup(p):
			creatures.append({"id": c["creature"], "side": p, "fielded": fielded.has(c["key"]), "fainted": bool(c["fainted"]),
				"hp_pct": 100 * int(c["hp"]) / maxi(int(c["hp_max"]), 1), "loadout": Array(m.loadout(c["key"])),
				"uses": uses.get(c["key"], {}), "lead": int(String(c["key"]).get_slice("_", 1)) < m.active})
	rec["winner"] = m.winner()
	rec["turns"] = m.turn
	rec["reason"] = m.result_reason()
	rec["cap"] = m.turn >= m.turn_limit and not (m.run.state.is_over() and String(m.run.state.result.get("reason", "")) != "turn_limit")
	rec["damage_turns"] = damage_turns
	rec["first_damage"] = first_damage
	rec["last_damage"] = last_damage
	rec["standing"] = [m.standing(ArenaMatch.HUMAN), m.standing(ArenaMatch.AI)]
	rec["creatures"] = creatures
	rec["swaps"] = swaps
	rec["arena"] = _arena_rows(sm.battle(m.run.state, m.run.session.sim))
	rec["ms"] = Time.get_ticks_msec() - t0
	return rec


## HP left per side (whole points over the lineup).
static func _hp(m: ArenaMatch) -> Dictionary:
	return {1: int(m.standing(ArenaMatch.HUMAN)[1]), 2: int(m.standing(ArenaMatch.AI)[1])}


## The arena.* rows by side: {"1": {metric: value}, "2": {...}} (metric
## without its "arena." prefix).
static func _arena_rows(rows: Array) -> Dictionary:
	var out := {"1": {}, "2": {}}
	for r: Dictionary in rows:
		var name := String(r["metric"])
		var side := str(int(r["player"]))
		if name.begins_with("arena.") and out.has(side):
			out[side][name.substr(6)] = r["value"]
	return out
