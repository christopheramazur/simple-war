# 06 Temperament and judgement (SIMPL in the Creature Arena)

Beads: sw-l1su.58 (data), sw-l1su.59 (the keep band in the sim), sw-l1su.60 (judgement), sw-l1su.61 (UI). Later: sw-l1su.62 (projectile flight time and area misjudged by precision).

## 6.1 The idea

The arena maps directly onto the main game:

- **The handler is the commander.**
- **Each creature is a one-unit squad.**
- **The creature's SIMPL pools and its training decide how well an order is carried out.**

The arena exaggerates the archetypes so the differences show. A creature with great stats or a great moveset can still react badly to commands. A well-trained creature obeys, and sometimes goes beyond what it was told. Most creatures fall in between.

Three questions are answered for every creature, every turn:

1. **Will it obey?** That depends on Morale, training and the archetype's boldness against the danger of the order.
2. **What would the optimal play be?** That is the archetype's doctrine applied with perfect information.
3. **What does it actually do?** The same calculation, run on what it believes. Instinct fuzzes the distances it reads. Prowess fuzzes its target choice. Stamina limits running and maneuvers.

The result is an ordinary order entry for the battle. Orders are the battle's inputs, so replays need no judgement. A creature's judgement is a pure function of the match state, the seed, the turn and the creature. One match always produces one set of judgements. The planning preview equals the turn that is fought, and a test checks this.

## 6.2 Data

All the data is in `data/packages/arena/defs/archetypes.json`. The schema is in `src/sim/data/data_schema.gd`.

- **Creature fields** (`creatures.json`):
  - `archetype`: a reference to an archetype.
  - `simpl`: `{stamina, instinct, morale, prowess}` grades, each 1 to 5.
  - `training`: 1 to 5.
- **Legend has no grade.** It is driven by the archetype. It starts at 20% and floats on the archetype's deeds (`legend_<archetype>` floats in the `arena_rules` ruleset): damage dealt, hits taken, healing given. When it reaches Surging (90% or more), the creature takes its **evolution**, a one-charge ability that lasts for the rest of the battle.
- **The `archetype` kind:**

  | Field | Meaning |
  |---|---|
  | `legend` | Which deeds feed Legend |
  | `band_pct` | The band it fights from, as a percent of its reach. Empty means it closes in. |
  | `gait` | `sprint`, `cruise`, `steady` or `reckless` |
  | `boldness` | 0 to 100 |
  | `balk` | What it does when afraid: `hold`, `withdraw` or `press` |
  | `maneuver` + `maneuver_use` | `dodge`, `dash_in`, `dash_out`, `charge` or `brace` |
  | `evolution` | The ability it takes when Legend surges |
  | `behaviours` | Squad behaviours by order (gunboats, artillery and wardens kite: they fire on the move and do not stand still to fire) |

- **The `judgement` kind:** one table, `judgement_standard`. It holds five entries per grade:

  | Grade | 1 | 2 | 3 | 4 | 5 |
  |---|---|---|---|---|---|
  | Instinct: range error before the first volley (±%) | 30 | 22 | 15 | 9 | 4 |
  | Instinct: extra error when fraying, at full deficit (±%) | 45 | 38 | 30 | 24 | 18 |
  | Prowess: fire discipline (%) | 20 | 38 | 58 | 76 | 92 |
  | Stamina: capacity | 60 | 80 | 100 | 125 | 150 |
  | Stamina: recovery (per second) | 1.0 | 1.5 | 2.0 | 2.5 | 3.0 |
  | Morale: where it settles (%) | 34 | 44 | 52 | 62 | 72 |
  | Training: nerve | -25 | -10 | 0 | +10 | +20 |

  Danger weights: 22 per foe in reach, 10 off per ally close by, 4 per 10% of HP lost. The margin for going beyond is 30.

## 6.3 The archetypes

| Archetype | Band (% of reach) | Gait | Boldness | Balk | Maneuver | Evolution | Creatures |
|---|---|---|---|---|---|---|---|
| Skirmisher | closes in | sprint | 65 | withdraw | Dodge (slip incoming fire) | Blur | Sparkhound, Rimefang, Cindermole |
| Berserker | closes in | reckless | 95 | press | Charge | Frenzy | Squallbeak, Kilnback |
| Gunboat | 70–95 | cruise | 50 | hold | Dash (into range) | Broadside | Glintwing, Hoarmite, Gloomcap |
| Artillery | 80–100 | steady | 35 | withdraw | Dash (out of reach) | Siege Eye | Coilback, Pyrestag, Pollenpod, Ridgebuck |
| Stalker | 55–90 | steady | 45 | withdraw | Dash (into range) | Unseen | Duskprowl, Murkveil |
| Bruiser | closes in | steady | 75 | press | Charge | Juggernaut | Quarrymaw, Thornback |
| Bulwark | closes in | steady | 85 | hold | Brace | Living Wall | Jolthorn, Glacierback, Shoalclaw, Shellguard, Pebblewarden |
| Warden | 75–100 | cruise | 30 | withdraw | Dodge | Lifebond | Zephyrkit, Driftmantle, Mossbound, Tidewisp, Puddlefin |

The user's two examples map onto these archetypes:

- **The punchy close-quarters squad:** a Skirmisher. It sprints, bites with `rend` (range 3, 8 damage) and dodges return fire.
- **The gunboat:** a Gunboat. It cruises (`creature_cruise`, walk 5, run 6), keeps up sustained fire with `barrage` (range 24, three shots), kites inside 70–95% of its reach, and dashes in when the gap is short.

Each creature's grades give each archetype a spread:

- Rimefang is a drilled, sharp-eyed skirmisher (I5, P4, training 4).
- Sparkhound is fast but wilful (training 2).
- Squallbeak is a berserker with Morale 5 and training 1. It ignores passive orders to go for anything in reach.

## 6.4 Judgement, step by step

The code is `ArenaJudgement.judge` in `src/api/arena/arena_judgement.gd`. A turn is 3 s.

1. **Instinct error.**
   - Before its first volley, every distance the creature reads is off by up to its grade's error.
   - After it has fired, the error comes from how far Instinct has fallen below neutral. A fraying creature misjudges distances while it is already fighting.
   - The draw is a hash of the seed, the turn, the creature and the purpose.
2. **Obedience (Morale).**
   - **Danger** = the danger at the destination − half the danger where it stands − the cover of allies at the destination + its wounds. The danger at a point is each foe that could reach it within a turn. It is doubled when that foe's element is strong against the creature and halved when the foe's element is resisted.
   - **Nerve** = boldness + the training nerve + (Morale % − 52) / 2 + 15 for each time the handler has insisted.
   - **Wilful:** training 2 or less, a bold archetype (boldness 60 or more, or `press`), a passive order, and a foe within reach + 6 m. It drops the order and goes for that foe.
   - **Balks:** danger > nerve and the balk is not `press`. It holds or withdraws, by archetype. If the handler repeats the same order next turn, that counts as insisting and adds nerve.
   - **Beyond:** training 4 or more, Morale at 60% or more, and danger ≤ nerve − 30. It acts on the optimal reading with no error.
3. **Intent.** For an attacking order (fight freely, attack, advance):
   - **Target:** the best element matchup per HP left, nearer foes first. Prowess decides how many of the top candidates it might pick from: K = 1 + (1 − q)(n − 1), where q = discipline × Prowess efficacy, the sim's focus rule. It keeps last turn's target while that target is still among its K.
   - **Band:** `band_pct` × reach.
   - **Run:** by gait, from the gap to close and whether it is under fire. Below 40% Stamina it will not run, unless it is reckless.
   - **Maneuver timing:**
     - **Dodge:** a foe is within its reach + 4 m.
     - **Brace:** a foe is within its reach + 3 m.
     - **Dash in:** the gap is just past a turn's walk (0.9 to 1.5 turns of walking).
     - **Dash out:** a foe is inside the inner edge of its band (12 m for a creature that closes in).
     - **Charge:** the gap is between 3 m and 4 s of running.
4. **Judged.** The same calculation, run on the distance it reads (× (100 + e)%):
   - **Band:** it stands at band / f from the target. A creature that reads the foe as farther away than it is stands too close, and one that reads it as nearer stands too far.
   - **Run and maneuver:** whether to run, and whether this is the moment for its maneuver, are decided on the misread gap. That gives "misjudges the gap: walks when it should run" and "misses the moment for its Dash".
5. **The entry.**
   - Within its band's outer edge: it attacks the target, with a keep band.
   - Otherwise: it attack-moves to the stand point, with a keep band.
   - The keep band is the new order field `keep: [min, max]` m (sw-l1su.59): `BattleState.order_keep`, read by `FiringPositions` and `MovementSystem`. Inside the band it holds, and closer than the band's minimum it backs off.
   - The maneuver is added when it is judged due and affordable. Maneuvers cost Stamina.
   - The evolution is added when Legend is Surging.

## 6.5 Tuning (measured)

`arena_rules` settings:

| Setting | Value |
|---|---|
| `morale_rate_per_s` | 1.2 |
| Stamina run sink | 5/s |
| Instinct sink when firing on the move | 3/s |
| Dodge | 10 Stamina |
| Dash | 15 Stamina |
| Charge | 20 Stamina |
| Brace | 10 Stamina |

Probe results: four 3v3 matches with both sides fighting freely, 68 turns in all, every match ended by knockout in 12 to 24 turns:

| Measure | Result |
|---|---|
| Obedience, over 316 readings | obeys 64%, above and beyond 26%, balks 11% |
| Maneuvers | dodge 29, dash 20, brace 12, charge 7 |
| Evolutions | Squallbeak (turn 6), Coilback (turn 9), Pollenpod (turn 10), Murkveil (turn 24) |
| Artillery | stands about 33 m off, never runs, dashes out |
| Gunboats | about 21 m |
| Berserkers | always run and charge |
| Skirmishers | sprint about two-thirds of the time and dodge |
| Wardens | balk the most |

Wilful only happens on passive orders, so a test covers it rather than the probe.

An earlier version had about 45% balks and Morale death spirals. Two changes fixed that:

- Danger became relative to where the creature stands, with ally cover.
- The Morale term in nerve was halved.

## 6.6 In the UI (sw-l1su.61)

- **Recruit panel, Temperament section:**
  - the archetype, its text and its doctrine (band, gait, boldness, balk);
  - the grades as pips, each with what it means from the judgement table (for example "misreads range up to ±9%, ±24% when fraying");
  - training (nerve, may go wilful, can go above and beyond);
  - the maneuver, and the Legend evolution with the deeds that feed it.
- **Battle cards:**
  - the archetype;
  - live SIMPL bars, S I M P L, coloured by band: Broken, Fraying, Neutral, Primed, Surging;
  - an intent line coloured by obedience. While planning, it is the preview of the current order and updates when the order changes. While a turn plays, it is the reading the turn was fought on. Its tooltip gives the reasons ("Balks: danger 61 is over its nerve 48", "reads Glintwing at 27 m (really 24 m), so stands 17–22 m off", and so on).
- **Battlefield** (`JudgementLayer`, drawn over the ContextView):
  - **Tags:** each own creature gets a tag: obedience, target, band, run, maneuver, EVOLVES.
  - **Show judgement:** a toggle in the battle bar that adds the opponent's tags and, for every attacker:
    - a dashed line to the target;
    - a green filled ring for the optimal band around the target;
    - amber rings for the judged band;
    - an amber cross where the creature believes the target is.
  - **During playback:** the layer clears while a turn plays.

## 6.7 Open: Morale and obedience in the main game (owner decision)

GDD 02 §2.8 says Broken Morale has "no arbitrary failed charges or ignored orders": capability degrades through the pools instead.

The arena now has creatures that balk, go wilful or go beyond. That obedience is not arbitrary: it is a deterministic check of danger against nerve, explained in the UI and overridable by insisting. It is still a refused order.

So far it is **arena-only**: ArenaJudgement sits in the arena's API layer, and the sim only gained the keep band. Bringing it to the main game, where a squad would balk, means changing GDD 02 §2.8. That needs the owner's decision.

## 6.8 Not built yet

- **sw-l1su.62:** Precision should also make a creature misjudge projectile flight time (leading a moving target) and area size. That waits for projectile travel time in the sim.
- **AI handler:** the AI handler's orders are judged as fighting freely. A handler that reads its creatures' temperament, insisting with a drilled creature and not giving a skittish warden dangerous orders, is a follow-up.
