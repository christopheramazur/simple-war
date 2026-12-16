class_name ArenaField
extends RefCounted
## The battle field's element rules (arena 04 §2.7-§2.9; sw-l1su.23, .24,
## .29). Battle rules any battle can use through data, not arena code paths:
##
## - **Weather** (G10): a field record in BattleState.field (hashed and saved
##   only once a battle has weather). A scenario's `weather` plan gives the
##   start and a repeating schedule; the set_weather op queues a change.
##   Weather changes only at a turn boundary (R2.7.1). While a weather lasts,
##   every squad on the field holds its bundle (its modifiers, such as
##   squad.power_pct.<element>, sight and concealment, and its periodic
##   damage), held with source -1 and ended when the weather ends.
## - **Feature bundles** (G11; hazards, wet ground): a squad whose centre
##   stands on a feature with a `bundle` holds it, applied on stepping on (so
##   a hazard's "apply" damage lands once) and refreshed each tick it stays.
## - **Element reactions** (G13, 11 §3a): `element_reaction` rules, in ID
##   order, run when a depth-0 hit of their element lands on a creature
##   (react): placed terrain changes (ember on grass burns, tide on burning
##   steams) and conduction through wet ground (a derived hit at depth 1,
##   which does not react again). The derived hit is held in the field record
##   (K_PENDING) and queued at the start of the next tick (04 R2.9.5), never
##   drained in the tick of the hit that caused it.

## Battle field record keys.
const K_WEATHER := "weather"   # index in rules.weather_ids, -1 none
const K_UNTIL := "until"       # the last turn it lasts
const K_STEP := "step"         # schedule position
const K_NEXT := "next"         # queued [index, turns] from set_weather
const K_PENDING := "pending"   # derived hits [due tick, by, unit, squad, amount, dtype] (conduction)


## Compiles weather templates, the scenario's weather plan, feature bundles
## and element reactions into the rules. After the bundles and features.
static func compile(r: BattleRules, t: TemplateTable, sc: Dictionary) -> void:
	var ids := PackedStringArray()
	for tid in t.ids():
		if not t.is_abstract(tid) and t.kind_of(tid) == "weather":
			ids.append(tid)
	ids = t.compile_order(ids)
	r.weather_ids = ids
	r.weather_bundle = PackedInt64Array()
	r.weather_turns = PackedInt64Array()
	for tid in ids:
		var v := t.values_of(tid)
		var b := r.fx.index_of(str(v.get("bundle", "")))
		if v.has("bundle") and b < 0:
			r.errors.append("weather '%s': unknown bundle '%s'" % [tid, v["bundle"]])
		r.weather_bundle.append(b)
		r.weather_turns.append(int(v.get("turns", 3)))
	var plan: Dictionary = sc.get("weather", {})
	r.weather_start = -1
	r.weather_schedule = []
	if not plan.is_empty():
		r.weather_start = ids.find(str(plan.get("start", "")))
		if plan.has("start") and r.weather_start < 0:
			r.errors.append("scenario weather: unknown start '%s'" % plan["start"])
		r.weather_start_turns = int(plan.get("start_turns", r.weather_turns[r.weather_start] if r.weather_start >= 0 else 1))
		for step: Dictionary in plan.get("schedule", []):
			var w := ids.find(str(step["weather"]))
			if w < 0 and str(step["weather"]) != "clear":
				r.errors.append("scenario weather: unknown weather '%s'" % step["weather"])
			r.weather_schedule.append([w, int(step["turns"])])
	# Feature bundles.
	r.f_bundle = PackedInt64Array()
	r.f_bundle.resize(r.feature_ids.size())
	r.f_bundle.fill(-1)
	r.f_bundles_any = false
	for fi in r.feature_ids.size():
		var fv := t.values_of(r.feature_ids[fi]) if t.has(r.feature_ids[fi]) else {}
		if fv.has("bundle"):
			r.f_bundle[fi] = r.fx.index_of(str(fv["bundle"]))
			if r.f_bundle[fi] < 0:
				r.errors.append("feature '%s': unknown bundle '%s'" % [r.feature_ids[fi], fv["bundle"]])
			else:
				r.f_bundles_any = true
	# Element reactions.
	var rids := PackedStringArray()
	for tid in t.ids():
		if not t.is_abstract(tid) and t.kind_of(tid) == "element_reaction":
			rids.append(tid)
	rids.sort()
	r.reactions = []
	for tid in rids:
		var v := t.values_of(tid)
		var on := PackedInt64Array()
		for f: String in v["on"]:
			on.append(r.feature_ids.find(f))
		var rx := {"id": tid, "dtype": r.damage_types.find(str(v["element"])), "on": on, "do": str(v["do"]),
			"becomes": r.feature_ids.find(str(v.get("becomes", ""))), "life": int(v.get("lifetime_turns", 0)),
			"within": DataSchema.to_fixed(v.get("within_m", 0)), "pct": int(v.get("pct", 50))}
		if rx["do"] == "replace" and rx["becomes"] < 0:
			r.errors.append("element_reaction '%s': replace needs becomes" % tid)
		r.reactions.append(rx)


## Each tick, first in the effects phase (EffectSystem): starts the plan's
## weather on the first tick, keeps the weather bundle on every squad on the
## field, and applies feature bundles under squads.
static func tick(state: BattleState) -> void:
	var r := state.rules
	if r.weather_start >= 0 and not state.field.has(K_WEATHER):
		state.field = {K_WEATHER: r.weather_start, K_UNTIL: r.weather_start_turns, K_STEP: -1}
		_announce(state)
	if state.field.has(K_PENDING):
		_flush_pending(state)
	if not state.field.is_empty():
		_hold_weather(state)
	if r.f_bundles_any:
		_feature_bundles(state)


## Queues a weather change (the set_weather op, a trigger): it starts at the
## next turn boundary and lasts `turns` (0: the weather's own).
static func set_weather(state: BattleState, weather_id: String, turns: int) -> void:
	var w := state.rules.weather_ids.find(weather_id)
	if w < 0 and weather_id != "clear":
		return
	var f := state.field.duplicate()
	if not f.has(K_WEATHER):
		f[K_WEATHER] = -1
		f[K_UNTIL] = 0
		f[K_STEP] = -1
	f[K_NEXT] = [w, turns if turns > 0 else (state.rules.weather_turns[w] if w >= 0 else 1)]
	state.field = f


## The weather now: its index in rules.weather_ids, or -1.
static func weather(state: BattleState) -> int:
	return int(state.field.get(K_WEATHER, -1))


## Turn boundary (TurnResolution, after the turn count moves on; R2.7.1): a
## queued change starts; else a weather past its last turn gives way to the
## schedule's next step (repeating), or to clear.
static func turn_end(state: BattleState) -> void:
	if state.field.is_empty():
		return
	var r := state.rules
	var f := state.field.duplicate()
	var planning := state.turn + 1
	if f.has(K_NEXT):
		var nx: Array = f[K_NEXT]
		f.erase(K_NEXT)
		f[K_WEATHER] = int(nx[0])
		f[K_UNTIL] = state.turn + int(nx[1])
	elif int(f.get(K_WEATHER, -1)) >= 0 and planning > int(f[K_UNTIL]):
		if r.weather_schedule.is_empty():
			f[K_WEATHER] = -1
		else:
			var step := (int(f[K_STEP]) + 1) % r.weather_schedule.size()
			f[K_STEP] = step
			f[K_WEATHER] = int(r.weather_schedule[step][0])
			f[K_UNTIL] = state.turn + int(r.weather_schedule[step][1])
	else:
		return
	state.field = f
	_announce(state)


static func _announce(state: BattleState) -> void:
	var w := weather(state)
	state.events.push(&"weather", {"weather": state.rules.weather_ids[w] if w >= 0 else "clear",
		"until_turn": int(state.field.get(K_UNTIL, 0))}, state.tick)


## Every squad on the field holds the current weather's bundle; instances of
## other weather bundles (held with source -1) end.
static func _hold_weather(state: BattleState) -> void:
	var r := state.rules
	var w := weather(state)
	var want := r.weather_bundle[w] if w >= 0 else -1
	var fx := state.effects
	var drop := PackedInt64Array()
	var held := {}
	for row in fx.count():
		var b := fx.bundle[row]
		if fx.source[row] != -1 or not r.weather_bundle.has(b):
			continue
		var hr := state.squads.row_of(fx.holder_squad[row])
		if b != want or hr < 0 or not state.squads.is_active(hr):
			drop.append(fx.id_at(row))
		else:
			held[fx.holder_squad[row]] = true
	drop.sort()
	for eid in drop:
		Effects.remove(state, eid, false)
	if want < 0:
		return
	var sq: BattleSquads = state.squads
	for srow in sq.count():
		if sq.is_active(srow) and not held.has(sq.id_at(srow)):
			Effects.apply(state, want, sq.id_at(srow))


## A squad whose centre stands on a feature with a bundle holds it (apply, or
## refresh). Rows in order.
static func _feature_bundles(state: BattleState) -> void:
	var r := state.rules
	var sq: BattleSquads = state.squads
	for srow in sq.count():
		if not sq.is_active(srow) or sq.alive[srow] <= 0:
			continue
		var b := r.f_bundle[r.feature_at(sq.cx[srow], sq.cy[srow])]
		if b >= 0:
			Effects.apply(state, b, sq.id_at(srow))


## Element reactions for one landed hit (HealthSystem, depth 0, dealt > 0):
## a hit of `dtype` dealing `dealt` (fixed) on unit row `victim` of squad row
## `trow`, from squad `by_squad`.
static func react(state: BattleState, victim: int, trow: int, by_squad: int, dtype: int, dealt: int) -> void:
	var r := state.rules
	if r.reactions.is_empty():
		return
	var u: BattleUnits = state.units
	var vx := u.x[victim]
	var vy := u.y[victim]
	for rx: Dictionary in r.reactions:
		if rx["dtype"] != dtype:
			continue
		var on: PackedInt64Array = rx["on"]
		match String(rx["do"]):
			"replace", "clear":
				for cell in _cells_near(r, vx, vy, rx["within"]):
					if not on.has(state.effective_feature(cell)):
						continue
					if rx["do"] == "clear":
						state.clear_terrain(cell)
					else:
						var under: int = (state.terrain_overlay[cell] as Array)[2] if state.terrain_overlay.has(cell) else r.terrain[cell]
						var life: int = rx["life"]
						state.set_terrain(cell, state.terrain_epoch + 1, rx["becomes"], under, r.f_hp[rx["becomes"]],
								state.tick + life * r.ticks_per_turn if life > 0 else -1)
					state.events.push(&"element_reaction", {"rule": rx["id"], "cell": cell}, state.tick)
			"conduct":
				if not on.has(r.feature_at(vx, vy)):
					continue
				var part := Fixed.round_div(dealt * int(rx["pct"]), 100)
				if part <= 0:
					continue
				for urow in u.count():
					if urow == victim or u.hp[urow] <= 0 or not r.ut_matchup.has(u.tmpl[urow]):
						continue
					if Fixed.distance(vx, vy, u.x[urow], u.y[urow]) > rx["within"] or not on.has(r.feature_at(u.x[urow], u.y[urow])):
						continue
					_hold_hit(state, [state.tick + 1, by_squad, u.id_at(urow), u.squad[urow], part, dtype])
					state.events.push(&"element_reaction", {"rule": rx["id"], "unit": u.id_at(urow)}, state.tick)


## Holds a derived hit for its due tick (04 R2.9.5) in the field record, so
## it is saved and hashed with the battle.
static func _hold_hit(state: BattleState, hit: Array) -> void:
	var f := state.field.duplicate()
	var pending: Array = (f.get(K_PENDING, []) as Array).duplicate()
	pending.append(hit)
	f[K_PENDING] = pending
	state.field = f


## Queues every held hit that is due (in the order held) at depth 1 and
## unavoidable; a unit gone by then takes nothing.
static func _flush_pending(state: BattleState) -> void:
	var f := state.field.duplicate()
	var keep := []
	for hit: Array in f[K_PENDING]:
		if int(hit[0]) > state.tick:
			keep.append(hit)
			continue
		var urow := state.units.row_of(int(hit[2]))
		if urow >= 0 and state.units.hp[urow] > 0:
			Health.queue(state, -1, int(hit[1]), int(hit[2]), int(hit[3]), int(hit[4]), int(hit[5]), 1, Health.F_UNAVOIDABLE)
	if keep.is_empty():
		f.erase(K_PENDING)
	else:
		f[K_PENDING] = keep
	state.field = f


## Cell indices whose centre is within `within` (fixed) of (x, y): the cell
## under the point when within is 0. Row-major order.
static func _cells_near(r: BattleRules, x: int, y: int, within: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var cx := clampi(Fixed.to_int_floor(x), 0, r.width - 1)
	var cy := clampi(Fixed.to_int_floor(y), 0, r.height - 1)
	if within <= 0:
		out.append(cy * r.width + cx)
		return out
	var reach := Fixed.to_int_floor(within) + 1
	for yy in range(maxi(cy - reach, 0), mini(cy + reach, r.height - 1) + 1):
		for xx in range(maxi(cx - reach, 0), mini(cx + reach, r.width - 1) + 1):
			if Fixed.distance(x, y, Fixed.from_int(xx) + Fixed.ONE / 2, Fixed.from_int(yy) + Fixed.ONE / 2) <= within:
				out.append(yy * r.width + xx)
	return out
