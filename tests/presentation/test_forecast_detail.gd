extends GutTest
## Contact forecast detail (sw-abk): the summary is the default, numbers
## are a saved setting, and an unknown value is refused.

const SETTINGS := "user://test_settings_forecast_detail.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""  # force a reload: no file means defaults


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"


func test_the_default_is_summary() -> void:
	assert_eq(str(GameSettings.value("forecast_detail")), "summary")
	assert_eq(GameSettings.FORECAST_DETAILS, ["summary", "numbers"])


func test_numbers_is_saved_and_read_back() -> void:
	assert_eq(GameSettings.set_value("forecast_detail", "numbers"), "")
	GameSettings._loaded_from = ""
	assert_eq(str(GameSettings.value("forecast_detail")), "numbers")


func test_every_detail_has_a_name() -> void:
	for d in GameSettings.FORECAST_DETAILS:
		assert_true(GameSettings.FORECAST_DETAIL_NAMES.has(d), "%s is named" % d)


func test_summary_label_hides_numbers_by_default() -> void:
	var ct := {"dealt": 12 * Fixed.ONE, "taken": 5 * Fixed.ONE}
	var numbers := String(GameSettings.value("forecast_detail")) == "numbers"
	assert_false(numbers)
	assert_eq(Telegraph.contact_label(ct, numbers), "⚔ favourable")
