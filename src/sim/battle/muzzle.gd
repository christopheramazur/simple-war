class_name Muzzle
extends RefCounted
## Where a unit's shots leave from and which way its weapon can bear
## (sw-ln92.15, GDD 02 §2.6). One rule for the launch (ProjectileSystem), the
## gate every shot passes (CombatSystem.shot_gate) and whatever shows them, so
## a shot is drawn from the point it was simulated from.
##
## The data (GDD 03 §3.2), in metres and degrees, all optional:
## - weapon `muzzle` {forward_m, side_m}: from the weapon's mount to where the
##   shot leaves, in the weapon's own frame (it points at what it aims at).
## - weapon `arc_deg`: how far it swings on its mount, side to side (360: all
##   round).
## - unit `mount` {forward_m, side_m, facing_deg, arc_deg}: where the weapon
##   sits on the body, in the body's frame; which way it looks at rest; what
##   the body lets it cover. The narrower of the two arcs counts.
## - squad member `facing_deg`: which way that place in the formation looks,
##   from the squad's facing.
## Forward is along the facing, side is to its right.
##
## A standing unit whose arc is limited turns its body to bring the weapon to
## bear on the squad it is engaged with (MovementSystem, at its turn rate).


## The arc (binary angle; ANGLE_FULL: all round) weapon `w` covers on a unit
## of template `ui`.
static func arc(r: BattleRules, ui: int, w: int) -> int:
	return mini(r.wp_arc[w], r.ut_mount_arc[ui])


## The way unit `urow`'s weapon looks at rest (binary angle).
static func rest(state: BattleState, urow: int) -> int:
	var u := state.units
	return (u.facing[urow] + state.rules.ut_mount_face[u.tmpl[urow]]) & Fixed.ANGLE_MASK


## Whether unit `urow`'s weapon `w` can bear on (x, y) as the unit stands.
static func bears(state: BattleState, urow: int, w: int, x: int, y: int) -> bool:
	var r := state.rules
	if not r.has_arcs:
		return true
	var a := arc(r, state.units.tmpl[urow], w)
	if a >= Fixed.ANGLE_FULL:
		return true
	var m := mount(state, urow)
	var off := posmod(Fixed.atan2(y - m[1], x - m[0]) - rest(state, urow) + Fixed.ANGLE_HALF, Fixed.ANGLE_FULL) - Fixed.ANGLE_HALF
	return absi(off) * 2 <= a


## The facing (binary angle) that points a unit of template `ui`, standing at
## (px, py), with its weapon on (x, y).
static func facing_to(r: BattleRules, ui: int, px: int, py: int, x: int, y: int) -> int:
	return (Fixed.atan2(y - py, x - px) - r.ut_mount_face[ui]) & Fixed.ANGLE_MASK


## Where unit `urow`'s weapon sits: [x, y] fixed.
static func mount(state: BattleState, urow: int) -> PackedInt64Array:
	var r := state.rules
	var u := state.units
	var ui := u.tmpl[urow]
	var f := r.ut_mount_fwd[ui]
	var s := r.ut_mount_side[ui]
	if f == 0 and s == 0:
		return PackedInt64Array([u.x[urow], u.y[urow]])
	var cs := Fixed.fcos(u.facing[urow])
	var sn := Fixed.fsin(u.facing[urow])
	return PackedInt64Array([u.x[urow] + Fixed.mul(cs, f) - Fixed.mul(sn, s), u.y[urow] + Fixed.mul(sn, f) + Fixed.mul(cs, s)])


## Where a shot of unit `urow`'s weapon `w` (-1: none) at (ax, ay) leaves:
## [x, y] fixed. Never past half the way to the aim point, and the unit's own
## point when a wall stands between it and the muzzle.
static func point(state: BattleState, urow: int, w: int, ax: int, ay: int) -> PackedInt64Array:
	var r := state.rules
	var u := state.units
	var at := mount(state, urow)
	var f := r.wp_muzzle_fwd[w] if w >= 0 else 0
	var s := r.wp_muzzle_side[w] if w >= 0 else 0
	if f != 0 or s != 0:
		var d := Fixed.distance(at[0], at[1], ax, ay)
		if d > 0:
			var dx := Fixed.div(ax - at[0], d)
			var dy := Fixed.div(ay - at[1], d)
			f = clampi(f, -d / 2, d / 2)
			s = clampi(s, -d / 2, d / 2)
			at = PackedInt64Array([at[0] + Fixed.mul(dx, f) - Fixed.mul(dy, s), at[1] + Fixed.mul(dy, f) + Fixed.mul(dx, s)])
	if (at[0] != u.x[urow] or at[1] != u.y[urow]) and not r.los(u.x[urow], u.y[urow], at[0], at[1]):
		return PackedInt64Array([u.x[urow], u.y[urow]])
	return at
