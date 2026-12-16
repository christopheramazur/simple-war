class_name Stats
extends RefCounted
## Effective stat values (GDD 02 §2.13, E1Q3). Systems pass the base value
## they already have and get back the value with every active modifier
## applied. Modifiers on a squad apply to the squad's stats and to all of
## its units; modifiers on a unit apply to that unit only. EffectSystem
## rebuilds the modifier lists at the start of every tick.

static var _defs: Dictionary = {}  # StringName -> StatDef
## Shared empty defaults for the lookups below (read only, never stored).
static var _NONE: Array = []
static var _NO_STATS: Dictionary = {}


## Fills the definition cache with every registered stat, so a battle run
## on a worker thread (IntentForecast.job) only ever reads it.
static func warm(rules: BattleRules) -> void:
	if rules == null or rules.stats == null:
		return
	for id in rules.stats.ids():
		var k := StringName(id)
		if not _defs.has(k):
			_defs[k] = rules.stats.find(id)


static func def_of(state: BattleState, stat: StringName) -> StatDef:
	var d: StatDef = _defs.get(stat)
	if d == null:
		d = state.rules.stats.find(String(stat))
		assert(d != null, "Stats: unregistered stat %s" % stat)
		_defs[stat] = d
	return d


## Benchmark timer (sw-4sc0). When `timing` is on, the tick-path reads below
## add their wall time to `read_usec` and count themselves in `reads`; the
## clock is read only then. Off in play: one bool test per read, and no
## effect on any result.
static var timing: bool = false
static var read_usec: int = 0
static var reads: int = 0


static func squad(state: BattleState, srow: int, stat: StringName, base: int) -> int:
	var t0 := Time.get_ticks_usec() if timing else 0
	var v := base
	if state.mod_stats.has(stat):
		var by_stat: Dictionary = state.squad_mods.get(state.squads.id_at(srow), _NO_STATS)
		var mods: Array = by_stat.get(stat, _NONE)
		if not mods.is_empty():
			v = StatCalc.value(def_of(state, stat), base, mods, _NONE)
	if timing:
		_tally(t0)
	return v


static func unit(state: BattleState, urow: int, stat: StringName, base: int) -> int:
	var t0 := Time.get_ticks_usec() if timing else 0
	var v := base
	if state.mod_stats.has(stat):
		var s_by: Dictionary = state.squad_mods.get(state.units.squad[urow], _NO_STATS)
		var u_by: Dictionary = state.unit_mods.get(state.units.id_at(urow), _NO_STATS)
		var sm: Array = s_by.get(stat, _NONE)
		var um: Array = u_by.get(stat, _NONE)
		if not (sm.is_empty() and um.is_empty()):
			v = StatCalc.value(def_of(state, stat), base, sm, um)
	if timing:
		_tally(t0)
	return v


## Whether a unit's stat has any modifier (its squad's or its own). False
## means unit() returns its base, so a caller in a hot loop may skip the call.
static func unit_has_mods(state: BattleState, urow: int, stat: StringName) -> bool:
	var t0 := Time.get_ticks_usec() if timing else 0
	var has := false
	if state.mod_stats.has(stat):
		var s: Dictionary = state.squad_mods.get(state.units.squad[urow], _NO_STATS)
		var u: Dictionary = state.unit_mods.get(state.units.id_at(urow), _NO_STATS)
		has = s.has(stat) or u.has(stat)
	if timing:
		_tally(t0)
	return has


## Whether any active modifier touches this squad stat.
static func squad_has_mods(state: BattleState, srow: int, stat: StringName) -> bool:
	var t0 := Time.get_ticks_usec() if timing else 0
	var has: bool = state.mod_stats.has(stat) and state.squad_mods.get(state.squads.id_at(srow), _NO_STATS).has(stat)
	if timing:
		_tally(t0)
	return has


static func _tally(t0: int) -> void:
	read_usec += Time.get_ticks_usec() - t0
	reads += 1


## As `squad`, with the step trace for the inspection window.
static func squad_trace(state: BattleState, srow: int, stat: StringName, base: int) -> Dictionary:
	return StatCalc.with_trace(def_of(state, stat), base, _squad_mods(state, srow, stat))


static func unit_trace(state: BattleState, urow: int, stat: StringName, base: int) -> Dictionary:
	return StatCalc.with_trace(def_of(state, stat), base, _unit_mods(state, urow, stat))


## Whether a "restores" effect is changing this stat on this holder (E3Q2).
static func restores(state: BattleState, squad_id: int, unit_id: int, stat: StringName) -> bool:
	var t0 := Time.get_ticks_usec() if timing else 0
	var by_squad: Dictionary = state.mod_restores.get(stat, _NO_STATS)
	var units: Dictionary = by_squad.get(squad_id, _NO_STATS)
	var has := units.has(-1) or units.has(unit_id)
	if timing:
		_tally(t0)
	return has


## The modifiers on a squad stat, or on a unit stat (squad's plus the
## unit's own), for the inspection call.
static func squad_mods(state: BattleState, srow: int, stat: StringName) -> Array[StatModifier]:
	return _squad_mods(state, srow, stat)


static func unit_mods(state: BattleState, urow: int, stat: StringName) -> Array[StatModifier]:
	return _unit_mods(state, urow, stat)


static func _squad_mods(state: BattleState, srow: int, stat: StringName) -> Array[StatModifier]:
	var by_stat: Dictionary = state.squad_mods.get(state.squads.id_at(srow), _NO_STATS)
	var out: Array[StatModifier] = []
	out.assign(by_stat.get(stat, []))
	return out


static func _unit_mods(state: BattleState, urow: int, stat: StringName) -> Array[StatModifier]:
	var out: Array[StatModifier] = []
	var s: Dictionary = state.squad_mods.get(state.units.squad[urow], _NO_STATS)
	out.append_array(s.get(stat, []))
	var u: Dictionary = state.unit_mods.get(state.units.id_at(urow), _NO_STATS)
	out.append_array(u.get(stat, []))
	return out
