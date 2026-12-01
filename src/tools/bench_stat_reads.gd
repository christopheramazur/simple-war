extends SceneTree
## Bench (sw-4sc0): the share of battle tick time spent in Stats reads at
## 600 units a side (75 rifle squads of 8 units a side), with an active effect
## bundle on every squad (squad-scope "inspired") and on every unit
## (unit-scope "hardy"). Decision rule (docs/reviews/2026-11-23 sim
## data-oriented review.md, section 5): rewrite the stat read path only if
## Stats reads exceed 10% of tick time.
##
## Run: hx godot run res://src/tools/bench_stat_reads.gd -- [turns] [reps] [squads_per_side]
##
## Passes, each on freshly compiled rules (so the route and LOS memos of one
## pass cannot warm another) and each the same battle, deterministic:
##   A  mods on, timer off      -> tick time (the denominator)
##   B  mods on, Stats.timing   -> time inside Stats reads (the numerator)
##   D  mods off, timer off     -> tick time with no modifier at all (control)
## A and B must end with the same state hash: the timer changes no result.
## Read time is corrected by the measured cost of one timer bracket (a clock
## read pair plus the tally), so the share is not inflated by the timer.

const ONE := Fixed.ONE
const BUNDLE_SQUAD := "inspired"
const BUNDLE_UNIT := "hardy"
const RIFLE := "rifle_squad"

var _loader: PackageLoader


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var turns := int(args[0]) if args.size() > 0 else 3
	var reps := int(args[1]) if args.size() > 1 else 3
	var per_side := int(args[2]) if args.size() > 2 else 75
	_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))

	var overhead := _timer_bracket_us()
	print("BENCH stat_reads setup squads_per_side=%d units_per_side=%d turns=%d reps=%d timer_bracket_us=%.4f" % [
		per_side, per_side * 8, turns, reps, overhead])

	var a_tick: Array = []
	var b_tick: Array = []
	var b_read: Array = []
	var b_reads: Array = []
	var d_tick: Array = []
	var hash_a := ""
	var hash_b := ""
	var end_info := ""
	for rep in reps:
		var a := _run(per_side, turns, true, false)
		var b := _run(per_side, turns, true, true)
		var d := _run(per_side, turns, false, false)
		a_tick.append(a["tick_us"])
		b_tick.append(b["tick_us"])
		b_read.append(b["read_us"])
		b_reads.append(b["reads"])
		d_tick.append(d["tick_us"])
		hash_a = a["hash"]
		hash_b = b["hash"]
		end_info = a["end"]
		print("BENCH rep=%d tick_us_A=%d tick_us_B_timed=%d read_us_B=%d reads_B=%d tick_us_D_nomods=%d" % [
			rep, a["tick_us"], b["tick_us"], b["read_us"], b["reads"], d["tick_us"]])

	a_tick.sort()
	b_tick.sort()
	d_tick.sort()
	var med := reps / 2
	var tick_a: int = a_tick[med]
	var read_us: int = b_read[med]
	var reads: int = b_reads[med]
	var corrected := maxi(read_us - int(round(reads * overhead)), 0)
	var share := 100.0 * float(corrected) / maxf(float(tick_a), 1.0)
	var raw_share := 100.0 * float(read_us) / maxf(float(tick_a), 1.0)
	print("BENCH end %s" % end_info)
	print("BENCH same_state_hash_timed_and_untimed=%s hash=%s" % [str(hash_a == hash_b), hash_a])
	print("BENCH tick_us median: mods_A=%d mods_timed_B=%d nomods_D=%d (per tick: A=%.1f D=%.1f)" % [
		tick_a, b_tick[med], d_tick[med], float(tick_a) / (turns * 100.0), float(d_tick[med]) / (turns * 100.0)])
	print("BENCH reads per tick=%.0f (%d reads)" % [float(reads) / (turns * 100.0), reads])
	print("BENCH stat_reads_share corrected=%.2f%% raw=%.2f%% (threshold 10%%) -> %s" % [
		share, raw_share, "REWRITE" if share > 10.0 else "keep the read path"])
	quit(0)


## One battle run of `turns` turns. `mods` puts a bundle on every squad and unit;
## `timed` turns Stats.timing on for the tick loop only.
func _run(per_side: int, turns: int, mods: bool, timed: bool) -> Dictionary:
	var r := _rules(per_side * 2)
	var s := _state(r, per_side)
	var units_start := s.units.count()
	var sim := BattleSim.new()
	var squad_ids := PackedInt64Array()
	for srow in s.squads.count():
		squad_ids.append(s.squads.id_at(srow))
	if mods:
		var hb := r.fx.index_of(BUNDLE_UNIT)
		for srow in s.squads.count():
			var sid := s.squads.id_at(srow)
			for urow: int in Centroids.units_of(s, srow):
				Effects.apply(s, hb, sid, s.units.id_at(urow))
	var ib := r.fx.index_of(BUNDLE_SQUAD)
	Stats.reads = 0
	Stats.read_usec = 0
	Stats.timing = timed
	var tick_us := 0
	for turn in turns:
		s.begin_turn()
		if mods:
			# The squad bundle lasts 10 s, one turn is 10 s: refresh it at every turn.
			for sid in squad_ids:
				Effects.apply(s, ib, sid)
		for _t in r.ticks_per_turn:
			var t0 := Time.get_ticks_usec()
			sim.runner.step(s)
			tick_us += Time.get_ticks_usec() - t0
	Stats.timing = false
	var reads := Stats.reads
	var read_us := Stats.read_usec
	Stats.reads = 0
	Stats.read_usec = 0
	var alive := 0
	for srow in s.squads.count():
		if s.squads.is_active(srow):
			alive += 1
	var with_squad_mod := s.squad_mods.size()
	var with_unit_mod := s.unit_mods.size()
	return {
		"tick_us": tick_us, "read_us": read_us, "reads": reads, "units_start": units_start,
		"hash": s.state_hash().hex_encode().substr(0, 16),
		"end": "units_start=%d squads_alive=%d/%d squad_mod_holders=%d unit_mod_holders=%d turn=%d" % [
			units_start, alive, s.squads.count(), with_squad_mod, with_unit_mod, s.tick],
	}


## Compiles fresh rules: the Crossroads map tiled as test_combat_scale does
## (2 x 2 tiles up to 160 squads), with the stat and route caches warmed.
func _rules(total_squads: int) -> BattleRules:
	var base := BattleRules.compile(_loader.templates, "duel_crossroads", _loader.data_hash)
	var r: BattleRules = base
	var t := Vector2i(1, 1)
	if total_squads > 40:
		t = Vector2i(1, 2) if total_squads <= 80 else Vector2i(2, 2)
	if t != Vector2i(1, 1):
		var w := base.width
		var h := base.height
		var ter := PackedByteArray()
		ter.resize(w * t.x * h * t.y)
		for y in h * t.y:
			for x in w * t.x:
				ter[y * w * t.x + x] = base.terrain[(y % h) * w + (x % w)]
		r.width = w * t.x
		r.height = h * t.y
		r.terrain = ter
		var fac := PackedByteArray()
		fac.resize(ter.size())
		r.facing = fac
		r.routes = BattleRoute.new()
	r.clear_los_memo()
	Stats.warm(r)
	r.routes.warm(r)
	return r


## Two rifle squads (8 units each) per row of the layout, attack-moving at each
## other across the centre, as test_combat_scale lays out its battles.
func _state(r: BattleRules, per_side: int) -> BattleState:
	var s := BattleState.new(1, r, 1)
	var rows_max := (r.height - 16) / 14
	var cols := maxi(4, ceili(float(per_side) / rows_max))
	var rows := ceili(float(per_side) / cols)
	var cx := r.width / 2
	var cy := r.height / 2
	var st := r.squad_index(RIFLE)
	for i in per_side:
		var c := i % cols
		var rr := i / cols
		var y := clampi(cy - (rows - 1) * 7 + rr * 14, 8, r.height - 8)
		var a := BattleSetup.spawn_squad(s, 1, st, (cx - 30 - c * 7) * ONE, y * ONE, 0)
		var b := BattleSetup.spawn_squad(s, 2, st, (cx + 30 + c * 7) * ONE, y * ONE, Fixed.ANGLE_HALF)
		Centroids.update(s)
		var ra := s.squads.row_of(a)
		var rb := s.squads.row_of(b)
		BattleOrders.set_order(s, ra, BattleSquads.Order.ATTACK_MOVE, s.squads.cx[rb], s.squads.cy[rb], -1, 0)
		BattleOrders.set_order(s, rb, BattleSquads.Order.ATTACK_MOVE, s.squads.cx[ra], s.squads.cy[ra], -1, 0)
	Centroids.update(s)
	return s


## Mean cost, in microseconds, of one timer bracket as Stats.unit pays it when
## timing is on: one clock read in the read, plus _tally (a clock read and two
## counter updates). Measured over 2 million brackets.
func _timer_bracket_us() -> float:
	var n := 2000000
	Stats.reads = 0
	Stats.read_usec = 0
	var t0 := Time.get_ticks_usec()
	for _i in n:
		Stats._tally(Time.get_ticks_usec())
	var us := float(Time.get_ticks_usec() - t0) / n
	Stats.reads = 0
	Stats.read_usec = 0
	return us
