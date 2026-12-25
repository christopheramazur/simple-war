class_name MapPreview
extends RefCounted
## An overworld map before a match is played on it, for choosing one (GDD 08
## §8.5): its size, who plays and where each side starts, what every hex shows
## from afar, and how many sites of each kind there are. Made from the map and
## a seed alone, exactly as a match on them begins, so a generated map shows
## the ground that seed gives.
##
## Where the neutral sites stand is left out on purpose: a match hides them
## until they are scouted (GDD 02 §2.9), and a preview that told would take
## that away. A session is never asked: it shows nobody the whole map during
## play.

var width: int = 0
var height: int = 0
## Player IDs, in order.
var players: PackedInt64Array = PackedInt64Array()
## Where commanders stand at the start: [plot, player], in the map's order.
var starts: Array = []
## Hex feature template IDs by index (OverworldRules.feature_ids).
var feature_ids: PackedStringArray = PackedStringArray()
## Per plot, the index of the feature it shows from afar: its road, else its
## ground, -1 for bare ground.
var ground: PackedInt32Array = PackedInt32Array()
## Feature index of each kind of site on the map -> how many there are.
var sites: Dictionary = {}
## Plot of each site a side owns from the start -> its player.
var owned: Dictionary = {}


## The preview of map `id` with `seed_value`, or null when it does not compile.
static func of(templates: TemplateTable, id: String, seed_value: int) -> MapPreview:
	if templates == null or not templates.has(id) or templates.kind_of(id) != "overworld_map":
		return null
	var rules := OverworldRules.compile(templates, id)
	if not rules.is_valid():
		return null
	var out := MapPreview.new()
	out._read(templates, rules, OverworldState.create(1, rules, seed_value))
	return out


## Whether another seed makes another map of `id` (a pass scatters something).
static func depends_on_seed(templates: TemplateTable, id: String) -> bool:
	if templates == null or not templates.has(id):
		return false
	for p: Dictionary in templates.values_of(id).get("passes", []):
		if String(p.get("op", "")) == "scatter":
			return true
	return false


## How many sites the map has.
func site_count() -> int:
	var n := 0
	for f: int in sites:
		n += int(sites[f])
	return n


func _read(templates: TemplateTable, rules: OverworldRules, state: OverworldState) -> void:
	width = rules.width
	height = rules.height
	players = rules.players()
	feature_ids = rules.feature_ids
	for st: Dictionary in rules.starts:
		starts.append([int(st["plot"]), int(st["player"])])
	# Per feature index, how far up it shows: roads over grounds, grounds by
	# their drawing order, -1 for a site.
	var rank := PackedInt32Array()
	for id in feature_ids:
		var v := templates.values_of(id)
		match String(v.get("layer", "site")):
			"ground":
				rank.append(int(v.get("draw_order", 0)))
			"path":
				rank.append(1000000)
			_:
				rank.append(-1)
	ground.resize(width * height)
	ground.fill(-1)
	var table := state.features
	for row in table.count():
		var f: int = table.tmpl[row]
		var p: int = table.plot[row]
		if rank[f] < 0:
			sites[f] = int(sites.get(f, 0)) + 1
			if table.owner[row] > 0:
				owned[p] = table.owner[row]
		elif ground[p] < 0 or rank[f] > rank[ground[p]]:
			ground[p] = f
