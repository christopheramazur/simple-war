class_name FogSide
extends RefCounted
## What one player knows of the battlefield (GDD 02 §2.16 Fog of war, MF1Q11;
## sw-ln92.12). The field is cut into fog cells of FogRules.cell metres, counted
## from the corner the player's own side plans from, so mirrored sides have
## mirrored fog. Each is unknown, explored (shown as last seen) or in sight.
##
## State, saved and hashed: `explored` and `sight` (a bit per fog cell, WORD to
## an int, rows padded), `picture` (every map cell's feature as last seen;
## unknown ground holds FogRules.ground), `epoch`, `planned` and `eyes`. The
## rest is worked out from those.

const WORD: int = 48

var player: int
var turned: bool
## Fog cells across and down, and ints to a row of bits.
var w: int
var h: int
var words: int

var explored: PackedInt64Array
var sight: PackedInt64Array
var picture: PackedByteArray
## Goes up when the picture changes where somebody can walk; the value the
## side's squads last planned by.
var epoch: int = 0
var planned: int = 0
## Squad ID -> [map cell it last looked from, -1 to look again; how far, whole
## metres; then the fog cells it saw, as `sight`].
var eyes: Dictionary = {}

## The fog cells of the enemies seen when `sight` was last put together, and
## whether that still says all but `eyes` (BattleFog._look): not state, a side
## without them looks again and finds the same.
var foes: PackedInt64Array
var foes_known: bool = false
## What views are told to show coming into sight or going out of it, one after
## another: [fog cell (row by row on the map), level it starts from, level it
## comes to, first tick, last tick]. A level is a state below (UNKNOWN to
## IN_SIGHT) in thousandths, read with `level`. Write-only for the battle: no
## rule reads it, and it is neither saved nor hashed.
var reveals: PackedInt64Array
const REVEAL_STRIDE: int = 5
## Squad ID -> [the fog cell it was last in, the tick it last came to another
## column of them, and to another row]: for `pace` alone, like `reveals`.
var strides: Dictionary = {}
## Map cells whose feature in the picture changed, in order.
var learnt: PackedInt64Array
## Goes up with any change a route could notice.
var version: int = 0
## Per planning sector, what its share of unknown ground makes it cost, percent.
var price: PackedInt32Array
var routes := SideRoutes.new()
## The picture as rules (KnownGround.rules), for `rules_version`.
var rules: BattleRules
var rules_version: int = -1


static func open(r: BattleRules, of_player: int) -> FogSide:
	var s := FogSide.new()
	s._shape(r, of_player)
	s.explored.resize(s.words * s.h)
	s.sight.resize(s.words * s.h)
	s.picture.resize(r.width * r.height)
	s.picture.fill(r.fog.ground)
	s._price(r)
	return s


## `of_player` as if it knew exactly what `other` knows of the ground, and
## nothing of what is unknown: a forecast's stand-in (BattleFog.as_known_to).
static func over(r: BattleRules, of_player: int, other: FogSide) -> FogSide:
	var s := FogSide.new()
	s._shape(r, of_player)
	s.explored.resize(s.words * s.h)
	s.sight.resize(s.words * s.h)
	s.picture = other.picture.duplicate()
	s.learnt = other.learnt.duplicate()
	return s


func _shape(r: BattleRules, of_player: int) -> void:
	player = of_player
	turned = r.turned(of_player)
	w = (r.width + r.fog.cell - 1) / r.fog.cell
	h = (r.height + r.fog.cell - 1) / r.fog.cell
	words = (w + WORD - 1) / WORD


func save() -> Dictionary:
	return {"explored": explored.duplicate(), "sight": sight.duplicate(), "picture": picture.duplicate(),
		"epoch": epoch, "planned": planned, "eyes": eyes.duplicate(true)}


static func restore(r: BattleRules, of_player: int, d: Dictionary) -> FogSide:
	var s := FogSide.new()
	s._shape(r, of_player)
	s.explored = (d["explored"] as PackedInt64Array).duplicate()
	s.sight = (d["sight"] as PackedInt64Array).duplicate()
	s.picture = (d["picture"] as PackedByteArray).duplicate()
	s.epoch = d["epoch"]
	s.planned = d["planned"]
	s.eyes = (d["eyes"] as Dictionary).duplicate(true)
	for c in s.picture.size():
		if s.picture[c] != r.fog.ground:
			s.learnt.append(c)
	s._price(r)
	return s


## A copy that keeps what is worked out too.
func fork() -> FogSide:
	var s := FogSide.new()
	for k: StringName in [&"player", &"turned", &"w", &"h", &"words", &"epoch", &"planned", &"version", &"rules", &"rules_version"]:
		s.set(k, get(k))
	s.explored = explored.duplicate()
	s.sight = sight.duplicate()
	s.picture = picture.duplicate()
	s.learnt = learnt.duplicate()
	s.reveals = reveals.duplicate()
	s.strides = strides.duplicate(true)
	s.price = price.duplicate()
	s.eyes = eyes.duplicate(true)
	s.routes = routes.fork_lanes()
	return s


func update_hash(ctx: HashingContext) -> void:
	ctx.update(PackedInt64Array([player, epoch, planned]).to_byte_array())
	ctx.update(explored.to_byte_array())
	ctx.update(sight.to_byte_array())
	ctx.update(picture)
	var ids: Array = eyes.keys()
	ids.sort()
	for id: int in ids:
		ctx.update(PackedInt64Array([id]).to_byte_array())
		ctx.update((eyes[id] as PackedInt64Array).to_byte_array())


## The fog cell map cell (x, y) is in.
func block(r: BattleRules, x: int, y: int) -> int:
	if turned:
		x = r.width - 1 - x
		y = r.height - 1 - y
	return (y / r.fog.cell) * w + x / r.fog.cell


func has(bits: PackedInt64Array, b: int) -> bool:
	return bits[(b / w) * words + (b % w) / WORD] >> ((b % w) % WORD) & 1 == 1


func add(bits: PackedInt64Array, b: int) -> void:
	bits[(b / w) * words + (b % w) / WORD] |= 1 << ((b % w) % WORD)


func knows(r: BattleRules, x: int, y: int) -> bool:
	return has(explored, block(r, x, y))


## How much of the field is explored, in thousandths.
func share() -> int:
	var n := 0
	for bits in explored:
		while bits != 0:
			bits &= bits - 1
			n += 1
	return n * 1000 / (w * h)


## The map cells of a fog cell, as [x0, y0, x1, y1] (ends excluded).
func area(r: BattleRules, b: int) -> PackedInt64Array:
	var x0 := (b % w) * r.fog.cell
	var y0 := (b / w) * r.fog.cell
	var x1 := mini(x0 + r.fog.cell, r.width)
	var y1 := mini(y0 + r.fog.cell, r.height)
	if turned:
		return PackedInt64Array([r.width - x1, r.height - y1, r.width - x0, r.height - y0])
	return PackedInt64Array([x0, y0, x1, y1])


## Takes `now` as what is in sight. What came into sight is seen as it is;
## views show it over the next `over` ticks, or as `paces` has it: [what a squad
## that has just looked sees (an entry of `eyes`), its ticks] each.
func look(r: BattleRules, now: PackedInt64Array, tick: int = 0, over: int = 0, paces: Array = []) -> void:
	if now == sight:
		return
	_tell(now, tick, over, paces)
	var walkable := false
	var news := false
	for i in now.size():
		var fresh := now[i] & ~sight[i]
		if fresh == 0:
			continue
		news = news or fresh & ~explored[i] != 0
		explored[i] |= fresh
		var base := (i / words) * w + (i % words) * WORD
		while fresh != 0:
			var bit := _lowest(fresh)
			fresh &= fresh - 1
			var a := area(r, base + bit)
			for y in range(a[1], a[3]):
				for x in range(a[0], a[2]):
					walkable = see(r, y * r.width + x) or walkable
	sight = now
	if news:
		version += 1
		_price(r)
	if walkable:
		epoch += 1


## Whether the side has never seen anything.
func unlooked() -> bool:
	return explored.count(0) == explored.size()


## How long what squad `id` sees from fog cell `b`, come to at `tick`, takes to
## show: as long as it took from the last column, or row, to this one.
func pace(r: BattleRules, id: int, b: int, tick: int) -> int:
	var was: Array = strides.get(id, [b, -1, -1])
	var out := 0
	var now := was.duplicate()
	now[0] = b
	for axis in 2:
		var turned_to: bool = b % w != int(was[0]) % w if axis == 0 else b / w != int(was[0]) / w
		if turned_to:
			if int(was[1 + axis]) >= 0 and tick - int(was[1 + axis]) <= r.fog.reveal_most:
				out = maxi(out, tick - int(was[1 + axis]))
			now[1 + axis] = tick
	strides[id] = now
	return out if out > 0 else r.fog.reveal_ticks


## Adds to `reveals` what `now` changes. A cell still changing goes on from as far
## as it has come.
func _tell(now: PackedInt64Array, tick: int, over: int, paces: Array = []) -> void:
	var going := {}
	for o in range(0, reveals.size(), REVEAL_STRIDE):
		if reveals[o + 4] > tick:
			going[reveals[o]] = reveals.slice(o, o + REVEAL_STRIDE)
	for i in now.size():
		var turns := now[i] ^ sight[i]
		while turns != 0:
			var bit := _lowest(turns)
			turns &= turns - 1
			var c := (i / words) * w + (i % words) * WORD + bit
			if turned:
				c = w * h - 1 - c
			var from := 1000 * (IN_SIGHT if sight[i] >> bit & 1 == 1 else EXPLORED if explored[i] >> bit & 1 == 1 else UNKNOWN)
			if going.has(c):
				from = level(going[c], 0, tick * 1000)
				going.erase(c)
			# What goes out of sight does so at the pace of whoever left it.
			var ticks := over
			if over > 0 and not paces.is_empty():
				var least := 0
				for p: Array in paces:
					if now[i] >> bit & 1 == 0 or p[0][2 + i] >> bit & 1 == 1:
						least = mini(least, p[1]) if least > 0 else int(p[1])
				ticks = least if least > 0 else over
			if ticks > 0:
				going[c] = PackedInt64Array([c, from, 1000 * (IN_SIGHT if now[i] >> bit & 1 == 1 else EXPLORED), tick, tick + ticks])
	reveals = PackedInt64Array()
	for one: PackedInt64Array in going.values():
		reveals.append_array(one)


## How far the change at `o` in `list` (reveals) has come at a time, in
## thousandths of a tick.
static func level(list: PackedInt64Array, o: int, time: int) -> int:
	var first := list[o + 3] * 1000
	var last := list[o + 4] * 1000
	if time >= last:
		return list[o + 2]
	return list[o + 1] + (list[o + 2] - list[o + 1]) * maxi(time - first, 0) / (last - first)


## Takes map cell `c` as it is now. True when that changes where a squad can
## walk.
func see(r: BattleRules, c: int) -> bool:
	var was := picture[c]
	var now := r.terrain[c]
	if was == now:
		return false
	picture[c] = now
	learnt.append(c)
	version += 1
	for costs: PackedInt32Array in r.rt_cost:
		if (costs[was] == 0) != (costs[now] == 0):
			return true
	return false


static func _lowest(bits: int) -> int:
	var at := 0
	for step: int in [32, 16, 8, 4, 2, 1]:
		if bits & ((1 << step) - 1) == 0:
			bits >>= step
			at += step
	return at


func _price(r: BattleRules) -> void:
	var per := RouteGates.SECTOR / r.fog.cell
	var across := (r.width + RouteGates.SECTOR - 1) / RouteGates.SECTOR
	var down := (r.height + RouteGates.SECTOR - 1) / RouteGates.SECTOR
	var known := PackedInt32Array()
	known.resize(across * down)
	var all := PackedInt32Array()
	all.resize(across * down)
	var mask := (1 << per) - 1
	for y in h:
		for sx in across:
			var x := sx * per
			var i := y * words + x / WORD
			var s := (y / per) * across + sx
			# WORD is a multiple of every `per`, so a sector is in one int.
			var bits := explored[i] >> (x % WORD) & mask
			while bits != 0:
				bits &= bits - 1
				known[s] += 1
			all[s] += mini(per, w - x)
	price = PackedInt32Array()
	price.resize(across * down)
	for s in price.size():
		price[s] = 100 + (r.fog.unknown_pct - 100) * (all[s] - known[s]) / all[s]


# --- shown to a player ----------------------------------------------------------

enum { UNKNOWN, EXPLORED, IN_SIGHT }


## The fog for drawing and filtering, in map metres: {"cell" (m), "w", "h"
## (fog cells), "x", "y" (where the first one starts), "words", "turned",
## "explored", "sight", "reveals", "tps" (ticks per second)}. Read it with `state_at` and `mask`.
func shown(r: BattleRules) -> Dictionary:
	return {"cell": r.fog.cell, "w": w, "h": h, "words": words, "turned": turned,
		"x": r.width - w * r.fog.cell if turned else 0, "y": r.height - h * r.fog.cell if turned else 0,
		"explored": explored.duplicate(), "sight": sight.duplicate(),
		"reveals": reveals.duplicate(), "tps": r.tps}


## What `fog` (shown) says of map cell (x, y); all is in sight without fog.
static func state_at(fog: Dictionary, x: int, y: int) -> int:
	if fog.is_empty():
		return IN_SIGHT
	return _state(fog, (x - int(fog["x"])) / int(fog["cell"]), (y - int(fog["y"])) / int(fog["cell"]))


static func _state(fog: Dictionary, bx: int, by: int) -> int:
	if fog["turned"]:
		bx = int(fog["w"]) - 1 - bx
		by = int(fog["h"]) - 1 - by
	var i := by * int(fog["words"]) + bx / WORD
	if (fog["sight"] as PackedInt64Array)[i] >> (bx % WORD) & 1 == 1:
		return IN_SIGHT
	return EXPLORED if (fog["explored"] as PackedInt64Array)[i] >> (bx % WORD) & 1 == 1 else UNKNOWN


## `fog` (shown) as one state per fog cell, row by row on the map.
static func mask(fog: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(int(fog["w"]) * int(fog["h"]))
	for i in out.size():
		out[i] = _state(fog, i % int(fog["w"]), i / int(fog["w"]))
	return out
