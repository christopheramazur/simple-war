class_name OverworldSchema
extends RefCounted
## Field schemas for the overworld: plot features (hex_feature), War Chest
## items, commanders, bands, overworld maps and battleforce presets.
## Merged into DataSchema.KINDS / OBJECTS; the checker stays in DataSchema.
## GDD 02 §2.3-2.9, 03 §3.5.


## Object shapes (`obj:<name>`) for this domain.
const OBJECTS: Dictionary = {
	## A commander trait's utility battle params (UtilityBattle.SQUAD_KEYS).
	"commander_trait_battle": {
		"run": {"type": "bool"},
		"fall_back_pct": {"type": "int", "min": 0, "max": 100},
		"outcome_weight": {"type": "string"},
		"leader_margin": {"type": "string"},
	},
	## A squad a feature's recruit activity offers, and its price in Value
	## (separate from the squad's battle value, R6Q15). Dwelling growth
	## (U1Q35): `growth` squads of it accumulate at the owned feature each
	## turn without a cap (default 1; 0 = none), and the owner may remote-buy
	## as many as they like. `turns` is how many turns of investment it takes
	## to bring a squad into being when none is available (default 2;
	## 0 = no investment).
	"recruit_option": {
		"squad": {"type": "ref:squad", "required": true},
		"cost": {"type": "int", "required": true, "min": 0},
		"growth": {"type": "int", "min": 0},
		"turns": {"type": "int", "min": 0},
	},
	## A commander a feature's hire activity offers (GDD 02 §2.5: Value
	## recruits commanders), and its price in Value. The hired commander
	## arrives on the hex with its own squad and starting army.
	"hire_option": {
		"commander": {"type": "ref:commander", "required": true},
		"cost": {"type": "int", "required": true, "min": 0},
	},
	## Items a feature sells to its owner's remote buy (U1Q24): `count` of
	## the item per purchase, for `cost` Value before the remote markup.
	"item_option": {
		"item": {"type": "ref:item", "required": true},
		"count": {"type": "int", "min": 1},
		"cost": {"type": "int", "required": true, "min": 0},
	},
	## A squad or item a feature produces (R5Q10): one every `turns` turns
	## while selected, for `cost` Value each (0 = free). Names exactly one
	## of `squad` and `item`.
	"production_option": {
		"squad": {"type": "ref:squad"},
		"item": {"type": "ref:item"},
		"count": {"type": "int", "min": 1},
		"turns": {"type": "int", "required": true, "min": 1},
		"cost": {"type": "int", "min": 0},
	},
	## Items an item cache holds, picked up by the first commander through.
	"item_grant": {
		"item": {"type": "ref:item", "required": true},
		"count": {"type": "int", "min": 1},
	},
	## Battleforce caps (R2Q1): most squads, and most total strength (Value
	## scaled by units alive; 0 = no limit).
	"battleforce_cap": {
		"squads": {"type": "int", "min": 1},
		"value": {"type": "int", "min": 0},
	},
	## A commander a player starts a match on this map with.
	"map_start": {
		"player": {"type": "int", "required": true, "min": 1},
		"commander": {"type": "ref:commander", "required": true},
		"col": {"type": "int", "required": true, "min": 0},
		"row": {"type": "int", "required": true, "min": 0},
		## Its name (OverworldNames); else from its template's `names`.
		"called": {"type": "string"},
	},
	## One map-generation pass. fill: every plot. rect: col,row,w,h. place:
	## col,row. line: col,row to to_col,to_row. scatter: `count` plots picked
	## with the map's seed inside the optional rect, skipping plots holding an
	## `avoid` feature and keeping `spacing` hexes between picks. `owner`
	## pre-assigns a controllable feature to a player. `at` (place only) is
	## the layout point of the object in its hex, [x, y] in thousandths of the
	## hex circumradius, inside the hex (a drawing override, GDD 03 §3.5).
	## `called` (place only) names the hex (OverworldNames); on a mirror map
	## the partner hex gets a name of its own.
	"map_pass": {
		"op": {"type": "string", "required": true, "enum": DataSchema.MAP_PASSES},
		"feature": {"type": "ref:hex_feature", "required": true},
		"col": {"type": "int", "min": 0},
		"row": {"type": "int", "min": 0},
		"w": {"type": "int", "min": 1},
		"h": {"type": "int", "min": 1},
		"to_col": {"type": "int", "min": 0},
		"to_row": {"type": "int", "min": 0},
		"count": {"type": "int", "min": 1},
		"spacing": {"type": "int", "min": 0},
		"avoid": {"type": "list:ref:hex_feature"},
		"at": {"type": "list:int"},
		"called": {"type": "string"},
		"owner": {"type": "int", "min": 0},
	},
}

## Field schemas per template kind for this domain.
const KINDS: Dictionary = {
	## An overworld plot feature (GDD 02 §2.9, 03 §3.5). A plot holds any
	## number of features; they are not terrain types. move_cost adds to the
	## map's base cost (a plot never costs less than 1). sight: radius in
	## hexes its controller sees; survey: hexes beyond that at which it makes
	## out landmarks. vantage: hexes of sight added to whoever looks from this
	## hex (hills). landmark: can be made out from survey range (default: a
	## feature that changes what the hex costs to enter). cache_value: Value picked up by the first
	## commander through; the feature is then removed. guard: neutral squads
	## that fight whoever enters. activity_cost: Value paid to perform an
	## activity here. converts_to: what the "convert" activity turns this
	## feature into (owned by the converting player).
	"hex_feature": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string", "look": true},
		"tile": {"type": "string", "look": true},
		## Drawing only (U1Q20-U1Q22, sw-63wt.4; the rules never read them):
		## ground features tile the hex (highest draw_order wins), paths draw
		## strips to sides whose neighbour holds a feature they connect with
		## (itself plus `connects`), sites take HexLayout slots by
		## layout_priority (higher first), then template ID. color: six hex
		## digits.
		"layer": {"type": "string", "enum": DataSchema.HEX_LAYERS},
		"draw_order": {"type": "int"},
		"layout_priority": {"type": "int"},
		"connects": {"type": "list:ref:hex_feature"},
		"color": {"type": "string", "look": true},
		"name": {"type": "string"},
		## The pool that names the hex such a site stands on (OverworldNames).
		"names": {"type": "ref:name_pool"},
		"tags": {"type": "list:string"},
		"move_cost": {"type": "int"},
		"impassable": {"type": "bool"},
		"sight": {"type": "int", "min": 0},
		"survey": {"type": "int", "min": 0},
		"vantage": {"type": "int", "min": 0},
		"landmark": {"type": "bool"},
		"controllable": {"type": "bool"},
		"interaction": {"type": "string", "enum": DataSchema.HEX_INTERACTIONS},
		"activities": {"type": "list:string", "enum": DataSchema.HEX_ACTIVITIES},
		"value_per_turn": {"type": "int", "min": 0},
		"cache_value": {"type": "int", "min": 0},
		## Items the first commander through picks up into its War Chest;
		## the feature is then removed, like a cache.
		"items": {"type": "list:obj:item_grant"},
		"guard": {"type": "list:ref:squad"},
		## Inverted auto-resolve (R3Q17): a commander engaging with no
		## battleforce disperses this guard for this many turns (0 = never,
		## e.g. the final Angels).
		"dispersal_turns": {"type": "int", "min": 0},
		"activity_cost": {"type": "int", "min": 0},
		"converts_to": {"type": "ref:hex_feature"},
		## Squads the recruit activity offers here.
		"recruits": {"type": "list:obj:recruit_option"},
		## Commanders the hire activity offers here.
		"hires": {"type": "list:obj:hire_option"},
		## Squads it can produce for its owner; the owner selects one (the
		## first by default) and may run a supply line from it.
		"produces": {"type": "list:obj:production_option"},
		## Value per lost unit the refit activity restores here.
		"refit_cost": {"type": "int", "min": 0},
		## Owner actions (U1Q24, U1Q35): what its owner may do with it from
		## anywhere during planning (default rally and output for producers,
		## else none). buy takes one of `recruits` or `sells` per purchase,
		## for its cost plus remote_markup percent (default 25, rounded up):
		## as many of a recruit's available squads (its `growth` stock,
		## U1Q35) as the owner likes, and otherwise an investment in future
		## squads at the plain cost. hire takes one of `hires` on the same
		## terms (always buyable; it joins no stock).
		"owner_actions": {"type": "list:string", "enum": DataSchema.HEX_OWNER_ACTIONS},
		"sells": {"type": "list:obj:item_option"},
		"remote_markup": {"type": "int", "min": 0},
		## The battlefield its battles are fought on (else the map's).
		"battlefield": {"type": "ref:scenario"},
		## Answers its offer takes (uncertain features; default accept,
		## decline). Triggers decide what each does.
		"choices": {"type": "list:string"},
		"bundles": {"type": "list:ref:bundle"},
	},
	## Per-unit gear held in War Chests (GDD 02 §2.9, R3Q7, R4Q10). One item
	## equips one unit and fills one of its slots: `weapon` replaces the
	## unit's weapon, `defense` its defense, and an item with neither is a
	## kit. Its `bundles` apply to the carrying unit. `fits` lists unit
	## template IDs, unit tags or squad factions that may carry it (empty =
	## any unit). `value` is its worth in Value.
	"item": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"icon": {"type": "string", "look": true},
		"tags": {"type": "list:string"},
		"value": {"type": "int", "min": 0},
		"weapon": {"type": "ref:weapon"},
		"defense": {"type": "ref:defense"},
		"bundles": {"type": "list:ref:bundle"},
		"fits": {"type": "list:string"},
		## Overworld stats each equipped copy adds to its squad's band's
		## payload (sw-63wt.3): stat -> amount (BAND_STATS).
		"overworld": {"type": "map:int", "keys": DataSchema.BAND_STATS},
	},
	## A commander (GDD 02 §2.3, §2.9): anchors an army and moves on the
	## overworld. movement_points: per turn, in the map's move-cost units.
	## sight: radius in hexes. survey: hexes beyond sight at which it makes
	## out the ground and landmarks (default 0). claim: hexes around its path
	## in which it takes unowned sites and caches (default 0: only those it
	## enters). squad: the commander's own squad in battles.
	"commander": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string", "look": true},
		"name": {"type": "string"},
		## The pool its own name comes from (OverworldNames); without one it
		## goes by `name`, as a story character does.
		"names": {"type": "ref:name_pool"},
		"tags": {"type": "list:string"},
		"movement_points": {"type": "int", "required": true, "min": 1},
		"sight": {"type": "int", "min": 0},
		"survey": {"type": "int", "min": 0},
		"claim": {"type": "int", "min": 0},
		"squad": {"type": "ref:squad"},
		## Squads the commander starts with, besides its own.
		"army": {"type": "list:ref:squad"},
		## Most squads the army holds, besides the commander's own.
		"army_cap": {"type": "int", "min": 0},
		## Its personality (sw-l1su.40, arena 03 §8 item 1): a commander_trait
		## shown on its card, which a controller profile may play by.
		"trait": {"type": "ref:commander_trait"},
	},
	## A commander's personality (sw-l1su.40, arena 03 §8): what the card says
	## (name, text), and `battle`, overrides of the utility battle params
	## (run, fall_back_pct, outcome_weight, leader_margin) for the squads of
	## that commander's army. Only a controller profile whose battle params
	## set `commander_traits` plays by them (an AI option, not a rule), under
	## the profile's own per-squad overrides.
	"commander_trait": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"battle": {"type": "obj:commander_trait_battle"},
	},
	## A band kind (U1Q27): the kinds of commander-less squad groups. The core
	## kinds are band_garrison (holding a hex) and band_caravan (sent
	## somewhere). sight: radius in hexes; survey: hexes beyond it at which it
	## makes out landmarks. movement_points: per turn, in the map's move-cost
	## units. payload_stats: the overworld stats its payload
	## may raise; caps: stat -> most its payload may add (sw-63wt.3).
	"band": {
		"icon": {"type": "string", "look": true},
		"name": {"type": "string"},
		"sight": {"type": "int", "min": 0},
		"survey": {"type": "int", "min": 0},
		"movement_points": {"type": "int", "min": 1},
		"payload_stats": {"type": "list:string", "enum": DataSchema.BAND_STATS},
		"caps": {"type": "map:int", "keys": DataSchema.BAND_STATS},
	},
	## Names to give (OverworldNames): `names`, each as it is, or with every
	## one of `endings` added ("Ash" + "ford"). They change no rule.
	"name_pool": {
		"names": {"type": "list:string", "required": true},
		"endings": {"type": "list:string"},
	},
	## A seeded overworld map template (R3Q13): an empty width x height hex
	## rectangle (odd-r offset rows) that its passes fill with features.
	## `starts` places each player's starting commanders.
	"overworld_map": {
		"name": {"type": "string"},
		"width": {"type": "int", "required": true, "min": 1},
		"height": {"type": "int", "required": true, "min": 1},
		"base_move_cost": {"type": "int", "min": 1},
		"passes": {"type": "list:obj:map_pass", "required": true},
		"starts": {"type": "list:obj:map_start"},
		"battleforce": {"type": "obj:battleforce_cap"},
		## The battlefield engagements are fought on by default: terrain,
		## zones, victory, and two deployment areas the sides are given.
		"battle_scenario": {"type": "ref:scenario"},
		## Optional overrides (U1Q27): band_garrison's sight and
		## band_caravan's movement points on this map (unset = the band's).
		"detachment_sight": {"type": "int", "min": 0},
		"convoy_movement": {"type": "int", "min": 1},
		## Turns a player remembers where it last saw a hostile force
		## (OverworldContacts; default 3, 0 = not at all).
		"contact_turns": {"type": "int", "min": 0},
		## Skirmish win condition (A2Q2): a side wins when every enemy
		## commander is defeated (OverworldVictory).
		"elimination": {"type": "bool"},
		## A two-player mirror map (A2Q3): every pass but fill and every
		## start is repeated at the hex rotated 180 degrees, with players
		## 1 and 2 swapped. Needs an even height (the rotation is then an
		## exact hex symmetry). A scatter's count is per side.
		"mirror": {"type": "bool"},
		## Campaign scripting for this map (TriggerRules).
		"triggers": {"type": "list:ref:trigger"},
	},
	## An archetype preset for battleforce auto-fill (R2Q1): squads with a
	## feature (legend archetype, doctrine or keyword) earlier in `prefer`
	## come first, strongest first within a rank; `avoid` is never picked.
	"battleforce_preset": {
		"name": {"type": "string"},
		"prefer": {"type": "list:string"},
		"avoid": {"type": "list:string"},
	},
}
