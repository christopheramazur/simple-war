class_name UtilityOverworld
extends RefCounted
## The utility decision process for the overworld (GDD 05 §5.4, A2Q6). For
## each free commander it lists candidate orders, estimates the criteria
## each would lead to (SimCriteria's decision-time forms, adjusted by a quick
## model of the order's effect, no simulated lookahead), weighs them
## through the profile's mask, and takes the best gain per turn of travel.
## Staying put scores 0. Commanders never share a target.
##
## Candidates and their estimated effects:
##   - take: a known feature to capture (controllable, not ours) or a cache;
##     guarded ones need a battle against the guard (see fights below).
##     Landmarks made out from afar count, whoever turns out to hold them;
##   - convert: a known convertible hex we can pay for (it becomes ours);
##   - recruit: an own hex offering recruits, with the strongest squad we
##     can afford and the army has room for (spending Value, A2Q4);
##   - attack: a seen hostile commander or detachment, at its guessed
##     strength (enemy armies are never shown, R5Q9);
##   - explore: the nearest unexplored hexes (more fog revealed);
##   - every destination also changes the commander's safety.
## Search (sw-ip8.6): a commander with nothing worth doing while no enemy is
## in sight keeps looking: where an enemy was last seen (the newest contact,
## then the nearest), the nearest reachable unexplored hex, else a patrol to
## the farthest known hex. Exploration stops counting once its target share
## of the map is seen, so without this an AI that never meets the enemy
## stands still and an elimination skirmish can't end.
## Fights are estimated with Lanchester's square law between the
## commander's battleforce (what would fight) and the foe: the stronger side
## wins keeping sqrt(a² - b²); a lost fight defeats the commander and
## scatters its whole army. Winning against a commander adds half the
## outcome weight; losing our last commander subtracts the whole weight.
##
## Economy (sw-884.11): `economy(obs, session)` picks each owned producer's
## output (the squad worth most Value per turn of production, preferring ones
## we can afford; a running option is kept unless the best is twice as good or
## nothing has been invested) and sends its output along a supply line to the
## nearest own commander with room, keeping a line that still works. It also
## makes remote buys at owned features (OwnerBuys, sw-63wt.11).
##
## Params: outcome_weight (1.0), risk (1.0, multiplies guessed enemy
## strength), fight_margin (1.0, a guarded site is a target only when the
## battleforce exceeds its guard by this factor; sw-rji8), explore (6,
## unexplored hexes considered per commander), cache_scale (10, Value at
## which a cache counts half of the economy gain), search (1; 0 turns the
## search fallback off), buys (1; 0 turns the remote buys off). Reads only
## its player's observation, the public rules and session.path.

var player: int
var mask: SimCriteria.Mask
var fuzz := 0.0
var rng: SimRng
var outcome_weight := 1.0
var risk := 1.0
## How far the battleforce must outweigh a guard before the commander attacks
## it (sw-rji8). 1.0 is the Lanchester win line; a profile sets more.
var fight_margin := 1.0
var explore := 6
var cache_scale := 10.0
var search := true
## Set by ProfileController when its battles take reinforcements: fights are
## then estimated with the whole army (the reserves replace casualties)
## rather than the battleforce alone (sw-884.14).
var reinforcing := false
## Whether the economy makes remote buys at owned features (OwnerBuys).
var buys := true


func _init(player_id: int, mask_in: SimCriteria.Mask, params: Dictionary = {}, fuzz_in: float = 0.0, rng_in: SimRng = null) -> void:
	player = player_id
	mask = mask_in
	fuzz = fuzz_in
	rng = rng_in if rng_in != null else SimRng.new(player_id)
	outcome_weight = float(params.get("outcome_weight", outcome_weight))
	risk = float(params.get("risk", risk))
	fight_margin = float(params.get("fight_margin", fight_margin))
	explore = int(params.get("explore", explore))
	cache_scale = float(params.get("cache_scale", cache_scale))
	search = float(params.get("search", 1.0)) > 0.0
	buys = float(params.get("buys", 1.0)) > 0.0


func plan(obs: Dictionary, session: OverworldSession) -> Array:
	var r := session.rules
	var now := SimCriteria.overworld(obs, r)
	var w := mask.weights(SimCriteria.overworld_conditions(obs, r, mask.contact_turn))
	var base_u := SimCriteria.utility(now, w)
	var ctx := _context(obs, r)
	var out := []
	var busy := {}
	var mine := []
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == player and int(c["engagement"]) < 0:
			mine.append(c)
	mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	for c: Dictionary in mine:
		var scored := []
		for cand: Dictionary in _candidates(c, obs, r, ctx):
			if busy.has(cand["plot"]):
				continue
			var v := _predict(now, ctx, c, cand, r)
			var gain := SimCriteria.utility(v, w) - base_u + outcome_weight * float(cand.get("outcome", 0.0))
			scored.append([gain / _turns(c, int(cand["plot"]), r), cand])
		_add_fuzz(scored)
		scored.sort_custom(func(a: Array, b: Array) -> bool:
			return a[0] > b[0] or (a[0] == b[0] and int(a[1]["plot"]) < int(b[1]["plot"])))
		var chosen := false
		for s: Array in scored:
			if s[0] <= 0.0:
				break
			var cand: Dictionary = s[1]
			var o := _order(c, cand, session)
			if not o.is_empty():
				busy[cand["plot"]] = true
				out.append(o)
				chosen = true
				break
		if not chosen and search and (ctx["foes"] as Array).is_empty():
			var o := _search(c, obs, session, busy)
			if not o.is_empty():
				busy[o["route"][o["route"].size() - 1]] = true
				out.append(o)
	return out


## Production orders for owned producers: [{"feature", "output" (option
## index, optional), "commander" (supply line target, optional)}].
func economy(obs: Dictionary, session: OverworldSession) -> Array:
	var r := session.rules
	var production: Dictionary = obs.get("production", {})
	var lines: Dictionary = obs.get("supply_lines", {})
	var value := int(obs.get("value", 0))
	var cmds := []
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == player:
			cmds.append(c)
	var fids: Array = production.keys()
	fids.sort()
	var plots: Dictionary = obs["plots"]
	var out := []
	var seen := {}  # producing feature ID -> its observed feature, with "plot"
	for p: int in (plots if not fids.is_empty() else {}):
		for f: Dictionary in plots[p]["features"]:
			if production.has(int(f["id"])):
				seen[int(f["id"])] = f.duplicate()
				seen[int(f["id"])]["plot"] = p
	for fid: int in fids:
		var ft: Dictionary = seen.get(fid, {})
		if ft.is_empty() or int(ft["owner"]) != player:
			continue
		var o := {"feature": fid}
		var t := int(ft["tmpl"])
		var n := r.production_count(t)
		var cur := int((production[fid] as Dictionary)["output"])
		var best := -1
		var best_score := 0.0
		var cur_score := 0.0
		for i in n:
			var sc := _output_score(r, t, i, value)
			if i == cur:
				cur_score = sc
			if sc > best_score:
				best_score = sc
				best = i
		if best >= 0 and best != cur and (int((production[fid] as Dictionary)["progress"]) <= 0 or best_score >= 2.0 * cur_score):
			o["output"] = best
		var line: Dictionary = lines.get(fid, {})
		var target := -1
		var live := false
		for c: Dictionary in cmds:
			if not line.is_empty() and int(c["id"]) == int(line.get("commander", -1)):
				live = true
		if not live and not cmds.is_empty():
			var bd := 1 << 30
			for c: Dictionary in cmds:
				var d := Hex.plot_distance(int(c["plot"]), int(ft["plot"]), r.width)
				if d < bd:
					bd = d
					target = int(c["id"])
		if target >= 0:
			o["commander"] = target
		if o.size() > 1:
			out.append(o)
	if buys:
		for b: Dictionary in OwnerBuys.plan(obs, session.rules):
			out.append({"feature": b["feature"], "buy": b["option"]})
	return out


## Value of the squad an option makes per turn of production (0 for items;
## an option costing more than we hold is discounted to a tenth).
func _output_score(r: OverworldRules, t: int, i: int, value: int) -> float:
	var opts := r.hf_produces[t]
	var o := i * OverworldRules.PRODUCTION_STRIDE
	if opts[o] < 0:
		return 0.0
	var sc := float(r.sq_value[opts[o]]) / maxf(float(opts[o + 1]), 1.0)
	return sc if opts[o + 2] <= value else sc * 0.1


## Keeps looking for the enemy: the nearest reachable unexplored hex, else
## the farthest reachable known one (a patrol across the map).
func _search(c: Dictionary, obs: Dictionary, session: OverworldSession, busy: Dictionary) -> Dictionary:
	var r := session.rules
	var at := int(c["plot"])
	var plots: Dictionary = obs["plots"]
	var trail: Array = (obs.get("contacts", []) as Array).duplicate()
	trail.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka := [-int(a["turn"]), Hex.plot_distance(at, a["plot"], r.width), int(a["plot"])]
		var kb := [-int(b["turn"]), Hex.plot_distance(at, b["plot"], r.width), int(b["plot"])]
		return ka < kb)
	for t: Dictionary in trail:
		if t["kind"] == "commander" and not busy.has(t["plot"]):
			var o := _order(c, {"plot": t["plot"]}, session)
			if not o.is_empty():
				return o
	for p in _frontier(at, plots, r, 12, busy):
		var o := _order(c, {"plot": p}, session)
		if not o.is_empty():
			return o
	# Farthest first, then by plot: as one integer each, so the sort is native.
	var n := r.plot_count()
	var known := PackedInt64Array()
	for p: int in plots:
		if p != at and not busy.has(p):
			known.append((n - Hex.plot_distance(at, p, r.width)) * n + p)
	known.sort()
	for i in mini(known.size(), 12):
		var o := _order(c, {"plot": known[i] % n}, session)
		if not o.is_empty():
			return o
	return {}


## The `most` unexplored plots nearest to `at` (ties by plot index), leaving
## out `busy` ones: searched ring by ring, so a large map costs no more than
## a small one.
static func _frontier(at: int, plots: Dictionary, r: OverworldRules, most: int, busy: Dictionary = {}) -> PackedInt64Array:
	var out := PackedInt64Array()
	var left := r.plot_count() - plots.size()
	var d := 1
	while out.size() < most and left > 0 and d <= r.width + r.height:
		for p in Hex.ring(at, d, r.width, r.height):
			if plots.has(p):
				continue
			left -= 1
			if not busy.has(p) and out.size() < most:
				out.append(p)
		d += 1
	return out


## Fuzz (A1Q4): deterministic noise, `fuzz` times the largest score.
func _add_fuzz(scored: Array) -> void:
	if fuzz <= 0.0 or scored.is_empty():
		return
	var top := 0.0
	for s: Array in scored:
		top = maxf(top, absf(s[0]))
	for s: Array in scored:
		s[0] += fuzz * top * (float(rng.next_below(2001)) / 1000.0 - 1.0)


func _order(c: Dictionary, cand: Dictionary, session: OverworldSession) -> Dictionary:
	var to: int = cand["plot"]
	var route := PackedInt64Array()
	if to != int(c["plot"]):
		# session.path is cut to what the commander can afford this turn: a
		# farther target is travelled towards, and re-planned next turn.
		route = session.path(player, int(c["id"]), to)
		if route.is_empty():
			return {}
		if route[route.size() - 1] != to:
			return {"commander": c["id"], "route": route}
	var o := {"commander": c["id"], "route": route}
	if cand.has("activity"):
		o["activity"] = cand["activity"]
		o["option"] = cand.get("option", "")
	elif route.is_empty():
		return {}
	return o


## Turns of travel to plot, at least 1.
static func _turns(c: Dictionary, plot: int, r: OverworldRules) -> float:
	var d := Hex.plot_distance(int(c["plot"]), plot, r.width)
	var per := maxf(float(r.cm_mp[int(c["tmpl"])]) / maxf(float(r.base_cost), 1.0), 1.0)
	return maxf(ceilf(d / per), 1.0)


## What the estimates need from the observation.
func _context(obs: Dictionary, r: OverworldRules) -> Dictionary:
	var f := SimCriteria.forces(obs, r)
	var owned := 0
	var known := 0
	var producing := 0
	var known_producing := 0
	for p: int in obs["plots"]:
		for ft: Dictionary in obs["plots"][p]["features"]:
			known += 1
			var makes := SimCriteria.makes_value(r, int(ft["tmpl"]))
			known_producing += 1 if makes else 0
			if int(ft["owner"]) == player:
				owned += 1
				producing += 1 if makes else 0
	var own_cmds := 0
	var safety_of := {}
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) != player:
			continue
		own_cmds += 1
		var a := SimCriteria.squads_value(r, c.get("army", []))
		var e := 0.0
		for foe: Array in f[2]:
			if Hex.plot_distance(int(c["plot"]), foe[0], r.width) <= SimCriteria.THREAT_RANGE:
				e += float(foe[1]) * risk
		safety_of[int(c["id"])] = 1.0 if a + e <= 0.0 else a / (a + e)
	return {"own": f[0], "enemy": f[1], "foes": f[2], "owned": owned, "known": known, "producing": producing,
		"known_producing": known_producing, "seen": (obs["plots"] as Dictionary).size(), "plots_seen": obs["plots"],
		"sites": _known_plots(obs),
		"own_cmds": own_cmds, "safety_of": safety_of, "value": int(obs.get("value", 0))}


## Every plot with something known on it: explored, else made out from afar.
static func _known_plots(obs: Dictionary) -> Dictionary:
	var far: Dictionary = obs.get("surveyed", {})
	if far.is_empty():
		return obs["plots"]
	var out := (obs["plots"] as Dictionary).duplicate()
	out.merge(far)
	return out


func _guard_value(r: OverworldRules, t: int) -> float:
	var v := 0.0
	for id in r.hf_guard[t]:
		var sq := r.squad_index(id)
		if sq >= 0:
			v += r.sq_value[sq]
	return v


func _candidates(c: Dictionary, obs: Dictionary, r: OverworldRules, ctx: Dictionary) -> Array:
	var out := []
	var plots: Dictionary = obs["plots"]
	var army := SimCriteria.squads_value(r, c.get("army", []))
	var room := r.cm_army_cap[int(c["tmpl"])] - ((c.get("army", []) as Array).size() - (1 if r.cm_own_squad[int(c["tmpl"])] >= 0 else 0))
	var bf_ids: Variant = c.get("battleforce", [])
	var bf := 0.0
	for q: Dictionary in c.get("army", []):
		if (bf_ids as Array).has(int(q["id"])) if bf_ids is Array else (bf_ids as PackedInt64Array).has(int(q["id"])):
			bf += SimCriteria.squads_value(r, [q])
	# What a guard fight is judged on: the same as _predict's `bf` (sw-rji8).
	var fight_bf := army if reinforcing or bf <= 0.0 else bf
	var sites: Dictionary = ctx.get("sites", plots)
	for p: int in sites:
		var guard := 0.0
		var cand := {}
		for ft: Dictionary in sites[p]["features"]:
			var t := int(ft["tmpl"])
			guard += _guard_value(r, t)
			if r.hf_controllable[t] == 1 and int(ft["owner"]) != player:
				cand["take"] = t
			if r.hf_cache_value[t] > 0:
				cand["cache"] = r.hf_cache_value[t]
			if r.has_activity(t, "convert") and ctx["value"] >= r.hf_activity_cost[t] and r.hf_converts_to[t] >= 0:
				cand["convert"] = r.hf_converts_to[t]
				cand["activity"] = "convert"
			if int(ft["owner"]) == player and r.has_activity(t, "recruit") and room > 0:
				var best := -1
				for i in range(0, r.hf_recruits[t].size(), 2):
					var sq: int = r.hf_recruits[t][i]
					var cost: int = r.hf_recruits[t][i + 1] + r.hf_activity_cost[t]
					if cost <= ctx["value"] and (best < 0 or r.sq_value[sq] > r.sq_value[best]):
						best = sq
				if best >= 0:
					cand["recruit"] = float(r.sq_value[best])
					cand["activity"] = "recruit"
					cand["option"] = r.squad_ids[best]
			# Hiring a commander (sw-kys.2) scores like recruiting its whole
			# starting army; it wins over a squad when worth more.
			if int(ft["owner"]) == player and r.has_activity(t, "hire"):
				for i in range(0, r.hf_hires[t].size(), 2):
					var cm: int = r.hf_hires[t][i]
					var cost: int = r.hf_hires[t][i + 1] + r.hf_activity_cost[t]
					var worth := float(r.commander_value(cm))
					if cost <= ctx["value"] and worth > float(cand.get("recruit", 0.0)):
						cand["recruit"] = worth
						cand["activity"] = "hire"
						cand["option"] = r.commander_ids[cm]
		if cand.is_empty():
			continue
		cand["plot"] = p
		if guard > 0.0:
			# A guard the army can't beat clearly is not a target (sw-rji8):
			# the site is skipped rather than attacked and lost.
			if not can_take_guard(fight_bf, guard * risk, fight_margin):
				continue
			cand["fight"] = guard * risk
		out.append(cand)
	for foe: Array in ctx["foes"]:
		out.append({"plot": foe[0], "fight": float(foe[1]) * risk, "foe": true})
	var at := int(c["plot"])
	for p in _frontier(at, plots, r, explore):
		out.append({"plot": p, "explore": true})
	for cand: Dictionary in out:
		cand["army"] = army
		cand["bf"] = fight_bf
	return out


## Whether a battleforce of `bf` Value goes after a guard of `guard` Value
## (already scaled by risk) with `margin` to spare. At margin 1 this is the
## Lanchester win line _predict uses (sw-rji8).
static func can_take_guard(bf: float, guard: float, margin: float) -> bool:
	return bf > guard * margin


## The criteria an order would lead to (a quick estimate, no lookahead).
func _predict(now: Dictionary, ctx: Dictionary, c: Dictionary, cand: Dictionary, r: OverworldRules) -> Dictionary:
	var v := now.duplicate()
	var own: float = ctx["own"]
	var enemy: float = ctx["enemy"]
	var army: float = cand["army"]
	var alive := true
	if cand.has("fight"):
		var e: float = cand["fight"]
		var bf: float = cand["bf"]
		if bf > e:
			var lost := bf - sqrt(bf * bf - e * e)
			own -= lost
			army -= lost
			if cand.get("foe", false):
				enemy = maxf(enemy - e / risk, 0.0)
				cand["outcome"] = 0.5
		else:
			own -= army
			alive = false
			if cand.get("foe", false):
				enemy = maxf(enemy - (e - sqrt(maxf(e * e - bf * bf, 0.0))) / risk, 0.0)
			if ctx["own_cmds"] <= 1:
				cand["outcome"] = -1.0
	if alive and cand.has("recruit"):
		own += float(cand["recruit"])
		army += float(cand["recruit"])
	var ratio := 0.5 if own + enemy <= 0.0 else own / (own + enemy)
	v["force_ratio"] = ratio
	v["margin"] = ratio * 2.0 - 1.0
	if alive:
		var owned: int = ctx["owned"]
		var producing: int = ctx["producing"]
		if cand.has("take"):
			owned += 1
			producing += 1 if SimCriteria.makes_value(r, int(cand["take"])) else 0
		if cand.has("convert") and r.hf_controllable[int(cand["convert"])] == 1:
			owned += 1
			producing += 1 if SimCriteria.makes_value(r, int(cand["convert"])) else 0
		v["objective_control"] = 0.0 if ctx["known"] <= 0 else float(owned) / ctx["known"]
		var econ: float = 0.5 if ctx["known_producing"] <= 0 else float(producing) / ctx["known_producing"]
		if cand.has("cache"):
			econ += (1.0 - econ) * 0.5 * float(cand["cache"]) / (float(cand["cache"]) + cache_scale)
		v["economy"] = econ
		var seen: int = ctx["seen"] + _new_sight(cand, c, r, ctx)
		var target := float((SimCriteria.library().get("criteria", {}) as Dictionary).get("exploration", {}).get("params", {}).get("target_pct", 60))
		v["exploration"] = clampf(100.0 * seen / maxi(r.plot_count(), 1) / maxf(target, SimCriteria.EPS), 0.0, 1.0)
	v["commander_safety"] = _safety(cand, c, army, alive, ctx, r)
	return v


## Unexplored hexes the commander would see from its destination, the high
## ground known there counted in (as OverworldStats.sight does).
func _new_sight(cand: Dictionary, c: Dictionary, r: OverworldRules, ctx: Dictionary) -> int:
	if not cand.has("unseen"):
		var n := 0
		var radius := r.cm_sight[int(c["tmpl"])]
		for ft: Dictionary in ((ctx.get("sites", {}) as Dictionary).get(int(cand["plot"]), {}) as Dictionary).get("features", []):
			radius += r.hf_vantage[int(ft["tmpl"])]
		for p in Hex.within(int(cand["plot"]), radius, r.width, r.height):
			if not (ctx["plots_seen"] as Dictionary).has(p):
				n += 1
		cand["unseen"] = n
	return cand["unseen"]


## The weakest own commander's safety after the move.
func _safety(cand: Dictionary, c: Dictionary, army: float, alive: bool, ctx: Dictionary, r: OverworldRules) -> float:
	if not alive and ctx["own_cmds"] <= 1:
		return 0.0
	var safety := 1.0  # a fallen commander is no longer at risk
	if alive:
		var e := 0.0
		for f: Array in ctx["foes"]:
			if cand.get("foe", false) and int(f[0]) == int(cand["plot"]):
				continue  # beaten
			if Hex.plot_distance(int(cand["plot"]), f[0], r.width) <= SimCriteria.THREAT_RANGE:
				e += float(f[1]) * risk
		safety = 1.0 if army + e <= 0.0 else army / (army + e)
	var others: Dictionary = ctx["safety_of"]
	for cid: int in others:
		if cid != int(c["id"]):
			safety = minf(safety, float(others[cid]))
	return safety
