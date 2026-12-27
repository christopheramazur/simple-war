# 09 The tournament workshop

Status: **done** (sw-l1su.72). The competitive lineup (`08-lineup.md`) was played team against team with both sides on autoplay and tuned until the results *roughly* follow the targets of `research/competitive-teams.md` §5 and §7. Some targets are met, most are close, and a few are missed for structural reasons (§9.5); those have beads.

## 9.1 The runner

- **The command:** `hx arena tourney` (verb `~/harness/src/hx/commands/arena.py`, report `~/harness/src/hx/arena.py`). It starts `--jobs` headless Godot processes on `src/tools/arena_tournament.gd`, each playing every `--jobs`-th match, and writes one JSON line per match plus `summary.json` to `harness/data/arena/<stamp>-<label>/` (ignored by git). `hx arena report [DIR]` prints a run again.
  - `--format 1v1|2v2|3v3` (default 2v2), `--seeds N` (or `A-B`, `a,b,c`), `--jobs N` (default 8), `--label NAME`, `--ticks N` (the turn length, one of the format's `turn_lengths`; default the format's, 30; each match row records its `ticks`).
  - `--mode teams` (default): every ordered pairing of `--teams` (default `A,B,C,D,E,F`) from `data/sim/arena_teams.json` (or `--sheets PATH`), mirrors included. Each pairing is played from both sides, so west/east and play order cancel out.
  - `--mode pool`: `--matches` random lineups of six per seed, drawn from the 28 lineup creatures (`--pool all` adds the 26 roster creatures). This gives per-creature win rates free of the team they sit in.
  - `--limit N` overrides the format's turn limit.
  - One match takes 8 to 11 s of one core; 360 matches (2v2, 10 seeds) take about 4 minutes on 16 jobs.
- **Both sides on autoplay:** `ArenaMatch.autoplay` (new) plays the human side by the same rules as the AI handler (`_handler_commands(player)`, the old `_ai_commands` made per side): every creature judges an AUTO order and makes its own ability call; a creature under 35 % HP is switched for the healthiest bench creature over 60 %; a faint is filled with the healthiest bench creature. Orders, switches and fills given to `play_turn` are ignored. `ArenaMatch.playback = false` skips the replay frames.
- **Asymmetries checked:**
  - Before: the human side never switched and filled by roster order, the AI side switched and filled by health. Autoplay removes that.
  - West/east: side 1 won 55.7 % at baseline (a side bias that the old balk/edge dance favoured); after round 2 it is 50 to 54 %, inside the noise of 360 matches. Every pairing is still played from both sides.
  - Judgement draws hash the seed, turn and creature key, so the two sides draw differently but alike in distribution.
- **What it reports** (`arena.summarize`):
  - the A-F matrix: the row team's win rate against the column team, both sides pooled, a draw half a win;
  - each archetype against the field (mirrors left out);
  - each creature's win rate over the matches it took the field in, and its usage (the share of matches it took the field in);
  - game length: median, P10, P90 and max of turns, and of *contact turns* (from the first turn with damage to the end);
  - the turn-limit share (stalemates), the share that sat idle for its last 10 turns, and matches over 50 turns;
  - landing-window kills: switch-ins that fainted before they could act (`before act`) or within one turn of it (`window`), for voluntary switches and for all switch-ins (forced fills included);
  - the §7 targets that the runner can measure, marked met, close or missed.

## 9.2 Game length: how our turns map to theirs

Our turn is 3 s of simultaneous real-time play. In that time a creature fires one to three volleys and, at the sw-l1su.70 costs, uses about one ability: about one competitive turn's worth of actions once the sides are in contact. Two differences remain, and the mapping takes both:

- **Approach:** the sides start 83 m apart, so the first damage comes on turn 2 or 3. Game length is counted in *contact turns*, from the first turn with damage.
- **Bring size:** a VGC game brings 4 creatures a side, ours bring 6 (the loser must lose 6, not 4). The research's turn counts are scaled by 6/4.

So the targets in our turns are: 2v2 contact median 10 to 15 (P10 about 7, P90 about 21; research 7-10, P10 5, P90 14); 1v1, which is singles with a bench of six, the research's OU singles median of 20 to 30 (no scaling: OU brings six); 3v3, between the two. Whatever the mapping, a 2v2 over 50 turns is too long, and a match that reaches the turn limit is a stalemate.

## 9.3 Tuning rounds (2v2, 10 seeds, 360 matches each)

The order was the research's loop: field durations, landing delay, cooldowns and costs, then damage, HP and ranges, then individual creatures. Two structural fixes came first, because the stalemates were not a tuning problem. Columns: turns median (P10-P90); contact median; turn-limit share; side-1 win; landing-window kills, voluntary / all switch-ins; each team against the field; then the §7 pairs 4 to 8 (A v B, B v D, D v A, F v B, F v D).

| Round | Turns | Contact | Cap | Side 1 | Landing | Field A B C D E F | 4 5 6 7 8 |
|---|---|---|---|---|---|---|---|
| baseline | 53.5 (30-90) | 51 | 0.306 | 0.557 | 0.008 / 0.046 | .64 .50 .13 .59 .95 .19 | .95 .50 .75 .05 .20 |
| 1 heal read | 49 (29-90) | 47 | 0.206 | 0.543 | 0.005 / 0.044 | .50 .46 .06 .54 .98 .46 | .95 .40 .75 .10 .60 |
| 2 cornered, landing spot | 44 (27-90) | 42 | 0.175 | 0.503 | 0.036 / 0.077 | .47 .36 .05 .59 .98 .55 | 1.0 .10 .95 .30 .95 |
| 3 fields | 43.5 (25-90) | 41 | 0.167 | 0.510 | 0.033 / 0.082 | .46 .43 .01 .56 .97 .57 | .80 .10 .90 .30 .95 |
| 4 landing damage | 44 (25-90) | 42 | 0.181 | 0.520 | 0.031 / 0.076 | .46 .46 .01 .57 .96 .54 | .80 .10 .90 .15 .90 |
| 5 costs | (no change, see below) | | | | | | |
| 6 weapon damage | 35 (22-90) | 33 | 0.136 | 0.510 | 0.048 / 0.085 | .40 .52 .05 .57 .98 .48 | .65 .25 .80 .10 .70 |
| 7 the clock | 29 (20-47) | 26.5 | 0.022 | 0.510 | 0.049 / 0.096 | .39 .51 .04 .48 .96 .63 | .58 .35 .65 .45 .90 |
| 8 creatures, C leads | 31 (21-47) | 28 | 0.022 | 0.525 | 0.038 / 0.098 | .36 .53 .12 .44 .95 .59 | .65 .35 .80 .20 1.0 |
| 9 weather, E and the weakest | 32 (22-50) | 29.5 | 0.031 | 0.542 | 0.035 / 0.089 | .38 .52 .17 .39 .92 .62 | .65 .55 .75 .40 1.0 |

What each round changed, and why:

1. **Heal read (code, `ArenaMatch.creature`).** A creature's HP left was `hp_max - hp_lost`, and the squad's `hp_lost` only ever counts damage, so a healed creature still looked wounded: the AI's switch rule kept recalling it, healers kept healing full allies, "wounded" preferences chased healthy foes and the turn-limit score undercounted healers' sides. HP left is now the sum of its unit's own HP. The cap share fell from 31 % to 21 % and Bastion (F) rose from 0.19 to 0.46 against the field.
2. **Cornered, and the landing spot (code).**
   - *Cornered* (`ArenaJudgement`): a creature that balks and would withdraw, but whose fall back gains less than 8 m (`CORNERED_M`: its back is to the field's edge), turns and fights (`obey: "cornered"`). Traces showed wounded wardens and artillery falling back to their own edge and sitting there, out of reach, while the foe did the same.
   - *Landing spot* (`ArenaMatch.landing_spot`): the AI handler lands a switch-in in the place of the creature it recalls (a fill: beside its creatures still on the field), pulled into its deploy arc, as a switch-in takes its slot in a turn-based battle. It used to land on the format stand, far from the fight. Traps now aim where the foe's handler would land (`landing_point`). Landing-window kills rose from 0.5 % to 3.6 % of voluntary switches, and the side bias went (0.557 to 0.503).
3. **Field durations (data).** Rain and sun 8 turns to 5 with a 24 s cooldown (they were permanent: cooldown equal to duration); Undertime 15 to 21 s cooldown, Short Hours 9 to 15 s, Slipstream 12 to 18 s, Numbing Chill 9 to 12 s; Tide creatures in the rain 60 % to 30 % faster and 20 % to 15 % quicker shots. Small effect: the fields were not what decided matches.
4. **Landing delay (data).** `landing_damage_pct` 125 to 175 in every format. No measurable effect at the old damage: a fresh creature with 60+ HP is rarely killed within a turn of landing. It was kept, as it points the right way once damage rose (round 6).
5. **Cooldowns and costs: no change.** A probe of 566 creature-turns on the field (fighting freely) found an ability or maneuver used on 57 % of them, no ability ready on under 1 %, the creature's pools too low to pay on 0 %, and Morale Broken (which stops free use) on 12 %. Pools are not the bottleneck, so cheaper or faster abilities would not shorten matches.
6. **Weapon damage (data).** Every creature weapon about 1.6 times as hard (`08-lineup.md` §8.6). Ability strikes were already at the research's two-hit scale (power 30 to 48 against HP 45 to 92); the weapons' chip in between was the slow part. Median 44 to 35 turns.
7. **The clock (code and data).** The remaining stalemates were a standoff: each side's wardens and artillery balk at closing in (danger over nerve), fall back, recover, approach and balk again, so both sides hover out of reach. A format's new `clock` (`{"from_turn", "nerve_per_turn"}`, `ArenaJudgement.clock_nerve`) adds nerve every turn from `from_turn` on: 2v2, 3v3 and 6v6 from turn 15, 1v1 from turn 30, 5 a turn. The creature's reading says so ("The clock: +N nerve"). Cap share 13.6 % to 2.2 %, median 35 to 29, P90 90 to 47.
8. **Creatures and C's leads (data).** From a pool run (300 random-lineup matches) after round 7, the outliers: Clearwing 0.67, Torrentail 0.63, Solarhorn 0.63, Gloamshell 0.57 high; Thistleward 0.35, Flickerfrost 0.36, Flarewing 0.37, Nightrender 0.37, Chillmire, Screeback and Bouldergrudge 0.40 low. Mending Breeze heals 16 on a 6 s cooldown (was 22 on 3 s), Riptide Spray power 18 (24), Solarhorn and Gloamshell lose some attack, and the weak ones gain HP. Team C now leads its slow mode (Twilmantle and Bouldergrudge): with Flarewing beside it, Short Hours slowed its own fast partner.
9. **Weather and team E (data).** E still beat the field 0.95. An ablation (E with each of Drizzlecrest, Solarhorn or Torrentail swapped out, against A, B, D and F) kept every variant at 0.62 to 0.80, so no one creature carries it (§9.5). Rain and sun's element boost 25 % to 15 %, rain's speed for Tide 30 % to 20 % and its shot rate 15 % to 10 %; Torrentail attack 105, Drizzlecrest HP 60, Eddyfin HP 56; HP for Slagbellow, Breezeling, Rubblejaw and Snapshade.

## 9.4 Final numbers against the §7 targets

Confirmation runs after round 9: 2v2 teams at 30 seeds (1080 matches, both sides of every pairing), a 2v2 pool run (300 random-lineup matches), and 3v3 and 1v1 teams at 5 seeds (180 matches each).

**2v2, 30 seeds.** The row team's win rate against the column team. Side 1 won 52.1 % and 0.7 % were draws.

| | A | B | C | D | E | F | Field |
|---|---|---|---|---|---|---|---|
| A Inversion | .50 | .64 | .76 | .23 | .00 | .15 | .357 |
| B Gale | .36 | .50 | .78 | .55 | .33 | .55 | .515 |
| C Hybrid | .24 | .22 | .50 | .25 | .00 | .15 | .172 |
| D Balance | .77 | .45 | .75 | .50 | .00 | .00 | .393 |
| E Weather | 1.0 | .67 | 1.0 | 1.0 | .50 | .94 | .922 |
| F Bastion | .85 | .45 | .85 | 1.0 | .06 | .50 | .642 |

| Format | Turns median (P10-P90, max) | Contact median (P10-P90) | Turn limit | Over 50 turns | Landing-window kills, voluntary / all |
|---|---|---|---|---|---|
| 1v1 | 75 (46-120, 120) | 71.5 (43-114) | 15.6 % | 85 % | 3.4 % / 7.1 % |
| 2v2 | 31.5 (22-48, 90) | 29 (20-45) | 2.8 % | 8.2 % | 3.1 % / 9.3 % |
| 2v2 pool | 28 (20-42, 90) | 26 (18-39) | 0.7 % | 2.7 % | 5.2 % / 10.0 % |
| 3v3 | 22 (16-37, 80) | 20 (14-34) | 2.8 % | 2.8 % | 3.4 % / 7.0 % |

The 2v2 baseline was 53.5 turns (30-90), with 30.6 % at the turn limit and 54 % over 50 turns.

**Creatures (2v2 pool run, about 120 fielded matches each).**
- **Spread:** median 0.46, 7 of 28 inside 45-55 %, range 0.36 (Bouldergrudge) to 0.63 (Clearwing). After round 7 the range was 0.35 to 0.67.
- **High:** Clearwing .63, Bloomwarden .62, Stormquill .62, Duskvolley .61, Gloamshell .60, Solarhorn .60.
- **Low:** Bouldergrudge .36, Lurebloom .37, Rubblejaw .38, Twilmantle .39.
- **In team play** a creature's rate is mostly its team's: E's three are at 0.85, C's three at 0.23.

| # | Target | Value | Verdict | Why |
|---|---|---|---|---|
| 1 | Creature win rates 45-55 %, median 49-51 | pool: 7 of 28 inside, 0.36-0.63, median 0.46 | close | The spread halved from baseline team play. The tails are support creatures that heal (high) and slow bruisers (low). Another creature round would narrow it. |
| 2 | No creature in more than 45-50 % of top lineups | pool usage 0.35-0.46 | met (trivially) | Lineups are random here, and the team sheets fix usage by design. Not a real test until lineups are chosen. |
| 3 | Speed-control teams 60-80 % of top lineups | not measured | — | No lineup choice: the six sheets are fixed. |
| 4 | Inversion vs Gale 45-55 % | 0.64 (1v1 0.40) | missed | Undertime slows all six of B's fast creatures. |
| 5 | Gale vs Balance 40-50 % | 0.55 | close | |
| 6 | Balance vs Inversion 50-60 % | 0.77 | missed | D's Hushclaw and Gustjinx break or mute Undertime, as designed; the margin is too large. |
| 7 | Bastion vs Gale 55-65 % | 0.45 (1v1 0.60) | close | |
| 8 | Bastion vs Balance 35-45 % | 1.00 | missed | Balance cannot break Bastion's heals and walls: D's aces trade into F's sustain, and the clock forces them in. |
| 9 | No archetype more than 8 points from 50 % | E 0.92, C 0.17 | missed | E is sw-l1su.76 and C is sw-l1su.78 (§9.5). The others: A .36, B .52, D .39, F .64. |
| 10 | 2v2 median 7-10 turns (P10 5, P90 14) | contact 29 (20-45), against a mapped target of 10-15 (7-21) | missed, but no stalemates | About twice the mapped length. 8 % still run past 50 turns (was 54 %). |
| 11 | 1v1 / 6v6 median 4-7 / 14-20 | 1v1 contact 71.5, 3v3 contact 20 | 3v3 close, 1v1 missed | Our 1v1 is singles with a bench (OU, 20-30 mapped), and it runs long (sw-l1su.79). 6v6 was not run: there is no `ArenaMatch` scenario for it. |
| 12 | Bo3 favourite at p 0.60 | ~65 % | (maths) | Not a simulation target. |
| 13-15 | Lead choice, speed-control exchange | not measured | — | The AI has no preview or lead choice (sw-l1su.78). |
| 16 | Stun or redirector in 60 %+ of top lineups | 5 of 6 sheets carry Startle, a taunt or both | met by design | |
| 17 | Mirrors decided by a speed tie below 20 % | not measured | — | Ties are not logged. |
| 18 | Best entrant 75-85 % | E 0.92 | missed | Too strong (as in 9). |
| 19 | At least 5 lineups within 3 points of the best | 0 | missed | E is 28 points clear. |
| 20 | Switch-ins killed in the landing window: 8-15 % of 2v2 swaps | 3.1 % of voluntary switches, 9.3 % of all switch-ins (fills included) | close (all), missed (voluntary) | Foes prefer the wounded, not a fresh lander (sw-l1su.79). |
| — | No stalemates | 2v2 2.8 % at the limit (pool 0.7 %), 3v3 2.8 %, 1v1 15.6 % | close (1v1 missed) | Was 30.6 % in 2v2. |

## 9.5 What is still off, and what would fix it

- **Team E is far too strong (sw-l1su.76).**
  - **Numbers:** 0.92 against the field in 2v2, 0.90 in 3v3, 0.94 in 1v1.
  - **No single creature carries it:** E with Drizzlecrest, Solarhorn or Torrentail swapped out still beats A, B, D and F 0.62 to 0.80.
  - **Likely structural causes:**
    - every E creature is medium or fast pace, and medium pace is untouched by Undertime and Short Hours, the plan of A and C;
    - Tide resists Stone and Volt, while the lineup's hardest strikes are Stone (five creatures);
    - two weather setters keep rain or sun up nearly all the time;
    - Clearwing and Eddyfin (0.66 to 0.73 in team play) both sit on E.
  - **Fixes:** inversion fields that act on medium pace too, a Bloom or Ember striker on the A, D and F sheets, and one setter per sheet.
- **Team C is far too weak (sw-l1su.78).**
  - **Numbers:** 0.17 against the field. Leading the slow mode helped (0.04 to 0.17).
  - **Cause:** its plan is to read the foe at preview and lead the fast or the slow mode, but the AI always leads the sheet's first two.
  - **Fix:** a preview lead choice for the AI handler. It would also make targets 13 to 15 measurable.
- **The archetype cycle is not reproduced.**
  - **Numbers:** Bastion beats Balance 1.0 (target 0.35 to 0.45); Balance beats Inversion 0.77 (target 0.50 to 0.60).
  - **Cause:** Balance's aces cannot out-damage Bastion's heals and walls before the clock forces them in.
  - **Fix:** the next creature levers are more strike power for D's aces (Duskvolley, Granitusk) or a heal cut for Bastion. Do this after E is fixed, as E distorts every other row.
- **Game length is about twice the mapped target.**
  - **Numbers:** the 2v2 contact median is 29, against 10 to 15. The stalemates are gone, but kills are slow.
  - **Levers left:**
    - Pools are not the bottleneck (§9.3, round 5), so cheaper abilities will not help.
    - Raise ability strike power (the ability texts quote power, so they change with it) or take a second weapon step.
    - Morale is Broken on about 12 % of creature-turns, which stops free ability use and makes creatures balk. A slower Morale drain (`arena_rules.morale_rate_per_s`, now 1.2) is a candidate.
- **1v1 runs long (sw-l1su.79).**
  - **Numbers:** median 75 turns, 15.6 % at the limit.
  - **Tried:** a clock from turn 15 instead of 30 did not help (72 turns, 17.8 %).
  - **Cause:** one creature at a time kites, and the AI switches 12.7 times a match.
- **Few voluntary switch-ins are killed in the landing window (sw-l1su.79).**
  - **Numbers:** 3 to 5 %, against 8 to 15 %.
  - **What helped:** landing in the recalled creature's place, and 175 % landing damage.
  - **Cause:** foes keep shooting the wounded creature they were already on.
  - **Fix:** a "landing" targeting preference.
- **A sim gap found on the way (sw-l1su.77).**
  - **Problem:** heals never lower the squad's `hp_lost`, so the sim's `hp_below_pct` conditions treat a healed creature as still wounded. This affects Slag Fan's second splash, Culling Dash, Avalanche Rush and Last Gasp.
  - **Status:** `ArenaMatch` has read the units' own HP since round 1. The sim fix changes hashes, so it has its own bead.
- **Not measured:** lineup usage in chosen lineups (targets 2 and 3), the speed-control exchange (15), speed ties (17), and 6v6 (no `ArenaMatch` scenario for it).

## 9.7 The AI handler's doctrine and the move library (sw-l1su.104, .78, .76)

2v2 teams, 10 seeds, 360 matches each, unless marked. `--leads ai --loadouts ai` is how the arena screen's AI side plays (`ArenaMatch.prepare_ai`); the default columns keep every side on its sheet's own kits and lead order.

**The balance baseline from now on (owner decision, 2026-12-12):** balance rounds tune against the AI's own leads and loadouts, `hx arena tourney --leads ai --loadouts ai`, not the sheets' own kits and lead order. That is how the arena's AI side plays. The tourney's defaults (`sheet`, `default`) stay for comparing against older runs.

| Run | Field A B C D E F | Turns median (P10-P90) | Side 1 | Landing kills voluntary / all |
|---|---|---|---|---|
| baseline (sheet leads and kits, `20261210-232910-ai-baseline-2v2`) | .39 .52 .28 .45 .86 .51 | 31 (22-50) | .528 | .024 / .071 |
| matchup switch and landing target (`20261211-040650`) | .32 .60 .29 .50 .77 .53 | 32 | .535 | .021 / .071 |
| side 1 only picks its leads (`--leads p1`, `20261212-122428`) | .39 .55 .31 .37 .83 | 31.5 (22-49) | .522 | .030 / .083 |
| AI leads and loadouts, damage before buffs (`20261212-123207`) | .23 .63 .43 .28 .75 .68 | 34 (22-51) | .543 | .021 / .081 |
| rain halved, Sap Bloom 9 s (`20261212-131141`) | .32 .65 .31 .45 .79 .49 | 32 (21-50) | .557 | .024 / .072 |
| after the battle-effect rules (b56fabcf), sheet kits (`20261212-165845`) | .38 .61 .36 .34 .80 .52 | 33 (21-51) | .552 | .018 / .072 |
| the same, AI leads and loadouts (`20261212-170550`) | .49 .85 .45 .20 .65 .36 | 26 (16-45) | .487 | .036 / .100 |
| AI loadouts keep own abilities first (`20261212-173700`) | .47 .69 .30 .36 .67 .51 | 28.5 (18-49) | .507 | .027 / .083 |
| creature round, sheet kits (`20261212-174234`) | .32 .64 .36 .34 .82 .52 | 34 (22-51) | .537 | .021 / .070 |
| **new baseline** (AI leads and loadouts), A, D and F gain a Volt or Bloom striker (`20261212-200318`) | .48 .54 .18 .63 .70 .47 | 32 (21-54) | .533 | .020 / .077 |
| the same, Solarhorn, Blazerunner and Duskvolley attack down (`20261212-201026`) | .515 .53 .23 .635 .565 .525 | 32 (21-55) | .553 | .021 / .072 |
| after melee v1 (b90f5a95), the new baseline (`20261212-203106-melee-baseline`) | .595 .515 .21 .53 .59 .56 | 31 (19-57) | .495 | .028 / .079 |

What changed, and what it showed:

- **Leads (.78).** The AI's own lead choice lifts C, the team built on it, from 0.28 to 0.30-0.45. Picking leads on one side only does not move the side's win rate (0.522 against 0.528), so leads are not a free edge.
- **Matchup switch and landing target (.35, .79).** Voluntary landing kills stay at 2-4 %: a switch-in recovers inside its own turn, and only the next turn's first ticks are a window. With AI loadouts (more burst) all switch-ins are killed 8-10 % of the time, inside the target; voluntary ones are not.
- **Loadouts (.104).** The first picker put self-buffs before strikes, and fighting freely uses the first move in order that has a use, so library strikes were never cast (0.0 a creature). It then put library moves before a creature's own, and Hushclaw stopped casting Unweave. Both fixed (13-move-library §13.5). With AI loadouts the sheets stop being what they were tuned as: after the battle-effect rules, B rose to 0.85 and D fell to 0.20; with own abilities first, 0.69 and 0.36.
- **Team E (.76).** E 0.86 to 0.67-0.82 depending on kits. An ablation (`20261212-124853`, 5 seeds) put E without Drizzlecrest at 0.49, but halving rain's team-wide effect (Tide speed 20 % to 10 % and no quicker shots for allies, Ember resist 35 % to 25 %, Tide damage taken 15 % to 10 %) moved E only to 0.74-0.79, and a second ablation (`20261212-132611`, 4 seeds: lead order, Eddyfin, Clearwing) kept every variant at 0.56-0.77. The edge is the sheet: three Tide creatures of medium or fast pace against sheets whose plans (slowing fields, Stone strikes) do not reach them. The owner's call: give A, D and F a Volt or Bloom striker rather than cap E. Coilback replaced Slagbellow on A and Clearwing on F, Pollenpod replaced Lurebloom on D (every lineup creature is still on a sheet). Under the new baseline E fell to 0.70, and to 0.565 once the pool's three top attackers (Solarhorn 85 to 80, Blazerunner 108 to 100, Duskvolley 98 to 94) came down. Five sheets now sit at 0.515-0.635; C, the dual-mode sheet, is the outlier at 0.23 (sw-l1su.115).
- **Team C (sw-l1su.115), doctrine levers tried** (6 seeds each, new baseline): a field is now cast only when it suits the creatures on the field (`fields.min_fit_pm` 0, `ArenaAI.field_worth`: Twilmantle no longer bends time for slow foes beside its own fast partner) — C 0.20, the rest unchanged; lead weights matchup 400 and field fit 2000 — C 0.20; support role damage weight 800 — C 0.20; `own_pm` 2500 (creatures keep their own kits) — C 0.30, but only because F fell to 0.18-0.27 (Screeback's walls and Thistleward's Drowse Dart came back), C against A, B and E unchanged. C loses to A, B and E at 0.08-0.25 whatever the AI weights; its creatures are 0.40-0.53 in the pool. The levers left are the sheet or the creatures.
- **The library in play.** Random loadouts over all 64 creatures (`20261212-123920`, 600 matches): creatures 0.38-0.66, kinds 0.39-0.64; the outer kinds moved one step (13-move-library §13.7).
- **Creatures after the battle-effect rules.** The pool (`20261212-171035`, 600 matches, default kits) widened to 0.28-0.68: artillery (Coilback, Solarhorn, Duskvolley, Stormquill, Gloamshell) high, Shoalclaw, Flickerfrost, Thornback and Pebblewarden low. Two rounds of HP and attack (08-lineup §8.6b and the generator) followed. The last pool run, on main after the flight and ward rules too (`20261212-175755-r11-pool`, 540 of 600 matches: the machine was shared and the last shards hit the hour limit): creatures 0.35-0.70, median about 0.48, 50 of 64 inside 0.40-0.60. Still out: Blazerunner 0.70, Duskvolley 0.65, Solarhorn and Gildwing 0.64, Coilback 0.62 high; Flickerfrost and Zephyrkit 0.35, Shoalclaw and Jolthorn 0.36 low. Each creature played about 100 matches, so a rate is good to about ±0.05.
- **1v1 (.79)** was not re-run: at the shared machine's pace a 5-seed 1v1 run would take hours. Its last numbers are §9.4's (median 75 turns).

### 9.7.1 1v1 and the landing window (sw-l1su.79)

1v1, 5 seeds, 180 matches, AI leads and loadouts:

| Run | Turns median (P10-P90) | Turn limit (idle) | Landing kills voluntary / all |
|---|---|---|---|
| before (`20261212-220538-1v1-base`) | 80.5 (47-120) | .311 (.183) | .017 / .069 |
| 1v1 `landing_ticks` 24, terrain only when close, bursts centred (`1v1-final`) | 76 (41-120) | .267 (.178) | .041 / .102 |

- **Landing window:** 1v1's `landing_ticks` 10 to 24, so a switch-in's recovery runs into the next turn, where the foe can answer it. 2v2 with the same change (6 seeds) moved all switch-ins killed .079 to .096 but voluntary not at all and side 1 to 0.61, so 2v2, 3v3 and 6v6 keep 10.
- **Tried and dropped:** the 1v1 clock from turn 20 at 10 nerve a turn; 1v1 leads that avoid supports and controllers; a ranged creature closing half the gap to its band (1v1 median 91).
- **What is left:** most idle limits are mirrors (two Blazerunners, two Twilmantles, two Drizzlecrests). A probe shows two Blazerunners never hurting each other: they read each other hidden at 14-29 m in arena_vale's cover, overshoot each other's band every turn (13 to 29 m), and when made to close in, lock at 11.7 m under ATTACK orders and still deal no damage. That is sim-side (fire or line of sight in shared cover), filed as sw-l1su.120.
- 2v2 with terrain-when-close and burst centring (`2v2-burst-ground`, 10 seeds): A .505 B .535 C .22 D .59 E .60 F .55, median 32, landing kills .027 / .074: no team moved out of range.

## 9.8 Arena counters and the seat check (sw-l1su.36, arena 03 step 18)

Every match record carries `arena`: the `SimMetrics` arena counters by side (damage share, status stack-turns, switches, forced switches, fall-backs, distance moved; arena 03 §7.2), watched read-only through `WorkshopRun.watch`. The report prints their per-side means and `seat gap` (|side-1 win - side-2 win| over non-mirror matches, want 0.05 or less, arena 03 §7.3).

First reading, 2026-12-23, plain handler on both seats, 2v2, teams A-F, 6 seeds (216 matches): side-1 win 0.536 (gap 0.072, n 180); the 36 mirrors went 16 to 20 the other way (seat 1 0.44). The two lean in opposite directions and both sit inside sampling noise (about 0.075 on the gap at n 180), so no seat bias is shown; a 5-point bound needs about 1000 matches. Side 2 falls back more (6.4 against 4.7 per match), which is worth a look when stage A runs. Means: damage share 0.51/0.49, switches 3.4/3.5, forced 2.8/3.0, distance 496/500 m, status stack-turns near 0 (the A-F teams barely use status moves).

## 9.6 Tests

- **New:** `tests/api/test_arena_tournament.gd` checks that:
  - autoplay plays both sides and replays from its commands;
  - HP left counts heals;
  - the handler lands a switch-in in the recalled creature's place, pulled into the arc when it stood far off;
  - traps aim at that ground;
  - a cornered creature fights.
- **New:** `~/harness/tests/test_arena.py` checks that the report pools both sides, counts a creature only when it was fielded, and measures landing kills and game length.
- **Changed by the tuning:**
  - `tests/sim/test_arena_switch.gd`: landing damage is 175 (was 125).
  - `tests/api/test_arena_lineup.gd`: the preference test wounds a foe through its unit's HP, which is what HP left now reads. Blusterhorn gets up to 30 turns (was 14) to bring Shellguard within Crosswind Nip's reach.
