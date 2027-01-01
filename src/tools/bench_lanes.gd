extends SceneTree
## Ways to find the friends near a line of fire, side by side (sw-ln92.7,
## docs/design/mf1/09-friendly-fire.md): microseconds per shooter, all of them
## asked for every unit of a battle against its nearest foe. Run it alone.
##
##   hx godot run res://src/tools/bench_lanes.gd -- [--squads 6] [--units 8] [--rounds 40] [--share 20]
##
## - grid: UnitGrid.near_line, what FireLanes uses. Includes the building of the
##   grid, which the projectiles need anyway ("built" says what that costs).
## - mask: a mask of 64 sectors per shooter, a bit for each a friend stands in;
##   built by a pass over all friends, then one test of bits.
## - strip: per squad, its friends sorted by how far across its line of fire they
##   stand; a shooter walks the slice beside its own line.
## - all: every friend tested, no coarse test at all.
## `share` is how many percent of the units ask in one tick: units ask only when
## they would fire. Every way must find each friend that is really in the lane
## ("missed" 0); what it finds besides is work for the exact test ("extra").

const ONE := Fixed.ONE
const SECTORS: int = 64
const PAD: int = ONE


func _initialize() -> void:
	var args := CliArgs.read()
	var squads := int(args.get("squads", "6"))
	var rounds := int(args.get("rounds", "40"))
	var share := int(args.get("share", "20"))
	var s := _battle(squads, int(args.get("units", "8")))
	var asks := _asks(s, share)
	print("LANES %d squads, %d units, %d ask" % [squads, s.units.count(), asks.size()])
	var truth := []
	for a: PackedInt64Array in asks:
		truth.append(_exact(s, a, range(s.units.count())))
	var g := UnitGrid.new()
	var t := Time.get_ticks_usec()
	for _i in rounds:
		g.build(s)
	print("LANES built %.1f us a tick" % (float(Time.get_ticks_usec() - t) / rounds))
	for way: String in ["grid", "mask", "strip", "all"]:
		var found := []
		t = Time.get_ticks_usec()
		for _i in rounds:
			found = call("_" + way, s, asks, g)
		var us := float(Time.get_ticks_usec() - t) / rounds
		var missed := 0
		var extra := 0
		for i in asks.size():
			for o: int in truth[i]:
				missed += 0 if (found[i] as Array).has(o) else 1
			extra += (found[i] as Array).size()
		print("LANES %-6s %.1f us a tick, %.1f us an ask, missed %d, candidates %.1f an ask" % [
			way, us, us / maxi(asks.size(), 1), missed, float(extra) / maxi(asks.size(), 1)])
	quit()


func _battle(squads: int, units: int) -> BattleState:
	var defs := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).defs.duplicate(true)
	for d: Dictionary in defs:
		if d.get("id") == "standard":
			(d["values"]["fire"] as Dictionary).merge({"aim_model": "persistent", "friendly_fire": true, "lane_discipline": true}, true)
			d["values"]["movement"]["model"] = "momentum"
		if d.get("id") == "rifle_squad":
			d["values"]["members"] = [{"unit": "trooper", "count": units}]
	var r := BattleRules.compile(TemplateTable.build(defs), "duel_crossroads")
	var s := BattleState.new(1, r, 1)
	for i in squads:
		var side := i % 2
		# Two ranks a side, so there are friends in the way.
		BattleSetup.spawn_squad(s, side + 1, r.squad_index("rifle_squad"), (40 + side * 40 + (i / 2 % 2) * (8 if side == 1 else -8)) * ONE,
			(r.height / 2 + (i / 4) * 14) * ONE, side * Fixed.ANGLE_HALF)
	Centroids.update(s)
	BattleSim.new().runner.step(s)
	return s


## [unit row, x, y, direction x, y, length, player, squad row] of each asker.
func _asks(s: BattleState, share: int) -> Array:
	var u := s.units
	var out := []
	for row in u.count():
		if (row * 37) % 100 >= share:
			continue
		var me := s.squads.player[s.squads.row_of(u.squad[row])]
		var best := -1
		var far := 1 << 62
		for o in u.count():
			var d := Fixed.distance(u.x[row], u.y[row], u.x[o], u.y[o])
			if s.squads.player[s.squads.row_of(u.squad[o])] != me and d < far:
				far = d
				best = o
		out.append(PackedInt64Array([row, u.x[row], u.y[row], Fixed.div(u.x[best] - u.x[row], far), Fixed.div(u.y[best] - u.y[row], far), far, me, s.squads.row_of(u.squad[row])]))
	return out


## Which of `rows` stand within PAD and half a body of the line.
func _exact(s: BattleState, a: PackedInt64Array, rows: Array) -> Array:
	var u := s.units
	var out := []
	for o: int in rows:
		if o == a[0] or s.squads.player[s.squads.row_of(u.squad[o])] != a[6]:
			continue
		var cx := u.x[o] - a[1]
		var cy := u.y[o] - a[2]
		var along := Fixed.mul(cx, a[3]) + Fixed.mul(cy, a[4])
		if along > 0 and along < a[5] and absi(Fixed.mul(cx, a[4]) - Fixed.mul(cy, a[3])) < PAD + s.rules.ut_hit[u.tmpl[o]] / 2:
			out.append(o)
	return out


func _all(s: BattleState, asks: Array, _g: UnitGrid) -> Array:
	return asks.map(func(a: PackedInt64Array) -> Array: return _exact(s, a, range(s.units.count())))


func _grid(_s: BattleState, asks: Array, g: UnitGrid) -> Array:
	var out := []
	for a: PackedInt64Array in asks:
		var rows := []
		for k in g.near_line(a[1], a[2], a[3], a[4], a[5], PAD, a[6]):
			rows.append(g.row_at(k))
		out.append(rows)
	return out


func _mask(s: BattleState, asks: Array, _g: UnitGrid) -> Array:
	var u := s.units
	var out := []
	for a: PackedInt64Array in asks:
		var bits := 0
		var rows := []
		for o in u.count():
			if o == a[0] or s.squads.player[s.squads.row_of(u.squad[o])] != a[6]:
				continue
			var d := Fixed.distance(a[1], a[2], u.x[o], u.y[o])
			if d > a[5]:
				continue
			# Its sectors: the direction to it, as wide as its body and the pad.
			var at := Fixed.atan2(u.y[o] - a[2], u.x[o] - a[1])
			var wide := Fixed.atan2(PAD + s.rules.ut_hit[u.tmpl[o]], d)
			for k in range((at - wide) * SECTORS / Fixed.ANGLE_FULL - 1, (at + wide) * SECTORS / Fixed.ANGLE_FULL + 2):
				bits |= 1 << posmod(k, SECTORS)
			rows.append(o)
		var mine := posmod(Fixed.atan2(a[4], a[3]) * SECTORS / Fixed.ANGLE_FULL, SECTORS)
		out.append(rows if bits & (1 << mine) != 0 else [])
	return out


func _strip(s: BattleState, asks: Array, _g: UnitGrid) -> Array:
	var u := s.units
	var strips := {}
	var out := []
	for a: PackedInt64Array in asks:
		if not strips.has(a[7]):
			# Across the line from the squad's middle along this first asker's shot.
			var keys := PackedInt64Array()
			for o in u.count():
				if s.squads.player[s.squads.row_of(u.squad[o])] == a[6]:
					keys.append(((Fixed.mul(u.x[o], a[4]) - Fixed.mul(u.y[o], a[3]) + (1 << 40)) << 16) | o)
			keys.sort()
			strips[a[7]] = [keys, a[3], a[4]]
		var st: Array = strips[a[7]]
		var keys: PackedInt64Array = st[0]
		# How far this shot drifts across the strip over its length, either way.
		var mid := Fixed.mul(a[1], st[2]) - Fixed.mul(a[2], st[1])
		var drift := Fixed.mul(absi(Fixed.mul(a[3], st[2]) - Fixed.mul(a[4], st[1])), a[5])
		var rows := []
		var k := keys.bsearch((mid - drift - 2 * PAD + (1 << 40)) << 16)
		var stop := (mid + drift + 2 * PAD + (1 << 40)) << 16
		while k < keys.size() and keys[k] <= stop:
			if keys[k] & 0xFFFF != a[0]:
				rows.append(keys[k] & 0xFFFF)
			k += 1
		out.append(rows)
	return out
