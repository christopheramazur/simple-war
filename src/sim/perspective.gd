class_name Perspective
extends RefCounted
## Whose knowledge a view of a battle or the overworld shows (GDD 04 §4.4
## "One projection, every perspective", sw-45su): an explicit value.
##   - one player: what that player knew (`of_player`);
##   - all players: the union of the player perspectives (`all_players`): a
##     thing is shown when at least one player could see it, with the most
##     detail any one of them had. Guards and Angels (NEUTRAL) are no player,
##     so a neutral squad nobody detected stays hidden;
##   - omniscient: the whole state, with no fog (`omniscient`).
## `nobody` sees nothing: what a request with no valid perspective gets.
##
## The Game API takes a Perspective, or a player's ID for that one player
## (`of`). No number stands for anything else: 0 is refused, not all-seeing.
##
## Fog itself is bit arithmetic over the squads' `seen_by`: `mask` is the
## set of players looking, and `sight` the ones of them who see a squad.
## Two things are seen together only when one player sees both (the sights'
## bits meet), so a union never joins what no single player knew.

enum Kind { NOBODY, PLAYER, ALL_PLAYERS, OMNISCIENT }

## `player` of every perspective that is not one player's.
const NO_PLAYER: int = 0
## OverworldBattles.NEUTRAL: guards and Angels, a side but not a player.
const NEUTRAL: int = 30
## The mask and sight of the omniscient perspective.
const EVERYONE: int = -1

var kind: Kind = Kind.NOBODY
## The player whose perspective this is; NO_PLAYER for the other kinds.
var player: int = NO_PLAYER


static func of_player(p: int) -> Perspective:
	var v := Perspective.new()
	if p > 0:
		v.kind = Kind.PLAYER
		v.player = p
	return v


static func all_players() -> Perspective:
	var v := Perspective.new()
	v.kind = Kind.ALL_PLAYERS
	return v


static func omniscient() -> Perspective:
	var v := Perspective.new()
	v.kind = Kind.OMNISCIENT
	return v


static func nobody() -> Perspective:
	return Perspective.new()


## `v` as a perspective: a Perspective as it is, a player's ID (1 or more) as
## that player's. Anything else is an error and sees nothing.
static func of(v: Variant) -> Perspective:
	if v is Perspective:
		return v
	if typeof(v) == TYPE_INT and int(v) > 0:
		return of_player(v)
	push_error("Perspective.of: %s is no perspective (use Perspective.omniscient or all_players)" % [v])
	return nobody()


func is_player() -> bool:
	return kind == Kind.PLAYER


func is_omniscient() -> bool:
	return kind == Kind.OMNISCIENT


func is_all_players() -> bool:
	return kind == Kind.ALL_PLAYERS


func equals(o: Perspective) -> bool:
	return o != null and o.kind == kind and o.player == player


## The players whose knowledge this shows, out of `players` (a battle's or
## a match's, NEUTRAL left out of a union). Empty for omniscient: no fog
## applies. One player's own need not be in `players`.
func viewers(players: Variant) -> PackedInt64Array:
	var out := PackedInt64Array()
	match kind:
		Kind.PLAYER:
			out.append(player)
		Kind.ALL_PLAYERS:
			for p: int in players:
				if p > 0 and p != NEUTRAL:
					out.append(p)
	return out


## Whether this shows `owner`'s things in full, as `owner` itself knows them.
func full(owner: int) -> bool:
	match kind:
		Kind.OMNISCIENT:
			return true
		Kind.PLAYER:
			return owner == player
		Kind.ALL_PLAYERS:
			return owner > 0 and owner != NEUTRAL
	return false


## The players looking, as `seen_by` bits (EVERYONE when omniscient, 0 for
## nobody).
func mask(players: Variant) -> int:
	if kind == Kind.OMNISCIENT:
		return EVERYONE
	var m := 0
	for p in viewers(players):
		m |= 1 << p
	return m


## The lookers of `looking` (a mask) who see a squad of `owner` with this
## `seen_by`: its owner always does. 0 = hidden from this perspective.
static func sight(looking: int, owner: int, seen_by: int) -> int:
	return EVERYONE if looking == EVERYONE else (seen_by | (1 << owner)) & looking


## A short stable name ("p1", "all_players", "omniscient", "nobody"): file
## names, dictionary keys and command lines. `parse` reads it back.
func key() -> String:
	match kind:
		Kind.PLAYER:
			return "p%d" % player
		Kind.ALL_PLAYERS:
			return "all_players"
		Kind.OMNISCIENT:
			return "omniscient"
	return "nobody"


## The perspective `key` names (a bare player ID too); `nobody` when it names none.
static func parse(text: String) -> Perspective:
	var t := text.strip_edges().to_lower()
	if t == "all_players":
		return all_players()
	if t == "omniscient":
		return omniscient()
	return of_player(t.trim_prefix("p").to_int()) if t.trim_prefix("p").is_valid_int() else nobody()


func _to_string() -> String:
	return key()
