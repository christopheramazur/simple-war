class_name Elevation
extends RefCounted
## Raised ground in battle (Creature Arena 05 §2.7, sw-l1su.30): the ruleset
## switch, the height layer compiled from the battle map, and the height rules
## the sim asks about: reach (R7.2), line of sight over raised cells (R7.4 to
## R7.6), uphill speed (R7.7), falls (R7.8, R7.9) and sight (R7.10).
##
## All of it sits behind the ruleset's `height.elevation` switch (D1). With
## the switch off (the core default) the rules keep no height layer, every
## helper here answers as flat ground, and no caller changes a value, so core
## battles hash as before. Routes ignore height in v1 (D8, gap G8).
##
## Heights are integers: levels 0 to levels_max, level_height_cm per level,
## eyes eye_standing_cm above the ground. No divisions in the sight test: the
## line height is compared cross-multiplied.


## Reads the ruleset's `height` block into the rules (defaults: 05 §3.4).
static func compile_ruleset(r: BattleRules, rs: Dictionary) -> void:
	var h: Dictionary = rs.get("height", {})
	r.elevation = bool(h.get("elevation", false))
	r.el_level_cm = int(h.get("level_height_cm", 200))
	r.el_eye_cm = int(h.get("eye_standing_cm", 150))
	r.el_levels_max = int(h.get("levels_max", 3))
	r.el_range_per_level = DataSchema.to_fixed(h.get("range_m_per_level"), 2 * Fixed.ONE)
	r.el_range_cap = int(h.get("range_cap_levels", 2))
	r.el_uphill_pct = int(h.get("uphill_speed_pct_per_level", 15))
	r.el_uphill_floor = int(h.get("uphill_floor_pct", 60))
	r.el_fall_per_level = int(h.get("fall_impact_per_level", 3))
	r.el_fall_cap = int(h.get("fall_impact_cap", 12))
	r.el_sight_per_level = DataSchema.to_fixed(h.get("sight_m_per_level"), Fixed.ONE)
	r.el_sight_cap = int(h.get("sight_cap_levels", 2))
	r.el_fall_dtype_name = str(h.get("fall_damage_type", "crush"))


## The height layer, one byte per cell (level 0 to levels_max), from the
## map's `elevation` entries in order (a later entry overwrites an earlier
## one; a stamp copies its map's heights the way it copies features). Empty
## when the switch is off, so a flat-ground battle keeps no layer at all.
static func compile_layer(r: BattleRules, grid: Dictionary) -> void:
	r.elev = PackedByteArray()
	r.el_max = 0
	r.el_fall_dtype = maxi(0, r.damage_types.find(r.el_fall_dtype_name))
	if not r.elevation:
		return
	r.elev.resize(r.width * r.height)
	if grid.is_empty() or not grid.has("elev"):
		return
	var gw: int = grid["w"]
	var src: PackedInt32Array = grid["elev"]
	for y in mini(int(grid["h"]), r.height):
		for x in mini(gw, r.width):
			var v := clampi(src[y * gw + x], 0, r.el_levels_max)
			r.elev[y * r.width + x] = v
			r.el_max = maxi(r.el_max, v)


## Level of the cell under a fixed-point position (0 with the switch off).
static func level_at(r: BattleRules, x: int, y: int) -> int:
	if r.elev.is_empty():
		return 0
	return r.elev[clampi(y >> Fixed.FRAC_BITS, 0, r.height - 1) * r.width + clampi(x >> Fixed.FRAC_BITS, 0, r.width - 1)]


## Level of cell (cx, cy) in cells (0 with the switch off).
static func level_of_cell(r: BattleRules, cx: int, cy: int) -> int:
	if r.elev.is_empty():
		return 0
	return r.elev[cy * r.width + cx]


## R7.2: a weapon's reach changes by range_m_per_level for each level the
## shooter stands above (or below) the target, capped at range_cap_levels
## either way. Fixed metres, 0 with the switch off.
static func reach_bonus(r: BattleRules, ax: int, ay: int, bx: int, by: int) -> int:
	if r.elev.is_empty():
		return 0
	var d := clampi(level_at(r, ax, ay) - level_at(r, bx, by), -r.el_range_cap, r.el_range_cap)
	return r.el_range_per_level * d


## The most R7.2 can add to any reach (a broadphase pad; 0 when off).
static func max_reach_bonus(r: BattleRules) -> int:
	if r.elev.is_empty():
		return 0
	return r.el_range_per_level * r.el_range_cap


## R7.10: an observer sees sight_m_per_level further per level it stands
## above the target, capped at sight_cap_levels. Never less than 0 (low
## ground does not shorten sight). Fixed metres.
static func sight_bonus(r: BattleRules, ox: int, oy: int, tx: int, ty: int) -> int:
	if r.elev.is_empty():
		return 0
	var d := clampi(level_at(r, ox, oy) - level_at(r, tx, ty), 0, r.el_sight_cap)
	return r.el_sight_per_level * d


## The most R7.10 can add to any sight (a broadphase pad; 0 when off).
static func max_sight_bonus(r: BattleRules) -> int:
	if r.elev.is_empty():
		return 0
	return r.el_sight_per_level * r.el_sight_cap


## R7.7: the speed percent for a walker whose next cell is `gain` levels
## higher than its own (100 on the flat or downhill).
static func uphill_pct(r: BattleRules, gain: int, profile: int) -> int:
	if gain <= 0:
		return 100
	return maxi(100 - r.mv_uphill[profile] * gain, r.el_uphill_floor)


## R7.8: impact damage (whole hit points) for a drop of `drop` levels: none
## under 2 levels, else fall_impact_per_level per level, capped.
static func fall_damage(r: BattleRules, drop: int) -> int:
	if drop < 2:
		return 0
	return mini(r.el_fall_per_level * drop, r.el_fall_cap)


## R7.8 and R7.9: unit `uid` moved from level `from_level` to the cell under
## (x, y); a drop of 2 or more levels queues its impact damage (no attacker)
## and logs a `unit_fell` event. Push code (the arena crush push, the melee
## push of 05 §2.8 when it exists) calls this after moving the unit.
static func land(state: BattleState, uid: int, from_level: int, x: int, y: int) -> void:
	var r := state.rules
	if r.elev.is_empty():
		return
	var to_level := level_at(r, x, y)
	var dmg := fall_damage(r, from_level - to_level)
	if dmg <= 0:
		return
	var u := state.units
	if r.mv_falls[r.ut_movement[u.tmpl[u.row_of(uid)]]] == 0:
		return
	var squad := u.squad[u.row_of(uid)]
	Health.queue(state, -1, -1, uid, squad, dmg * Fixed.ONE, r.el_fall_dtype, 0, Health.F_UNAIMED)
	state.events.push(&"unit_fell", {"unit": uid, "squad": squad, "levels": from_level - to_level, "damage": dmg}, state.tick)


## R7.4 and R7.5: whether raised ground leaves the sight line between the
## eyes over two cells clear. The line runs from eye_s (shooter cell) to eye_t
## (target cell); a cell strictly between blocks when its top is above the
## line there. Cells are the ones LineOfSights.jump walks (the same closed
## form), so height and features judge the same cells. With `i` the step
## along the major axis (a steps in all), the line height is
## eye_s + (eye_t - eye_s) * i / a; compared times a, so no division.
static func clear(r: BattleRules, x0: int, y0: int, x1: int, y1: int) -> bool:
	if r.elev.is_empty():
		return true
	var w := r.width
	var eye_s := r.el_eye_cm + r.el_level_cm * r.elev[y0 * w + x0]
	var eye_t := r.el_eye_cm + r.el_level_cm * r.elev[y1 * w + x1]
	# R7.5 fast accept, with the whole map as the bounding box: nothing on
	# it stands above the lower eye.
	if r.el_level_cm * r.el_max <= mini(eye_s, eye_t):
		return true
	var a := absi(x1 - x0)
	var b := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var rise := eye_t - eye_s
	var a2 := 2 * a
	var b2 := 2 * b
	if a >= b:
		for i in range(1, a):
			var top := r.el_level_cm * r.elev[(y0 + sy * ((b2 * i + a) / a2)) * w + x0 + sx * i]
			if top * a > eye_s * a + rise * i:
				return false
	else:
		for i in range(1, b):
			var top := r.el_level_cm * r.elev[(y0 + sy * i) * w + x0 + sx * ((a2 * i + b) / b2)]
			if top * b > eye_s * b + rise * i:
				return false
	return true
