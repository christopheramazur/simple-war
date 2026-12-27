class_name OverworldPlotCache
extends RefCounted
## The plot records OverworldVision.observe gives one player, kept between
## observations (sw-jt3w). Building them for every explored plot cost ~200 ms
## on a 256x256 map late in a game, paid at every change of the match. Here a
## plot's record is rebuilt only when it may have changed:
##   - its memory or survey record was written since the player's last
##     observation (`touch`, called by the writers in OverworldVision and
##     OverworldSurvey);
##   - it was in sight at that observation, or is in sight now (its truth and
##     its turn follow the sight).
## Observations get copies of the outer dictionaries, so one already returned
## never changes; the per-plot dictionaries are shared between observations and
## never written after they are made, so readers' is_same checks hit.
## Only the plain single-player view is kept (OverworldVision.observe decides).
## A whole-dictionary swap of the memory or survey record (OverworldState.restore,
## a test's `memory[p] = ...`) or a change in its size rebuilds the player's
## records. Nothing here is saved or hashed: it is a cache of the state.

## player -> {plot: true}: plots written since the player's records were last
## used. Only kept for players with records (`touch` ignores the others).
var _dirty: Dictionary = {}
## player -> {"mem", "far", "sizes", "visible", "plots", "surveyed"}: the
## player's records, as of its last observation.
var _looks: Dictionary = {}


## Notes that plots `cells` of `player`'s memory or survey record changed.
func touch(player: int, cells: PackedInt64Array) -> void:
	if not _looks.has(player):
		return
	var d: Dictionary = _dirty.get(player, {})
	for q in cells:
		d[q] = true
	_dirty[player] = d


## The records of `player` (its memory `mem`, its surveyed ground `far`, and
## the sight `mask` now): [plots, surveyed], both fresh outer dictionaries.
func views(s: OverworldState, player: int, mask: PackedByteArray, mem: Dictionary, far: Dictionary) -> Array:
	var visible := OverworldVision.in_sight_plots(mask)
	var look: Dictionary = _looks.get(player, {})
	var stale: bool = look.is_empty() or not is_same(look["mem"], mem) or not is_same(look["far"], far) \
		or look["sizes"] != [mem.size(), far.size()]
	if stale:
		look = {"mem": mem, "far": far, "sizes": [mem.size(), far.size()], "visible": visible,
			"plots": {}, "surveyed": {}}
		OverworldVision.fill_views(s, mask, mem, far, -1, look["plots"], look["surveyed"])
		_looks[player] = look
	else:
		var touched := {}
		for p: int in _dirty.get(player, {}):
			touched[p] = true
		for p: int in look["visible"]:
			touched[p] = true
		for p: int in visible:
			touched[p] = true
		for p: int in touched:
			OverworldVision.put_view(s, p, mask, mem, far, look["plots"], look["surveyed"])
		look["visible"] = visible
	_dirty.erase(player)
	return [(look["plots"] as Dictionary).duplicate(), (look["surveyed"] as Dictionary).duplicate()]
