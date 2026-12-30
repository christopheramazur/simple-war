class_name ArenaTriggers
extends SimSystem
## Conditional orders (sw-l1su.83; arena 11 2b): an order may carry `when`
## triggers from a closed vocabulary, checked every tick in the move phase
## (after ArenaRetask). A battle has them only when its ruleset has a
## `triggers` block (BattleRules.trigger_slots non-empty).
##
## Order field: "when": [{"if": trigger, "then": action, ...}], at most
## slots(row) of them (slots_by_training: the creature's training grade; a
## squad that is not a creature uses the middle grade).
## Triggers (with their number, `n`):
## - foe_winds_up (n: metres, default 15): a foe within n m is readying an
##   ability.
## - shot_incoming (n: tenths of a second, default 10): a foe shot reaches its lead unit's
##   body within that time.
## - foe_lands: a foe on the field is landing from a switch.
## - ally_below_pct (n: percent, default 50): an ally on the field is under
##   n% HP.
## - foe_in_reach: a foe it sees is within its weapon reach.
## - foe_ward_down: a foe holds a ward that is broken.
## Actions: hold; fall_back; dodge (leave to sidestep from now); retarget
## (attack the foe that set it off); ability ("ability": an ability use as
## in BattleOrders, its "target" "foe" meaning that foe: re-checked when it
## fires, a landing creature's waits as a pending cast).
## Noticing: a trigger fires once its condition has held for
## delay_by_instinct_s[Instinct grade] seconds in a row; it fires once and is
## spent. Each firing logs `trigger` {squad, if, then, by}; an ability that
## cannot be used then logs `trigger_failed` {squad, reason}.
## State: BattleState.order_when (squad ID -> TRIGGER_STRIDE ints per
## trigger: if, then, n, ability index or -1, ability target (-1 none, -2
## the foe, else a squad ID), seen tick or -1, aim x, aim y), set by
## BattleOrders with the order, saved and hashed.

const TRIGGERS: Array[String] = ["foe_winds_up", "shot_incoming", "foe_lands", "ally_below_pct", "foe_in_reach", "foe_ward_down"]
const ACTIONS: Array[String] = ["hold", "fall_back", "dodge", "retarget", "ability"]
const DEFAULT_N: Array[int] = [15, 10, 0, 50, 0, 0]
const TRIGGER_STRIDE := 8
const T_IF := 0
const T_THEN := 1
const T_N := 2
const T_AB := 3
const T_TARGET := 4
const T_SEEN := 5
const T_X := 6
const T_Y := 7
const TARGET_FOE := -2


func system_name() -> StringName:
	return &"arena_triggers"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if state.order_when.is_empty():
		return
	var sq := state.squads
	var keys: Array = state.order_when.keys()
	keys.sort()
	for sid: int in keys:
		var row := sq.row_of(sid)
		if row < 0 or not sq.is_active(row) or sq.alive[row] <= 0:
			continue
		var list: PackedInt64Array = state.order_when[sid]
		var kept := PackedInt64Array()
		var delay := delay_ticks(state, row)
		for o in range(0, list.size(), TRIGGER_STRIDE):
			var t := list.slice(o, o + TRIGGER_STRIDE)
			var by := holds(state, row, t)
			if by == -1:
				t[T_SEEN] = -1
			elif t[T_SEEN] < 0:
				t[T_SEEN] = state.tick
			if by != -1 and state.tick - t[T_SEEN] >= delay:
				_fire(state, row, t, by)
				continue
			kept.append_array(t)
		if kept.is_empty():
			state.order_when.erase(sid)
		else:
			state.order_when[sid] = kept


## How many triggers squad row `row` may carry (0: none in this battle).
static func slots(state: BattleState, row: int) -> int:
	var r := state.rules
	if r.trigger_slots.is_empty():
		return 0
	var info: Dictionary = r.creature_of.get(state.squads.tmpl[row], {})
	var g := clampi(int(info.get("training", ArenaCreatures.MID_GRADE)), 1, r.trigger_slots.size())
	return r.trigger_slots[g - 1]


## The ticks squad row `row` takes to notice a trigger (Instinct).
static func delay_ticks(state: BattleState, row: int) -> int:
	var r := state.rules
	if r.trigger_delay.is_empty():
		return 0
	var info: Dictionary = r.creature_of.get(state.squads.tmpl[row], {})
	var g := clampi(int((info.get("simpl", {}) as Dictionary).get("instinct", ArenaCreatures.MID_GRADE)), 1, r.trigger_delay.size())
	return r.trigger_delay[g - 1]


## "" if `w` (the order's when list) is valid for squad row `row`, else why.
static func validate(state: BattleState, row: int, w: Variant) -> String:
	if typeof(w) != TYPE_ARRAY:
		return "when must be a list"
	var n := slots(state, row)
	if (w as Array).size() > n:
		return "conditional orders are not in this battle" if state.rules.trigger_slots.is_empty() else "it can keep %d trigger(s) in mind, not %d" % [n, (w as Array).size()]
	for t: Variant in w:
		if typeof(t) != TYPE_DICTIONARY:
			return "a trigger is an object"
		var d: Dictionary = t
		for k: String in d:
			if not k in ["if", "then", "n", "ability"]:
				return "unknown trigger field '%s'" % k
		if not TRIGGERS.has(str(d.get("if", ""))):
			return "trigger if must be one of %s" % ", ".join(TRIGGERS)
		if not ACTIONS.has(str(d.get("then", ""))):
			return "trigger then must be one of %s" % ", ".join(ACTIONS)
		if d.has("n") and (typeof(d["n"]) != TYPE_INT or int(d["n"]) < 0):
			return "trigger n must be a whole number >= 0"
		if str(d["then"]) == "ability":
			var a: Variant = d.get("ability")
			if typeof(a) != TYPE_DICTIONARY:
				return "a then ability needs an ability use"
			var ab := Abilities.index_of(state, str((a as Dictionary).get("id", "")))
			if ab < 0 or not _has(state, row, ab):
				return "it has no ability '%s'" % str((a as Dictionary).get("id", ""))
	return ""


static func _has(state: BattleState, row: int, ab: int) -> bool:
	var sid := state.squads.id_at(row)
	for aid in Abilities.of_squad(state, sid):
		if state.abilities.ability[state.abilities.row_of(aid)] == ab:
			return true
	return false


## The packed triggers of a valid when list.
static func pack(state: BattleState, w: Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	for d: Dictionary in w:
		var i := TRIGGERS.find(str(d["if"]))
		var ab := -1
		var tgt := -1
		var x := 0
		var y := 0
		if str(d["then"]) == "ability":
			var a: Dictionary = d["ability"]
			ab = Abilities.index_of(state, str(a["id"]))
			var at: Variant = a.get("target", -1)
			tgt = TARGET_FOE if typeof(at) == TYPE_STRING and at == "foe" else (int(at) if typeof(at) == TYPE_INT else -1)
			x = int(a.get("x", 0))
			y = int(a.get("y", 0))
		out.append_array(PackedInt64Array([i, ACTIONS.find(str(d["then"])), int(d.get("n", DEFAULT_N[i])), ab, tgt, -1, x, y]))
	return out


## The squad ID that sets trigger `t` off for squad row `row` now, -2 when it
## holds with no one to name, -1 when it does not hold.
static func holds(state: BattleState, row: int, t: PackedInt64Array) -> int:
	var sq := state.squads
	var r := state.rules
	var me := sq.player[row]
	match TRIGGERS[t[T_IF]]:
		"foe_winds_up":
			var ab := state.abilities
			var reach := Fixed.from_int(t[T_N])
			for i in ab.count():
				if ab.ready_at[i] <= state.tick:
					continue
				var frow := sq.row_of(ab.squad[i])
				if frow >= 0 and sq.player[frow] != me and sq.is_active(frow) and Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[frow], sq.cy[frow]) <= reach:
					return ab.squad[i]
		"shot_incoming":
			var urow := ProjectileSystem.lead_unit(state, row)
			if urow < 0:
				return -1
			var body := r.ut_body[state.units.tmpl[urow]] / 2
			var s := state.shots
			for o in range(0, s.size(), ProjectileSystem.SHOTS_STRIDE):
				var rec := s.slice(o, o + ProjectileSystem.SHOTS_STRIDE)
				if rec[ProjectileSystem.S_PLAYER] == me:
					continue
				var e := ProjectileSystem.eta(state, rec, state.units.x[urow], state.units.y[urow])
				if e[0] >= 0 and e[0] <= t[T_N] * r.beat_ticks and e[1] <= body + ProjectileSystem._aoe(state, rec):
					return rec[ProjectileSystem.S_SQUAD]
		"foe_lands":
			for o in sq.count():
				if sq.player[o] != me and sq.is_active(o) and sq.alive[o] > 0 and BattleSwitch.landing(state, o):
					return sq.id_at(o)
		"ally_below_pct":
			for o in sq.count():
				if o == row or sq.player[o] != me or not sq.is_active(o) or sq.alive[o] <= 0:
					continue
				if (sq.hp_max[o] - sq.hp_lost[o]) * 100 < sq.hp_max[o] * t[T_N]:
					return sq.id_at(o)
		"foe_in_reach":
			var best := -1
			var best_d := 0
			for o in sq.count():
				if sq.player[o] == me or not sq.is_active(o) or sq.alive[o] <= 0 or sq.seen_by[o] & BattleSquads.bit(me) == 0:
					continue
				var d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[o], sq.cy[o])
				if d <= sq.reach[row] and (best < 0 or d < best_d):
					best = o
					best_d = d
			if best >= 0:
				return sq.id_at(best)
		"foe_ward_down":
			var fx := state.effects
			for i in fx.count():
				if (r.fx.bundles[fx.bundle[i]]["ward"] as Dictionary).is_empty() or int(state.ward_hp.get(fx.id_at(i), 1)) > 0:
					continue
				var frow := sq.row_of(fx.holder_squad[i])
				if frow >= 0 and sq.player[frow] != me and sq.is_active(frow):
					return fx.holder_squad[i]
	return -1


static func _fire(state: BattleState, row: int, t: PackedInt64Array, by: int) -> void:
	var sq: BattleSquads = state.squads
	var sid := sq.id_at(row)
	var then := ACTIONS[t[T_THEN]]
	state.events.push(&"trigger", {"squad": sid, "if": TRIGGERS[t[T_IF]], "then": then, "by": by}, state.tick)
	var foe := by if by >= 0 and sq.row_of(by) >= 0 and sq.player[sq.row_of(by)] != sq.player[row] else -1
	match then:
		"hold":
			BattleOrders.set_order(state, row, BattleSquads.Order.HOLD, sq.cx[row], sq.cy[row], -1, 0)
		"fall_back":
			var p := BattleOrders.fall_back_point(state, row)
			BattleOrders.set_order(state, row, BattleSquads.Order.FALL_BACK, p[0], p[1], -1, 1)
		"dodge":
			sq.set_value(sid, &"dodge", 1)
		"retarget":
			var frow := sq.row_of(foe) if foe >= 0 else -1
			if frow >= 0 and sq.is_active(frow) and sq.seen_by[frow] & BattleSquads.bit(sq.player[row]) != 0:
				state.order_keep.erase(sid)
				BattleOrders.set_order(state, row, BattleSquads.Order.ATTACK, sq.cx[frow], sq.cy[frow], foe, sq.run[row])
			else:
				state.events.push(&"trigger_failed", {"squad": sid, "reason": "no foe to attack"}, state.tick)
		"ability":
			var a := {"id": state.rules.ab_ids[t[T_AB]]}
			if t[T_TARGET] == TARGET_FOE:
				a["target"] = foe
			elif t[T_TARGET] >= 0:
				a["target"] = t[T_TARGET]
			if BattleRules.TARGETING[state.rules.ab_targeting[t[T_AB]]] == "point":
				a["x"] = t[T_X]
				a["y"] = t[T_Y]
			var why := Abilities.validate_use(state, row, a)
			if not why.is_empty():
				state.events.push(&"trigger_failed", {"squad": sid, "reason": why}, state.tick)
			elif BattleSwitch.landing(state, row):
				Abilities.set_pending(state, row, a)
			else:
				Abilities.apply_use(state, row, a)
