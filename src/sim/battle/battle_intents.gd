class_name BattleIntents
extends RefCounted
## Intent orders (sw-l1su.95.1): orders that say what a squad should do
## rather than exactly where, for any battle. Each is resolved against the
## state the turn starts from into one of BattleOrders' basic kinds, by
## BattleOrders.validate and BattleOrders.apply, so a player's UI, an AI
## controller, a workshop script and the Creature Arena all give the same
## order and get the same result. The Creature Arena's planning kinds (fight
## freely, advance, high ground, guard) are these.
##
##   "engage"      {"target": foe squad id (optional)}: attack the target, or
##                 with none (or one no longer a foe on the field) the nearest
##                 foe; a foe it cannot see yet is attack-moved on, so the
##                 squad closes in. Hold when there is no foe to go for.
##   "advance"     attack-move on the nearest foe; the field's centre when
##                 there is none.
##   "high_ground" move to the centre of the nearest cell on the field's
##                 highest level; hold when the field is flat or the squad
##                 already stands on it.
##   "guard"       {"target": allied squad id}: attack-move to where the ally
##                 stands, fighting what comes; with no ally on the field,
##                 where the squad stands.
##   "use"         {"ability": a use as BattleOrders takes it ({"id"} and
##                 "target": squad id, or "x", "y" fixed), "target": the squad
##                 it is aimed at (optional), "hostile": bool (optional)}: go
##                 where the ability can be used (sw-4upn.3). Out of reach but
##                 able to close in this turn (OrderReach.APPROACH): move,
##                 attack-moving when hostile, to OrderReach.aimed's stand
##                 point in whole metres. Otherwise, when hostile and aimed at
##                 a foe on the field with an ability it can use, engage that
##                 foe; else hold. "hostile" defaults to: aimed at a foe, or
##                 with no squad aimed at, an ability that does not affect
##                 allies only. The use itself rides in "abilities", as on any
##                 order.
##
## "Nearest foe" is among the foes its player sees, unless the battle's
## format lets handlers see the whole field (`handlers_see_field`, as the
## Creature Arena's formats do): then among every foe on the field.
## The order's other fields ride along (run, abilities, cluster); `keep` only
## onto an attack or attack-move and `facing` only onto a hold, move or
## attack-move, as BattleOrders takes them.

const ENGAGE := "engage"
const ADVANCE := "advance"
const HIGH_GROUND := "high_ground"
const GUARD := "guard"
const USE := "use"
const KINDS: Array[String] = [ENGAGE, ADVANCE, HIGH_GROUND, GUARD, USE]


static func is_intent(o: Variant) -> bool:
	return typeof(o) == TYPE_DICTIONARY and typeof((o as Dictionary).get("type")) == TYPE_STRING and KINDS.has(o["type"])


## The basic order intent `o` stands for now, for `player`'s squad; `o`
## itself when it is not an intent or names no squad of `player`'s on the
## field (BattleOrders.validate then says why).
static func resolve(state: BattleState, player: int, o: Variant) -> Variant:
	if not is_intent(o):
		return o
	var sid: Variant = o.get("squad")
	if typeof(sid) != TYPE_INT or not state.squads.is_alive(sid):
		return o
	var sq := state.squads
	var row := sq.row_of(sid)
	if sq.player[row] != player or not sq.is_active(row):
		return o
	var basic := _basic(state, player, row, o)
	for k: String in ["run", "abilities", "cluster", "pace"]:
		if (o as Dictionary).has(k):
			basic[k] = (o[k] as Variant)
	if (o as Dictionary).has("keep") and basic["type"] in ["attack", "attack_move"]:
		basic["keep"] = o["keep"]
	if (o as Dictionary).has("facing") and basic["type"] in ["hold", "move", "attack_move"]:
		basic["facing"] = o["facing"]
	return basic


static func _basic(state: BattleState, player: int, row: int, o: Dictionary) -> Dictionary:
	var sq := state.squads
	var sid := sq.id_at(row)
	var hold := {"squad": sid, "type": "hold"}
	match String(o["type"]):
		ADVANCE:
			var foe := nearest_foe(state, row)
			if foe >= 0:
				return {"squad": sid, "type": "attack_move", "x": sq.cx[foe], "y": sq.cy[foe]}
			return {"squad": sid, "type": "attack_move", "x": Fixed.from_int(state.rules.width) / 2, "y": Fixed.from_int(state.rules.height) / 2}
		HIGH_GROUND:
			var top := high_ground(state, row)
			if top.is_empty():
				return hold
			return {"squad": sid, "type": "move", "x": top[0], "y": top[1]}
		GUARD:
			var ward := _row_of(state, o.get("target"))
			if ward < 0 or sq.player[ward] != player or not sq.is_active(ward):
				ward = row
			return {"squad": sid, "type": "attack_move", "x": sq.cx[ward], "y": sq.cy[ward]}
		USE:
			return _use(state, player, row, o)
	# ENGAGE
	var target := _row_of(state, o.get("target"))
	if target < 0 or sq.player[target] == player or not sq.is_active(target) or not knows(state, player, target):
		target = nearest_foe(state, row)
	if target < 0:
		return hold
	var attack := {"squad": sid, "type": "attack", "target": sq.id_at(target)}
	if BattleOrders.validate(state, player, attack).is_empty():
		return attack
	return {"squad": sid, "type": "attack_move", "x": sq.cx[target], "y": sq.cy[target]}


## The "use" intent (see the header): close in, fight the foe it is aimed
## at, or hold.
static func _use(state: BattleState, player: int, row: int, o: Dictionary) -> Dictionary:
	var sq := state.squads
	var sid := sq.id_at(row)
	var reach := use_reach(state, row, o)
	var on := _row_of(state, o.get("target"))
	var hostile := false
	if typeof(o.get("hostile")) == TYPE_BOOL:
		hostile = o["hostile"]
	elif on >= 0:
		hostile = sq.player[on] != player
	else:
		var ab := _use_ability(state, o)
		hostile = ab >= 0 and state.rules.ab_affects[ab] != "allies"
	if reach["status"] == OrderReach.APPROACH:
		var stand: Vector2 = reach["stand"]
		return {"squad": sid, "type": "attack_move" if hostile else "move", "x": roundi(stand.x) * Fixed.ONE, "y": roundi(stand.y) * Fixed.ONE}
	if hostile and on >= 0 and sq.is_active(on) and not reach["status"] in [OrderReach.NOT_READY, OrderReach.NO_TARGET]:
		return _basic(state, player, row, {"type": ENGAGE, "target": sq.id_at(on)})
	return {"squad": sid, "type": "hold"}


## Where the "use" intent `o` of squad row `row` can go (OrderReach.aimed on
## its "ability": at its point when it has one, else at its target squad).
static func use_reach(state: BattleState, row: int, o: Dictionary) -> Dictionary:
	var a: Dictionary = o["ability"] if o.get("ability") is Dictionary else {}
	var ab := _use_ability(state, o)
	if typeof(a.get("x")) == TYPE_INT and typeof(a.get("y")) == TYPE_INT:
		return OrderReach.aimed(state, row, ab, -1, Vector2i(a["x"], a["y"]))
	return OrderReach.aimed(state, row, ab, _row_of(state, a.get("target")))


static func _use_ability(state: BattleState, o: Dictionary) -> int:
	var a: Variant = o.get("ability")
	return Abilities.index_of(state, str((a as Dictionary).get("id", ""))) if a is Dictionary else -1


static func _row_of(state: BattleState, sid: Variant) -> int:
	if typeof(sid) != TYPE_INT or not state.squads.is_alive(sid):
		return -1
	return state.squads.row_of(sid)


## Whether `player` may aim an intent at foe row `row`: it sees it, or the
## format lets handlers see the whole field.
static func knows(state: BattleState, player: int, row: int) -> bool:
	return state.rules.handlers_see_field or state.squads.seen_by[row] & BattleSquads.bit(player) != 0


## The row of the foe on the field nearest squad row `row` (centre to centre;
## the lowest row on a tie) that its player knows of (knows), or -1.
static func nearest_foe(state: BattleState, row: int) -> int:
	var sq := state.squads
	var me := sq.player[row]
	var best := -1
	var best_d := 0
	for r in sq.count():
		if sq.player[r] == me or not sq.is_active(r) or not knows(state, me, r):
			continue
		var dx := sq.cx[r] - sq.cx[row]
		var dy := sq.cy[r] - sq.cy[row]
		var d := dx * dx + dy * dy
		if best < 0 or d < best_d:
			best = r
			best_d = d
	return best


## The centre (fixed) of the cell on the field's highest level nearest squad
## row `row` (the first in row-major order on a tie), or [] when the field is
## flat or the squad already stands on that level.
static func high_ground(state: BattleState, row: int) -> PackedInt64Array:
	var r := KnownGround.rules(state, state.squads.player[row])
	if r.elev.is_empty():
		return PackedInt64Array()
	var top := 0
	for v in r.elev:
		top = maxi(top, v)
	var sq := state.squads
	var mx := sq.cx[row]
	var my := sq.cy[row]
	if top == 0 or Elevation.level_at(r, mx, my) == top:
		return PackedInt64Array()
	var best := PackedInt64Array()
	var best_d := 0
	for cy in r.height:
		for cx in r.width:
			if r.elev[cy * r.width + cx] != top:
				continue
			var px := Fixed.from_int(cx) + Fixed.ONE / 2
			var py := Fixed.from_int(cy) + Fixed.ONE / 2
			var d := (px - mx) * (px - mx) + (py - my) * (py - my)
			if best.is_empty() or d < best_d:
				best = PackedInt64Array([px, py])
				best_d = d
	return best
