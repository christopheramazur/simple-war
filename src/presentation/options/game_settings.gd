class_name GameSettings
extends RefCounted
## The player's saved settings (sw-ll4.19; the display part of sw-ll4.10):
## window mode and size, vsync, UI scale, how loud it is, and how long a turn
## takes to play out. Kept in `user://settings.cfg`. Presentation only: nothing here
## touches a match.

const SECTION := "settings"
const MODES: Array[String] = ["windowed", "borderless", "fullscreen"]
const MODE_NAMES: Dictionary = {"windowed": "options.mode.windowed", "borderless": "options.mode.borderless", "fullscreen": "options.mode.fullscreen"}
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160)]
const UI_SCALES: Array[float] = [0.75, 1.0, 1.25, 1.5, 2.0]
const TURN_SECONDS: Array[float] = [0.0, 2.0, 5.0, 10.0]
## How fast the Creature Arena plays its turns, times its usual speed (sw-iqz6.10):
## a 30-tick turn takes 3 s at 1x.
const ARENA_SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0]
## How long a battle alert stays marked NEW (sw-9un): 0 = until dismissed.
const ALERT_SECONDS: Array[float] = [6.0, 20.0, 60.0, 120.0, 0.0]
## Frame rate caps (sw-gtj): 0 = uncapped. Keeps planning from burning a core.
const MAX_FPS: Array[int] = [30, 60, 120, 144, 240, 0]
const DEFAULTS: Dictionary = {
	"window_mode": "windowed", "width": 1280, "height": 720, "vsync": true, "max_fps": 144, "ui_scale": 1.0, "turn_seconds": 5.0, "arena_speed": 1.0, "arena_callouts": "few",
	"ui_theme": "default", "side_width": 300, "team_palette": "okabe_ito", "alert_seconds": 6.0,
	"forecast_detail": "summary", "telemetry_opt_in": false, "tooltip_delay": 0.4, "display_revert_seconds": 15.0,
	"untimed": false, "reduced_motion": false, "pan_speed": 1.0, "follow_moves": true,
	"volume": 0.8, "volume_effects": 1.0, "volume_interface": 1.0, "volume_ambience": 1.0, "background_sound": false,
	"folded_sections": {},  # "<panel>.<section>" -> folded, as the player left it (UiPanel)
}
## How fast held keys and the stick pan a view (KeyPan), times its usual speed.
const PAN_SPEEDS: Array[float] = [0.5, 0.75, 1.0, 1.5, 2.0]
## How long the pointer rests before a tooltip shows (GDD 08 §8.4, sw-nlv4.11).
const TOOLTIP_DELAYS: Array[float] = [0.0, 0.2, 0.4, 0.7, 1.0, 1.5]
## How long "Keep these settings?" waits before it reverts a display change;
## 0 = it waits for an answer (the untimed option, GDD 08 §8.5, sw-nlv4.8).
const REVERT_SECONDS: Array[float] = [10.0, 15.0, 30.0, 0.0]
## What apply() has to do something for when it changes; the others are read
## where they are needed.
const SOUND_KEYS: Array[String] = ["volume", "volume_effects", "volume_interface", "volume_ambience", "background_sound"]
const DISPLAY_KEYS: Array[String] = ["window_mode", "width", "height", "vsync", "max_fps", "ui_scale", "ui_theme"]
## Display settings that apply with a revert prompt (the rest apply at once).
const RISKY: Array[String] = ["window_mode", "width", "height", "ui_scale"]
## The smallest logical view a UI scale may leave (GDD 08 §8.2: "about
## 960x540", while 150% at 1280x720 stays allowed, so the floor is that
## combination's 853x480; 200% then needs a 1920x1080 window).
const MIN_VIEW := Vector2(853, 480)
## How much a forecast contact marker says (sw-czg).
const FORECAST_DETAILS: Array[String] = ["summary", "numbers"]
## How much the Creature Arena says at its creatures as a turn plays
## (sw-iqz6.12, PlaybackTell.DENSITIES): none, the important one per creature, or every one.
const CALLOUTS: Array[String] = ["off", "few", "all"]
const CALLOUT_NAMES: Dictionary = {"off": "options.callouts.off", "few": "options.callouts.few", "all": "options.callouts.all"}
const FORECAST_DETAIL_NAMES: Dictionary = {"summary": "options.forecast.summary", "numbers": "options.forecast.numbers"}

## Where the settings are kept (tests point this elsewhere).
static var path: String = "user://settings.cfg"
static var _values: Dictionary = {}
static var _loaded_from: String = ""


static func _load() -> void:
	if _loaded_from == path:
		return
	_loaded_from = path
	_values = DEFAULTS.duplicate(true)
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for key: String in DEFAULTS:
		var v: Variant = cfg.get_value(SECTION, key, DEFAULTS[key])
		if typeof(v) == typeof(DEFAULTS[key]) or (v is int and DEFAULTS[key] is float):
			_values[key] = v


## The turn clock a new match starts with, from the saved settings: the
## untimed assist (sw-ll4.30; GDD 01 §R2Q2). Ranked will not use it
## (its guard lands with ranked play). Builds data only: a match reads the
## clock it is given.
static func clock_config() -> ClockConfig:
	var c := ClockConfig.new()
	c.untimed = bool(value("untimed"))
	return c


## Whether the player has saved settings (if not, the project's window is
## left as it starts).
static func saved() -> bool:
	return FileAccess.file_exists(path)


static func value(key: String) -> Variant:
	_load()
	return _values.get(key, DEFAULTS.get(key))


## Sets one setting and saves the file. Returns "" or why it was not saved.
static func set_value(key: String, v: Variant) -> String:
	_load()
	if not DEFAULTS.has(key):
		return String(TranslationServer.translate("options.err.no_such_setting"))
	_values[key] = v
	var cfg := ConfigFile.new()
	for k: String in _values:
		cfg.set_value(SECTION, k, _values[k])
	return "" if cfg.save(path) == OK else String(TranslationServer.translate("options.err.could_not_write")).format({"path": path})


## Window sizes that fit the screen the window is on (always at least one).
static func sizes_for(screen: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for s in SIZES:
		if s.x <= screen.x and s.y <= screen.y:
			out.append(s)
	if out.is_empty():
		out.append(SIZES[0])
	return out


## Whether `scale` leaves at least MIN_VIEW of logical view in a window of
## `window_px` physical pixels.
static func scale_fits(scale: float, window_px: Vector2i) -> bool:
	return window_px.x / scale >= MIN_VIEW.x - 0.5 and window_px.y / scale >= MIN_VIEW.y - 0.5


## Applies the display settings to a window, and the volumes: all of them, or
## what a change of `key` asks for (a volume being dragged must not set the
## window up again at every step). The display is left alone without a real one
## (headless runs) and for a window embedded in another.
static func apply(window: Window, key: String = "") -> void:
	_load()
	if key.is_empty() or key in SOUND_KEYS:
		SoundDeck.apply_levels()
	if window == null or not (key.is_empty() or key in DISPLAY_KEYS):
		return
	window.content_scale_factor = float(value("ui_scale"))
	UiTheme.apply(window)
	if DisplayServer.get_name() == "headless" or window.is_embedded():
		return
	Engine.max_fps = maxi(int(value("max_fps")), 0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(value("vsync")) else DisplayServer.VSYNC_DISABLED)
	match String(value("window_mode")):
		"borderless":
			window.mode = Window.MODE_FULLSCREEN
		"fullscreen":
			window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		_:
			window.mode = Window.MODE_WINDOWED
			window.borderless = false
			var want := Vector2i(int(value("width")), int(value("height")))
			if window.size != want:
				window.size = want
				var screen := DisplayServer.screen_get_usable_rect(window.current_screen)
				window.position = screen.position + (screen.size - want) / 2
