class_name ArenaControls
extends Node
## The Creature Arena's command controls (sw-l1su.97 to .102, docs/design/
## arena/12-controls-research.md): the fixed 8-slot command rings, the
## remappable keys (DefaultKeys.arena_commands) and the right-drag gesture.
## It only turns input into the screen's commands (ArenaBattle.command):
## what an order does, and whether an ability can reach, is the API's
## (ArenaMatch orders, ArenaMatch.use_check).
##
## Rings keep every command in one direction so a flick becomes habit
## (marking menus): N fight freely / attack / guard / move here, NE E SE the
## abilities in order (Q W E), S hold or everyone focus, SW fall back, W the
## archetype maneuver (D), NW advance. A slot with nothing for it stays
## empty, so nothing moves.

const SLOTS := 8
const SLOT_MAIN := 0
const SLOT_ABILITY: Array[int] = [1, 2, 3]
const SLOT_SOUTH := 4
const SLOT_BACK := 5
const SLOT_MANEUVER := 6
const SLOT_ADVANCE := 7

## The screen this commands (set by ArenaBattle before it enters the tree).
var screen: ArenaBattle
var keys: GuideKeys
## Where the pointer last was over the battlefield (view coordinates), for
## quick cast; null when it is not over the battlefield.
var hover: Variant = null


func _init() -> void:
	keys = DefaultKeys.arena_commands()
	for n in 3:
		keys.on(StringName("arena_ability_%d" % (n + 1)), key_command.bind(&"ability", n))
		keys.on(StringName("arena_select_%d" % (n + 1)), key_command.bind(&"select", n))
	for pair: Array in [[&"arena_maneuver", &"maneuver"], [&"arena_attack", &"attack"], [&"arena_move", &"move"],
			[&"arena_guard", &"guard"], [&"arena_hold", &"hold"], [&"arena_free", &"free"], [&"arena_fall_back", &"fall_back"],
			[&"arena_advance", &"advance"], [&"arena_high_ground", &"high_ground"], [&"arena_ring", &"ring"],
			[&"arena_next", &"next"], [&"arena_previous", &"previous"]]:
		keys.on(pair[0], key_command.bind(pair[1], 0))


func _enter_tree() -> void:
	keys.enable(self)


func _exit_tree() -> void:
	keys.disable(self)


## " [Q]": the key of `action` for a ring label ("" none).
func key_hint(action: StringName) -> String:
	var t := keys.text_of(action)
	return "" if t.is_empty() else " [%s]" % t


# --- rings ---------------------------------------------------------------------

## The ring for creature `key` about `target` (a creature key; itself for
## its own ring) or battlefield point `point` (target ""): SLOTS items for
## ReactionRadial.open_ring ({"text", "glyph", "tip", "enabled", "act"}; an empty slot has
## text ""). An act is {"order": {...}} (may carry "maneuver"), {"ability":
## {...}}, {"maneuver": bool}, {"everyone": {...}} or {"aim": {...}} (waits
## for a click: ArenaBattle.aim_at).
func ring(key: String, target: String, point: Variant = null) -> Array:
	var m: ArenaMatch = screen.arena
	var out := []
	for i in SLOTS:
		out.append({"text": "", "enabled": false, "act": {}})
	if m == null or (target.is_empty() and point == null):
		return []
	var abilities := m.moves().abilities(key)
	var man := m.moves().maneuver(key)
	if target == key:
		out[SLOT_MAIN] = {"text": "Fight freely" + key_hint(&"arena_free"), "glyph": "✦",
			"tip": "Its own judgement: it picks its foe, its abilities and its maneuver", "act": {"order": {"type": ArenaMatch.AUTO}}}
		for i in mini(abilities.size(), 3):
			var info: Dictionary = abilities[i]
			var hint := key_hint(StringName("arena_ability_%d" % (i + 1)))
			if String(info["aim"]) == "self":
				out[SLOT_ABILITY[i]] = _ability_item(m, key, info, {"id": info["id"], "target": ""}, String(info["name"]) + hint)
			else:
				var it := _ability_item(m, key, info, {}, "%s…%s" % [info["name"], hint])
				it["enabled"] = bool(info["ready"])
				it["tip"] = "%s\nThen click its target: it closes in first when it can this turn." % info["text"] if info["ready"] else "Not now: %s" % info["why"]
				it["act"] = {"aim": {"kind": "ability", "id": info["id"], "aim": info["aim"], "point": info.get("point", false)}}
				out[SLOT_ABILITY[i]] = it
		out[SLOT_SOUTH] = {"text": "Hold" + key_hint(&"arena_hold"), "glyph": "■", "tip": "Stand where it is and fight what comes in reach",
			"act": {"order": {"type": ArenaMatch.HOLD}}}
		out[SLOT_BACK] = {"text": "Fall back" + key_hint(&"arena_fall_back"), "glyph": "▼", "tip": "Retreat from the nearest foe it sees",
			"act": {"order": {"type": ArenaMatch.FALL_BACK}}}
		out[SLOT_ADVANCE] = {"text": "Advance" + key_hint(&"arena_advance"), "glyph": "▲", "tip": "Attack-move on the nearest foe",
			"act": {"order": {"type": ArenaMatch.ADVANCE}}}
		if not man.is_empty():
			var it := _maneuver_item(man, "%s%s" % [man["name"], "…" if man["moves"] else ""], {"maneuver": true})
			if man["moves"] and man["ready"]:
				it["act"] = {"aim": {"kind": "maneuver"}}
				it["tip"] = "%s\nThen click the ground to move there, a foe to attack it, an ally to guard it." % man["text"]
			out[SLOT_MANEUVER] = it
		return out
	if target.is_empty():
		var at: Vector2 = point
		var x := roundi(at.x)
		var y := roundi(at.y)
		out[SLOT_MAIN] = {"text": "Move here" + key_hint(&"arena_move"), "glyph": "➜", "tip": "Walk to this point and stand there",
			"act": {"order": {"type": ArenaMatch.MOVE, "x": x, "y": y}}}
		for i in mini(abilities.size(), 3):
			var info: Dictionary = abilities[i]
			if bool(info.get("point", false)) and String(info["aim"]) != "self":
				out[SLOT_ABILITY[i]] = _ability_item(m, key, info, {"id": info["id"], "x": x, "y": y, "approach": true},
					"%s here%s" % [info["name"], key_hint(StringName("arena_ability_%d" % (i + 1)))])
		if not man.is_empty() and man["moves"]:
			out[SLOT_MANEUVER] = _maneuver_item(man, "%s here" % man["name"], {"order": {"type": ArenaMatch.MOVE, "x": x, "y": y}, "maneuver": true})
		return out
	var who: String = screen._name(m.creature(target)["creature"])
	var foe: bool = not screen._is_mine(target)
	if foe:
		out[SLOT_MAIN] = {"text": "Attack %s%s" % [who, key_hint(&"arena_attack")], "glyph": "⚔", "tip": "Go for %s and fight it" % who,
			"act": {"order": {"type": ArenaMatch.ATTACK, "target": target}}}
		out[SLOT_SOUTH] = {"text": "Everyone: focus %s" % who, "glyph": "⌖", "tip": "Every creature on the field attacks %s" % who,
			"act": {"everyone": {"type": ArenaMatch.ATTACK, "target": target}}}
	else:
		out[SLOT_MAIN] = {"text": "Guard %s%s" % [who, key_hint(&"arena_guard")], "glyph": "⛨", "tip": "Stand by %s and fight what comes" % who,
			"act": {"order": {"type": ArenaMatch.GUARD, "target": target}}}
	for i in mini(abilities.size(), 3):
		var info: Dictionary = abilities[i]
		var aim := String(info["aim"])
		if (foe and aim in ["foe", "ground"]) or (not foe and aim == "ally"):
			out[SLOT_ABILITY[i]] = _ability_item(m, key, info, {"id": info["id"], "target": target, "approach": true},
				"%s → %s%s" % [info["name"], who, key_hint(StringName("arena_ability_%d" % (i + 1)))])
	if not man.is_empty() and man["moves"]:
		var o := {"type": ArenaMatch.ATTACK, "target": target} if foe else {"type": ArenaMatch.GUARD, "target": target}
		out[SLOT_MANEUVER] = _maneuver_item(man, "%s %s %s" % [man["name"], "at" if foe else "to", who], {"order": o, "maneuver": true})
	return out


## A ring item for ability `info` used as `use` ({} for one still to be
## aimed): its cost, and whether it reaches (ArenaMatch.use_check), in the
## label; disabled, with why, when it cannot go.
func _ability_item(m: ArenaMatch, key: String, info: Dictionary, use: Dictionary, text: String) -> Dictionary:
	var cost := String(info["cost_short"])
	var label := "%s (%s)" % [text, cost] if not cost.is_empty() else text
	if use.is_empty():
		return {"text": label, "glyph": "✺", "tip": String(info["text"]), "enabled": bool(info["ready"]), "act": {}}
	var act := ability_act(key, use)
	var chk: Dictionary = act.get("check", {})
	var ok := not act.has("refused")
	if String(info["aim"]) != "self" and not chk.is_empty():
		label += " · " + String(chk["text"])
	act.erase("check")
	return {"text": label, "glyph": "✺", "enabled": ok, "act": act if ok else {},
		"tip": ("%s\n%s" % [info["text"], _check_tip(chk)]) if ok else "Not now: %s" % String(act.get("refused", info["why"]))}


func _maneuver_item(man: Dictionary, text: String, act: Dictionary) -> Dictionary:
	var ready := bool(man["ready"])
	var cost := String(man["cost_short"])
	return {"text": "%s%s%s" % [text, " (%s)" % cost if not cost.is_empty() else "", key_hint(&"arena_maneuver")], "glyph": "↯",
		"tip": String(man["text"]) if ready else "Not now: %s" % String(man["why"]), "enabled": ready, "act": act if ready else {}}


static func _check_tip(chk: Dictionary) -> String:
	match String(chk.get("status", "")):
		OrderReach.APPROACH:
			return "Out of range now (%d m of %d): it closes %d m first, then uses it." % [roundi(float(chk["dist_m"])),
				roundi(float(chk["range_m"])), ceili(float(chk["gap_m"]))]
		OrderReach.READY:
			return "In range now." if float(chk.get("range_m", -1.0)) >= 0.0 else ""
	return ""


## The act for creature `key` using ability use `use` (approach on): the use
## alone when it can go from where the creature stands, the USE order (close
## in first) when it must approach, else {"refused": why}. "check" carries
## the use_check.
func ability_act(key: String, use: Dictionary) -> Dictionary:
	var m: ArenaMatch = screen.arena
	var chk := m.moves().use_check(key, use)
	if not bool(chk["ok"]):
		return {"refused": String(chk["text"]), "check": chk}
	if String(chk["status"]) == OrderReach.APPROACH:
		return {"order": {"type": ArenaMatch.USE, "ability": use.duplicate()}, "check": chk}
	return {"ability": use.duplicate(), "check": chk}


## The ability use for `id` aimed by a click on creature `hit` ("" the
## ground) at battlefield point `at`, or {} when that is no target for it.
func aimed_use(key: String, id: String, hit: String, at: Vector2) -> Dictionary:
	var info: Dictionary = screen.arena.moves().ability(key, id)
	if info.is_empty():
		return {}
	var mine: bool = screen._is_mine(hit)
	var x := roundi(at.x)
	var y := roundi(at.y)
	match String(info["aim"]):
		"self":
			return {"id": id, "target": ""}
		"ally":
			return {"id": id, "target": hit, "approach": true} if mine else {}
		"ground":
			if not hit.is_empty() and not mine:
				return {"id": id, "target": hit, "approach": true}
			return {"id": id, "x": x, "y": y, "approach": true}
	if not hit.is_empty() and not mine:
		return {"id": id, "target": hit, "approach": true}
	if hit.is_empty() and info.get("point", false):
		return {"id": id, "x": x, "y": y, "approach": true}
	return {}


## The maneuver order for a click on `hit` ("" the ground) at `at`: a moving
## maneuver dashes or charges into an attack, a guard or a move.
static func maneuver_act(mine: bool, hit: String, at: Vector2) -> Dictionary:
	if hit.is_empty():
		return {"order": {"type": ArenaMatch.MOVE, "x": roundi(at.x), "y": roundi(at.y)}, "maneuver": true}
	if mine:
		return {"order": {"type": ArenaMatch.GUARD, "target": hit}, "maneuver": true}
	return {"order": {"type": ArenaMatch.ATTACK, "target": hit}, "maneuver": true}


# --- keys ----------------------------------------------------------------------

## The creatures of the human side on the field, in slot order.
func field_keys() -> PackedStringArray:
	var out := PackedStringArray()
	if screen.arena == null:
		return out
	for c: Dictionary in screen.arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"]:
			out.append(String(c["key"]))
	return out


## A key command (see DefaultKeys.arena_commands) for the selected creature,
## the first on the field when none is. Commands that need a target act on
## the one under the pointer when it is valid (quick cast), else arm the
## next click.
func key_command(cmd: StringName, arg: int) -> void:
	if screen == null or not screen.can_command():
		return
	var field := field_keys()
	if field.is_empty():
		return
	match cmd:
		&"select":
			if arg < field.size():
				screen.pick(field[arg])
			return
		&"next", &"previous":
			var i := field.find(screen.picked)
			i = (i + (1 if cmd == &"next" else -1) + field.size()) % field.size() if i >= 0 else 0
			screen.pick(field[i])
			return
	if screen.picked.is_empty() or not field.has(screen.picked):
		screen.pick(field[0])
	var key: String = screen.picked
	var who: String = screen._name(screen.arena.creature(key)["creature"])
	var hit := ""
	var at := Vector2(-1, -1)
	if hover is Vector2:
		hit = screen.creature_at(hover)
		at = screen._view.to_battle(hover)
	var mine: bool = screen._is_mine(hit)
	match cmd:
		&"hold", &"free", &"fall_back", &"advance", &"high_ground":
			var t: String = {&"hold": ArenaMatch.HOLD, &"free": ArenaMatch.AUTO, &"fall_back": ArenaMatch.FALL_BACK,
				&"advance": ArenaMatch.ADVANCE, &"high_ground": ArenaMatch.HIGH_GROUND}[cmd]
			screen.command(key, {"order": {"type": t}})
		&"ring":
			screen.open_radial(key, key, null, screen._view.to_view(screen.arena.pos(key)), "click")
		&"attack":
			if not hit.is_empty() and not mine:
				screen.command(key, {"order": {"type": ArenaMatch.ATTACK, "target": hit}})
			else:
				screen.command(key, {"aim": {"kind": "attack"}})
		&"guard":
			if mine and hit != key:
				screen.command(key, {"order": {"type": ArenaMatch.GUARD, "target": hit}})
			else:
				screen.command(key, {"aim": {"kind": "guard"}})
		&"move":
			if hover is Vector2 and hit.is_empty():
				screen.command(key, {"order": {"type": ArenaMatch.MOVE, "x": roundi(at.x), "y": roundi(at.y)}})
			else:
				screen.command(key, {"aim": {"kind": "move"}})
		&"maneuver":
			var man: Dictionary = screen.arena.moves().maneuver(key)
			if man.is_empty():
				screen._notes.text = "%s has no maneuver." % who
			elif not man["ready"]:
				screen._notes.text = "%s: %s not now (%s)." % [who, man["name"], man["why"]]
			elif not man["moves"]:
				screen.command(key, {"maneuver": true})
			elif hover is Vector2 and hit != key:
				screen.command(key, maneuver_act(mine, hit, at))
			else:
				screen.command(key, {"aim": {"kind": "maneuver"}})
		&"ability":
			var list: Array = screen.arena.moves().abilities(key)
			if arg >= list.size():
				screen._notes.text = "%s has no ability %d." % [who, arg + 1]
				return
			var info: Dictionary = list[arg]
			if not info["ready"]:
				screen._notes.text = "%s: %s not now (%s)." % [who, info["name"], info["why"]]
				return
			if String(info["aim"]) == "self":
				screen.command(key, {"ability": {"id": info["id"], "target": ""}})
				return
			var use := aimed_use(key, String(info["id"]), hit, at) if hover is Vector2 and hit != key else {}
			if not use.is_empty():
				var act := ability_act(key, use)
				if act.has("refused"):
					screen._notes.text = "%s: %s %s." % [who, info["name"], act["refused"]]
					return
				act.erase("check")
				screen.command(key, act)
			else:
				screen.command(key, {"aim": {"kind": "ability", "id": info["id"], "aim": info["aim"], "point": info.get("point", false)}})


# --- right-drag ----------------------------------------------------------------

## The order a right-drag from own creature `from` gives when released on
## `hit` ("" the ground) at battlefield point `at`: attack a foe, guard an
## ally, move to the ground; {} back on itself (its ring opens instead).
func drag_act(from: String, hit: String, at: Vector2) -> Dictionary:
	if hit == from:
		return {}
	if hit.is_empty():
		return {"order": {"type": ArenaMatch.MOVE, "x": roundi(at.x), "y": roundi(at.y)}}
	if screen._is_mine(hit):
		return {"order": {"type": ArenaMatch.GUARD, "target": hit}}
	return {"order": {"type": ArenaMatch.ATTACK, "target": hit}}
