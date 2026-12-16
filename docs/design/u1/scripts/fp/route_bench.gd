extends SceneTree
## sw-fop9: the cost of a route-planner cache miss (BattleRoute.next_waypoint)
## on the 160-squad battle map (the los_scale.gd Crossroads tiled 2 x 2, 400 x 200 cells).
## Draws random (start, goal) cell pairs, then times, on fresh caches:
##   - next_waypoint for every pair (each one a miss: the cell pair is new);
##   - RouteGates.plan alone, and the two sector searches alone, for the same pairs.
## Prints the per-miss means and a checksum of every answer, so a change that
## keeps the planner exact keeps the checksum.
##
## Run: harness/bin/hx godot run docs/design/u1/scripts/fp/route_bench.gd --timeout 1800 -- [--pairs 400] [--seed 1] [--squads 160]
## (--squads N: N squads with one destination each, --pairs misses split among them, along their way.)

const ONE := Fixed.ONE


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var pairs := 400
	var seed_v := 1
	var squads := 0
	for i in args.size():
		if args[i] == "--pairs" and i + 1 < args.size():
			pairs = int(args[i + 1])
		elif args[i] == "--seed" and i + 1 < args.size():
			seed_v = int(args[i + 1])
		elif args[i] == "--squads" and i + 1 < args.size():
			squads = int(args[i + 1])
	var loader := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var base := BattleRules.compile(loader.templates, "duel_crossroads", loader.data_hash)
	var r: BattleRules = base
	var w := base.width * 2
	var h := base.height * 2
	var ter := PackedByteArray()
	ter.resize(w * h)
	for y in h:
		for x in w:
			ter[y * w + x] = base.terrain[(y % base.height) * base.width + (x % base.width)]
	r.width = w
	r.height = h
	r.terrain = ter
	var fac := PackedByteArray()
	fac.resize(ter.size())
	r.facing = fac
	r.routes = BattleRoute.new()
	r.clear_los_memo()
	Stats.warm(r)
	var cls := 0
	var costs := r.routes._costs_of(r, cls)
	var n := w * h
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var ok: PackedInt32Array = PackedInt32Array()
	for c in n:
		if costs[c] > 0:
			ok.append(c)
	var starts := PackedInt32Array()
	var goals := PackedInt32Array()
	if squads > 0:
		# Squads walking: each has one destination, and replans from cells
		# along its way (the goal repeats, the start is new each time).
		var legs_per := maxi(1, pairs / squads)
		for q in squads:
			var a := ok[rng.randi() % ok.size()]
			var g := ok[rng.randi() % ok.size()]
			for l in legs_per:
				var t := float(l + 1) / float(legs_per + 1)
				var x := int(lerpf(float(a % w), float(g % w), t)) + rng.randi_range(-2, 2)
				var y := int(lerpf(float(a / w), float(g / w), t)) + rng.randi_range(-2, 2)
				x = clampi(x, 0, w - 1)
				y = clampi(y, 0, h - 1)
				var c := y * w + x
				if costs[c] == 0:
					c = a
				starts.append(c)
				goals.append(g)
		pairs = starts.size()
	else:
		for i in pairs:
			starts.append(ok[rng.randi() % ok.size()])
			goals.append(ok[rng.randi() % ok.size()])

	# Warm the cost, region and gate caches so only the planner is timed.
	r.routes.warm(r)
	var gates: RouteGates = r.routes._gates_of(r, cls)

	var t0 := Time.get_ticks_usec()
	var sum := 0
	for i in pairs:
		var s := starts[i]
		var g := goals[i]
		var leg := r.routes.next_waypoint(r, cls, (s % w) * ONE + ONE / 2, (s / w) * ONE + ONE / 2, (g % w) * ONE + ONE / 2, (g / w) * ONE + ONE / 2, 0)
		sum = (sum * 31 + int(leg[0]) * 7 + int(leg[1]) * 3 + int(leg[2])) % 1000000007
	var t_next := (Time.get_ticks_usec() - t0) / 1000.0

	var t1 := Time.get_ticks_usec()
	var gate_paths := 0
	for i in pairs:
		var p := gates.plan(costs, starts[i], goals[i])
		gate_paths += p.size()
	var t_gate := (Time.get_ticks_usec() - t1) / 1000.0

	var t_wp := 0.0
	var path_cells := 0
	for i in pairs:
		var p := gates.plan(costs, starts[i], goals[i])
		if p.is_empty():
			continue
		path_cells += p.size()
		var t3 := Time.get_ticks_usec()
		BattleRoute._waypoint(costs, w, starts[i], p)
		t_wp += (Time.get_ticks_usec() - t3) / 1000.0

	var t2 := Time.get_ticks_usec()
	for i in pairs:
		var a: Array = gates.search(costs, starts[i])
		var b: Array = gates.search(costs, goals[i])
		gate_paths += (a[0] as PackedInt32Array).size() + (b[0] as PackedInt32Array).size()
	var t_search := (Time.get_ticks_usec() - t2) / 1000.0

	print("ROUTE_BENCH map=%dx%d nodes=%d pairs=%d next_waypoint=%.3f ms/miss (plans=%d) gate_plan=%.3f ms/call search_x2=%.3f ms/pair waypoint=%.3f ms/call path_cells=%.1f/call checksum=%d gate_paths=%d" % [
		w, h, gates.node_cell.size(), pairs, t_next / pairs, r.routes.plans, t_gate / pairs, t_search / pairs, t_wp / pairs, float(path_cells) / pairs, sum, gate_paths])
	quit(0)
