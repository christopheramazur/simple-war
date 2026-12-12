class_name ArenaStages
extends RefCounted
## Stat stages (sw-l1su.18, arena 02 §2.7). A stage is a counter, not a
## modifier: one integer per stat on the squad (BattleSquads stg_* columns,
## sparse, so a battle that never stages hashes as before), -6..+6, with a
## percent per step (STAGE_PCT). The `stage` effect op changes it (R-S1:
## clamped). At the end of every turn each stage that did not change during
## the turn moves one step toward zero (R-S3). Stages live only in a battle
## (R-S4).
##
## Who reads them:
## - the strike op: attack and defence (the formula's A and D; a crit takes
##   the lower of the effective and base defence), accuracy and evasion
##   (R-A2);
## - every other hit on a creature: the defence stage scales it in the
##   pipeline's matchup step (DamagePipeline);
## - the body weapon's shots (CombatSystem): attack scales their damage and
##   accuracy their accuracy, read only while some squad holds a stage;
## - speed, as one "more" modifier on movement.walk and movement.run added
##   when EffectSystem rebuilds the modifier lists (R-S2: where "more" sits).
##   A squad without a stage adds nothing.

enum Stat { ATTACK, DEFENCE, SPEED, ACCURACY, EVASION }
const NAMES: Array[String] = ["attack", "defence", "speed", "accuracy", "evasion"]
const COLUMNS: Array[StringName] = [&"stg_atk", &"stg_def", &"stg_spd", &"stg_acc", &"stg_eva"]
const MIN_STAGE: int = -6
const MAX_STAGE: int = 6
## Percent by stage, -6 to +6 (arena 02 §3.3).
const STAGE_PCT: Array[int] = [25, 28, 33, 40, 50, 66, 100, 150, 200, 250, 300, 350, 400]
## The sim stats each stage drives through a "more" modifier.
const DRIVES: Dictionary = {
	Stat.SPEED: [&"movement.walk", &"movement.run"],
}
const SOURCE: String = "stage"


## The stage of `stat` for squad row `srow` (0 for a bad row).
static func stage(state: BattleState, srow: int, stat: int) -> int:
	if srow < 0:
		return 0
	return int((state.squads.get(COLUMNS[stat]) as PackedInt64Array)[srow])


## The stage's percent (100 at stage 0).
static func pct(stage_value: int) -> int:
	return STAGE_PCT[clampi(stage_value, MIN_STAGE, MAX_STAGE) - MIN_STAGE]


## `base` after the squad's stage of `stat` (R-S2: one rounding, half up).
static func apply(state: BattleState, srow: int, stat: int, base: int) -> int:
	var s := stage(state, srow, stat)
	return base if s == 0 else Fixed.round_div(base * pct(s), 100)


## Adds `steps` to a stage, clamped (R-S1), and marks it changed this turn.
## Returns the change that applied. Pushes a `stage_changed` event.
static func change(state: BattleState, srow: int, stat: int, steps: int) -> int:
	var sq: BattleSquads = state.squads
	if srow < 0 or steps == 0 or not sq.is_active(srow):
		return 0
	var col: PackedInt64Array = sq.take_column(COLUMNS[stat])
	var before := col[srow]
	col[srow] = clampi(before + steps, MIN_STAGE, MAX_STAGE)
	var applied := col[srow] - before
	sq.put_column(COLUMNS[stat], col)
	var set_bits: PackedInt64Array = sq.take_column(&"stg_set")
	set_bits[srow] |= 1 << stat
	sq.put_column(&"stg_set", set_bits)
	state.events.push(&"stage_changed", {"squad": sq.id_at(srow), "stat": NAMES[stat],
		"stage": col[srow], "by": applied}, state.tick)
	return applied


## Turn-end decay (R-S3): every stage not changed this turn moves one step
## toward zero; then the changed bits clear. Squads in row order.
static func turn_end(state: BattleState) -> void:
	var sq: BattleSquads = state.squads
	if not any(state):
		return
	var set_bits: PackedInt64Array = sq.take_column(&"stg_set")
	for stat in COLUMNS.size():
		var col: PackedInt64Array = sq.take_column(COLUMNS[stat])
		for row in sq.count():
			if col[row] != 0 and set_bits[row] & (1 << stat) == 0:
				col[row] -= signi(col[row])
		sq.put_column(COLUMNS[stat], col)
	for row in sq.count():
		set_bits[row] = 0
	sq.put_column(&"stg_set", set_bits)


## Whether any squad holds a stage or a change bit.
static func any(state: BattleState) -> bool:
	var sq: BattleSquads = state.squads
	for c: StringName in COLUMNS:
		if _nonzero(sq.get(c)):
			return true
	return _nonzero(sq.stg_set)


## Whether any squad has a stage that drives a sim stat (speed):
## EffectSystem must then rebuild the modifier lists.
static func drives_any(state: BattleState) -> bool:
	return _nonzero(state.squads.stg_spd)


## The "more" modifiers of a squad's stages, added by EffectSystem._rebuild:
## [stat id, StatModifier] pairs (empty with no stage).
static func modifiers(state: BattleState, srow: int) -> Array:
	var out := []
	for stat: int in DRIVES:
		var s := stage(state, srow, stat)
		if s == 0:
			continue
		for id: StringName in DRIVES[stat]:
			out.append(StatModifier.make(String(id), StatModifier.Kind.MORE, Fixed.from_int(pct(s) - 100), SOURCE))
	return out


## Clears every stage (R-S4; a switch-out keeps none: arena 02 §2.7).
static func clear(state: BattleState, srow: int) -> void:
	var sq: BattleSquads = state.squads
	for c: StringName in COLUMNS + [&"stg_set"]:
		var col: PackedInt64Array = sq.take_column(c)
		col[srow] = 0
		sq.put_column(c, col)


static func _nonzero(col: PackedInt64Array) -> bool:
	return col.count(0) != col.size()
