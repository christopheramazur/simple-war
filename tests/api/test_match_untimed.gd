extends GutTest
## The untimed assist reaches the match's clock (sw-ll4.30): MatchDriver's
## session factories take the ClockConfig they are given, and a timed clock
## stays the default.


func test_a_match_is_timed_by_default() -> void:
	var s := MatchDriver.play_session("test_vale", 7)
	assert_false(s.clock.config.untimed)


func test_an_untimed_clock_config_reaches_the_overworld_session() -> void:
	var c := ClockConfig.new()
	c.untimed = true
	var s := MatchDriver.play_session("test_vale", 7, c)
	assert_true(s.clock.config.untimed)


func test_the_demo_session_takes_it_too() -> void:
	var c := ClockConfig.new()
	c.untimed = true
	assert_true(MatchDriver.demo_session(c).clock.config.untimed)


func test_the_clock_from_settings_follows_the_saved_flag() -> void:
	var path := "user://test_untimed_clock.cfg"
	DirAccess.remove_absolute(path)
	GameSettings.path = path
	GameSettings._loaded_from = ""
	assert_false(GameSettings.clock_config().untimed)
	GameSettings.set_value("untimed", true)
	assert_true(GameSettings.clock_config().untimed)
	DirAccess.remove_absolute(path)
	GameSettings.path = "user://settings.cfg"
	GameSettings._loaded_from = ""
