class_name OverworldFeel
extends RefCounted
## How overworld play feels, in numbers (quality pass 2026-12): what each
## player knew when it planned a turn, against what its commanders then did.
## Read-only, like SimMetrics, which owns one and adds its rows.
##
## Rows per player (and 0 = every player together), all prefixed "feel.":
##   steps            hexes entered by commanders
##   steps_per_move   hexes entered per commander-turn that moved
##   blind_pct        % of steps onto a hex whose ground was unknown when the
##                    turn was planned (neither explored nor surveyed)
##   unseen_pct       % of steps onto a hex never explored when planned
##   outrun_pct       % of moving commander-turns that ended farther from
##                    where they began than the commander could see
##   revisit_pct      % of steps onto a hex the same player had already
##                    walked on an earlier turn (backtracking)
##   surprise_pct     % of the player's fights with a hostile force that no
##                    hostile force in it was in sight at planning
##   idle_pct         % of free commander-turns without a step
##   sites_per_100    sites taken and caches picked up per 100 steps

var _walked: Dictionary = {}    # player -> {plot: first turn walked}
var _plan: Dictionary = {}      # player -> {"explored", "ground", "foes"}
var _start: Dictionary = {}     # commander ID -> [player, plot, sight, free]
var _tally: Dictionary = {}     # player -> {counter: int}


## Remembers what everyone knows now: call before a turn resolves.
func before_turn(x: OverworldSession) -> void:
	var s := x.state
	_plan = {}
	_start = {}
	for p in x.players():
		var mask := OverworldVision.sight(s, p)
		var foes := {}
		for row in s.commanders.count():
			if s.hostile(p, s.commanders.player[row]) and mask[s.commanders.plot[row]] == 1:
				foes[s.commanders.id_at(row)] = true
		for row in s.detachments.count():
			if s.hostile(p, s.detachments.player[row]) and mask[s.detachments.plot[row]] == 1:
				foes[-s.detachments.id_at(row)] = true
		_plan[p] = {"explored": (s.memory.get(p, {}) as Dictionary).duplicate(), "mask": mask,
			"ground": OverworldVision.ground_known(s, p), "foes": foes}
	for row in s.commanders.count():
		var cid := s.commanders.id_at(row)
		_start[cid] = [s.commanders.player[row], s.commanders.plot[row],
			OverworldStats.sight_of(s, OverworldStats.COMMANDER, cid), s.commanders.engagement[row] < 0]


## Counts what the turn's events show against what was known.
func after_turn(x: OverworldSession) -> void:
	if _plan.is_empty():
		return
	var turn := x.turns_resolved()
	var moved := {}   # commander ID -> [steps, last plot]
	var fights := {}  # engagement ID -> true, for ones that started or were joined
	for e in x.last_events:
		match e.type:
			&"commander_moved":
				var cid := int(e.data["commander"])
				if not _start.has(cid):
					continue
				var p: int = _start[cid][0]
				var to := int(e.data["to"])
				_add(p, "steps")
				var known: Dictionary = _plan[p]
				if not (known["explored"] as Dictionary).has(to) and (known["mask"] as PackedByteArray)[to] == 0:
					_add(p, "unseen")
					if (known["ground"] as PackedByteArray)[to] == 0:
						_add(p, "blind")
				var walked: Dictionary = _walked.get_or_add(p, {})
				if int(walked.get(to, turn)) < turn:
					_add(p, "revisits")
				elif not walked.has(to):
					walked[to] = turn
				moved[cid] = [int((moved.get(cid, [0, 0]) as Array)[0]) + 1, to]
			&"commander_engaged":
				var cid := int(e.data["commander"])
				if _start.has(cid):
					fights["%d|%d" % [int(e.data["engagement"]), int(_start[cid][0])]] = [int(e.data["engagement"]), int(_start[cid][0])]
			&"feature_captured", &"cache_picked", &"items_picked":
				var who := int(e.data.get("player", 0))
				if _plan.has(who):
					_add(who, "sites")
	for cid: int in _start:
		var st: Array = _start[cid]
		if not st[3] or not _plan.has(st[0]):
			continue
		_add(st[0], "free")
		if not moved.has(cid):
			_add(st[0], "idle")
			continue
		_add(st[0], "moves")
		if Hex.plot_distance(int(st[1]), int(moved[cid][1]), x.state.rules.width) > int(st[2]):
			_add(st[0], "outrun")
	for k: String in fights:
		_fight(x.state, fights[k][0], fights[k][1])


## One engagement a player's commander was drawn into: a surprise when it
## holds hostile forces and none of them was in sight at planning.
func _fight(s: OverworldState, eid: int, p: int) -> void:
	var foes: Dictionary = _plan[p]["foes"]
	var hostile := 0
	var seen := false
	for row in s.commanders.count():
		if s.commanders.engagement[row] == eid and s.hostile(p, s.commanders.player[row]):
			hostile += 1
			seen = seen or foes.has(s.commanders.id_at(row))
	for row in s.detachments.count():
		if s.detachments.engagement[row] == eid and s.hostile(p, s.detachments.player[row]):
			hostile += 1
			seen = seen or foes.has(-s.detachments.id_at(row))
	if hostile > 0:
		_add(p, "fights")
		if not seen:
			_add(p, "surprises")


func rows() -> Array:
	var out := []
	var all := {}
	var players: Array = _tally.keys()
	players.sort()
	for p: int in players:
		out.append_array(_rows_of(p, _tally[p]))
		for k: String in _tally[p]:
			all[k] = int(all.get(k, 0)) + int(_tally[p][k])
	out.append_array(_rows_of(0, all))
	return out


static func _rows_of(p: int, t: Dictionary) -> Array:
	var steps := int(t.get("steps", 0))
	return [
		_row("steps", p, steps),
		_row("steps_per_move", p, _share(steps, int(t.get("moves", 0)), 1.0)),
		_row("blind_pct", p, _share(int(t.get("blind", 0)), steps)),
		_row("unseen_pct", p, _share(int(t.get("unseen", 0)), steps)),
		_row("outrun_pct", p, _share(int(t.get("outrun", 0)), int(t.get("moves", 0)))),
		_row("revisit_pct", p, _share(int(t.get("revisits", 0)), steps)),
		_row("surprise_pct", p, _share(int(t.get("surprises", 0)), int(t.get("fights", 0)))),
		_row("idle_pct", p, _share(int(t.get("idle", 0)), int(t.get("free", 0)))),
		_row("sites_per_100", p, _share(int(t.get("sites", 0)), steps)),
	]


static func _share(n: int, of: int, scale: float = 100.0) -> float:
	return scale * float(n) / float(of) if of > 0 else 0.0


static func _row(name: String, p: int, v: float) -> Dictionary:
	return {"metric": "feel." + name, "player": p, "value": v}


func _add(p: int, k: String) -> void:
	var t: Dictionary = _tally.get_or_add(p, {})
	t[k] = int(t.get(k, 0)) + 1
