class_name BattleSwitch
extends RefCounted
## Voluntary switches in the arena (sw-l1su.10; arena 01 §2.6, §2.7, build
## step 5). A `switch` handler command is checked when it is given (refusal,
## with the reason the caller gets back) and executed at Reveal, after the
## turn's orders (execute).
##
## Tick-exact entry (sw-l1su.13, step 8, gap G6; flight from sw-l1su.69):
## the recall is at Reveal (the turn's tick 0): the outgoing creature leaves
## the field and every attack on it is lost (target_lost). The incoming one is
## placed at its landing point but stays on the bench, arriving, for its
## flight (flight_ticks); ArenaEntry puts it in its slot at entry_tick. From
## then it can be targeted, takes landing_pct percent of damage and cannot act
## until act_tick (its recovery, recovery_ticks). Recall, entry, landing and
## the bonus are per squad columns (BattleSquads.entry_tick, entry_slot,
## act_tick, bonus_tick, switched_turn), hashed only once set.
##
## Refusal reasons are the 01 §2.7 codes, returned as the command's error
## text: "fainted", "already on field", "not in roster", "no bench",
## "no fielded creature in slot N", "locked: switched in last turn",
## "landing", "a second switch in one turn is refused", and
## "switching is not allowed in this format".
##
## A forced switch (sw-l1su.12; arena 01 §2.8) fills a slot a faint emptied.
## It recalls nothing, so it has no recall lock or landing check, and it does
## not count against the per-turn limit.

const ERR_OUTSIDE_ARC := "the landing point is outside the deploy arc"
const ERR_NOT_ALLOWED := "switching is not allowed in this format"
const ERR_SECOND := "a second switch in one turn is refused"
const ERR_BAD_TYPES := "switch needs an integer slot and an integer squad id"
const ERR_NO_BENCH := "no bench"
const ERR_FAINTED := "fainted"
const ERR_ON_FIELD := "already on field"
const ERR_NOT_ROSTER := "not in roster"
const ERR_LOCKED := "locked: switched in last turn"
const ERR_LANDING := "landing"
const ERR_SENT := "already sent in this turn"
const ERR_ARRIVING := "arriving"


## The reason the switch `c` is refused now, or "" if it is accepted.
## `switches` counts the voluntary switch commands this handler already gave
## this turn (forced ones are not counted).
static func refusal(state: BattleState, player: int, c: Dictionary, switches: int) -> String:
	var r := state.rules
	var sq := state.squads
	if r.switch_per_turn < 1:
		return ERR_NOT_ALLOWED
	if c.has("x") or c.has("y"):
		if typeof(c.get("x")) != TYPE_INT or typeof(c.get("y")) != TYPE_INT:
			return ERR_BAD_TYPES
		if not in_arc(state, player, int(c["x"]), int(c["y"])):
			return ERR_OUTSIDE_ARC
	var slot: Variant = c.get("slot", null)
	var into: Variant = c.get("in", null)
	if typeof(slot) != TYPE_INT or typeof(into) != TYPE_INT:
		return ERR_BAD_TYPES
	var forced := is_forced_slot(state, player, int(slot))
	if not forced and switches >= r.switch_per_turn:
		return ERR_SECOND
	if not has_bench(state, player):
		return ERR_NO_BENCH
	var in_row := sq.row_of(int(into))
	if in_row < 0 or sq.player[in_row] != player:
		return ERR_NOT_ROSTER
	if sq.destroyed[in_row] != 0:
		return ERR_FAINTED
	if sq.is_arriving(in_row):
		return ERR_ARRIVING
	if sq.slot[in_row] == BattleSquads.BENCH:
		if not sq.is_bench(in_row):
			return ERR_NOT_ROSTER
	elif sq.slot[in_row] > 0:
		return ERR_ON_FIELD
	else:
		return ERR_NOT_ROSTER
	if forced:
		return ""
	var out_row := fielded_row(state, player, int(slot))
	if out_row < 0:
		return "no fielded creature in slot %d" % int(slot)
	if sq.switched_turn[out_row] >= 0 and (state.turn + 1) - sq.switched_turn[out_row] <= r.switch_lock_turns:
		return ERR_LOCKED
	if sq.act_tick[out_row] >= 0 and state.tick < sq.act_tick[out_row]:
		return ERR_LANDING
	return ""


## The centre of `player`'s deploy arc (fixed [x, y]): the midpoint of its
## own edge (the west edge for the first side, the east for the other).
static func arc_centre(state: BattleState, player: int) -> PackedInt64Array:
	var r := state.rules
	var x := 0 if ArenaPreview._side_index(r, player) == 0 else Fixed.from_int(r.width)
	return PackedInt64Array([x, Fixed.from_int(r.height) / 2])


## `player`'s deploy arc radius (fixed metres): its own (set_command), else the
## format's at command grade 3. 0 when the format has no arc.
static func arc_radius(state: BattleState, player: int) -> int:
	if state.deploy_arc.has(player):
		return int(state.deploy_arc[player])
	return state.rules.deploy_arc_m + 2 * state.rules.deploy_arc_per_m


## Sets `player`'s deploy arc from its handler's command grade (1-5).
static func set_command(state: BattleState, player: int, command: int) -> void:
	if state.rules.deploy_arc_m <= 0:
		return
	state.deploy_arc[player] = state.rules.deploy_arc_m + (clampi(command, 1, 5) - 1) * state.rules.deploy_arc_per_m


## Whether (x, y) (fixed) is inside `player`'s deploy arc (always true with
## no arc) and on the field.
static func in_arc(state: BattleState, player: int, x: int, y: int) -> bool:
	var r := state.rules
	if x < 0 or y < 0 or x >= Fixed.from_int(r.width) or y >= Fixed.from_int(r.height):
		return false
	if r.deploy_arc_m <= 0:
		return true
	var c := arc_centre(state, player)
	return Fixed.distance(c[0], c[1], x, y) <= arc_radius(state, player)


## Executes an accepted switch at Reveal: the slot's creature is recalled to
## the bench (keeping its HP and pools, its readying lost), the benched one
## takes the slot and lands. Both creatures' orders are held, and the
## outgoing creature's order is logged as void when it had one. A forced
## switch has no outgoing creature (the slot is empty), so nothing is recalled.
static func execute(state: BattleState, player: int, c: Dictionary) -> void:
	var r := state.rules
	var sq := state.squads
	var slot := int(c["slot"])
	var out_row := fielded_row(state, player, slot)
	var in_id := int(c["in"])
	var in_row := sq.row_of(in_id)
	var out_id := -1
	var t := state.tick
	var turn := state.turn + 1
	if out_row >= 0:
		out_id = sq.id_at(out_row)
		if sq.order[out_row] != BattleSquads.Order.HOLD:
			state.events.push(&"orders_void", {"squad": out_id, "reason": "switching"}, t)
		_targets_lost(state, out_id)
		_left_field(state, out_id)
		_hold(state, out_row)
		sq.set_value(out_id, &"slot", BattleSquads.BENCH)
		sq.set_value(out_id, &"engaged", -1)
		sq.set_value(out_id, &"reaction", -1)
		sq.set_value(out_id, &"reaction_trigger", -1)
		# A recalled creature keeps no stat stage (arena 02 §2.7, sw-l1su.18).
		if ArenaStages.any(state):
			ArenaStages.clear(state, out_row)
	_hold(state, in_row)
	# It lands at the chosen point in the deploy arc, else on its slot's stand
	# (sw-l1su.68).
	if not r.stands.is_empty():
		var mirror := ArenaPreview._side_index(r, player) > 0
		var at := PackedInt64Array([int(c["x"]), int(c["y"])]) if c.has("x") else ArenaPreview.stand(r, mini(slot, r.stands.size()), mirror)
		BattleDeploy.place(state, in_id, at[0], at[1], ArenaPreview._side_facing(r, player),
			PackedInt64Array([0, 0, Fixed.from_int(r.width), Fixed.from_int(r.height)]))
	var flight := flight_ticks(state, player, in_row)
	sq.set_value(in_id, &"entry_slot", slot)
	sq.set_value(in_id, &"entry_tick", t + flight)
	sq.set_value(in_id, &"bonus_tick", t + flight)
	sq.set_value(in_id, &"act_tick", t + flight + recovery_ticks(state, in_row))
	sq.set_value(in_id, &"switched_turn", turn)
	state.events.push(&"switch", {"player": player, "slot": slot, "out": out_id, "in": in_id,
		"turn": turn, "entry_tick": t + flight, "can_act_tick": sq.act_tick[in_row], "forced": out_row < 0}, t)


## Puts arriving squad `sid` into its slot (ArenaEntry, at its entry tick):
## it is on the field from now on, where it was placed at Reveal.
static func enter(state: BattleState, sid: int) -> void:
	var sq := state.squads
	var row := sq.row_of(sid)
	var slot := sq.entry_slot[row]
	sq.set_value(sid, &"entry_tick", -1)
	sq.set_value(sid, &"entry_slot", -1)
	sq.set_value(sid, &"slot", slot)
	state.events.push(&"entry", {"player": sq.player[row], "squad": sid, "slot": slot,
		"act_tick": sq.act_tick[row]}, state.tick)


## Every squad with an attack order on `sid` (just recalled) loses it this
## turn (arena 01 §2.10 rule 1): logged as target_lost; CombatSystem's
## pick_target finds no target, and ArenaRetask retasks where the format has it.
static func _targets_lost(state: BattleState, sid: int) -> void:
	var sq := state.squads
	for row in sq.count():
		if sq.order[row] == BattleSquads.Order.ATTACK and sq.target[row] == sid and sq.is_active(row):
			state.events.push(&"target_lost", {"squad": sq.id_at(row), "target": sid, "reason": "recalled"}, state.tick)


## Squad `sid` was recalled (arena 01 §2.10 rules 4 and 5, G9): an ability
## it is readying is lost, held states that list lose_on "recalled" end, and
## effects lasting until_left_field end (Effects.left_field).
static func _left_field(state: BattleState, sid: int) -> void:
	var t := state.abilities
	var ids := PackedInt64Array()
	for row in t.count():
		if t.squad[row] == sid and t.on[row] == 1 and t.ready_at[row] >= 0:
			ids.append(t.id_at(row))
	for aid in ids:
		Abilities.lose(state, aid, -1)
	Abilities.on_event(state, "recalled", sid, -1)
	Effects.left_field(state, sid)


## Whether `player` has a creature arriving into `slot` (sw-l1su.13).
static func arriving_in(state: BattleState, player: int, slot: int) -> bool:
	var sq := state.squads
	for row in sq.count():
		if sq.player[row] == player and sq.entry_slot[row] == slot and sq.is_arriving(row):
			return true
	return false


## Whether the switch command `c` of `player` is a forced one (its slot is empty
## after a faint, see is_forced_slot). `c["slot"]` must be an int.
static func is_forced_command(state: BattleState, player: int, c: Dictionary) -> bool:
	return is_forced_slot(state, player, int(c["slot"]))


## Whether field slot `slot` of `player` is empty because a creature there
## fainted, with a bench to send in (arena 01 §2.8). Only formats that switch
## have forced slots; a slot with no format is never forced.
static func is_forced_slot(state: BattleState, player: int, slot: int) -> bool:
	var r := state.rules
	return r.switch_per_turn >= 1 and slot >= 1 and slot <= r.format_active \
		and fielded_row(state, player, slot) < 0 and has_bench(state, player) \
		and not arriving_in(state, player, slot)


## The forced slots of `player` in slot order: the prompt at the next Planning
## (arena 01 §2.8 rules 3 and 8). [] when there are none.
static func forced_slots(state: BattleState, player: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for slot in range(1, state.rules.format_active + 1):
		if is_forced_slot(state, player, slot):
			out.append(slot)
	return out


## The timeout default (arena 01 §2.8 rule 6, G11): for each forced slot that
## `held` (the player's commands this turn) does not fill, the first living
## bench creature in roster order that neither `held` nor an earlier default
## sends in. Returns switch commands flagged "default": true; [] when none.
static func forced_defaults(state: BattleState, player: int, held: Array) -> Array:
	var sq := state.squads
	var used := {}
	var filled := {}
	for c: Variant in held:
		if typeof(c) == TYPE_DICTIONARY and str((c as Dictionary).get("type", "")) == "switch":
			used[int(c["in"])] = true
			filled[int(c["slot"])] = true
	var out := []
	for slot: int in forced_slots(state, player):
		if filled.has(slot):
			continue
		for row in sq.count():
			var sid := sq.id_at(row)
			if sq.player[row] == player and sq.is_sendable(row) and not used.has(sid):
				used[sid] = true
				out.append({"type": "switch", "slot": slot, "in": sid, "default": true})
				break
	return out


## The squad row of `player`'s creature fielded in `slot`, or -1.
static func fielded_row(state: BattleState, player: int, slot: int) -> int:
	var sq := state.squads
	var out := -1
	for row in sq.count():
		if sq.player[row] == player and sq.slot[row] == slot and sq.is_active(row) and sq.alive[row] > 0:
			out = row
	return out


## Whether `player` has a living creature on the bench it can send in (not
## one already arriving).
static func has_bench(state: BattleState, player: int) -> bool:
	var sq := state.squads
	for row in sq.count():
		if sq.player[row] == player and sq.is_sendable(row):
			return true
	return false


## The ticks squad row `row` (placed) is in flight after a switch-in
## (sw-l1su.69): the format's deploy_ticks, plus deploy_ticks_per_10m for each
## 10 m from `player`'s deploy arc centre to where it lands.
static func flight_ticks(state: BattleState, player: int, row: int) -> int:
	var r := state.rules
	if r.switch_deploy_per_10m <= 0 or r.deploy_arc_m <= 0:
		return r.switch_deploy_ticks
	var c := arc_centre(state, player)
	var d := Fixed.distance(c[0], c[1], state.squads.cx[row], state.squads.cy[row])
	return r.switch_deploy_ticks + d * r.switch_deploy_per_10m / (10 * Fixed.ONE)


## The ticks squad row `row` takes to recover once it lands (sw-l1su.69):
## the format's landing_ticks, longer for a low Instinct grade (it is slow to
## read the field) and low training (slow to take its handler's cue),
## shorter for high ones: landing_ticks x (100 + instinct_pct x (3 - Instinct)
## + training_pct x (3 - training)) / 100, at least 1 when landing_ticks > 0.
## A squad that is not a creature takes landing_ticks.
static func recovery_ticks(state: BattleState, row: int) -> int:
	var r := state.rules
	var base := r.switch_landing_ticks
	var info: Dictionary = r.creature_of.get(state.squads.tmpl[row], {})
	if base <= 0 or info.is_empty():
		return base
	var inst := int((info.get("simpl", {}) as Dictionary).get("instinct", ArenaCreatures.MID_GRADE))
	var trn := clampi(int(info.get("training", ArenaCreatures.MID_GRADE)), 1, 5)
	var pct := 100 + r.switch_landing_instinct_pct * (ArenaCreatures.MID_GRADE - inst) \
		+ r.switch_landing_training_pct * (ArenaCreatures.MID_GRADE - trn)
	return maxi(1, base * maxi(pct, 0) / 100)


## Whether squad row `row` is landing this tick: it is on the field but cannot act.
static func landing(state: BattleState, row: int) -> bool:
	var at := state.squads.act_tick[row]
	return at >= 0 and state.tick < at


## The damage a hit on squad row `trow` deals this tick: the landing bonus
## (landing_pct percent) over the last landing ticks of its window, else `dmg`.
static func landed_damage(state: BattleState, trow: int, dmg: int) -> int:
	var sq := state.squads
	var from := sq.bonus_tick[trow]
	if from < 0 or state.tick < from or state.tick >= sq.act_tick[trow]:
		return dmg
	return dmg * state.rules.switch_landing_pct / 100


## Holds a squad's orders (BattleOrders.set_order): no move, no target.
static func _hold(state: BattleState, row: int) -> void:
	var sq := state.squads
	BattleOrders.set_order(state, row, BattleSquads.Order.HOLD, sq.cx[row], sq.cy[row], -1, 0)
