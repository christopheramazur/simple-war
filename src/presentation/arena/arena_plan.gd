class_name ArenaPlan
extends RefCounted
## The Creature Arena's order vocabulary for one seat (sw-4upn.21): what the
## handler has planned for the coming turn and how that turn is played. The
## ArenaSeat owns one and hands it to whatever screen hosts the battle
## (BattleSeat.order_vocabulary), so the shared BattleScreen can end an arena
## turn without knowing arena orders.
##
## - `plan`: squad key -> ArenaMatch order ({"type", "target", "x", "y"},
##   plus "ability" {"id", "target"|"x","y"}, "maneuver" and "when" [triggers]).
##   Orders stand until changed; an ability use and a maneuver are for one turn.
## - `plan_switch`: the one switch of the turn ({"slot", "in"}, "at" where it lands).
## - `plan_fills`: forced fills (slot -> key, "at_<slot>" where it lands).
##
## What an order does is the API's (ArenaMatch.play_turn and its judgement).

var arena: ArenaMatch
var plan: Dictionary = {}
var plan_switch: Dictionary = {}
var plan_fills: Dictionary = {}
## Why the last play() refused ("" when it played).
var error: String = ""
## Placing a creature in the deploy arc (sw-l1su.68; part of the plan since
## sw-3kdx, so the seat's overlay shows the arc active): "" (not placing),
## "lead:<key>" (a first creature, before turn 1), "switch" (where the
## switch-in lands) or "fill:<slot>" (who fills a slot a faint emptied).
var placing: String = ""
## A benched creature dropped this near to one on the field (metres) takes its place.
const SWAP_M: float = 4.0


func _init(m: ArenaMatch = null) -> void:
	arena = m


## Forgets every planned order, the switch and the fills.
func reset() -> void:
	plan = {}
	plan_switch = {}
	plan_fills = {}
	error = ""
	placing = ""


## What putting own creature `key` down at battlefield point `m` (metres)
## would do now (sw-mv0m.3): {"do", "at" (where it lands), "slot", "text"}, or
## {} when it cannot be put down (fainted, or on the field once the first turn
## has begun). "do" is
## - "lead": a first creature starts there (before the first turn);
## - "fill": a benched one goes into a slot that a faint emptied;
## - "switch": a benched one relieves the own creature nearest to the point
##   (in its place when dropped on it): the turn's one switch.
func drop_at(key: String, m: Vector2) -> Dictionary:
	if arena == null or arena.run == null or arena.is_over() or not is_mine(key):
		return {}
	var c := arena.creature(key)
	if c["fainted"]:
		return {}
	var at := arena.deploy_point(key, m)
	if c["on_field"]:
		return {"do": "lead", "at": at, "slot": int(c["slot"]), "text": "%s starts here" % _who(key)} if arena.turn == 0 else {}
	var slot := -1
	for s: int in arena.forced_slots(ArenaMatch.HUMAN):
		if String(plan_fills.get(s, "")) == key:
			slot = s
			break
		if slot < 0 or (plan_fills.has("at_%d" % slot) and not plan_fills.has("at_%d" % s)):
			slot = s
	if slot >= 0:
		return {"do": "fill", "at": at, "slot": slot, "text": "%s goes in" % _who(key)}
	var out := ""
	for o: String in field_keys():
		if out.is_empty() or arena.pos(o).distance_to(m) < arena.pos(out).distance_to(m):
			out = o
	if out.is_empty():
		return {}
	if arena.pos(out).distance_to(m) < SWAP_M:
		at = arena.deploy_point(key, arena.pos(out))
	return {"do": "switch", "at": at, "slot": int(arena.creature(out)["slot"]),
		"text": "%s for %s, this turn's switch" % [_who(key), _who(out)]}


## Puts own creature `key` down at `m`: plans what drop_at says. False when it
## cannot be put down.
func put_down(key: String, m: Vector2) -> bool:
	var d := drop_at(key, m)
	match String(d.get("do", "")):
		"lead":
			return arena.set_deploy(key, d["at"])
		"fill":
			plan_fills[d["slot"]] = key
			plan_fills["at_%d" % d["slot"]] = d["at"]
			if String(plan_switch.get("in", "")) == key:
				plan_switch = {}
			return true
		"switch":
			plan_switch = {"slot": d["slot"], "in": key, "at": d["at"]}
			return true
	return false


## Sets `key`'s order (an ability use it had planned stays unless `o` names one).
func order(key: String, o: Dictionary) -> void:
	var next := o.duplicate(true)
	var now: Dictionary = plan.get(key, {})
	if not next.has("ability") and now.has("ability") and String(next.get("type", "")) != ArenaMatch.USE:
		next["ability"] = now["ability"]
	if not next.has("when") and now.has("when"):
		next["when"] = now["when"]
	plan[key] = next


## Gives order `o` to every own creature on the field; their planned ability
## uses stay.
func order_everyone(o: Dictionary) -> void:
	if arena == null:
		return
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if not c["on_field"]:
			continue
		var now: Dictionary = plan.get(c["key"], {})
		var next := o.duplicate()
		if now.has("ability"):
			next["ability"] = now["ability"]
		plan[c["key"]] = next


## The trigger in slot `i` of `key`'s plan ({} none).
func when_of(key: String, i: int) -> Dictionary:
	var w: Array = (plan.get(key, {}) as Dictionary).get("when", [])
	return w[i] if i < w.size() and w[i] is Dictionary else {}


## Sets trigger slot `i` of `key`'s plan to `row` ({} clears it). Empty slots
## stay as {} so each picker keeps its slot; the judgement drops them.
func set_when(key: String, i: int, row: Dictionary) -> void:
	var next: Dictionary = (plan.get(key, {"type": ArenaMatch.AUTO}) as Dictionary).duplicate(true)
	var w: Array = next.get("when", [])
	while w.size() <= i:
		w.append({})
	w[i] = row
	var kept := w.filter(func(t: Variant) -> bool: return t is Dictionary and not (t as Dictionary).is_empty())
	if kept.is_empty():
		next.erase("when")
	else:
		next["when"] = w
	plan[key] = next


## A trigger in words ("a foe winds up within 15 m").
static func trigger_words(id: String, n: int) -> String:
	match id:
		"foe_winds_up":
			return "a foe winds up within %d m" % n
		"shot_incoming":
			return "a shot will hit within %s s" % String.num(n / 10.0)
		"foe_lands":
			return "a foe lands"
		"ally_below_pct":
			return "an ally drops below %d%% HP" % n
		"foe_in_reach":
			return "a foe comes into reach"
		"foe_ward_down":
			return "a foe's ward goes down"
	return id.replace("_", " ")


## Plays the coming turn (ArenaMatch.play_turn) with the plan, the switch and
## the fills. On success the switch and fills are spent, one-turn parts of
## orders dropped (ability uses, maneuvers; a USE order fights freely next)
## and orders of creatures no longer on the field forgotten. False, with
## `error`, when the match refused.
func play() -> bool:
	error = ""
	if arena == null or arena.is_over():
		error = "no match to play"
		return false
	if not arena.play_turn(plan, plan_switch, plan_fills):
		error = arena.error
		return false
	plan_switch = {}
	plan_fills = {}
	for k: String in plan.keys():
		if not arena.creature(k)["on_field"]:
			plan.erase(k)
		else:
			(plan[k] as Dictionary).erase("ability")
			(plan[k] as Dictionary).erase("maneuver")
			if String((plan[k] as Dictionary).get("type", "")) == ArenaMatch.USE:
				plan[k] = {"type": ArenaMatch.AUTO}
	return true


# --- command rings, acts and keys (sw-3gop) --------------------------------------
#
# The fixed 8-slot command rings (sw-l1su.97 to .102, docs/design/arena/
# 12-controls-research.md) and the remappable keys (DefaultKeys.
# arena_commands). They only turn input into acts for whoever hosts the seat
# (CreatureArena.command, BattleScreen.creature_acted): what an order does, and
# whether an ability can reach, is the API's (ArenaMatch orders,
# ArenaMatch.use_check).
#
# Rings keep every command in one direction so a flick becomes habit
# (marking menus): N fight freely / attack / guard / move here, NE E SE the
# abilities in order (Q W E), S hold or everyone focus, SW fall back, W the
# archetype maneuver (D), NW advance. A slot with nothing for it stays
# empty, so nothing moves.
#
# The key set is its own GUIDE context, not PlanningInput's: the squad
# planner binds Q, W, E and 1-4 to other commands, so a host enables these
# in place of the planner's while the seat has this vocabulary.

## A command key went (see DefaultKeys.arena_commands); the host resolves it
## with key_act.
signal key_pressed(cmd: StringName, arg: int)

const SLOTS := 8
const SLOT_MAIN := 0
const SLOT_ABILITY: Array[int] = [1, 2, 3]
const SLOT_SOUTH := 4
const SLOT_BACK := 5
const SLOT_MANEUVER := 6
const SLOT_ADVANCE := 7

## (key) -> String: a creature's display name (the host's; default its id).
var name_of: Callable = Callable()
var _keys: GuideKeys


## The command keys (made on first use; a headless match never needs them).
func command_keys() -> GuideKeys:
	if _keys == null:
		_keys = DefaultKeys.arena_commands()
		for n in 3:
			_keys.on(StringName("arena_ability_%d" % (n + 1)), key_pressed.emit.bind(&"ability", n))
			_keys.on(StringName("arena_select_%d" % (n + 1)), key_pressed.emit.bind(&"select", n))
		for pair: Array in [[&"arena_maneuver", &"maneuver"], [&"arena_attack", &"attack"], [&"arena_move", &"move"],
				[&"arena_guard", &"guard"], [&"arena_hold", &"hold"], [&"arena_free", &"free"], [&"arena_fall_back", &"fall_back"],
				[&"arena_advance", &"advance"], [&"arena_high_ground", &"high_ground"], [&"arena_ring", &"ring"],
				[&"arena_next", &"next"], [&"arena_previous", &"previous"]]:
			_keys.on(pair[0], key_pressed.emit.bind(pair[1], 0))
	return _keys


## " [Q]": the key of `action` for a ring label ("" none).
func key_hint(action: StringName) -> String:
	var t := command_keys().text_of(action)
	return "" if t.is_empty() else " [%s]" % t


## Whether creature `key` is the human handler's.
func is_mine(key: String) -> bool:
	return arena != null and not key.is_empty() and int(arena.creature(key).get("player", 0)) == ArenaMatch.HUMAN


func _who(key: String) -> String:
	if name_of.is_valid():
		return String(name_of.call(key))
	return String(arena.creature(key).get("creature", key))


## The ring for creature `key` about `target` (a creature key; itself for
## its own ring) or battlefield point `point` (target ""): SLOTS items for
## ReactionRadial.open_ring ({"text", "glyph", "tip", "enabled", "act"}; an
## empty slot has text ""). An act is {"order": {...}} (may carry
## "maneuver"), {"ability": {...}}, {"maneuver": bool}, {"everyone": {...}}
## or {"aim": {...}} (waits for a click: CreatureArena.aim_at).
func ring(key: String, target: String, point: Variant = null) -> Array:
	var m := arena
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
				out[SLOT_ABILITY[i]] = _ability_item(key, info, {"id": info["id"], "target": ""}, String(info["name"]) + hint)
			else:
				var it := _ability_item(key, info, {}, "%s…%s" % [info["name"], hint])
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
				out[SLOT_ABILITY[i]] = _ability_item(key, info, {"id": info["id"], "x": x, "y": y, "approach": true},
					"%s here%s" % [info["name"], key_hint(StringName("arena_ability_%d" % (i + 1)))])
		if not man.is_empty() and man["moves"]:
			out[SLOT_MANEUVER] = _maneuver_item(man, "%s here" % man["name"], {"order": {"type": ArenaMatch.MOVE, "x": x, "y": y}, "maneuver": true})
		return out
	var who := _who(target)
	var foe := not is_mine(target)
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
			out[SLOT_ABILITY[i]] = _ability_item(key, info, {"id": info["id"], "target": target, "approach": true},
				"%s → %s%s" % [info["name"], who, key_hint(StringName("arena_ability_%d" % (i + 1)))])
	if not man.is_empty() and man["moves"]:
		var o := {"type": ArenaMatch.ATTACK, "target": target} if foe else {"type": ArenaMatch.GUARD, "target": target}
		out[SLOT_MANEUVER] = _maneuver_item(man, "%s %s %s" % [man["name"], "at" if foe else "to", who], {"order": o, "maneuver": true})
	return out


## The ring's title: the creature's name, "→ target" or "→ here".
func ring_title(key: String, target: String) -> String:
	var me := _who(key)
	if target == key:
		return me
	return "%s → %s" % [me, _who(target)] if not target.is_empty() else "%s → here" % me


## A ring item for ability `info` used as `use` ({} for one still to be
## aimed): its cost, and whether it reaches (ArenaMatch.use_check), in the
## label; disabled, with why, when it cannot go.
func _ability_item(key: String, info: Dictionary, use: Dictionary, text: String) -> Dictionary:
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
	var chk := arena.moves().use_check(key, use)
	if not bool(chk["ok"]):
		return {"refused": String(chk["text"]), "check": chk}
	if String(chk["status"]) == OrderReach.APPROACH:
		return {"order": {"type": ArenaMatch.USE, "ability": use.duplicate()}, "check": chk}
	return {"ability": use.duplicate(), "check": chk}


## The ability use for `id` aimed by a click on creature `hit` ("" the
## ground) at battlefield point `at`, or {} when that is no target for it.
func aimed_use(key: String, id: String, hit: String, at: Vector2) -> Dictionary:
	var info: Dictionary = arena.moves().ability(key, id)
	if info.is_empty():
		return {}
	var mine := is_mine(hit)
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


## The order a right-drag from own creature `from` gives when released on
## `hit` ("" the ground) at battlefield point `at`: attack a foe, guard an
## ally, move to the ground; {} back on itself (its ring opens instead).
func drag_act(from: String, hit: String, at: Vector2) -> Dictionary:
	if hit == from:
		return {}
	if hit.is_empty():
		return {"order": {"type": ArenaMatch.MOVE, "x": roundi(at.x), "y": roundi(at.y)}}
	if is_mine(hit):
		return {"order": {"type": ArenaMatch.GUARD, "target": hit}}
	return {"order": {"type": ArenaMatch.ATTACK, "target": hit}}


## The creatures of the human side on the field, in slot order.
func field_keys() -> PackedStringArray:
	var out := PackedStringArray()
	if arena == null:
		return out
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"]:
			out.append(String(c["key"]))
	return out


## What key command `cmd` (arg: ability or slot index) means with creature
## `picked` selected ("" or not on the field: the first on the field acts),
## the pointer over creature `hit` ("" the ground) at battlefield point `at`
## when `hovering`. Commands that need a target act on the one under the
## pointer when it is valid (quick cast), else arm the next click. One of:
## {} nothing; {"pick": key} select it; or, for creature "key" (the host
## selects it first when it is not `picked`), {"ring": true} open its own
## ring, {"note": text} refused with why, {"act": act} carry out (as a ring
## item's act).
func key_act(cmd: StringName, arg: int, picked: String, hit: String, at: Vector2, hovering: bool) -> Dictionary:
	var field := field_keys()
	if field.is_empty():
		return {}
	match cmd:
		&"select":
			return {"pick": field[arg]} if arg < field.size() else {}
		&"next", &"previous":
			var i := field.find(picked)
			i = (i + (1 if cmd == &"next" else -1) + field.size()) % field.size() if i >= 0 else 0
			return {"pick": field[i]}
	var key := picked if field.has(picked) else field[0]
	var who := _who(key)
	if not hovering:
		hit = ""
	var mine := is_mine(hit)
	match cmd:
		&"hold", &"free", &"fall_back", &"advance", &"high_ground":
			var t: String = {&"hold": ArenaMatch.HOLD, &"free": ArenaMatch.AUTO, &"fall_back": ArenaMatch.FALL_BACK,
				&"advance": ArenaMatch.ADVANCE, &"high_ground": ArenaMatch.HIGH_GROUND}[cmd]
			return {"key": key, "act": {"order": {"type": t}}}
		&"ring":
			return {"key": key, "ring": true}
		&"attack":
			if not hit.is_empty() and not mine:
				return {"key": key, "act": {"order": {"type": ArenaMatch.ATTACK, "target": hit}}}
			return {"key": key, "act": {"aim": {"kind": "attack"}}}
		&"guard":
			if mine and hit != key:
				return {"key": key, "act": {"order": {"type": ArenaMatch.GUARD, "target": hit}}}
			return {"key": key, "act": {"aim": {"kind": "guard"}}}
		&"move":
			if hovering and hit.is_empty():
				return {"key": key, "act": {"order": {"type": ArenaMatch.MOVE, "x": roundi(at.x), "y": roundi(at.y)}}}
			return {"key": key, "act": {"aim": {"kind": "move"}}}
		&"maneuver":
			var man: Dictionary = arena.moves().maneuver(key)
			if man.is_empty():
				return {"key": key, "note": "%s has no maneuver." % who}
			if not man["ready"]:
				return {"key": key, "note": "%s: %s not now (%s)." % [who, man["name"], man["why"]]}
			if not man["moves"]:
				return {"key": key, "act": {"maneuver": true}}
			if hovering and hit != key:
				return {"key": key, "act": maneuver_act(mine, hit, at)}
			return {"key": key, "act": {"aim": {"kind": "maneuver"}}}
		&"ability":
			var list: Array = arena.moves().abilities(key)
			if arg >= list.size():
				return {"key": key, "note": "%s has no ability %d." % [who, arg + 1]}
			var info: Dictionary = list[arg]
			if not info["ready"]:
				return {"key": key, "note": "%s: %s not now (%s)." % [who, info["name"], info["why"]]}
			if String(info["aim"]) == "self":
				return {"key": key, "act": {"ability": {"id": info["id"], "target": ""}}}
			var use := aimed_use(key, String(info["id"]), hit, at) if hovering and hit != key else {}
			if use.is_empty():
				return {"key": key, "act": {"aim": {"kind": "ability", "id": info["id"], "aim": info["aim"], "point": info.get("point", false)}}}
			var act := ability_act(key, use)
			if act.has("refused"):
				return {"key": key, "note": "%s: %s %s." % [who, info["name"], act["refused"]]}
			act.erase("check")
			return {"key": key, "act": act}
	return {}
