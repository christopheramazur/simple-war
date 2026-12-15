class_name BattleView
extends RefCounted
## What one seat may see of a Creature Arena battle (sw-4upn.2): the
## read-only observation ArenaAI (the handler's doctrine) and ArenaJudgement
## (each creature's reading of its order) decide from, instead of the whole
## ArenaMatch.
##
## Its own side in full: lineup, HP, positions, abilities, readings and
## insistence. Foes only as the seat knows them, by the intent orders' rule
## (BattleIntents.knows): a foe on the field its side sees (the squads'
## seen_by, as BattleSession.observe shows them), or every foe on the field when the
## format lets handlers watch it (`handlers_see_field`, as the arena formats
## do: GDD 02 "What an intent may aim at"). A foe still landing from the
## bench is public (everyone sees a landing), so landing_foes lists those too.
##
## So a decision can only aim at what the seat knows: built on foes_on_field,
## nearest_foe_m and pos, nothing reaches an unseen foe's true position
## (sw-5e4v) unless the format's rules say the handler watches the field.
##
## The view reads; it never changes the battle. The order helpers (order,
## checked, refusal, use_check, high_ground) ask the battle whether a command
## would be accepted and how it resolves, as a seat's UI may; giving the
## command is the match's job. state() is there for the seat's own squads'
## rows (pools, abilities, reach): read foes through foes_on_field.

var player: int
## The other seat.
var foe: int
var format_id: String
## Turns played so far (the next turn is turn + 1).
var turn: int
var seed_value: int

var _m: ArenaMatch
## Squad id -> true for every squad of the other seat this seat knows of.
var _known: Dictionary = {}


## `player`'s view of match `m` as it stands now.
static func of(m: ArenaMatch, seat: int) -> BattleView:
	var v := BattleView.new()
	v._m = m
	v.player = seat
	v.foe = ArenaMatch.AI if seat == ArenaMatch.HUMAN else ArenaMatch.HUMAN
	v.format_id = m.format_id
	v.turn = m.turn
	v.seed_value = m.seed_value
	if m.run != null:
		var st := m.run.state
		var sq := st.squads
		for row in sq.count():
			if sq.player[row] != seat and sq.is_active(row) and BattleIntents.knows(st, seat, row):
				v._known[sq.id_at(row)] = true
	return v


# --- the battle, for the seat's own squads ----------------------------------

## The battle state (read only). Use it for the seat's own squads' rows.
func state() -> BattleState:
	return _m.run.state


func rules() -> BattleRules:
	return _m.run.rules


## The squad id of creature `key` (-1 none).
func sid(key: String) -> int:
	return int(_m.run.sids.get(key, -1))


## The squad row of creature `key` (-1 none).
func row_of(key: String) -> int:
	var s := sid(key)
	return _m.run.state.squads.row_of(s) if s >= 0 else -1


## The creature's tuning by its seat's handler profile (ArenaMatch.tuning).
func tuning() -> Dictionary:
	return _m.tuning(player)


# --- creatures ----------------------------------------------------------------

## Whether creature `key` belongs to this seat.
func is_own(key: String) -> bool:
	return key.begins_with("p%d_" % player)


## Whether the seat knows foe `key` is on the field (own creatures: on the field).
func knows(key: String) -> bool:
	if is_own(key):
		return bool(_m.creature(key)["on_field"])
	return _known.has(sid(key))


## Creature `key` as ArenaMatch.creature gives it. A foe the seat does not
## know of reads as off the field.
func creature(key: String) -> Dictionary:
	var c := _m.creature(key)
	if not is_own(key) and c["on_field"] and not _known.has(sid(key)):
		c["on_field"] = false
		c["unseen"] = true
	return c


## The seat's own lineup (ArenaMatch.lineup), in roster order.
func own_lineup() -> Array:
	return _m.lineup(player)


## The seat's creatures on the field, in roster order.
func own_on_field() -> Array:
	return own_lineup().filter(func(c: Dictionary) -> bool: return c["on_field"])


## The foes on the field the seat knows of, in roster order. With
## `with_landing`, also every foe still landing from the bench (public).
func foes_on_field(with_landing: bool = false) -> Array:
	var out := []
	for c: Dictionary in _m.lineup(foe):
		if c["on_field"] and (_known.has(sid(c["key"])) or with_landing and is_landing(c["key"])):
			out.append(c)
	return out


## The foes on the field still landing from the bench (they cannot act yet)
## or landed in the turn just played: public, seen or not.
func landing_foes() -> Array:
	return _m.lineup(foe).filter(func(c: Dictionary) -> bool: return c["on_field"] and is_landing(c["key"]))


## Whether creature `key` is landing (see landing_foes).
func is_landing(key: String) -> bool:
	var row := row_of(key)
	if row < 0:
		return false
	var st := _m.run.state
	return int(st.squads.act_tick[row]) > st.tick or int(st.squads.switched_turn[row]) == st.turn


## Where creature `key` stands (m). Ask only for own creatures and foes the
## seat knows of (knows, foes_on_field, landing_foes).
func pos(key: String) -> Vector2:
	return _m._pos(key)


## The creature's weapon reach (m).
func reach_m(key: String) -> float:
	return _m._reach_m(key)


## Metres from creature `key` to the nearest foe on the field the seat knows
## of (INF none).
func nearest_foe_m(key: String) -> float:
	var me := pos(key)
	var best := INF
	for c: Dictionary in foes_on_field():
		best = minf(best, me.distance_to(pos(c["key"])))
	return best


## The creature's display name.
func name_of(key: String) -> String:
	return _m._name(key)


## The creature's abilities (ArenaMatch.abilities).
func abilities(key: String) -> Array:
	return _m.abilities(key)


## The creature's targeting preferences (ArenaMatch.prefers).
func prefers(key: String) -> Array:
	return _m.prefers(key)


## The creature's foes ranked by its preferences (ArenaMatch.rank_foes).
func rank_foes(key: String) -> PackedStringArray:
	return _m.rank_foes(player, key)


# --- what the handler and its creatures remember ------------------------------

## Last turn's reading of creature `key` ({} none).
func reading(key: String) -> Dictionary:
	return _m.readings.get(key, {})


## How many turns in a row the handler has insisted on `key`'s last order.
func insistence(key: String) -> int:
	return int(_m.insistence.get(key, 0))


## The creature's last order as insistence compares it ("" none).
func last_order(key: String) -> String:
	return String(_m.last_order.get(key, ""))


# --- asking the battle about a command (no command is given) ------------------

## Order `o` for creature `key` as a script entry the battle would accept,
## or {} (ArenaMatch._order).
func order(key: String, o: Dictionary) -> Dictionary:
	return _m._order(player, key, o)


## `e` when the battle would accept it, else {} (ArenaMatch._checked; `say`
## names a refused human order in the turn notes).
func checked(e: Dictionary, say: bool = true) -> Dictionary:
	return _m._checked(player, e, say)


## Why the battle would refuse entry `e`, or "".
func refusal(e: Dictionary) -> String:
	return _m._refusal(player, e)


## Whether creature `key` can use ability `use` now, and where it would stand
## (ArenaMatch.use_check).
func use_check(key: String, use: Dictionary) -> Dictionary:
	return _m.use_check(key, use)


## The nearest high ground for creature `key` (m; x < 0 none).
func high_ground(key: String) -> Vector2:
	return _m.high_ground(key)
