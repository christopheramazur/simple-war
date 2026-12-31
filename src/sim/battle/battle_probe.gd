class_name BattleProbe
extends RefCounted
## One read-only truth snapshot of a battle (sw-tho3.2, U1 B2). Visual
## grading, the behaviour workshop and overlays read the same facts from here
## instead of stitching them together from BattleActivity, LineOfFire,
## Inspection and the event log. Nothing is written: the state hash is the
## same before and after a snapshot.
##
## Left out, `view` is omniscient (tests, the workshop): every active squad in
## full, as BattleActivity and LineOfFire report it. Any other perspective is
## fog-safe, with the same rules as BattleProjection.observe: what it shows in
## full; other squads only while a looking player sees them (BattleSight), and
## then behaviour only (no order, no pools, no casualties, no hold reason, no
## victim). Anything that involves an unseen squad (fire pairs, shots, hits,
## casualties) is left out entirely.
##
## Returned Dictionary:
##   viewer (Perspective.key), tick, turn, recent_ticks (how far back the event lists reach)
##   squads: [{id, player, label, template, x, y (centroid, fixed), alive,
##            start, destroyed, withdrawn, range, sight, facing, activity
##            (BattleActivity.Squad), target (-1 none; enemies only while
##            firing at a seen squad)}]; full view also: order, hp_lost,
##            hp_max, pools {pool: band name}
##   units:   [{id, squad, x, y, hp, hp_max}]; full view also: hold
##            (BattleActivity.Hold), victim (-1 none), victim_dist (fixed)
##   fire:    [{from, to, los}]: LineOfFire.check codes for each full-view
##            squad against each visible enemy it engages or can reach
##   shots:   [{tick, squad, target, shots, hits}]   (squad_fired)
##   hits:    [{tick, squad, target, damage, kills}] (squad_damaged)
##   casualties: [{tick, unit, squad, by}]            (unit_killed)
##   relations: [{a, b, facts}]  SquadRelation.facts(state, view, a, b) for
##            each engaged pair the snapshot shows (a squad's target, with
##            both squads listed; sw-tho3.16). A pair with an unseen squad is
##            left out entirely.
## Values are raw fixed where a field says fixed.

## How many recent ticks the shot, hit and casualty lists cover.
const RECENT_BEATS: int = 3


static func snapshot(state: BattleState, of_view: Variant = null) -> Dictionary:
	return KnownGround.as_seen(state, Perspective.omniscient() if of_view == null else Perspective.of(of_view), _snapshot_known.bind(state, of_view))


static func _snapshot_known(state: BattleState, of_view: Variant) -> Dictionary:
	var view := Perspective.omniscient() if of_view == null else Perspective.of(of_view)
	var sq := state.squads
	var u := state.units
	var rules := state.rules
	var looking := view.mask(state.players)
	var ranges := _ranges(state)
	var squads: Array = []
	var visible := {}  # squad ID -> the lookers who see it (BattleSight)
	var full := {}
	var live: Array[int] = []
	for row in sq.count():
		var sid := sq.id_at(row)
		var sight := BattleSight.of(state, view, looking, row)
		if sight == 0 or (view.is_omniscient() and not sq.is_active(row)):
			continue
		visible[sid] = sight
		var is_full := view.full(sq.player[row])
		if is_full:
			full[sid] = true
		var tmpl := sq.tmpl[row]
		var d := {
			"id": sid, "player": sq.player[row], "label": rules.sq_names[tmpl],
			"template": rules.squad_ids[tmpl], "x": sq.cx[row], "y": sq.cy[row],
			"alive": sq.alive[row], "start": rules.sq_members[tmpl].size(),
			"destroyed": sq.destroyed[row] == 1, "withdrawn": sq.withdrawn[row] == 1,
			"range": ranges.get(sid, 0), "sight": rules.sq_sight[tmpl], "facing": sq.facing[row],
		}
		if is_full:
			d["activity"] = BattleActivity.squad(state, row)
			d["target"] = sq.engaged[row]
			d["order"] = BattleOrders.order_name(state, row)
			d["hp_lost"] = sq.hp_lost[row]
			d["hp_max"] = sq.hp_max[row]
			var pools := {}
			for p in 5:
				pools[DataSchema.SIMPL[p]] = DataSchema.BANDS[Pools.band(state, row, p)]
			d["pools"] = pools
		else:
			d["activity"] = BattleActivity.squad_seen(state, row)
			var trow := sq.row_of(sq.engaged[row])
			if d["activity"] == BattleActivity.Squad.ENGAGED and trow >= 0 and sq.is_active(trow) \
					and BattleSight.of(state, view, looking, trow) & sight != 0:
				d["target"] = sq.engaged[row]
		squads.append(d)
		if sq.alive[row] > 0 and sq.is_active(row):
			live.append(row)

	var units: Array = []
	for row in u.count():
		var sid := u.squad[row]
		if not visible.has(sid):
			continue
		var ud := {"id": u.id_at(row), "squad": sid, "x": u.x[row], "y": u.y[row],
			"hp": u.hp[row], "hp_max": u.hp_max[row]}
		if full.has(sid):
			var v := BattleActivity.victim(state, row)
			ud["hold"] = BattleActivity.hold(state, row)
			ud["victim"] = u.id_at(v) if v >= 0 else -1
			ud["victim_dist"] = Fixed.distance(u.x[row], u.y[row], u.x[v], u.y[v]) if v >= 0 else 0
		units.append(ud)

	var out := {
		"viewer": view.key(), "tick": state.tick, "turn": state.turn, "recent_ticks": recent_ticks(state.rules),
		"squads": squads, "units": units, "fire": _fire(state, live, full),
	}
	out.merge(_recent(state, visible, view.is_omniscient()))
	out["relations"] = _relations(state, view, squads, visible)
	return out


## Pair relations for each engaged pair the snapshot shows: a squad's target
## names the other end, and both must be listed (fog-safe by construction, the
## same rule as the squad list). Each pair is read once, both directions from
## SquadRelation.facts.
static func _relations(state: BattleState, view: Perspective, squads: Array, visible: Dictionary) -> Array:
	var out: Array = []
	var done := {}
	for d: Dictionary in squads:
		if not d.has("target"):
			continue
		var a: int = d["id"]
		var b: int = d["target"]
		if b < 0 or b == a or not visible.has(b):
			continue
		var key := Vector2i(mini(a, b), maxi(a, b))
		if done.has(key):
			continue
		done[key] = true
		out.append({"a": a, "b": b, "facts": SquadRelation.facts(state, view, a, b)})
	return out


## Fire pairs for the full-view squads: each against every visible enemy it
## engages or can reach (centre distance within its reach). Bounded by the
## live squads that are near each other, not all pairs.
static func _fire(state: BattleState, live: Array[int], full: Dictionary) -> Array:
	var sq := state.squads
	var out: Array = []
	for a in live:
		var aid := sq.id_at(a)
		if not full.has(aid):
			continue
		for b in live:
			if sq.player[b] == sq.player[a]:
				continue
			var bid := sq.id_at(b)
			var d := Fixed.distance(sq.cx[a], sq.cy[a], sq.cx[b], sq.cy[b])
			if sq.engaged[a] != bid and d > sq.reach[a]:
				continue
			out.append({"from": aid, "to": bid, "los": LineOfFire.check(state, a, b)})
	return out


## Shots, hits and casualties of the last RECENT_BEATS beats (0.3 s) from the turn
## log. An event is left out when any squad it names is unseen.
static func _recent(state: BattleState, visible: Dictionary, all_seeing: bool) -> Dictionary:
	var shots: Array = []
	var hits: Array = []
	var casualties: Array = []
	var since := state.tick - recent_ticks(state.rules)
	for e in state.turn_log:
		if e.tick < since:
			continue
		var d := e.data
		match e.type:
			&"squad_fired":
				if _shows(visible, all_seeing, [d["squad"], d["target"]]):
					shots.append({"tick": e.tick, "squad": d["squad"], "target": d["target"],
						"shots": d["shots"], "hits": d["hits"]})
			&"squad_damaged":
				if _shows(visible, all_seeing, [d["squad"], d["target"]]):
					hits.append({"tick": e.tick, "squad": d["squad"], "target": d["target"],
						"damage": d["damage"], "kills": d["kills"]})
			&"unit_killed":
				if _shows(visible, all_seeing, [d["squad"], d["by"]]):
					casualties.append({"tick": e.tick, "unit": d["unit"], "squad": d["squad"], "by": d["by"]})
	return {"shots": shots, "hits": hits, "casualties": casualties}


static func _shows(visible: Dictionary, all_seeing: bool, ids: Array) -> bool:
	if all_seeing:
		return true
	for id in ids:
		if int(id) >= 0 and not visible.has(id):
			return false
	return true


## Longest weapon range among each squad's living units (squad ID -> fixed).
static func _ranges(state: BattleState) -> Dictionary:
	var u := state.units
	var out := {}
	for row in u.count():
		var w := u.weapon[row]
		if w < 0:
			continue
		var sid := u.squad[row]
		var r := state.rules.wp_range[w]
		if r > int(out.get(sid, 0)):
			out[sid] = r
	return out


## RECENT_BEATS in ticks of `r`.
static func recent_ticks(r: BattleRules) -> int:
	return RECENT_BEATS * r.beat_ticks
