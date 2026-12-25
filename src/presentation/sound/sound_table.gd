class_name SoundTable
extends RefCounted
## What the game sounds like, as data (GDD 08 §8.9): data/ui/sound.json says
## which cue is heard for what, how loud and how often, and in which group the
## player sets its volume. This reads it and finds each cue's files. It plays
## nothing: that is SoundDeck.

const PATH := "res://data/ui/sound.json"
const FOLDER := "res://data/ui/sound"
## What a cue is when the table doesn't say.
const CUE: Dictionary = {
	"group": "effects", "db": 0.0, "pitch": 0.05, "gap": 0.03, "voices": 3, "weight": 1, "loop": false, "fade": 0.3, "file": "",
}

static var _table: Dictionary = {}
## Cue ID -> the cue with everything it leaves out filled in.
static var _cues: Dictionary = {}
## Cue ID -> its variants (Array[AudioStream]), loaded when first heard.
static var _takes: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			_table = d
		else:
			push_error("SoundTable: can't read %s" % PATH)
			_table = {"cues": {}}
	return _table


## One part of the table ("controls", "events", ...); {} if there is none.
static func part(name: String) -> Dictionary:
	var d: Variant = table().get(name, {})
	return d if d is Dictionary else {}


## A list of rules of the table ("weapons", "abilities").
static func rules(name: String) -> Array:
	var d: Variant = table().get(name, [])
	return d if d is Array else []


## Group ID -> {"setting", "sample", "one_a_frame"}.
static func groups() -> Dictionary:
	return part("groups")


static func cue_ids() -> PackedStringArray:
	return PackedStringArray(part("cues").keys())


static func has(id: String) -> bool:
	return _cues.has(id) or part("cues").has(id)


## Cue `id` with everything it leaves out filled in; {} when there is none.
static func cue(id: String) -> Dictionary:
	if not _cues.has(id):
		var own: Variant = part("cues").get(id)
		if not own is Dictionary:
			return {}
		_cues[id] = (own as Dictionary).merged(CUE)
	return _cues[id]


## The files of cue `id`: its name, or its name with _1, _2, ...
static func files(id: String) -> PackedStringArray:
	var c := cue(id)
	if c.is_empty():
		return PackedStringArray()
	var stem := "%s/%s" % [FOLDER, id if String(c["file"]).is_empty() else String(c["file"])]
	var out := PackedStringArray()
	if ResourceLoader.exists(stem + ".wav"):
		out.append(stem + ".wav")
	var n := 1
	while ResourceLoader.exists("%s_%d.wav" % [stem, n]):
		out.append("%s_%d.wav" % [stem, n])
		n += 1
	return out


## The sounds of cue `id`, one of which is played each time.
static func takes(id: String) -> Array:
	if not _takes.has(id):
		var out := []
		for f in files(id):
			var s := load(f) as AudioStream
			if s != null:
				out.append(_looped(s) if bool(cue(id)["loop"]) else s)
		if out.is_empty():
			push_warning("SoundTable: cue '%s' has no sound in %s" % [id, FOLDER])
		_takes[id] = out
	return _takes[id]


## A cue for a sound that came with a package, mixed like the cue `like`
## (what would have been heard without it).
static func lend(id: String, stream: AudioStream, like: String) -> void:
	_cues[id] = cue(like) if has(like) else CUE.duplicate()
	_takes[id] = [stream]


## Sets how loud cue `id` is in the mix (dB), until the table is read again.
static func set_db(id: String, db: float) -> void:
	if not cue(id).is_empty():
		_cues[id]["db"] = db


## Writes how loud cues are (cue ID -> dB) into the table's file, which stays as
## it is otherwise. Returns "" or why not.
static func save_mix(dbs: Dictionary, path: String = PATH) -> String:
	var text := FileAccess.get_file_as_string(path)
	for id: String in dbs:
		var line := RegEx.create_from_string("(?m)^(\\s*\"%s\": \\{[^\\n]*\"db\": )-?[0-9.]+" % id)
		if line.search(text) == null:
			return "%s: no cue '%s' with a db" % [path, id]
		text = line.sub(text, "${1}%s" % String.num(float(dbs[id]), 1).trim_suffix(".0"))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "%s: %s" % [path, error_string(FileAccess.get_open_error())]
	f.store_string(text)
	return ""


## Forgets what was read (the table or its files changed).
static func reload() -> void:
	_table = {}
	_cues = {}
	_takes = {}


## The same sound, going round and round.
static func _looped(s: AudioStream) -> AudioStream:
	var wav := s as AudioStreamWAV
	if wav == null:
		return s
	wav = wav.duplicate() as AudioStreamWAV
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	return wav


# --- rules ---------------------------------------------------------------------

## The first of `list` whose `when` the facts meet, or {}. A value "@name" in
## it stands for the fact of that name, and must then be a cue.
static func first_match(list: Array, facts: Dictionary) -> Dictionary:
	for rule: Dictionary in list:
		if not meets(rule.get("when", {}), facts):
			continue
		var out := {}
		var whole := true
		for k: String in rule:
			if k == "when":
				continue
			var v := String(rule[k])
			if v.begins_with("@"):
				v = String(facts.get(v.substr(1), ""))
				whole = whole and has(v)
			out[k] = v
		if whole:
			return out
	return {}


## Whether the facts meet every condition of `when`: a value (or one of a
## list of values), or {"min", "max"} for a number. A fact that is a list
## meets a condition when one of its values does; a missing fact meets none.
static func meets(when: Dictionary, facts: Dictionary) -> bool:
	for k: String in when:
		if not facts.has(k) or not _meets(when[k], facts[k]):
			return false
	return true


static func _meets(want: Variant, fact: Variant) -> bool:
	if want is Dictionary:
		var x := float(str(fact))
		return x >= float((want as Dictionary).get("min", -INF)) and x <= float((want as Dictionary).get("max", INF))
	var wanted: Array = want if want is Array else [want]
	for f: Variant in (fact if fact is Array else [fact]):
		if wanted.has(f):
			return true
	return false
