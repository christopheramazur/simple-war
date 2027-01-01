class_name WorkshopScenario
extends RefCounted
## One behaviour-workshop scenario (sw-tho3.3, U1 B3, GDD 05 §5.7): a
## hand-placed micro-battle, its scripted orders, variants and probes, read
## from data/sim/workshop/<id>.json. The schema is data/sim/workshop/README.md.
##
## Loading validates everything and quantizes every decimal once, here, so
## nothing downstream touches a float (README "Fixed point"):
##   decimal -> thousandths: round(v * 1000), ties away from zero
##   thousandths -> fixed:   Fixed.round_div(milli * Fixed.ONE, 1000)
## Positions, facings and patches become fixed; probe bounds and compare
## factors stay in thousandths ("milli"), the unit probe values are in.
## Errors read "<file>: <field path>: <problem>".

const DIR := "res://data/sim/workshop"
const STATUSES: Array[String] = ["gate", "pending", "explore"]
const PACKAGES: Dictionary = {
	"rules-fixture": "res://tests/fixtures/rules",
	"core": "res://data/packages/core",
	"arena": "res://data/packages/arena",
	# Weapons and shooters for the firing range only (sw-ln92.6).
	"firing_range": "res://data/sim/packages/firing_range",
}
## Packages a package needs loaded beside it (its manifest's dependencies),
## so the workshop can run it: arena builds on core (sw-l1su.2).
const PACKAGE_NEEDS: Dictionary = {
	"arena": ["core"],
	"firing_range": ["core"],
}
## The variant every scenario has: the file's own script and patches.
const BASE := "base"
## Probe kinds read from one snapshot (`at`) and over a window (`over`);
## spacing works both ways.
const AT_KINDS: Array[String] = ["activity", "hold", "fire", "distance", "within", "spacing", "pool"]
const OVER_KINDS: Array[String] = ["damage", "dps", "dps_engaged", "first_shot", "shooters", "first_shot_ticks",
		"shots", "duty", "victims", "kills", "spacing", "moved", "first_kill", "mean_kill", "wipe", "waste",
		"events", "refusals", "arrival", "incoherent", "stretch", "path_ratio", "stuck", "turning", "held", "overlap", "overspeed", "blocked", "jam", "deadlock", "locked", "explored", "backs", "parted", "lanes_clear", "walked",
		"friendly_hits", "aim_error", "hit_share"]
## Run-wide counts (sw-l1su.45): they name no squad. `events` counts the
## events of type `event` in the window whose data equals every `match` entry
## (a string naming a squad key reads as that squad's ID); `refusals` counts
## the handler commands the run refused, filtered by `reason` (a substring)
## and `player`.
const RUN_KINDS: Array[String] = ["events", "refusals"]
const NEEDS_TARGET: Array[String] = ["fire", "distance", "within", "first_kill", "mean_kill", "wipe", "waste"]
const VICTIM_KEYS: Array[String] = ["distinct", "max_per_victim", "overkill"]
## LineOfFire.check codes by name.
const FIRE_CODES: Array[String] = ["out_of_range", "shot", "blocked", "min_range", "no_target"]
const RELS: Array[String] = [">=", "<=", ">", "<", "=="]
## Patch stats: per unit (hp fixed, ammo whole) or a squad pool (fixed).
const PATCH_STATS: Array[String] = ["hp", "ammo", "stamina", "instinct", "morale", "prowess", "legend", "fire_policy", "pin", "bundle"]
const ORDER_KEYS: Array[String] = ["squad", "type", "x", "y", "target", "run", "keep", "abilities", "unchecked", "dodge", "when", "facing", "queue", "then", "cluster", "pace"]
const VARIANT_KEYS: Array[String] = ["script", "patch", "place", "doc", "autoplay", "tune"]

## Handlers (sw-l1su.68): player -> {"command": 1-5}.
var handlers: Dictionary = {}
## Autoplay seats (sw-l1su.126, arena only): player -> controller_profile id.
## Each turn that seat's handler issues its own commands (ArenaWorkshop), so
## a gate can watch a trait play; a variant's `autoplay` replaces it per player
## ("" turns a seat back to scripted).
var autoplay: Dictionary = {}
var path: String = ""
var id: String = ""
var component: String = ""
var doc: String = ""
var status: String = "gate"
## Why to come back to it, for one that is fine for now ("" = nothing to do). The
## scenario list marks it.
var revisit: String = ""
var package: String = "rules-fixture"
## The battle scenario in the package whose rules and map the run uses.
var map: String = "duel_crossroads"
## Flatten the map to its base ground (no cover, no walls).
var open: bool = false
var seed_value: int = 1
var turns: int = 1
## Take a BattleProbe snapshot every N ticks (plus every tick an `at` probe
## names, and the end of every turn).
var probe_stride: int = 1
## Milliseconds of battle per turn (file field turn_s, seconds) over the map's own (sw-iqz6.11: an arena match's
## turn length); 0 keeps the map's.
var turn_ms: int = 0
## [{key, player, squad, x, y (fixed), facing (angle), dummy {armed, hp
## (fixed, -1 = own), stationary}, patch {stat: fixed or int}}]
var squads: Array = []
## turn (int) or (turn, milliseconds) Vector2i -> [order with squad/target keys; x, y
## fixed]. A Vector2i key is a mid-turn order: it takes effect once
## that much of the turn has run (file key "<turn>@<seconds>s").
var orders: Dictionary = {}
## name -> {script: {turn: orders}, patch: {key: {stat: value}}, place:
## {key: [x, y] or [x, y, facing] fixed}, tune: as `tune`}
var variants: Dictionary = {}
## [{id, kind, squad, target, pending, variants (the expectation holds in
## these; default base), at {turn, ms} | over {t0, ms0, t1, ms1}, expect}]
var probes: Array = []
## [{metric, probe, sub, lhs, rhs, rel, factor (milli)}]
var compare: Array = []
## Content changes this scenario runs with (sw-ln92.2): template ID -> values
## merged over that template's own, null going back to the default. The run
## builds its own template table from them (WorkshopTuning), so the numbers
## reach the battle the way package data does.
var tune: Dictionary = {}
## The file as parsed, for saving edits back (WorkshopDraft). Read-only.
var raw: Dictionary = {}
var errors: PackedStringArray = PackedStringArray()


## Loads a scenario file, or one cell of a grid ("<grid file>#<cell>").
static func load_file(file: String) -> WorkshopScenario:
	if file.contains("#"):
		return WorkshopGrid.load_file(file.get_slice("#", 0)).scenario(file.get_slice("#", 1))
	var s := WorkshopScenario.new()
	s.path = file
	if not FileAccess.file_exists(file):
		s.errors.append("%s: no such file" % file)
		return s
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK:
		s.errors.append("%s: line %d: %s" % [file, json.get_error_line(), json.get_error_message()])
		return s
	s._read(json.data)
	return s


static func from_dict(d: Variant, label: String = "<dict>") -> WorkshopScenario:
	var s := WorkshopScenario.new()
	s.path = label
	s._read(d)
	return s


## A scenario by ID from DIR, a path, or a grid's cell ("<grid ID>#<cell>").
static func find(id_or_path: String) -> WorkshopScenario:
	return load_file(path_of(id_or_path))


## The path `find` reads for an ID ("<id>", "<grid>#<cell>"); a path is itself.
static func path_of(id_or_path: String) -> String:
	if id_or_path.get_slice("#", 0).ends_with(".json"):
		return id_or_path
	if id_or_path.contains("#"):
		return "%s/%s.json#%s" % [WorkshopGrid.DIR, id_or_path.get_slice("#", 0), id_or_path.get_slice("#", 1)]
	return DIR.path_join(id_or_path + ".json")


## Every scenario file in `dir`, sorted.
static func list(dir: String = DIR) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".json"):
			out.append(dir.path_join(f))
	out.sort()
	return out


func is_valid() -> bool:
	return errors.is_empty()


func variant_names() -> PackedStringArray:
	var out := PackedStringArray([BASE])
	var names: Array = variants.keys()
	names.sort()
	for n: String in names:
		out.append(n)
	return out


## The squads and script a variant runs: its `script` turns replace the base
## script's turn (its start orders and its mid-turn orders alike; other turns
## stay), its `patch` merges shallowly over each squad's base patch (stat by
## stat), its `place` moves squads, and its `tune` merges over the base's
## (tune_of). {} if unknown.
func resolved(variant: String) -> Dictionary:
	if variant != BASE and not variants.has(variant):
		return {}
	var sq: Array = squads.duplicate(true)
	var sc: Dictionary = orders.duplicate(true)
	if variant != BASE:
		var v: Dictionary = variants[variant]
		var turns_named := {}
		for k: Variant in v["script"]:
			turns_named[turn_of(k)] = true
		for bk: Variant in sc.keys():
			if turns_named.has(turn_of(bk)):
				sc.erase(bk)
		for k: Variant in v["script"]:
			sc[k] = (v["script"][k] as Array).duplicate(true)
		for d: Dictionary in sq:
			var p: Dictionary = v["patch"].get(d["key"], {})
			(d["patch"] as Dictionary).merge(p, true)
			if v["place"].has(d["key"]):
				d["x"] = v["place"][d["key"]][0]
				d["y"] = v["place"][d["key"]][1]
				if (v["place"][d["key"]] as Array).size() > 2:
					d["facing"] = v["place"][d["key"]][2]
	var ap: Dictionary = autoplay.duplicate()
	if variant != BASE:
		ap.merge(variants[variant].get("autoplay", {}), true)
	for p: int in ap.keys():
		if String(ap[p]).is_empty():
			ap.erase(p)
	return {"squads": sq, "script": sc, "autoplay": ap}


## The content changes `variant` runs with: the base `tune` with the
## variant's merged over it, value by value.
func tune_of(variant: String) -> Dictionary:
	var out := tune.duplicate(true)
	if variants.has(variant):
		SimVariant._merge(out, (variants[variant]["tune"] as Dictionary).duplicate(true))
	return out


## The turn a script key belongs to: an int turn, or the turn of a (turn, ms).
static func turn_of(k: Variant) -> int:
	return (k as Vector2i).x if typeof(k) == TYPE_VECTOR2I else int(k)


# --- quantization ------------------------------------------------------------

## Thousandths of a JSON number, ties away from zero (the one float step).
static func milli(v: Variant) -> int:
	return int(round(float(v) * 1000.0))


## A JSON number as fixed, through thousandths.
static func to_fixed(v: Variant) -> int:
	return Fixed.round_div(milli(v) * Fixed.ONE, 1000)


## Degrees (0 = east, 90 = south, counter to the screen's y-down) to a
## fixed angle (Fixed.ANGLE_FULL per turn), through thousandths.
static func to_angle(v: Variant) -> int:
	var m := posmod(milli(v), 360000)
	return Fixed.round_div(m * Fixed.ANGLE_FULL, 360000) & Fixed.ANGLE_MASK


# --- reading -----------------------------------------------------------------

func _err(field: String, msg: String) -> void:
	errors.append("%s: %s: %s" % [path, field, msg])


static func _is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


static func _is_whole(v: Variant) -> bool:
	return _is_num(v) and float(v) == floorf(float(v))


func _read(d: Variant) -> void:
	if typeof(d) != TYPE_DICTIONARY:
		_err("(root)", "must be an object")
		return
	var known := ["id", "component", "doc", "status", "package", "map", "open", "seed", "turns",
		"probe_stride", "squads", "script", "variants", "probes", "compare", "handlers", "autoplay", "turn_s", "tune", "revisit"]
	raw = d
	for k: String in d:
		if not k in known:
			_err(k, "unknown field (known: %s)" % ", ".join(known))
	id = _str(d, "id", "", true)
	if id != "" and path.ends_with(".json") and path.get_file().get_basename() != id:
		_err("id", "'%s' must match the file name '%s'" % [id, path.get_file()])
	component = _str(d, "component", "", true)
	doc = _str(d, "doc", "", false)
	revisit = _str(d, "revisit", "", false)
	status = _str(d, "status", "gate", false)
	if not status in STATUSES:
		_err("status", "'%s' is not one of %s" % [status, ", ".join(STATUSES)])
	# Handlers (sw-l1su.68): player -> {"command": 1-5}, the deploy arc's size.
	var hd: Variant = d.get("handlers", {})
	if typeof(hd) != TYPE_DICTIONARY:
		_err("handlers", "must be an object: player -> {command}")
	else:
		for k: Variant in hd:
			var hv: Variant = hd[k]
			if not str(k).is_valid_int() or typeof(hv) != TYPE_DICTIONARY or not _is_whole((hv as Dictionary).get("command", 3)):
				_err("handlers.%s" % str(k), "must be a player number -> {\"command\": 1-5}")
				continue
			handlers[int(str(k))] = {"command": clampi(int((hv as Dictionary).get("command", 3)), 1, 5)}
	package = _str(d, "package", "rules-fixture", false)
	if not PACKAGES.has(package):
		_err("package", "'%s' is not one of %s" % [package, ", ".join(PACKAGES.keys())])
	map = _str(d, "map", "duel_crossroads", false)
	if d.has("open") and typeof(d["open"]) != TYPE_BOOL:
		_err("open", "must be true or false")
	open = d.get("open", false) == true
	seed_value = _int(d, "seed", 1, 0)
	turns = _int(d, "turns", 1, 1)
	probe_stride = _int(d, "probe_stride", 1, 1)
	if d.has("turn_s"):
		turn_ms = roundi(float(str(d["turn_s"])) * 1000.0) if str(d["turn_s"]).is_valid_float() else 0
		if turn_ms <= 0:
			_err("turn_s", "must be a number of seconds above 0")
	_read_squads(d.get("squads"))
	var keys := {}
	for s: Dictionary in squads:
		keys[s["key"]] = s
	orders = _read_script(d.get("script", {}), "script", keys)
	autoplay = _read_autoplay(d.get("autoplay", {}), "autoplay", false)
	tune = _read_tune(d.get("tune", {}), "tune")
	_read_variants(d.get("variants", {}), keys)
	_check_autoplay()
	_read_probes(d.get("probes", []), keys)
	_read_compare(d.get("compare", []))
	if status == "explore" and not probes.is_empty():
		_err("probes", "an explore scenario has no probes (make it pending or gate)")


func _str(d: Dictionary, k: String, def: String, required: bool) -> String:
	if not d.has(k):
		if required:
			_err(k, "missing")
		return def
	if typeof(d[k]) != TYPE_STRING or (d[k] as String).is_empty():
		_err(k, "must be a non-empty string")
		return def
	return d[k]


func _int(d: Dictionary, k: String, def: int, lo: int) -> int:
	if not d.has(k):
		return def
	if not _is_whole(d[k]) or int(d[k]) < lo:
		_err(k, "must be a whole number >= %d" % lo)
		return def
	return int(d[k])


func _read_squads(v: Variant) -> void:
	if typeof(v) != TYPE_ARRAY or (v as Array).is_empty():
		_err("squads", "must be a non-empty list")
		return
	var seen := {}
	for i in (v as Array).size():
		var f := "squads[%d]" % i
		var s: Variant = v[i]
		if typeof(s) != TYPE_DICTIONARY:
			_err(f, "must be an object")
			continue
		for k: String in s:
			if not k in ["key", "player", "squad", "at", "facing", "dummy", "patch", "bench", "slot", "loadout"]:
				_err("%s.%s" % [f, k], "unknown field")
		var key: Variant = s.get("key")
		if typeof(key) != TYPE_STRING or (key as String).is_empty():
			_err(f + ".key", "must be a non-empty string")
			continue
		if seen.has(key):
			_err(f + ".key", "'%s' is used twice" % key)
			continue
		seen[key] = true
		var out := {"key": key, "player": 1, "squad": "", "x": 0, "y": 0, "facing": 0,
			"dummy": {"armed": true, "hp": -1, "stationary": false}, "patch": {}, "bench": false, "slot": 0,
			"loadout": PackedStringArray()}
		if not s.has("player") or not _is_whole(s["player"]) or int(s["player"]) < 1:
			_err(f + ".player", "must be a player number (1, 2, ...)")
		else:
			out["player"] = int(s["player"])
		if typeof(s.get("squad")) != TYPE_STRING or (s.get("squad") as String).is_empty():
			_err(f + ".squad", "must be a squad template ID")
		else:
			out["squad"] = s["squad"]
		var at: Variant = s.get("at")
		if typeof(at) != TYPE_ARRAY or (at as Array).size() != 2 or not _is_num(at[0]) or not _is_num(at[1]):
			_err(f + ".at", "must be [x, y] in metres")
		else:
			out["x"] = to_fixed(at[0])
			out["y"] = to_fixed(at[1])
		if s.has("facing"):
			if not _is_num(s["facing"]):
				_err(f + ".facing", "must be degrees (0 = east, 180 = west)")
			else:
				out["facing"] = to_angle(s["facing"])
		if s.has("dummy"):
			_read_dummy(s["dummy"], f + ".dummy", out["dummy"])
		out["patch"] = _read_patch(s.get("patch", {}), f + ".patch")
		# Arena (sw-l1su.10): a bench creature (alive, not fielded) or a field slot (1 and up).
		if s.has("bench"):
			if typeof(s["bench"]) != TYPE_BOOL:
				_err(f + ".bench", "must be true or false")
			else:
				out["bench"] = s["bench"]
		if s.has("slot"):
			if not _is_whole(s["slot"]) or int(s["slot"]) < 1:
				_err(f + ".slot", "must be a field slot (1 and up)")
			else:
				out["slot"] = int(s["slot"])
		# The abilities it brings (sw-l1su.99): names from its template's list,
		# a creature's learnable ones included; absent or empty, its default.
		if s.has("loadout"):
			var lo: Variant = s["loadout"]
			if typeof(lo) != TYPE_ARRAY or (lo as Array).any(func(x: Variant) -> bool: return typeof(x) != TYPE_STRING):
				_err(f + ".loadout", "must be a list of ability IDs")
			else:
				out["loadout"] = PackedStringArray(lo)
		squads.append(out)


func _read_dummy(v: Variant, f: String, out: Dictionary) -> void:
	if typeof(v) != TYPE_DICTIONARY:
		_err(f, "must be an object {armed, hp, stationary}")
		return
	for k: String in v:
		match k:
			"armed", "stationary":
				if typeof(v[k]) != TYPE_BOOL:
					_err("%s.%s" % [f, k], "must be true or false")
				else:
					out[k] = v[k]
			"hp":
				if not _is_num(v[k]) or float(v[k]) <= 0.0:
					_err(f + ".hp", "must be a positive number (HP per unit)")
				else:
					out["hp"] = to_fixed(v[k])
			_:
				_err("%s.%s" % [f, k], "unknown field (armed, hp, stationary)")


func _read_patch(v: Variant, f: String) -> Dictionary:
	var out := {}
	if typeof(v) != TYPE_DICTIONARY:
		_err(f, "must be an object {stat: value}")
		return out
	for k: String in v:
		if not k in PATCH_STATS:
			_err("%s.%s" % [f, k], "unknown stat (known: %s)" % ", ".join(PATCH_STATS))
		elif k == "fire_policy":
			# The squad's targeting policy (TargetPolicy, sw-pd2l.4), stored
			# as its index in DataSchema.FIRE_POLICIES.
			var i := DataSchema.FIRE_POLICIES.find(str(v[k])) if typeof(v[k]) == TYPE_STRING else -1
			if i < 0:
				_err("%s.%s" % [f, k], "must be one of %s" % ", ".join(DataSchema.FIRE_POLICIES))
			else:
				out[k] = i
		elif k == "pin":
			# Pools that ignore every flow (BattleSquads.pinned, sw-pd2l.5):
			# a list of pool names, stored as a bitmask.
			var mask := 0
			if typeof(v[k]) != TYPE_ARRAY:
				_err("%s.%s" % [f, k], "must be a list of pools (%s)" % ", ".join(DataSchema.SIMPL))
			else:
				for pn: Variant in v[k]:
					var pi := DataSchema.SIMPL.find(str(pn))
					if pi < 0:
						_err("%s.%s" % [f, k], "unknown pool '%s' (known: %s)" % [str(pn), ", ".join(DataSchema.SIMPL)])
					else:
						mask |= 1 << pi
			out[k] = mask
		elif k == "bundle":
			# A standing effect bundle the squad is placed holding (a handler
			# trait's stats, sw-l1su.33); checked against the package at run.
			if typeof(v[k]) != TYPE_STRING or str(v[k]).is_empty():
				_err("%s.%s" % [f, k], "must be a bundle id")
			else:
				out[k] = str(v[k])
		elif k == "ammo":
			if not _is_whole(v[k]) or int(v[k]) < 0:
				_err("%s.%s" % [f, k], "must be a whole number >= 0")
			else:
				out[k] = int(v[k])
		elif not _is_num(v[k]) or float(v[k]) < 0.0 or (k == "hp" and float(v[k]) <= 0.0):
			_err("%s.%s" % [f, k], "must be a number >= 0" if k != "hp" else "must be a positive number")
		else:
			out[k] = to_fixed(v[k])
	return out


## {"<turn>": [orders], "<turn>@<seconds>s": [orders]} -> {turn: [orders],
## Vector2i(turn, milliseconds): [orders]}; squad and target stay keys. A mid-turn
## key takes effect once that much of the turn has run (above 0, inside it).
func _read_script(v: Variant, f: String, keys: Dictionary) -> Dictionary:
	var out := {}
	if typeof(v) != TYPE_DICTIONARY:
		_err(f, "must be an object {\"<turn>\": [orders]}")
		return out
	for tk: String in v:
		var tf := "%s.%s" % [f, tk]
		var parts := tk.split("@")
		var ok := parts.size() <= 2 and parts[0].is_valid_int() and int(parts[0]) >= 1
		if parts.size() == 2:
			ok = ok and _ms(parts[1]) > 0
		if not ok:
			_err(tf, "the key must be a turn number (1, 2, ...) or \"<turn>@<seconds>s\" (above 0, as \"1@2.5s\")")
			continue
		var t := int(parts[0])
		var key: Variant = t if parts.size() == 1 else Vector2i(t, _ms(parts[1]))
		if t > turns:
			_err(tf, "turn %d is past the scenario's %d turns" % [t, turns])
		if typeof(v[tk]) != TYPE_ARRAY:
			_err(tf, "must be a list of orders")
			continue
		var orders: Array = []
		for i in (v[tk] as Array).size():
			var o: Variant = _read_order(v[tk][i], "%s[%d]" % [tf, i], keys)
			if o != null:
				orders.append(o)
		out[key] = orders
	return out


func _read_order(o: Variant, f: String, keys: Dictionary) -> Variant:
	if typeof(o) != TYPE_DICTIONARY:
		_err(f, "must be an order object")
		return null
	if (o as Dictionary).has("handler"):
		return _read_handler(o, f, keys)
	if (o as Dictionary).has("deploy"):
		return _read_deploy(o, f, keys)
	if (o as Dictionary).has("terrain"):
		return _read_terrain(o, f)
	var out := {}
	for k: String in o:
		if not k in ORDER_KEYS:
			_err("%s.%s" % [f, k], "unknown field (BattleOrders: %s)" % ", ".join(ORDER_KEYS))
			return null
	var key: Variant = o.get("squad")
	if typeof(key) != TYPE_STRING or not keys.has(key):
		_err(f + ".squad", "must be a squad key from squads")
		return null
	if keys[key]["dummy"]["stationary"]:
		_err(f + ".squad", "'%s' is a stationary dummy and takes no orders" % key)
		return null
	out["squad"] = key
	var t: Variant = o.get("type", "hold")
	if typeof(t) != TYPE_STRING or not BattleOrders.TYPES.has(t):
		_err(f + ".type", "must be one of %s" % ", ".join(BattleOrders.TYPES.keys()))
		return null
	out["type"] = t
	for k: String in ["x", "y"]:
		if o.has(k):
			if not _is_num(o[k]):
				_err("%s.%s" % [f, k], "must be metres")
				return null
			out[k] = to_fixed(o[k])
	if o.has("target"):
		if typeof(o["target"]) != TYPE_STRING or not keys.has(o["target"]):
			_err(f + ".target", "must be a squad key from squads")
			return null
		out["target"] = o["target"]
	if o.has("run"):
		out["run"] = o["run"]
	# The facing it ends on, a binary angle (BattleOrders).
	if o.has("facing"):
		if not _is_whole(o["facing"]):
			_err(f + ".facing", "must be a binary angle")
			return null
		out["facing"] = int(o["facing"])
	# Squads ordered together and the pace they walk at (BattleOrders checks).
	for k: String in ["cluster", "pace"]:
		if o.has(k):
			out[k] = int(o[k]) if k == "cluster" and _is_num(o[k]) else o[k]
	# A chain (OrderChain): orders of the same squad, without its key.
	if o.has("queue"):
		out["queue"] = o["queue"]
	if o.has("then"):
		if typeof(o["then"]) != TYPE_ARRAY:
			_err(f + ".then", "must be a list of orders")
			return null
		var links := []
		for i in (o["then"] as Array).size():
			if typeof(o["then"][i]) != TYPE_DICTIONARY:
				_err("%s.then[%d]" % [f, i], "must be an order object")
				return null
			var link: Variant = _read_order((o["then"][i] as Dictionary).merged({"squad": key}), "%s.then[%d]" % [f, i], keys)
			if link == null:
				return null
			(link as Dictionary).erase("squad")
			links.append(link)
		out["then"] = links
	# Leave to sidestep shots it reads (sw-l1su.81).
	if o.has("dodge"):
		if typeof(o["dodge"]) != TYPE_BOOL:
			_err(f + ".dodge", "must be true or false")
			return null
		out["dodge"] = o["dodge"]
	# Conditional triggers (sw-l1su.83), checked by BattleOrders.
	if o.has("when"):
		out["when"] = o["when"]
	# A judged engagement band, [min, max] metres (sw-l1su.59).
	if o.has("keep"):
		var k: Variant = o["keep"]
		if typeof(k) != TYPE_ARRAY or (k as Array).size() != 2 or not _is_num(k[0]) or not _is_num(k[1]):
			_err(f + ".keep", "must be [min, max] metres")
			return null
		out["keep"] = [to_fixed(k[0]) if float(k[0]) >= 0.0 else -1, to_fixed(k[1])]
	if o.has("abilities"):
		if typeof(o["abilities"]) != TYPE_ARRAY:
			_err(f + ".abilities", "must be a list")
			return null
		# A point ability's aim is metres here, fixed in the order (sw-l1su.25).
		var abl := []
		for a: Variant in o["abilities"]:
			if typeof(a) == TYPE_DICTIONARY:
				var d := (a as Dictionary).duplicate()
				if d.has("target") and (typeof(d["target"]) != TYPE_STRING or not keys.has(d["target"])):
					_err(f + ".abilities.target", "must be a squad key from squads")
					return null
				for k: String in ["x", "y"]:
					if d.has(k) and _is_num(d[k]):
						d[k] = to_fixed(d[k])
				abl.append(d)
			else:
				abl.append(a)
		out["abilities"] = abl
	if o.has("unchecked"):
		if typeof(o["unchecked"]) != TYPE_BOOL:
			_err(f + ".unchecked", "must be true or false")
			return null
		out["unchecked"] = o["unchecked"]
	return out


## A handler command (sw-l1su.10, the arena switch): {"handler": player,
## "type": "switch", "slot": field slot, "in": squad key of a bench squad}.
## Checked and executed after the turn's orders, as the battle's Reveal does.
func _read_handler(o: Dictionary, f: String, keys: Dictionary) -> Variant:
	for k: String in o:
		if not k in ["handler", "type", "slot", "in", "x", "y"]:
			_err("%s.%s" % [f, k], "unknown field (handler: handler, type, slot, in, x, y)")
			return null
	if not _is_whole(o["handler"]) or int(o["handler"]) < 1:
		_err(f + ".handler", "must be a player number (1, 2, ...)")
		return null
	if o.get("type") != "switch":
		_err(f + ".type", "must be \"switch\" (the only handler command the workshop plays)")
		return null
	if not _is_whole(o.get("slot", null)) or int(o["slot"]) < 1:
		_err(f + ".slot", "must be a field slot (1 and up)")
		return null
	if typeof(o.get("in")) != TYPE_STRING or not keys.has(o["in"]):
		_err(f + ".in", "must be a squad key from squads")
		return null
	var out := {"handler": int(o["handler"]), "type": "switch", "slot": int(o["slot"]), "in": o["in"]}
	if o.has("x") or o.has("y"):
		if not _is_num(o.get("x")) or not _is_num(o.get("y")):
			_err(f + ".x", "a landing point needs x and y in metres")
			return null
		out["x"] = to_fixed(o["x"])
		out["y"] = to_fixed(o["y"])
	return out


## A change of the ground (sw-ln92.12): {"terrain": feature ID, "x", "y", "w",
## "h": whole metres}. The battle's runtime terrain, as an ability that builds
## a wall writes it, made before the turn's orders. Only at a turn's start: a
## BattleCursor replays mid-turn orders, not this.
func _read_terrain(o: Dictionary, f: String) -> Variant:
	for k: String in o:
		if not k in ["terrain", "x", "y", "w", "h"]:
			_err("%s.%s" % [f, k], "unknown field (terrain: terrain, x, y, w, h)")
			return null
	if "@" in f:
		_err(f, "terrain changes at a turn's start only")
		return null
	if typeof(o["terrain"]) != TYPE_STRING:
		_err(f + ".terrain", "must be a terrain feature ID")
		return null
	var out := {"terrain": o["terrain"]}
	for k: String in ["x", "y", "w", "h"]:
		if not _is_whole(o.get(k)) or int(o[k]) < (1 if k in ["w", "h"] else 0):
			_err("%s.%s" % [f, k], "must be whole metres")
			return null
		out[k] = int(o[k])
	return out


## A deployment placement (sw-4upn.18, a turn-1 input): {"deploy": player,
## "squad": squad key, "x", "y": metres}. Applied at turn 1's Reveal, before
## the orders, as BattleSession.submit_deployment's are (BattleDeploy); the
## squad keeps its facing. Only a deploying battle takes it.
func _read_deploy(o: Dictionary, f: String, keys: Dictionary) -> Variant:
	for k: String in o:
		if not k in ["deploy", "squad", "x", "y"]:
			_err("%s.%s" % [f, k], "unknown field (deploy: deploy, squad, x, y)")
			return null
	if not _is_whole(o["deploy"]) or int(o["deploy"]) < 1:
		_err(f + ".deploy", "must be a player number (1, 2, ...)")
		return null
	if typeof(o.get("squad")) != TYPE_STRING or not keys.has(o["squad"]):
		_err(f + ".squad", "must be a squad key from squads")
		return null
	if not _is_num(o.get("x")) or not _is_num(o.get("y")):
		_err(f + ".x", "a placement needs x and y in metres")
		return null
	return {"deploy": int(o["deploy"]), "squad": o["squad"], "x": to_fixed(o["x"]), "y": to_fixed(o["y"])}


func _read_variants(v: Variant, keys: Dictionary) -> void:
	if typeof(v) != TYPE_DICTIONARY:
		_err("variants", "must be an object {name: {script, patch}}")
		return
	for name: String in v:
		var f := "variants.%s" % name
		if name == BASE:
			_err(f, "'base' is the file's own script and patches; pick another name")
			continue
		var d: Variant = v[name]
		if typeof(d) != TYPE_DICTIONARY:
			_err(f, "must be an object {script, patch}")
			continue
		for k: String in d:
			if not k in VARIANT_KEYS:
				_err("%s.%s" % [f, k], "unknown field (%s)" % ", ".join(VARIANT_KEYS))
		var place := {}
		var lv: Variant = d.get("place", {})
		if typeof(lv) != TYPE_DICTIONARY:
			_err(f + ".place", "must be an object {squad key: [x, y] or [x, y, facing]}")
		else:
			for key: String in lv:
				var at: Variant = lv[key]
				if not keys.has(key):
					_err("%s.place.%s" % [f, key], "not a squad key")
				elif typeof(at) != TYPE_ARRAY or not (at as Array).size() in [2, 3] or not (at as Array).all(_is_num):
					_err("%s.place.%s" % [f, key], "must be [x, y] in metres, or [x, y, facing] with degrees")
				else:
					place[key] = [to_fixed(at[0]), to_fixed(at[1])]
					if (at as Array).size() > 2:
						(place[key] as Array).append(to_angle(at[2]))
		var patch := {}
		var pv: Variant = d.get("patch", {})
		if typeof(pv) != TYPE_DICTIONARY:
			_err(f + ".patch", "must be an object {squad key: {stat: value}}")
		else:
			for key: String in pv:
				if not keys.has(key):
					_err("%s.patch.%s" % [f, key], "not a squad key")
				else:
					patch[key] = _read_patch(pv[key], "%s.patch.%s" % [f, key])
		variants[name] = {"script": _read_script(d.get("script", {}), f + ".script", keys), "patch": patch, "place": place,
			"autoplay": _read_autoplay(d.get("autoplay", {}), f + ".autoplay", true),
			"tune": _read_tune(d.get("tune", {}), f + ".tune")}


## Content changes: {template ID: {field: value}}. Which templates and fields
## exist is the package's to say, so WorkshopTuning checks them at the run.
func _read_tune(v: Variant, f: String) -> Dictionary:
	var out := {}
	if typeof(v) != TYPE_DICTIONARY:
		_err(f, "must be an object {template ID: {field: value}}")
		return out
	for id: String in v:
		if typeof(v[id]) != TYPE_DICTIONARY:
			_err("%s.%s" % [f, id], "must be an object {field: value}")
		else:
			out[id] = WorkshopTuning.plain(v[id])
	return out


## Autoplay seats: {"<player>": "<controller_profile id>"}; in a variant ""
## is allowed (that seat goes back to its script).
func _read_autoplay(v: Variant, f: String, allow_off: bool) -> Dictionary:
	var out := {}
	if typeof(v) != TYPE_DICTIONARY:
		_err(f, "must be an object: player -> controller_profile id")
		return out
	for k: Variant in v:
		var pv: Variant = v[k]
		if not str(k).is_valid_int() or not int(str(k)) in [1, 2]:
			_err("%s.%s" % [f, str(k)], "must be player 1 or 2")
		elif typeof(pv) != TYPE_STRING or (not allow_off and (pv as String).is_empty()):
			_err("%s.%s" % [f, str(k)], "must be a controller_profile id")
		else:
			out[int(str(k))] = pv
	return out


## Autoplay runs the battle as an arena match: arena scenarios only, and every
## squad keyed "p<player>_<i>" (the match's own keys, i from 0 per player in
## file order) so the seat's handler can name its creatures.
func _check_autoplay() -> void:
	var any := not autoplay.is_empty()
	for n: String in variants:
		any = any or not (variants[n]["autoplay"] as Dictionary).is_empty()
	if not any:
		return
	if component != "arena":
		_err("autoplay", "only arena scenarios have autoplay seats (component \"arena\")")
	var next := {}
	for i in squads.size():
		var s: Dictionary = squads[i]
		var p := int(s["player"])
		var want := "p%d_%d" % [p, int(next.get(p, 0))]
		next[p] = int(next.get(p, 0)) + 1
		if s["key"] != want:
			_err("squads[%d].key" % i, "with autoplay seats the keys are the arena's: '%s' here" % want)


## "end" | "t<turn>" (after it resolved) | "t<turn>:<seconds>s" (once
## that much of it has run) -> {turn, ms}; turn -1 = the end of the run,
## ms -1 = after the turn resolved. settle() adds "tick", the frame.
func _parse_at(v: Variant, f: String) -> Dictionary:
	if typeof(v) == TYPE_STRING and v == "end":
		return {"turn": -1, "ms": -1, "tick": -1}
	var m := _turn_time(v)
	if m.is_empty():
		_err(f, "must be \"end\", \"t<turn>\" or \"t<turn>:<seconds>s\" (above 0)")
	return m


## "2.5s" -> 2500; -1 when it is not that.
static func _ms(v: String) -> int:
	var n := v.trim_suffix("s")
	if n == v or not n.is_valid_float() or float(n) < 0.0:
		return -1
	return roundi(float(n) * 1000.0)


func _turn_time(v: Variant) -> Dictionary:
	if typeof(v) != TYPE_STRING or not (v as String).begins_with("t"):
		return {}
	var parts := (v as String).substr(1).split(":")
	if parts.size() > 2 or not parts[0].is_valid_int() or int(parts[0]) < 1 or int(parts[0]) > turns:
		return {}
	if parts.size() == 2 and _ms(parts[1]) <= 0:
		return {}
	return {"turn": int(parts[0]), "ms": _ms(parts[1]) if parts.size() == 2 else -1, "tick": -1}


## "all" | "t<a>" | "t<a>-t<b>" | "t<a>:<from>s-<to>s" -> {t0, ms0, t1,
## ms1}: from `from` up to `to` seconds (ms1 -1 = the turn's end). settle()
## adds k0 and k1, the first and last tick inside (k1 -1 = the turn's last).
func _parse_over(v: Variant, f: String) -> Dictionary:
	var bad := "must be \"all\", \"t<turn>\", \"t<a>-t<b>\" or \"t<turn>:<from>s-<to>s\""
	if typeof(v) != TYPE_STRING:
		_err(f, bad)
		return {}
	var s: String = v
	if s == "all":
		return {"t0": 1, "ms0": 0, "t1": turns, "ms1": -1, "k0": 0, "k1": -1}
	if s.contains(":"):
		var head := s.split(":")
		var a := _turn_time(head[0])
		var ks := head[1].split("-") if head.size() == 2 else PackedStringArray()
		if a.is_empty() or ks.size() != 2 or _ms(ks[0]) < 0 or _ms(ks[1]) <= _ms(ks[0]):
			_err(f, bad)
			return {}
		return {"t0": a["turn"], "ms0": _ms(ks[0]), "t1": a["turn"], "ms1": _ms(ks[1]), "k0": 0, "k1": -1}
	var ts := s.split("-")
	var t0 := _turn_time(ts[0])
	var t1 := _turn_time(ts[1]) if ts.size() == 2 else t0
	if ts.size() > 2 or t0.is_empty() or t1.is_empty() or t1["turn"] < t0["turn"]:
		_err(f, bad)
		return {}
	return {"t0": t0["turn"], "ms0": 0, "t1": t1["turn"], "ms1": -1, "k0": 0, "k1": -1}


## Turns the probes' times into ticks at `tps`: at "tick" (the frame once that
## much of the turn has run) and over "k0", "k1". "" or the time that is not a
## whole tick at that rate.
func settle(tps: int) -> String:
	for p: Dictionary in probes:
		for part: Array in [["at", "ms"], ["over", "ms0"], ["over", "ms1"]]:
			var ms := int((p[part[0]] as Dictionary).get(part[1], -1)) if p.has(part[0]) else -1
			if ms >= 0 and ms * tps % 1000 != 0:
				return "probe %s: %s s is not a whole tick at %d per second" % [p["id"], String.num(ms / 1000.0), tps]
		if p.has("at"):
			p["at"]["tick"] = p["at"]["ms"] * tps / 1000 - 1 if p["at"]["ms"] > 0 else -1
		if p.has("over"):
			p["over"]["k0"] = p["over"]["ms0"] * tps / 1000
			p["over"]["k1"] = p["over"]["ms1"] * tps / 1000 - 1 if p["over"]["ms1"] > 0 else -1
	return ""


func _read_probes(v: Variant, keys: Dictionary) -> void:
	if typeof(v) != TYPE_ARRAY:
		_err("probes", "must be a list")
		return
	var ids := {}
	var kinds: Array[String] = AT_KINDS.duplicate()
	for k in OVER_KINDS:
		if not k in kinds:
			kinds.append(k)
	for i in (v as Array).size():
		var f := "probes[%d]" % i
		var p: Variant = v[i]
		if typeof(p) != TYPE_DICTIONARY:
			_err(f, "must be an object")
			continue
		var pid: Variant = p.get("id")
		if typeof(pid) != TYPE_STRING or (pid as String).is_empty() or (pid as String).contains("."):
			_err(f + ".id", "must be a non-empty string without dots")
			continue
		f = "probes.%s" % pid
		if ids.has(pid):
			_err(f, "the id is used twice")
			continue
		ids[pid] = true
		var kind := ""
		for k: String in p:
			if k in kinds:
				if kind != "":
					_err(f, "has two kinds ('%s' and '%s'); one per probe" % [kind, k])
				kind = k
			elif not k in ["id", "at", "over", "squad", "target", "pending", "variants", "doc", "event", "match", "reason", "player", "pool_id"]:
				_err("%s.%s" % [f, k], "unknown field (kinds: %s)" % ", ".join(kinds))
		if kind == "":
			_err(f, "needs one kind: %s" % ", ".join(kinds))
			continue
		var out := {"id": pid, "kind": kind, "squad": "", "target": "", "pending": p.get("pending", false) == true}
		if p.has("pending") and typeof(p["pending"]) != TYPE_BOOL:
			_err(f + ".pending", "must be true or false")
		out["variants"] = PackedStringArray([BASE])
		if p.has("variants"):
			var names := variant_names()
			var vs: Variant = p["variants"]
			if typeof(vs) == TYPE_STRING and vs == "all":
				out["variants"] = names
			elif typeof(vs) != TYPE_ARRAY or (vs as Array).is_empty() 					or (vs as Array).any(func(n: Variant) -> bool: return not n in names):
				_err(f + ".variants", "must be \"all\" or a list of variant names (%s)" % ", ".join(names))
			else:
				out["variants"] = PackedStringArray(vs)
		if p.has("at") == p.has("over"):
			_err(f, "needs exactly one of 'at' or 'over'")
			continue
		if p.has("at"):
			if not kind in AT_KINDS:
				_err(f + ".at", "'%s' is measured over a window: use 'over'" % kind)
				continue
			out["at"] = _parse_at(p["at"], f + ".at")
		else:
			if not kind in OVER_KINDS:
				_err(f + ".over", "'%s' is read at one moment: use 'at'" % kind)
				continue
			out["over"] = _parse_over(p["over"], f + ".over")
		for k: String in ["squad", "target"]:
			if p.has(k):
				if typeof(p[k]) != TYPE_STRING or not keys.has(p[k]):
					_err("%s.%s" % [f, k], "must be a squad key from squads")
				else:
					out[k] = p[k]
		if kind in RUN_KINDS:
			_read_run_probe(p, kind, out, f, keys)
		elif kind == "pool":
			# A registry pool's value (sw-l1su.42): `pool_id` names it; a handler
			# pool is read with `player`, a squad pool with `squad`.
			if typeof(p.get("pool_id")) != TYPE_STRING or (p["pool_id"] as String).is_empty():
				_err(f + ".pool_id", "'pool' needs the registry pool's ID, e.g. \"arena_energy\"")
			out["pool_id"] = String(p.get("pool_id", ""))
			out["player"] = int(p["player"]) if _is_whole(p.get("player")) else -1
			if out["player"] < 0 and out["squad"] == "":
				_err(f, "'pool' needs a player (handler pool) or a squad (squad pool)")
		elif out["squad"] == "":
			_err(f + ".squad", "missing")
		if kind in NEEDS_TARGET and out["target"] == "":
			_err(f + ".target", "'%s' needs a target squad key" % kind)
		out["expect"] = _read_expect(kind, p[kind], "%s.%s" % [f, kind])
		probes.append(out)


func _read_run_probe(p: Dictionary, kind: String, out: Dictionary, f: String, keys: Dictionary) -> void:
	if kind == "events":
		if typeof(p.get("event")) != TYPE_STRING or (p["event"] as String).is_empty():
			_err(f + ".event", "'events' needs the event type, e.g. \"switch\"")
		out["event"] = String(p.get("event", ""))
		var m: Variant = p.get("match", {})
		if typeof(m) != TYPE_DICTIONARY:
			_err(f + ".match", "must be an object {data field: value}")
			m = {}
		out["match"] = (m as Dictionary).duplicate()
	else:
		out["reason"] = String(p.get("reason", ""))
		if p.has("player") and not _is_whole(p["player"]):
			_err(f + ".player", "must be a player number")
		out["player"] = int(p["player"]) if _is_whole(p.get("player")) else -1


## Expectations: null = report only; for numbers a number (equal after
## quantizing) or {min, max} (thousandths); names: a name or a list of them;
## within: true/false; victims: {distinct|max_per_victim|overkill: number or range}.
func _read_expect(kind: String, v: Variant, f: String) -> Variant:
	if v == null:
		return null
	match kind:
		"activity":
			return _names(v, f, BattleActivity.Squad.keys())
		"hold":
			return _names(v, f, BattleActivity.Hold.keys())
		"fire":
			return _names(v, f, FIRE_CODES)
		"within":
			if typeof(v) != TYPE_BOOL:
				_err(f, "must be true or false (or null)")
			return v == true
		"victims":
			if typeof(v) != TYPE_DICTIONARY:
				_err(f, "must be an object {%s: number or {min, max}}" % ", ".join(VICTIM_KEYS))
				return null
			var out := {}
			for k: String in v:
				if not k in VICTIM_KEYS:
					_err("%s.%s" % [f, k], "unknown field (%s)" % ", ".join(VICTIM_KEYS))
				else:
					out[k] = _range(v[k], "%s.%s" % [f, k])
			return out
		"held":
			var out := {}
			for k: String in (v if typeof(v) == TYPE_DICTIONARY else {}):
				if not k in BattleActivity.Hold.keys():
					_err("%s.%s" % [f, k], "not a hold reason (%s)" % ", ".join(BattleActivity.Hold.keys()))
				else:
					out[k] = _range(v[k], "%s.%s" % [f, k])
			if out.is_empty():
				_err(f, "must be an object {hold reason: number or {min, max}} (or null)")
			return out
	return _range(v, f)


func _names(v: Variant, f: String, allowed: Array) -> Variant:
	var list: Array = v if typeof(v) == TYPE_ARRAY else [v]
	var out := PackedStringArray()
	var up := allowed.map(func(a: Variant) -> String: return String(a).to_upper())
	for n: Variant in list:
		if typeof(n) != TYPE_STRING or not (n as String).to_upper() in up:
			_err(f, "'%s' is not one of %s" % [n, ", ".join(allowed)])
		else:
			out.append((n as String).to_upper())
	return out


## A number -> {min = max = it}; {min, max} -> thousandths; either end optional.
func _range(v: Variant, f: String) -> Variant:
	if _is_num(v):
		return {"min": milli(v), "max": milli(v)}
	if typeof(v) != TYPE_DICTIONARY or v.is_empty():
		_err(f, "must be a number or {min, max}")
		return null
	var out := {}
	for k: String in v:
		if not k in ["min", "max"] or not _is_num(v[k]):
			_err("%s.%s" % [f, k], "only min and max, as numbers")
		else:
			out[k] = milli(v[k])
	return out


func _read_compare(v: Variant) -> void:
	if typeof(v) != TYPE_ARRAY:
		_err("compare", "must be a list")
		return
	var probe_ids := {}
	for p: Dictionary in probes:
		probe_ids[p["id"]] = p
	var names := variant_names()
	for i in (v as Array).size():
		var f := "compare[%d]" % i
		var c: Variant = v[i]
		if typeof(c) != TYPE_DICTIONARY:
			_err(f, "must be an object {metric, lhs, rhs, rel, factor}")
			continue
		var metric: Variant = c.get("metric")
		var parts := String(metric).split(".") if typeof(metric) == TYPE_STRING else PackedStringArray()
		if parts.is_empty() or not probe_ids.has(parts[0]) or parts.size() > 2:
			_err(f + ".metric", "must be a probe id (or <victims probe>.<%s>)" % "|".join(VICTIM_KEYS))
			continue
		var kind: String = probe_ids[parts[0]]["kind"]
		if kind in ["activity", "hold", "fire", "within", "held"]:
			_err(f + ".metric", "'%s' is a %s probe; compare needs a number" % [parts[0], kind])
			continue
		if (kind == "victims") != (parts.size() == 2) or (parts.size() == 2 and not parts[1] in VICTIM_KEYS):
			_err(f + ".metric", "a victims probe needs one of .%s; other kinds take none" % ", .".join(VICTIM_KEYS))
			continue
		var out := {"metric": metric, "probe": parts[0], "sub": parts[1] if parts.size() == 2 else "",
			"rel": c.get("rel", ">="), "factor": milli(c.get("factor", 1)) if _is_num(c.get("factor", 1)) else 1000,
			"pending": c.get("pending", false) == true}
		for k: String in ["lhs", "rhs"]:
			if typeof(c.get(k)) != TYPE_STRING or not c[k] in names:
				_err("%s.%s" % [f, k], "must be a variant name (%s)" % ", ".join(names))
			else:
				out[k] = c[k]
		if not out["rel"] in RELS:
			_err(f + ".rel", "must be one of %s" % " ".join(RELS))
		if not _is_num(c.get("factor", 1)):
			_err(f + ".factor", "must be a number")
		for k: String in c:
			if not k in ["metric", "lhs", "rhs", "rel", "factor", "pending", "doc"]:
				_err("%s.%s" % [f, k], "unknown field")
		compare.append(out)
