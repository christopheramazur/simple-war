extends GutTest
## UnitGrid answers exactly like a scan over every unit in row order (the code
## it replaced in ProjectileSystem, kept here as the reference; sw-ln92.1).

const ONE := Fixed.ONE

static var _rules: BattleRules


## A crowded battle: both sides over one stretch of the map, some units dead,
## some on one point, some off the edge, one squad withdrawn.
func _state(sd: int) -> BattleState:
	if _rules == null:
		var l := PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
		_rules = BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	var s := BattleState.new(1, _rules, 1)
	for i in 10:
		BattleSetup.spawn_squad(s, 1 + i % 2, _rules.squad_index("rifle_squad"), 20 * ONE, 20 * ONE, 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var u := s.units
	var x: PackedInt64Array = u.take_column(&"x")
	var y: PackedInt64Array = u.take_column(&"y")
	var hp: PackedInt64Array = u.take_column(&"hp")
	for row in x.size():
		x[row] = rng.randi_range(-2 * ONE, 70 * ONE)
		y[row] = rng.randi_range(-2 * ONE, 50 * ONE)
		if row % 9 == 0:
			hp[row] = 0
		if row % 7 == 1:
			x[row] = x[row - 1]
			y[row] = y[row - 1]
	u.put_column(&"x", x)
	u.put_column(&"y", y)
	u.put_column(&"hp", hp)
	s.squads.set_value(s.squads.id_at(3), &"withdrawn", 1)
	return s


func _foe(s: BattleState, player: int, urow: int) -> bool:
	var srow := s.squads.row_of(s.units.squad[urow])
	return s.units.hp[urow] > 0 and srow >= 0 and s.squads.is_active(srow) and s.squads.player[srow] != player


func _scan_crossed(s: BattleState, x0: int, y0: int, dx: int, dy: int, length: int, player: int) -> Array:
	var u := s.units
	var best := -1
	var best_t := 0
	for urow in u.count():
		if not _foe(s, player, urow):
			continue
		var rad := s.rules.ut_body[u.tmpl[urow]] / 2
		var cx := u.x[urow] - x0
		var cy := u.y[urow] - y0
		var t := Fixed.mul(cx, dx) + Fixed.mul(cy, dy)
		if t < -rad or t > length + rad:
			continue
		var tc := clampi(t, 0, length)
		if Fixed.length(Fixed.mul(dx, tc) - cx, Fixed.mul(dy, tc) - cy) > rad:
			continue
		tc = clampi(t - UnitGrid.half_chord(rad, cx, cy, dx, dy), 0, length)
		if best < 0 or tc < best_t:
			best = urow
			best_t = tc
	return [best, best_t]


func _scan_within(s: BattleState, x: int, y: int, reach: int, player: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for urow in s.units.count():
		if _foe(s, player, urow) and Fixed.distance(x, y, s.units.x[urow], s.units.y[urow]) <= reach:
			out.append(urow)
	return out


func test_it_answers_like_a_scan_of_every_unit() -> void:
	var hits := 0
	var wrong := PackedStringArray()
	for sd in 4:
		var s := _state(sd)
		var g := UnitGrid.new()
		g.build(s)
		var rng := RandomNumberGenerator.new()
		rng.seed = 100 + sd
		for i in 600:
			var x := rng.randi_range(-3 * ONE, 72 * ONE)
			var y := rng.randi_range(-3 * ONE, 52 * ONE)
			var ang := rng.randi_range(0, Fixed.ANGLE_FULL - 1)
			if i % 5 == 0:
				ang = (i / 5 % 8) * Fixed.ANGLE_FULL / 8 + rng.randi_range(-40, 40)  # near the axes and diagonals
			var dx := Fixed.fcos(ang)
			var dy := Fixed.fsin(ang)
			var length := rng.randi_range(0, [ONE, 6 * ONE, 30 * ONE, 120 * ONE][i % 4])
			var player := i % 3  # 0: nobody is skipped
			var want := _scan_crossed(s, x, y, dx, dy, length, player)
			var got := g.first_crossed(x, y, dx, dy, length, player, false)
			hits += 1 if want[0] >= 0 else 0
			if got != want:
				wrong.append("seed %d shot %d: %s, scan %s" % [sd, i, got, want])
			var reach := rng.randi_range(0, 12 * ONE)
			if g.within(x, y, reach, player, false) != _scan_within(s, x, y, reach, player):
				wrong.append("seed %d circle %d" % [sd, i])
	assert_eq(wrong, PackedStringArray())
	assert_gt(hits, 300, "enough shots hit something to compare")


## A slanted shot into a tight line enters the near man's side before it
## passes his neighbour's centre (sw-ln92.14).
func test_the_first_body_entered_is_hit() -> void:
	var s := _state(1)
	var u := s.units
	var pair := PackedInt64Array()
	for urow in u.count():
		if _foe(s, 1, urow) and pair.size() < 2:
			pair.append(urow)
	var rad: int = s.rules.ut_body[u.tmpl[pair[0]]] / 2
	# The shot runs level through y = 80 m. The first stands farther on but
	# square in its path; the second is nearer, and only grazed.
	for i in 2:
		u.set_value(u.id_at(pair[i]), &"x", 100 * ONE - (rad / 2 if i == 1 else 0))
		u.set_value(u.id_at(pair[i]), &"y", 80 * ONE + (rad * 99 / 100 if i == 1 else 0))
	var g := UnitGrid.new()
	g.build(s)
	var hit := g.first_crossed(90 * ONE, 80 * ONE, ONE, 0, 20 * ONE, 1, false)
	assert_eq(hit[0], pair[0], "it enters this body first")
	assert_almost_eq(hit[1], 10 * ONE - rad, 2, "and stops at its edge")
	assert_eq(g.first_crossed(90 * ONE, 80 * ONE, ONE, 0, 20 * ONE, 1, false, true)[0], pair[1], "the old order took the nearer centre")


func test_a_tie_goes_to_the_lowest_row() -> void:
	var s := _state(1)
	var g := UnitGrid.new()
	var u := s.units
	var pair := PackedInt64Array()
	for urow in u.count():
		if _foe(s, 1, urow) and pair.size() < 2:
			pair.append(urow)
	for urow in pair:
		u.set_value(u.id_at(urow), &"x", 100 * ONE)
		u.set_value(u.id_at(urow), &"y", 80 * ONE)
	g.build(s)
	assert_eq(g.first_crossed(90 * ONE, 80 * ONE, ONE, 0, 20 * ONE, 1, false)[0], pair[0])
	assert_eq(g.body_at(s, 100 * ONE, 80 * ONE, 1, false), pair[0])
