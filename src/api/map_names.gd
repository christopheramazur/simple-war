class_name MapNames
extends RefCounted
## What one viewer calls the sides, commanders, places, battles and squads of a
## match, in words (GDD 08 §8.3): never an ID, and a grid reference only where
## no known place is near. It learns from that viewer's observations (`names`,
## told by OverworldVision), so it holds nothing the viewer was not told; and it
## keeps what it learnt, so what became of a commander can be told after it is
## gone. The words are locales/en.csv's (`names.*`).

## A hex further than this from every known place reads as a grid reference.
const NEAR: int = 8
## The eight winds, clockwise from east (the map's y points down).
const WINDS: PackedStringArray = ["e", "se", "s", "sw", "w", "nw", "n", "ne"]
## A battle's name by how many were fought near the same place before it.
const BATTLES: PackedStringArray = ["names.battle", "names.battle.second", "names.battle.third"]

var rules: OverworldRules
var commanders: Dictionary = {}  ## commander ID -> name
var places: Dictionary = {}  ## plot -> name
var battles: Dictionary = {}  ## engagement ID -> name
var _fought: Dictionary = {}  # place -> battles named after it
var _near: Dictionary = {}  # plot -> [the nearest known place's plot, hexes to it]
var _sides: int = 0  # players of the map


func _init(r: OverworldRules) -> void:
	rules = r
	_sides = r.players().size() if r != null else 0


## Takes in what an observation tells. A battle is named when first heard of,
## after the nearest place known then.
func learn(obs: Dictionary) -> void:
	var told: Dictionary = obs.get("names", {})
	commanders.merge(told.get("commanders", {}))
	var before := places.size()
	places.merge(told.get("places", {}))
	if places.size() != before:
		_near = {}
	for b: Dictionary in obs.get("battles", []):
		if not battles.has(int(b["engagement"])):
			battles[int(b["engagement"])] = _battle_near(int(b["plot"]))


# --- commanders, squads, battles --------------------------------------------------

func commander(cid: int) -> String:
	return commanders.get(cid, _tr("names.commander.unknown"))


## What kind of commander: its template's name. One whose template is named
## after it (Jeff) is just a commander.
func rank(t: int, cid: int = -1) -> String:
	if t < 0 or t >= rules.cm_names.size() or commanders.get(cid, "") == rules.cm_names[t]:
		return _tr("names.commander.kind")
	return rules.cm_names[t]


func battle(eid: int) -> String:
	return battles.get(eid, _tr("names.battle.unknown"))


## A kind of squad: its template's name (by index or template ID).
func kind(t: Variant) -> String:
	var i := int(t) if t is int else rules.squad_index(String(t))
	return rules.sq_names[i] if i >= 0 and i < rules.sq_names.size() else _tr("names.squad.unknown")


## "garrison" or "caravan": a band's kind (its record, or an event's `band`).
func band(det: Dictionary) -> String:
	var i := rules.band_index(String(det.get("band", "")))
	return within(rules.bd_names[i]) if i >= 0 else _tr("names.band.unknown")


## A squad as its own side knows it: "2nd Rifle squad", or "Voss's rifle squad"
## for the one a commander leads. `q`: an army's record (OverworldArmies.view).
func squad(q: Dictionary) -> String:
	return squad_called(kind(int(q["tmpl"])), int(q.get("nth", 0)), int(q.get("led_by", -1)))


func squad_called(what: String, nth: int, led_by: int = -1) -> String:
	if commanders.has(led_by):
		return what if what.begins_with(commanders[led_by]) else _tr("names.squad.led").format({"name": commanders[led_by], "kind": within(what)})
	return what if nth <= 0 else _tr("names.squad.nth").format({"nth": ordinal(nth), "kind": what})


# --- places -----------------------------------------------------------------------

## Where plot p is, after a verb: "at Ashford", "north of Ashford", "2 hexes
## north of Ashford", "at (5,2)".
func at(p: int) -> String:
	return _where("names.at", p)


## Plot p as a thing: "Ashford", "the hex north of Ashford".
func place(p: int) -> String:
	return _where("names.place", p)


## Plot p at the head of a card or a panel: "Ashford", "North of Ashford".
func heading(p: int) -> String:
	return sentence(_where("names.heading", p))


func _where(key: String, p: int) -> String:
	if p < 0 or p >= rules.plot_count():
		return _tr("names.nowhere")
	var near := _nearest(p)
	if near[0] < 0:
		return _tr(key + ".hex").format({"hex": grid(p)})
	var how := "" if near[1] == 0 else (".next" if near[1] == 1 else ".near")
	return _tr(key + how).format({"name": places[near[0]], "n": near[1], "way": _tr("names.way." + WINDS[wind(near[0], p)])})


## "(col,row)": for logs, and where nothing near has a name.
func grid(p: int) -> String:
	return "(%d,%d)" % [p % rules.width, p / rules.width]


## Which of WINDS plot `to` lies towards from plot `from`.
func wind(from: int, to: int) -> int:
	var way := _spot(to) - _spot(from)
	return posmod(roundi(way.angle() / (TAU / 8.0)), 8)


func _spot(p: int) -> Vector2:
	var row := p / rules.width
	return Vector2((p % rules.width + 0.5 * (row & 1)) * sqrt(3.0), row * 1.5)


func _nearest(p: int) -> PackedInt64Array:
	if not _near.has(p):
		var best := PackedInt64Array([-1, NEAR + 1])
		for q: int in places:
			var d := Hex.plot_distance(p, q, rules.width)
			if d < best[1] or d == best[1] and q < best[0]:
				best = PackedInt64Array([q, d])
		_near[p] = best
	return _near[p]


func _battle_near(p: int) -> String:
	var near := _nearest(p)
	if near[0] < 0:
		return _tr("names.battle.hex").format({"hex": grid(p)})
	var name: String = places[near[0]]
	var n: int = _fought.get(name, 0)
	_fought[name] = n + 1
	return _tr(BATTLES[n] if n < BATTLES.size() else "names.battle.nth").format({"name": name, "nth": ordinal(n + 1)})


# --- sides ------------------------------------------------------------------------

## A side within a sentence told to `viewer`: "you", "the enemy" (the only
## other side), "enemy P3", "guards"; "P2" when told to no one player.
func side(p: int, viewer: int) -> String:
	return side_of(p, viewer, _sides)


## The same, owning something: "your", "the enemy's".
func whose(p: int, viewer: int) -> String:
	return whose_of(p, viewer, _sides)


## A side as a label or at the head of a line: "You", "The enemy", "Enemy P3".
func label(p: int, viewer: int) -> String:
	return sentence(side(p, viewer))


## side() where there is no map to ask, of a match with `sides` players.
static func side_of(p: int, viewer: int, sides: int) -> String:
	if p == Perspective.NEUTRAL:
		return _tr("names.side.guards")
	if p <= 0:
		return _tr("names.side.nobody")
	if viewer == Perspective.NO_PLAYER:
		return _tr("names.side.player").format({"n": p})
	if p == viewer:
		return _tr("names.side.you")
	return _tr("names.side.enemy" if sides == 2 else "names.side.enemy_of").format({"n": p})


## A side as a tag behind a name: "enemy", "enemy P3", "guards"; "P2" when told
## to no one player.
static func tag_of(p: int, viewer: int, sides: int) -> String:
	if p == Perspective.NEUTRAL:
		return _tr("names.side.guards.tag")
	if p != viewer and viewer != Perspective.NO_PLAYER and p > 0 and sides == 2:
		return _tr("names.side.enemy.tag")
	return side_of(p, viewer, sides)


## How many sides a battle has, by its observation.
static func sides_in(obs: Dictionary) -> int:
	return (obs.get("scores", {}) as Dictionary).size()


static func whose_of(p: int, viewer: int, sides: int) -> String:
	return _tr("names.whose.you") if p == viewer and p > 0 else _tr("names.whose").format({"name": side_of(p, viewer, sides)})


# --- words ------------------------------------------------------------------------

## A name as it stands within a sentence: "Rifle squad" -> "rifle squad";
## "CR0 patrol" stays.
static func within(name: String) -> String:
	return name if name.length() > 1 and name[1] != name[1].to_lower() or name.is_empty() else name[0].to_lower() + name.substr(1)


## With its English article: "a rifle squad", "an outrider"; "civilians" (a
## plural) takes none.
static func a(name: String) -> String:
	var n := within(name)
	if n.ends_with("s") and not n.ends_with("ss"):
		return n
	return _tr("names.an" if n.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "names.a").format({"name": n})


## The plural of a name's last word: "Rifle squad" -> "Rifle squads", "Sentry" ->
## "Sentries", "Box" -> "Boxes"; a name that is plural already ("Civilians") stays.
static func plural(name: String) -> String:
	var cut := name.rfind(" ") + 1
	var last := name.substr(cut)
	var l := last.to_lower()
	if l.is_empty() or (l.ends_with("s") and not l.ends_with("ss")):
		return name
	if l.ends_with("y") and l.length() > 1 and not "aeiou".contains(l[l.length() - 2]):
		return name.left(cut) + last.left(-1) + "ies"
	if l.ends_with("ss") or l.ends_with("sh") or l.ends_with("ch") or l.ends_with("x") or l.ends_with("z"):
		return name + "es"
	return name + "s"


static func sentence(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)


## "1st", "2nd", "3rd", "4th" (English ordinals; another language's file may
## give all four forms alike).
static func ordinal(n: int) -> String:
	var form := "other"
	if n % 100 < 11 or n % 100 > 13:
		form = {1: "one", 2: "two", 3: "few"}.get(n % 10, "other")
	return _tr("names.nth." + form).format({"n": n})


static func _tr(key: String) -> String:
	return Words.say(key)
