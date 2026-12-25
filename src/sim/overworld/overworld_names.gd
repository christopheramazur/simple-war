class_name OverworldNames
extends RefCounted
## What the commanders, places and squads of one overworld are called (GDD 03
## §3.5). A name is given once, when its bearer appears, and never changes: a
## place keeps its name whatever becomes of its site, and a fallen commander's
## is still known. Names change no rule. OverworldState owns one and names what
## it makes; who is told which name is OverworldVision's to say.
##
## A map gives a name itself (`called`, on a start or a placed site), or it
## comes from the pool the template points at (`names`): each name once, in an
## order the seed sets. A commander without a pool goes by its template's name.
## A squad is counted instead: the nth of its kind that its side raised.

## Sets the order of names apart from what else the seed decides, so naming
## never changes a map.
const SALT: int = 0x6E616D65

var seed_value: int = 0
## Commander ID -> name, the fallen too.
var commanders: Dictionary = {}
## Plot -> name.
var places: Dictionary = {}
## Squad ID -> which of its kind it is, the destroyed too. A commander's own
## squad is not counted: it is in `led_by`.
var squads: Dictionary = {}
## Squad ID -> the commander whose own squad it is.
var led_by: Dictionary = {}
## (player << 16 | squad template) -> how many of them the side has raised.
var raised: Dictionary = {}
## Scratch: the names in use, and each pool's order.
var _used: Dictionary = {}
var _orders: Dictionary = {}


func name_commander(r: OverworldRules, cid: int, t: int, called: String = "") -> void:
	commanders[cid] = _keep(called if not called.is_empty() else _next(r, r.cm_names_from[t], r.cm_names[t]))


## Names plot p after a site of template f on it, if it has no name yet and
## the site gives one.
func name_place(r: OverworldRules, p: int, f: int, called: String = "") -> void:
	if places.has(p) or called.is_empty() and r.hf_names_from[f].is_empty():
		return
	places[p] = _keep(called if not called.is_empty() else _next(r, r.hf_names_from[f], r.hf_names[f]))


func count_squad(sid: int, player: int, t: int) -> void:
	var kind := player << 16 | t
	raised[kind] = int(raised.get(kind, 0)) + 1
	squads[sid] = raised[kind]


## Some of the names: those of the commanders in `cids` (commander ID ->
## anything) and of the places on any of the maps in `known` (plot -> anything).
func told(cids: Dictionary, known: Array[Dictionary]) -> Dictionary:
	var out := {"commanders": {}, "places": {}}
	for cid: int in cids:
		if commanders.has(cid):
			out["commanders"][cid] = commanders[cid]
	for p: int in places:
		if known.any(func(plots: Dictionary) -> bool: return plots.has(p)):
			out["places"][p] = places[p]
	return out


## Every name, for a view that sees everything.
func all() -> Dictionary:
	return {"commanders": commanders.duplicate(), "places": places.duplicate()}


# --- giving names -----------------------------------------------------------------

## The pool's next unused name (`fallback` without a pool). A pool that runs
## out starts again.
func _next(r: OverworldRules, pool: String, fallback: String) -> String:
	var names: PackedStringArray = r.name_pools.get(pool, PackedStringArray())
	if names.is_empty():
		return fallback
	var order := _order(pool, names.size())
	for i in order:
		if not _used.has(names[i]):
			return names[i]
	return names[order[(commanders.size() + places.size()) % order.size()]]


## Takes a name; one that is taken gets a number.
func _keep(name: String) -> String:
	var out := name
	var n := 2
	while _used.has(out):
		out = "%s %d" % [name, n]
		n += 1
	_used[out] = true
	return out


## A pool's names in the order this seed gives them out.
func _order(pool: String, n: int) -> PackedInt32Array:
	if not _orders.has(pool):
		var salt := SALT
		for b in pool.to_utf8_buffer():
			salt = (salt * 31 + b) & SimRng.M32
		var rng := SimRng.new(seed_value ^ salt)
		var order := PackedInt32Array(range(n))
		for i in range(n - 1, 0, -1):
			var j := rng.next_below(i + 1)
			var x := order[i]
			order[i] = order[j]
			order[j] = x
		_orders[pool] = order
	return _orders[pool]


# --- saving -----------------------------------------------------------------------

func snapshot() -> Dictionary:
	return {"seed": seed_value, "commanders": commanders.duplicate(), "places": places.duplicate(),
		"squads": squads.duplicate(), "led_by": led_by.duplicate(), "raised": raised.duplicate()}


func restore(snap: Dictionary) -> void:
	seed_value = int(snap.get("seed", seed_value))
	commanders = (snap.get("commanders", {}) as Dictionary).duplicate()
	places = (snap.get("places", {}) as Dictionary).duplicate()
	squads = (snap.get("squads", {}) as Dictionary).duplicate()
	led_by = (snap.get("led_by", {}) as Dictionary).duplicate()
	raised = (snap.get("raised", {}) as Dictionary).duplicate()
	_orders = {}
	_used = {}
	for given: Dictionary in [commanders, places]:
		for key: int in given:
			_used[given[key]] = true


## For the state hash: every name, in key order.
func hash_text() -> String:
	var out := ""
	for given: Dictionary in [commanders, places, squads, led_by, raised]:
		var keys: Array = given.keys()
		keys.sort()
		out += "N%d:" % keys.size()
		for key: int in keys:
			out += "%d=%s;" % [key, given[key]]
	return out
