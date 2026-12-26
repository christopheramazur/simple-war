class_name OverworldOwnerActions
extends RefCounted
## Owner actions resolved (U1Q24, U1Q35, GDD 02 §2.9): remote buys and hires
## planned with OverworldOrders.set_owner_action, after activities and before
## dwelling growth and production. Players in seat order (ascending), each
## player's features by ascending ID, each feature's buys in planned order;
## Value is paid as each buy resolves, so later buys may find it spent.
## A squad buy takes one of the feature's accumulated stock (dwelling growth,
## U1Q35) at the remote markup; with none in stock the owner invests in a
## future squad at the plain cost (Convoys.grow makes it once the option's
## turns are paid); with neither, the buy is cancelled ("no_stock").
## A buy is cancelled, with nothing paid, when the feature is gone or no
## longer the player's, its hex is engaged, its hex is contested (a hostile
## commander, or a hostile detachment with squads, stands on it), the
## option is no longer offered, no squad is available or investable, or the
## player lacks the Value. Reasons never name what contests the hex: an
## enemy the player does not see stays unseen ("contested").
## What is bought is made like produced output (Convoys.output_detachment):
## into the owner's garrison on the hex, or a caravan leaving on the
## feature's supply line. A hired commander stands on the hex with its
## starting army, as if hired there in person.

## Why something planned was not done (an event's `reason`, OverworldActivities'
## too): codes, which a viewer reads in words (EventText.why).
const NOT_YOURS := "not_yours"
const GONE := "gone"
const ENGAGED := "engaged"
const CONTESTED := "contested"
const NOT_OFFERED := "not_offered"
const NO_STOCK := "no_stock"
const NO_VALUE := "no_value"
const ARMY_FULL := "army_full"
const NO_LOSSES := "no_losses"


static func resolve(s: OverworldState) -> void:
	var by_player := {}
	for fid: int in s.owner_orders:
		var player: int = s.owner_orders[fid]["player"]
		if not by_player.has(player):
			by_player[player] = []
		by_player[player].append(fid)
	var players: Array = by_player.keys()
	players.sort()
	for player: int in players:
		var fids: Array = by_player[player]
		fids.sort()
		for fid: int in fids:
			for option: String in s.owner_orders[fid]["buys"]:
				_buy(s, player, fid, option)
	s.owner_orders = {}


## One buy or investment; whether it went through.
static func _buy(s: OverworldState, player: int, fid: int, option: String) -> bool:
	var f := s.features
	var row := f.row_of(fid)
	var p := f.plot[row] if row >= 0 else -1
	var why := ""
	var buy := PackedInt64Array()   # a squad or item (OverworldRules.buy_option)
	var hire := PackedInt64Array()  # or a commander (hire_option)
	var price := 0
	var invest := false             # a squad buy with none in stock: a future squad
	var turns := 0                  # turns of investment the squad takes
	if row < 0:
		why = GONE
	elif f.owner[row] != player:
		why = NOT_YOURS
	elif s.engagement_at(p) >= 0:
		why = ENGAGED
	elif contested(s, player, p):
		why = CONTESTED
	else:
		var t := f.tmpl[row]
		buy = s.rules.buy_option(t, option) if s.rules.has_owner_action(t, "buy") else PackedInt64Array()
		hire = s.rules.hire_option(t, option)
		if buy.is_empty() and hire.is_empty():
			why = NOT_OFFERED
		elif not buy.is_empty() and buy[0] >= 0:
			# Dwelling growth (U1Q35): a squad buy takes one of the feature's
			# accumulated stock at the markup; with none in stock the owner
			# invests in a future squad at the plain cost.
			turns = s.rules.invest_turns_of(t, buy[0])
			if int((s.stock.get(fid, {}) as Dictionary).get(buy[0], 0)) > 0:
				price = buy[3]
			elif turns > 0:
				invest = true
				price = s.rules.recruit_cost(t, buy[0])
			else:
				why = NO_STOCK
		else:
			price = buy[3] if hire.is_empty() else hire[1]
		if why.is_empty() and s.value_of(player) < price:
			why = NO_VALUE
	if not why.is_empty():
		s.events.push(&"owner_action_cancelled", {"player": player, "feature": fid, "feature_tmpl": f.tmpl[row] if row >= 0 else -1, "plot": p,
			"action": s.rules.purchase_action(option), "option": option, "reason": why}, s.tick)
		return false
	s.add_value(player, -price, &"owner_action")
	if not hire.is_empty():
		var cid := Commanders.spawn_index(s, player, hire[0], p)
		s.events.push(&"commander_hired", {"commander": cid, "by": -1, "tmpl": option, "plot": p, "player": player,
			"feature": fid, "feature_tmpl": f.tmpl[row], "cost": price}, s.tick)
		return true
	if invest:
		var inv: Dictionary = s.investing.get(fid, {})
		# Work units, one a turn in Convoys.grow: each squad bought takes `turns` of them.
		inv[buy[0]] = int(inv.get(buy[0], 0)) + turns
		s.investing[fid] = inv
		s.events.push(&"squad_invested", {"player": player, "feature": fid, "feature_tmpl": f.tmpl[row], "plot": p, "tmpl": buy[0],
			"option": option, "cost": price, "work": inv[buy[0]], "turns": turns}, s.tick)
		return true
	if buy[0] >= 0:
		var sq := buy[0]
		var st: Dictionary = s.stock.get(fid, {})
		st[sq] = int(st.get(sq, 0)) - 1
		if int(st[sq]) <= 0:
			st.erase(sq)
		s.stock[fid] = st
	var did := Convoys.output_detachment(s, fid, player, p)
	if buy[0] >= 0:
		var sq := buy[0]
		var id := OverworldArmies.raise(s, player, sq, -1, did)
		s.events.push(&"squad_bought", {"feature": fid, "feature_tmpl": f.tmpl[row], "player": player, "plot": p, "squad": id, "tmpl": sq,
			"detachment": did, "cost": buy[3]}, s.tick)
	else:
		WarChest.add(s, buy[1], buy[2], -1, did, -1)
		s.events.push(&"item_bought", {"feature": fid, "feature_tmpl": f.tmpl[row], "player": player, "plot": p, "item": buy[1],
			"count": buy[2], "detachment": did, "cost": buy[3]}, s.tick)
	return true


## Whether a hostile commander, or a hostile detachment holding squads,
## stands on plot p.
static func contested(s: OverworldState, player: int, p: int) -> bool:
	for cid in Commanders.at(s, p):
		if s.hostile(player, s.commanders.player[s.commanders.row_of(cid)]):
			return true
	for did in Detachments.at(s, p):
		if s.hostile(player, s.detachments.player[s.detachments.row_of(did)]) and not Detachments.squads_of(s, did).is_empty():
			return true
	return false
