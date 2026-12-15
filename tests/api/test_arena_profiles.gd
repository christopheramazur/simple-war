extends GutTest
## The arena's AI handler as AI controller profiles in data (sw-l1su.95.2):
## controller_profile templates in the arena package whose battle process is
## "arena_handler" tune the handler's switches, its creatures' own ability
## calls and its lineup draw; the default profile plays as the constants did.

const MINE := ["cindermole", "tidewisp", "mossbound"]
const THEIRS := ["shellguard", "mossbound", "tidewisp"]


func test_the_handler_profiles_come_from_the_package() -> void:
	var ids := BattleCatalog.arena().handler_profiles()
	assert_eq(ids[0], BattleCatalog.DEFAULT_PROFILE, "the default comes first")
	assert_has(ids, "arena_handler_careful")
	assert_has(ids, "arena_handler_brawler")
	assert_eq(ArenaHandler.defaults(), ArenaHandler.DEFAULTS, "the package's handler_ai carries today's defaults")
	assert_eq(BattleCatalog.arena().profile_tuning(BattleCatalog.DEFAULT_PROFILE), ArenaHandler.defaults(), "the default profile is the package's defaults")
	assert_eq(BattleCatalog.arena().profile_tuning("no_such_profile"), ArenaHandler.defaults(), "an unknown profile plays the defaults")


func test_a_profile_draws_its_lineup_by_its_repeat_rule() -> void:
	var pool := PackedStringArray(["cindermole", "tidewisp", "mossbound"])
	assert_eq(BattleCatalog.arena().ai_team(pool, 6, 4), BattleCatalog.arena().profile_lineup(BattleCatalog.DEFAULT_PROFILE, pool, 6, 4), "the old draw is the default profile's")
	var careful := BattleCatalog.arena().profile_lineup("arena_handler_careful", pool, 3, 4)
	var seen := {}
	for id in careful:
		assert_false(seen.has(id), "the careful handler brings each species once")
		seen[id] = true


func _hurt(m: ArenaMatch, key: String, pct: int) -> void:
	var st := m.run.state
	var row := st.squads.row_of(m.run.sids[key])
	for urow in Centroids.units_of(st, row):
		st.units.set_value(st.units.id_at(urow), &"hp", st.units.hp_max[urow] * pct / 100)


func _switches(out: Array) -> Array:
	return out.filter(func(e: Dictionary) -> bool: return e.has("handler"))


func test_the_profile_sets_when_the_handler_recalls_a_creature() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	assert_true(m.start(), m.error)
	_hurt(m, "p2_0", 45)
	assert_eq(_switches(m._handler_commands(ArenaMatch.AI)).size(), 0, "the default handler keeps it in at 45%")
	m.profiles[ArenaMatch.AI] = "arena_handler_careful"
	var sw := _switches(m._handler_commands(ArenaMatch.AI))
	assert_eq(sw.size(), 1, "the careful handler recalls it")
	assert_eq(sw[0]["slot"], 1)
