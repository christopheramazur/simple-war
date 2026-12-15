# 13 · The move library, five new elements, learning and loadouts (sw-l1su.99)

The owner asked for "50-60 moves per type, split between damaging and abilities, based on typical anime style abilities". This chapter covers what was built: five new elements, a library of 58 real moves for each of the thirteen elements (754 in all), a learnable list on every creature, a battle loadout, ten new creatures, and the balance check.

Everything here is package data in `data/packages/arena/` (AGENTS.md §5). A player could set up any of it in the editor for a skirmish: the moves are ordinary `ability` templates with `bundle` templates, the same kind as every creature's own abilities (02 §2.5, 08 §8.6), and not the inert `move` kind that only names a creature's attack in team preview.

## 13.1 Where it lives

| What | Where |
|---|---|
| The generator (tables, texts, costs, names) | `harness/tools/arena_moves/gen_arena_moves.py` (run from the repo root: `python harness/tools/arena_moves/gen_arena_moves.py`; deterministic) |
| One library per element | `data/packages/arena/defs/moves_<element>.json` (58 abilities and their bundles each) |
| Terrain the library places | `data/packages/arena/defs/moves_terrain.json` (eight hazards and three walls, new features) |
| The ten new creatures, and their team-preview move names | `data/packages/arena/defs/roster_new_types.json` |
| The new elements, their texts and chart rows | `data/packages/arena/defs/elements.json` (hand edited) |
| Each creature's `learnable` list | patched into `creatures.json`, `terrain.json`, `roster.json`, `lineup.json` by the generator |
| Colours and badges | `CreaturePortrait.ELEMENT_COLORS` (`creature_portrait.gd`); `ElementBadge.draw_icon` draws Alloy as a nut, Blight a drop, Dream an eye, Brawn a burst, Dawn a sun (`element_badge.gd`) |

Hand edits to the generated files are lost on the next run; change the tables in the generator. The generated tables in §13.6 are rewritten by the generator between its markers.

## 13.2 The five new elements

The first eight (Ember, Tide, Bloom, Volt, Stone, Gale, Frost, Shade) lacked five classic roles of anime battles: the armoured metal fighter, the poisoner, the psychic, the martial artist and the holy light-bearer. The new elements fill them, with original names:

| Element | Id | Colour | Role in the cast | Strong against | Resisted by |
|---|---|---|---|---|---|
| **Alloy** | `alloy` | `8fa3b5` steel blue | Armour, plating, blades; walls of iron and caltrops | Frost, Stone | Ember, Tide, Alloy |
| **Blight** | `blight` | `b04a8c` venom magenta | Venom, rot, lasting harm; mires | Bloom, Tide | Stone, Blight; Alloy is immune (0) |
| **Dream** | `dream` | `d58fd6` lilac | Illusion, sleep, the mind; mirages that hide | Brawn, Blight | Alloy, Dream |
| **Brawn** | `brawn` | `a0462e` brick | Martial arts, raw force, fighting spirit | Stone, Alloy, Shade | Gale, Dream, Blight |
| **Dawn** | `dawn` | `f2dc8a` pale gold | Radiance, holy light, glare; walls of light | Shade, Blight | Ember, Dawn |

What the first eight gained against them (the rule of 04 §4.1 still holds: only 0, ½ and 2×; every attacker has at least two strong entries and one resisted; every element is hit for 2× by someone and resisted by someone):

- Ember melts Alloy (2×). Bloom is resisted by Blight and Alloy. Stone smothers Blight (2×) and is resisted by Brawn. Gale outmanoeuvres Brawn (2×) and is resisted by Alloy. Frost is resisted by Alloy.
- Shade eats Dream and Dawn (2× each: the dark swallows the mind and the light). Its text now reads "Strong against Volt, Frost, Dream and Dawn."

The full 13 × 13 chart is generated in §13.6.

## 13.3 The kit: 58 moves per element, 29 damaging and 29 other

Every element has the same 58 kinds of move, each in its own element, its own name and its own words: a library is a kit read through an element. This keeps the costs and power tiers consistent across elements, and the chart and the creature's stats are what make an Ember Lance differ from a Frost Lance. Names come from twelve words per element (Cinder, Kiln, Pyre… for Ember; Gilded, Chrome, Rivet… for Alloy) over a pattern per kind ("{w} Lance", "Hundred {w} Strikes", "Lingering {w}"…). A block list of move names from other creature-battle games keeps the names original; no name repeats an existing ability, move or creature name.

**Damaging (29):** jab, dart, strike, bolt (quick single hits at rising power and range); burst and nova (areas at a point and round itself); barrage and flurry (multi-hit: several strikes in one bundle); hunt (more damage on a wounded foe); finale (a strike that also leaves a lasting burn); siphon (drains, healing itself); linger (lasting harm each second with the element's own rider, below); sunder, mark, stagger, hobble, dread, fatigue (a hit plus a debuff: armour, being found, accuracy, speed, Morale, Stamina); crusher (the heaviest melee strike); lance (a long-range beam); cataclysm (the strong area finisher); reckless (big hit, recoil on itself); cannon (the charge-up beam: 1.0 s wind-up, lost if it is hit while charging, power 58); rush (a strike that also speeds it up); requiem (one charge a battle, power 54: the desperation move a creature fighting freely saves until it is under 40% HP); cleave (a spin round itself); needle (a 40 m sniping shot, lost if hit while aiming); domain (a damaging field that lasts); meteor (a strike that also leaves the element's hazard where it lands).

**Other (29):** wrath (attack up), guard (defence up), stride (speed), sidestep (evasion), focus (accuracy and range), ward (resist its counters), gathering (a charge-up: Prowess back and attack up), frenzy (attack up, defence down), bastion (a wall of defence round allies), counter (damage reflected when it is hit), renewal (regeneration), mend (an ally healed), sanctuary (allies healed round it), cleanse (an ally's debuffs removed), aegis (a shield that soaks damage), rally (Morale to allies), refresh (Stamina to allies), challenge (taunt: foes round it must attack it), roar (Morale off foes round it), drag (a foe slowed and pulled off its order), haze (a foe's accuracy cut), bind (a foe held in place), curse (its healing cut, harm each second), unmaking (an ally's or a foe's bundles dispelled: the "breaker"), hex (a foe's abilities slowed), cloak (it hides), tempo (allies recover abilities faster), season (the element's weather, a field round it for its allies and against its foes), ground (a wall, "{w} Rampart", for elements with a wall feature; a landing trap, "{w} Snarefield", that places the element's hazard on the foe's landing ground, for the rest).

**Linger riders** (each element's lasting-harm move adds its own twist): Ember burns (bites and shots 10% softer), Tide soaks (Volt hurts 20% more), Bloom roots (15% slower), Volt jolts (25% longer between shots), Stone grits (10% easier to hit), Gale buffets (aim 15% worse), Frost chills (25% slower), Shade drains Morale (6 at once), Alloy embeds shrapnel (kinetic hurts 15% more), Blight's venom is simply the strongest damage over time (3 a second), Dream dazes (aim 20% worse), Brawn bruises (+1 damage from every hit), Dawn makes it glow (30% easier to see, 10% easier to hit).

Every `text` starts with the element's name and says the move's power, area, duration and what it changes by how much, as sw-l1su.86 asked of all arena texts. Everything uses ops the sim already runs: `strike`, `modify`, `damage`, `heal`, `pool_flow`, `apply_bundle`, `order`, `place_terrain` and `dispel`, with `when`, `charges`, `lose_on` and conditions such as `hp_below_pct`. No sim change was needed for the moves themselves.

## 13.4 Costs and power tiers

The tiers are 02 §2.3 as tuned in 08 §8.6 (sw-l1su.70): Stamina pays for strikes, Prowess for casts, Instinct for reading and tricks. A move costs only the creature's own SIMPL pools, never handler energy.

| Tier | Points | Example costs | Wind-up | Cooldown | Power (strike) |
|---|---|---|---|---|---|
| Light | 5 | Stamina 5, Prowess 5, Instinct 5 | 0.3-0.4 s | 3-6 s | 22-28 |
| Standard | 7 | S5 P2, P6 S1, P5 I2, I5 P2, S5 I2, I5 S2 | 0.3-1.0 s | 3-9 s | 14-36 (9-11 a hit for multi-hits; the one-charge requiem 54) |
| Strong | 13 | S9 P4, P9 S4, P8 I5, P9 I4, S8 I5 | 0.3-1.0 s | 6-24 s | 28-58 |

Power 30 is about 37 HP against an even match-up (power × attack / defence × chart, × 1.25 same-element), so a strong move takes a third to a half of an average creature. Self-centred moves (nova, cleave, challenge, roar, sanctuary, bastion, season, domain…) have 3 m of reach so a creature moving during the wind-up does not fizzle its own burst.

## 13.5 Learning and loadouts

- **`learnable`** (creature field, `list:ref:ability`, at most `DataSchema.LEARNABLE_MAX` = 12, no duplicates, none already in `abilities`): every creature learns twelve library moves of its own element. Its role picks the kinds: the first eight of its role's sixteen kinds always, then four of the other eight chosen by a hash of the creature's ID, so two creatures of one element and role still differ (generator `ROLE_KINDS`).
- **The default loadout** is the creature's own `abilities` list (2-3 moves). A battle with no loadout spawns exactly what it spawned before: the learnable abilities are compiled onto the squad template (`ArenaCreatures.compile`) but listed in `BattleRules.sq_learn_only`, and `Abilities.spawn_for` skips them when the loadout is empty. Battles and tournaments are unchanged unless a loadout is chosen.
- **A loadout** (bead sw-l1su.19) is 1 to `DataSchema.LOADOUT_MAX` = 4 ability IDs from `BattleCatalog.arena().learnable(id)` (its own abilities, then its learnable list), no duplicates. The archetype's maneuver and Legend evolution always come along.
  - API: `ArenaMatch.set_loadout(key, ids) -> String` (an error, or "" when set; only before the first turn; an empty list goes back to the default; the match restarts so the battle has it), `ArenaMatch.loadout(key)`, `BattleCatalog.arena().learnable(id)`. `abilities(key)` lists the loadout.
  - Workshop: a scenario squad may carry `"loadout": [ids]`; `WorkshopRun` checks it with `Abilities.loadout_error` (error `<squad>.loadout: why`) and `ScenarioBuilder.place` passes it to `BattleSetup.spawn_squad`. `ArenaMatch.scenario()` writes it, so a match with loadouts replays.
- **The AI picks a loadout (sw-l1su.104).** `ArenaAI.pick_loadout(creature, foe sheet, active, format)` scores each learnable move for the creature's role and the foe's public sheet and takes the best four, greedily, each further move of one class worth less (`repeat_pm`). Classes: damage, buff, support, control, breaker, field, ground (a library move's class comes from its kind, the doctrine's `loadout.classes`; a creature's own ability is read from its tags and bundle). A damaging move is worth its strike power over 30, times its mean chart multiplier against the foe sheet (1.25 for its own element), weighed by its cooldown; charge-ups lost if hit, one-charge moves and an artillery creature's melee moves count for less; its own abilities count 1.3 times. The picked four go in order: the creature's own abilities first, in its designer's order (with library moves first, Hushclaw stopped casting Unweave, the move its kit is built around), then library moves in the doctrine's cast order (field, support, control, breaker, ground, damage, buff): fighting freely uses the first move in order that has a use, one a turn, so the conditional calls come first, then damage when a foe is in its reach, and self-buffs (which always have a use) last, while the creature closes in. With buffs before damage (the first order tried) a creature with two buffs never struck: library strikes were used 0.0 times per fielded creature. `ArenaMatch.prepare_ai(player, mode, leads)` sets it for a side before turn 1; the arena screen does it for the AI side. Numbers: `data/packages/arena/defs/handler_ai.json`.
- **The tournament** takes `--loadouts default|ai|random` (random: four drawn from each creature's learnable list by the seed) and reports each move's and each kind's win rate, uses per fielded creature and the moves never used (`hx arena report`). Numbers in §13.7.
- Not yet: the recruit window does not show the learnable list or let a player pick a loadout (sw-l1su.103).

## 13.6 The tables

<!-- moves:begin -->
<!-- generated by harness/tools/arena_moves/gen_arena_moves.py: do not edit by hand -->

### The chart (the row attacks the column; blank is 1×)

| Attack → | Ember | Tide | Bloom | Volt | Stone | Gale | Frost | Shade | Alloy | Blight | Dream | Brawn | Dawn |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Ember |  | **2×** | **2×** | ½ | ½ |  | **2×** |  | **2×** |  |  |  |  |
| Tide | ½ |  | ½ | **2×** | **2×** |  | ½ |  |  |  |  |  |  |
| Bloom | ½ | **2×** |  | **2×** | ½ | ½ |  |  | ½ | ½ |  |  |  |
| Volt | **2×** | ½ | ½ |  | **2×** | **2×** |  |  |  |  |  |  |  |
| Stone | **2×** | ½ | **2×** | ½ |  | ½ | **2×** |  |  | **2×** |  | ½ |  |
| Gale |  |  | **2×** | ½ | ½ |  |  | **2×** | ½ |  |  | **2×** |  |
| Frost | ½ |  | **2×** |  |  | **2×** | ½ |  | ½ |  |  |  |  |
| Shade |  |  |  | **2×** |  | ½ | **2×** | ½ |  |  | **2×** |  | **2×** |
| Alloy | ½ | ½ |  |  | **2×** |  | **2×** |  | ½ |  |  |  |  |
| Blight |  | **2×** | **2×** |  | ½ |  |  |  | 0 | ½ |  |  |  |
| Dream |  |  |  |  |  |  |  |  | ½ | **2×** | ½ | **2×** |  |
| Brawn |  |  |  |  | **2×** | ½ |  | **2×** | **2×** | ½ | ½ |  |  |
| Dawn | ½ |  |  |  |  |  |  | **2×** |  | **2×** |  |  | ½ |

### The kit (every element has all 58, in its own element)

| # | Kind | Class | Tier | Cost | Wind-up, cooldown | Ember's version says |
|---|---|---|---|---|---|---|
| 1 | jab | damage | light | S5 | 0.3 s, 3 s | A lightning-quick strike of fire at one foe within 6 m that winds up in only 0.3 s, so it lands first: Ember damage (power 28). |
| 2 | dart | damage | light | P5 | 0.4 s, 3 s | Flicks a fast dart of fire at one foe within 16 m: Ember damage (power 22). |
| 3 | strike | damage | standard | S5 P2 | 0.4 s, 3 s | A full-bodied blow wrapped in fire at one foe within 6 m: Ember damage (power 36). |
| 4 | bolt | damage | standard | P6 S1 | 0.5 s, 3 s | Fires a bolt of fire at one foe within 20 m: Ember damage (power 30). |
| 5 | burst | damage | standard | P6 S1 | 0.5 s, 3 s | Bursts fire over a spot up to 18 m away: Ember damage (power 22) to every foe within 5 m of it. |
| 6 | nova | damage | standard | S5 P2 | 0.5 s, 6 s | Erupts fire from its own body: Ember damage (power 26) to every foe within 6 m of it. |
| 7 | barrage | damage | standard | P6 S1 | 0.5 s, 3 s | Looses a barrage of three fire shots at one foe within 18 m: three hits of Ember damage (power 11 each, 33 in all). |
| 8 | flurry | damage | standard | S5 P2 | 0.3 s, 3 s | A blurring flurry of four fire-charged blows at one foe within 5 m: four hits of Ember damage (power 9 each, 36 in all). |
| 9 | hunt | damage | standard | S5 I2 | 0.3 s, 3 s | Runs down one foe within 14 m: Ember damage (power 22), and another 16 if the foe is on the move when it lands, so a fleeing or kiting foe takes both. |
| 10 | finale | damage | standard | S5 I2 | 0.4 s, 3 s | A finishing blow at one foe within 8 m: Ember damage (power 24), and another 22 if it was already under half HP. |
| 11 | siphon | damage | standard | P6 S1 | 0.5 s, 3 s | Draws the strength out of one foe within 12 m: Ember damage (power 24), and it heals itself 8 HP. |
| 12 | linger | damage | standard | P5 I2 | 0.5 s, 6 s | Strikes one foe within 16 m with clinging fire: Ember damage (power 16), and it burns for 6 s: 2 Ember damage every second that always lands (12 in all), and its bites and shots hit 10% softer. Ember creatures cannot burn; wet ground and rain put it out. |
| 13 | sunder | damage | standard | S5 P2 | 0.4 s, 6 s | Cracks the guard of one foe within 8 m: Ember damage (power 20), and for 2 turns (6 s) bites and shots (kinetic) hurt it 20% more. |
| 14 | mark | damage | standard | P5 I2 | 0.5 s, 6 s | Brands one foe within 20 m with a mark of fire: Ember damage (power 16), and for 2 turns (6 s) Ember abilities hurt it 25% more. |
| 15 | stagger | damage | standard | S5 P2 | 0.4 s, 6 s | A ringing blow of fire at one foe within 5 m: Ember damage (power 20), and it reels for 1.5 s: it stops where it is, moves 70% slower and shoots at 40% of its rate (two and a half times the wait). |
| 16 | hobble | damage | standard | P6 S1 | 0.5 s, 6 s | A crippling shot of fire at one foe within 20 m: Ember damage (power 18), and it moves 30% slower for 2 turns (6 s). |
| 17 | dread | damage | standard | I5 P2 | 0.4 s, 6 s | A terrifying flash of fire at one foe within 14 m: Ember damage (power 18), and it loses 12 Morale at once. |
| 18 | fatigue | damage | standard | I5 P2 | 0.4 s, 6 s | A draining touch of fire at one foe within 16 m: Ember damage (power 14), and it loses 10 Stamina and 8 Prowess at once, so it has less to strike and cast with. |
| 19 | crusher | damage | strong | S9 P4 | 0.6 s, 6 s | A crushing two-limbed blow of fire at one foe within 5 m: heavy Ember damage (power 48), and it knocks the foe 3 m back (less for a big one; a braced foe stands). |
| 20 | lance | damage | strong | P9 S4 | 0.8 s, 6 s | Focuses a lance-straight beam of fire on one foe within 28 m: heavy Ember damage (power 40). |
| 21 | cataclysm | damage | strong | P9 S4 | 0.9 s, 6 s | Brings down a storm of fire on a spot up to 30 m away: Ember damage (power 25) to every foe within 7 m of it. |
| 22 | reckless | damage | strong | S9 P4 | 0.4 s, 6 s | Hurls its whole body, wreathed in fire, at one foe within 5 m: very heavy Ember damage (power 56), but it takes 9 damage itself from the impact. |
| 23 | cannon | damage | strong | P9 I4 | 1.0 s, 9 s (lost if hit) | Charges a cannon blast of fire for 1 s, then fires it at one foe within 32 m: very heavy Ember damage (power 58). A hit while it charges breaks the charge, and the cost stays spent. |
| 24 | rush | damage | strong | S8 I5 | 0.3 s, 6 s | Rushes up to 10 m onto one foe in a trail of fire: Ember damage (power 34), and the momentum carries it 30% faster for 1 turn (3 s). |
| 25 | requiem | damage | standard | S5 P2 | 0.3 s, 3 s (1 charge) | Once a battle, a last all-out strike of fire at one foe within 10 m: very heavy Ember damage (power 54). Fighting freely, it saves this until it is under 40% HP. |
| 26 | cleave | damage | strong | S9 P4 | 0.6 s, 6 s | Spins in a full circle trailing fire: Ember damage (power 36) to every foe within 4 m of it. |
| 27 | needle | damage | standard | I5 P2 | 1.0 s, 6 s (lost if hit) | Takes 1 s to aim a needle of fire at one foe within 40 m, then fires: Ember damage (power 27). A hit while it aims spoils the shot, and the cost stays spent. |
| 28 | domain | damage | strong | P8 I5 | 0.8 s, 15 s | Spreads a domain of fire in a 12 m ring around itself for 3 turns (9 s); the ring moves with it. Every foe in it takes 1 Ember damage a second (up to 9) and moves 20% slower. It ends if it faints or is dispelled. |
| 29 | meteor | damage | strong | P9 S4 | 0.9 s, 6 s | Calls down a meteor of fire on a spot up to 24 m away: Ember damage (power 27) to every foe within 4 m of it, 4 more to anyone in the 3 m square where it lands, and that square is left cinder bed for 3 turns (9 s): it costs 2 times as much to cross. |
| 30 | wrath | ability | light | S5 | 0.3 s, 6 s | Stokes its fire for 2 turns (6 s): its bites and shots (its basic attack) hit 30% harder. |
| 31 | guard | ability | light | S5 | 0.3 s, 6 s | Hardens a guard of fire for 2 turns (6 s): bites and shots (kinetic) hurt it 25% less, and every hit loses 1 more point. |
| 32 | stride | ability | light | S5 | 0.3 s, 6 s | Rides a rush of fire for 2 turns (6 s): it moves 35% faster. |
| 33 | sidestep | ability | light | I5 | 0.3 s, 6 s | Reads the next blow and slips aside in a blur of fire: for 1 turn (3 s) it is 35% harder to hit. |
| 34 | focus | ability | light | I5 | 0.3 s, 6 s | Narrows its senses to a point of fire for 2 turns (6 s): its shots aim 25% truer and it sees 15% farther. |
| 35 | ward | ability | standard | P5 I2 | 0.4 s, 6 s | Wraps itself in a ward of fire against what it fears for 2 turns (6 s): Volt and Stone abilities hurt it 30% less. |
| 36 | gathering | ability | standard | S5 P2 | 0.6 s, 6 s | Gathers its fire for one big push: for 1 turn (3 s) its bites and shots hit 45% harder, but it moves 30% slower while it holds the charge. |
| 37 | frenzy | ability | standard | S5 P2 | 0.3 s, 6 s | Throws caution to the fire for 2 turns (6 s): its bites and shots hit 35% harder and come 15% sooner, but bites and shots (kinetic) hurt it 20% more. |
| 38 | bastion | ability | standard | S5 P2 | 0.4 s, 6 s | Sets itself like a bastion of fire for 2 turns (6 s): bites and shots (kinetic) hurt it 40% less and Volt and Stone abilities 20% less, but it moves 40% slower. |
| 39 | counter | ability | standard | S5 P2 | 0.3 s, 6 s | Takes a counter stance of fire for 2 turns (6 s): bites and shots (kinetic) hurt it 20% less, and whatever hurts it takes 4 Ember damage back (at most once a second). |
| 40 | renewal | ability | standard | P5 I2 | 0.5 s, 9 s | Draws on its fire to knit itself whole: it heals 2 HP a second for 3 turns (9 s, 18 in all). |
| 41 | mend | ability | standard | P6 I1 | 0.5 s, 6 s | Pours mending fire into one ally within 16 m, or itself: it heals 16 HP at once. |
| 42 | sanctuary | ability | strong | P9 I4 | 0.8 s, 9 s | Consecrates a sanctuary of fire over a spot up to 16 m away: every ally within 7 m of it, itself included, heals 3 HP a second for 2 turns (6 s, 18 in all). |
| 43 | cleanse | ability | standard | I5 P2 | 0.4 s, 6 s | Washes one ally within 16 m, or itself, clean with fire: every debuff on it ends at once and it gains 6 Morale. |
| 44 | aegis | ability | standard | S5 P2 | 0.4 s, 6 s | Throws an aegis of fire over one ally within 12 m, or itself, for 2 turns (6 s): bites and shots (kinetic) hurt it 30% less, and it is 10% harder to hit. |
| 45 | rally | ability | standard | I5 S2 | 0.4 s, 9 s | A rallying cry of fire: every ally within 12 m of it, itself included, gains 10 Morale at once and aims 15% truer for 2 turns (6 s). |
| 46 | refresh | ability | standard | I5 P2 | 0.4 s, 6 s | Breathes fresh fire into one ally within 16 m, or itself: it recovers 16 Stamina and 12 Prowess at once. |
| 47 | challenge | ability | standard | I5 P2 | 0.4 s, 6 s | A blazing challenge of fire: every foe within 10 m of it must attack it, and nothing else, for 1 turn (3 s). |
| 48 | roar | ability | standard | I5 P2 | 0.4 s, 9 s | A roar that shakes with fire: every foe within 14 m of it loses 8 Morale at once and its bites and shots hit 20% softer for 2 turns (6 s). |
| 49 | drag | ability | standard | P5 I2 | 0.5 s, 6 s | Weighs one foe within 18 m down with fire for 2 turns (6 s): it moves 35% slower and takes 25% longer to recover its abilities. |
| 50 | haze | ability | standard | I5 P2 | 0.5 s, 6 s | Spreads a haze of fire over a spot up to 20 m away: foes within 6 m of it aim 35% worse with their shots for 2 turns (6 s). |
| 51 | bind | ability | standard | P6 I1 | 0.5 s, 9 s | Binds one foe within 16 m in fire for 3 s (1 turn): it stops where it is, moves 60% slower, shoots at 40% of its rate (two and a half times the wait) and is 15% easier to hit. |
| 52 | curse | ability | standard | P5 I2 | 0.5 s, 6 s | Lays a curse of fire on one foe within 18 m for 2 turns (6 s): its bites and shots hit 25% softer, and bites and shots (kinetic) hurt it 15% more. |
| 53 | unmaking | ability | strong | P8 I5 | 0.4 s, 6 s | Unpicks the power of one foe within 14 m with fire: every field and buff it holds ends at once (a field-setter's ring goes with it). |
| 54 | hex | ability | standard | I5 P2 | 0.4 s, 6 s | Hexes one foe within 14 m with fire for 2 turns (6 s): its abilities cost twice as much Stamina, Instinct and Prowess and take 60% longer to wind up. |
| 55 | cloak | ability | light | I5 | 0.3 s, 6 s | Cloaks itself in fire for 2 turns (6 s): 50% harder to see and 15% harder to hit. |
| 56 | tempo | ability | standard | P5 I2 | 0.4 s, 9 s | Quickens its own rhythm with fire for 2 turns (6 s): its abilities recover 30% sooner and it takes 20% less time between shots. |
| 57 | season | ability | strong | P8 I5 | 1.0 s, 24 s | Turns the weather to fire in a 25 m ring around itself for 4 turns (12 s); the ring moves with it. Everyone in it takes 15% more Ember damage and 25% less Volt and Stone damage from abilities; Ember creatures in it, of either side, move 15% faster and take 10% less time between shots. It ends if it faints. |
| 58 | ground | ability | standard | S5 P2 | 0.8 s, 6 s | Sows cinder bed over a 6 m square up to 50 m away, aimed at the ground where foes land from the bench, for 5 turns (15 s): it costs 2 times as much to cross, so a creature landing in it is slow to get clear; anyone standing there when it lands takes 3 Ember damage. |

Kind `ground` is a wall (`{w} Rampart`) for elements with a wall feature and a landing trap (`{w} Snarefield`) for the rest. Kind `linger` adds each element's own rider (§13.3).

### Names: the first eight

| Kind | Ember | Tide | Bloom | Volt | Stone | Gale | Frost | Shade |
|---|---|---|---|---|---|---|---|---|
| jab | Cinder Jab | Breaker Jab | Moss Jab | Jolt Jab | Crag Jab | Zephyr Jab | Winter Jab | Hollow Jab |
| dart | Forge Dart | Fathom Dart | Verdant Dart | Static Dart | Bedrock Dart | Sky Dart | Hail Dart | Night Dart |
| strike | Brand Strike | Surf Strike | Root Strike | Flash Strike | Ridge Strike | Squall Strike | Floe Strike | Veil Strike |
| bolt | Ashen Bolt | Spray Bolt | Blossom Bolt | Spark Bolt | Quarry Bolt | Whirl Bolt | Permafrost Bolt | Gloom Bolt |
| burst | Magma Burst | Foam Burst | Petal Burst | Surge Burst | Basalt Burst | Kite Burst | Glacier Burst | Eclipse Burst |
| nova | Kiln Nova | Current Nova | Pollen Nova | Crackle Nova | Boulder Nova | Draft Nova | Chill Nova | Twilight Nova |
| barrage | Char Barrage | Maelstrom Barrage | Thorn Barrage | Storm Barrage | Flint Barrage | Updraft Barrage | Rime Barrage | Murk Barrage |
| flurry | Hundred Furnace Strikes | Hundred Swell Strikes | Hundred Briar Strikes | Hundred Coil Strikes | Hundred Tor Strikes | Hundred Cyclone Strikes | Hundred Icicle Strikes | Hundred Raven Strikes |
| hunt | Scorch Hunt | Shoal Hunt | Seed Hunt | Arc Hunt | Shale Hunt | Breeze Hunt | Crystal Hunt | Dusk Hunt |
| finale | Hearth Finale | Brine Finale | Sap Finale | Ion Finale | Cairn Finale | Gust Finale | Sleet Finale | Midnight Finale |
| siphon | Pyre Siphon | Deluge Siphon | Vine Siphon | Tesla Siphon | Granite Siphon | Tempest Siphon | Snow Siphon | Penumbra Siphon |
| linger | Lingering Smoulder | Lingering Wave | Lingering Bramble | Lingering Thunder | Lingering Slate | Lingering Kite | Lingering Hoar | Lingering Eclipse |
| sunder | Cinder Sunder | Breaker Sunder | Moss Sunder | Jolt Sunder | Crag Sunder | Zephyr Sunder | Winter Sunder | Hollow Sunder |
| mark | Forge Mark | Fathom Mark | Verdant Mark | Static Mark | Bedrock Mark | Sky Mark | Hail Mark | Night Mark |
| stagger | Brand Stagger | Surf Stagger | Root Stagger | Flash Stagger | Ridge Stagger | Squall Stagger | Floe Stagger | Veil Stagger |
| hobble | Ashen Hobble | Spray Hobble | Blossom Hobble | Spark Hobble | Quarry Hobble | Whirl Hobble | Permafrost Hobble | Gloom Hobble |
| dread | Magma Dread | Foam Dread | Petal Dread | Surge Dread | Basalt Dread | Kite Dread | Glacier Dread | Eclipse Dread |
| fatigue | Kiln Fatigue | Current Fatigue | Pollen Fatigue | Crackle Fatigue | Boulder Fatigue | Draft Fatigue | Chill Fatigue | Twilight Fatigue |
| crusher | Char Crusher | Maelstrom Crusher | Thorn Crusher | Storm Crusher | Flint Crusher | Updraft Crusher | Rime Crusher | Murk Crusher |
| lance | Furnace Lance | Swell Lance | Briar Lance | Coil Lance | Tor Lance | Cyclone Lance | Icicle Lance | Raven Lance |
| cataclysm | Scorch Cataclysm | Shoal Cataclysm | Seed Cataclysm | Arc Cataclysm | Shale Cataclysm | Breeze Cataclysm | Crystal Cataclysm | Dusk Cataclysm |
| reckless | Reckless Hearth | Reckless Brine | Reckless Sap | Reckless Ion | Reckless Cairn | Reckless Gust | Reckless Sleet | Reckless Midnight |
| cannon | Pyre Cannon | Deluge Cannon | Vine Cannon | Tesla Cannon | Granite Cannon | Tempest Cannon | Snow Cannon | Penumbra Cannon |
| rush | Smoulder Rush | Wave Rush | Bramble Rush | Thunder Rush | Slate Rush | Howling Rush | Hoar Rush | Umbral Rush |
| requiem | Cinder Requiem | Breaker Requiem | Moss Requiem | Jolt Requiem | Crag Requiem | Zephyr Requiem | Winter Requiem | Hollow Requiem |
| cleave | Forge Cleave | Fathom Cleave | Verdant Cleave | Static Cleave | Bedrock Cleave | Sky Cleave | Hail Cleave | Night Cleave |
| needle | Brand Needle | Surf Needle | Root Needle | Flash Needle | Ridge Needle | Squall Needle | Floe Needle | Veil Needle |
| domain | Ashen Domain | Spray Domain | Blossom Domain | Spark Domain | Quarry Domain | Whirl Domain | Permafrost Domain | Gloom Domain |
| meteor | Magma Meteor | Foam Meteor | Petal Meteor | Surge Meteor | Basalt Meteor | Kite Meteor | Glacier Meteor | Eclipse Meteor |
| wrath | Kiln Wrath | Current Wrath | Pollen Wrath | Crackle Wrath | Boulder Wrath | Draft Wrath | Chill Wrath | Twilight Wrath |
| guard | Char Guard | Maelstrom Guard | Bramble Guard | Storm Guard | Flint Guard | Updraft Guard | Rime Guard | Murk Guard |
| stride | Furnace Stride | Swell Stride | Briar Stride | Coil Stride | Tor Stride | Cyclone Stride | Icicle Stride | Raven Stride |
| sidestep | Scorch Sidestep | Shoal Sidestep | Seed Sidestep | Arc Sidestep | Shale Sidestep | Breeze Sidestep | Crystal Sidestep | Dusk Sidestep |
| focus | Hearth Focus | Brine Focus | Sap Focus | Ion Focus | Cairn Focus | Gust Focus | Sleet Focus | Midnight Focus |
| ward | Pyre Ward | Deluge Ward | Vine Ward | Tesla Ward | Granite Ward | Tempest Ward | Snow Ward | Penumbra Ward |
| gathering | Smoulder Gathering | Wave Gathering | Bramble Gathering | Thunder Gathering | Slate Gathering | Howling Gathering | Hoar Gathering | Umbral Gathering |
| frenzy | Cinder Frenzy | Breaker Frenzy | Moss Frenzy | Jolt Frenzy | Crag Frenzy | Zephyr Frenzy | Winter Frenzy | Hollow Frenzy |
| bastion | Forge Bastion | Fathom Bastion | Verdant Bastion | Static Bastion | Bedrock Bastion | Sky Bastion | Hail Bastion | Night Bastion |
| counter | Brand Counter | Surf Counter | Root Counter | Flash Counter | Ridge Counter | Squall Counter | Floe Counter | Veil Counter |
| renewal | Ashen Renewal | Spray Renewal | Blossom Renewal | Spark Renewal | Quarry Renewal | Whirl Renewal | Permafrost Renewal | Gloom Renewal |
| mend | Magma Mend | Foam Mend | Petal Mend | Surge Mend | Basalt Mend | Kite Mend | Glacier Mend | Eclipse Mend |
| sanctuary | Kiln Sanctuary | Current Sanctuary | Pollen Sanctuary | Crackle Sanctuary | Boulder Sanctuary | Draft Sanctuary | Chill Sanctuary | Twilight Sanctuary |
| cleanse | Char Cleanse | Maelstrom Cleanse | Thorn Cleanse | Storm Cleanse | Flint Cleanse | Updraft Cleanse | Rime Cleanse | Murk Cleanse |
| aegis | Furnace Aegis | Swell Aegis | Briar Aegis | Coil Aegis | Tor Aegis | Cyclone Aegis | Icicle Aegis | Raven Aegis |
| rally | Scorch Rally | Shoal Rally | Seed Rally | Arc Rally | Shale Rally | Breeze Rally | Crystal Rally | Dusk Rally |
| refresh | Hearth Refresh | Brine Refresh | Sap Refresh | Ion Refresh | Cairn Refresh | Gust Refresh | Sleet Refresh | Midnight Refresh |
| challenge | Pyre Challenge | Deluge Challenge | Vine Challenge | Tesla Challenge | Granite Challenge | Tempest Challenge | Snow Challenge | Penumbra Challenge |
| roar | Smoulder Roar | Wave Roar | Bramble Roar | Thunder Roar | Slate Roar | Howling Roar | Hoar Roar | Umbral Roar |
| drag | Cinder Drag | Breaker Drag | Moss Drag | Jolt Drag | Crag Drag | Zephyr Drag | Winter Drag | Hollow Drag |
| haze | Forge Haze | Fathom Haze | Verdant Haze | Static Haze | Bedrock Haze | Sky Haze | Hail Haze | Night Haze |
| bind | Brand Bind | Surf Bind | Root Bind | Flash Bind | Ridge Bind | Squall Bind | Floe Bind | Veil Bind |
| curse | Ashen Curse | Spray Curse | Blossom Curse | Spark Curse | Quarry Curse | Whirl Curse | Permafrost Curse | Gloom Curse |
| unmaking | Magma Unmaking | Foam Unmaking | Petal Unmaking | Surge Unmaking | Basalt Unmaking | Kite Unmaking | Glacier Unmaking | Eclipse Unmaking |
| hex | Kiln Hex | Current Hex | Pollen Hex | Crackle Hex | Boulder Hex | Draft Hex | Chill Hex | Twilight Hex |
| cloak | Char Cloak | Maelstrom Cloak | Thorn Cloak | Storm Cloak | Flint Cloak | Updraft Cloak | Rime Cloak | Murk Cloak |
| tempo | Furnace Tempo | Swell Tempo | Briar Tempo | Coil Tempo | Tor Tempo | Cyclone Tempo | Icicle Tempo | Raven Tempo |
| season | Scorch Season | Shoal Season | Seed Season | Arc Season | Shale Season | Breeze Season | Crystal Season | Dusk Season |
| ground | Hearth Snarefield | Brine Snarefield | Sap Rampart | Ion Snarefield | Cairn Rampart | Gust Snarefield | Sleet Rampart | Midnight Rampart |

### Names: the five new elements

| Kind | Alloy | Blight | Dream | Brawn | Dawn |
|---|---|---|---|---|---|
| jab | Gilded Jab | Bile Jab | Daydream Jab | Champion Jab | Radiant Jab |
| dart | Gear Dart | Blister Dart | Mindspire Dart | Palm Dart | Daybreak Dart |
| strike | Ingot Strike | Rot Strike | Slumber Strike | Onslaught Strike | Zenith Strike |
| bolt | Anvil Bolt | Toxin Bolt | Phantasm Bolt | Knuckle Bolt | Aurora Bolt |
| burst | Tungsten Burst | Sepsis Burst | Mirage Burst | Titan Burst | Beacon Burst |
| nova | Chrome Nova | Canker Nova | Oracle Nova | Haymaker Nova | Halo Nova |
| barrage | Bronze Barrage | Ichor Barrage | Reverie Barrage | Fury Barrage | Lumen Barrage |
| flurry | Hundred Chrome Strikes | Hundred Miasma Strikes | Hundred Echo Strikes | Hundred Spirit Strikes | Hundred Solstice Strikes |
| hunt | Cobalt Hunt | Plague Hunt | Somnus Hunt | Fist Hunt | Gleam Hunt |
| finale | Mercury Finale | Venom Finale | Trance Finale | Rampage Finale | Glory Finale |
| siphon | Rivet Siphon | Fester Siphon | Vision Siphon | Dojo Siphon | Sunrise Siphon |
| linger | Lingering Tungsten | Lingering Wither | Lingering Mirage | Lingering Valor | Lingering Prism |
| sunder | Gilded Sunder | Bile Sunder | Daydream Sunder | Champion Sunder | Radiant Sunder |
| mark | Gear Mark | Blister Mark | Mindspire Mark | Palm Mark | Daybreak Mark |
| stagger | Ingot Stagger | Rot Stagger | Slumber Stagger | Onslaught Stagger | Zenith Stagger |
| hobble | Anvil Hobble | Toxin Hobble | Phantasm Hobble | Knuckle Hobble | Aurora Hobble |
| dread | Tungsten Dread | Sepsis Dread | Mirage Dread | Titan Dread | Beacon Dread |
| fatigue | Chrome Fatigue | Canker Fatigue | Oracle Fatigue | Haymaker Fatigue | Halo Fatigue |
| crusher | Bronze Crusher | Ichor Crusher | Reverie Crusher | Fury Crusher | Lumen Crusher |
| lance | Burnished Lance | Miasma Lance | Echo Lance | Spirit Lance | Solstice Lance |
| cataclysm | Cobalt Cataclysm | Plague Cataclysm | Somnus Cataclysm | Fist Cataclysm | Gleam Cataclysm |
| reckless | Reckless Mercury | Reckless Venom | Reckless Trance | Reckless Rampage | Reckless Glory |
| cannon | Rivet Cannon | Fester Cannon | Vision Cannon | Dojo Cannon | Sunrise Cannon |
| rush | Plated Rush | Wither Rush | Lucid Rush | Valor Rush | Prism Rush |
| requiem | Gilded Requiem | Bile Requiem | Daydream Requiem | Champion Requiem | Radiant Requiem |
| cleave | Gear Cleave | Blister Cleave | Mindspire Cleave | Palm Cleave | Daybreak Cleave |
| needle | Ingot Needle | Rot Needle | Slumber Needle | Onslaught Needle | Zenith Needle |
| domain | Anvil Domain | Toxin Domain | Phantasm Domain | Knuckle Domain | Aurora Domain |
| meteor | Tungsten Meteor | Sepsis Meteor | Mirage Meteor | Titan Meteor | Beacon Meteor |
| wrath | Chrome Wrath | Canker Wrath | Oracle Wrath | Haymaker Wrath | Halo Wrath |
| guard | Bronze Guard | Ichor Guard | Reverie Guard | Fury Guard | Lumen Guard |
| stride | Burnished Stride | Miasma Stride | Echo Stride | Spirit Stride | Solstice Stride |
| sidestep | Cobalt Sidestep | Plague Sidestep | Somnus Sidestep | Fist Sidestep | Gleam Sidestep |
| focus | Mercury Focus | Venom Focus | Trance Focus | Rampage Focus | Glory Focus |
| ward | Rivet Ward | Fester Ward | Vision Ward | Dojo Ward | Sunrise Ward |
| gathering | Plated Gathering | Wither Gathering | Lucid Gathering | Valor Gathering | Prism Gathering |
| frenzy | Gilded Frenzy | Bile Frenzy | Daydream Frenzy | Champion Frenzy | Radiant Frenzy |
| bastion | Gear Bastion | Blister Bastion | Mindspire Bastion | Palm Bastion | Daybreak Bastion |
| counter | Ingot Counter | Rot Counter | Slumber Counter | Onslaught Counter | Zenith Counter |
| renewal | Anvil Renewal | Toxin Renewal | Phantasm Renewal | Knuckle Renewal | Aurora Renewal |
| mend | Tungsten Mend | Sepsis Mend | Mirage Mend | Titan Mend | Beacon Mend |
| sanctuary | Chrome Sanctuary | Canker Sanctuary | Oracle Sanctuary | Haymaker Sanctuary | Halo Sanctuary |
| cleanse | Bronze Cleanse | Ichor Cleanse | Reverie Cleanse | Fury Cleanse | Lumen Cleanse |
| aegis | Burnished Aegis | Miasma Aegis | Echo Aegis | Spirit Aegis | Solstice Aegis |
| rally | Cobalt Rally | Plague Rally | Somnus Rally | Fist Rally | Gleam Rally |
| refresh | Mercury Refresh | Venom Refresh | Trance Refresh | Rampage Refresh | Glory Refresh |
| challenge | Rivet Challenge | Fester Challenge | Vision Challenge | Dojo Challenge | Sunrise Challenge |
| roar | Plated Roar | Wither Roar | Lucid Roar | Valor Roar | Prism Roar |
| drag | Gilded Drag | Bile Drag | Daydream Drag | Champion Drag | Radiant Drag |
| haze | Gear Haze | Blister Haze | Mindspire Haze | Palm Haze | Daybreak Haze |
| bind | Ingot Bind | Rot Bind | Slumber Bind | Onslaught Bind | Zenith Bind |
| curse | Anvil Curse | Toxin Curse | Phantasm Curse | Knuckle Curse | Aurora Curse |
| unmaking | Tungsten Unmaking | Sepsis Unmaking | Mirage Unmaking | Titan Unmaking | Beacon Unmaking |
| hex | Chrome Hex | Canker Hex | Oracle Hex | Haymaker Hex | Halo Hex |
| cloak | Bronze Cloak | Ichor Cloak | Reverie Cloak | Fury Cloak | Lumen Cloak |
| tempo | Burnished Tempo | Miasma Tempo | Echo Tempo | Spirit Tempo | Solstice Tempo |
| season | Cobalt Season | Plague Season | Somnus Season | Fist Season | Gleam Season |
| ground | Mercury Rampart | Venom Snarefield | Trance Snarefield | Rampage Snarefield | Glory Rampart |

<!-- moves:end -->

## 13.7 The new creatures and the balance check

Two original creatures per new element, ten in all, with sprites borrowed from creatures of a similar body until their own are drawn. Each fights with library moves of its own element as its default abilities.

| Creature | Element | Role | Default abilities (library kinds) | Look |
|---|---|---|---|---|
| Rivetusk | Alloy | tank | ground (Rampart), counter, crusher | A riveted, plate-backed boar that bolts walls into place |
| Gildwing | Alloy | skirmisher | jab, hunt, sidestep | A gilt-feathered bird whose wings ring like blades |
| Mirefang | Blight | disruptor | linger, fatigue, cloak | A low, oily marsh-cat whose venom works on after it has gone |
| Bilemaw | Blight | controller | domain, ground (Snarefield), drag | A bloated bog-toad ringed in rot |
| Lullmoth | Dream | controller | bind, haze, hex | A soft-winged moth whose wingbeats bring a waking sleep |
| Reverine | Dream | support | mend, cleanse, bolt | A pale deer-spirit that soothes friends and throws bolts of thought |
| Knucklehorn | Brawn | sweeper | flurry, gathering, crusher | A knuckle-walking horned brute that fights in blurring flurries |
| Palmstrider | Brawn | skirmisher | jab, rush, counter | A long-limbed ape that turns every blow back on its giver |
| Haloquill | Dawn | artillery | lance, burst | A crested sky-bird that lances foes from far back |
| Dawnmane | Dawn | tank | aegis, ground (Rampart), challenge | A golden-maned beast that raises walls of light |

**Balance check** (`hx arena tourney --mode pool --pool all --seeds 10 --matches 60`, 2v2, default loadouts, 600 matches over all 64 creatures; run `harness/data/arena/20261210-222035-move-library-final`):

| | This run | Before (the last pool run, `r7-final-pool` of 2026-12-09: 54 creatures, 900 matches) |
|---|---|---|
| Side-1 win, draws | 0.498, 0.007 | 0.501, 0.006 |
| Turns median (p10-p90) | 31 (21-47) | 32 (22-51) |
| Stalemates (turn limit) | 0.017 | 0.021 |
| Creature win rates | 0.33-0.63, median 0.48 | 0.37-0.64, median 0.47 |

The new creatures: Dawnmane 0.37, Rivetusk 0.40, Mirefang 0.40, Knucklehorn 0.45, Lullmoth 0.46, Palmstrider 0.52, Haloquill 0.57, Reverine 0.58, Bilemaw 0.59, Gildwing 0.59. All sit inside the old roster's own spread; none is an outlier. A first run had Rivetusk at 0.34 and Dawnmane at 0.38, so both tanks were given more HP and attack (Rivetusk 120/100 to 128/112, Dawnmane 110/95 to 116/105). Each creature played about 110 matches, so a creature's rate is good to about ±0.05. The library's learnable moves were not in those numbers.

**The library in play (sw-l1su.104).** Random loadouts (`--loadouts random`: four of each creature's learnable moves and own abilities, by the seed), pool of all 64, 600 matches (`20261212-123920-library-random`): creatures 0.38-0.66, and each kind's win rate over the creatures that brought it 0.39 (counter) to 0.64 (cataclysm), 404 moves with 30+ fielded matches, 4 never used (requiems). The outer kinds were moved one step in `gen_arena_moves.py`: Lance power 40 (44), Cataclysm 25 (28), Needle 27 (30), Meteor 27 (30); Wrath +30 % (25 %), Counter 20 % and 4 back (15 %, 3), Refresh 16 Stamina and 12 Prowess (12, 10), Requiem reach 10 m (6, it was never in reach). With AI-picked loadouts (`--loadouts ai`) a creature with two buffs never struck: fighting freely uses the first move in order with a use, so the cast order now puts damage before buffs (13.5).

## 13.8 Follow-ups

See §13.5 "Not yet"; the beads are listed in the 00-overview entry.
