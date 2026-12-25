class_name BattleSounds
extends RefCounted
## What a played-back battle turn sounds like (GDD 08 §8.9): everything BattleFx
## shows, as a score: a list of cues in the order they are heard, each at the
## frame and the place it is seen. Built once per record. A shot is heard
## where it is fired; what it does, where it lands.

## Frames within which an ability's flight leaves after the ability was used.
const LAUNCH_SLACK: float = 1.0


## [[frame (float), cue ID, place (metres) or null], ...], by frame.
static func score(fx: BattleFx, sounds: SoundSet) -> Array:
	var out := []
	var plain := SoundTable.part("battle")
	var say := func(at: float, cue: String, place: Variant) -> void:
		if not cue.is_empty():
			out.append([at, cue, place])
	var thrown := fx.uses.filter(func(u: Dictionary) -> bool: return u["flying"])
	for s: Dictionary in fx.shots:
		var launch := float(s["launch"])
		if _is_thrown(s, thrown):
			say.call(launch, String(plain.get("throw", "")), s["from"])  # what it does is heard where it lands
			continue
		var w := sounds.weapon_of(fx.template_of(int(s["shooter"]), launch))
		say.call(launch, w["fire"], s["from"])
		if not String(w["land"]).is_empty():
			say.call(float(s["land"]), w["land"], s["to"])
		elif not s["hit"]:
			say.call(float(s["land"]), String(plain.get("miss", "")), s["to"])
	for h: Dictionary in fx.hits:
		say.call(float(h["at"]), String(plain.get("hit", "")), fx.point(int(h["unit"]), float(h["at"])))
	for d: Dictionary in fx.deaths:
		say.call(float(d["at"]), String(plain.get("death", "")), d["pos"])
	for u: Dictionary in fx.uses:
		if not u["flying"]:
			var at := float(u["at"])
			say.call(at, sounds.ability(String(u["ability"])), u["point"] if u["point"] != null else fx.squad_point(int(u["squad"]), at))
	for c: Dictionary in fx.arrivals:
		say.call(float(c["at"]), String(plain.get("arrival", "")), c["pos"])
	for c: Dictionary in fx.departures:
		say.call(float(c["at"]), String(plain.get("departure", "")), c["pos"])
	for m: Dictionary in fx.marks:
		say.call(float(m["at"]), mark_cue(StringName(m["type"]), m["data"], sounds), _mark_place(fx, m))
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


## The cue of an event drawn as a mark ("" = silent).
static func mark_cue(type: StringName, data: Dictionary, sounds: SoundSet) -> String:
	if type == &"ability_landed":
		return sounds.ability(String(data.get("ability", "")))
	return String(SoundTable.part("marks").get(String(type), ""))


static func _mark_place(fx: BattleFx, m: Dictionary) -> Variant:
	var d: Dictionary = m["data"]
	if d.has("x") and d.has("y"):
		return EventMarks.fixed(d, "x", "y")
	return fx.squad_point(int(d.get("squad", d.get("a", -1))), float(m["at"]))


## Whether shot `s` is an ability on its way, not a weapon's.
static func _is_thrown(s: Dictionary, thrown: Array) -> bool:
	for u: Dictionary in thrown:
		if absf(float(s["launch"]) - float(u["at"])) <= LAUNCH_SLACK and u["point"] is Vector2 \
				and (u["point"] as Vector2).distance_to(s["to"]) < 1.5:
			return true
	return false
