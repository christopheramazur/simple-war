class_name SoundSet
extends RefCounted
## How the loaded packages' weapons and abilities sound (GDD 03 §3.7, GDD 08
## §8.9), as ArtSet is how they look: a template's own `sound` if it names one
## (a cue of data/ui/sound.json, or a sound asset of a package), else what the
## table's rules make of its stats. So content sounds right without anybody
## giving it a sound, and a mod can bring its own.

var _loader: PackageLoader
## Unit template ID -> {"fire", "land"}: cues of its weapon ("land" "" = the
## shot lands as a hit or a miss).
var _weapons: Dictionary = {}
## Ability template ID -> cue.
var _abilities: Dictionary = {}


static func from_loader(loader: PackageLoader) -> SoundSet:
	var s := SoundSet.new()
	s._loader = loader
	return s


## The cues of what unit `template` carries.
func weapon_of(template: String) -> Dictionary:
	if not _weapons.has(template):
		var v := _values(_carrier(template))
		_weapons[template] = weapon(String(v.get("weapon", "")))
	return _weapons[template]


## The cues of weapon template `id`; {"fire": "", "land": ""} for none.
func weapon(id: String) -> Dictionary:
	var out := {"fire": "", "land": ""}
	var v := _values(id)
	if v.is_empty():
		return out
	out.merge(SoundTable.first_match(SoundTable.rules("weapons"), weapon_facts(v)), true)
	var own: Variant = v.get("sound")
	if own is Dictionary:
		for k: String in ["fire", "land"]:
			if (own as Dictionary).has(k):
				out[k] = _own(String(own[k]), out[k])
	return out


## The cue of ability template `id` ("" for none).
func ability(id: String) -> String:
	if not _abilities.has(id):
		var v := _values(id)
		var cue := ""
		if not v.is_empty():
			cue = String(SoundTable.first_match(SoundTable.rules("abilities"), ability_facts(v, _values(String(v.get("bundle", ""))))).get("cue", ""))
			if v.has("sound"):
				cue = _own(String(v["sound"]), cue)
		_abilities[id] = cue
	return _abilities[id]


## What the weapon rules can ask about: the template's values, and those of its
## first fire mode, under their names in the schema.
static func weapon_facts(v: Dictionary) -> Dictionary:
	var modes: Dictionary = v.get("modes", {})
	return v.merged(modes.values()[0]) if not modes.is_empty() else v


## What the ability rules can ask about: the template's values, its
## activation's, `op` (what its effects do) and `element` (its strikes').
static func ability_facts(v: Dictionary, bundle: Dictionary) -> Dictionary:
	var out := v.merged(v.get("activation", {}))
	var ops := []
	for e: Dictionary in bundle.get("effects", []):
		ops.append(String(e.get("op", "")))
		if e.has("element"):
			out["element"] = String(e["element"])
	out["op"] = ops
	return out


## A template's own sound: a cue of the table, or a package's sound asset, then
## a cue by its full ID, mixed like the one the stats gave.
func _own(ref: String, like: String) -> String:
	if ref.is_empty() or SoundTable.has(ref):
		return ref
	var full := _loader.resolve_asset(ref)
	if not SoundTable.has(full):
		var stream := _loader.load_sound(full)
		if stream == null:
			push_warning("SoundSet: '%s' is neither a cue nor a sound of a package" % ref)
			return like
		SoundTable.lend(full, stream, like)
	return full


## A creature fights with the weapon of its unit.
func _carrier(id: String) -> String:
	var v := _values(id)
	return String(v["unit"]) if not v.has("weapon") and v.get("unit") is String else id


func _values(id: String) -> Dictionary:
	var t := _loader.templates if _loader != null else null
	return t.values_of(id) if t != null and not id.is_empty() and t.has(id) else {}
