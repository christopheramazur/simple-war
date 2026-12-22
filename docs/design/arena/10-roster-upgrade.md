# 10 The first 26 at the lineup's depth

Status: **done** (sw-l1su.73). The 26 creatures that came before the competitive lineup (`defs/roster.json`, `creatures.json`, `terrain.json`) now carry what a lineup creature carries (`08-lineup.md` §8.1): a `pace`, targeting preferences (`prefers`), two or three active abilities costed in their own SIMPL pools with a wind-up and a cooldown, and ability texts that say all they do. Four of them got projectile weapons of their own (doc 07). They were then tuned in the tournament workshop (`09-tournament-workshop.md`) with all 54 creatures in the random-lineup pool.

**Original content only.** Every name, design and mechanic is our own.

## 10.1 What changed for every one of the 26

- **Abilities:** each keeps its existing ability and gains one or two that suit its role, element and archetype. The new ones fill roles the lineup does not have (§10.3). The kept one stays first in the list (its priority when fighting freely, and what `ArenaMatch.ability(key)` and the older single-ability plans name), except for the two wall-raisers: Glacierback and Pebblewarden are melee creatures, and with the wall first they walled off their own foe every time it was ready (§10.5), so their walls now come last.
- **Texts:** every ability's text, kept or new, now says its element and power, its reach and area, how long it lasts and what it changes by how much. The costs are shown apart by the UI. Abilities the lineup shares (Flare Burst, Frostbite, Quake Stomp, Ember Rain, Undertow, Shell Up, Frost Field, Bramble Snare) kept their numbers, so the lineup plays as before; only their texts are new.
- **Stone Barrier and Boulder Toss** stay instant (no wind-up) for the 05 terrain timings. They gained texts and the `creature_active` tag.
- **Preferences and pace:** set for all 26, in the lineup's vocabulary (`DataSchema.PREFERENCES`; pace fast, medium or slow).

## 10.2 The 26

Costs read S/I/P plus points, as in `08-lineup.md`. Power is the strike's power (`ArenaFormula.damage`: power × attack / defence × element). A turn is 3 s.

### Ember

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Cindermole | Skirmisher, fast, 60 | **Flare Burst** (P6 S1): Throws a burst of sparks onto a spot up to 14 m away: Ember damage (power 30) to every foe within 4 m of it.<br>**Cinder Nip** (S5 P2): A hot nip at one foe within 5 m: Ember damage (power 20), and it smoulders for 2 turns (6 s), taking 2 Ember damage every second (12 more in all). | wounded, element edge | Rending bite: melee 3 m |
| Pyrestag | Artillery, slow, 52 | **Ember Rain** (P9 S4): Rains burning pitch on a spot up to 34 m away: Ember damage (power 24) to every foe within 6 m of it.<br>**Kindling Shot** (P6 S1): Flicks a burning ember at one foe within 22 m: Ember damage (power 18), and it burns for 3 turns (9 s), taking 1 Ember damage every second (9 more in all). | element edge, wounded | Lobbed glob: lob 40 m, 16 m/s, area 2 |
| Kilnback | Tank, slow, 106 | **Molten Rage** (S5): Its shell glows red for 2 turns (6 s): its bites hit 60% harder, but it is 10% easier to hit.<br>**Furnace Vent** (S5 P2): Vents its furnace in a blast around it: Ember damage (power 22) to every foe within 6 m of it, and they smoulder for 2 turns (6 s), taking 1 Ember damage every second (6 more). | nearest, threat | Fangs and claws: melee 4 m |

### Tide

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Tidewisp | Support, medium, 50 | **Soothing Mist** (P6 I2): A cool mist over a spot up to 16 m away: every ally within 6 m of it, itself included, heals 12 HP at once.<br>**Wellspring** (I5 P2): Pours clear water over one ally within 16 m, or itself: it recovers 12 Stamina, 12 Prowess and 8 Morale at once. | element edge, nearest | Flung spines: direct 18 m, 45 m/s |
| Shoalclaw | Tank, slow, 98 | **Undertow** (S4 P3): A dragging current at one foe within 8 m: Tide damage (power 30), and it moves 40% slower for 2 turns (6 s).<br>**Clamp** (S5 P2): Clamps one foe within 4 m in its claws: Tide damage (power 22); for 1 turn (3 s) it stops where it is, moves 60% slower and is 20% easier to hit. | nearest, threat | Fangs and claws: melee 4 m |
| Puddlefin | Support, slow, 55 | **Restoring Rain** (P9 I4): A warm shower over a spot up to 20 m away: every ally within 7 m of it, itself included, heals 15 HP at once.<br>**Drench** (P5 I2): Drenches one foe within 16 m: Tide damage (power 16), and for 2 turns (6 s) it is soaked: Volt abilities hurt it 30% more and Ember abilities 30% less. | element edge, nearest | Flung spines: direct 18 m, 45 m/s |

### Bloom

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Mossbound | Support, slow, 70 | **Verdant Mend** (P6 I1): Pours green sap into one ally within 14 m, or itself: it heals 16 HP at once.<br>**Sap Draw** (P6 S1): Sinks rootlets into one foe within 12 m: Bloom damage (power 24), and it drinks the sap to heal itself 6 HP. | wounded, nearest | Flung spines: direct 18 m, 45 m/s |
| Thornback | Controller, slow, 94 | **Bramble Snare** (P5 I2): Thorny brambles burst up in a 3 m square up to 16 m away for 3 turns (9 s): crossing it costs 2.6 times as much for either side, and a creature standing in it is 25% harder to see.<br>**Barbed Hide** (S5 P2): Bristles its thorns for 2 turns (6 s): bites and shots (kinetic) hurt it 20% less, and whatever hurts it takes 3 Bloom damage back (at most once a second). | nearest, threat | Fangs and claws: melee 4 m |
| Pollenpod | Artillery, slow, 68 | **Seed Barrage** (P6 S1): Sprays hard seeds over a spot up to 30 m away: Bloom damage (power 26) to every foe within 4 m of it.<br>**Drowsy Pollen** (P6 I1): Lobs a pod of heavy pollen onto a spot up to 24 m away: foes within 5 m of it grow drowsy for 2 turns (6 s), taking 40% longer between shots and moving 30% slower. | element edge, wounded | Seed scatter: lob 32 m, 16 m/s, 90 mrad, area 1 |

### Volt

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Sparkhound | Sweeper, fast, 50 | **Arc Lunge** (S5 P2): A lightning-quick lunge at one foe within 10 m: Volt damage (power 35).<br>**Run Down** (S5 I2): Runs down one foe within 14 m: Volt damage (power 20), and another 16 if the foe is on the move when it lands, so a fleeing or kiting foe takes both. | wounded, nearest | Rending bite: melee 3 m |
| Coilback | Artillery, slow, 54 | **Thunderhead** (P9 S4): Calls a crack of thunder down on a spot up to 30 m away: Volt damage (power 28) to every foe within 5 m of it.<br>**Storm Sentinel** (P8 I5): Charges its coils for 3 turns (9 s): every second a spark jumps to the nearest foe within 22 m of it for 2 Volt damage (up to 18 in all). It ends if it faints or is dispelled. | element edge, wounded | Storm shell: lob 42 m, 18 m/s, area 3 |
| Glintwing | Disruptor, medium, 50 | **Static Veil** (I5 P3): A cloud of static over a spot up to 20 m away: foes within 6 m of it aim 40% worse with their shots for 2 turns (6 s).<br>**Sapping Spark** (I5 P2): A draining spark at one foe within 18 m: Volt damage (power 14), and it loses 10 Prowess and 8 Instinct at once, so it has less to cast with. | casters, element edge | Spark darts: direct 24 m, 120 m/s, 4 mrad |
| Jolthorn | Tank, slow, 102 | **Charged Hide** (S4 P1): Charges its hide for 2 turns (6 s): 20% harder to hit, its bites hit 30% harder, and whatever hurts it takes a 3 Volt shock back (at most once a second).<br>**Horn Discharge** (S9 P4): Discharges its horns into the ground around it: Volt damage (power 26) to every foe within 6 m of it. | threat, nearest | Fangs and claws: melee 4 m |

### Stone

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Shellguard | Tank, slow, 98 | **Shell Up** (S5): Pulls into its shell for 2 turns (6 s): 30% harder to hit, and bites and shots (kinetic) hurt it 40% less.<br>**Interpose** (S5 P2): Covers one ally within 10 m, or itself, with its shell for 2 turns (6 s): bites and shots (kinetic) hurt it 35% less, and it is 10% harder to hit. | threat, nearest | Fangs and claws: melee 4 m |
| Ridgebuck | Controller, slow, 92 | **Boulder Toss** (S9 P4): Hurls a boulder onto a spot up to 12 m away, at once: it lands as a 2 m block that stops movement and sight until broken (30 damage, then rubble that is slow going for 2 turns); 8 Crush damage to anyone under it and 3 to anyone beside it.<br>**Ram Rush** (S9 I4): Charges one foe within 8 m horns first: Stone damage (power 30); it is knocked back, falling back for the rest of the turn, and loses 6 Morale. | nearest, element edge | Lobbed glob: lob 40 m, 16 m/s, area 2 |
| Pebblewarden | Tank, slow, 120 | **Crushing Lean** (S5 P2): Leans its whole weight on one foe within 5 m: Stone damage (power 26), and for 1 turn (3 s) it moves 20% slower and is 10% easier to hit.<br>**Steadfast Rumble** (I5 S2): A deep, steady rumble: every ally within 12 m of it, itself included, gains 10 Morale and 8 Stamina at once.<br>**Stone Barrier** (S5 P2): Raises a 12 m stone wall across a spot up to 12 m away, at once, for 3 turns (9 s): it stops movement, sight and shots until broken (20 damage), then leaves rubble. | nearest, threat | Fangs and claws: melee 4 m |
| Quarrymaw | Sweeper, slow, 81 | **Quake Stomp** (S9 P4): Stamps the ground: Stone damage (power 30) to every foe within 6 m of a spot up to 6 m away.<br>**Rock Hurl** (S6 P1): Tears up a rock and hurls it at one foe within 20 m: Stone damage (power 32). | nearest, element edge | Fangs and claws: melee 4 m |

### Gale

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Zephyrkit | Support, medium, 45 | **Tailwind** (I3 P2): A following wind over a spot up to 12 m away: allies within 8 m of it, itself included, move half again as fast (50% faster) for 2 turns (6 s).<br>**Lifting Breeze** (I5 P2): Lifts one ally within 16 m, or itself, on a warm breeze: every debuff on it ends at once, it gains 6 Morale and is 25% harder to hit for 1 turn (3 s). | casters, nearest | Flung spines: direct 18 m, 45 m/s |
| Squallbeak | Sweeper, fast, 55 | **Cyclone Dive** (S5 P2): A spinning dive onto one foe within 8 m: Gale damage (power 38).<br>**Reckless Rake** (S9 P4): Throws itself talons first at one foe within 4 m: heavy Gale damage (power 52), but it takes 8 damage itself from the impact. | wounded, nearest | Rending bite: melee 3 m |
| Driftmantle | Support, medium, 60 | **Haze Screen** (I5 P2): Stirs up haze over a spot up to 10 m away: allies within 6 m of it, itself included, are 40% harder to see and 15% harder to hit for 2 turns (6 s).<br>**Lull** (I5 P2): Lets the wind die over a spot up to 16 m away: foes within 6 m of it take 25% longer between shots and 40% longer to recover their abilities for 2 turns (6 s). | casters, nearest | Flung spines: direct 18 m, 45 m/s |

### Frost

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Rimefang | Sweeper, fast, 64 | **Frostbite** (S5 P2): A freezing bite at one foe within 6 m: Frost damage (power 30), and it moves 40% slower for 2 turns (6 s).<br>**Hunting Call** (I5 P2): Howls the pack on: it and every ally within 12 m of it aim 20% truer and run 20% faster for 2 turns (6 s). | wounded, nearest | Rending bite: melee 3 m |
| Glacierback | Tank, slow, 120 | **Glacial Slam** (S5 P2): Slams its icy bulk down: Frost damage (power 24) to every foe within 6 m of it, and they move 30% slower for 2 turns (6 s).<br>**Ice Wall** (P5 S3): Raises an 8 m wall of ice across a spot up to 14 m away for 3 turns (9 s): nothing walks through it until it breaks (15 damage), but it hides nothing. | nearest, threat | Fangs and claws: melee 4 m |
| Hoarmite | Controller, medium, 68 | **Frost Field** (P5 I2): Coats a 4 m square up to 18 m away in rime for 3 turns (9 s): crossing it costs 2.2 times as much for every creature, of either side.<br>**Brittle Frost** (P5 I2): Spits brittle frost on one foe within 18 m: Frost damage (power 16), and for 2 turns (6 s) bites and shots (kinetic) hurt it 25% more. | element edge, nearest | Spine barrage: direct 24 m, 60 m/s |

### Shade

| Creature | Role, pace, HP | Abilities (cost): what each does | Prefers | Weapon |
|---|---|---|---|---|
| Duskprowl | Sweeper, fast, 74 | **Shadow Pounce** (S8 I4): Leaps out of the dark onto one foe within 6 m: heavy Shade damage (power 48).<br>**Shadowmeld** (I5): Melts into the shadows for 2 turns (6 s): 50% harder to see, 15% harder to hit, and it runs 25% faster to close for a pounce. | wounded, casters | Rending bite: melee 3 m |
| Gloomcap | Disruptor, medium, 72 | **Blinding Spores** (I5 P3): A puff of dark spores over a spot up to 20 m away: foes within 5 m of it see half as far and aim 30% worse for 2 turns (6 s).<br>**Rot Spores** (P6 S1): Bursts a cloud of rotting spores over a spot up to 18 m away: foes within 5 m of it lose 4 Morale at once and take 2 Shade damage every second for 2 turns (12 in all). | casters, nearest | Drifting spores: direct 18 m, 18 m/s, 120 mrad |
| Murkveil | Support, medium, 50 | **Nightcloak** (I4 P1): Wraps one ally within 16 m, or itself, in shadow for 2 turns (6 s): 50% harder to see and 20% harder to hit.<br>**Gloom Brand** (I5 P2): Brands one foe within 20 m with a mark of gloom for 2 turns (6 s): it is 40% easier to see, 20% easier to hit, and Shade abilities hurt it 25% more. | casters, wounded | Flung spines: direct 18 m, 45 m/s |

## 10.3 Roles the lineup lacked

Every new ability is built from the existing effect ops; no sim code was added.

| Mechanic | Who | Built from |
|---|---|---|
| **Burn and rot** (damage over time) | Cindermole's Cinder Nip, Pyrestag's Kindling Shot, Kilnback's Furnace Vent, Gloomcap's Rot Spores | a debuff bundle with a `damage` effect `when: every`, `every_s: 1` (as Numbing Chill) |
| **Retaliation** (whatever hurts it is hurt back) | Thornback's Barbed Hide, Jolthorn's Charged Hide | a buff with a `damage` effect `when: damaged` on the `other` party, `cooldown_s: 1`. Hooks fire only at depth 0, so two retaliators cannot ping-pong |
| **Turret field** | Coilback's Storm Sentinel | a held `field` (dispellable by Unweave and Clearing Squall) whose `damage` effect ticks every second on `enemies within 22, max 1`: the nearest foe |
| **Drain** (strike and heal itself) | Mossbound's Sap Draw | a strike plus `apply_bundle` of a heal on the `source` (as Ebb Strike's pivot) |
| **Recoil** (a big hit that hurts the user) | Squallbeak's Reckless Rake | a strike plus `apply_bundle` of `damage` on the `source` |
| **Pursuit** (more on a moving foe) | Sparkhound's Run Down | a second strike with `condition: {moving: true}`, read on the struck creature |
| **Pool drain** | Glintwing's Sapping Spark | `pool_flow` of −10 Prowess and −8 Instinct on the foe |
| **Pool restore** (a battery) | Tidewisp's Wellspring, Pebblewarden's Steadfast Rumble | `pool_flow` of Stamina, Prowess and Morale on allies |
| **Cleanse** | Zephyrkit's Lifting Breeze | `dispel` of `debuff` on an ally (as Sap Bloom), plus evasion |
| **Bodyguard** | Shellguard's Interpose | a kinetic-resist buff on one ally |
| **Element setup** (a soaked or branded foe) | Puddlefin's Drench (Volt hurts 30 % more, Ember 30 % less), Murkveil's Gloom Brand (Shade hurts 25 % more, seen and hit more easily) | `defense.resist_pct.<element>` modifies on a foe, which the strike formula reads |
| **Armour break** | Hoarmite's Brittle Frost | `defense.resist_pct.kinetic` −25 on a foe, so every bite and shot hurts more |
| **Knock-back** | Ridgebuck's Ram Rush | a strike, a `fall_back` order and −6 Morale on one foe (Rout Gale's single-target cousin) |
| **Grapple** | Shoalclaw's Clamp | a strike, a `hold` order and slow plus −20 % evasion for 1 turn |
| **Ability slow** | Driftmantle's Lull | `ability.activation.cooldown_s` +40 % and `weapon.modes.*.cooldown_ticks` +25 % on foes in an area |
| **Area drowse** | Pollenpod's Drowsy Pollen | the shot-cooldown and speed half of Drowse Dart, on an area, without the hold |
| **Pack call** | Rimefang's Hunting Call | an `aim_self` burst on allies: accuracy and run speed |
| **Ranged option for a brawler** | Quarrymaw's Rock Hurl | a 20 m Stone strike |
| **Point-blank bursts** | Jolthorn's Horn Discharge, Glacierback's Glacial Slam, Kilnback's Furnace Vent | `aim_self` point abilities on enemies: the AI uses them when a foe is within the radius |

How the AI uses them is the lineup's `_free_use` (`08-lineup.md` §8.4); no rule was added. An ally-aimed ability with no heal in it (Wellspring, Interpose, Lifting Breeze) goes on the most hurt ally, or on the creature itself when a foe is within 18 m.

## 10.4 Projectiles

Four of the 26 got a body with a projectile weapon of their own, picked so that the weapon matches the creature's style (doc 07: slow lobs and drifting puffs reward dodging and reading movement; fast bolts reward aim):

| Creature | Body | Weapon | Plays as |
|---|---|---|---|
| Glintwing | `body_sparker` (cruise) | Spark darts: 24 m, 2 shots, 120 m/s direct, 4 mrad, accuracy 0.85, 5 damage | a fast, precise bolt: hits what it aims at, Glintwing's Prowess 5 and training 4 pay off |
| Gloomcap | `body_sporer` (cruise) | Drifting spores: 16 m, 4 shots, 12 m/s direct, 120 mrad, 4 damage | a slow, wide puff a moving foe walks out of; a standing one eats all four |
| Coilback | `body_mortar` (heavy) | Storm shell: 42 m (min 8), one 18 m/s lob, area 3, 14 damage | a heavy mortar: a foe that keeps moving is rarely under the shell when it lands |
| Pollenpod | `body_seeder` (heavy) | Seed scatter: 32 m (min 6), 4 lobs at 16 m/s, 90 mrad, area 1, 4 damage | a scattered spread that punishes clumps and slow creatures |

The other 22 keep their bodies' weapons (fangs and the rending bite in melee; flung spines at 45 m/s direct; the spine barrage at 60 m/s; the lobbed glob at 16 m/s), which already carry the doc 07 fields since sw-l1su.67.

## 10.5 Tuning

Runner: `hx arena tourney --mode pool --pool all --seeds 30 --matches 30` (900 random-lineup 2v2 matches, all 54 creatures, about 190 fielded matches per creature), then `--mode teams --seeds 30` (1080 matches) for the lineup's team sheets. Run folders are in `harness/data/arena/` (not in git).

**Reading the pool numbers.** A creature's rate is over the matches it took the field in. The losing side fields more of its six than the winner, so the median creature sits near 0.47, not 0.50; and at about 190 fielded matches one standard error is 0.036, so a creature that is truly at the median lands outside 45-55 % about one time in five. The spread (the standard deviation across the 54) is the steadier measure.

### Pool rounds (2v2, 900 matches each)

| Round | Inside 45-55 % | Median | Range | SD | The 26 | The 28 | Turns median (P10-P90) | Over 50 turns |
|---|---|---|---|---|---|---|---|---|
| before (HEAD) | 20/54 | 0.466 | 0.35 (Glacierback) - 0.70 (Duskvolley) | 0.081 | 0.35-0.57 | 0.37-0.70 | 30.0 (21-45) | 0.063 |
| 1 abilities | 21/54 | 0.463 | 0.36 (Thornback) - 0.67 (Duskvolley) | 0.081 | 0.36-0.67 | 0.37-0.67 | 29.0 (20-44) | 0.051 |
| 2 HP and outliers | 26/54 | 0.475 | 0.34 (Duskprowl) - 0.65 (Pyrestag) | 0.077 | 0.34-0.65 | 0.38-0.64 | 30.0 (20-47) | 0.076 |
| 3 second step | 18/54 | 0.478 | 0.33 (Pebblewarden) - 0.65 (Pyrestag) | 0.072 | 0.33-0.65 | 0.40-0.62 | 30.0 (21-48) | 0.074 |
| 4 walls last | 21/54 | 0.468 | 0.35 (Duskprowl) - 0.66 (Solarhorn) | 0.072 | 0.35-0.60 | 0.39-0.66 | 31.0 (21-48) | 0.076 |
| 5 the low three | 28/54 | 0.477 | 0.37 (Glacierback) - 0.66 (Gloamshell) | 0.069 | 0.37-0.63 | 0.37-0.66 | 30.0 (22-49) | 0.092 |
| 6 slow melee | 27/54 | 0.469 | 0.35 (Glacierback) - 0.67 (Pyrestag) | 0.067 | 0.35-0.67 | 0.40-0.64 | 31.0 (22-52) | 0.112 |
| 7 cheaper bursts (final) | 27/54 | 0.472 | 0.37 (Thornback) - 0.64 (Bloomwarden) | 0.067 | 0.37-0.57 | 0.39-0.64 | 32.0 (22-51) | 0.103 |

What each round changed:

1. **Abilities** (§10.2 as designed). Pyrestag (0.67), Sparkhound and Mossbound (0.59) rose with their new abilities; the slow melee stayed low.
2. **HP and outliers.** More HP for the slow and the weak of the 26 (Thornback, Glacierback, Pebblewarden, Kilnback, Jolthorn, Shellguard, Ridgebuck, Duskprowl, Gloomcap, Hoarmite, Rimefang, Pollenpod); Kindling Shot's burn 2 to 1 a second, Run Down's bonus 24 to 16, Verdant Mend 25 on 3 s to 20 on 6 s, Gloomcap's spores 3 to 4 damage; the lineup's high ones lose HP or attack and its low ones gain HP (`08-lineup.md` §8.6a).
3. **A second step** for those still low; Pyrestag and Sparkhound down.
4. **Walls last.** Pebblewarden fell to 0.33 with Stone Barrier first: a melee creature walled off its own foe every 3 s. Pebblewarden and Glacierback now try their strikes first and their walls last. Shadow Pounce power 42 to 48, Kindling Shot's reach 30 to 22 m.
5. **The three that stayed low** (Glacierback, Pebblewarden, Duskprowl) and the Frost creatures up; Sap Draw heals 6 (was 10).
6. **Slow melee up again,** Coilback down; Verdant Mend heals 16; Gloomcap's spores fly at 18 m/s (were 12) to 18 m.
7. **The point-blank bursts cheaper.** Glacial Slam and Furnace Vent cost S5 P2 (were S9 P4), so the slow tanks keep the Stamina to close in; Pyrestag, Duskvolley, Stormquill, Blazerunner down. This is the final pool run. (After it, Crushing Lean's reach went from 4 to 5 m so that a creature fighting at its fangs' 4 m reach can use it.)

**Result, the 26.** From 0.35-0.57 to 0.37-0.57, and from 9 of 26 inside 45-55 % to 16; their spread from 0.058 to 0.051. The low end is still the slow melee: Thornback 0.37, Kilnback 0.40, Shoalclaw 0.41, Glacierback 0.42, Pebblewarden 0.43. Glacierback did not move with HP alone (90 to 130 HP left it at 0.35 to 0.37); only making Glacial Slam cheap did (0.42).

**The 26, before → after** (pool win rate, lowest after first): Thornback 0.36 → 0.37; Kilnback 0.43 → 0.40; Shoalclaw 0.44 → 0.41; Glacierback 0.35 → 0.42; Pebblewarden 0.37 → 0.43; Duskprowl 0.41 → 0.44; Hoarmite 0.43 → 0.45; Quarrymaw 0.36 → 0.45; Rimefang 0.52 → 0.45; Tidewisp 0.47 → 0.45; Jolthorn 0.42 → 0.45; Zephyrkit 0.42 → 0.45; Murkveil 0.43 → 0.45; Driftmantle 0.50 → 0.46; Puddlefin 0.43 → 0.47; Squallbeak 0.45 → 0.47; Shellguard 0.40 → 0.48; Ridgebuck 0.44 → 0.48; Pollenpod 0.49 → 0.49; Gloomcap 0.44 → 0.51; Mossbound 0.53 → 0.53; Glintwing 0.46 → 0.53; Sparkhound 0.50 → 0.54; Cindermole 0.57 → 0.55; Pyrestag 0.56 → 0.57; Coilback 0.47 → 0.57.

**Result, all 54.** SD 0.081 to 0.067, range 0.35-0.70 to 0.37-0.64, inside 45-55 % 20 to 27 of 54. None is more than 0.17 from the median (was 0.23). High: Bloomwarden 0.64, Gloamshell 0.64, Duskvolley 0.63, Blazerunner 0.61. Low: Thornback 0.37, Lurebloom 0.39, Kilnback, Flickerfrost and Hushclaw 0.40.

### The lineup's team matrix (2v2, 30 seeds, 1080 matches each)

Before is the sw-l1su.72 confirmation run (`09-tournament-workshop.md` §9.4); after is this bead's final data. The row team's win rate against the column team.

| | A | B | C | D | E | F | Field before | Field after |
|---|---|---|---|---|---|---|---|---|
| A Inversion | .50 | .64 | .55 | .32 | .12 | .31 | .357 | .387 |
| B Gale | .36 | .50 | .95 | .41 | .40 | .60 | .515 | .543 |
| C Hybrid | .45 | .05 | .50 | .45 | .12 | .23 | .172 | .260 |
| D Balance | .68 | .59 | .55 | .50 | .05 | .65 | .393 | .505 |
| E Weather | .88 | .60 | .88 | .95 | .50 | .95 | .922 | .853 |
| F Bastion | .69 | .40 | .77 | .35 | .05 | .50 | .642 | .452 |

- **Better:** every team but B is closer to 0.50 against the field; the mean distance from 0.50 fell from 0.19 to 0.13. Team E is still far too strong (0.85, sw-l1su.76) and C too weak (0.26, sw-l1su.78), but both moved the right way.
- **The §7 pairs:** Bastion vs Balance is now 0.35 (target 0.35-0.45, was 1.00: met); Gale vs Balance 0.41 (met, was 0.55); Balance vs Inversion 0.68 (target 0.50-0.60, was 0.77: closer); Inversion vs Gale 0.64 (unchanged, missed); Bastion vs Gale 0.40 (target 0.55-0.65, was 0.45: further off).
- **Length:** median 31 turns (P10-P90 21-50; was 31.5, 22-48), 2.3 % at the turn limit (2.8 %), 9.0 % over 50 turns (8.2 %). Side 1 won 50.3 %.
- **Landing-window kills** of voluntary switch-ins 2.8 % (was 3.1 %; target 8-15 %, sw-l1su.79): the extra HP makes a fresh lander harder to kill.

### What is still off

- **The slow melee** of the 26 (Thornback, Kilnback, Shoalclaw) and of the lineup (Lurebloom, Bouldergrudge, Cragbulk) sit at 0.37 to 0.44. HP alone barely moves them: they are kited. Levers left: a gap-closer for each (a short dash in their strike), or a pace-aware AI that does not chase a faster foe.
- **The healers and the long-range artillery** of the lineup (Bloomwarden, Gloamshell, Duskvolley) stay near 0.62 after HP and attack cuts; their power is in their abilities (heals, Undertime, Night Barrage), which this bead left alone to keep the lineup's design.
- **HP inflation:** the weak were raised more than the strong were cut, so matches run a little longer (over 50 turns 6.3 % to 10.3 % in the pool).
- **Noise:** with 190 fielded matches a creature, the last 5 points cannot be tuned out of the pool; a 3000-match run would be needed to see them.

## 10.6 Tests

- `tests/api/test_arena_lineup.gd`: every one of the 54 enters a battle with all its abilities in template order, and each ability of each creature is ordered once and used (`test_each_ability_can_be_used`, about a minute); the first 26 have a pace, preferences and two or three abilities with full texts and 0.3 to 1.0 s wind-ups (`test_the_first_26_have_the_lineup_depth`); retaliation, the coil field, the draining strike and recoil act (`test_retaliation_sparks_drain_and_recoil`). The check that a creature without preferences keeps the older targeting rule was dropped: no creature in the package lacks them now (the code path stays for mods).
- `tests/api/test_arena_abilities.gd`: every creature has two or three abilities and preferences (it asserted one ability for the first 26).
- `tests/api/test_arena_judgement.gd`: Glacierback's abilities are Glacial Slam, Ice Wall, then the maneuver and evolution.
- `tests/sim/test_arena_package.gd`: the template count.
- `tests/sim/test_projectiles.gd`: the spine barrage and the lobbed glob are tested on Hoarmite and Pyrestag (Glintwing and Coilback have weapons of their own now).
- `tests/presentation/test_creature_arena.gd`: Cindermole's recruit card lists two abilities.
- `tests/api/test_arena_tournament.gd`: HP left at 40 % is checked to within a point (Lurebloom's new HP does not divide evenly).
