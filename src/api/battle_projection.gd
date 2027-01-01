class_name BattleProjection
extends RefCounted
## What a battle shows to a perspective at a moment (GDD 04 §4.4 "One
## projection, every perspective", sw-45su.4). Live play, turn playback,
## replays, the capture tools and the workshop all read a battle through
## here; nothing else filters squads, units, events or effects by fog.
##
##   observe  the whole view of one state: live (BattleSession.observe,
##            OverworldSession.observe_battle) and, on the state a recorded
##            frame shows (BattleCursor), the moment during playback.
##   frame    one tick recorded, unfiltered (FRAME_STRIDE ints per unit).
##   entry    a recorded turn or run as a perspective saw it: what moves and
##            fires on every tick, cheap enough to build for a whole turn.
## The fog (BattleSight, Perspective.sight), what is shown in full
## (Perspective.full) and what an enemy's behaviour reveals
## (BattleActivity.squad_seen) are the same functions in all three;
## tests/api/test_view_parity.gd compares them tick by tick.

## Activity bits of observed units and frames (sw-aba).
const ACT_MOVING: int = 1
const ACT_ATTACKING: int = 2
const ACT_RELOADING: int = 4

## Ints per unit in a recorded frame: ID, squad, player, x, y, squad facing,
## seen_by, template, HP, max HP, activity (ACT_* bits), hold-fire reason
## (BattleActivity.Hold), squad activity as its owner knows it
## (BattleActivity.squad), reload left, cooldown left, ammo (sw-ll4.27.2),
## squad activity as an enemy sees it (BattleActivity.squad_seen).
const FRAME_STRIDE: int = 17


# --- one state ------------------------------------------------------------------

## What `of_view` (a Perspective, or a player's ID) knows of `state`, without
## the clock. Every squad it sees, its own in full ("full": true; also off
## the field, "on_field": false) and others by their behaviour; their units;
## zones, scores and terrain (public); this turn's events and the lasting
## effects that involve what it sees. `allies`: a one-player view's allies.
## Full squads carry "fire" ({enemy id: "shot" | "blocked"}, enemies within
## reach: LineOfFire) and "sees" (enemy ids in their own sight; other visible
## enemies are spotted by allies), when `lines` asks for them: they cost a
## line of fire per pair, and playback does not draw them.
## "player" is the one player looking, or Perspective.NO_PLAYER.
## "fog" is what the one player looking knows of the ground (FogSide.shown;
## {} without fog), and all of the above is worked out on that ground.
static func observe(state: BattleState, of_view: Variant, allies: PackedInt64Array = PackedInt64Array(), lines: bool = true) -> Dictionary:
	var view := Perspective.of(of_view)
	return KnownGround.as_seen(state, view, _observe.bind(state, view, allies, lines))


static func _observe(state: BattleState, view: Perspective, allies: PackedInt64Array, lines: bool) -> Dictionary:
	var fog := fog_of(state, view)
	var rules := state.rules
	var sq := state.squads
	var looking := view.mask(state.players)
	var sight := {}  # squad ID -> the lookers who see it (BattleSight)
	for row in sq.count():
		var s := BattleSight.of(state, view, looking, row, allies)
		if s != 0:
			sight[sq.id_at(row)] = s
	var squads := []
	var by_id := {}
	for row in sq.count():
		var sid := sq.id_at(row)
		if not sight.has(sid):
			continue
		var d := _squad(state, row)
		if view.full(sq.player[row]):
			_add_full(state, row, d)
		else:
			d["activity"] = BattleActivity.squad_seen(state, row)
			# Whom it shoots at shows while it fires, to whoever sees both.
			var trow := sq.row_of(sq.engaged[row])
			if d["activity"] == BattleActivity.Squad.ENGAGED and trow >= 0 and sq.is_active(trow) \
					and _together(sight, sid, sq.engaged[row]):
				d["target"] = sq.engaged[row]
		by_id[sid] = d
		squads.append(d)
	var units := _units(state, by_id)
	if lines:
		_add_lines(state, sight, by_id)
	var scores := {}
	for p in state.players:
		scores[p] = {"influence": state.influence[p], "value": state.value_score[p]}
	var handlers := {}
	for p: int in state.players:
		if view.full(p):
			handlers[p] = _handler_pools(state, p)
	var events := []
	for e in state.turn_log:
		if event_visible(e, view, state.players, sight) and _ground_known(e.type, e.data, view, state, fog):
			events.append(e.to_dict())
	return {
		"player": view.player, "perspective": view.key(), "turn": state.turn + 1,
		# Public: the battle AI counts the turns left (sw-v6e2).
		"turn_limit": rules.turn_limit,
		"width": rules.width, "height": rules.height,
		"squads": squads, "units": units, "zones": _zones(state), "scores": scores, "events": events,
		# The viewer's handler pools (sw-l1su.3, 02 G-4), shared by its
		# squads; "handlers" has every player's that the perspective shows.
		"handler_pools": handlers.get(view.player, {}), "handlers": handlers,
		"result": state.result.duplicate(true),
		"deploying": state.deploying, "areas": deploy_areas(state), "area": deploy_area_of(state, view),
		# Creature Arena team cards (ArenaPreview.cards; [] without teams).
		"previewing": state.previewing, "teams": ArenaPreview.cards(state, view) if not rules.teams.is_empty() else [],
		# What lasts (sw-l1su.94; BattleOngoing samples): effects on the squads
		# the view sees, and the runtime terrain (public).
		"ongoing": BattleOngoing.filter_effects(BattleOngoing.sample_effects(state), sight),
		"ground": BattleOngoing.filter_ground(BattleOngoing.sample_ground(state), fog, rules.width),
		"fog": fog,
		# Wind-ups (a public tell, sw-l1su.116) and melee holds (sw-l1su.114)
		# of the squads the view sees.
		"readying": BattleOngoing.filter_rows(BattleOngoing.sample_readying(state), BattleOngoing.READY_STRIDE, sight),
		"melee": BattleOngoing.filter_rows(BattleOngoing.sample_melee(state), BattleOngoing.MELEE_STRIDE, sight),
		"weather": BattleOngoing.sample_weather(state),
		"arriving": BattleOngoing.filter_arriving(BattleOngoing.sample_arriving(state), view),
	}


## What anyone who sees the squad knows of it. A seen enemy's HP is public to
## its opponents (GDD 02 §2.6; arena 03 gap G12).
static func _squad(state: BattleState, row: int) -> Dictionary:
	var rules := state.rules
	var sq := state.squads
	var t := sq.tmpl[row]
	return {
		"id": sq.id_at(row), "player": sq.player[row], "template": rules.squad_ids[t],
		"x": sq.cx[row], "y": sq.cy[row], "alive": sq.alive[row],
		"destroyed": sq.destroyed[row] == 1, "withdrawn": sq.withdrawn[row] == 1, "on_field": sq.is_active(row),
		"name": rules.sq_names[t], "size": rules.sq_members[t].size(),
		"facing": sq.facing[row], "range": 0, "sight": rules.sq_sight[t],
		"hp_lost": sq.hp_lost[row], "hp_max": sq.hp_max[row], "full": false,
	}


## What only the squad's side knows: its real activity, order, target, pools
## and abilities.
static func _add_full(state: BattleState, row: int, d: Dictionary) -> void:
	var rules := state.rules
	var sq := state.squads
	var sid := sq.id_at(row)
	d["full"] = true
	d["activity"] = BattleActivity.squad(state, row)
	d["target"] = sq.engaged[row]
	d["order"] = BattleOrders.order_name(state, row)
	d["engaged"] = sq.engaged[row]
	d["locked"] = state.pinned.has(sid)  # the scenario places it (BattleDeploy)
	d["abilities"] = Abilities.view(state, sid)
	var pools := {}
	for p in 5:
		pools[DataSchema.SIMPL[p]] = _pool(state, row, p)
	# Registry pools the squad keeps (sw-l1su.3): value, capacity, ledger.
	for p in rules.pools_squad:
		pools[rules.pool_ids[p]] = _pool(state, row, p)
	d["pools"] = pools
	# The compiled band floors (read-only), so pool meters can place
	# their threshold ticks without owning the thresholds (sw-1jy.3).
	d["band_floor_pct"] = Array(rules.band_floor_pct)


## A pool of the squad, with its net flow per source over the battle (sw-1jy.6).
static func _pool(state: BattleState, row: int, p: int) -> Dictionary:
	return {"value": Pools.value(state, row, p), "capacity": Pools.capacity(state, row, p),
		"band": DataSchema.BANDS[Pools.band(state, row, p)], "ledger": state.ledger_of(state.squads.id_at(row), p)}


static func _handler_pools(state: BattleState, player: int) -> Dictionary:
	var out := {}
	for p in state.rules.pools_handler:
		out[state.rules.pool_ids[p]] = {"value": Pools.handler_value(state, player, p),
			"capacity": Pools.handler_capacity(state, player, p), "ledger": state.ledger_of_player(player, p)}
	return out


## The units of the shown squads (`by_id`), with the weapon report for full
## ones. Also sets each squad's "range": its longest weapon's among them.
## "fired" (sw-ckf4): the unit fired on the last completed tick, from the
## sim's own fire record (fired_tick), so only a unit that fired is true. It
## is per shown unit, for every viewer: an enemy's fire shows as its squad's
## behaviour already, and this says which of its units shot.
static func _units(state: BattleState, by_id: Dictionary) -> Array:
	var rules := state.rules
	var u := state.units
	var out := []
	for row in u.count():
		if not by_id.has(u.squad[row]):
			continue
		var d: Dictionary = by_id[u.squad[row]]
		var ut := u.tmpl[row]
		var ud := {"id": u.id_at(row), "squad": u.squad[row], "x": u.x[row], "y": u.y[row], "hp": u.hp[row],
			"hp_max": u.hp_max[row], "tmpl": rules.unit_ids[ut] if ut >= 0 and ut < rules.unit_ids.size() else "",
			"body": rules.ut_body[ut] if ut >= 0 and ut < rules.ut_body.size() else 0,
			"acts": unit_acts(state, row),
			"fired": BattleActivity.fired_last_tick(u.fired_tick[row], state.tick)}
		if d["full"]:
			ud.merge(BattleActivity.unit_report(state, row))
		if rules.has_plans and rules.ut_plan[ut] != null:
			ud["parts"] = parts(state, row)
		out.append(ud)
		var w := u.weapon[row]
		if w >= 0 and rules.wp_range[w] > d["range"]:
			d["range"] = rules.wp_range[w]
	return out


## What there is of a unit's body besides the sprite at its place (BodyPlan):
## per part x, y and size in metres, and 1 where it blocks the way. A body that
## blocks nobody is a part itself.
static func parts(state: BattleState, row: int) -> PackedVector4Array:
	var out := PackedVector4Array()
	var t := state.units.tmpl[row]
	var plan := state.rules.ut_plan[t]
	var one := float(Fixed.ONE)
	if plan == null:
		return out
	var solid := 1.0 if plan.solid else 0.0
	if not plan.solid:
		out.append(Vector4(state.units.x[row] / one, state.units.y[row] / one, state.rules.ut_foot[t] / one, 0.0))
	var at := UnitBodies.points(state, row)
	for i in plan.count():
		out.append(Vector4(at[2 * i] / one, at[2 * i + 1] / one, plan.sizes[i] / one, solid))
	return out


## What each full squad can do about every enemy its own side sees
## (sw-kys.7): "fire" and "sees" (see observe).
static func _add_lines(state: BattleState, sight: Dictionary, by_id: Dictionary) -> void:
	var sq := state.squads
	for row in sq.count():
		var d: Dictionary = by_id.get(sq.id_at(row), {})
		if d.is_empty() or not d["full"] or not sq.is_active(row) or sq.alive[row] == 0:
			continue
		var fire := {}
		var sees := []
		var side := BattleSquads.bit(sq.player[row])
		for t in sq.count():
			var tid := sq.id_at(t)
			if sq.player[t] == sq.player[row] or not sq.is_active(t) or int(sight.get(tid, 0)) & side == 0:
				continue
			match LineOfFire.check(state, row, t):
				LineOfFire.SHOT:
					fire[tid] = "shot"
				LineOfFire.BLOCKED:
					fire[tid] = "blocked"
			if LineOfFire.own_sight(state, row, t):
				sees.append(tid)
		d["fire"] = fire
		d["sees"] = sees


static func _zones(state: BattleState) -> Array:
	var rules := state.rules
	var out := []
	for z in rules.zone_ids.size():
		out.append({"id": rules.zone_ids[z], "name": rules.zn_names[z], "x": rules.zn_x[z], "y": rules.zn_y[z], "radius": rules.zn_radius[z],
			"owner": state.zone_owner[z], "amount": state.zone_amount[z], "threshold": rules.zn_threshold[z],
			"locked": state.zone_locked.size() > z and state.zone_locked[z] == 1})
	return out


## Every side's deployment area (public scenario data): [{player, facing,
## deploy: [x, y, w, h]}].
static func deploy_areas(state: BattleState) -> Array:
	var out := []
	for side: Dictionary in state.rules.sides:
		out.append({"player": int(side["player"]), "facing": int(side["facing"]),
			"deploy": Array(side["deploy"] as PackedInt64Array)})
	return out


## The looking player's own deployment area [x, y, w, h] ([] for the other
## perspectives and players with no side in the battle).
static func deploy_area_of(state: BattleState, view: Perspective) -> Array:
	return Array(BattleDeploy.area(state, view.player)) if view.is_player() else []


## A unit's activity bits: moving this tick, attacking (fired on the last
## completed tick or waiting out its cooldown) and reloading. The fire pass
## stamps fired_tick with the tick it ran in, and end_tick advances the tick
## after it, so "fired" is fired_tick == tick - 1 (sw-ckf4; it was == tick,
## which never held between ticks, so ACT_ATTACKING meant cooldown only).
static func unit_acts(st: BattleState, row: int) -> int:
	var u := st.units
	var a := 0
	if u.moving[row] == 1:
		a |= ACT_MOVING
	if u.reload[row] > 0:
		a |= ACT_RELOADING
	elif u.cooldown[row] > 0 or BattleActivity.fired_last_tick(u.fired_tick[row], st.tick):
		a |= ACT_ATTACKING
	return a


## Whether `view` is told of event `e`: everything when omniscient; else
## public events, messages and reveals meant for a looking player, and what
## names a squad in `sight` (squad ID -> BattleSight bits).
static func event_visible(e: SimEvent, view: Perspective, players: Variant, sight: Dictionary) -> bool:
	if view.is_omniscient():
		return true
	var d := e.data
	if e.type == &"trigger_message":
		return d["to"] == 0 or view.viewers(players).has(int(d["to"]))
	if d.has("player") and not d.has("squad"):
		return true
	if e.type == &"squad_blocked":  # an order's fate: its owner's alone
		return view.viewers(players).has(int(d["player"]))
	if e.type in [&"squad_revealed", &"squad_hidden"]:
		return view.viewers(players).has(int(d["player"])) and (sight.has(d["squad"]) or e.type == &"squad_hidden")
	for key in ["squad", "target", "by", "trigger"]:
		if d.has(key) and sight.has(d[key]):
			return true
	return false


## The fog as `view` has it (FogSide.shown, with the battle's "tick"): {} without fog, and for a view of
## more than one player.
static func fog_of(state: BattleState, view: Perspective) -> Dictionary:
	var s := KnownGround.side(state, view.player) if view.is_player() else null
	return s.shown(state.rules).merged({"tick": state.tick}) if s != null else {}


## Whether terrain event `type` is `view`'s to know: what its own squads did,
## and what happened to ground in sight.
static func _ground_known(type: StringName, d: Dictionary, view: Perspective, state: BattleState, fog: Dictionary) -> bool:
	if fog.is_empty() or not String(type).begins_with("terrain_"):
		return true
	var row := state.squads.row_of(int(d.get("squad", -1)))
	if row >= 0 and view.full(state.squads.player[row]):
		return true
	var w := state.rules.width
	if d.has("cell"):
		return FogSide.state_at(fog, int(d["cell"]) % w, int(d["cell"]) / w) == FogSide.IN_SIGHT
	return d.has("x") and FogSide.state_at(fog, int(d["x"]), int(d["y"])) == FogSide.IN_SIGHT


# --- recorded turns ---------------------------------------------------------------

## One tick of `st` for a record (FRAME_STRIDE ints per unit of every squad
## on the field); unfiltered and read-only.
static func frame(st: BattleState) -> PackedInt64Array:
	var u := st.units
	var sq := st.squads
	var f := PackedInt64Array()
	for row in u.count():
		var srow := sq.row_of(u.squad[row])
		if srow < 0 or not sq.is_active(srow):
			continue
		f.append_array(PackedInt64Array([u.id_at(row), u.squad[row], sq.player[srow], u.x[row], u.y[row], sq.facing[srow], sq.seen_by[srow],
			u.tmpl[row], u.hp[row], u.hp_max[row], unit_acts(st, row),
			BattleActivity.hold(st, row), BattleActivity.squad(st, srow), u.reload[row], u.cooldown[row], u.ammo[row],
			BattleActivity.squad_seen(st, srow)]))
	return f


## Every squad's owner (squad ID -> player), on the field or not: a record's
## "owners", so a side's own squads stay known to it while off the field.
static func owners(st: BattleState) -> Dictionary:
	var out := {}
	for row in st.squads.count():
		out[st.squads.id_at(row)] = st.squads.player[row]
	return out


## One recorded turn (OverworldSession.record_turn) or run (WorkshopRun) as
## `of_view` saw it. `rec` is a BattleRecord's, unfiltered. The entry:
## {"rules" (BattleRules), "width", "height", "player", "perspective",
## "all_seeing" (omniscient),
## "frames": one Dictionary per tick (the first is the start), squad ID ->
## {"player", "facing", "ids": unit IDs, "units": their points in metres,
## "tmpls": unit template IDs, "body": their body sizes in metres
## (BattleRules.ut_body), "hp": HP fractions (0..1), "acts": ACT_* bits,
## "activity": BattleActivity.Squad code, "parts": unit ID -> parts() of it
## (bodies of several parts only)}; squads shown in full also have per
## unit "holds" (BattleActivity.Hold), "reload", "cooldown", "ammo",
## "volleys": [[frame, shooter unit, victim unit, hit, covered]] every shot where one
## saw both units, landing (or passing) at that frame, "hits": [[frame,
## victim unit, damage (fixed), by unit]] every hit on a unit it saw,
## "flights" whose shooter it saw, or its own (BattleRecord),
## "abilities" used by or on a squad it saw,
## "marks" naming one, and the samples of BattleOngoing.FRAME_KEYS}. In the
## fog "rules" hold the ground as the player knew it at the end, and "fog" has
## what it had seen by each frame (FogSide.shown).
static func entry(rec: Dictionary, of_view: Variant) -> Dictionary:
	var view := Perspective.of(of_view)
	var looking := view.mask(rec["players"])
	var known: Dictionary = rec.get("known", {}) if view.is_player() else {}
	var r: BattleRules = known.get(view.player, rec["rules"])
	var frames := []
	var unit_sight := []  # per frame: unit ID -> the lookers who see it
	var squad_sight := []  # per frame: squad ID -> the same; own squads always
	var mine := {}
	var owner_of: Dictionary = rec.get("owners", {})
	for sid: int in owner_of:
		if view.full(owner_of[sid]):
			mine[sid] = Perspective.sight(looking, owner_of[sid], 0)
	var bodies: Array = rec.get("parts", [])
	for f: PackedInt64Array in rec["frames"]:
		var body: Dictionary = bodies[frames.size()] if frames.size() < bodies.size() else {}
		var squads := {}
		var units := {}
		var seen := mine.duplicate()
		# A squad's units mostly follow each other: its sight is worked out once.
		var sid := -1
		var s := 0
		var full := false
		for o in range(0, f.size(), FRAME_STRIDE):
			var owner := f[o + 2]
			if f[o + 1] != sid:
				sid = f[o + 1]
				s = Perspective.sight(looking, owner, f[o + 6])
				full = view.full(owner)
			if s == 0:
				continue
			if not squads.has(sid):
				seen[sid] = s
				var made := {"player": owner, "facing": f[o + 5], "ids": [], "units": [], "tmpls": [], "body": [], "hp": [], "acts": [],
					"activity": f[o + 12] if full else f[o + 16]}
				if full:
					made.merge({"holds": [], "reload": [], "cooldown": [], "ammo": []})
				squads[sid] = made
			var d: Dictionary = squads[sid]
			(d["ids"] as Array).append(f[o])
			if body.has(f[o]):
				(d.get_or_add("parts", {}) as Dictionary)[f[o]] = body[f[o]]
			(d["units"] as Array).append(Vector2(f[o + 3], f[o + 4]) / float(Fixed.ONE))
			var t := f[o + 7]
			(d["tmpls"] as Array).append(r.unit_ids[t] if t >= 0 and t < r.unit_ids.size() else "")
			(d["body"] as Array).append(float(r.ut_body[t]) / Fixed.ONE if t >= 0 and t < r.ut_body.size() else 0.0)
			(d["hp"] as Array).append(clampf(float(f[o + 8]) / maxf(float(f[o + 9]), 1.0), 0.0, 1.0))
			(d["acts"] as Array).append(f[o + 10])
			if full:
				(d["holds"] as Array).append(f[o + 11])
				(d["reload"] as Array).append(f[o + 13])
				(d["cooldown"] as Array).append(f[o + 14])
				(d["ammo"] as Array).append(f[o + 15])
			units[f[o]] = s
		frames.append(squads)
		unit_sight.append(units)
		squad_sight.append(seen)
	var out := {"rules": r, "width": r.width, "height": r.height, "player": view.player, "perspective": view.key(),
		"all_seeing": view.is_omniscient(), "frames": frames,
		"grounds": (rec["known_grounds"] as Dictionary).get(view.player, []) if view.is_player() and rec.has("known_grounds") else rec.get("grounds", []), "weather": rec.get("weather", [])}
	# A shot is shown when both units were seen the tick before it (a victim
	# it killed is gone from the frame it lands in).
	out["volleys"] = (rec.get("volleys", []) as Array).filter(func(x: Array) -> bool:
		return _together(unit_sight[maxi(x[0] - 1, 0)], x[1], x[2]))
	out["hits"] = (rec.get("hits", []) as Array).filter(func(x: Array) -> bool:
		return (unit_sight[maxi(x[0] - 1, 0)] as Dictionary).has(x[1]))
	# Flights: its own, and those whose shooter it saw the tick before launch.
	out["flights"] = (rec.get("flights", []) as Array).filter(func(x: Array) -> bool:
		return view.is_omniscient() or view.full(x[11]) or (unit_sight[maxi(int(x[0]) - 1, 0)] as Dictionary).has(x[2]))
	out["abilities"] = (rec.get("abilities", []) as Array).filter(func(x: Array) -> bool:
		var at: Dictionary = squad_sight[x[0]]
		return view.is_omniscient() or at.has(x[1]) or at.has(x[3]))
	# Marks and what lasts (sw-l1su.94, .108, .113, .114, .116), on the squads
	# seen that frame. Runtime terrain and weather are public.
	out["marks"] = (rec.get("marks", []) as Array).filter(func(x: Array) -> bool:
		if x[1] == &"squad_blocked" and not view.full(int(x[2]["player"])):
			return false  # an order's fate: its owner's alone
		return view.is_omniscient() or BattleOngoing.mark_seen(x, squad_sight[x[0]]))
	# Facts (sw-iqz6.12): on the squads seen that frame or the one before (a
	# squad that falls is gone from the frame it falls in), the unseen named -1.
	var facts := []
	for x: Array in rec.get("facts", []):
		var f: int = clampi(int(x[0]), 0, squad_sight.size() - 1)
		var near: Dictionary = (squad_sight[f] as Dictionary).merged(squad_sight[maxi(f - 1, 0)])
		var seen := x if view.is_omniscient() else BattleOngoing.fact_seen(x, near)
		if not seen.is_empty():
			facts.append(seen)
	out["facts"] = facts
	out["ongoing"] = _per_frame(rec, "ongoing", func(smp: PackedInt64Array, i: int) -> PackedInt64Array:
		return BattleOngoing.filter_effects(smp, squad_sight[i]))
	# The fog of each frame, and the runtime terrain in sight in it.
	var fogs: Array = (rec.get("fog", []) as Array).map(func(of: Dictionary) -> Dictionary: return of.get(view.player, {})) if view.is_player() else []
	out["fog"] = fogs
	out["ticks"] = rec.get("ticks", PackedInt64Array())
	out["ground"] = _per_frame(rec, "ground", func(smp: PackedInt64Array, i: int) -> PackedInt64Array:
		return BattleOngoing.filter_ground(smp, fogs[i] if i < fogs.size() else {}, r.width))
	out["readying"] = _per_frame(rec, "readying", func(smp: PackedInt64Array, i: int) -> PackedInt64Array:
		return BattleOngoing.filter_rows(smp, BattleOngoing.READY_STRIDE, squad_sight[i]))
	out["melee"] = _per_frame(rec, "melee", func(smp: PackedInt64Array, i: int) -> PackedInt64Array:
		return BattleOngoing.filter_rows(smp, BattleOngoing.MELEE_STRIDE, squad_sight[i]))
	out["arriving"] = _per_frame(rec, "arriving", func(smp: PackedInt64Array, _i: int) -> PackedInt64Array:
		return BattleOngoing.filter_arriving(smp, view))
	return out


## Whether one looking player sees both `a` and `b` (`sight`: ID -> the
## lookers who see it).
static func _together(sight: Dictionary, a: int, b: int) -> bool:
	return int(sight.get(a, 0)) & int(sight.get(b, 0)) != 0


static func _per_frame(rec: Dictionary, key: String, cut: Callable) -> Array:
	var raw: Array = rec.get(key, [])
	var out := []
	for i in raw.size():
		out.append(cut.call(raw[i], i))
	return out
