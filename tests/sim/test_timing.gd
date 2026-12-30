extends GutTest
## Seconds in the content, ticks in the rules (sw-ln92.1): whole ticks only,
## and the same content means the same seconds at every tick rate.


static var _loader: PackageLoader


func before_all() -> void:
	_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))


## Core at `tps` ticks per second, with `values` over template `id`'s own.
func _compile(tps: int, id: String = "", values: Dictionary = {}) -> BattleRules:
	var defs := _loader.defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "standard":
			d["values"]["ticks_per_second"] = tps
		if d["id"] == id:
			(d["values"] as Dictionary).merge(values, true)
	return BattleRules.compile(TemplateTable.build(defs), "duel_crossroads")


func test_seconds_become_whole_ticks() -> void:
	var errors := PackedStringArray()
	for c: Array in [["0.1", 10, 1], ["0.1", 20, 2], ["0.05", 20, 1], ["1.5", 10, 15], ["2.4", 20, 48], [3, 20, 60], [0, 10, 0], ["99.9", 10, 999]]:
		assert_eq(Timing.ticks(c[0], c[1], "x", errors), c[2], "%s s at %d" % [c[0], c[1]])
	assert_eq(errors, PackedStringArray())


func test_a_part_tick_is_an_error_that_names_the_field() -> void:
	for c: Array in [["0.05", 10], ["0.33", 10], ["0.33", 20], ["1.01", 20]]:
		var errors := PackedStringArray()
		Timing.ticks(c[0], c[1], "rifle reload_s", errors)
		assert_eq(errors.size(), 1, "%s s at %d" % c)
		assert_string_contains(errors[0], "rifle reload_s")
	var short := PackedStringArray()
	assert_eq(Timing.at_least_one(0, 10, "x", short), 1)
	assert_eq(short.size(), 1, "a duration that must last a tick cannot be zero")


func test_a_rate_adds_up_every_second() -> void:
	for tps: int in [10, 20, 30]:
		for per_s: int in [1, 7, 10, 20, 33]:
			var sum := 0
			for t in range(tps, 2 * tps):
				sum += Timing.share(per_s, t, tps)
			assert_eq(sum, per_s, "%d a second at %d" % [per_s, tps])


func test_the_same_content_means_the_same_seconds_at_both_rates() -> void:
	var a := _compile(10)
	var b := _compile(20)
	assert_eq(a.errors, PackedStringArray())
	assert_eq(b.errors, PackedStringArray())
	assert_eq(b.ticks_per_turn, 2 * a.ticks_per_turn)
	for pair: Array in [[a.wp_reload, b.wp_reload], [a.md_cooldown, b.md_cooldown], [a.bh_hysteresis, b.bh_hysteresis]]:
		assert_eq(pair[1], PackedInt64Array(Array(pair[0]).map(func(n: int) -> int: return 2 * n)))
	assert_eq(b.bh_cadence, a.bh_cadence, "cadences are in beats")
	assert_eq([a.beat_ticks, b.beat_ticks], [1, 2])
	assert_eq(b.morale_interval, 2 * a.morale_interval)
	assert_eq(b.recent_fire_ticks, 2 * a.recent_fire_ticks)


func test_content_off_the_tick_does_not_compile() -> void:
	var weapon := ""
	for d: Dictionary in _loader.defs:
		if d.get("kind", "") == "weapon" and (d["values"] as Dictionary).has("reload_s") and not d.get("abstract", false):
			weapon = d["id"]
	assert_ne(weapon, "")
	var r := _compile(10, weapon, {"reload_s": "0.25"})
	assert_string_contains("\n".join(r.errors), weapon + " reload_s")
	assert_string_contains("\n".join(_compile(15).errors), "multiple of 10")
