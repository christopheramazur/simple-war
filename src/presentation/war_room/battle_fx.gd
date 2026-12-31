class_name BattleFx
extends RefCounted
## What a played-back battle turn looks like at a moment (sw-aba): shots as
## projectiles, recoil, hit flashes, deaths and floating numbers, all as pure
## functions of the playback frame (a float: ContextView's _play_t times the
## frame count). Built once per OverworldSession.playback entry.
##
## Timing keeps the picture honest: frame i shows the state after the i-th
## tick, so a hit recorded at frame i lowers HP there. Its projectile is
## launched earlier so it lands exactly at frame i, when the flash, the
## number and the HP drop all show. A miss passes the target at frame i and
## flies on behind it, fading; "miss" floats over the shooter then.
##
## That flight is drawn, not simulated: where shots are hit rolls, the battle
## fires and hits in one tick. A record with "exact_shots" (the workshop's)
## shows just that instead: a tracer from shooter to victim on the tick itself.

## Projectile speed, metres per tick, and its flight-time bounds (ticks).
const SPEED: float = 3.0
const MIN_FLIGHT: float = 4.0
const MAX_FLIGHT: float = 12.0
## A burst's later rounds leave this many beats after the first.
const BURST_GAP: float = 0.6
## A miss flies on this much of its range past the target, this far aside (m).
const MISS_PAST: float = 0.7
const MISS_ASIDE: float = 1.4
const RECOIL_BEATS: float = 4.0
const RECOIL_ANGLE: float = 0.3
const FLASH_BEATS: float = 4.0
const DEATH_BEATS: float = 8.0
const FLOAT_BEATS: float = 16.0
const MISS_FLOAT_BEATS: float = 10.0
## Simulated projectiles (sw-l1su.67): an area burst rings out this long, a
## strike (an instant hit: a bite, a maul) shows this long, an ability use
## this long; a lob rises this share of its distance (m, clamped).
const BURST_BEATS: float = 8.0
const STRIKE_BEATS: float = 5.0
const USE_BEATS: float = 10.0
## A tracer (a shot that crossed its whole path in one tick) fades this long.
## An instant hit from nearer than this (m) is a blow, and leaves none.
const TRACER_BEATS: float = 3.0
const TRACER_MIN: float = 4.5

## Shots and hits are drawn as the battle resolved them (see above): damage
## then stands beside the unit hit, where no neighbour can be taken for it.
var exact_shots: bool = false
const LOB_RISE: float = 0.3
const LOB_RISE_MIN: float = 2.0
const LOB_RISE_MAX: float = 10.0

## Playback frames in a beat (a tenth of a second of battle): the constants
## above are in beats, so effects last as long at every tick rate.
var pace: float = 1.0
## Per frame: unit ID -> [point (metres), template ID, player].
var _units: Array = []
## [{"launch", "land", "end" (frames), "from", "to", "past" (metres),
## "shooter", "victim", "hit", "covered", "player"}]. "covered": the victim
## was already doomed (queued damage >= HP) when the shot was fired (sim's
## shot trace, sw-pd2l.11); a 4-element volley row reads as not covered.
var shots: Array = []
## [{"at" (frame), "unit", "damage" (fixed), "stack"}]
var hits: Array = []
## [{"at", "unit", "stack"}]: misses, floated over the shooter.
var misses: Array = []
## [{"at", "unit", "pos", "tmpl", "player"}]: units a hit killed.
var deaths: Array = []
## Ability uses (sw-l1su.67): [{"at" (frame), "squad", "ability", "target",
## "point" (metres) or null, "radius", "affects"}].
var uses: Array = []
## Per frame: squad ID -> [centre (metres), player].
var _squads: Array = []
## Squads landing on and recalled from the field (sw-l1su.38): [{"at"
## (frame), "squad", "pos" (m), "player"}].
var arrivals: Array = []
## Event marks (sw-l1su.108, .113, .114, .116; BattleOngoing.MARK_TYPES):
## [{"at" (frame), "type", "data"}].
var marks: Array = []
const MARK_BEATS: float = 14.0
var departures: Array = []
const COMING_BEATS: float = 12.0


## Ticks in a beat of playback record `rec` (its rules' rate; 1 without rules).
static func pace_of(rec: Dictionary) -> float:
	var r: Variant = rec.get("rules")
	return float((r as BattleRules).beat_ticks) if r is BattleRules else 1.0


static func from_playback(rec: Dictionary) -> BattleFx:
	var fx := BattleFx.new()
	fx.pace = pace_of(rec)
	for frame: Dictionary in rec.get("frames", []):
		var m := {}
		for sid: int in frame:
			var d: Dictionary = frame[sid]
			var tmpls: Array = d.get("tmpls", [])
			var bodies: Array = d.get("body", [])
			for j in (d["ids"] as Array).size():
				# [point, template, player, body size (m)]: a death keeps the unit's own size (sw-iqz6.9).
				m[d["ids"][j]] = [d["units"][j], tmpls[j] if j < tmpls.size() else "", d["player"], float(bodies[j]) if j < bodies.size() else 0.0]
		fx._units.append(m)
		var sm := {}
		for sid: int in frame:
			var pts: Array = frame[sid]["units"]
			if pts.is_empty():
				continue
			var c := Vector2.ZERO
			for p: Vector2 in pts:
				c += p
			sm[sid] = [c / pts.size(), frame[sid]["player"]]
		fx._squads.append(sm)
	var flights: Array = rec.get("flights", [])
	# Simulated projectiles replace the drawn-backwards volleys (sw-l1su.67).
	fx._build([] if not flights.is_empty() else rec.get("volleys", []), rec.get("hits", []), rec.get("exact_shots", false))
	fx._build_flights(flights)
	for u: Array in rec.get("abilities", []):
		fx.uses.append({"at": float(u[0]), "squad": u[1], "ability": u[2], "target": u[3], "point": u[4],
			"radius": u[5], "affects": u[6], "flying": u[7] if u.size() > 7 else false})
	for m: Array in rec.get("marks", []):
		fx.marks.append({"at": float(m[0]), "type": StringName(m[1]), "data": m[2]})
	fx._build_comings(rec.get("frames", []), bool(rec.get("all_seeing", false)))
	return fx


## Squads that come onto the field and leave it alive in the turn
## (sw-l1su.38): a switch-in landing, a recall. Only where it cannot be fog
## (a squad walking into or out of sight): the viewer's own squads (their
## frames carry "holds") or an all-seeing record. A squad whose units a hit
## killed is a death, not a recall.
func _build_comings(frames: Array, all_seeing: bool) -> void:
	var killed := {}
	for d: Dictionary in deaths:
		killed[d["unit"]] = true
	for i in range(1, frames.size()):
		var a: Dictionary = frames[i - 1]
		var b: Dictionary = frames[i]
		for sid: int in b:
			if not a.has(sid) and (all_seeing or (b[sid] as Dictionary).has("holds")):
				var p: Variant = squad_point(sid, i)
				if p != null:
					arrivals.append({"at": float(i), "squad": sid, "pos": p, "player": int(b[sid]["player"])})
		for sid: int in a:
			if b.has(sid) or not (all_seeing or (a[sid] as Dictionary).has("holds")):
				continue
			var died := false
			for uid: Variant in a[sid]["ids"]:
				died = died or killed.has(uid)
			var p: Variant = squad_point(sid, i - 1)
			if not died and p != null:
				departures.append({"at": float(i), "squad": sid, "pos": p, "player": int(a[sid]["player"])})


## Landings and recalls around frame `f`: [{"pos" (m), "player", "age"
## (0..1), "kind" ("lands" or "recalled")}].
func comings(f: float) -> Array:
	var out := []
	for list: Array in [arrivals, departures]:
		for c: Dictionary in list:
			var age := f - float(c["at"])
			if age >= 0.0 and age < COMING_BEATS * pace:
				out.append({"pos": c["pos"], "player": c["player"], "age": age / (COMING_BEATS * pace),
					"kind": "lands" if list == arrivals else "recalled"})
	return out


## Flights as they were simulated: they fly from where they were launched
## to where they ended, on the real ticks. "kind": "strike" (instant),
## "bolt" (direct) or "lob" (lobbed, drawn as an arc with a landing marker).
func _build_flights(flights: Array) -> void:
	var miss_n := {}
	for fl: Array in flights:
		var launch := float(fl[0])
		var land := float(fl[1])
		var hit: bool = int(fl[5]) >= 0
		var kind := "lob" if fl[6] else ("strike" if land <= launch else "bolt")
		var s := {"launch": launch, "land": land, "end": land, "from": fl[3], "to": fl[4], "past": fl[4],
			"shooter": fl[2], "victim": fl[5], "hit": hit, "player": _player_of(fl[2], maxi(int(launch) - 1, 0)),
			"kind": kind, "aoe": float(fl[7]), "covered": false, "true_path": true}
		shots.append(s)
		if not hit and float(fl[7]) <= 0.0:
			var mk := "%d|%d" % [int(land), fl[2]]
			misses.append({"at": land, "unit": fl[2], "stack": miss_n.get(mk, 0)})
			miss_n[mk] = int(miss_n.get(mk, 0)) + 1


## A squad's centre (metres) at a frame, or null.
func squad_point(sid: int, f: float) -> Variant:
	if _squads.is_empty():
		return null
	var i := clampi(int(round(f)), 0, _squads.size() - 1)
	var e: Variant = (_squads[i] as Dictionary).get(sid)
	return e[0] if e != null else null


func _squad_player(sid: int, f: float) -> int:
	if _squads.is_empty():
		return 0
	var e: Variant = (_squads[clampi(int(round(f)), 0, _squads.size() - 1)] as Dictionary).get(sid)
	return int(e[1]) if e != null else 0


func _build(volleys: Array, hit_list: Array, exact: bool = false) -> void:
	exact_shots = exact
	var burst := {}
	var miss_n := {}
	var n := 0
	for v: Array in volleys:
		var land := float(v[0])
		var before := maxi(int(v[0]) - 1, 0)
		var from: Variant = point(v[1], before)
		var to: Variant = point(v[2], before)
		if exact:  # where both stand on the frame that shows the shot
			from = _on_frame(v[1], int(v[0]), from)
			to = _on_frame(v[2], int(v[0]), to)
		if from == null or to == null:
			continue
		var key := "%d|%d" % [v[0], v[1]]
		var k: int = burst.get(key, 0)
		burst[key] = k + 1
		var dist := (from as Vector2).distance_to(to)
		var flight := maxf((clampf(dist / SPEED, MIN_FLIGHT, MAX_FLIGHT) - k * BURST_GAP) * pace, 1.0)
		var s := {"launch": maxf(land - flight, 0.0), "land": land, "end": land, "from": from, "to": to,
			"past": to, "shooter": v[1], "victim": v[2], "hit": bool(v[3]),
			"covered": v.size() > 4 and bool(v[4]), "player": _player_of(v[1], before)}
		if exact:
			s["launch"] = land
			s["kind"] = "tracer"
		if not s["hit"]:
			# Past the target and a little aside, alternating sides.
			var dir := ((to as Vector2) - (from as Vector2)).normalized()
			var side := 1.0 if n % 2 == 0 else -1.0
			s["past"] = (to as Vector2) + dir * dist * MISS_PAST + dir.orthogonal() * MISS_ASIDE * side
			if exact:
				s["to"] = s["past"]
			s["end"] = land + (land - float(s["launch"])) * MISS_PAST
			var mk := "%d|%d" % [v[0], v[1]]
			misses.append({"at": land, "unit": v[1], "stack": miss_n.get(mk, 0)})
			miss_n[mk] = int(miss_n.get(mk, 0)) + 1
		shots.append(s)
		n += 1
	var stack := {}
	var sums := {}  # the first of a unit's hits on a frame carries them all
	for h: Array in hit_list:
		var hk := "%d|%d" % [h[0], h[1]]
		hits.append({"at": float(h[0]), "unit": h[1], "damage": h[2], "stack": stack.get(hk, 0)})
		stack[hk] = int(stack.get(hk, 0)) + 1
		var first: Dictionary = sums.get_or_add(hk, hits[hits.size() - 1])
		first["sum"] = int(first.get("sum", 0)) + int(h[2])
		first["n"] = stack[hk]
		var f := int(h[0])
		var before := maxi(f - 1, 0)
		if stack[hk] == 1 and f < _units.size() and not (_units[f] as Dictionary).has(h[1]) \
				and (_units[before] as Dictionary).has(h[1]):
			var u: Array = _units[before][h[1]]
			deaths.append({"at": float(f), "unit": h[1], "pos": u[0], "tmpl": u[1], "player": u[2], "body": u[3]})


func _player_of(uid: int, i: int) -> int:
	for j in [i, mini(i + 1, _units.size() - 1)]:
		var u: Variant = (_units[j] as Dictionary).get(uid)
		if u != null:
			return int(u[2])
	return 0


## Where unit `uid` stands on frame `i` exactly, else `or_else` (it died there).
func _on_frame(uid: int, i: int, or_else: Variant) -> Variant:
	var u: Variant = (_units[clampi(i, 0, _units.size() - 1)] as Dictionary).get(uid)
	return u[0] if u != null else or_else


## A unit's body size (m) around frame `f` (0 if unknown).
func body_of(uid: int, f: float) -> float:
	var i := int(floor(f))
	for j: int in [i, i - 1, i + 1]:
		if j >= 0 and j < _units.size() and (_units[j] as Dictionary).has(uid):
			return float(_units[j][uid][3])
	return 0.0


## A unit's template at a frame ("" if not seen around then).
func template_of(uid: int, f: float) -> String:
	if _units.is_empty():
		return ""
	var i := clampi(int(floor(f)), 0, _units.size() - 1)
	for j: int in [i, mini(i + 1, _units.size() - 1), maxi(i - 1, 0)]:
		var u: Variant = (_units[j] as Dictionary).get(uid)
		if u != null:
			return String(u[1])
	return ""


## A unit's point (metres) at a frame (float), or null if never seen around
## then: between frames it is interpolated; a unit missing on one side is
## taken where it was on the other.
func point(uid: int, f: float) -> Variant:
	if _units.is_empty():
		return null
	var i := clampi(int(floor(f)), 0, _units.size() - 1)
	var j := mini(i + 1, _units.size() - 1)
	var a: Variant = (_units[i] as Dictionary).get(uid)
	var b: Variant = (_units[j] as Dictionary).get(uid)
	if a == null and b == null:
		return null
	if a == null:
		return b[0]
	if b == null:
		return a[0]
	return (a[0] as Vector2).lerp(b[0], clampf(f - i, 0.0, 1.0))


## Projectiles in flight at frame `f`: [{"at", "tail" (metres), "alpha",
## "player", "hit", "covered"}]. The tail trails the head toward where it
## came from; "covered" marks a shot into an already-doomed unit (overkill).
## Also "shooter", "victim" (unit IDs) and how far from one to the other its
## head ("part") and its tail ("back") are, 0 to 1. "kind" "tracer": the whole
## path at once, from "tail" to "at".
func projectiles(f: float) -> Array:
	var out := []
	for s: Dictionary in shots:
		if s.get("kind", "") in ["strike", "tracer"]:
			var age := f - float(s["land"])
			if age < 0.0 or age >= TRACER_BEATS * pace or (s["kind"] == "strike" and (s["from"] as Vector2).distance_to(s["to"]) < TRACER_MIN):
				continue
			out.append({"at": s["to"], "tail": s["from"], "alpha": 1.0 - age / (TRACER_BEATS * pace), "player": s["player"],
				"hit": s["hit"], "covered": s["covered"], "kind": "tracer", "shooter": s["shooter"], "victim": s["victim"], "part": 1.0, "back": 0.0})
			continue
		if s.get("true_path", false):
			if f < s["launch"] or f >= s["land"]:
				continue
			var q := (f - float(s["launch"])) / maxf(float(s["land"]) - float(s["launch"]), 0.001)
			var head := (s["from"] as Vector2).lerp(s["to"], q)
			var d := (s["from"] as Vector2).distance_to(s["to"])
			var lob: bool = s["kind"] == "lob"
			var rise := clampf(d * LOB_RISE, LOB_RISE_MIN, LOB_RISE_MAX) * 4.0 * q * (1.0 - q) if lob else 0.0
			out.append({"at": head, "tail": head + ((s["from"] as Vector2) - head).limit_length(0.6 if lob else 1.6),
				"alpha": 1.0, "player": s["player"], "hit": s["hit"], "covered": s["covered"], "kind": s["kind"], "height": rise,
				"shooter": s["shooter"], "victim": s["victim"], "part": q, "back": q})
			continue
		if f < s["launch"] or f >= s["end"] or (s["hit"] and f >= s["land"]):
			continue
		var at: Vector2
		var back: Vector2
		var alpha := 1.0
		var part := 1.0
		if f < s["land"]:
			var p := (f - float(s["launch"])) / maxf(float(s["land"]) - float(s["launch"]), 0.001)
			# Aim at where the victim is now, so it lands on the unit.
			var to: Vector2 = s["to"]
			if s["hit"]:
				var now: Variant = point(s["victim"], f)
				if now != null:
					to = now
			at = (s["from"] as Vector2).lerp(to, p)
			part = p
			back = s["from"]
		else:
			var q := (f - float(s["land"])) / maxf(float(s["end"]) - float(s["land"]), 0.001)
			at = (s["to"] as Vector2).lerp(s["past"], q)
			back = s["to"]
			alpha = 1.0 - q
		var tail := at + (back - at).limit_length(1.6)
		out.append({"at": at, "tail": tail, "alpha": alpha, "player": s["player"], "hit": s["hit"], "covered": s["covered"],
			"shooter": s["shooter"], "victim": s["victim"], "part": part, "back": part})
	return out


## Lobbed shots in the air at frame `f`, marked where they will land:
## [{"at", "radius" (m: the burst, or a body), "progress" (0..1), "player"}].
func landings(f: float) -> Array:
	var out := []
	for s: Dictionary in shots:
		if s.get("kind", "") != "lob" or f < s["launch"] or f >= s["land"]:
			continue
		out.append({"at": s["to"], "radius": maxf(float(s["aoe"]), 1.0), "player": s["player"],
			"progress": (f - float(s["launch"])) / maxf(float(s["land"]) - float(s["launch"]), 0.001)})
	return out


## Bursts ringing out at frame `f`: area shots where they landed and point
## abilities where they fired: [{"at", "radius" (m), "age" (0..1), "player",
## "affects" ("enemies", "allies", "all")}].
func bursts(f: float) -> Array:
	var out := []
	for s: Dictionary in shots:
		if float(s.get("aoe", 0.0)) <= 0.0:
			continue
		var age := f - float(s["land"])
		if age >= 0.0 and age < BURST_BEATS * pace:
			out.append({"at": s["to"], "radius": s["aoe"], "age": age / (BURST_BEATS * pace), "player": s["player"], "affects": "enemies"})
	for u: Dictionary in uses:
		var age := f - float(u["at"])
		# A flying ability bursts where its shot lands (its flight), not when used.
		if u["point"] == null or float(u["radius"]) <= 0.0 or age < 0.0 or age >= (BURST_BEATS * pace) or u["flying"]:
			continue
		out.append({"at": u["point"], "radius": u["radius"], "age": age / (BURST_BEATS * pace),
			"player": _squad_player(u["squad"], u["at"]), "affects": u["affects"]})
	return out


## Instant hits (bites, mauls) at frame `f`: [{"from", "to", "age" (0..1),
## "hit", "player"}].
func strikes(f: float) -> Array:
	var out := []
	for s: Dictionary in shots:
		if s.get("kind", "") != "strike":
			continue
		var age := f - float(s["land"])
		if age >= 0.0 and age < STRIKE_BEATS * pace:
			out.append({"from": s["from"], "to": s["to"], "age": age / (STRIKE_BEATS * pace), "hit": s["hit"], "player": s["player"],
				"shooter": s["shooter"], "victim": s["victim"]})
	return out


## Targeted and self abilities used shortly before frame `f`: [{"from",
## "to" (null: on itself), "age" (0..1), "ally" (on its own side), "ability",
## "player"}].
func ability_marks(f: float) -> Array:
	var out := []
	for u: Dictionary in uses:
		var age := f - float(u["at"])
		if u["point"] != null or age < 0.0 or age >= (USE_BEATS * pace) or u["flying"]:
			continue
		var from: Variant = squad_point(u["squad"], f)
		if from == null:
			continue
		var tgt: int = u["target"]
		var to: Variant = squad_point(tgt, f) if tgt >= 0 and tgt != int(u["squad"]) else null
		var pl := _squad_player(u["squad"], u["at"])
		out.append({"from": from, "to": to, "age": age / (USE_BEATS * pace), "ability": u["ability"], "player": pl,
			"ally": to == null or _squad_player(tgt, u["at"]) == pl})
	# A flying ability that reached its target marks it as it lands (sw-l1su.113).
	for m: Dictionary in marks:
		var age := f - float(m["at"])
		if m["type"] != &"ability_hit" or age < 0.0 or age >= USE_BEATS * pace:
			continue
		var d: Dictionary = m["data"]
		var from: Variant = squad_point(int(d["squad"]), f)
		var to: Variant = squad_point(int(d.get("target", -1)), f)
		if from == null or to == null:
			continue
		var pl := _squad_player(int(d["squad"]), m["at"])
		out.append({"from": from, "to": to, "age": age / (USE_BEATS * pace), "ability": d["ability"], "player": pl,
			"ally": _squad_player(int(d["target"]), m["at"]) == pl})
	return out


## Event marks shown at frame `f` (sw-l1su.108, .113, .114, .116): [{"type",
## "data", "age" (0..1), "pos" (m: the squad it names, if drawn), "player"}].
func marks_at(f: float) -> Array:
	var out := []
	for m: Dictionary in marks:
		var age := f - float(m["at"])
		if age < 0.0 or age >= MARK_BEATS * pace:
			continue
		var d: Dictionary = m["data"]
		var sid := int(d.get("squad", d.get("a", -1)))
		out.append({"type": m["type"], "data": d, "age": age / (MARK_BEATS * pace), "pos": squad_point(sid, f),
			"player": _squad_player(sid, m["at"])})
	return out


## Shooters kicked back at frame `f`: unit ID -> signed tilt (radians),
## leaning away from the target (positive is clockwise).
func recoil(f: float) -> Dictionary:
	var out := {}
	for s: Dictionary in shots:
		var age := f - float(s["launch"])
		if age < 0.0 or age >= RECOIL_BEATS * pace:
			continue
		var dx: float = (s["to"] as Vector2).x - (s["from"] as Vector2).x
		var mag := RECOIL_ANGLE * pow(1.0 - age / (RECOIL_BEATS * pace), 2.0)
		var a := -mag if dx >= 0.0 else mag
		if absf(a) > absf(float(out.get(s["shooter"], 0.0))):
			out[s["shooter"]] = a
	return out


## Units flashing from a hit at frame `f`: unit ID -> strength (0..1].
func flashes(f: float) -> Dictionary:
	var out := {}
	for h: Dictionary in hits:
		var age := f - float(h["at"])
		if age >= 0.0 and age < FLASH_BEATS * pace:
			out[h["unit"]] = maxf(float(out.get(h["unit"], 0.0)), 1.0 - age / (FLASH_BEATS * pace))
	return out


## Units killed shortly before frame `f`, fading: [{"pos", "tmpl",
## "player", "fade" (1..0)}].
func dying(f: float) -> Array:
	var out := []
	for d: Dictionary in deaths:
		var age := f - float(d["at"])
		if age >= 0.0 and age < DEATH_BEATS * pace:
			out.append({"pos": d["pos"], "tmpl": d["tmpl"], "player": d["player"], "fade": 1.0 - age / (DEATH_BEATS * pace)})
	return out


## Floating text at frame `f`: [{"at" (metres), "text", "miss", "rise"
## (0..1, how far through its float), "stack"}]. Damage floats over the
## unit hit, "miss" over the shooter. Hits on one unit in one frame are one
## number, their sum, with how many they were: "9 (×3)".
func floaters(f: float) -> Array:
	var out := []
	for h: Dictionary in hits:
		var age := f - float(h["at"])
		if age < 0.0 or age >= FLOAT_BEATS * pace or int(h["stack"]) > 0:
			continue
		var at: Variant = point(h["unit"], h["at"])
		if at == null:
			at = point(h["unit"], h["at"] - 1.0)
		if at != null:
			var text := damage_text(h["sum"]) + ("" if int(h["n"]) == 1 else " (×%d)" % int(h["n"]))
			out.append({"at": at, "text": text, "miss": false, "rise": age / (FLOAT_BEATS * pace), "stack": h["stack"]})
	for m: Dictionary in misses:
		var age := f - float(m["at"])
		if age < 0.0 or age >= MISS_FLOAT_BEATS * pace:
			continue
		var at: Variant = point(m["unit"], f)
		if at != null:
			out.append({"at": at, "text": "miss", "miss": true, "rise": age / (MISS_FLOAT_BEATS * pace), "stack": m["stack"]})
	return out


## Damage (fixed) as shown: whole points, one decimal below one.
static func damage_text(dmg: int) -> String:
	var v := float(dmg) / float(Fixed.ONE)
	return ("%.1f" % v) if v < 0.95 else str(roundi(v))
