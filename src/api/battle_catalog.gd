class_name BattleCatalog
extends RefCounted
## What a battle can be set up from, read off a package's templates
## (sw-4upn.7): the creature roster and what each can learn, the formats,
## the AI handler profiles and the saved team sheets. One catalog serves
## every reader: the main menu's skirmish setup, the arena setup screen,
## the match itself and the data editor. The game reads the arena package's
## (arena(), its loader shared with the workshop); the editor makes one over
## the package it edits (BattleCatalog.new(loader)).
##
## It only reads: templates are data, changed in the editor or in files.

## The package the game's catalog reads (arena()).
const PACKAGE := "arena"
## The arena package's default AI handler (a controller_profile template
## whose battle process is "arena_handler").
const DEFAULT_PROFILE := "arena_handler"
## A battle-only skirmish side's lineup drawn at random (skirmish_lineup).
const RANDOM_TEAM := "random"
## format id -> the arena scenario template that plays it.
const SCENARIO_OF: Dictionary = {
	"format_1v1": "arena_format_1v1",
	"format_2v2": "arena_format_2v2",
	"format_3v3": "arena_format_3v3",
}

static var _arena: BattleCatalog

## The loader this catalog reads.
var loader: PackageLoader


func _init(from: PackageLoader) -> void:
	loader = from


## The game's catalog: the arena package's (its loader shared with the workshop).
static func arena() -> BattleCatalog:
	var l := WorkshopRun.loader_for(PACKAGE)
	if _arena == null or _arena.loader != l:
		_arena = BattleCatalog.new(l)
	return _arena


## Creature template IDs a lineup can draw from, in file order.
func roster() -> PackedStringArray:
	var out := PackedStringArray()
	var t := loader.templates
	for id in t.ids():
		if t.kind_of(id) == "creature" and not t.is_abstract(id) and t.values_of(id).has("unit"):
			out.append(id)
	return out


## Every ability creature template `id` can bring into a battle (sw-l1su.99):
## its own `abilities` (the default loadout), then its `learnable` list.
func learnable(id: String) -> PackedStringArray:
	var t := loader.templates
	if not t.has(id):
		return PackedStringArray()
	var v := t.values_of(id)
	var out := PackedStringArray(v.get("abilities", []))
	for a: String in v.get("learnable", []):
		if not out.has(a):
			out.append(a)
	return out


## Creature template `id`'s default loadout: its own `abilities`, in order.
func default_loadout(id: String) -> PackedStringArray:
	var t := loader.templates
	return PackedStringArray(t.values_of(id).get("abilities", [])) if t.has(id) else PackedStringArray()


## Why loadout `ids` is not one creature template `id` can bring ("" when it
## is, sw-l1su.99): at most DataSchema.LOADOUT_MAX abilities, each one it
## can learn (learnable()), each once. The arena match and the editor's team
## sheet check loadouts with this.
func loadout_error(id: String, ids: PackedStringArray) -> String:
	if ids.size() > DataSchema.LOADOUT_MAX:
		return "a creature brings at most %d abilities" % DataSchema.LOADOUT_MAX
	var known := learnable(id)
	var seen := PackedStringArray()
	for a in ids:
		if not known.has(a):
			return "%s cannot learn '%s'" % [id, a]
		if seen.has(a):
			return "'%s' is in the loadout twice" % a
		seen.append(a)
	return ""


## The formats a match can be played in: [{"id", "name", "active", "brought"}].
func formats() -> Array:
	var out := []
	var t := loader.templates
	for id: String in SCENARIO_OF:
		if t.has(id) and t.has(SCENARIO_OF[id]):
			var v := t.values_of(id)
			out.append({"id": id, "name": String(v.get("name", id)), "active": int(v["active"]), "brought": int(v["brought"])})
	return out


## How many creatures format `fmt` brings (6 for an unknown one).
func brought(fmt: String) -> int:
	var t := loader.templates
	return int(t.values_of(fmt).get("brought", 6)) if t.has(fmt) else 6


## The AI handler profiles (controller_profile templates whose battle process
## is "arena_handler"), in file order.
func handler_profiles() -> PackedStringArray:
	var out := PackedStringArray()
	var t := loader.templates
	for id in t.ids():
		if t.kind_of(id) == "controller_profile" and String((t.values_of(id).get("battle", {}) as Dictionary).get("process", "")) == "arena_handler":
			out.append(id)
	return out


## Controller profile `id`'s values with its "id" ({"id": id} for an unknown one).
func profile_values(id: String) -> Dictionary:
	var t := loader.templates
	var out: Dictionary = t.values_of(id).duplicate(true) if t.has(id) and t.kind_of(id) == "controller_profile" else {}
	out["id"] = id
	return out


## Profile `id`'s handler params over the defaults (ArenaHandler.defaults());
## the defaults for an unknown profile (ArenaHandler.tuning_from).
func profile_tuning(id: String) -> Dictionary:
	return ArenaHandler.tuning_from((profile_values(id).get("battle", {}) as Dictionary).get("params", {}))


## The saved teams (team_sheet templates, sw-l1su.95.3), in file order:
## [{"id", "name", "text", "team" (creature IDs), "format" ("" any),
## "handler" ("" none), "loadouts" ([PackedStringArray] of ability IDs, one
## per roster place, [] = that creature's default; sw-4upn.12)}]. Creatures
## not in the roster are left out, with their loadout entries.
func team_sheets() -> Array:
	var out := []
	var t := loader.templates
	var known := roster()
	for id in t.ids():
		if t.kind_of(id) != "team_sheet":
			continue
		var v := t.values_of(id)
		var team := PackedStringArray()
		var loadouts: Array[PackedStringArray] = []
		var raw: Array = v.get("loadouts", [])
		for i: int in range((v.get("team", []) as Array).size()):
			var c := String((v.get("team", []) as Array)[i])
			if not known.has(c):
				continue
			team.append(c)
			var lo: Array = (raw[i] as Dictionary).get("abilities", []) if i < raw.size() and raw[i] is Dictionary else []
			loadouts.append(PackedStringArray(lo.map(str)))
		out.append({"id": id, "name": String(v.get("name", id)), "text": String(v.get("text", "")), "team": team,
			"format": String(v.get("format", "")), "handler": String(v.get("handler", "")), "loadouts": loadouts})
	return out


## The lineup a battle-only skirmish side starts with (sw-l1su.95.3):
## `choice` is a team_sheet ID (its creatures, cut to the format's `brought`),
## RANDOM_TEAM (drawn by `profile` from the roster, seeded) or anything else
## for none ([]: the player recruits in the arena screen).
func skirmish_lineup(choice: String, fmt: String, profile: String, seed_number: int) -> PackedStringArray:
	var n := brought(fmt)
	if choice == RANDOM_TEAM:
		return profile_lineup(profile, roster(), n, seed_number)
	for s: Dictionary in team_sheets():
		if s["id"] == choice:
			return (s["team"] as PackedStringArray).slice(0, n)
	return PackedStringArray()


## A skirmish side's team-sheet loadouts (sw-4upn.12): the sheet `choice`
## names, trimmed to the format's `brought`, aligned with what
## skirmish_lineup() returns for the same choice (one ability list per
## creature, [] = that creature's default). Empty when `choice` is not a
## team sheet (random and blank sides draw creatures, so have no loadouts).
func skirmish_loadouts(choice: String, fmt: String) -> Array[PackedStringArray]:
	var n := brought(fmt)
	for s: Dictionary in team_sheets():
		if s["id"] == choice:
			var out: Array[PackedStringArray] = []
			var lo: Array = s["loadouts"]
			for i in range(mini(n, lo.size())):
				out.append(lo[i])
			return out
	return []


## The default AI's lineup: `size` creatures drawn from `pool` by
## `seed_value` (deterministic), each species at most twice while the pool
## allows it (profile_lineup of DEFAULT_PROFILE).
func ai_team(pool: PackedStringArray, size: int, seed_value: int) -> PackedStringArray:
	return profile_lineup(DEFAULT_PROFILE, pool, size, seed_value)


## Profile `profile`'s lineup: `size` creatures drawn from `pool` by
## `seed_value` (deterministic), each species at most its repeat_max times
## while the pool allows it.
func profile_lineup(profile: String, pool: PackedStringArray, size: int, seed_value: int) -> PackedStringArray:
	var repeat := maxi(int(profile_tuning(profile)["repeat_max"]), 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["arena_ai_team", seed_value])
	var out := PackedStringArray()
	var used := {}
	var guard := 0
	while out.size() < size and not pool.is_empty() and guard < 200:
		guard += 1
		var id := pool[rng.randi_range(0, pool.size() - 1)]
		if int(used.get(id, 0)) >= repeat and guard < 100:
			continue
		used[id] = int(used.get(id, 0)) + 1
		out.append(id)
	return out
