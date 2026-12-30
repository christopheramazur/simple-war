extends GutTest
## A save from before the 20 ticks per second era (sw-ln92.1) is refused with
## a reason a player can read, never played at the wrong rate. The arena's is
## in test_arena_turn_length.gd.

const FIXTURE := "res://tests/fixtures/rules"


## `bytes` with the version number set to `v`.
func _aged(bytes: PackedByteArray, decode: Callable, v: int) -> PackedByteArray:
	var d: Dictionary = decode.call(bytes)
	d["version"] = v
	return var_to_bytes(d).compress(FileAccess.COMPRESSION_GZIP)


func test_an_old_battle_save_is_refused_as_old() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray([FIXTURE]))
	var s := BattleSession.create(l.templates, l.data_hash, "duel_crossroads", 1)
	var bytes := s.save()
	assert_not_null(BattleSession.load_save(bytes, l.templates, l.data_hash), BattleSession.last_error)
	assert_null(BattleSession.load_save(_aged(bytes, BattleSession._decode, 1), l.templates, l.data_hash))
	assert_string_contains(BattleSession.last_error, "older version")


func test_an_old_war_save_is_refused_as_old() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray([FIXTURE]))
	var s := OverworldSession.create(l.templates, l.data_hash, "test_vale", 1)
	var bytes := s.save()
	assert_not_null(OverworldSession.load_save(bytes, l.templates, l.data_hash), OverworldSession.last_error)
	assert_null(OverworldSession.load_save(_aged(bytes, OverworldSession._decode, 1), l.templates, l.data_hash))
	assert_string_contains(OverworldSession.last_error, "older version")
