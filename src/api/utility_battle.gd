class_name UtilityBattle
extends RefCounted
## The utility decision process for battles (GDD 05 §5.4, A2Q6). Each
## active squad scores candidate orders by the criteria they would lead to
## (SimCriteria's battle forms, adjusted by a quick estimate, no lookahead),
## weighed through the profile's mask, discounted by distance:
##   - capture: attack-move to a zone we don't hold (objective control);
##   - attack: attack-move on a seen enemy squad; the exchange is estimated
##     with Lanchester's square law between the two squads (value
##     efficiency, force ratio);
##   - fall back: a hurt squad near stronger enemies keeps what it has
##     left instead of trading it away;
##   - hold: scores 0.
##
## Turn-aware commit (sw-v6e2): in a guard battle (a NEUTRAL side in the
## observation's scores) with `commit_turns` (3) or fewer turns left before
## the turn limit, a side that trails or ties on the battle's primary score
## presses instead of sitting: leaders may attack, every attack scores a
## push bonus (COMMIT_PUSH), and a squad whose best order is not an attack
## attacks the nearest enemy anyway. At the turn limit the leader of the
## primary score takes the hex (TurnResolution.check_victory), so for a
## trailing attacker sitting is losing; the guard side has no controller and
## keeps its behaviour.
## Squad Value comes from the battle rules when the controller has them
## (set_rules), else from hit points. Leader squads (`leaders`: a
## commander's own squad, whose loss defeats the commander) stay back:
## they capture or attack only while their side outweighs every enemy in
## sight by leader_margin (or, alone, while no enemy is in sight), and fall
## back once enemies in sight are too strong, whatever their losses. A
## battle turn is long enough to cross the field, so distance is no
## shelter.
##
## Params: run (false), fall_back_pct (30, HP lost before falling back is
## considered), outcome_weight (1.0: winning zones outright; losing a
## leader costs the whole weight), leader_margin ("1.5": how much stronger
## a leader must be to attack). A profile's "squads" param maps a squad
## template name to its own overrides of these four (sw-l1su.4, arena 03
## G2): params_for(squad_id) gives each squad its set, and a squad with no
## entry plays the default set, so default battles decide as they always did.
## A commander trait (sw-l1su.40; `trait_params`, set by ProfileController
## when the profile's battle param commander_traits is on) gives the squads
## of that commander's army its battle params, beneath the "squads" entry.

var player: int
var mask: SimCriteria.Mask
var rules: BattleRules
var fuzz := 0.0
var rng: SimRng
var run := false
var fall_back_pct := 30
var outcome_weight := 1.0
var leader_margin := 1.5
## sw-v6e2: turns left (the turn being planned counts, so 3 means the last
## three turns of an 8-turn battle) at which a trailing side in a guard
## battle presses the attack. Tunable through the profile params.
var commit_turns := 3
## Battle squad IDs of leader squads (set by ProfileController).
var leaders: Dictionary = {}
## Per-squad overrides by squad template name (the profile's "squads" param).
var by_template: Dictionary = {}
## Per-squad overrides by battle squad ID, bound from by_template each decision.
var squad_params: Dictionary = {}
## Commander trait params by battle squad ID (set by ProfileController).
var trait_params: Dictionary = {}

const SQUAD_KEYS := ["run", "fall_back_pct", "outcome_weight", "leader_margin"]
## sw-v6e2: the guard battle's neutral side (OverworldBattles.NEUTRAL).
const NEUTRAL := 30
## sw-v6e2: a flat utility bonus on every attack while pressing, so an even
## exchange outranks a fall back or hold.
const COMMIT_PUSH := 1.0
## sw-d682: the decision probe. Off unless a caller sets `tracing` (the
## stranded soak does); then orders() also records, per own squad, what each
## gate and option scored, read and cleared by take_trace(). It only reads
## what orders() already computed, so the orders are the same either way.
static var tracing := false
static var _trace: Array = []


func _init(player_id: int, mask_in: SimCriteria.Mask, params: Dictionary = {}, fuzz_in: float = 0.0, rng_in: SimRng = null) -> void:
	player = player_id
	mask = mask_in
	fuzz = fuzz_in
	rng = rng_in if rng_in != null else SimRng.new(player_id)
	run = bool(params.get("run", run))
	fall_back_pct = int(params.get("fall_back_pct", fall_back_pct))
	outcome_weight = float(params.get("outcome_weight", outcome_weight))
	leader_margin = float(params.get("leader_margin", leader_margin))
	commit_turns = int(params.get("commit_turns", commit_turns))
	by_template = params.get("squads", {}) as Dictionary


## The four per-squad params for one battle squad: the defaults, with any
## override the squad has (set by orders from by_template).
func params_for(squad_id: int) -> Dictionary:
	var out := {"run": run, "fall_back_pct": fall_back_pct,
		"outcome_weight": outcome_weight, "leader_margin": leader_margin}
	var over: Dictionary = squad_params.get(squad_id, {})
	for k: String in SQUAD_KEYS:
		if over.has(k):
			out[k] = over[k]
	return out


## Bind each own squad to its template's overrides (by_template), so
## params_for can answer for it.
func _bind_squads(obs: Dictionary) -> void:
	squad_params = {}
	for q: Dictionary in obs["squads"]:
		if int(q["player"]) != player:
			continue
		var id := int(q["id"])
		var tmpl := String(q.get("template", ""))
		if trait_params.has(id):
			var merged: Dictionary = (trait_params[id] as Dictionary).duplicate()
			merged.merge(by_template.get(tmpl, {}), true)
			squad_params[id] = merged
		elif by_template.has(tmpl):
			squad_params[id] = by_template[tmpl]


func _value(q: Dictionary) -> float:
	if rules != null:
		var v := SimCriteria.battle_value(rules, q)
		if v > 0.0:
			return v
	return maxf(float(q.get("hp_max", 0)) - float(q.get("hp_lost", 0)), 0.0)


func orders(obs: Dictionary) -> Array:
	_bind_squads(obs)
	var now := _values(obs)
	var cond := _conditions(obs, now)
	var w := mask.weights(cond)
	var base_u := SimCriteria.utility(now, w)
	var own := 0.0
	var enemy := 0.0
	var enemies := []
	var mine := []
	for q: Dictionary in obs["squads"]:
		if bool(q.get("destroyed", false)) or bool(q.get("withdrawn", false)):
			continue
		if int(q["player"]) == player:
			own += _value(q)
			mine.append(q)
		else:
			enemy += _value(q)
			enemies.append(q)
	var zones := []
	for z: Dictionary in obs["zones"]:
		if not bool(z.get("locked", false)) and not (int(z["owner"]) == player and int(z["amount"]) >= int(z["threshold"])):
			zones.append(z)
	var open := 0
	var held := 0
	for z: Dictionary in obs["zones"]:
		if not bool(z.get("locked", false)):
			open += 1
			held += 1 if int(z["owner"]) == player else 0
	var reach := 1.0
	for q: Dictionary in mine:
		for t: Dictionary in zones + enemies:
			reach = maxf(reach, float(Fixed.distance(q["x"], q["y"], t["x"], t["y"])))
	var pressing := _pressing(obs)
	var out := []
	mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	for q: Dictionary in mine:
		var v := _value(q)
		var sp := params_for(int(q["id"]))
		var leader := leaders.has(int(q["id"]))
		var safe := own >= enemy * float(sp["leader_margin"]) if not enemies.is_empty() else mine.size() == 1
		var scored := []
		for z: Dictionary in zones:
			if leader and not safe and not pressing:
				continue
			var p := now.duplicate()
			p["objective_control"] = 0.0 if open <= 0 else float(held + (0 if int(z["owner"]) == player else 1)) / open
			var bonus := float(sp["outcome_weight"]) * 0.25 if held + 1 >= open else 0.0
			scored.append([_gain(p, w, base_u, bonus, q, z, reach), {"squad": q["id"], "type": "attack_move", "x": z["x"], "y": z["y"], "run": bool(sp["run"])}])
		for e: Dictionary in enemies:
			var ev := _value(e)
			if leader and not safe and not pressing:
				continue
			var p := now.duplicate()
			var lost := 0.0
			var killed := 0.0
			if v > ev:
				killed = ev
				lost = v - sqrt(v * v - ev * ev)
			else:
				lost = v
				killed = ev - sqrt(maxf(ev * ev - v * v, 0.0))
			var o2 := own - lost
			var e2 := enemy - killed
			p["force_ratio"] = 0.5 if o2 + e2 <= 0.0 else o2 / (o2 + e2)
			p["value_efficiency"] = _efficiency(obs, killed, lost)
			scored.append([_gain(p, w, base_u, COMMIT_PUSH if pressing else 0.0, q, e, reach), {"squad": q["id"], "type": "attack_move", "x": e["x"], "y": e["y"], "run": bool(sp["run"])}])
		var hurt := int(q.get("hp_max", 0)) > 0 and int(q.get("hp_lost", 0)) * 100 >= int(q["hp_max"]) * int(sp["fall_back_pct"])
		if (hurt or (leader and not safe and not enemies.is_empty())) and String(q.get("order", "")) != "fall_back":
			var near := enemy if leader else 0.0
			if not leader:
				for e: Dictionary in enemies:
					if Fixed.distance(q["x"], q["y"], e["x"], e["y"]) * 4 <= int(reach):
						near += _value(e)
			if near > (0.0 if leader else v):
				# Staying risks the squad (chance near / (v + near)); falling back keeps it.
				var p := now.duplicate()
				p["force_ratio"] = 0.5 if own - v + enemy <= 0.0 else (own - v) / (own - v + enemy)
				var kept := (base_u - SimCriteria.utility(p, w) + (float(sp["outcome_weight"]) if leader else 0.0)) * near / (v + near)
				scored.append([kept, {"squad": q["id"], "type": "fall_back"}])
		_add_fuzz(scored)
		var best: Array = [0.0, {"squad": q["id"], "type": "hold"}]
		for s: Array in scored:
			if s[0] > best[0]:
				best = s
		var decided: Array = best
		if pressing and String(best[1]["type"]) != "attack_move" and not enemies.is_empty():
			# sw-v6e2: nothing scored as worth attacking (or the squad would
			# fall back), but sitting to the turn limit loses the hex anyway:
			# press the nearest enemy.
			var near_e: Dictionary = enemies[0]
			var best_d := 1e18
			for e: Dictionary in enemies:
				var d := float(Fixed.distance(q["x"], q["y"], e["x"], e["y"]))
				if d < best_d:
					best_d = d
					near_e = e
			best = [0.0, {"squad": q["id"], "type": "attack_move", "x": near_e["x"], "y": near_e["y"], "run": bool(sp["run"])}]
		if tracing:
			_record(obs, q, {"enemies": enemies, "own": own, "enemy": enemy, "mine": mine.size(), "leader": leader, "safe": safe, "pressing": pressing, "scored": scored, "decided": decided, "final": best})
		out.append(best[1])
	# Squads that pick one point walk as one order cluster (sw-txnj.19).
	return BattleOrders.share_clusters(out)


## sw-v6e2: whether this side must press. A guard battle (a NEUTRAL side in
## the scores) with `commit_turns` or fewer turns left before the turn limit
## (the turn being planned counts), where some other side leads or ties this
## one on the battle's primary score: at the turn limit that side takes the
## hex (TurnResolution._leader), so sitting is losing. Player-versus-player
## battles and duels never press, and so keep their hashes.
func _pressing(obs: Dictionary) -> bool:
	var scores: Dictionary = obs.get("scores", {})
	if not scores.has(NEUTRAL):
		return false
	var limit := int(obs.get("turn_limit", -1))
	if limit <= 0 and rules != null:
		limit = rules.turn_limit
	if limit <= 0 or limit - int(obs.get("turn", 0)) + 1 > commit_turns:
		return false
	var me := int(obs.get("player", player))
	var mine: Dictionary = scores.get(me, {})
	for p: int in scores:
		if int(p) != me and not _beats(mine, scores[p]):
			return true
	return false


## Whether score row `a` ranks above `b`: the primary score (influence, as
## TurnResolution._primary picks the turn-limit winner, unless the rules rank
## by value), then the other. A tie is not a beat (the turn-limit winner is
## then 0 and the guard keeps the hex).
func _beats(a: Variant, b: Variant) -> bool:
	var pi := rules == null or rules.primary_influence
	var ad := a as Dictionary
	var bd := b as Dictionary
	var ap := int(ad.get("influence", 0)) if pi else int(ad.get("value", 0))
	var bp := int(bd.get("influence", 0)) if pi else int(bd.get("value", 0))
	if ap != bp:
		return ap > bp
	var as_ := int(ad.get("value", 0)) if pi else int(ad.get("influence", 0))
	var bs := int(bd.get("value", 0)) if pi else int(bd.get("influence", 0))
	return as_ > bs


## Gain per distance: nearer targets count more.
func _gain(p: Dictionary, w: Dictionary, base_u: float, bonus: float, q: Dictionary, t: Dictionary, reach: float) -> float:
	var d := float(Fixed.distance(q["x"], q["y"], t["x"], t["y"]))
	return (SimCriteria.utility(p, w) - base_u + bonus) / (1.0 + 3.0 * d / reach)


func _efficiency(obs: Dictionary, killed: float, lost: float) -> float:
	var me := int(obs["player"])
	var scores: Dictionary = obs.get("scores", {})
	var destroyed := float((scores.get(me, {}) as Dictionary).get("value", 0)) + killed
	var own_lost := lost
	for q: Dictionary in obs["squads"]:
		if int(q["player"]) == me:
			own_lost += maxf(float(q.get("hp_lost", 0)), 0.0) if rules == null else 0.0
	var total := destroyed + own_lost
	return 0.5 if total <= 0.0 else destroyed / total


func _values(obs: Dictionary) -> Dictionary:
	if rules != null:
		return SimCriteria.battle(obs, rules)
	var me := int(obs["player"])
	var own := 0.0
	var enemy := 0.0
	for q: Dictionary in obs["squads"]:
		if bool(q.get("withdrawn", false)):
			continue
		if int(q["player"]) == me:
			own += _value(q)
		else:
			enemy += _value(q)
	var held := 0
	var open := 0
	for z: Dictionary in obs["zones"]:
		if not bool(z.get("locked", false)):
			open += 1
			held += 1 if int(z["owner"]) == me else 0
	return {"margin": 0.0, "value_efficiency": _efficiency(obs, 0.0, 0.0),
		"force_ratio": 0.5 if own + enemy <= 0.0 else own / (own + enemy),
		"objective_control": 0.0 if open <= 0 else float(held) / open}


func _conditions(obs: Dictionary, values: Dictionary) -> Dictionary:
	if rules != null:
		return SimCriteria.battle_conditions(obs, rules, mask.contact_turn)
	var turn := int(obs["turn"])
	var seen := false
	for q: Dictionary in obs["squads"]:
		seen = seen or (int(q["player"]) != player and not bool(q.get("destroyed", false)))
	var ct := mask.contact_turn
	if ct < 0 and seen:
		ct = turn
	return {"turn": float(turn), "contact": 1.0 if ct >= 0 else 0.0, "since_contact": -1.0 if ct < 0 else float(turn - ct),
		"fog_pct": 0.0, "force_ratio": values["force_ratio"], "threat": 0.0, "bank": 0.0, "ahead": values["margin"]}


func _add_fuzz(scored: Array) -> void:
	if fuzz <= 0.0 or scored.is_empty():
		return
	var top := 0.0
	for s: Array in scored:
		top = maxf(top, absf(s[0]))
	for s: Array in scored:
		s[0] += fuzz * top * (float(rng.next_below(2001)) / 1000.0 - 1.0)


## sw-d682: the decision probe's read side. Each record is [engagement, dict]
## with the squad's turn, side, leader flag, safe flag, enemies in sight, the
## option counts and best scores by kind (zone, enemy, fall_back: [count,
## top score]), the decision before and after a press, and `why`: the gate
## or score that made it. Lone-squad safe is `mine == 1` (no enemy in sight).
static func take_trace() -> Array:
	var out := _trace
	_trace = []
	return out


func _record(obs: Dictionary, q: Dictionary, c: Dictionary) -> void:
	var kinds := {"zone": [0, -INF], "enemy": [0, -INF], "fall_back": [0, -INF]}
	var enemies: Array = c["enemies"]
	var scored: Array = c["scored"]
	for s: Array in scored:
		var o: Dictionary = s[1]
		var kind := "fall_back"
		if String(o["type"]) == "attack_move":
			kind = "zone"
			for e: Dictionary in enemies:
				if e["x"] == o["x"] and e["y"] == o["y"]:
					kind = "enemy"
					break
		var k: Array = kinds[kind]
		k[0] = int(k[0]) + 1
		k[1] = maxf(float(k[1]), float(s[0]))
	var decided: Array = c["decided"]
	var final: Array = c["final"]
	var dtype := String(decided[1]["type"])
	var why := "chosen:%s" % dtype
	if String(final[1]["type"]) == "attack_move" and dtype != "attack_move":
		why = "press"
	elif dtype == "hold":
		if bool(c["leader"]) and not bool(c["safe"]) and not bool(c["pressing"]):
			why = "gate:leader_unsafe"
		elif scored.is_empty():
			why = "score:none_scored"
		else:
			why = "score:no_positive"
	_trace.append([int(obs.get("engagement", -1)), {
		"turn": int(obs.get("turn", 0)), "sid": int(q["id"]), "p": int(q["player"]),
		"leader": bool(c["leader"]), "safe": bool(c["safe"]), "seen": enemies.size(), "mine": int(c["mine"]),
		"own": float(c["own"]), "enemy": float(c["enemy"]), "pressing": bool(c["pressing"]),
		"zone": kinds["zone"], "enemy_opt": kinds["enemy"], "fall": kinds["fall_back"],
		"decided": dtype, "decided_score": float(decided[0]),
		"final": String(final[1]["type"]), "final_score": float(final[0]), "why": why}])


## No reactions yet (the reaction window is a later gene).
func reactions(_opportunities: Array) -> Array:
	return []
