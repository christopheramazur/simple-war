class_name Health
extends RefCounted
## Unit hit points (GDD 02 §2.13, E3Q1, E3Q2). HP and max HP are fixed-point;
## a unit is dead at HP <= 0. Damage is never applied directly: callers queue
## it, and HealthSystem applies the whole tick's queue at once (E2Q2), so all
## fire in a tick is simultaneous.

## Queue entry layout.
const STRIDE: int = 8
const Q_BY_UNIT: int = 0
const Q_BY_SQUAD: int = 1
const Q_VICTIM: int = 2
const Q_VICTIM_SQUAD: int = 3
const Q_DAMAGE: int = 4
const Q_TYPE: int = 5
## Chain depth of the action that caused it; hooks fire only at 0 (E2Q5).
const Q_DEPTH: int = 6
## F_* bits (sw-l1su.17, .21).
const Q_FLAGS: int = 7
## Skips evasion and block: status and field damage always lands (arena 04
## R2.6.3, G7).
const F_UNAVOIDABLE: int = 1
## The element matchup and defence stage are already in the damage (the strike
## op's formula, sw-l1su.17): the pipeline does not apply them again.
const F_TYPED: int = 2
## A contact strike (sw-l1su.20): hooks with has_tag "contact" fire for it,
## "ranged" ones for any other hit.
const F_CONTACT: int = 4
## Nobody aimed it at the unit, so evasion and cover take nothing off: a status
## at work, a hook's reply (thorns), a fall. Block still counts.
const F_UNAIMED: int = 8
## A shot that hit its own side (GDD 02 §2.16 Friendly fire, ProjectileSystem).
const F_FRIENDLY_FIRE: int = 16

## Who a hit came from, as its victim sees it. OWN: its own side by other means
## than a stray shot (effects, abilities, a confused squad). NOBODY: no source.
enum From { ENEMY, OWN, FRIENDLY_FIRE, NOBODY }
## What can follow a hit. Hit Points, death and the Stamina lost to wounds always
## do, so they are not listed.
enum After {
	DEALER_LEGEND,  ## the attacker's Legend for damage dealt
	VICTIM_LEGEND,  ## a tank's Legend for damage taken
	SCORE,          ## the Value of a kill
	MOMENTUM,       ## the attacker's Morale and Prowess for a hit that lands
	DEALER_HOOKS,   ## the attacker's effects that listen for "hit" and "kill"
	VICTIM_HOOKS,   ## the victim's effects that listen for "damaged" and "casualty"
	ENDS,           ## effects and readied abilities that being hurt ends
	HEAL_LEGEND,    ## a support's Legend for healing
}
## The table (MF1R5). Friendly fire wounds and nothing more: no effect can be fed
## by shooting friends, on either side of the shot, yet a wound still wakes a
## sleeper and breaks a held ability, as any does.
const AFTER: Dictionary = {
	From.ENEMY: [After.DEALER_LEGEND, After.VICTIM_LEGEND, After.SCORE, After.MOMENTUM, After.DEALER_HOOKS, After.VICTIM_HOOKS, After.ENDS],
	From.OWN: [After.VICTIM_LEGEND, After.DEALER_HOOKS, After.VICTIM_HOOKS, After.ENDS, After.HEAL_LEGEND],
	From.FRIENDLY_FIRE: [After.ENDS],
	From.NOBODY: [After.VICTIM_LEGEND, After.VICTIM_HOOKS, After.ENDS],
}


## Whether `what` follows a hit that came `from` there.
static func follows(from: int, what: int) -> bool:
	return (AFTER[from] as Array).has(what)


## Queues one hit of `damage` (fixed) of damage type `dtype` on unit
## `victim_id`, from unit `by_unit` of squad `by_squad` (-1 for effects with
## no shooter / no source). Negative damage heals, up to max HP. IDs, not rows.
static func queue(state: BattleState, by_unit: int, by_squad: int, victim_id: int, victim_squad: int, damage: int, dtype: int, depth: int = 0, flags: int = 0) -> void:
	state.damage_queue.append_array(PackedInt64Array([by_unit, by_squad, victim_id, victim_squad, damage, dtype, depth, flags]))


## Sets a unit's max HP, keeping the HP/max ratio unless `restores`.
## A living unit never dies from a max change (its HP stays above 0).
static func set_max(state: BattleState, row: int, new_max: int, restores: bool = false) -> void:
	var u := state.units
	var maxes: PackedInt64Array = u.take_column(&"hp_max")
	var old_max := maxes[row]
	if new_max == old_max:
		u.put_column(&"hp_max", maxes)
		return
	maxes[row] = new_max
	u.put_column(&"hp_max", maxes)
	var hp: PackedInt64Array = u.take_column(&"hp")
	if hp[row] > 0:
		hp[row] = maxi(MaxChange.rescale(hp[row], old_max, new_max, restores), 1)
	u.put_column(&"hp", hp)
