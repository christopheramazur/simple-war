# 08 The competitive lineup

Status: **built** (sw-l1su.71), **tuned** by the tournament workshop (sw-l1su.72, `09-tournament-workshop.md`: §8.6 lists what changed). Its sprites are borrowed until they are painted (see the end).

The lineup adds 28 original creatures in `data/packages/arena/defs/lineup.json` (generated, then kept by hand). They fill the six team archetypes and the counter picks of `research/competitive-teams.md` §6.2 and §6.3.

**Original content only.** The research gave the *roles and compositions*. Every name, design and mechanic here is our own. Nothing is named after, or built to be recognised as, a species, move or signature mechanic from another game.

## 8.1 What every lineup creature carries

- **The usual fields:** element, role, hp, Value, attack, defence, sight, size class and moves.
- **A body:** an existing arena body, or one of four new bodies, each with its own natural weapon:
  - `body_furnace` (heavy), with `flame_fan`: 16 m, 4 shots, 140 mrad spread;
  - `body_skylobber` (swift), with `arc_shower`: a 34 m lob, area 2;
  - `body_lancer` (swift), with `glare_beam`: 26 m, 140 m/s, 3 mrad;
  - `body_sprayer` (cruise), with `spray_jet`: 20 m, 90 mrad.
- **SIMPL and training.**
- **A `pace`** (fast, medium or slow). It becomes a squad keyword (`pace_fast` and so on) next to `el_<element>`, so fields can pick out fast or slow creatures, or creatures of one element. With no `pace`, the body's run speed decides: 8 m/s or more is fast, 4 or less is slow.
- **`prefers`:** its targeting preferences (§8.4).
- **2 or 3 active abilities**, tagged `creature_active`.
  - **Costs:** each is paid from the creature's own SIMPL pools, in the sw-l1su.70 tiers:
    - light: about 5 points, 3 s cooldown;
    - standard: about 7 points, 3 s;
    - strong: about 13 points over two pools, 6 s.
  - **Wind-up:** each winds up for 0.3 to 1.0 s.
  - **Pools:** Stamina for strikes and stances, Prowess for casts, Instinct for reading or fooling the field.
  - **Text:** each ability's text says all it does.
- **A `sprite` block** borrowed from an earlier creature.

Costs in the table read S/I/P plus points: `P8 I5` is 8 Prowess and 5 Instinct.

## 8.2 The creatures by team

The team sheets are in `data/sim/arena_teams.json`: six creatures, an archetype letter and a plan for each team. Some creatures play on two teams; each is listed once below, under its first team.

### A Inversion: the slow side moves first

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Gloamshell | Shade controller, slow | Undertime (P8 I5): the inversion field; Dusk Salvo (P9 S4) | element edge, wounded |
| Lurebloom | Bloom tank, slow | Lure Scent (I5 P2): a taunt; Drowse Dart (P6 I1): sleep | threat, nearest |
| Cragbulk | Stone sweeper, slow | Rockfall Slam (S9 P4); Quake Stomp (S9 P4); Bedrock Brace (S5) | nearest, element edge |
| Slagbellow | Ember artillery, slow | Slag Fan (P6 S1); Kindled Wrath (S5) | wounded, element edge |
| Snapshade | Shade disruptor, fast | Startle (S5): the opening stun; Dread Howl (I5 P2): intimidate; Fade Step (I5) | casters, nearest |
| Rubblejaw | Stone sweeper, slow | Avalanche Rush (S9 I4); Grim Momentum (S6 P1) | wounded, nearest |

### B Gale: win inside the wind

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Breezeling | Gale support, fast | Slipstream (P8 I5): the speed field for its side; Crosswind Nip (S5) | casters, nearest |
| Stormquill | Volt artillery, fast | Static Rain (P9 S4); Last Gasp (I4 S1) | element edge, wounded |
| Flickerfrost | Frost skirmisher, fast | Frost Flicker (S5): the priority strike; Frostbite (S5 P2) | wounded, nearest |
| Blazerunner | Ember sweeper, fast | Stoke (S5); Searing Lance (P9 S4) | element edge, threat |
| Eddyfin | Tide skirmisher, fast | Undertow (S4 P3); Ebb Strike (S5 I2): the pivot | element edge, nearest |
| Nightrender | Shade sweeper, fast | Culling Dash (S8 I5); Blood Scent (I5) | wounded, nearest |

### C Dual-mode hybrid

Also on this team: Breezeling and Slagbellow. The sheet leads the slow mode, Twilmantle and Bouldergrudge (sw-l1su.72).

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Twilmantle | Shade controller, medium | Short Hours (P8 I5): a short inversion; Shadow Rampart (S5 P2): a wall; Fade Step (I5) | threat, nearest |
| Flarewing | Ember sweeper, fast | Heat Shimmer (I5 P2); Flare Up (S5 P2); Flare Burst (P6 S1) | element edge, threat |
| Bouldergrudge | Stone sweeper, slow | Rockfall Slam (S9 P4); Old Grudge (S5) | nearest, threat |
| Thistleward | Bloom tank, slow | Thorn Challenge (I5 P2): a taunt; Drowse Dart (P6 I1); Bramble Snare (P5 I2) | threat, nearest |

### D Balance: two aces and their support

Also on this team: Lurebloom and Hushclaw.

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Duskvolley | Shade artillery, fast | Night Barrage (P9 S4); Last Gasp (I4 S1) | element edge, wounded |
| Granitusk | Stone sweeper, medium | Tusk Slam (S9 P4); Bedrock Brace (S5) | element edge, nearest |
| Gustjinx | Gale disruptor, fast | Startle (S5); Muffling Gust (I5 P2): mutes casts | casters, nearest |
| Bloomwarden | Bloom support, slow | Sap Bloom (P6 I1): a heal; Thornguard (S5 P2) | nearest |

### E Weather

Also on this team: Eddyfin, Clearwing and Blazerunner.

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Drizzlecrest | Tide controller, medium | Downpour (P8 I5): rain for 5 turns; Ebb Strike (S5 I2) | element edge, nearest |
| Torrentail | Tide skirmisher, medium | Riptide Spray (P6 S1); Current Rider (S5) | element edge, wounded |
| Solarhorn | Ember artillery, medium | Blazing Sky (P8 I5): sun for 5 turns; Searing Lance (P9 S4); Ember Rain (P9 S4) | element edge, threat |

### F Bastion: traps, walls and sustain

Also on this team: Bloomwarden and Thistleward.

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Screeback | Stone tank, slow | Scree Scatter (S5 P2): a trap on the landing ground; Scree Wall (S5 P2); Shell Up (S5) | nearest |
| Clearwing | Gale support, medium | Mending Breeze (P6 I1): heals 16, 6 s; Clearing Squall (P8 I5): ends fields and sweeps traps | casters, nearest |
| Chillmire | Frost controller, medium | Numbing Chill (P5 I2): a slow field; Frost Field (P5 I2) | nearest, wounded |

### Counters

The counters sheet is Hushclaw, Blusterhorn, Gustjinx, Clearwing, Snapshade and Flickerfrost.

| Creature | Element, role, pace | Abilities | Prefers |
|---|---|---|---|
| Hushclaw | Shade disruptor, fast | Unweave (S8 I5): ends the target's fields and buffs; Muffling Gust (I5 P2) | casters, nearest |
| Blusterhorn | Gale disruptor, medium | Rout Gale (P8 I5): blows a foe back; Crosswind Nip (S5) | threat, nearest |

## 8.3 How the mechanics are built

Most of the mechanics use existing ops. The few sim additions are deterministic, and core battles stay hash-equal (`test_core_battles_stay_hash_equal`).

- **Fields** (inversion, speed, weather, slow): a self ability whose bundle (tag `field`) the caster holds for N turns.
  - The bundle's `while` modify effects target `squads within R` with keyword tags, such as `pace_fast`, `pace_slow` or `el_tide`. They are re-evaluated every tick around the holder.
  - Inversion: fast creatures move and shoot slower, slow creatures faster. Speed is `movement.*`. The fire rate is `weapon.modes.*.cooldown_ticks`, new in `CombatSystem`: a creature's shot cooldown reads the stat when it has a modifier.
  - A field's cooldown is longer than its duration (sw-l1su.72), so there is a gap before it can go up again; it cannot be refreshed while held. The AI does not cast a field it already holds.
- **Weather:** rain or sun changes `defense.resist_pct.<element>` for the boosted and the weakened element, for everyone in the ring. It also speeds up and strengthens creatures of the boosted element.
- **Field removal:** the new `dispel` op (`Effects.dispel`) ends every instance on the target whose bundle carries one of its tags, in instance-ID order. Its rules text is `fx.dispel`. Unweave (one foe) and Clearing Squall (every foe within 10 m of its aim) both dispel `field` and `buff`.
- **Taunts** (Lure Scent, Thorn Challenge): an `order` attack on the source, on apply and again every second while held.
- **Sleep and stun** (Drowse Dart, Startle): a `hold` order plus a large `weapon.modes.*.cooldown_ticks` modify while held.
- **Intimidate** (Dread Howl): a burst centred on the user that lowers foes' weapon damage.
- **Traps:**
  - Scree Scatter: `place_terrain` of `scree` (cost_pct 260, 5 turns) on the foe side's landing ground nearest the user. That ground is where the foe's handler lands its switch-ins by the AI's rule (`ArenaMatch.landing_point`, sw-l1su.72): in the place of a creature it recalls, pulled into its deploy arc (`landing_spot`); with no foe on the field, the format stands.
  - Frost Field and Bramble Snare reuse rime and bramble.
- **Trap removal:** Clearing Squall, aimed at a trap cell, places 1-turn `swept_ground`, which overwrites the trap overlay.
- **Barriers:** Scree Wall and Shadow Rampart are `place_terrain` lines. Shadow Rampart's `gloom_wall` also blocks sight.
- **Pivot** (Ebb Strike): a strike plus `apply_bundle` on the user, which falls back and speeds up.
- **Forced retreat** (Rout Gale): a strike, a `fall_back` order and −12 morale on the target.
- **Survive a blow** (Last Gasp): a one-charge heal tagged `low_hp`.
- **Bench safety:** a benched holder projects no aura (`Effects.select_squads`) and gives no orders (`Effects._order`), so a field ends its effect on the field when its setter is recalled.

## 8.4 Targeting preferences and several abilities

- **Preferences:** a creature's `prefers` lists, most important first: `wounded`, `element_edge`, `nearest`, `threat` and `casters` (`DataSchema.PREFERENCES`).
  - `ArenaMatch.rank_foes` scores the foes on the field on each preference in turn, then sorts by squad key, so ties are deterministic.
  - Fighting freely (AUTO), the free-ability target and the judgement pick (`ArenaJudgement._pick`) all use it.
  - Creatures without `prefers` keep the older rules.
- **API:**
  - `ArenaMatch.abilities(key)` lists every active ability in template order.
  - `ability(key, id)` gives one ability; with no id, the first.
  - Each entry adds `tags`, `field` and `held` to the older fields.
- **Plans:** a plan's `"ability"` may name an `"id"` and, for point abilities, `"x"` and `"y"`. `{"target"}` alone and `{"none": true}` work as before.
- **Fighting freely:** the creature tries its abilities in template order (its priority). It skips:
  - one that is not ready, or that it would not pay for (`spends_freely`);
  - one tagged `low_hp` while it is above 40 % HP;
  - a field it already holds.
- **Each ability's use** (`_free_use`):
  - heal or buff an ally;
  - fields, taunts and howls when a foe is near;
  - traps when the foe has a bench and its landing ground is in reach;
  - breakers on a field or buff holder, or on a trap;
  - otherwise the preferred foe in reach.
- **The arena screen:**
  - The plan picker lists its own call, hold back, then every ability with its targets and costs.
  - The battle card shows each ability's state.
  - The UI tour recruits Cragbulk to show three abilities.

## 8.5 Approximations

- **Fields are centred on the caster**, not fixed to a point. They move with it and end when it faints, is recalled or is dispelled.
- **Landing triggers are not gated on landing.** Startle and Dread Howl are ordinary abilities with cooldowns, not "on first landing only".
- **The pivot** falls back and speeds away. It does not recall the creature to the bench.
- **Forced retreat** is a fall back plus a morale hit. It is not a forced swap: the sim has no command to switch a foe's creature.
- **Survive a blow** is a one-charge heal when low. It is not "survive at 1 HP".
- **A taunt redirects all of the target's fire,** area fire included, not only single-target moves.
- **Weather acts on element strikes:** ability strikes, plus the speed and damage of creatures of the boosted element. Weapon fire is kinetic, so rain does not change a natural weapon's damage.
- **Traps slow creatures that land on them;** they do not damage them. Placing a trap crushes for 3, as for any placed terrain.
- **The priority striker** (Frost Flicker) is fast and winds up in 0.3 s. It does not literally ignore fields.
- **An arcing burst over a line** becomes a burst in a circle.
- **The AI aims traps at its idea of the foe's landing ground:** where the AI's own landing rule would put a switch-in. A human who places switch-ins elsewhere in the deploy arc dodges them.

## 8.6 Tuned by the tournament workshop (sw-l1su.72)

The numbers in the tables above are the tuned ones; `09-tournament-workshop.md` has the rounds and their results.

- **Fields:** rain and sun last 5 turns (were 8), with a 24 s cooldown, so they are down for 3 turns between casts. Inside the rain, Tide creatures move 20 % faster (was 60 %) and shoot 10 % sooner (was 20 %); rain and sun make the boosted element hit 15 % harder (was 25 %). Undertime's cooldown is 21 s (5 turns up, 2 down), Short Hours 15 s, Slipstream 18 s, Numbing Chill 12 s.
- **Weapons (shared with the roster's bodies):** every creature weapon hits about 1.6 times as hard: fangs 8, rending bite 13, flung spines 5, lobbed glob 11, spine barrage 3, fan of slag 3, arcing shower 5, glare beam 14, spray jet 5.
- **Abilities:** Mending Breeze heals 16 (was 22) on a 6 s cooldown (was 3 s); Riptide Spray has power 18 (was 24).
- **Creatures:** Solarhorn attack 112 and HP 60 (were 125 and 66); Gloamshell attack 108 (115); Torrentail attack 105 (115); Drizzlecrest HP 60 (68); Eddyfin HP 56 (62). More HP for the weakest: Thistleward 100 and attack 100, Flickerfrost 56, Flarewing 68 and attack 125, Nightrender 52, Chillmire 88, Screeback 100, Bouldergrudge 98, Slagbellow 80, Breezeling 52, Rubblejaw 84, Snapshade 66.
- **Team C** leads its slow mode (Twilmantle and Bouldergrudge): led with Flarewing, Short Hours slowed its own fast partner.

## 8.6a Retuned in the 54-creature pool (sw-l1su.73)

When the first 26 were brought to this depth (`10-roster-upgrade.md`), all 54 were tuned together in pool tournaments. The lineup's own outliers moved too (HP and attack only; no ability changed):

- **Down:** Duskvolley HP 52 and attack 104 (were 62 and 125), Stormquill HP 45 and attack 102 (48, 120), Clearwing HP 54 (80), Blazerunner attack 108 (130), Blusterhorn HP 56 (66), Solarhorn HP 52 and attack 90 (60, 112), Gloamshell HP 78 and attack 90 (85, 108), Bloomwarden HP 70 (85), Torrentail attack 100 (105).
- **Up:** Hushclaw HP 76 (48), Thistleward HP 128 (100), Flickerfrost HP 72 and attack 130 (56, 125), Screeback HP 128 (100), Nightrender HP 64 (52), Chillmire HP 110 (88), Lurebloom HP 114 (90), Gustjinx HP 64 (58).

The before and after team matrices are in `10-roster-upgrade.md` §10.5.

## 8.6b Rain and Sap Bloom (sw-l1su.76)

Team E (Weather) still beat the field about 0.83. Swapping Drizzlecrest out dropped it to 0.49, but halving rain's reach on the team (below) moved E only to 0.74-0.79, and swapping out Eddyfin, Clearwing or the lead order kept E at 0.56-0.77, so the edge is the sheet as a whole (`09-tournament-workshop.md` §9.7).

- **Downpour:** Tide damage taken +10 % (was 15 %), Ember damage taken -25 % (35 %); Tide creatures in the rain move 10 % faster (20 %) and no longer shoot sooner; Drizzlecrest itself keeps +20 % speed and 10 % quicker shots. Drizzlecrest HP 64 (60), as its pool rate was at 0.41 (68 after the next round).
- **Sap Bloom** cooldown 9 s (was 6 s): Bloomwarden was 0.67 in the pool, now 0.63.
- **Sheets (owner decision):** A, D and F each carry a Volt or Bloom striker against Tide: Coilback on A (for Slagbellow) and F (for Clearwing), Pollenpod on D (for Lurebloom). With them Solarhorn attack 80 (85), Blazerunner 100 (108) and Duskvolley 94 (98), the pool's top attackers. Team E then 0.565 against the field (AI leads and loadouts).
- **After the battle-effect rules (b56fabcf)** the 64-creature pool widened to 0.28-0.68, artillery high. Two rounds: Coilback attack 96 and HP 48 (102, 54), Solarhorn attack 85 and HP 47 (90, 52), Duskvolley attack 98 and HP 47 (104, 52), Stormquill attack 96 (102), Gloamshell attack 84 and HP 72 (90, 78), Reverine HP 66 (72), Bilemaw HP 90 (96); up: Shoalclaw HP 120 and attack 114 (98, 100), Flickerfrost HP 86 (72), Thornback HP 110 (94), Nightrender HP 70 (64), Pebblewarden HP 128 and attack 118 (120, 112), Mirefang HP 72 (66), Drizzlecrest HP 68.

## 8.6c Altitude and burrow (sw-l1su.118, .119)

Blusterhorn carries Take Wing (into low air until tired) as a third ability; Clearwing had it first, and team E jumped from 0.60 to 0.82 against the field, so it went. Flickerfrost tried Skip Step (a short hop), but its own bites missed while it hopped, so it went to Glintwing (roster). Stormquill's shots reach the air (`keywords: ["reach_air"]`). From the roster: Zephyrkit, Driftmantle and Murkveil also take wing, Squallbeak shoots into the air, Cindermole burrows (Burrow and Burrow Strike, after Flare Burst) and Quarrymaw carries Tremor. The team sheets are unchanged; with AI leads and loadouts they play as before (A .505 B .535 C .22 D .59 E .60 F .55). See 00-overview.

## 8.7 Not done

- **Sprites:** every lineup creature borrows another creature's sprite block. Painting them is a follow-up bead.
- **Workshop:** team-against-team play is `hx arena tourney` (sw-l1su.72, `09-tournament-workshop.md`); the team sheets are not a workshop scenario set.

Tests: `tests/api/test_arena_lineup.gd` and `tests/api/test_arena_abilities.gd`.
