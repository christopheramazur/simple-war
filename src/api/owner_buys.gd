class_name OwnerBuys
extends RefCounted
## The remote buys an AI controller makes at its owned features (sw-63wt.11,
## U1 E10, U1Q24): the same buy a human makes from anywhere
## (OverworldSession.set_owner_action), planned from the player's observation
## and the public rules only.
##
## A candidate is one recruits squad that an owned feature with the buy
## action sells, or one commander that one with the hire action hires out.
## Its weight is the squad's Value (a commander's: its own squad's and its
## starting army's), times (1 + the garrison threat at the feature), times the
## share of the Value held that is left after paying. A buy is only a candidate while it costs at most KEEP_SHARE
## of the Value held, so a single buy never empties the bank. Without that
## reserve the AI spent its Value on squads every turn and drew battles it
## used to win (sw-63wt.11 sim runs: 8 battles and 34 buys against 1 battle
## and no buys on skirmish_mirror, utility variant). The reserve is per buy,
## not cumulative: a cumulative reserve cost the cautious variant its win.
## Garrison threat is the hostile Value within THREAT_RANGE of the feature
## as a share of that and the player's own Value there. Items (sells) are not
## bought: SimCriteria values no items.
##
## A squad is bought from stock (dwelling growth, U1Q35): one candidate per
## squad in stock at the feature, less the stock that buys already planned
## take. The AI does not invest in future squads when none is in stock.
##
## Candidates are taken best first while the Value held covers them (the plan
## itself may spend up to all the Value held, less the buys already planned;
## the resolver then pays in order). Skipped: a feature whose hex has an
## engagement or a hostile commander or detachment on it (the resolver would
## cancel the buy). Ties go to the lower feature ID, then the option ID.

## The share of the Value held a buy must leave (0.5: a buy costs at most half).
const KEEP_SHARE := 0.5

## Planned buys, best first: [{"feature": fid, "option": squad ID, "score"}].
## Plans against the observation's Value and stock, less the buys already
## planned; the session still checks each buy when it is planned, so a plan
## that no longer fits is refused, not spent.
static func plan(obs: Dictionary, rules: OverworldRules) -> Array:
	var me := int(obs["player"])
	var value := int(obs.get("value", 0))
	if value <= 0:
		return []
	var stock: Dictionary = obs.get("stock", {})
	var plots: Dictionary = obs["plots"]
	var foes: Array = SimCriteria.forces(obs, rules)[2]
	var busy := {}
	for c: Dictionary in obs["commanders"]:
		if int(c.get("engagement", -1)) >= 0:
			busy[int(c["plot"])] = true
	for f: Array in foes:
		busy[int(f[0])] = true
	# sw-libn: a side with no commander saves Value for its hire (see _hire_reserve).
	var reserve := _hire_reserve(obs, rules, busy)
	var cands := []
	for p: int in plots:
		if busy.has(p):
			continue
		var threat := _threat(obs, rules, p, foes)
		for ft: Dictionary in plots[p]["features"]:
			var t := int(ft["tmpl"])
			var fid := int(ft["id"])
			if int(ft["owner"]) != me:
				continue
			for o: Array in _offers(rules, t):
				var price: int = o[1]
				if float(price) > KEEP_SHARE * float(value):
					continue
				var sq := rules.squad_index(String(o[0]))
				# One candidate per squad in stock; a squad not in stock is not offered.
				var copies: int = 1 if sq < 0 else int((stock.get(fid, {}) as Dictionary).get(sq, 0))
				var left := float(value - price) / float(value)
				for i in copies:
					cands.append({"feature": fid, "tmpl": t, "option": o[0], "price": price,
						"score": float(o[2]) * (1.0 + threat) * left})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["score"] != b["score"]:
			return a["score"] > b["score"]
		if a["feature"] != b["feature"]:
			return a["feature"] < b["feature"]
		return String(a["option"]) < String(b["option"]))
	# Greedy, best first: the Value held is spent as planned, less the buys
	# already planned (their Value, and the stock they take).
	var planned := _planned(obs, rules)
	var spent: int = planned[0]
	var left_stock: Dictionary = planned[1]
	var out := []
	for c: Dictionary in cands:
		var fid: int = c["feature"]
		if float(c["score"]) <= 0.0 or spent + int(c["price"]) > value:
			continue
		var sq := rules.squad_index(String(c["option"]))
		if sq >= 0 and reserve > 0 and spent + int(c["price"]) > value - reserve:
			continue  # sw-libn: the Value kept for the hire is not spent on squads
		if sq >= 0:
			var st: Dictionary = left_stock.get(fid, {})
			if int(st.get(sq, 0)) <= 0:
				continue  # the stock is taken; the AI does not invest (U1Q35)
			st[sq] = int(st[sq]) - 1
			left_stock[fid] = st
		spent += int(c["price"])
		out.append({"feature": fid, "option": c["option"], "score": c["score"]})
		if sq < 0:
			reserve = 0  # the hire is planned; the reserve has done its job
	return out


## sw-libn: the Value a side with no commander keeps off its squad buys, so
## that a hire becomes affordable. A hire passes KEEP_SHARE only with
## price / KEEP_SHARE Value held, and the squads bought from the bank every turn
## kept a commander-less side at 17 to 18 Value against a 13 hire (stranded
## soak, seed 2, players 2 and 4: zero hires to turn 80). The reserve is that
## cheapest hire at an owned, unblocked feature. Zero when the side has a
## commander or no hire is on offer, so sides with commanders plan as before.
static func _hire_reserve(obs: Dictionary, rules: OverworldRules, busy: Dictionary) -> int:
	var me := int(obs["player"])
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == me:
			return 0
	var cheapest := -1
	for p: int in obs["plots"]:
		if busy.has(p):
			continue
		for ft: Dictionary in obs["plots"][p]["features"]:
			if int(ft["owner"]) != me:
				continue
			for o: Array in _offers(rules, int(ft["tmpl"])):
				if rules.commander_index(String(o[0])) < 0:
					continue
				var price: int = o[1]
				if cheapest < 0 or price < cheapest:
					cheapest = price
	if cheapest <= 0:
		return 0
	return int(ceil(float(cheapest) / KEEP_SHARE))


## The Value and the stock the buys already planned take: [Value spent,
## {feature ID: {squad index: stock still unplanned}}].
static func _planned(obs: Dictionary, rules: OverworldRules) -> Array:
	var me := int(obs["player"])
	var tmpl_of := {}
	for p: int in obs["plots"]:
		for ft: Dictionary in obs["plots"][p]["features"]:
			tmpl_of[int(ft["id"])] = int(ft["tmpl"])
	var spent := 0
	var left: Dictionary = (obs.get("stock", {}) as Dictionary).duplicate(true)
	var orders: Dictionary = obs.get("owner_orders", {})
	for fid: int in orders:
		var order: Dictionary = orders[fid]
		if int(order["player"]) != me or not tmpl_of.has(fid):
			continue
		var t: int = tmpl_of[fid]
		for opt: String in order["buys"]:
			var sq := rules.squad_index(opt)
			if sq >= 0:
				var buy := rules.buy_option(t, opt)
				spent += int(buy[3]) if not buy.is_empty() else 0
				var st: Dictionary = left.get(fid, {})
				st[sq] = int(st.get(sq, 0)) - 1
				left[fid] = st
			else:
				var hire := rules.hire_option(t, opt)
				spent += int(hire[1]) if not hire.is_empty() else 0
	return [spent, left]


## What feature t sells or hires out from afar that fights: [[option ID,
## price with the markup, its Value]].
static func _offers(rules: OverworldRules, t: int) -> Array:
	var out := []
	if rules.has_owner_action(t, "buy"):
		for i in range(0, rules.hf_recruits[t].size(), 2):
			var sq: int = rules.hf_recruits[t][i]
			var buy := rules.buy_option(t, rules.squad_ids[sq])
			if not buy.is_empty():
				out.append([rules.squad_ids[sq], buy[3], rules.sq_value[sq]])
	for i in range(0, rules.hf_hires[t].size(), 2):
		var cm: int = rules.hf_hires[t][i]
		var hire := rules.hire_option(t, rules.commander_ids[cm])
		if not hire.is_empty():
			out.append([rules.commander_ids[cm], hire[1], rules.commander_value(cm)])
	return out


## Hostile Value within THREAT_RANGE of plot p as a share of the hostile and
## the player's own Value there; 0 with no hostile near.
static func _threat(obs: Dictionary, rules: OverworldRules, p: int, foes: Array) -> float:
	var me := int(obs["player"])
	var hostile := 0.0
	for f: Array in foes:
		if Hex.plot_distance(p, int(f[0]), rules.width) <= SimCriteria.THREAT_RANGE:
			hostile += float(f[1])
	if hostile <= 0.0:
		return 0.0
	var own := 0.0
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == me and Hex.plot_distance(p, int(c["plot"]), rules.width) <= SimCriteria.THREAT_RANGE:
			own += SimCriteria.squads_value(rules, c.get("army", []))
	for d: Dictionary in obs["detachments"]:
		if int(d["player"]) == me and Hex.plot_distance(p, int(d["plot"]), rules.width) <= SimCriteria.THREAT_RANGE:
			own += SimCriteria.squads_value(rules, d.get("squads", []))
	return hostile / (hostile + own)
