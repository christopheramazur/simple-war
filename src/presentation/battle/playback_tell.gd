class_name PlaybackTell
extends RefCounted
## What a battle's playback tells as it plays (sw-iqz6.12): short callouts at
## the creatures (a move's name as it starts, the damage where it lands, an
## effective or resisted hit, a status gained or lost, a miss, a dodge, a
## block, a faint) and the log lines of the same moments, each naming who did
## what to whom with the number.
##
## Read only from a playback record (BattleProjection: "facts" and "marks",
## both [[frame, type, data]], fogged for the viewer): a squad written as -1 was
## not seen, so it gets no callout. Pure: build() once per record, shown() per
## drawn frame.

## How important a callout is: when much happens at once the higher wins.
const RANK_FAINT: int = 5
const RANK_MOVE: int = 4
const RANK_BIG: int = 3
const RANK_HIT: int = 2
const RANK_STATUS: int = 2
const RANK_MINOR: int = 1

## How long a callout stays, in beats (tenths of a second of battle).
const LIFE: float = 24.0
## A strike's damage arrives a few beats after it (Health.queue).
const STRIKE_WINDOW: int = 2
## Callouts at the "few" density: at most this many at once, one per creature.
const FEW_MAX: int = 4
const DENSITIES: PackedStringArray = ["off", "few", "all"]

## The data keys that name squads, for the squads a log line names.
const SQUAD_KEYS: PackedStringArray = ["squad", "target", "by", "foe", "a", "b"]


## The callouts and log of record `rec`: {"callouts": [{frame, squad, text,
## kind, rank}], "log": [{frame, text, squads}]}, both in frame order.
## `names` maps squad ids, move, ability and status ids to display names
## (EventText.battle_line).
static func build(rec: Dictionary, names: Dictionary) -> Dictionary:
	var items: Array = []
	for f: Array in rec.get("facts", []):
		items.append([int(f[0]), StringName(f[1]), f[2], true])
	for m: Array in rec.get("marks", []):
		items.append([int(m[0]), StringName(m[1]), m[2], false])
	# Facts and marks of one frame keep their own order (stable by frame).
	var order := range(items.size())
	order.sort_custom(func(i: int, j: int) -> bool:
		return items[i][0] < items[j][0] or (items[i][0] == items[j][0] and i < j))
	var callouts: Array = []
	var lines: Array = []
	var pace := BattleFx.pace_of(rec)
	var strikes := {}  # "attacker:target" -> [frame, strike data], hits awaiting their damage
	for i: int in order:
		var frame: int = items[i][0]
		var type: StringName = items[i][1]
		var d: Dictionary = items[i][2]
		var said := d
		match type:
			&"strike":
				if bool(d.get("hit", true)):
					strikes["%d:%d" % [int(d.get("squad", -1)), int(d.get("target", -1))]] = [frame, d]
				else:
					_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.missed"), "miss", RANK_MINOR)
			&"squad_damaged":
				var key := "%d:%d" % [int(d.get("squad", -1)), int(d.get("target", -1))]
				var s: Array = strikes.get(key, [])
				var hit: Dictionary = {}
				if not s.is_empty() and frame - int(s[0]) <= STRIKE_WINDOW * pace:
					hit = s[1]
					strikes.erase(key)
				var n := EventText.points(int(d.get("damage", 0)))
				var how := _how(hit)
				if not how.is_empty():
					said = d.duplicate()
					said["how"] = " (%s)" % how.to_lower()
				if n <= 0:
					_call(callouts, frame, int(d.get("target", -1)), Words.say("tell.blocked"), "block", RANK_MINOR)
				else:
					var text := Words.say("tell.damage.how", {"n": n, "how": how}) if not how.is_empty() else Words.say("tell.damage", {"n": n})
					_call(callouts, frame, int(d.get("target", -1)), text, "damage",
							RANK_BIG if how != "" and int(hit.get("type_pm", 1000)) >= 1000 else RANK_HIT)
			&"squad_healed":
				var n := EventText.points(int(d.get("amount", 0)))
				if n > 0:
					_call(callouts, frame, int(d.get("target", -1)), Words.say("tell.heal", {"n": n}), "heal", RANK_STATUS)
			&"shield":
				var n := EventText.points(int(d.get("amount", 0)))
				if n > 0:
					_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.shield", {"n": n}), "status", RANK_STATUS)
			&"squad_destroyed":
				_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.fainted"), "faint", RANK_FAINT)
			&"effect_applied", &"effect_ended":
				var status := _status(d, names)
				_call(callouts, frame, int(d.get("squad", -1)),
						Words.say("tell.status.on" if type == &"effect_applied" else "tell.status.off", {"status": status}), "status", RANK_STATUS)
			&"effect_immune":
				_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.immune"), "status", RANK_MINOR)
			&"ability_used":
				_call(callouts, frame, int(d.get("squad", -1)), _named(names, d, "ability"), "move", RANK_MOVE)
			&"move_used":
				_call(callouts, frame, int(d.get("squad", -1)), _named(names, d, "move"), "move", RANK_MOVE)
			&"ability_missed":
				_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.missed"), "miss", RANK_MINOR)
			&"sidestep":
				_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.dodged"), "dodge", RANK_MINOR)
			&"shot_warded":
				_call(callouts, frame, int(d.get("squad", -1)), Words.say("tell.blocked"), "block", RANK_MINOR)
		var line := MapNames.sentence(EventText.battle_line({"type": type, "data": said}, names, items[i][3]))
		if line.is_empty():
			continue
		if not lines.is_empty() and lines[-1]["frame"] == frame and lines[-1]["text"] == line:
			continue
		var squads: Array[int] = []
		for k: String in SQUAD_KEYS:
			var sid := int(d.get(k, -1))
			if d.has(k) and sid >= 0 and not squads.has(sid):
				squads.append(sid)
		lines.append({"frame": frame, "text": line, "squads": squads})
	return {"callouts": callouts, "log": lines}


## The callouts of `callouts` (build's, in frame order) showing at playback
## frame `frame`: those that started within `life` frames, the most
## important first (then the newest). Density "off" shows none, "few" at most
## one per creature and FEW_MAX in all, "all" every one.
static func shown(callouts: Array, frame: float, density: String = "few", life: float = LIFE) -> Array:
	if density == "off" or callouts.is_empty():
		return []
	var live: Array = []
	for i in range(callouts.size() - 1, -1, -1):
		var c: Dictionary = callouts[i]
		var age := frame - float(c["frame"])
		if age < 0.0:
			continue
		if age >= life:
			break
		live.append(c)
	# Newest first already; the stable sort keeps that within a rank.
	live.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["rank"]) > int(b["rank"]))
	if density != "few":
		return live
	var out: Array = []
	var seen := {}
	for c: Dictionary in live:
		if seen.has(c["squad"]):
			continue
		seen[c["squad"]] = true
		out.append(c)
		if out.size() >= FEW_MAX:
			break
	return out


## The log lines of `log` (build's) shown by playback frame `frame`: every one
## up to it, earlier turns included.
static func told(lines: Array, frame: float) -> Array:
	var end := 0
	while end < lines.size() and float(lines[end]["frame"]) <= frame:
		end += 1
	return lines.slice(0, end)


## The latest log line by frame `frame` that names squad `squad`, or "".
static func latest(lines: Array, frame: float, squad: int) -> String:
	for i in range(told(lines, frame).size() - 1, -1, -1):
		if (lines[i]["squads"] as Array).has(squad):
			return String(lines[i]["text"])
	return ""


static func _call(out: Array, frame: int, squad: int, text: String, kind: String, rank: int) -> void:
	if squad < 0 or text.is_empty():
		return  # not seen by the viewer, or nothing to say
	out.append({"frame": frame, "squad": squad, "text": text, "kind": kind, "rank": rank})


## How a strike's hit went, in a word: "Crit", "Effective", "Resisted",
## "Immune", or "" for a plain hit (or no strike).
static func _how(hit: Dictionary) -> String:
	if hit.is_empty():
		return ""
	var pm := int(hit.get("type_pm", 1000))
	if pm == 0:
		return Words.say("tell.immune")
	if bool(hit.get("crit", false)):
		return Words.say("tell.crit")
	if pm > 1000:
		return Words.say("tell.effective")
	if pm < 1000:
		return Words.say("tell.resisted")
	return ""


static func _named(names: Dictionary, d: Dictionary, key: String) -> String:
	var id := String(d.get(key, ""))
	return String(names.get(id, id.replace("_", " ").capitalize()))


static func _status(d: Dictionary, names: Dictionary) -> String:
	var id := String(d.get("bundle", ""))
	return String(names.get(id, id.replace("_", " ").capitalize()))
