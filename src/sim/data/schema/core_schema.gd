class_name CoreSchema
extends RefCounted
## Field schemas for the core battle stack: units, squads, weapons,
## abilities, effects, rulesets, battle maps and scenarios, plus the
## story kinds (triggers, dialogue, terms) and the controller profiles.
## Merged into DataSchema.KINDS / OBJECTS; the checker stays in DataSchema.
## GDD 03 §3.2-3.5.


## Object shapes (`obj:<name>`) for this domain.
const OBJECTS: Dictionary = {
	"absorb": {
		"flat": {"type": "fixed", "min": 0},
		"pct": {"type": "int", "min": 0, "max": 100},
	},
	## E2Q9: counts an event, fires the bundle's "accumulator" effects at the
	## threshold and returns to start; resets early on reset_on or idle time.
	"accumulator": {
		"event": {"type": "string", "required": true, "enum": DataSchema.ACC_EVENTS},
		"threshold": {"type": "fixed", "required": true, "min": 0},
		"step": {"type": "fixed", "min": 0},
		"start": {"type": "fixed", "min": 0},
		"reset_on": {"type": "string", "enum": DataSchema.HOOK_EVENTS},
		"reset_after_s": {"type": "fixed", "min": 0},
	},
	"activation": {
		"timing": {"type": "string", "enum": ["order", "reaction"]},
		"costs": {"type": "map:fixed", "keys": DataSchema.DYN_POOLS, "min": 0},
		"upkeep_per_s": {"type": "map:fixed", "keys": DataSchema.DYN_POOLS, "min": 0},
		"auto_off_band": {"type": "string", "enum": DataSchema.BANDS},
		"cooldown_s": {"type": "fixed", "min": 0},
		"charges": {"type": "int", "min": 0},
		"ready_s": {"type": "fixed", "min": 0},
		"readying_prowess_per_s": {"type": "fixed", "min": 0},
		## The pool readying sinks (sw-l1su.3, 02 G-5); default prowess. The
		## amount is readying_prowess_per_s whichever pool it names.
		"readying_pool": {"type": "string", "enum": DataSchema.DYN_POOLS},
		"lose_on": {"type": "list:string", "enum": DataSchema.LOSE_EVENTS},
		"range": {"type": "fixed", "min": 0},
		"targeting": {"type": "string", "enum": ["none", "self", "squad", "point"]},
		## Point targeting: a burst. At the point, the bundle is applied to
		## every active squad whose centre is within radius; affects picks
		## which side (relative to the user), default all.
		"radius": {"type": "fixed", "min": 0},
		"affects": {"type": "string", "enum": ["all", "allies", "enemies"]},
		## The burst's shape (arena 02 §2.3, sw-l1su.50; ArenaShapes): circle
		## (default: within radius of the aim), line (from the user towards the
		## aim, `length` long and `width` wide), cone (within radius of the
		## user, inside the arc whose cos^2 in thousandths is arc_cos2: 500 is
		## 90 degrees, 750 60, 883 40) or ring (around the aim, beyond `inner`,
		## within radius).
		"shape": {"type": "string", "enum": ["circle", "line", "cone", "ring"]},
		"length": {"type": "fixed", "min": 0},
		"width": {"type": "fixed", "min": 0},
		"arc_cos2": {"type": "int", "min": 0, "max": 1000},
		"inner": {"type": "fixed", "min": 0},
		"toggle": {"type": "bool"},
		## sw-l1su.28 (arena 05 R5.5, R5.7): the user must hold a bundle tagged
		## requires_tag (Burrow Strike needs "burrowed"); consumes_tag ends
		## those bundles when it is used (the strike surfaces). reveals: a
		## burst also reaches squads under a hide lock (Tremor); others pass
		## them by.
		"requires_tag": {"type": "string"},
		"consumes_tag": {"type": "bool"},
		"reveals": {"type": "bool"},
	},
	## Melee space (sw-l1su.20, arena 05 §2.8): two squads are in contact
	## within reach_m plus half of both bodies; a squad stepping away from
	## the foe it touched in the last lock_release_ticks moves at
	## lock_speed_pct; a push is cut by bodies.push_resist_pct.
	## Conditional orders (sw-l1su.83): how many triggers an order may carry
	## by training grade 1-5, and the ticks a trigger must hold before it is
	## noticed by Instinct grade 1-5.
	## Altitude (sw-l1su.85): the Stamina a second staying aloft costs. Who may
	## is its movement profile's can_fly (a hop needs none).
	"altitude": {
		"stamina_per_s": {"type": "fixed", "min": 0},
	},
	"condition": {
		"pool": {"type": "string", "enum": DataSchema.DYN_POOLS},
		"band_at_least": {"type": "string", "enum": DataSchema.BANDS},
		"band_at_most": {"type": "string", "enum": DataSchema.BANDS},
		"moving": {"type": "bool"},
		"firing": {"type": "bool"},
		"hp_below_pct": {"type": "int", "min": 0, "max": 100},
		"has_keyword": {"type": "string"},
		## Holds while the squad lacks the keyword (a hazard that spares
		## gliders, sw-l1su.29).
		"lacks_keyword": {"type": "string"},
		## On a hook (hit, damaged...): holds only for a hit of this kind,
		## "contact" (a strike with contact true) or "ranged" (any other;
		## sw-l1su.20).
		"has_tag": {"type": "string", "enum": ["contact", "ranged"]},
		## Holds while the squad is aloft (true) or on the ground (false;
		## sw-l1su.85): a hazard with aloft false spares fliers.
		"aloft": {"type": "bool"},
		## Feature IDs; holds while the squad's centroid stands on one of them.
		"on_feature": {"type": "list:string"},
	},
	## Ability activation (E2Q10, E3Q6, E3Q7). Costs are paid on use. A
	## toggle pays its upkeep while on and switches off when a pool it sinks
	## falls to auto_off_band (default Broken, R8Q2); a toggle that sinks
	## nothing starts on (R7Q4). Reactions are queued in the reaction window
	## and fire on contact with the trigger. ready_s > 0 readies first (Prowess
	## Vacuum per second while readying); the bundle, the readied state,
	## applies when readying ends. lose_on events cancel readying and end the
	## readied state.
	## How an ability's hit travels (sw-l1su.81, arena 11 1a): with a speed
	## it flies as a shot record (ProjectileSystem) and its bundle applies on
	## impact, so a foe can read and sidestep it; arc and spread_mrad as for
	## weapon modes; weight decides which of two shots that meet survives
	## (sw-l1su.80; default 50). No delivery, or speed 0: instant, as before.
	"delivery": {
		"speed_mps": {"type": "fixed", "min": 0},
		"arc": {"type": "string", "enum": ["direct", "lobbed"]},
		"spread_mrad": {"type": "fixed", "min": 0},
		"weight": {"type": "int", "min": 1},
		"meets": {"type": "bool"},
	},
	## Durations (E2Q7, E3Q9, E3Q10). Hexes and banks belong to the overworld
	## and campaigns; inside a battle they last the whole battle.
	"duration": {
		"seconds": {"type": "fixed", "min": 0},
		"turns": {"type": "int", "min": 1},
		"hexes": {"type": "int", "min": 1},
		"bank": {"type": "string"},
		## Ends when the holder leaves the field (it is recalled), however long
		## is left (arena 01 §2.10 rule 5, G9). Alone it lasts until then.
		"until_left_field": {"type": "bool"},
	},
	"effect": {
		"op": {"type": "string", "required": true, "enum": DataSchema.EFFECT_OPS},
		"when": {"type": "string", "enum": DataSchema.EFFECT_WHEN},
		"stat": {"type": "string"},
		"mod": {"type": "string", "enum": DataSchema.MOD_KINDS},
		"amount": {"type": "fixed"},
		"damage_type": {"type": "string", "enum": DataSchema.DYN_DAMAGE_TYPES},
		## strike (sw-l1su.16): the move's power, element (a damage_type tag) and accuracy in permille.
		"power": {"type": "int", "min": 0},
		"element": {"type": "string", "enum": DataSchema.DYN_DAMAGE_TYPES},
		"accuracy_pm": {"type": "int", "min": 0, "max": 1000},
		## place_terrain (sw-l1su.25, arena 05 R2.2-R2.6): a size x size square of
		## `feature` at the aimed point of a point ability; crush_in damage to
		## units in it, crush_ring to units in the ring around it (damage_type);
		## lifetime_turns 0 = until broken.
		"feature": {"type": "ref:feature"},
		"size": {"type": "int", "min": 1, "max": 8},
		"lifetime_turns": {"type": "int", "min": 0},
		"crush_in": {"type": "int", "min": 0},
		"crush_ring": {"type": "int", "min": 0},
		## shape "line" (sw-l1su.26, Stone Barrier, arena 05 R3.1): a straight
		## wall `length` cells long across the aim, centred on it.
		"shape": {"type": "string", "enum": ["square", "line"]},
		"length": {"type": "int", "min": 0, "max": 16},
		## trail (sw-l1su.28, arena 05 R5.3 tunnels): a held bundle's
		## place_terrain lays one cell of `feature` under its holder (when
		## apply or every), on a cell with no runtime record; no crush, no push.
		"trail": {"type": "bool"},
		## ward (sw-l1su.80, arena 11 1c): while held, an arc (arc_deg about
		## the holder's facing; 360 or 0 a ring) of radius_m around the holder
		## stops foes' shots that cross it (mode block) or sends them back
		## (reflect). It absorbs `hp` weight, then breaks; a shot tagged in
		## breaks_on (lobbed, area, or an element) breaks it at once and goes
		## on. The holder's own shots leave it freely.
		"mode": {"type": "string", "enum": ["block", "reflect"]},
		"radius_m": {"type": "fixed", "min": 0},
		"arc_deg": {"type": "int", "min": 0, "max": 360},
		"hp": {"type": "int", "min": 1},
		"breaks_on": {"type": "list:string"},
		## pierce (sw-l1su.80, 1e): while held, a shot lighter than `weight`
		## that hits the holder is shrugged off: a weapon shot deals cut_pct
		## percent less, a delivered ability does nothing.
		"weight": {"type": "int", "min": 1},
		"cut_pct": {"type": "int", "min": 0, "max": 100},
		## push (sw-l1su.20): how far, metres, before size resist.
		"distance_m": {"type": "fixed", "min": 0},
		## strike (sw-l1su.20): a contact blow (has_tag "contact" hooks).
		"contact": {"type": "bool"},
		## altitude (sw-l1su.85): the band (0 ground, 1 low, 2 high air)
		## and for how many seconds (0: until changed; a hop when > 0).
		"level": {"type": "int", "min": 0, "max": 2},
		"for_s": {"type": "fixed", "unit": "s", "min": 0},
		"pool": {"type": "string", "enum": DataSchema.DYN_POOLS},
		"bundle": {"type": "ref:bundle"},
		"order": {"type": "string", "enum": DataSchema.ORDERS},
		"target": {"type": "obj:selector"},
		"per": {"type": "obj:per"},
		"condition": {"type": "obj:condition"},
		"every_s": {"type": "fixed", "min": 0},
		"cooldown_s": {"type": "fixed", "min": 0},
		"restores": {"type": "bool"},
		"tags": {"type": "list:string"},
		## damage: always lands, skipping evasion and block (status damage,
		## arena 04 R2.6.3, sw-l1su.21).
		"unavoidable": {"type": "bool"},
		## lock (sw-l1su.22): what the holder cannot do.
		"what": {"type": "string", "enum": DataSchema.LOCKS},
		## shield (sw-l1su.27): each raise in a row within `repeat_turns` of the
		## last gives repeat_pct percent of the one before.
		"repeat_pct": {"type": "int", "min": 0, "max": 100},
		"repeat_turns": {"type": "int", "min": 0},
		## set_weather (sw-l1su.23): a weather template, and how many turns it
		## lasts (default its own).
		"weather": {"type": "ref:weather"},
		"turns": {"type": "int", "min": 1},
	},
	"end_hooks": {
		"loser": {"type": "string", "enum": ["scatter"]},
	},
	"fire": {
		"policy": {"type": "string", "enum": DataSchema.FIRE_POLICIES},
		## How a shot hits (sw-l1su.65, arena 07): "accumulator" (the
		## default: an accuracy accumulator, the hit lands at once) or
		## "projectile" (a simulated projectile with a spread pattern).
		"resolution": {"type": "string", "enum": DataSchema.FIRE_RESOLUTIONS},
		## Shots in flight of different sides meet (sw-l1su.80): the
		## lighter is destroyed, the heavier loses its weight; lobbed shots
		## never meet direct ones. Off by default (core).
		"shots_meet": {"type": "bool"},
		## Which of the bodies on its path a shot hits: the first it enters
		## ("entry", the default), or the first whose centre it passes
		## ("centre", the order before sw-ln92.14, only to compare with).
		"hit_order": {"type": "string", "enum": DataSchema.HIT_ORDERS},
		## Reading an incoming shot and stepping out of its line (sw-l1su.81).
		"sidestep": {"type": "obj:sidestep"},
		## Projectiles: accuracy is the chance to hit a standing body this
		## big (m) at the weapon's full range (default 2.6, medium).
		"reference_body_m": {"type": "fixed", "min": 0},
		## How far a shooter misjudges the flight time it leads, percent by
		## Instinct grade 1-5 (sw-l1su.62; absent: exact).
		"lead_error_pct": {"type": "list:int"},
		## Defaults of the squad fire stats below (58 and 90).
		"discipline_pct": {"type": "int", "min": 0, "max": 100},
		"coordination_pct": {"type": "int", "min": 0, "max": 100},
		## Round MF1 switches (GDD 02 §2.16, Mf1Switches; defaults: the
		## fixed spread pattern, foes only, no holding for friends).
		"aim_model": {"type": "string", "enum": ["pattern", "persistent", "offsets"]},
		"friendly_fire": {"type": "bool"},
		## How wide a shot is under friendly fire (m), unless its weapon says.
		"round_m": {"type": "fixed", "unit": "m", "min": 0},
		"lane_discipline": {"type": "bool"},
		"aim": {"type": "obj:aim_rules"},
		"offsets": {"type": "obj:aim_offsets"},
		"lanes": {"type": "obj:lane_rules"},
		"squad_lanes": {"type": "bool"},
		"arrange": {"type": "obj:squad_lane_rules"},
	},
	## Lane discipline (GDD 02 §2.16, LaneRules); fire.lane_discipline needs all
	## of them. A list is the value with the pool empty, at Neutral and full.
	"lane_rules": {
		## How much of its weapon's own error a unit leaves room for (Prowess).
		"care_pct": {"type": "list:int"},
		## How far ahead it looks for friends walking into its lane (Instinct),
		## and how far behind its target it looks (both). 0: not at all.
		"ahead_s": {"type": "list:fixed"},
		"past_m": {"type": "list:fixed"},
		## Blocked: the time until it does something about it, and until it fires
		## all the same (both).
		"act_s": {"type": "list:fixed"},
		"through_s": {"type": "list:fixed"},
		"moving_act_pct": {"type": "int", "min": 1},
		"recheck_s": {"type": "fixed", "unit": "s", "min": 0},
		## How long it waits after it found no way out before it looks for one again.
		"search_s": {"type": "fixed", "unit": "s", "min": 0},
		## How many of the nearest other targets it considers.
		"targets": {"type": "int", "min": 0},
		## Friends out of sight: how often it looks, how long it remembers them
		## and how near it senses them (both).
		"look_s": {"type": "fixed", "unit": "s", "min": 0},
		"recall_s": {"type": "list:fixed"},
		"sense_m": {"type": "list:fixed"},
		## How far one side-step goes.
		"step_m": {"type": "fixed", "unit": "m", "min": 0},
	},
	## Lanes inside a squad (GDD 02 §2.16, SquadLaneRules); fire.squad_lanes needs
	## all of them.
	"squad_lane_rules": {
		## How often a squad looks at its arrangement, and how long it keeps one.
		"every_s": {"type": "fixed", "unit": "s", "min": 0},
		"settle_s": {"type": "fixed", "unit": "s", "min": 0},
		## How long a unit that found no clear spot waits before it looks again.
		"retry_s": {"type": "fixed", "unit": "s", "min": 0},
		## What a clear lane is worth in metres of walking, and how much of that
		## on the way.
		"lane_m": {"type": "fixed", "unit": "m", "min": 0},
		"moving_pct": {"type": "int", "min": 0},
		## What a trade of places costs beyond the walking.
		"swap_m": {"type": "fixed", "unit": "m", "min": 0},
		## Nothing changes with less than this left to the destination.
		"freeze_m": {"type": "fixed", "unit": "m", "min": 0},
		## Ground left beside a squad-mate in a lane.
		"spare_m": {"type": "fixed", "unit": "m", "min": 0},
		## How far beyond its reach a foe already counts.
		"ahead_m": {"type": "fixed", "unit": "m", "min": 0},
		## The ranks it may stand in, and the rings round its place on which a
		## unit looks for a clear lane.
		"ranks": {"type": "list:int"},
		"rings_m": {"type": "list:fixed"},
	},
	## Persistent aim (GDD 02 §2.16 Aiming, AimRules); the persistent aim model
	## needs all of them, nothing else reads them. A list is the value with the
	## pool empty, at Neutral and full.
	"aim_rules": {
		"on_new_target": {"type": "string", "enum": ["reset", "carry"]},
		"corrections_per_s": {"type": "fixed", "min": 0},
		## Of the corrections, how many head toward true (Instinct); how much
		## of the way one covers and, in percent of the mode's own spread, how
		## wide it ends (Prowess).
		"truth_pct": {"type": "list:int"},
		"close_pct": {"type": "list:int"},
		"settled_pct": {"type": "list:int"},
		## How far off a unit takes its target to be (Instinct and Prowess): its
		## place, its heading (percent of the lead) and, lobbed, its distance.
		"misread_mrad": {"type": "list:fixed"},
		"misread_lead_pct": {"type": "list:int"},
		"misread_range_pct": {"type": "list:int"},
		## Time to follow a change of course (Instinct), to see that a target is
		## down (both), and the error a new target begins with (Instinct).
		"react_s": {"type": "list:fixed"},
		"recognise_s": {"type": "list:fixed"},
		"acquire_mrad": {"type": "list:fixed"},
		## Recoil by Stamina.
		"fatigue_pct": {"type": "list:int"},
		## How far off it may think it is and still begin to fire, percent of
		## the target's half width; how long it waits for that (Prowess); and
		## the share of it at which one that is firing lets go.
		"steady_pct": {"type": "list:int"},
		"patience_s": {"type": "list:fixed"},
		"let_go_pct": {"type": "int", "min": 100},
		## How far back a target's usual course looks, and the flight time at
		## which a shot is led half by it (what zigzags).
		"course_s": {"type": "fixed", "unit": "s", "min": 0},
		"course_trust_s": {"type": "fixed", "unit": "s", "min": 0},
		## A change of movement smaller than this is not a new course.
		"course_step_mps": {"type": "fixed", "min": 0},
		## How often a unit with nothing to hit looks for a target.
		"look_every_s": {"type": "fixed", "unit": "s", "min": 0},
		"walk_mrad_per_m": {"type": "fixed", "min": 0},
		"turn_mrad_per_deg": {"type": "fixed", "min": 0},
		"range_error_pct": {"type": "int", "min": 0},
		"error_cap_mrad": {"type": "fixed", "min": 0},
		"support": {"type": "obj:aim_support"},
	},
	## Simple aim (GDD 02 §2.16, AimOffsets): how much of each offset counts, in
	## percent, and how long after a shot its recoil pattern starts again.
	"aim_offsets": {
		"speculative_pct": {"type": "int", "min": 0},
		"recoil_pct": {"type": "int", "min": 0},
		"movement_pct": {"type": "int", "min": 0},
		"recoil_rest_s": {"type": "fixed", "unit": "s", "min": 0},
	},
	## A list of offsets from the line of fire, in metres at 100 m, one every
	## `every_s`, over and over. `along_m` (lobbed fire only) may be left out.
	## `standing_pct`: how much of a unit's own pattern applies while it stands.
	"aim_pattern": {
		"every_s": {"type": "fixed", "unit": "s", "min": 0, "required": true},
		"across_m": {"type": "list:fixed", "required": true},
		"along_m": {"type": "list:fixed"},
		"standing_pct": {"type": "int", "min": 0},
	},
	"aim_offset": {
		"across_m": {"type": "fixed"},
		"along_m": {"type": "fixed"},
	},
	"aim_support": {
		"mounted": {"type": "obj:aim_support_kind"},
		"braced": {"type": "obj:aim_support_kind"},
		"stabilised": {"type": "obj:aim_support_kind"},
	},
	## What a kind of weapon support leaves of recoil, of Stamina cost and of the
	## error of walking; `still_s`: how long a unit stands before it is braced.
	"aim_support_kind": {
		"recoil_pct": {"type": "int", "min": 0, "max": 100},
		"stamina_pct": {"type": "int", "min": 0, "max": 100},
		"walk_pct": {"type": "int", "min": 0, "max": 100},
		"still_s": {"type": "fixed", "unit": "s", "min": 0},
	},
	## How a weapon handles under persistent aim (AimRules).
	"weapon_handling": {
		"recoil_mrad": {"type": "fixed", "min": 0},
		"recoil_cap_mrad": {"type": "fixed", "min": 0},
		"error_cap_mrad": {"type": "fixed", "min": 0},
		"corrections_pct": {"type": "int", "min": 0},
		"walk_pct": {"type": "int", "min": 0},
		## How fast it swings to a new target (absent: at once).
		"swing_deg_per_s": {"type": "int", "min": 1},
		"stamina_per_shot": {"type": "fixed", "min": 0},
		## How long acting on a blocked lane takes with it, percent.
		"lane_act_pct": {"type": "int", "min": 1},
		"support": {"type": "list:string", "enum": ["mounted", "braced", "stabilised"]},
	},
	## How a unit handles any weapon, percent of the ordinary.
	"unit_handling": {
		"recoil_pct": {"type": "int", "min": 0},
		"truth_pct": {"type": "int", "min": 0},
		"close_pct": {"type": "int", "min": 0},
		"misread_pct": {"type": "int", "min": 0},
		"walk_pct": {"type": "int", "min": 0},
		"stamina_pct": {"type": "int", "min": 0},
		"steady_pct": {"type": "int", "min": 0},
		"error_cap_pct": {"type": "int", "min": 0},
		"support": {"type": "list:string", "enum": ["mounted", "braced", "stabilised"]},
	},
	## Round MF1 switches outside `fire` (GDD 02 §2.16, Mf1Switches).
	"movement_rules": {
		## "anchor" (the default: slots around a moving anchor) or
		## "momentum".
		"model": {"type": "string", "enum": ["anchor", "momentum"]},
		## The momentum model's numbers (MotionRules, GDD 02 §2.16); nothing
		## else reads them, and all of them must be set. The footprint of units whose template gives none:
		## a shape ("square" stays lined up with the map) and a size in
		## metres by size class.
		"footprint_shape": {"type": "string", "enum": ["circle", "square", "turning_square"]},
		"footprint_m": {"type": "map:fixed", "keys": DataSchema.SIZE_CLASSES, "min": 0},
		## Open ground between neighbours of an open formation (a
		## formation's own wider spacing stands), and between the files and
		## the ranks of a squad in a narrow place.
		"clear_ground_m": {"type": "fixed", "min": 0},
		"file_gap_m": {"type": "fixed", "min": 0},
		"rank_gap_m": {"type": "fixed", "min": 0},
		## How far a unit's side may press into a wall.
		"squeeze_m": {"type": "fixed", "min": 0},
		## Share of the distance to its slot a unit makes up in a second, on
		## top of the squad's own pace.
		"pull_per_s": {"type": "fixed", "min": 0},
		## The slowest a unit closes on its place while the squad stands.
		"creep_mps": {"type": "fixed", "min": 0},
		## The front slows once a unit trails its place by lag_slack_m
		## and stands when it is lag_stop_m short of the coherency radius, or
		## lag_full_m past a place farther out, but always lag_keep_m short
		## of it.
		"lag_slack_m": {"type": "fixed", "min": 0},
		"lag_full_m": {"type": "fixed", "min": 0},
		"lag_stop_m": {"type": "fixed", "min": 0},
		"lag_keep_m": {"type": "fixed", "min": 0},
		## Share of its pace the front keeps while half the squad or more can't
		## see their places for walls, percent.
		"unseen_pct": {"type": "int", "min": 0, "max": 100},
		## Coherency radius of a formation that sets none, past its farthest
		## place.
		"coherency_room_m": {"type": "fixed", "min": 0},
		## Speed of a step at right angles to the way a unit faces, percent
		## of its own.
		"sidestep_pct": {"type": "int", "min": 1, "max": 100},
		## Within this distance of its goal a unit waits for its place instead
		## of going round what stands in it.
		"steer_m": {"type": "fixed", "min": 0},
		## This near its place a unit shuffles there without turning.
		"shuffle_m": {"type": "fixed", "min": 0},
		## Two units trade places when that shortens their ways by this much.
		"trade_m": {"type": "fixed", "min": 0},
		## The longest way round a gap it doesn't fit, over the way through,
		## before a squad counts as blocked (0: any).
		"detour_max_m": {"type": "fixed", "min": 0},
		## Local steering between squads: a unit looks this far ahead for others
		## on a collision course and passes them with pass_gap_m between.
		"look_m": {"type": "fixed", "min": 0},
		"pass_gap_m": {"type": "fixed", "min": 0},
		## Right of way in a gap too narrow for two squads (RightOfWay): how far
		## ahead a squad looks for one, and how far before it the one that lets
		## the other through stands.
		"gap_look_m": {"type": "fixed", "min": 0},
		"gap_wait_m": {"type": "fixed", "min": 0},
		## Most bodies on ground where three or more friendly squads cross in the
		## open; the next squad waits its turn (0: any).
		"cross_units": {"type": "int", "min": 0},
	},
	## A unit's body (BodyPlan, GDD 02 §2.16 Footprints and bodies), or the
	## shape a shot hits: one part, or several that belong together. The first
	## is the one that carries the orders.
	"footprint": {
		"parts": {"type": "list:obj:footprint_part", "required": true},
		## How several parts hang together: a chain follows the first along the
		## ground it walked, link_m from part to part; loose parts each walk to
		## their own place round the first, and it waits for one that is more
		## than link_m from there.
		"link": {"type": "string", "enum": ["chain", "loose"]},
		"link_m": {"type": "fixed", "min": 0},
		## Loose: how far from the first the parts' places reach.
		"spread_m": {"type": "fixed", "min": 0},
		## False: nobody is blocked by it and it is blocked by nobody, ground
		## apart (default true).
		"solid": {"type": "bool"},
		## The narrowest ground it gets through (default: its widest part).
		"narrow_m": {"type": "fixed", "min": 0},
	},
	"footprint_part": {
		## So many parts like this one (default 1).
		"count": {"type": "int", "min": 1, "max": 64},
		"shape": {"type": "string", "enum": ["circle", "square", "turning_square"]},
		"size_m": {"type": "fixed", "required": true, "min": 0},
	},
	## Steps over or climbs what is up to height_m tall, or passes through what
	## has openings of opening_m or more, at cost_pct.
	"crossing": {
		"height_m": {"type": "fixed", "min": 0},
		"opening_m": {"type": "fixed", "min": 0},
		"cost_pct": {"type": "int", "required": true, "min": 1, "max": 1000},
	},
	## When a unit's way leads into an enemy's body (BodyRules, GDD 02 §2.16
	## Bodies meeting). All of it must be set while blocking is on.
	"bodies": {
		"blocking": {"type": "bool"},
		## Share of a push a body withstands, by weight band: what a melee push
		## loses, and what the pace of a mover that shoves it loses.
		"push_resist_pct": {"type": "map:int", "keys": DataSchema.SIZE_CLASSES, "min": 0, "max": 100},
		"meeting": {"type": "obj:body_meeting"},
		## Two ways within this of straight against each other are exactly
		## opposed: equal enemies on them stay locked.
		"opposed_deg": {"type": "int", "min": 0, "max": 45},
		## How many bodies in a row one push moves.
		"push_chain": {"type": "int", "min": 1, "max": 16},
		## What a route adds for ground it would have to push someone off, on
		## top of the slower pace there, percent.
		"push_cost_pct": {"type": "int", "min": 0},
		## How far ahead a squad looks for enemy bodies to walk around, and how
		## often it looks again.
		"detour_look_m": {"type": "fixed", "min": 1},
		"detour_every_s": {"type": "fixed", "unit": "s", "min": 0},
	},
	## Fog of war in battles (FogRules, GDD 02 §2.16): what a player knows of
	## the field. All of it must be set while it is on.
	"fog": {
		## A battle format's own `fog` outranks it.
		"enabled": {"type": "bool"},
		## Metres to a fog cell, what one look uncovers: a divisor of 16.
		"cell_m": {"type": "int", "min": 1, "max": 16},
		## What a route pays for ground nobody has seen, percent of open ground.
		"unknown_cost_pct": {"type": "int", "min": 100},
		## The least time between two plans a squad makes because of what its
		## side has learnt. A way that is cut is planned again at once.
		"replan_every_s": {"type": "fixed", "unit": "s", "min": 0},
		## How long ground takes to come into view or go out of it, as shown.
		## A squad on its way: as long as it took to cross its last fog cell,
		## where that is no more than `reveal_most_s` (0: never).
		"reveal_s": {"type": "fixed", "unit": "s", "min": 0},
		"reveal_most_s": {"type": "fixed", "unit": "s", "min": 0},
		## The feature a side takes unknown ground for.
		"unknown_ground": {"type": "ref:feature"},
	},
	"body_meeting": {
		"lighter": {"type": "string", "enum": ["solid", "slide", "shove"]},
		"similar_still": {"type": "string", "enum": ["solid", "slide"]},
		"similar_moving": {"type": "string", "enum": ["solid", "slide"]},
		"heavier": {"type": "string", "enum": ["solid", "slide"]},
	},
	"coordination": {
		"enabled": {"type": "bool"},
	},
	"fire_mode": {
		"shots": {"type": "int", "required": true, "min": 1},
		"cooldown_s": {"type": "fixed", "unit": "s", "required": true, "min": 0},
		"accuracy": {"type": "fixed", "required": true},
		"damage": {"type": "fixed", "required": true, "min": 0},
		"moving": {"type": "bool"},
		"aoe_radius": {"type": "fixed"},
		## Indirect fire (mortars): needs no line of sight from the shooter,
		## only a target its side can see (spotting), within range.
		"indirect": {"type": "bool"},
		"crit_every": {"type": "int", "min": 0},
		"crit_bonus_pct": {"type": "int", "min": 0},
		## Simulated projectiles (ruleset fire.resolution "projectile",
		## sw-l1su.65, arena 07): flight speed in m/s (0 or absent: arrives
		## the tick it is fired); `arc` direct (flies along the line and hits
		## the first foe's body in its path) or lobbed (flies over and lands
		## at its aim point; indirect modes default to lobbed); `spread_mrad`
		## overrides the dispersion derived from accuracy.
		"speed_mps": {"type": "fixed", "min": 0},
		"arc": {"type": "string", "enum": ["direct", "lobbed"]},
		"spread_mrad": {"type": "fixed", "min": 0},
		## Shots that meet (sw-l1su.80, ruleset fire.shots_meet): the heavier
		## survives, losing the lighter's weight (default: damage x speed_mps /
		## 10, at least 1); meets false keeps this mode out of it.
		"weight": {"type": "int", "min": 1},
		"meets": {"type": "bool"},
		## Persistent aim (AimRules): full auto keeps firing until the unit sees
		## its target is down; `interval_s` spaces the shots of a burst;
		## `charge_s` is the wait between committing and the shot;
		## `scatter_mrad` throws each shot off however good the aim (pellets);
		## `recoil_pct` and `steady_pct` scale the weapon's recoil and how steady
		## a unit wants to be.
		"auto": {"type": "bool", "stat": false},
		"interval_s": {"type": "fixed", "unit": "s", "min": 0, "stat": false},
		"charge_s": {"type": "fixed", "unit": "s", "min": 0, "stat": false},
		"scatter_mrad": {"type": "fixed", "min": 0, "stat": false},
		"recoil_pct": {"type": "int", "min": 0, "stat": false},
		"steady_pct": {"type": "int", "min": 0, "stat": false},
	},
	## Where a shot leaves a weapon, from its mount, in the weapon's own frame
	## (Muzzle, GDD 03 §3.2): forward the way it points, side to the right.
	"muzzle": {
		"forward_m": {"type": "fixed", "min": 0},
		"side_m": {"type": "fixed"},
	},
	## Where a unit carries its weapon, in the body's frame: from its point,
	## which way the weapon looks at rest (degrees from the facing, clockwise)
	## and how far the body lets it swing (side to side; default 360).
	"weapon_mount": {
		"forward_m": {"type": "fixed"},
		"side_m": {"type": "fixed"},
		"facing_deg": {"type": "int", "min": -180, "max": 180},
		"arc_deg": {"type": "int", "min": 1, "max": 360},
	},
	"formation": {
		"shape": {"type": "string", "enum": ["line", "column", "wedge", "blob"]},
		"spacing": {"type": "fixed"},
		## Coherency radius in metres (sw-txnj.4, U1Q29): how far a unit may be
		## from its squad's anchor. Default: half-width + 4 m.
		"coherency": {"type": "fixed", "min": 0},
	},
	## Ruleset fire distribution (GDD 02 §2.6): which targeting policy picks
	## each shot's victim (default nearest).
	## Raised ground (Creature Arena 05 §2.7 and §3.4, sw-l1su.30): the
	## ruleset's switch and numbers, read by Elevation. Off by default (D1):
	## core battles keep flat ground.
	"height": {
		"elevation": {"type": "bool"},
		"level_height_cm": {"type": "int", "min": 1},
		"eye_standing_cm": {"type": "int", "min": 0},
		"levels_max": {"type": "int", "min": 0, "max": 255},
		"range_m_per_level": {"type": "fixed", "min": 0},
		"range_cap_levels": {"type": "int", "min": 0},
		"height_accuracy_pct_per_level": {"type": "int", "min": 0, "max": 100},
		"uphill_speed_pct_per_level": {"type": "int", "min": 0, "max": 100},
		"uphill_floor_pct": {"type": "int", "min": 0, "max": 100},
		"fall_impact_per_level": {"type": "int", "min": 0},
		"fall_impact_cap": {"type": "int", "min": 0},
		"sight_m_per_level": {"type": "fixed", "min": 0},
		"sight_cap_levels": {"type": "int", "min": 0},
		"fall_damage_type": {"type": "string"},
	},
	## One entry of a battle_map's shape list (O1Q11): a fill (`feature`) or
	## a stamp (another battle_map), at x,y. BattleRules checks that an entry
	## is exactly one of the two.
	"map_cell": {
		"x": {"type": "int", "required": true, "min": 0},
		"y": {"type": "int", "required": true, "min": 0},
		"w": {"type": "int", "min": 1},
		"h": {"type": "int", "min": 1},
		"feature": {"type": "ref:feature"},
		"facing": {"type": "string", "enum": DataSchema.FACINGS},
		"stamp": {"type": "ref:battle_map"},
		"rotate": {"type": "int", "min": 0, "max": 270},
		## Creature Arena elevation (05 §3.2): a cell entry that sets the
		## level of its rectangle. It paints no feature and stamps nothing.
		"elevation": {"type": "int", "min": 0, "max": 3},
	},
	"melee": {
		"reach_m": {"type": "fixed", "min": 0},
		"lock_speed_pct": {"type": "int", "min": 0, "max": 100},
		"lock_release_s": {"type": "fixed", "unit": "s", "min": 0},
	},
	## Stack source: magnitude is multiplied by this count (E4Q2).
	"per": {
		"source": {"type": "string", "required": true, "enum": ["selector", "pool", "accumulator"]},
		"selector": {"type": "obj:selector"},
		"pool": {"type": "string", "enum": DataSchema.DYN_POOLS},
		"each": {"type": "fixed", "min": 0},
	},
	## A squad placed at a point of its side's area (sw-tdz, U1Q31): its
	## automatic place, which the player may move unless `locked`.
	"placed": {
		"side": {"type": "int", "required": true, "min": 1},
		"squad": {"type": "ref:squad", "required": true},
		"x": {"type": "fixed", "required": true},
		"y": {"type": "fixed", "required": true},
		"facing": {"type": "int"},
		"locked": {"type": "bool"},
	},
	"pool": {
		"capacity": {"type": "int", "min": 1},
		"start_pct": {"type": "int", "min": 0, "max": 100},
		"neutral_pct": {"type": "int", "min": 0, "max": 100},
		"drift_pct_per_s": {"type": "fixed"},
	},
	## A registry pool's gains (sw-l1su.41).
	"pool_gain": {
		"hit_landed": {"type": "int", "min": 0},
	},
	## One layer of a controller profile: its decision process and params.
	## What a difficulty changes in how an opponent plays: controller_profile
	## fields laid over its profile. They can only make it decide otherwise:
	## nothing here gives it resources or information (GDD 05 §5.4, B1Q9).
	"profile_changes": {
		"attention": {"type": "int", "min": 0},
		"fuzz": {"type": "int", "min": 0, "max": 100},
		"think_ms": {"type": "int", "min": 1},
		"mask": {"type": "dict"},
		"overworld": {"type": "dict"},
		"battle": {"type": "dict"},
	},
	"profile_process": {
		"process": {"type": "string", "required": true,
			"enum": ["utility", "expand", "zone", "evacuation", "scripted", "idle", "arena_handler"]},
		"params": {"type": "dict"},
	},
	"rect": {
		"x": {"type": "fixed", "required": true},
		"y": {"type": "fixed", "required": true},
		"w": {"type": "fixed", "required": true},
		"h": {"type": "fixed", "required": true},
	},
	## A team sheet in a scenario (01 §3.2, sw-l1su.11): the creatures a
	## handler brings, in roster order. Filled into its side's squads.
	"scenario_team": {
		"player": {"type": "int", "required": true, "min": 1},
		"team": {"type": "list:ref:creature", "required": true},
	},
	# --- effect language (GDD 02 §2.13, 03 §3.4) ---
	"selector": {
		"select": {"type": "string", "required": true, "enum": DataSchema.SELECTS},
		"within": {"type": "fixed", "min": 0},
		"tags": {"type": "list:string"},
		"max": {"type": "int", "min": 1},
	},
	"side": {
		"player": {"type": "int", "required": true, "min": 1},
		"deploy": {"type": "obj:rect", "required": true},
		"squads": {"type": "list:ref:squad", "required": true},
		"facing": {"type": "int"},
	},
	## A squad allowed to dodge (order "dodge": true) steps across the line of
	## a foe's shot it has watched for its reaction time: react_ticks, longer
	## for low Instinct and training (instinct_pct, training_pct per grade
	## under 3), paid in Stamina, at most once every cooldown_s. The step
	## is its body size plus margin_m (sw-l1su.81, arena 11 1d).
	"sidestep": {
		"react_s": {"type": "fixed", "unit": "s", "min": 0},
		"instinct_pct": {"type": "int", "min": 0},
		"training_pct": {"type": "int", "min": 0},
		"stamina": {"type": "fixed", "min": 0},
		"cooldown_s": {"type": "fixed", "unit": "s", "min": 0},
		"margin_m": {"type": "fixed", "min": 0},
		## Weapon shots it reads: those no faster than this (m/s); 0 (the
		## default) reads only delivered abilities.
		"max_speed_mps": {"type": "fixed", "min": 0},
	},
	## One piece of kit drawn over a body (`hx art port --layers`): sheets on
	## the body's frame grid (same w, h, frames and facings), painted with the
	## body as a holdout so the body hides what is behind it. `slot` (weapon,
	## pack, ...) says what it replaces; higher `z` draws later.
	## Cues of data/ui/sound.json or sound assets ("pkg:id", or a bare id): when
	## it fires, and where its shot comes down ("" = as a hit or a miss).
	"weapon_sound": {
		"fire": {"type": "string"},
		"land": {"type": "string"},
	},
	"sprite_layer": {
		"slot": {"type": "string", "required": true},
		"anims": {"type": "map:string", "required": true, "keys": ["idle", "move", "attack"]},
		"z": {"type": "int", "stat": false},
	},
	## Animated art (drawing only, sw-l1su.51): one sheet per animation
	## (`anims`: idle, move, attack -> package asset ID), each a column per
	## frame and a row per facing in ArtSprite.DIRS order; frames are `w` x `h`
	## pixels and (`ax`, `ay`) is the pixel that stands on the unit's position.
	## Made by `hx art port`.
	"sprite_set": {
		"anims": {"type": "map:string", "required": true, "keys": ["idle", "move", "attack"]},
		"w": {"type": "int", "required": true, "min": 1, "stat": false},
		"h": {"type": "int", "required": true, "min": 1, "stat": false},
		"ax": {"type": "int", "required": true, "min": 0, "stat": false},
		"ay": {"type": "int", "required": true, "min": 0, "stat": false},
		"fps": {"type": "int", "min": 1, "max": 60, "stat": false},
		## Kit worn by default (sw-iqil): layers drawn over the body, one per
		## slot. A unit's weapon or defense with its own `sprite_layer` of the
		## same slot replaces the default, so a variant soldier needs no new art.
		"layers": {"type": "list:obj:sprite_layer"},
	},
	## A squad's fire discipline (GDD 02 §2.8 Prowess, sw-pd2l.5), read by
	## the prowess policy: discipline (focus quality) and coordination (the
	## share of volleys that see the squad's queued hits), both scaled by
	## Prowess efficacy. Unset fields take the ruleset's fire defaults.
	## datalink: coordination ignores Prowess efficacy (CR-0 robots).
	"squad_fire": {
		"discipline_pct": {"type": "int", "min": 0, "max": 100},
		"coordination_pct": {"type": "int", "min": 0, "max": 100},
		"datalink": {"type": "bool"},
	},
	"squad_member": {
		"unit": {"type": "ref:unit", "required": true},
		"count": {"type": "int", "required": true, "min": 1, "stat": false},
		## Which way these places in the formation look, from the squad's
		## facing (degrees, clockwise): a rear guard is 180.
		"facing_deg": {"type": "int", "min": -180, "max": 180, "stat": false},
	},
	"stacking": {
		"policy": {"type": "string", "enum": DataSchema.STACKING},
		"per": {"type": "string", "enum": ["target", "source"]},
		"max_stacks": {"type": "int", "min": 1},
	},
	"terrain_rect": {
		"feature": {"type": "ref:feature", "required": true},
		"x": {"type": "int", "required": true, "min": 0},
		"y": {"type": "int", "required": true, "min": 0},
		"w": {"type": "int", "required": true, "min": 1},
		"h": {"type": "int", "required": true, "min": 1},
	},
	"triggers": {
		"slots_by_training": {"type": "list:int", "required": true},
		"delay_by_instinct_s": {"type": "list:fixed", "required": true},
	},
	"victory": {
		"turn_limit": {"type": "int", "min": 1},
		## count_then_hp (arena 01 §2.9, G10): at the turn limit, creatures
		## standing, then the share of HP left, then a draw.
		"primary": {"type": "string", "enum": ["influence", "value", "count_then_hp"]},
		"score_target": {"type": "int", "min": 0},
		"annihilation": {"type": "bool"},
		"withdrawal": {"type": "bool"},
	},
	## A scenario's weather (sw-l1su.23): the weather of turn 1 and a
	## schedule that repeats after it (each step a weather for some turns).
	"weather_plan": {
		"start": {"type": "ref:weather"},
		"start_turns": {"type": "int", "min": 1},
		"schedule": {"type": "list:obj:weather_step"},
	},
	"weather_step": {
		"weather": {"type": "string", "required": true},
		"turns": {"type": "int", "required": true, "min": 1},
	},
	"zone": {
		"id": {"type": "string", "required": true},
		## As it stands in a sentence ("the control room"); default: its ID.
		"name": {"type": "string"},
		"x": {"type": "fixed", "required": true},
		"y": {"type": "fixed", "required": true},
		"radius": {"type": "fixed", "required": true},
		"decay": {"type": "int", "min": 0},
		"threshold": {"type": "int", "min": 1},
		"buffer": {"type": "int", "min": 0},
		"vp": {"type": "int", "min": 0},
		## A locked zone neither accrues influence nor scores until a
		## trigger unlocks it (scripted objectives, e.g. Angelfall's hangars).
		"locked": {"type": "bool"},
	},
}

## Field schemas per template kind for this domain.
const KINDS: Dictionary = {
	## An AI controller profile (GDD 05 §5.4, R7Q15, A1Q8): curated factory
	## output or a hand-made opponent. ProfileController plays it; mask
	## entries use the fitness spec's shaping format (criterion -> {"base",
	## "gates"}). fuzz is a percent of the best candidate's score.
	"controller_profile": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		## Shown on the skirmish profile card (sw-kif); display only.
		"difficulty": {"type": "string"},
		"overworld": {"type": "obj:profile_process"},
		"battle": {"type": "obj:profile_process"},
		"mask": {"type": "dict"},
		"hold_turns": {"type": "int", "min": 1},
		"fuzz": {"type": "int", "min": 0, "max": 100},
		"fuzz_seed": {"type": "int"},
		"think_ms": {"type": "int", "min": 1},
		## How many of its squads it gives new orders to in a battle turn
		## (0 or left out: all of them); the rest carry on.
		"attention": {"type": "int", "min": 0},
		## Creature Arena (sw-l1su.33, arena 03 §3.8): the handler_trait
		## template the seat's handler plays with, and its strength dial
		## (percent: 0 plays as if there were none, 100 as written, up to 150).
		"handler_trait": {"type": "string"},
		"assist": {"type": "int", "min": 0, "max": 150},
	},
	## How hard an opponent of any style is (GDD 05 §5.4, B1Q9): limits on what
	## it looks after, or sharper choices. The skirmish setup lists them by
	## `order` and starts on the default.
	"difficulty": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"order": {"type": "int"},
		"default": {"type": "bool"},
		"changes": {"type": "obj:profile_changes"},
		## Changes for one style only, keyed by controller_profile ID: laid
		## over `changes` for that style, so each style can be made stronger
		## its own way and stay that style (sw-mv0m.7).
		"styles": {"type": "map:obj:profile_changes"},
	},
	"tag": {
		"name": {"type": "string"},
		"description": {"type": "string"},
		## Marks a damage type (O1Q10): the tag id is what a weapon's or
		## effect's damage_type names. Each flagged tag gets a resistance stat
		## (defense.resist_pct.<tag>) in the stat registry; see damage_types().
		"damage_type": {"type": "bool"},
		## On a damage_type tag: damage of this type counts toward the sapper
		## legend (dmg_dealt of a sapper squad, sw-686e). Set on explosive in
		## core, so a mod can rename or add the sapper's type by flag, not id.
		"sapper_legend": {"type": "bool"},
		## Marks an element (Creature Arena, element_chart): the tags a chart
		## row names and a creature or move takes as its element.
		"element": {"type": "bool"},
	},
	## A named group of effects: statuses, items, traits, features, zone
	## conditions, Ruin effects (E1Q2).
	"bundle": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"tags": {"type": "list:string"},
		"effects": {"type": "list:obj:effect", "required": true},
		"duration": {"type": "obj:duration"},
		"stacking": {"type": "obj:stacking"},
		"accumulator": {"type": "obj:accumulator"},
		## What deception-tagged bundles show to inspection (E2Q12).
		"disguise": {"type": "ref:bundle"},
		## A holder keeps one instance of a group (arena 04 R2.6.1, G4;
		## sw-l1su.22): applying a bundle of group "major" ends any other
		## "major" instance on that holder first.
		"exclusive": {"type": "string"},
		## Hook events that end it on the next tick (R2.6.4: sleep ends on
		## "damaged"); with ends_on_types only a hit of one of those damage
		## types ends it (freeze: the first ember hit).
		"ends_on": {"type": "list:string", "enum": DataSchema.HOOK_EVENTS},
		"ends_on_types": {"type": "list:string", "enum": DataSchema.DYN_DAMAGE_TYPES},
		## Creatures of these elements cannot take it (arena 04 R2.6.5).
		"immune": {"type": "list:string", "enum": DataSchema.DYN_DAMAGE_TYPES},
		## Its holder cannot be pushed (Brace; sw-l1su.20, arena 05 R8.5).
		"steady": {"type": "bool"},
	},
	"feature": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"texture": {"type": "string", "look": true},
		"name": {"type": "string"},
		"blocks_los": {"type": "bool"},
		## Blocks sight on its own, even one cell thick (sw-l1su.25: a thrown
		## boulder, arena 05 R2.4); plain blockers need more than
		## BattleRules.LOS_DEPTH cells in a row.
		"opaque": {"type": "bool"},
		## No movement type can enter it unless its terrain_cost_pct says so
		## (Rules Spec 2.14): the default cost becomes 0 instead of 100.
		"impassable": {"type": "bool"},
		## How tall it stands, and the size of the openings in it: what a
		## movement profile's `crosses` and `cruise_m` ask.
		"height_m": {"type": "fixed", "min": 0},
		"opening_m": {"type": "fixed", "min": 0},
		## Drawing only: the colour maps and the map editor show it in ("4a4840").
		"color": {"type": "string", "look": true},
		## Drawing only: other features this one joins to, besides itself, so
		## walls and roads draw as straights, corners and tees (ConnectShape).
		"connects": {"type": "list:ref:feature"},
		"cover_evasion_pct": {"type": "int", "min": 0, "max": 100},
		"concealment_pct": {"type": "int", "min": 0, "max": 100},
		## Runtime terrain (sw-l1su.25, arena 05 R2.4-R3.7). cost_pct: the cost
		## for movement profiles that do not list the feature (default 100, or 0
		## when impassable). hp: hit points of a placed obstacle (0 = cannot be
		## broken); hp_shared: one pool for the whole placement, else per cell.
		## breaks_to: the feature it becomes at 0 hp or on expiry (else it
		## clears). lifetime_turns: how long a placed record of it lasts (0 =
		## until removed), used when it is placed by breaking.
		"cost_pct": {"type": "int", "min": 0, "max": 1000},
		"hp": {"type": "int", "min": 0},
		"hp_shared": {"type": "bool"},
		"breaks_to": {"type": "ref:feature"},
		"lifetime_turns": {"type": "int", "min": 0},
		## A bundle a squad holds while its centre stands on the feature (arena
		## 04 G11, 05 hazards; sw-l1su.24, .29): applied when it steps on (its
		## "apply" effects run then: a hazard's damage) and refreshed each tick
		## it stays; it runs out on its own duration once the squad leaves.
		"bundle": {"type": "ref:bundle"},
	},
	"weapon": {
		"name": {"type": "string"},
		"range": {"type": "fixed", "required": true},
		"min_range": {"type": "fixed"},
		## How far past its range a direct shot that misses flies on, and can
		## still hit whatever it meets (ProjectileSystem). Default 0.
		"overfly_m": {"type": "fixed", "unit": "m", "min": 0, "stat": false},
		## How wide its shots are under friendly fire (default: the ruleset's
		## fire.round_m).
		"round_m": {"type": "fixed", "unit": "m", "min": 0, "stat": false},
		"damage_type": {"type": "string", "required": true, "enum": DataSchema.DYN_DAMAGE_TYPES},
		"modes": {"type": "map:obj:fire_mode", "required": true},
		"magazine": {"type": "int", "min": 0},
		"reload_s": {"type": "fixed", "unit": "s", "min": 0},
		## Weapon geometry (Muzzle): where shots leave, and how far it swings
		## on its mount, side to side (degrees; default 360, all round).
		"muzzle": {"type": "obj:muzzle", "stat": false},
		"handling": {"type": "obj:weapon_handling", "stat": false},
		## Simple aim: where its shots climb and drift (AimOffsets).
		"recoil_pattern": {"type": "obj:aim_pattern", "stat": false},
		"arc_deg": {"type": "int", "min": 1, "max": 360, "stat": false},
		## Drawing only: the weapon as a layer over its carrier's body (sw-iqil).
		"sprite_layer": {"type": "obj:sprite_layer", "look": true},
		## How it sounds, when its stats should not say (GDD 08 §8.9).
		"sound": {"type": "obj:weapon_sound", "look": true},
	},
	"defense": {
		## Drawing only: the armour as a layer over its wearer's body (sw-iqil).
		"sprite_layer": {"type": "obj:sprite_layer", "look": true},
		"evasion_pct": {"type": "int", "min": 0, "max": 100},
		"block_chance_pct": {"type": "int", "min": 0, "max": 100},
		"block_amount_pct": {"type": "int", "min": 0, "max": 100},
		"resist_pct": {"type": "map:int", "keys": DataSchema.DYN_DAMAGE_TYPES},
		## The element matchup step (arena 04 §2.5 step 6, sw-l1su.17): a
		## creature's base is the chart product against its types (percent,
		## 100 neutral); fields and statuses modify it. Not read for others.
		"element_pct": {"type": "map:int", "keys": DataSchema.DYN_DAMAGE_TYPES},
		"flat": {"type": "fixed", "min": 0},
		"percent": {"type": "int", "min": 0, "max": 100},
		"floor": {"type": "map:fixed", "keys": DataSchema.DYN_DAMAGE_TYPES, "min": 0},
		"absorb": {"type": "map:obj:absorb", "keys": DataSchema.DYN_DAMAGE_TYPES},
	},
	## One way of moving. What it can do is numbers, never a kind of creature.
	"movement": {
		"walk": {"type": "fixed", "required": true},
		"run": {"type": "fixed", "required": true},
		"accel": {"type": "fixed"},
		"turn_deg_per_s": {"type": "int", "min": 1},
		## Cost by feature, before anything below.
		"terrain_cost_pct": {"type": "map:int"},
		## Obstacles it gets over or through: the cheapest entry that fits a
		## feature is its cost, where that beats the feature's own.
		"crosses": {"type": "list:obj:crossing"},
		## Flies all the time, this high: over every feature not taller, and in
		## the low air band (Altitude) for shots and bodies.
		"cruise_m": {"type": "fixed", "min": 0},
		## May stay aloft after a take-off (the altitude effect).
		"can_fly": {"type": "bool"},
		## Speed lost per level uphill (default: the ruleset's height block),
		## and whether a drop hurts it (default true).
		"uphill_speed_pct_per_level": {"type": "int", "min": 0, "max": 100},
		"falls": {"type": "bool"},
		## The weight of a unit that names none (default: its size).
		"weight_band": {"type": "string", "enum": DataSchema.SIZE_CLASSES},
	},
	## A bundle plus an activation (E2Q10). Detection, Concealment and
	## reactions are abilities (E3Q7).
	"ability": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"tags": {"type": "list:string"},
		"bundle": {"type": "ref:bundle", "required": true},
		"activation": {"type": "obj:activation"},
		"delivery": {"type": "obj:delivery"},
		## How it sounds, when what it does should not say (GDD 08 §8.9): a cue
		## of data/ui/sound.json or a sound asset ("pkg:id", or a bare id).
		"sound": {"type": "string", "look": true},
	},
	"unit": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string", "look": true},
		## Drawing only: animated art in eight facings (sw-l1su.51).
		"sprite": {"type": "obj:sprite_set", "look": true},
		"name": {"type": "string"},
		"hp": {"type": "fixed", "required": true, "min": 1},
		"size_class": {"type": "string", "enum": DataSchema.SIZE_CLASSES},
		## Its weight where that is not its size (BodyRules).
		"weight_band": {"type": "string", "enum": DataSchema.SIZE_CLASSES},
		## The ground it occupies, and the shape shots hit when that differs
		## (GDD 02 §2.16; default: the ruleset's movement.footprint_m).
		"footprint": {"type": "obj:footprint", "stat": false},
		"hit_shape": {"type": "obj:footprint", "stat": false},
		"defense": {"type": "ref:defense", "required": true},
		"movement": {"type": "ref:movement", "required": true},
		"weapon": {"type": "ref:weapon"},
		"mount": {"type": "obj:weapon_mount", "stat": false},
		"handling": {"type": "obj:unit_handling", "stat": false},
		## Simple aim (AimOffsets): the pattern of its walk, where it takes its
		## target to be, from true, and how much of each offset it feels.
		"move_pattern": {"type": "obj:aim_pattern", "stat": false},
		"misplaces": {"type": "obj:aim_offset", "stat": false},
		"aim_speculative_pct": {"type": "int", "min": 0},
		"aim_recoil_pct": {"type": "int", "min": 0},
		"aim_movement_pct": {"type": "int", "min": 0},
		"proficiency_pct": {"type": "int", "min": 0},
		"traits": {"type": "list:string"},
		"tags": {"type": "list:string"},
		"bundles": {"type": "list:ref:bundle"},
		## Damage a second to one breakable terrain cell within 1 m (arena 05
		## R3.6, sw-l1su.25). 0 = cannot break terrain.
		"demolish_per_s": {"type": "int", "min": 0},
	},
	"squad": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string", "look": true},
		"name": {"type": "string"},
		"faction": {"type": "string", "required": true},
		"doctrine": {"type": "string"},
		"members": {"type": "list:obj:squad_member", "required": true},
		"value": {"type": "int", "required": true, "min": 0},
		"capture_rate": {"type": "int", "min": 0},
		"sight": {"type": "fixed", "required": true},
		## Overworld stats this squad adds to its band's payload while it is
		## in the band (U1Q27, sw-63wt.3): stat -> amount (BAND_STATS).
		"overworld": {"type": "map:int", "keys": DataSchema.BAND_STATS},
		"formation": {"type": "obj:formation"},
		"pools": {"type": "map:obj:pool", "keys": DataSchema.SIMPL},
		"abilities": {"type": "list:ref:ability"},
		## Bases that ability bundles modify (R7Q4): concealment shrinks the
		## range at which plain Sight spots the squad; detection spots
		## concealed squads within its radius.
		"concealment_pct": {"type": "int", "min": 0, "max": 100},
		"detection_radius": {"type": "fixed", "min": 0},
		## How far forward (metres, toward the enemy) this squad may be placed
		## beyond its side's deployment or arrival area (forward deployment,
		## sw-2080.3); 0 by default.
		"deploy_forward_m": {"type": "fixed", "min": 0},
		## Attack-side power per element (arena 04 §2.5 step 2, G3;
		## sw-l1su.23): percent, 100 by default; weather and fields add to it.
		## The strike op reads it.
		"power_pct": {"type": "map:int", "keys": DataSchema.DYN_DAMAGE_TYPES},
		"fire": {"type": "obj:squad_fire"},
		"keywords": {"type": "list:string"},
		"bundles": {"type": "list:ref:bundle"},
		"legend_archetype": {"type": "string", "enum": ["damage", "tank", "scout", "sapper", "support"]},
		## Per battle order, the behaviour it runs (GDD 02 §2.15); unset
		## orders use the default behaviour (BattleRules.bh_*).
		"behaviours": {"type": "map:ref:behaviour", "keys": DataSchema.BATTLE_ORDERS},
	},
	## A squad behaviour (GDD 02 §2.15, U1Q12, sw-txnj.9): an ordered list of
	## components from BEHAVIOUR_COMPONENTS, each {"c": name, <params>}.
	## Checked by _check_behaviour.
	"behaviour": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"components": {"type": "list:dict", "required": true},
	},
	"ruleset": {
		## The simulation rate, a multiple of ten (Timing.BEATS_PER_S). Every
		## duration in the content is in seconds and must be whole ticks at it.
		"ticks_per_second": {"type": "int", "min": 10},
		"band_floor_pct": {"type": "map:int"},
		"morale_interval_s": {"type": "fixed", "unit": "s", "min": 0},
		"morale_rate_per_s": {"type": "fixed"},
		"morale_leech_pct": {"type": "int", "min": 0, "max": 100},
		## Flank reserves (sw-2080.3): from this battle turn on, squads
		## reinforcing a side already in the battle may also arrive in its
		## flank strip (OverworldBattles.flank_area); 0: never.
		"flank_reserve_turn": {"type": "int", "min": 0},
		## A squad attacking a moving squad plans a new route when its
		## target is this far (metres) from where the route led (default 8).
		"route_replan_m": {"type": "fixed", "min": 0},
		## How far past its point an engaged attack-move may close on the
		## squad it fights, metres (default 15; U1Q29 leash).
		"chase_leash_m": {"type": "fixed", "min": 0},
		## Separation radius by unit size class, metres (U1Q10, GDD 02 §2.14
		## Separation and coherency): a unit closer than this to a unit of
		## another squad is pushed apart. Defaults small 0.4, medium 0.6,
		## large 1.2, huge 2.4.
		"separation_m": {"type": "map:fixed", "keys": DataSchema.SIZE_CLASSES, "min": 0},
		## How big a unit of each size class is drawn, metres (sw-txnj.20;
		## defaults small 2.0, medium 2.6, large 3.4, huge 4.8). A class
		## separation_m leaves out separates at a quarter of it.
		"body_m": {"type": "map:fixed", "keys": DataSchema.SIZE_CLASSES, "min": 0},
		## Whether units of one squad are pushed apart too (default true).
		"same_squad_separation": {"type": "bool"},
		## How recent a volley must be, in seconds, for the "under fire" pair
		## relation (SquadRelation; default one second).
		"relation_recent_fire_s": {"type": "fixed", "unit": "s", "min": 0},
		"pool_defaults": {"type": "map:obj:pool"},
		## Registry pools (kind "pool") this ruleset's battles keep (sw-l1su.3).
		## Unlisted ones have no storage: they read 0 and take no flow, so a
		## battle without them hashes as before.
		"pools": {"type": "list:ref:pool"},
		"fire": {"type": "obj:fire"},
		"movement": {"type": "obj:movement_rules"},
		"bodies": {"type": "obj:bodies"},
		"fog": {"type": "obj:fog"},
		"coordination": {"type": "obj:coordination"},
		## Melee space (sw-l1su.20, arena 05 §2.8): contact, lock and push.
		## Absent: none of it (core).
		"melee": {"type": "obj:melee"},
		## Conditional orders (sw-l1su.83, ArenaTriggers): absent, none.
		"triggers": {"type": "obj:triggers"},
		## Altitude (sw-l1su.85, Altitude): absent, every squad stays on
		## the ground.
		"altitude": {"type": "obj:altitude"},
		"height": {"type": "obj:height"},
		"sinks": {"type": "dict"},
		"floats": {"type": "dict"},
	},
	## A declarative trigger (GDD 03 §3.5, R3Q9, R6Q17): on an event, where
	## its data matches, if every check holds, do the actions. See
	## TriggerRules for the checks and actions of each context.
	"trigger": {
		"on": {"type": "string", "required": true},
		"where": {"type": "dict"},
		"if": {"type": "list:dict"},
		"do": {"type": "list:dict", "required": true},
		"max_fires": {"type": "int", "min": 0},
		"after_turns": {"type": "int", "min": 0},
		"text": {"type": "string"},
	},
	## A dialogue graph (GDD 03 §3.5, R3Q18): nodes of lines and choices whose
	## effects are sim variables (dispositions). See Dialogue.
	"dialogue": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"start": {"type": "string", "required": true},
		"nodes": {"type": "dict", "required": true},
	},
	## A glossary term (GDD 07, R1Q3, R3Q10, R8Q10): the source of hoverable,
	## context-aware tooltips. `name` and `text` are the English fallbacks of
	## the translation keys "term.<id>.name" / "term.<id>.text". `aliases`
	## also link to it in text. `context` names where its live value comes
	## from: "stat:<stat ID>", "pool:<SIMPL pool>", "bad_hit", "band" or
	## "units". `lower_is_better` flips which way a modified value is good.
	"term": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string", "required": true},
		"category": {"type": "string"},
		"aliases": {"type": "list:string"},
		"see": {"type": "list:string"},
		"decisions": {"type": "list:string"},
		"context": {"type": "string"},
		"lower_is_better": {"type": "bool"},
	},
	## A registry pool (02 §3.2, G-4, G-5; sw-l1su.3): an entry after the five
	## SIMPL pools. scope squad: one per squad; handler: one per player,
	## shared by its squads (flows on any of them reach it). capacity and
	## start are whole points; regen_per_turn adds at the start of each
	## planning turn from from_turn (default 2). No drift, no bands' events.
	## A battle keeps it only if its ruleset lists it in `pools`.
	"pool": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"scope": {"type": "string", "required": true, "enum": DataSchema.POOL_SCOPES},
		"capacity": {"type": "int", "required": true, "min": 1},
		"start": {"type": "int", "min": 0},
		"regen_per_turn": {"type": "int", "min": 0},
		"from_turn": {"type": "int", "min": 1},
		## Momentum (02 R-MO1, R-MO2; sw-l1su.41): points a squad-scoped pool
		## gains when its squad lands a hit that deals damage (`hit_landed`),
		## and loses at the end of a turn in which it landed none.
		"gain_on": {"type": "obj:pool_gain"},
		"idle_loss_per_turn": {"type": "int", "min": 0},
		## Display only: how a meter draws it.
		"shown_as": {"type": "string", "enum": ["pips", "meter"]},
		"marks": {"type": "list:int"},
	},
	## A battlefield as an ordered shape list (GDD 03 section 3.5, O1Q11).
	"battle_map": {
		"name": {"type": "string"},
		"width": {"type": "int", "required": true, "min": 1},
		"height": {"type": "int", "required": true, "min": 1},
		"base": {"type": "ref:feature", "required": true},
		"cells": {"type": "list:obj:map_cell"},
	},
	"scenario": {
		"name": {"type": "string"},
		"ruleset": {"type": "ref:ruleset", "required": true},
		## Either `map`, or width + height + terrain_default (BattleRules
		## checks). Inline `terrain` rectangles apply after the map.
		"map": {"type": "ref:battle_map"},
		"width": {"type": "int", "min": 1},
		"height": {"type": "int", "min": 1},
		"turn_s": {"type": "fixed", "unit": "s", "required": true, "min": 0},
		## Creature Arena (sw-l1su.10): the battle_format whose switch block
		## the battle uses (BattleRules._compile_format). Optional.
		"format": {"type": "ref:battle_format"},
		## open (default): sides place their squads in their areas during
		## turn-1 Planning (BattleDeploy); fixed: no deployment step.
		"deployment": {"type": "string", "enum": ["open", "fixed"]},
		"terrain_default": {"type": "ref:feature"},
		"terrain": {"type": "list:obj:terrain_rect"},
		"zones": {"type": "list:obj:zone"},
		"sides": {"type": "list:obj:side", "required": true},
		## Creature Arena (sw-l1su.11): one team sheet per side. A side with a
		## team lists no squads; the battle opens with the format's preview.
		"teams": {"type": "list:obj:scenario_team"},
		## Squads placed at their own points (sw-tdz); the rest deal evenly.
		"placed": {"type": "list:obj:placed"},
		"victory": {"type": "obj:victory", "required": true},
		"end_hooks": {"type": "obj:end_hooks"},
		"triggers": {"type": "list:ref:trigger"},
		## Weather (arena 04 §2.7, sw-l1su.23): the start and a repeating
		## schedule. Optional; no weather by default.
		"weather": {"type": "obj:weather_plan"},
	},
}
