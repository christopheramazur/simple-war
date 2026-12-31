class_name BattleUnits
extends SoaTable
## One row per simulated model (Unit). GDD 02 §2.1, 03 §3.2.
## Files that write its columns (linted by tests/sim/test_column_writers.gd):
## Writers: arena_shield.gd, arena_strike.gd, arena_terrain.gd, battle_deploy.gd, combat_system.gd, damage_pipeline.gd, firing_positions.gd, health.gd, health_system.gd, movement_system.gd, projectile_system.gd, melee_contact.gd, separation.gd, sidestep.gd, squad_layout.gd, squad_motion.gd, target_policy.gd

var squad := PackedInt64Array()        ## owning squad ID
var tmpl := PackedInt64Array()         ## BattleRules unit template index
## Weapon (-1 = none) and defense profile indices: the template's, or an
## item's from the War Chest (R3Q7).
var weapon := PackedInt64Array()
var defense := PackedInt64Array()
var slot := PackedInt64Array()         ## formation slot within the squad
var x := PackedInt64Array()            ## fixed
var y := PackedInt64Array()            ## fixed
var facing := PackedInt64Array()       ## binary angle
var speed := PackedInt64Array()        ## current speed, fixed per tick
var moving := PackedByteArray()        ## moved this tick
var hp := PackedInt64Array()            ## fixed; dead at <= 0 (E3Q1)
var hp_max := PackedInt64Array()        ## fixed; effects change it via Health.set_max
## The unit's own maximum before effects, 0 for its template's (a workshop
## dummy or patch, sw-n4gy).
var hp_base := PackedInt64Array()
var temp_hp := PackedInt64Array()      ## wards and shields (R7Q1)
var cooldown := PackedInt64Array()     ## ticks until it may fire
var ammo := PackedInt64Array()
var reload := PackedInt64Array()       ## ticks of reload left
var acc_hit := PackedInt64Array()      ## accuracy accumulator, fixed (R2Q6)
var acc_evade := PackedInt64Array()    ## unused since evasion cuts damage (saves hold it)
var acc_block := PackedInt64Array()    ## block accumulator, percent points
## Prowess fire policy accumulators (TargetPolicy, sw-pd2l.5), fixed: the
## carried fraction of the focus width K, and coordination percent points.
var acc_focus := PackedInt64Array()
var acc_coord := PackedInt64Array()
var hits := PackedInt64Array()         ## hits landed, for "every Nth" crits
var fired_tick := PackedInt64Array()   ## last tick it fired, -1 never
## Firing position under attack orders (FiringPositions, sw-txnj.5): fpos is
## FiringPositions.NONE / HAS / LACKS / UNACHIEVABLE; fx, fy the point (fixed)
## while HAS.
var fpos := PackedByteArray()
var fx := PackedInt64Array()
var fy := PackedInt64Array()
## 1 while a unit of another squad stands within 1.5 x their separation
## distance (Separation, sw-txnj.12; set by each tick's separation pass).
var crowded := PackedByteArray()
## Velocity, fixed metres per tick (momentum model, SquadMotion). Hashed only
## once set.
var vx := PackedInt64Array()
var vy := PackedInt64Array()


func _init() -> void:
	super(&"unit")
	for c: StringName in [&"squad", &"tmpl", &"weapon", &"defense", &"slot", &"x", &"y", &"facing", &"speed", &"moving",
			&"hp", &"hp_max", &"temp_hp", &"cooldown", &"ammo", &"reload", &"acc_hit", &"acc_evade",
			&"acc_block", &"acc_focus", &"acc_coord", &"hits", &"fpos", &"fx", &"fy", &"crowded"]:
		declare(c, 0)
	declare(&"fired_tick", -1)
	declare_sparse(&"hp_base")
	declare_sparse(&"vx")
	declare_sparse(&"vy")


## The maximum HP of unit row `row` before effects.
func base_hp(row: int, r: BattleRules) -> int:
	return hp_base[row] if hp_base[row] > 0 else r.ut_hp[tmpl[row]]


## Units leave in order: the rows behind the one that goes move up by one, so
## row order stays the order the units were spawned in. The base table fills
## the gap with its last row, which is always a unit of the last side: that
## side's squads then fired and were hit in a shuffled order while the first
## side's kept theirs (GDD 02 §2.4, Fair sides). Costs one pass over the rows
## behind, for a death only.
func despawn(id: int) -> bool:
	if not is_alive(id):
		return false
	var slot := slot_of(id)
	var row := _slot_row[slot]
	for name in _column_names:
		var col: Variant = take_column(name)
		col.remove_at(row)
		put_column(name, col)
	_row_slot.remove_at(row)
	for r in range(row, _row_slot.size()):
		_slot_row[_row_slot[r]] = r
	_slot_row[slot] = -1
	_free_slots.append(slot)
	return true
