class_name SoundDeck
extends Node
## Plays the game's sounds: the one place that makes noise (autoload "Sound";
## GDD 04 §4.8, GDD 08 §8.9). Everything else names a cue of the table
## (SoundTable):
##   SoundDeck.play("taken", where)   one sound, at a point of the screen or not
##   SoundDeck.hold("march", 0.6)     a loop, for as long as somebody asks for
##                                    it every frame; then it fades
## So nobody starts a loop and forgets to stop it, and a screen that goes away
## takes its sounds with it.
##
## Code calls the class, never the autoload's name: a script run without the
## autoload (a tool, a test) is then silent instead of not compiling.
##
## The buses are the table's groups, under a limiter on Master, each as loud as
## its setting. Silent where nobody listens (UiMotion.still: headless runs,
## stills); what would have been heard is then in `heard`.
##
## Nothing in the game may depend on it, and nothing is said by sound alone
## (GDD 08 §8.9).

const FLAT_PLAYERS: int = 8
const PLACED_PLAYERS: int = 24
## The loudest the whole may get (dBFS).
const CEILING_DB: float = -0.5
## A player with a place shares its sound out between the two sides, so in the
## middle each has half of it: this much quieter than one without (dB).
const PLACED_DB: float = 6.0
## How far off a sound at a point can still be heard, in screen diagonals.
const REACH: float = 1.5
const HEARD_KEPT: int = 400
## How long a loop is heard as a sample.
const SAMPLE_MS: int = 1500

## What a silent deck would have played: [{"cue", "at" (Vector2 or null),
## "db"}], the last HEARD_KEPT.
static var heard: Array[Dictionary] = []
## How many times each cue was started, for measuring the mix (SoundTour):
## those the limiter held back are not in it.
static var started: Dictionary = {}

static var _on: SoundDeck

var _limiter := SoundLimiter.new()
var _ui := UiSounds.new()
var _rng := RandomNumberGenerator.new()
var _flat: Array[AudioStreamPlayer] = []
var _placed: Array[AudioStreamPlayer2D] = []
## Cue ID -> the variant played last (the next is another one).
var _last_take: Dictionary = {}
## Group ID -> [cue ID, at, db], the weightiest asked for in this frame.
var _this_frame: Dictionary = {}
## Loops asked for in this frame: cue ID -> level (0..1).
var _asked: Dictionary = {}
## The place asked for in this frame ("" for none), and the layers of the place
## heard now (null when nobody asks for a place).
var _place_asked: String = ""
var _mix: AmbienceMix = null
## Loops heard as a sample: cue ID -> until when (ms).
var _sampled: Dictionary = {}
## Loops sounding: cue ID -> {"player", "level"}.
var _loops: Dictionary = {}
## The game's window is not the one in use.
var _away: bool = false


func _enter_tree() -> void:
	_on = self
	process_mode = Node.PROCESS_MODE_ALWAYS  # a paused game still answers a press
	_make_buses()
	apply_levels()
	_ui.watch(get_tree())


func _exit_tree() -> void:
	if _on == self:
		_on = null


# --- what others call ------------------------------------------------------------

## Plays cue `id` once: at a point of the screen (canvas coordinates), or
## everywhere alike. `db`: louder or quieter than the table has it.
static func play(id: String, at: Variant = null, db: float = 0.0) -> void:
	if _on != null and not id.is_empty():
		_on._ask(id, at, db)


## Keeps loop `id` sounding at `level` (0..1) through this frame.
static func hold(id: String, level: float = 1.0) -> void:
	if _on != null and not id.is_empty() and level > 0.0:
		_on._asked[id] = maxf(level, float(_on._asked.get(id, 0.0)))


## Lets group `group` be heard as it is loud now (while its volume is set): its
## sample cue, a loop for a moment.
static func sample(group: String) -> void:
	var id := String((SoundTable.groups().get(group, {}) as Dictionary).get("sample", ""))
	if _on == null or id.is_empty():
		return
	if bool(SoundTable.cue(id)["loop"]):
		_on._sampled[id] = Time.get_ticks_msec() + SAMPLE_MS
	else:
		play(id)


## The ambience of a place ("menu", "overworld", "battle"), through this frame:
## its layers come and go (AmbienceMix, sound.json "places").
static func place(name: String) -> void:
	if _on != null and not name.is_empty():
		_on._place_asked = name


## Whether nobody listens.
static func silent() -> bool:
	return UiMotion.still


## Sets the buses as loud as the player wants them (GameSettings).
static func apply_levels() -> void:
	AudioServer.set_bus_volume_db(0, level_db(float(GameSettings.value("volume"))))
	AudioServer.set_bus_mute(0, _on != null and _on._away and not bool(GameSettings.value("background_sound")))
	for g: String in SoundTable.groups():
		var group: Dictionary = SoundTable.groups()[g]
		var bus := AudioServer.get_bus_index(g)
		if bus > 0:
			AudioServer.set_bus_volume_db(bus, level_db(float(GameSettings.value(String(group["setting"])))) + float(group.get("db", 0.0)))


## A volume setting (0..1) in decibels. Squared, so that half way sounds about
## half as loud; 0 is silent.
static func level_db(v: float) -> float:
	return linear_to_db(maxf(clampf(v, 0.0, 1.0) ** 2, 1e-5))


## Plays what was asked for in this frame of the groups with one sound a
## frame. Runs by itself every frame; a test may not want to wait for one.
static func flush() -> void:
	if _on != null:
		_on._flush()


## The cues in `heard`.
static func heard_cues() -> PackedStringArray:
	return PackedStringArray(heard.map(func(h: Dictionary) -> String: return h["cue"]))


# --- playing ---------------------------------------------------------------------

func _ask(id: String, at: Variant, db: float) -> void:
	var cue := SoundTable.cue(id)
	if cue.is_empty():
		push_warning("SoundDeck: no cue '%s' in %s" % [id, SoundTable.PATH])
		return
	var group := String(cue["group"])
	if not bool((SoundTable.groups().get(group, {}) as Dictionary).get("one_a_frame", false)):
		_start(id, cue, at, db)
		return
	var now: Array = _this_frame.get(group, [])
	if now.is_empty() or int(cue["weight"]) > int(SoundTable.cue(now[0])["weight"]):
		_this_frame[group] = [id, at, db]


func _flush() -> void:
	for group: String in _this_frame:
		var one: Array = _this_frame[group]
		_start(one[0], SoundTable.cue(one[0]), one[1], one[2])
	_this_frame.clear()


func _start(id: String, cue: Dictionary, at: Variant, db: float) -> void:
	if silent():
		heard.append({"cue": id, "at": at, "db": db})
		if heard.size() > HEARD_KEPT:
			heard.pop_front()
		return
	var stream := _take(id)
	if stream == null or not _limiter.admit(id, cue, Time.get_ticks_msec() / 1000.0, stream.get_length()):
		return
	started[id] = int(started.get(id, 0)) + 1
	var p: Node = _free_player(at is Vector2)
	p.set(&"stream", stream)
	p.set(&"bus", StringName(cue["group"]))
	p.set(&"volume_db", float(cue["db"]) + db + (PLACED_DB if at is Vector2 else 0.0))
	p.set(&"pitch_scale", 1.0 + _rng.randf_range(-1.0, 1.0) * float(cue["pitch"]))
	if at is Vector2:
		(p as AudioStreamPlayer2D).global_position = at
		(p as AudioStreamPlayer2D).max_distance = get_viewport().get_visible_rect().size.length() * REACH
	p.call(&"play")


## One of the cue's variants, not the one before.
func _take(id: String) -> AudioStream:
	var takes := SoundTable.takes(id)
	if takes.is_empty():
		return null
	var i := _rng.randi() % takes.size()
	if takes.size() > 1 and i == int(_last_take.get(id, -1)):
		i = (i + 1) % takes.size()
	_last_take[id] = i
	return takes[i]


## A player with nothing to do; with all of them busy, the one nearest its end.
func _free_player(placed: bool) -> Node:
	var pool: Array = _placed if placed else _flat
	var oldest: Node = null
	var most := -1.0
	for p: Node in pool:
		if not bool(p.get(&"playing")):
			return p
		var at := float(p.call(&"get_playback_position"))
		if at > most:
			most = at
			oldest = p
	if pool.size() < (PLACED_PLAYERS if placed else FLAT_PLAYERS):
		var p: Node = AudioStreamPlayer2D.new() if placed else AudioStreamPlayer.new()
		pool.append(p)
		add_child(p)
		return p
	oldest.call(&"stop")
	return oldest


func _process(delta: float) -> void:
	_flush()
	_step_place(delta)
	for id: String in _sampled.keys():
		if Time.get_ticks_msec() < int(_sampled[id]):
			_asked[id] = 1.0
		else:
			_sampled.erase(id)
	for id: String in _asked:
		if not _loops.has(id) and not silent():
			_begin_loop(id)
	for id: String in _loops.keys():
		var loop: Dictionary = _loops[id]
		var cue := SoundTable.cue(id)
		loop["level"] = move_toward(float(loop["level"]), float(_asked.get(id, 0.0)), delta / maxf(float(cue["fade"]), 0.01))
		var p: AudioStreamPlayer = loop["player"]
		p.volume_db = float(cue["db"]) + linear_to_db(maxf(float(loop["level"]), 0.0001))
		if float(loop["level"]) <= 0.0 or silent():
			_loops.erase(id)
			p.queue_free()
	_asked.clear()


## The layers of the place asked for this frame move on by `delta`, and what
## they ask for is held like any loop. A place nobody asks for any more is
## dropped; its loops fade out with the rest.
func _step_place(delta: float) -> void:
	var now := _place_asked
	_place_asked = ""
	if now.is_empty():
		_mix = null
		return
	if _mix == null or _mix.place != now:
		_mix = AmbienceMix.new(now, SoundTable.part("places").get(now, {}), _rng)
	_mix.step(delta)
	for id: String in _mix.asked():
		_asked[id] = maxf(float(_mix.asked()[id]), float(_asked.get(id, 0.0)))


## Loops start at any point of theirs, so a place doesn't always begin with
## the same bird.
func _begin_loop(id: String) -> void:
	var stream := _take(id)
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = StringName(SoundTable.cue(id)["group"])
	p.volume_db = -80.0
	add_child(p)
	p.play(_rng.randf() * stream.get_length())
	_loops[id] = {"player": p, "level": 0.0}


# --- the buses -------------------------------------------------------------------

func _make_buses() -> void:
	if AudioServer.get_bus_effect_count(0) == 0:
		var limit := AudioEffectHardLimiter.new()
		limit.ceiling_db = CEILING_DB
		AudioServer.add_bus_effect(0, limit)
	for g: String in SoundTable.groups():
		if AudioServer.get_bus_index(g) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, g)
			AudioServer.set_bus_send(i, &"Master")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_away = what == NOTIFICATION_APPLICATION_FOCUS_OUT
		apply_levels()
