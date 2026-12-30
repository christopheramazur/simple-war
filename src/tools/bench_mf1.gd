extends SceneTree
## The Round MF1 cost bench (sw-ln92.1; results: docs/design/mf1/03-cost-baseline.md).
## Runs many battles side by side, as a large overworld game does, and reports
## milliseconds per tick against real time (1000 / ticks per second).
##
##   hx godot run res://src/tools/bench_mf1.gd -- [--battles 10] [--squads 6] [--units 8]
##       [--shots 12] [--resolution accumulator|projectile] [--speed 300] [--tps 0]
##       [--warmup_s 4] [--threads -1] [--set '{"movement": {"model": "momentum"}}']
##
## `squads` counts both sides of a battle; `shots` is shots per unit per 10 s;
## `speed` is the projectiles' speed in m/s; `tps` 0 keeps the ruleset's;
## `threads` caps the workers of the threaded pass (-1: all of them);
## `set` patches the core ruleset, for a switch of a later prompt. Run it alone:
## another busy process changes the numbers.
##
## The load is held steady, so runs can be compared: units have so many hit
## points that none dies, and every weapon fires on one cooldown and never
## reloads. Squads start 40 m apart and fight for `warmup_s`; then one whole
## turn is measured, orders and route planning included. Each turn a third of
## them walks sideways, so movement, separation and firing on the move are in
## it. Three passes over the same battles, which must agree on the hash:
## serial with the profiler (the share of each system), serial without it (the
## cost), and one task per battle on worker threads (the cost with threads,
## as OverworldSessionClock runs them).

const ONE := Fixed.ONE
const SQUAD := "rifle_squad"
const SCENARIO := "duel_crossroads"
const HP := 1000000 * Fixed.ONE

var _o := {"battles": "10", "squads": "6", "units": "8", "shots": "12", "resolution": "accumulator", "speed": "300",
	"tps": "0", "warmup_s": "4", "threads": "-1", "set": "{}"}
var _base: BattleRules


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(0, args.size() - 1, 2):
		_o[args[i].trim_prefix("--")] = args[i + 1]
	_base = _compile()
	if _base == null:
		quit(1)
		return
	var tps := _base.tps
	var n := int(_o["battles"])
	var ticks := _base.ticks_per_turn
	var real_ms := 1000.0 / tps

	var prof := _pass(n, ticks, true, false)
	var serial := _pass(n, ticks, false, false)
	var threaded := _pass(n, ticks, false, true)
	var fc := _forecast_ms()
	print("MF1 case %d battles x %d squads x %d units x %s shots/10 s, %s, %d ticks/s" % [
		n, int(_o["squads"]), int(_o["units"]), _o["shots"], _o["resolution"], tps])
	print("MF1 serial %.2f ms/tick = %.0f%% of real time (%.0f ms)" % [serial["ms"], 100.0 * serial["ms"] / real_ms, real_ms])
	print("MF1 threaded %.2f ms/tick = %.0f%% of real time, %s of %d cores" % [
		threaded["ms"], 100.0 * threaded["ms"] / real_ms, "all" if int(_o["threads"]) < 0 else _o["threads"], OS.get_processor_count()])
	print("MF1 worst tick %.2f ms serial" % serial["worst"])
	print("MF1 live projectiles %.1f mean, %d peak; shots fired %.1f per tick" % [prof["live"], prof["peak"], prof["launched"]])
	print("MF1 forecast %.0f ms for one battle's coming turn (one player), %.2f ms/tick" % [fc, fc / _base.ticks_per_turn])
	var by: Dictionary = prof["by"]
	var keys := by.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return by[a] > by[b])
	var parts := PackedStringArray()
	for k: String in keys:
		if by[k] >= 0.005:
			parts.append("%s %.2f" % [k, by[k]])
	print("MF1 systems ms/tick: %s" % ", ".join(parts))
	var same: bool = prof["hash"] == serial["hash"] and serial["hash"] == threaded["hash"]
	print("MF1 same_hash=%s %s" % [same, String(serial["hash"]).left(16)])
	quit(0 if same else 1)


func _compile() -> BattleRules:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var patch: Dictionary = JSON.parse_string(String(_o["set"]))
	if int(_o["tps"]) > 0:
		patch["ticks_per_second"] = int(_o["tps"])
	patch["fire"] = (patch.get("fire", {}) as Dictionary).merged({"resolution": _o["resolution"]})
	var defs := l.defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "standard":
			for k: String in patch:
				if typeof(patch[k]) == TYPE_DICTIONARY:
					patch[k] = (patch[k] as Dictionary).merged(d["values"].get(k, {}))
				d["values"][k] = patch[k]
	var t := TemplateTable.build(defs)
	var r := BattleRules.compile(t, SCENARIO) if t.is_valid() else null
	if r == null or not r.is_valid():
		print("MF1 bad rules: %s" % "; ".join(t.errors if r == null else r.errors))
		return null
	var every := maxi(10 * r.tps / maxi(int(_o["shots"]), 1), 1)
	for m in r.md_shots.size():
		r.md_shots[m] = 1
		r.md_cooldown[m] = every
		r.md_speed[m] = int(_o["speed"]) * ONE
	for w in r.wp_magazine.size():
		r.wp_magazine[w] = 0
	for u in r.ut_hp.size():
		r.ut_hp[u] = HP
	return r


func _battle(id: int) -> BattleState:
	# Its own route and sight caches, as two battles of a game have.
	var s := BattleState.new(id, _base.forecast_copy(), id)
	var r := s.rules
	var per_side := int(_o["squads"]) / 2
	var st := r.squad_index(SQUAD)
	var gap := mini(16, (r.height - 16) / maxi(per_side, 1))
	for i in per_side:
		var y := r.height / 2 + (2 * i - per_side + 1) * gap / 2
		BattleSetup.spawn_squad(s, 1, st, (r.width / 2 - 20) * ONE, y * ONE, 0, int(_o["units"]))
		BattleSetup.spawn_squad(s, 2, st, (r.width / 2 + 20) * ONE, y * ONE, Fixed.ANGLE_HALF, int(_o["units"]))
	Centroids.update(s)
	return s


## A third of the squads step sideways; the others press toward the enemy.
static func _order(s: BattleState, beat: int) -> void:
	var sq := s.squads
	for row in sq.count():
		var i := row / 2
		var side := -1 if sq.player[row] == 1 else 1
		var x := (s.rules.width / 2 - side * 10) * ONE
		var step := 12 * ONE
		if (i + beat) % 3 == 0:
			BattleOrders.set_order(s, row, BattleSquads.Order.MOVE, sq.cx[row], sq.cy[row] + step, -1, 0)
		else:
			BattleOrders.set_order(s, row, BattleSquads.Order.ATTACK_MOVE, x, sq.cy[row], -1, 0)


## Runs `n` ticks of one battle from tick `from` (0 is the start of the
## measured turn), with orders at `from` when it starts the battle or a turn.
static func _advance(s: BattleState, sim: BattleSim, from: int, n: int) -> void:
	for t in range(from, from + n):
		if t == 0 or s.tick == 0:
			s.begin_turn()
			_order(s, 1 if t == 0 else 0)
		sim.runner.step(s)
		s.turn_log.clear()


func _pass(n: int, ticks: int, profiling: bool, threads: bool) -> Dictionary:
	var warm := int(_o["warmup_s"]) * _base.tps
	Stats.warm(_base)
	Fixed.warm()
	var states: Array[BattleState] = []
	var sims: Array[BattleSim] = []
	for i in n:
		states.append(_battle(i + 1))
		sims.append(BattleSim.new())
	_each(n, true, func(i: int) -> void: _advance(states[i], sims[i], -warm, warm))
	var out := {"by": {}, "live": 0.0, "peak": 0, "launched": 0.0, "worst": 0.0}
	for sim in sims:
		sim.runner.profiling = profiling
	var total := 0
	if threads:
		# A whole turn per task, as the overworld runs battles.
		var t0 := Time.get_ticks_usec()
		_each(n, true, func(i: int) -> void: _advance(states[i], sims[i], 0, ticks))
		total = Time.get_ticks_usec() - t0
	else:
		for t in ticks:
			var t0 := Time.get_ticks_usec()
			for i in n:
				_advance(states[i], sims[i], t, 1)
			var us := Time.get_ticks_usec() - t0
			total += us
			out["worst"] = maxf(out["worst"], us / 1000.0)
			if profiling:
				var live := 0
				for s in states:
					var k := ProjectileSystem.SHOTS_STRIDE
					live += s.shots.size() / k
					# By who fired, not by what is in the air: a round that lands
					# in the tick it was fired is never seen there.
					out["launched"] += float(s.units.fired_tick.count(s.tick - 1)) / ticks
				out["live"] += float(live) / ticks
				out["peak"] = maxi(out["peak"], live)
	out["ms"] = total / 1000.0 / ticks
	for sim in sims:
		for k: String in sim.runner.profile:
			out["by"][k] = float(out["by"].get(k, 0.0)) + sim.runner.profile[k] / 1000.0 / ticks
	var h := ""
	for s in states:
		h += s.state_hash_hex()
	out["hash"] = h.sha256_text()
	return out


func _each(n: int, threads: bool, job: Callable) -> void:
	if not threads:
		for i in n:
			job.call(i)
		return
	var g := WorkerThreadPool.add_group_task(job, n, int(_o["threads"]), true)
	WorkerThreadPool.wait_for_group_task_completion(g)


## One battle's forecast of its coming turn for one player, mid-fight.
func _forecast_ms() -> float:
	var s := _battle(1)
	var warm := int(_o["warmup_s"]) * _base.tps
	_advance(s, BattleSim.new(), -warm, warm)
	var t0 := Time.get_ticks_usec()
	IntentForecast.run(s, BattleSim.new(), 1, [])
	return (Time.get_ticks_usec() - t0) / 1000.0
