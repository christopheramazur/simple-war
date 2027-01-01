class_name EventMarks
extends RefCounted
## Battle events drawn where they happen while a turn plays back, for every
## battle (sw-l1su.108, .113, .114, .116): BattleFx.marks_at gives the marks
## (BattleOngoing.MARK_TYPES, fogged like squads by BattleProjection.entry).
##
## - sidestep: a hop from where the squad was, "sidestep";
## - shots_met: a spark where two shots met (no words: in a long exchange they
##   would jump from one meeting to the next);
## - shot_warded / shot_reflected: a ward ring where the shot stopped;
## - ward_broken: a broken ring on the holder; shot_pierced: "pierced";
## - ability_landed / ability_missed: the ability's name where it came down;
## - pushed: an arrow with the metres; push_held: "holds" and why;
## - melee_contact: a red flash between the two;
## - trigger / trigger_failed: "!" and what the squad did, or why not;
## - entry: "enters"; target_lost: "target lost"; squad_blocked: "blocked".
## Every mark carries a word, so colour is never the only cue.

const WARD := Color("8fd6ff")
const SPARK := Color("fff2a8")
const MELEE := Color("e5534b")
const TELL := Color("ffd25a")
const FS := 11


## Draws `marks` (BattleFx.marks_at) in view pixels: `origin` + metres x `k`.
## `pos_of` gives a drawn squad's centre (m) or null; `names` ability ID ->
## display name; `say` puts a text beside a point (ContextView.note).
static func draw(ci: CanvasItem, say: Callable, origin: Vector2, k: float, marks: Array, pos_of: Callable, names: Dictionary) -> void:
	for m: Dictionary in marks:
		var d: Dictionary = m["data"]
		var a := 1.0 - float(m["age"])
		var at: Variant = m["pos"]
		var text := ""
		var col := Color.WHITE
		var here := Vector2.ZERO
		match StringName(m["type"]):
			&"sidestep":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				var from := origin + ((at as Vector2) - fixed(d, "dx", "dy")) * k
				var mid := (from + here) * 0.5 + Vector2(0, -10)
				ci.draw_polyline(PackedVector2Array([from, mid, here]), Color(TELL, a), 2.0)
				text = Words.say("battle.event.sidestep")
				col = TELL
			&"shots_met":
				here = origin + fixed(d, "x", "y") * k
				var r := 4.0 + 8.0 * float(m["age"])
				for i in 4:
					var dir := Vector2.from_angle(TAU * i / 4.0 + PI / 4.0)
					ci.draw_line(here + dir * 2.0, here + dir * r, Color(SPARK, a), 2.0)
			&"shot_warded", &"shot_reflected":
				here = origin + fixed(d, "x", "y") * k
				ci.draw_arc(here, 9.0, 0.0, TAU, 24, Color(WARD, a), 2.5)
				text = Words.say("battle.event.reflected" if StringName(m["type"]) == &"shot_reflected" else "battle.event.warded")
				col = WARD
			&"ward_broken":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				OngoingMarks.dashed_ring(ci, here, 16.0, Color(WARD, a), 2.0)
				text = Words.say("battle.event.ward_broken")
				col = WARD
			&"shot_pierced":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = Words.say("battle.event.pierced")
				col = MELEE.lightened(0.2)
			&"ability_landed", &"ability_missed":
				here = origin + fixed(d, "x", "y") * k
				var nm := String(names.get(String(d.get("ability", "")), String(d.get("ability", ""))))
				if StringName(m["type"]) == &"ability_missed":
					text = Words.say("battle.event.missed", {"name": nm})
					col = Color(0.78, 0.8, 0.84)
				else:
					text = Words.say("battle.event.lands_hit" if int(d.get("hit", 0)) > 0 else "battle.event.lands", {"name": nm, "n": int(d.get("hit", 0))})
					col = Color("fa8c4c")
			&"pushed":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				var dm := fixed(d, "dx", "dy")
				var from := here - dm * k
				ci.draw_line(from, here, Color(MELEE, a), 2.0)
				var dir := (here - from).normalized()
				if dir != Vector2.ZERO:
					ci.draw_line(here, here - dir * 7.0 + dir.orthogonal() * 4.0, Color(MELEE, a), 2.0)
					ci.draw_line(here, here - dir * 7.0 - dir.orthogonal() * 4.0, Color(MELEE, a), 2.0)
				text = Words.say("battle.event.pushed", {"m": "%.1f" % dm.length()})
				col = MELEE.lightened(0.2)
			&"push_held":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = Words.say("battle.event.holds." + String(d.get("reason", "")))
				col = MELEE.lightened(0.3)
			&"melee_contact":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				var foe: Variant = pos_of.call(int(d.get("foe", -1)))
				if foe is Vector2:
					ci.draw_line(here, origin + (foe as Vector2) * k, Color(MELEE, a), 4.0)
				text = Words.say("battle.event.contact")
				col = MELEE.lightened(0.2)
			&"trigger":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = "! %s: %s" % [String(d.get("if", "")).replace("_", " "), String(d.get("then", "")).replace("_", " ")]
				col = TELL
			&"trigger_failed":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = Words.say("battle.event.trigger_failed", {"why": String(d.get("reason", "")).replace("_", " ")})
				col = Color(0.78, 0.8, 0.84)
			&"entry":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = Words.say("battle.event.enters")
				col = Color("74d18a")
			&"squad_blocked":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = Words.say("battle.event.squad_blocked")
				col = MapMarks.color("blocked.sign").lightened(0.3)
			&"target_lost":
				if not at is Vector2:
					continue
				here = origin + (at as Vector2) * k
				text = Words.say("battle.event.target_lost")
				col = Color(0.78, 0.8, 0.84)
			_:
				continue
		say.call(here, text, Color(col, a), FS, {"gap": 10.0, "key": "event:%s:%d:%s" % [m["type"], int(d.get("squad", d.get("a", -1))), text]})


## Event data keys `kx`, `ky` (fixed point) as metres.
static func fixed(d: Dictionary, kx: String, ky: String) -> Vector2:
	return Vector2(float(d.get(kx, 0)), float(d.get(ky, 0))) / float(Fixed.ONE)
