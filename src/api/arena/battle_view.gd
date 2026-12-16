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


## The seat's battle process (ArenaMatch.handler): its handler trait and dial
## shape the doctrine it plays by (ArenaAI.doctrine).
func handler() -> ArenaHandler:
	return _m.handler(player)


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
	return _m.pos(key)


## The creature's weapon reach (m).
func reach_m(key: String) -> float:
	var row := row_of(key)
	return float(_m.run.state.squads.reach[row]) / Fixed.ONE if row >= 0 else 0.0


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
	return _m.name_of(key)


## The creature's abilities (ArenaMatch.abilities).
func abilities(key: String) -> Array:
	return _m.moves().abilities(key)


## The creature's targeting preferences (ArenaHandler.prefers).
func prefers(key: String) -> Array:
	return ArenaHandler.prefers(self, key)


## The foes the seat knows of ranked by the creature's preferences
## (ArenaHandler.rank_foes).
func rank_foes(key: String) -> PackedStringArray:
	return ArenaHandler.rank_foes(self, key)


## The content's templates (public data).
func templates() -> TemplateTable:
	return BattleCatalog.arena().loader.templates


## Creature `key`'s HP as a percent of its full HP.
func hp_pct(key: String) -> int:
	var c := _m.creature(key)
	return 100 * int(c["hp"]) / maxi(int(c["hp_max"]), 1)


## 1 when creature `key` (own, or a foe the seat knows of) holds an effect
## whose bundle carries `tag`, else 0.
func holds(key: String, tag: String) -> int:
	var st := _m.run.state
	var s := sid(key)
	for f in st.effects.count():
		if st.effects.holder_squad[f] == s and (st.rules.fx.bundles[st.effects.bundle[f]]["tags"] as PackedStringArray).has(tag):
			return 1
	return 0


## Whether own creature `key` would pay for ability `info` of its own
## accord (ArenaMatch.spends_freely).
func spends_freely(key: String, info: Dictionary) -> bool:
	return _m.moves().spends_freely(key, info)


## Where the foes land from the bench, nearest own creature `key` (m;
## ArenaMatch.landing_point; x < 0 none).
func landing_point(key: String) -> Vector2:
	return _m.moves().landing_point(player, key)


## Whether the foe has a creature on its bench (team sheets are public).
func foe_has_bench() -> bool:
	for c: Dictionary in _m.lineup(foe):
		if not c["on_field"] and not c["fainted"]:
			return true
	return false


## The seat's field slots that a faint emptied and the bench can fill.
func forced_slots() -> PackedInt64Array:
	return _m.forced_slots(player)


## The seat's deploy arc (ArenaMatch.deploy_arc: centre, radius, field size, m).
func deploy_arc() -> Dictionary:
	return _m.deploy_arc(player)


## Whether `at` (m) is inside the seat's deploy arc.
func in_deploy_arc(at: Vector2) -> bool:
	return _m.in_deploy_arc(player, at)


# --- the team sheets (public before the first turn) ---------------------------

## The seat's species in roster order (the order its leads go out in).
func own_team() -> PackedStringArray:
	return (_m.teams[player] as PackedStringArray).duplicate()


## The seat's creature keys in roster order.
func own_keys() -> PackedStringArray:
	return (_m.keys[player] as PackedStringArray).duplicate()


## The foe's public team sheet: its species, sorted (its roster order is hidden).
func foe_sheet() -> PackedStringArray:
	var sheet := (_m.teams[foe] as PackedStringArray).duplicate()
	sheet.sort()
	return sheet


## How many creatures each side has on the field at once.
func active() -> int:
	return _m.active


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
	return _m.order_book().order(player, key, o)


## `e` when the battle would accept it, else {} (ArenaMatch._checked; `say`
## names a refused human order in the turn notes).
func checked(e: Dictionary, say: bool = true) -> Dictionary:
	return _m.order_book().checked(player, e, say)


## Why the battle would refuse entry `e`, or "".
func refusal(e: Dictionary) -> String:
	return _m.order_book().refusal(player, e)


## Ability use `use` added to own creature entry `o` as the battle would
## take it (ArenaMoves.ability_use): {"info", "why" ("" when it goes),
## "abilities" (the entry's uses with it)}.
func ability_use(o: Dictionary, use: Dictionary) -> Dictionary:
	return _m.moves().ability_use(player, o, use)


## Whether creature `key` can use ability `use` now, and where it would stand
## (ArenaMatch.use_check).
func use_check(key: String, use: Dictionary) -> Dictionary:
	return _m.moves().use_check(key, use)


## The nearest high ground for creature `key` (m; x < 0 none).
func high_ground(key: String) -> Vector2:
	return _m.moves().high_ground(key)
