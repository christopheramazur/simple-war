class_name PerspectivePicker
extends OptionButton
## Whose view a replay shows (GDD 04 §4.4, GDD 08; sw-45su.8): each player by
## name, all players, omniscient. One control for every replay (the war room,
## the Creature Arena). It only asks: the host changes the view (`picked`) and
## tells the picker what it shows (`show_view`).

signal picked(view: Perspective)

## The word table's part of a key for each kind of view.
const WORDS: Dictionary = {
	Perspective.Kind.PLAYER: "player",
	Perspective.Kind.ALL_PLAYERS: "all",
	Perspective.Kind.OMNISCIENT: "omniscient",
}

var views: Array[Perspective] = []


func _init() -> void:
	name = "PerspectivePicker"
	tooltip_text = Words.say("view.tip")
	fit_to_longest_item = true  # a name is never cut, whichever view is shown
	item_selected.connect(func(i: int) -> void: picked.emit(views[i]))


## The perspectives of a match between `players`: each player's, then all
## players, then omniscient.
static func offered(players: Variant) -> Array[Perspective]:
	var out: Array[Perspective] = []
	for p: int in players:
		out.append(Perspective.of_player(p))
	out.append(Perspective.all_players())
	out.append(Perspective.omniscient())
	return out


## Lists `offer`; `names` (player ID -> name, may be {}) name the players.
func offer(offer_views: Array[Perspective], names: Dictionary = {}) -> void:
	clear()
	views = offer_views
	for i in views.size():
		add_item(text_of(views[i], names))
		set_item_tooltip(i, Words.say("view.%s.tip" % WORDS[views[i].kind]) if WORDS.has(views[i].kind) else "")


## Marks `view` as the one shown (no signal).
func show_view(view: Perspective) -> void:
	for i in views.size():
		if views[i].equals(view):
			select(i)


## The view after `view` in the list, round to the first.
func after(view: Perspective) -> Perspective:
	for i in views.size():
		if views[i].equals(view):
			return views[(i + 1) % views.size()]
	return views[0]


static func text_of(view: Perspective, names: Dictionary = {}) -> String:
	if not WORDS.has(view.kind):
		return Words.say("view.nobody")
	var n := String(names.get(view.player, "")) if view.kind == Perspective.Kind.PLAYER else ""
	return Words.say("view.%s%s" % [WORDS[view.kind], "" if n.is_empty() else ".named"], {"n": view.player, "name": n})


## How a line of text says whose view it is: "Watching ...".
static func phrase(view: Perspective) -> String:
	return Words.say("view.%s.phrase" % WORDS.get(view.kind, "nobody"), {"n": view.player})
