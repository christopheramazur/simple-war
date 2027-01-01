class_name BattleSquads
extends SoaTable
## One row per squad, the command unit. GDD 02 §2.3-2.8, 03 §3.3.
## Squads stay in the table after destruction (destroyed = 1) so IDs held by
## events, orders and scores stay meaningful for the whole battle.
## Files that write its columns (linted by tests/sim/test_column_writers.gd):
## Writers: squad_lanes.gd, aim_fire.gd, altitude.gd, arena_preview.gd, arena_triggers.gd, melee_contact.gd, sidestep.gd, arena_shield.gd, arena_stages.gd, battle_deploy.gd, battle_orders.gd, battle_switch.gd, centroids.gd, combat_system.gd, firing_positions.gd, health_system.gd, intent_forecast.gd, movement_system.gd, pools.gd, squad_march.gd, reactions.gd, turn_resolution.gd, vision_system.gd

enum Order { HOLD, MOVE, ATTACK_MOVE, ATTACK, FALL_BACK, WITHDRAW }
## Squad slot value for a bench creature (see `slot`).
const BENCH: int = 0

## Pool columns in DataSchema.SIMPL order.
const POOLS: Array[StringName] = [&"p_stamina", &"p_instinct", &"p_morale", &"p_prowess", &"p_legend"]
const STAMINA: int = 0
const INSTINCT: int = 1
const MORALE: int = 2
const PROWESS: int = 3
const LEGEND: int = 4
## Per-squad pool capacities (fixed), same order. Effects change them via
## Pools.set_capacity, which keeps the value/capacity ratio (E3Q2).
const CAPS: Array[StringName] = [&"c_stamina", &"c_instinct", &"c_morale", &"c_prowess", &"c_legend"]

var player := PackedInt64Array()
var tmpl := PackedInt64Array()          ## BattleRules squad template index
var order := PackedInt64Array()         ## Order
var tx := PackedInt64Array()            ## order target point, fixed
var ty := PackedInt64Array()
var target := PackedInt64Array()        ## order target squad ID, -1 none
var run := PackedByteArray()            ## running (sinks Stamina)
var facing := PackedInt64Array()        ## squad facing, binary angle
var ax := PackedInt64Array()            ## formation anchor, fixed
var ay := PackedInt64Array()
## The route's current leg (BattleRoute): the anchor walks straight to wx, wy.
## route: 0 none, 1 a waypoint on the way, 2 where it stops. rx, ry: the
## destination the leg was planned for.
var route := PackedByteArray()
var wx := PackedInt64Array()
var wy := PackedInt64Array()
var rx := PackedInt64Array()
var ry := PackedInt64Array()
var cx := PackedInt64Array()            ## centroid of living units, fixed
var cy := PackedInt64Array()
var alive := PackedInt64Array()         ## living units
var form_size := PackedInt64Array()     ## units the squad spawned with (formation layout), fixed
var hp_max := PackedInt64Array()        ## total starting HP, fixed
## Longest weapon range among its units at spawn (fixed): engagement reach.
var reach := PackedInt64Array()
## HP the squad is down now (fixed): damage adds, heals pay back (sw-l1su.77).
var hp_lost := PackedInt64Array()
var destroyed := PackedByteArray()
var withdrawn := PackedByteArray()
var engaged := PackedInt64Array()       ## squad ID it is firing at, -1 none
var seen_by := PackedInt64Array()       ## bitmask of players that see it (bit = player)
var fired_tick := PackedInt64Array()
var moving := PackedByteArray()
## Firing positions (FiringPositions, sw-txnj.5): fp_stop 1 = the anchor stands
## because every armed unit has a firing position; fp_lack = tick some unit
## began lacking one, -1 none (hysteresis).
var fp_stop := PackedByteArray()
var fp_lack := PackedInt64Array()
## Order cluster (sw-txnj.14, GDD 02 §2.14 Clusters): squads given one shared
## order hold the squad ID of the cluster's first lead, -1 none. The lead
## each tick is the cluster's lowest active row (MovementSystem.cluster_leads).
var cluster := PackedInt64Array()
## Targeting policy override (index in DataSchema.FIRE_POLICIES), -1 = the
## ruleset's fire.policy (sw-pd2l.4). Set by workshop patches today.
var fire_policy := PackedInt64Array()
## Pinned pools: bit (1 << pool) set = that pool ignores every flow, so it
## holds its value (Pools.flow). Workshop and Lab only, set by a patch
## (sw-pd2l.5: Prowess pinned at a band).
var pinned := PackedInt64Array()
var reaction := PackedInt64Array()      ## queued reaction (ability index), -1 none
var reaction_trigger := PackedInt64Array()  ## enemy squad ID that triggers it
var dmg_dealt := PackedInt64Array()     ## remainder accumulators for "per 10" Legend floats
var dmg_taken := PackedInt64Array()
var p_stamina := PackedInt64Array()
var p_instinct := PackedInt64Array()
var p_morale := PackedInt64Array()
var p_prowess := PackedInt64Array()
var p_legend := PackedInt64Array()
var c_stamina := PackedInt64Array()
var c_instinct := PackedInt64Array()
var c_morale := PackedInt64Array()
var c_prowess := PackedInt64Array()
var c_legend := PackedInt64Array()
## Arena bench slot (sw-l1su.8, arena 01 §2.6): -1 unslotted (every core
## squad, fights as before), BENCH = on the bench (alive, keeps its HP, not on
## the field), 1 and up = the field slot it fills. Hashed only when set.
var slot := PackedInt64Array()
## Arena switching (sw-l1su.10, BattleSwitch): the first tick the creature may
## act (-1 none, it may act), the first tick its landing damage bonus applies
## (-1 none), and the turn it was switched in (-1 never). Hashed only once set.
var act_tick := PackedInt64Array()
var bonus_tick := PackedInt64Array()
var switched_turn := PackedInt64Array()
## Tick-exact entry (sw-l1su.13, arena 01 §2.6, gap G6): a creature switched
## in waits on the bench, already placed at its landing point, until
## `entry_tick` (-1 none); ArenaEntry then puts it in `entry_slot`. Hashed
## only once set.
var entry_tick := PackedInt64Array()
var entry_slot := PackedInt64Array()
## The sidestep (sw-l1su.81): `dodge` 1 while its order allows it to step out
## of a shot's line (order "dodge"), `dodge_tick` the tick it last stepped
## (-1 never). Hashed only once set.
var dodge := PackedInt64Array()
var dodge_tick := PackedInt64Array()
## Melee (sw-l1su.20): the tick of its last contact with a foe and that foe
## (MeleeContact; -1 none).
var lock_tick := PackedInt64Array()
var lock_foe := PackedInt64Array()
## Altitude (sw-l1su.85, Altitude): 0 ground, 1 low air, 2 high air, and the
## tick a hop ends (-1: it stays).
var alt := PackedInt64Array()
var alt_until := PackedInt64Array()
## The facing the squad's order ends on (binary angle, -1 none; BattleOrders
## "facing"). Hashed only once set.
var end_facing := PackedInt64Array()
## Stat stages (sw-l1su.18, arena 02 §2.7; ArenaStages owns every write):
## attack, defence, speed, accuracy and evasion, each -6..+6, and the bits
## (1 << ArenaStages stat) of the stages changed this turn, which skip the
## turn-end decay. Hashed only once set.
var stg_atk := PackedInt64Array()
var stg_def := PackedInt64Array()
var stg_spd := PackedInt64Array()
var stg_acc := PackedInt64Array()
var stg_eva := PackedInt64Array()
var stg_set := PackedInt64Array()
## The last turn the squad landed a hit (sw-l1su.41, arena 02 R-MO1, R-MO2):
## pools with idle_loss_per_turn lose it at the end of a turn without one.
## -1 never. Hashed only once set.
var landed_turn := PackedInt64Array()
## Diminishing shields (sw-l1su.27): the turn the squad last raised a shield
## and how many it raised in a row. Hashed only once set.
var shield_turn := PackedInt64Array()
var shield_run := PackedInt64Array()
## Confusion (sw-l1su.22): volleys the squad began while confused; every
## third goes to a friend in reach. Hashed only once set.
var confuse_n := PackedInt64Array()
## Momentum model (GDD 02 §2.16, SquadMarch): the width its route was planned
## for (cells, GapCheck.need); 1 while it can't get to where it is sent; 1
## while its rear leads (SquadLayout). `held` 1 = ordered to hold, 0 with
## Order.HOLD = idle (BattleOrders). Hashed only once set.
var need := PackedInt64Array()
var blocked := PackedInt64Array()
var about := PackedInt64Array()
var held := PackedInt64Array()
## Lanes inside a squad (SquadLanes): how its places differ from the drawn
## formation (0: not at all), and the tick that last changed (0: never). Hashed
## only once set.
var arranged := PackedInt64Array()
var arranged_tick := PackedInt64Array()


func _init() -> void:
	super(&"squad")
	for c: StringName in [&"player", &"tmpl", &"order", &"tx", &"ty", &"run", &"facing", &"ax", &"ay",
			&"cx", &"cy", &"alive", &"form_size", &"hp_max", &"reach", &"hp_lost", &"destroyed", &"withdrawn",
			&"seen_by", &"moving", &"dmg_dealt", &"dmg_taken", &"route", &"wx", &"wy", &"rx", &"ry", &"fp_stop", &"pinned",
			&"p_stamina", &"p_instinct", &"p_morale", &"p_prowess", &"p_legend",
			&"c_stamina", &"c_instinct", &"c_morale", &"c_prowess", &"c_legend"]:
		declare(c, 0)
	for c: StringName in [&"target", &"engaged", &"fired_tick", &"reaction", &"reaction_trigger", &"fp_lack", &"cluster", &"fire_policy"]:
		declare(c, -1)
	declare_sparse(&"slot", -1)
	# The facing an order ends on (sw-iqil follow-up): a binary angle, -1 for
	# none. A standing squad turns to it; its units wheel into the turned
	# formation at their own turn rate.
	for c: StringName in [&"act_tick", &"bonus_tick", &"switched_turn", &"end_facing", &"entry_tick", &"entry_slot", &"dodge_tick"]:
		declare_sparse(c, -1)
	for c: StringName in [&"stg_atk", &"stg_def", &"stg_spd", &"stg_acc", &"stg_eva", &"stg_set", &"shield_run", &"confuse_n"]:
		declare_sparse(c, 0)
	for c: StringName in [&"landed_turn", &"shield_turn"]:
		declare_sparse(c, -1)
	declare_sparse(&"dodge", 0)
	for c: StringName in [&"lock_tick", &"lock_foe", &"alt_until"]:
		declare_sparse(c, -1)
	declare_sparse(&"alt", 0)
	for c: StringName in [&"need", &"blocked", &"about", &"held", &"arranged", &"arranged_tick"]:
		declare_sparse(c, 0)


func is_active(row: int) -> bool:
	return destroyed[row] == 0 and withdrawn[row] == 0 and slot[row] != BENCH


## On the bench: alive and not destroyed or withdrawn, but not on the field.
func is_bench(row: int) -> bool:
	return slot[row] == BENCH and destroyed[row] == 0 and withdrawn[row] == 0 and alive[row] > 0


## Switched in and still in flight (sw-l1su.13): on the bench (it counts as a
## reserve) but on its way to `entry_slot`, so it cannot be sent in again.
func is_arriving(row: int) -> bool:
	return entry_tick[row] >= 0


## On the bench and free to be sent in: not already arriving.
func is_sendable(row: int) -> bool:
	return is_bench(row) and entry_tick[row] < 0


## Player bit for seen_by masks.
static func bit(player_id: int) -> int:
	return 1 << player_id
