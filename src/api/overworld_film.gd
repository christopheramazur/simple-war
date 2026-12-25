class_name OverworldFilm
extends RefCounted
## The last overworld turn as one view saw it happen (GDD 04 §4.8). Its
## frames are observations (OverworldSession.observe) of their moment, so
## whatever shows an observation shows the playback without knowing it is one:
## the fog lifts and closes as forces walk, a site changes hands when it is
## taken, an enemy is there while somebody looks at it.
##   - Made from what the view knew before the turn and what it knows after it,
##     and nothing else: the events it was told and from where its own side
##     looked, by moment ("watch", OverworldSightLog). It cannot show more
##     than the player was allowed to see.
##   - Time is in movement points, as in the rules (SimEvent.at): the film
##     stands for `span` of them, the last step and a short tail in which the
##     end of the turn shows (income, hires, what was produced).
##   - The last frame is the observation after the turn itself.
## Read-only: it changes neither observation.

## Points after the last step in which the turn's end shows.
const TAIL_MP: int = 16
const COMMANDER: int = OverworldContacts.COMMANDER
const BAND: int = OverworldContacts.BAND

## Movement points the whole film stands for.
var span: int = 0
## When the picture changes, ascending; the first is 0, the last the turn's
## end.
var moments: PackedInt64Array = PackedInt64Array()

var _before: Dictionary
var _after: Dictionary
var _rules: OverworldRules
var _turn: int = 0
## No fog: every hex is in sight all along.
var _open: bool = false
var _w: int = 0
var _h: int = 0
## Per moment: {"watch": sight log entries, "events": events told}, and, once
## worked out (_run), "seen" and "lost" (plots coming into and going out of
## sight), "far" (plots made out) and "forces" (force key -> what is shown).
var _acts: Array[Dictionary] = []
## Force key (OverworldContacts.key) -> Force.
var _forces: Dictionary = {}
## Plot -> what events changed there, ascending: {"at", "id" (a feature),
## and what takes the change back: "owner" (whose it was), "tmpl" (it was
## there, of this template) or "new" (it was not there)}.
var _changes: Dictionary = {}
var _frames: Array[Dictionary] = []


## One commander or band as the film follows it.
class Force:
	extends RefCounted
	var kind: int
	var id: int
	var own: bool  ## the view's own or an ally's: always known
	var record: Dictionary  ## as an observation lists it
	var steps: Array[Dictionary] = []  ## {"from", "to", "start", "end", "alpha" ([before, after])}
	var stays: Array[Dictionary] = []  ## {"plot", "since", "sure"}: where it stands from a moment on
	var born: int = 0  ## the moment it is put on the map
	var gone: int = -1  ## the moment it leaves the map (-1 = never)

	func stay_at(moment: int) -> int:
		var i := stays.size() - 1
		while i > 0 and int(stays[i]["since"]) > moment:
			i -= 1
		return i


func _init(before: Dictionary, after: Dictionary, rules: OverworldRules) -> void:
	_before = before
	_after = after
	_rules = rules
	_turn = int(before.get("turn", 0))
	_open = after.get("perspective", "") == Perspective.omniscient().key()
	_w = int(after.get("width", rules.width))
	_h = int(after.get("height", rules.height))
	_read_acts()
	_read_forces()
	_run()
	_frames.resize(moments.size())


## Whether nothing was seen to move or change before the turn's end.
func is_still() -> bool:
	return moments.size() <= 2 and _forces.values().all(func(f: Force) -> bool: return f.steps.is_empty())


## The observation at `points` (0..span).
func frame(points: float) -> Dictionary:
	return frame_of(moment_index(points))


## Which moment stands at `points`.
func moment_index(points: float) -> int:
	var i := moments.size() - 1
	while i > 0 and float(moments[i]) > points:
		i -= 1
	return i


## The observation of moment `i`, made when first asked for.
func frame_of(i: int) -> Dictionary:
	if i >= moments.size() - 1:
		return _after
	if _frames[i].is_empty():
		_frames[i] = _make(i, _before if i == 0 else frame_of(i - 1))
	return _frames[i]


## The forces between two hexes at `points`: [{"kind" ("commander" or
## "band"), "record", "from", "to", "part" (0..1 of the way), "alpha"}]. One
## that walks into or out of sight fades with the way.
func walkers(points: float) -> Array:
	var out := []
	for k: int in _forces:
		var f: Force = _forces[k]
		var st := _step_at(f, points)
		if st.is_empty():
			continue
		var part := (points - float(st["start"])) / maxf(float(int(st["end"]) - int(st["start"])), 1.0)
		out.append({"kind": "commander" if f.kind == COMMANDER else "band", "record": f.record,
			"from": st["from"], "to": st["to"], "part": part, "alpha": lerpf(st["alpha"][0], st["alpha"][1], part)})
	return out


## Where a commander is at `points`: [hex, the hex it walks to (the same when
## it stands), how far along]. Empty when the film does not know it.
func place_of(cid: int, points: float) -> Array:
	var f: Force = _forces.get(OverworldContacts.key(COMMANDER, cid))
	if f == null:
		return []
	var st := _step_at(f, points)
	if not st.is_empty():
		return [st["from"], st["to"], (points - float(st["start"])) / maxf(float(int(st["end"]) - int(st["start"])), 1.0)]
	var p: int = f.stays[f.stay_at(int(points))]["plot"]
	return [p, p, 0.0]


## The events told that happened after `from` and up to `to` (points), the
## turn's end counting as its own moment: what an effect or a sound marks.
func events_between(from: float, to: float) -> Array:
	var out := []
	for i in moments.size():
		if float(moments[i]) > from and float(moments[i]) <= to:
			out.append_array(_acts[i]["events"])
	return out


static func _step_at(f: Force, points: float) -> Dictionary:
	for st in f.steps:
		if float(st["start"]) < points and points < float(st["end"]):
			return st
	return {}


# --- reading the two observations -----------------------------------------------

func _read_acts() -> void:
	var last := 0
	var by := {0: {"watch": [], "events": []}}
	for pair: Array in [["watch", _after.get("watch", [])], ["events", _after.get("events", [])]]:
		for x: Variant in pair[1]:
			var at: int = x[OverworldSightLog.AT] if x is PackedInt64Array else int((x as Dictionary).get("at", 0))
			if not by.has(at):
				by[at] = {"watch": [], "events": []}
			by[at][pair[0]].append(x)
			if at < OverworldTurn.AFTER_MOVEMENT:
				last = maxi(last, at)
	var end := last + 1
	by[end] = by.get(OverworldTurn.AFTER_MOVEMENT, {"watch": [], "events": []})
	by.erase(OverworldTurn.AFTER_MOVEMENT)
	var ats: Array = by.keys()
	ats.sort()
	for at: int in ats:
		moments.append(at)
		_acts.append(by[at])
		for e: Dictionary in by[at]["events"]:
			for c: Dictionary in _changes_of(StringName(e["type"]), e["data"]):
				c["at"] = at
				(_changes.get_or_add(int(e["data"]["plot"]), []) as Array).append(c)
	span = end + TAIL_MP


static func _changes_of(type: StringName, d: Dictionary) -> Array:
	match type:
		&"feature_captured":
			return [{"id": d["feature"], "owner": d["from"]}]
		&"cache_picked", &"items_picked", &"feature_removed":
			return [{"id": d["feature"], "tmpl": d["tmpl"]}]
		&"feature_added":
			return [{"id": d["feature"], "new": true}]
		&"feature_converted":
			return [{"id": d["from"], "tmpl": d["from_tmpl"]}, {"id": d["to"], "new": true}]
	return []


func _read_forces() -> void:
	for obs: Dictionary in [_before, _after]:
		for c: Dictionary in obs.get("commanders", []):
			_meet(COMMANDER, c)
		for d: Dictionary in obs.get("detachments", []):
			_meet(BAND, d)
	for c: Dictionary in _after.get("contacts", []):
		if int(c["turn"]) == _turn:
			var kind := COMMANDER if c["kind"] == "commander" else BAND
			_meet(kind, _seen_record(kind, c["id"], c["player"], c["tmpl"], c["plot"]))
	for i in moments.size():
		for e: Dictionary in _acts[i]["events"]:
			var d: Dictionary = e["data"]
			match StringName(e["type"]):
				&"commander_moved":
					_meet(COMMANDER, _seen_record(COMMANDER, d["commander"], d["player"], d["tmpl"], d["from"]))
					_step(OverworldContacts.key(COMMANDER, int(d["commander"])), d, moments[i])
				&"convoy_moved":
					_meet(BAND, _seen_record(BAND, d["detachment"], d["player"], _rules.band_caravan, d["from"]))
					_step(OverworldContacts.key(BAND, int(d["detachment"])), d, moments[i])
				&"commander_defeated":
					_leaves(OverworldContacts.key(COMMANDER, int(d["commander"])), moments[i])
				&"convoy_delivered", &"convoys_merged", &"detachment_disbanded", &"items_seized":
					_leaves(OverworldContacts.key(BAND, int(d["detachment"])), moments[i])
	_read_watch()
	for k: int in _forces:
		_settle(_forces[k])


## A hostile force as an observation lists one: whose, what kind and where.
func _seen_record(kind: int, id: int, player: int, tmpl: int, plot: int) -> Dictionary:
	var r := {"id": id, "player": player, "plot": plot, "engagement": -1}
	if kind == COMMANDER:
		r["tmpl"] = tmpl
	else:
		r["band"] = _rules.band_ids[tmpl]
		r["convoy"] = tmpl == _rules.band_caravan
	return r


## Follows a force from the first record of it.
func _meet(kind: int, record: Dictionary) -> void:
	var k := OverworldContacts.key(kind, int(record["id"]))
	if _forces.has(k):
		return
	var f := Force.new()
	f.kind = kind
	f.id = int(record["id"])
	f.record = record
	f.own = record.has("army") or record.has("squads")
	_forces[k] = f


## A step the view was told of. It takes the hex's movement cost, and never
## begins before the last one ended.
func _step(k: int, d: Dictionary, at: int) -> void:
	var f: Force = _forces[k]
	var free := int(f.steps[-1]["end"]) if not f.steps.is_empty() else 0
	f.steps.append({"from": int(d["from"]), "to": int(d["to"]), "start": clampi(at - _cost(int(d["to"])), free, maxi(at - 1, free)),
		"end": at, "alpha": [1.0, 1.0]})


## A force that is not there after the turn leaves the map at its first
## event that says so.
func _leaves(k: int, at: int) -> void:
	var f: Force = _forces.get(k)
	if f != null and f.gone < 0 and _find(_after, f).is_empty():
		f.gone = at


## Own and allied forces: when they came onto the map and left it.
func _read_watch() -> void:
	var seen := {}
	for i in moments.size():
		for e: PackedInt64Array in _acts[i]["watch"]:
			if e[OverworldSightLog.KIND] == OverworldSightLog.FEATURE:
				continue
			var k := OverworldContacts.key(COMMANDER if e[OverworldSightLog.KIND] == OverworldSightLog.COMMANDER else BAND, e[OverworldSightLog.ID])
			var f: Force = _forces.get(k)
			if f == null:
				continue
			if e[OverworldSightLog.PLOT] == OverworldSightLog.GONE:
				f.gone = moments[i]
			elif not seen.has(k):
				f.born = moments[i]
			seen[k] = true
	for k: int in _forces:
		var f: Force = _forces[k]
		if f.own and not seen.has(k):
			if _find(_after, f).is_empty():
				f.gone = 0  # lost in a battle, before anyone moved
			elif _find(_before, f).is_empty():
				f.born = moments[-1]


## Works out where a force stands between its steps, and since when.
## `sure`: a later step or the turn's end proves it was there all along;
## otherwise it is there only as long as somebody kept looking.
func _settle(f: Force) -> void:
	var was := _find(_before, f)
	var now := _find(_after, f)
	var first := int(f.steps[0]["from"]) if not f.steps.is_empty() else int(now.get("plot", f.record["plot"]))
	if not was.is_empty() and int(was["plot"]) != first:
		f.stays.append({"plot": int(was["plot"]), "since": 0, "sure": false})
	f.stays.append({"plot": first, "since": 0 if f.stays.is_empty() else 1, "sure": true})
	for i in f.steps.size():
		var st := f.steps[i]
		var next := int(f.steps[i + 1]["from"]) if i + 1 < f.steps.size() else int(now.get("plot", -1))
		f.stays.append({"plot": st["to"], "since": st["end"], "sure": next == int(st["to"])})
		if i + 1 < f.steps.size() and next != int(st["to"]):
			f.stays.append({"plot": next, "since": int(st["end"]) + 1, "sure": true})  # it went on unseen


func _find(obs: Dictionary, f: Force) -> Dictionary:
	for r: Dictionary in obs.get("commanders" if f.kind == COMMANDER else "detachments", []):
		if int(r["id"]) == f.id:
			return r
	return {}


## What entering a hex costs, by what the view knows of it.
func _cost(p: int) -> int:
	var tmpls := PackedInt64Array()
	for f: Dictionary in _known_after("plots" if (_after["plots"] as Dictionary).has(p) else "surveyed", p):
		tmpls.append(int(f["tmpl"]))
	return maxi(_rules.cost_of(tmpls), 1)


## The features known on plot p after the turn, in sight or remembered
## ("plots") or made out ("surveyed").
func _known_after(layer: String, p: int) -> Array:
	return ((_after.get(layer, {}) as Dictionary).get(p, {}) as Dictionary).get("features", [])


# --- working out the changes ----------------------------------------------------

## Goes through the turn once: which plots come into and go out of sight at
## each moment, and which forces are shown then.
func _run() -> void:
	var cover := {}  # plot -> how many sources see it
	var looks := {}  # source key -> its entry
	var shown := {}  # force key -> whether it was in sight at the moment before
	for k: int in _forces:
		shown[k] = not _find(_before, _forces[k]).is_empty()
	for i in moments.size():
		var act := _acts[i]
		var touched := {}
		var far := {}
		for e: PackedInt64Array in act["watch"]:
			var k := OverworldSightLog.key_of(e)
			var old: PackedInt64Array = looks.get(k, PackedInt64Array())
			if e[OverworldSightLog.PLOT] == OverworldSightLog.GONE:
				looks.erase(k)
			else:
				looks[k] = e
				_cover(cover, touched, e, 1)
				if e[OverworldSightLog.SURVEY] > 0:
					for q in Hex.within(e[OverworldSightLog.PLOT], e[OverworldSightLog.SIGHT] + e[OverworldSightLog.SURVEY], _w, _h):
						far[q] = true
			if not old.is_empty():
				_cover(cover, touched, old, -1)
		var seen := PackedInt64Array()
		var lost := PackedInt64Array()
		for q: int in touched:
			var now := int(cover.get(q, 0)) > 0
			if now != bool(touched[q]):
				(seen if now else lost).append(q)
		act["seen"] = seen
		act["lost"] = lost
		act["far"] = far
		act["forces"] = _show_forces(i, cover, shown)


## Counts one source's disc in or out; `touched` keeps whether each plot was
## in sight before this moment.
func _cover(cover: Dictionary, touched: Dictionary, e: PackedInt64Array, by: int) -> void:
	for q in Hex.within(e[OverworldSightLog.PLOT], e[OverworldSightLog.SIGHT], _w, _h):
		var n := int(cover.get(q, 0))
		if not touched.has(q):
			touched[q] = n > 0
		cover[q] = n + by


## Force key -> [plot, whether it is in sight, whether it was last seen now]
## at moment `i`. One told to step now was seen to, even if that took it out
## of sight.
func _show_forces(i: int, cover: Dictionary, shown: Dictionary) -> Dictionary:
	var at := moments[i]
	var out := {}
	for k: int in _forces:
		var f: Force = _forces[k]
		var s := f.stay_at(at)
		var stay := f.stays[s]
		var plot := int(stay["plot"])
		var was: bool = shown.get(k, false)
		var here := at >= f.born and (f.gone < 0 or at < f.gone)
		if here and not f.own:
			var entered := int(stay["since"]) == at
			here = (_open or int(cover.get(plot, 0)) > 0) and (bool(stay["sure"]) or was or entered)
		shown[k] = here
		var stepped := false
		for st in f.steps:
			if int(st["end"]) == at:
				stepped = true
				if not f.own:
					st["alpha"] = [1.0 if was else 0.0, 1.0 if here else 0.0]
		if here or was or stepped:
			out[k] = [plot, here, (was or stepped) and not here and (f.gone < 0 or at < f.gone)]
	return out


# --- frames ---------------------------------------------------------------------

func _make(i: int, prev: Dictionary) -> Dictionary:
	var act := _acts[i]
	var out := _after.duplicate()
	# What the turn brings shows when it is over: until then these are as they were.
	for k: String in ["turn", "value", "values", "incomes", "production", "supply_lines", "offers", "owner_orders"]:
		if _before.has(k):
			out[k] = _before[k]
	out["routes"] = {}
	out["convoy_routes"] = {}
	out["plots"] = _plots(i, prev.get("plots", {}))
	out["surveyed"] = _surveyed(act, prev.get("surveyed", {}), out["plots"])
	out["battles"] = _battles(act["events"], prev.get("battles", []))
	out["contacts"] = _contacts(act["forces"], prev.get("contacts", []), out["plots"])
	var cmds := []
	var dets := []
	for k: int in act["forces"]:
		var it: Array = act["forces"][k]
		if it[1]:
			var f: Force = _forces[k]
			var r := f.record
			if int(r["plot"]) != it[0]:
				r = r.duplicate()
				r["plot"] = it[0]
			(cmds if f.kind == COMMANDER else dets).append(r)
	out["commanders"] = cmds
	out["detachments"] = dets
	return out


func _plots(i: int, prev: Dictionary) -> Dictionary:
	var act := _acts[i]
	var changed := {}
	for q: int in act["seen"]:
		if i == 0 and not _changes.has(q) and prev.has(q) and bool(prev[q]["visible"]):
			continue  # as it was before the turn
		changed[q] = {"visible": true, "turn": _turn, "features": _standing(q, moments[i])}
	for q: int in act["lost"]:
		var e: Dictionary = changed.get(q, prev.get(q, {}))
		changed[q] = {"visible": false, "turn": _turn, "features": e.get("features", [])}
	if i == 0 and not _open:
		# What was in sight before the turn and is not now was lost in a battle.
		var sees := {}
		for q: int in act["seen"]:
			sees[q] = true
		for q: int in prev:
			if bool(prev[q]["visible"]) and not sees.has(q):
				changed[q] = {"visible": false, "turn": _turn, "features": prev[q]["features"]}
	for e: Dictionary in act["events"]:
		var p := int((e["data"] as Dictionary).get("plot", -1))
		if _changes.has(p):
			var now: Dictionary = changed.get(p, prev.get(p, {}))
			if not now.is_empty():
				changed[p] = {"visible": now["visible"], "turn": now["turn"], "features": _standing(p, moments[i])}
	if changed.is_empty():
		return prev
	var out := prev.duplicate()
	out.merge(changed, true)
	return out


## What stands on plot q at moment `at`: what was last seen there this turn,
## with whatever happened to it later taken back.
func _standing(q: int, at: int) -> Array:
	var feats := _known_after("plots", q)
	if not _changes.has(q):
		return feats
	var out := feats.map(func(f: Dictionary) -> Dictionary: return f.duplicate())
	var later: Array = _changes[q]
	for j in range(later.size() - 1, -1, -1):
		var c: Dictionary = later[j]
		if int(c["at"]) <= at:
			break
		var there := out.filter(func(f: Dictionary) -> bool: return f["id"] == c["id"])
		if c.has("owner"):
			for f: Dictionary in there:
				f["owner"] = c["owner"]
		elif c.has("new"):
			out = out.filter(func(f: Dictionary) -> bool: return f["id"] != c["id"])
		elif there.is_empty():
			out.append({"id": c["id"], "tmpl": c["tmpl"], "owner": 0})
	return out


func _surveyed(act: Dictionary, prev: Dictionary, plots: Dictionary) -> Dictionary:
	var out := {}
	for q: int in prev:
		if not plots.has(q):
			out[q] = prev[q]
	var same := out.size() == prev.size()
	for q: int in act["far"]:
		if plots.has(q) or out.has(q):
			continue
		var known: Dictionary = (_after.get("surveyed", {}) as Dictionary).get(q, {})
		if known.is_empty():  # made out now, and walked into sight later
			known = {"turn": _turn, "features": _known_after("plots", q).filter(
				func(f: Dictionary) -> bool: return _rules.hf_landmark[int(f["tmpl"])] == 1).map(
				func(f: Dictionary) -> Dictionary: return {"id": f["id"], "tmpl": f["tmpl"], "owner": OverworldSurvey.UNKNOWN_OWNER})}
		out[q] = known
		same = false
	return prev if same else out


func _battles(events: Array, prev: Array) -> Array:
	var out := prev
	for e: Dictionary in events:
		var d: Dictionary = e["data"]
		if e["type"] == &"engagement_started":
			out = out.duplicate()
			out.append({"engagement": d["engagement"], "plot": d["plot"], "battle": false})
		elif e["type"] == &"engagement_ended":
			out = out.filter(func(b: Dictionary) -> bool: return b["engagement"] != d["engagement"])
	return out


## Contacts go once their force is in sight or their hex is seen empty; a
## force that drops out of sight leaves one.
func _contacts(forces: Dictionary, prev: Array, plots: Dictionary) -> Array:
	var out := prev.filter(func(c: Dictionary) -> bool:
		var k := OverworldContacts.key(COMMANDER if c["kind"] == "commander" else BAND, int(c["id"]))
		return not forces.has(k) and not bool((plots.get(int(c["plot"]), {}) as Dictionary).get("visible", false)))
	if _rules.contact_turns > 0:
		for k: int in forces:
			var f: Force = _forces[k]
			if forces[k][2] and not f.own:
				out.append({"kind": "commander" if f.kind == COMMANDER else "band", "id": f.id, "player": f.record["player"],
					"tmpl": f.record.get("tmpl", _rules.band_ids.find(str(f.record.get("band", "")))), "plot": forces[k][0], "turn": _turn})
	return out
