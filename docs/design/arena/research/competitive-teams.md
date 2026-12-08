# Competitive team composition research (2023-2026) for Creature Arena

Purpose: learn how modern competitive creature-battling teams are composed and how tournaments play out, then turn that into ORIGINAL role slots, team archetypes and tuning targets for Simple War's Creature Arena. Sections 1-5 are research and name Pokemon for analysis only. Sections 6 and 7 contain no Pokemon names, moves or designs.

Research date: December 2026. Evidence grades: [DATA] = a number from a primary or aggregator page; [TALLY] = my own count from a team list in a cited source; [QUAL] = qualitative community consensus; [EST] = my estimate, not sourced.

Honest limits: no source I could load publishes archetype-vs-archetype win matrices, Bo3 favourite rates, or average turns for doubles. Several pages (Bulbagarden, Bulbapedia, Pokemon Zone teams page) returned 403 and were not retried. Guide-site numbers (pokestats, vgccoach) are unverified and used only as qualitative signal. Matchup and length numbers marked [EST] are tuning targets, not facts.

---

## 1. Scope and the metagames sampled

| Scene | Format | Why it matters to us |
|---|---|---|
| VGC 2025 Worlds (Anaheim, Aug 2025) | Doubles, bring 6 pick 4, Regulation I (two restricted legendaries per team) | Highest-power environment: huge speed and spread damage, a "two ace" structure |
| VGC 2026 (Pokemon Champions game, Reg M-A then M-B) | Doubles, 6 pick 4, Mega evolution, Bo1 and Bo3 events | Most recent; lower raw power, role-based teams, speed control and first-turn flinch matter more |
| 2026 Worlds (San Francisco, 28-30 Aug 2026) | Reg M-B, 395 attendees, 8 + 3 Swiss rounds then X-2 cut | Latest top-cut data |
| Smogon Gen 9 OU (singles, ladder and tournaments) | Singles, full team preview, constant switching | Our 1v1/3v3/6v6 side: hazards, pivots, walls, win conditions |

Our 2v2 mode maps to VGC. 6v6 maps loosely to OU.

---

## 2. Team archetypes and how common they are

### 2.1 VGC 2025 Worlds, top 16 (Regulation I) [TALLY from the Victory Road top-cut table]

Counts across the 16 teams: Incineroar 11 (fast support: intimidate, first-turn flinch, pivot move), Shadow Rider Calyrex 10 (ace special spread attacker), Rillaboom 8 (terrain, priority, support), Koraidon 6, Zamazenta 6, Raging Bolt 6, Amoonguss 4 (redirection plus sleep), Flutter Mane 4, Ice Rider Calyrex 3, Miraidon 3, Urshifu-Rapid 3, Chien-Pao 3, Clefairy 3 (redirection).

My archetype grouping (judgement calls, rounded):

| Archetype | Teams | Share | Example |
|---|---|---|---|
| Two-ace "goodstuffs" offence (Calyrex-Shadow + bulky restricted attacker, redirection/support) | ~7 | ~45% | Mott 4th, Kelsch 6th, Brok 13th |
| Calyrex-Shadow + Koraidon fast offence with support | ~4 | ~25% | Evans 2nd, Harada 7th, Baek 10th |
| Ice Rider Calyrex or Lunala Trick Room (pure or hybrid) | ~4 | ~25% | Kimura 3rd, Tsukide 5th, Cischke 1st (hybrid) |
| Rain (Kyogre) | 1 | ~6% | Navarre 15th |
| Other | ~1 | ~6% | Izawa 11th |

Takeaways [TALLY]: nearly every top team had a flinch/intimidate support or a redirector, usually both. None was pure stall. The champion ran a hybrid of a fast mode and a Trick Room mode connected by a shared pivot.

### 2.2 VGC 2026 Champions format [TALLY from Pikalytics top-25 teams, Reg M-A]

I counted the archetype labels Pikalytics puts on its top 25 teams (a team can carry several):

| Label | Teams of 25 | Share |
|---|---|---|
| Tailwind | 13 | 52% |
| Sun | 9 | 36% |
| Trick Room | 9 | 36% |
| Rain | 2 | 8% |
| Snow | 2 | 8% |
| Sand | 1 | 4% |
| No label (balance / goodstuffs) | 4 | 16% |

Hybrids are common: several carry two or three speed-control labels. The best records (15-2 at the 2026 North America International, 15-1 at Indianapolis) were sun + Tailwind and sun + Trick Room. This is a "best records" list, not a field census, so it overstates strong archetypes.

Reg M-A usage (Pikalytics) [DATA]: the most used creature appears in 51.5% of teams, then 40.7%, 40.5%, 31.8%, 28.6%, 25.9%. MetaVGC names three buckets: hyper offence, balance, and "perish trap" (trapping plus a timer). Sun and sand are "loud", intimidate and Fake Out keep games slow and grindy, and a priority-blocker is repeatedly called vital [QUAL].

### 2.3 2026 Worlds top 16 (Reg M-B) [TALLY]

- A dark/steel bruiser (Kingambit) was on 15 of 16 teams. Garchomp on 10, Basculegion on 9, Sneasler on 7, Whimsicott (Tailwind-style support) on 7, Charizard-Mega-Y on 6, Floette-Mega on 5, Raichu-Mega-Y on 4.
- Two top-4 teams were near-identical priority-heavy offence builds (Froslass-Mega, Scovillain-Mega, Basculegion, Kingambit, Lycanroc, Sneasler).
- The champion (Yamazaki: Dragonite-Mega, Floette-Mega, Basculegion, Kingambit, Sneasler, Garchomp) was a balanced goodstuffs team, not a pure archetype.
- Format: 8 + 3 Swiss rounds then X-2. 9-2 made the cut; 8-3 barely. So roughly 75-85% Swiss win rate is needed to cut among 395 players [DATA].

### 2.4 Smogon Gen 9 OU (singles) [QUAL + DATA]

Community taxonomy: Superman (boots/spikes immune, chip and Knock-style attrition), Elephant-style bulky offence (hazard control and removal), Hyper Offence (a dedicated lead plus about five setup sweepers), Weather (rain, sun), Stall (attrition; "struggles to cover all matchups"), and the central Balance archetype, called the largest and the one with the most consistent matchup spread. The shared mental cycle (from an older-generation Smogon theory post): stall beats offence, offence beats balance, balance beats stall; hyper offence is punished by balance that can trade and pivot, and struggles against stall or bulky offence without the right tech.

Ladder usage, March 2026, 1,289,120 battles [DATA]: Great Tusk 30.6%, Kingambit 29.9%, Zamazenta 25.7%, Dragonite 23.6%, Gholdengo 22.0%; all of the top 25 are above 8%. A hazard-removing bulky stone attacker is the single most used role. In tournaments usage skews offensive: Dragonite 35.3% (vs 15.7% ladder), Zamazenta 30.4% (vs 11.0%), Ting-Lu 24.3% (vs 7.4%), while defensive pivots like Corviknight and Slowking-Galar are "left behind" [DATA/QUAL]. Lesson: strong players pay for speed and wallbreaking; bulk is overvalued on casual ladders.

---

## 3. Roles inside a team

Typical VGC team (6 brought, 4 picked): 1-2 aces, 1 fast support (flinch + debuff + pivot), 1 speed control, 1 redirector or priority/disruptor, 1 flexible bulky attacker. Typical OU team (all 6 in play): hazard setter, hazard remover, 1-2 pivots, 1-2 walls, a wallbreaker, a cleaner.

| Role | What it does | Why teams need it | What counters it |
|---|---|---|---|
| Speed control: Tailwind-style (doubles team speed ~4 turns) | Slower hard hitters move first | Speed decides most trades; a 4-turn window is a tempo swing | Kill or flinch the setter, speed-reduction, Trick Room |
| Speed control: Trick Room-style (reverses move order ~5 turns) | Slow, bulky, strong creatures strike first | Powers slow attackers that fit no fast team; wins speed mirrors | Taunt-style denial, first-turn flinch, priority, priority-immune blocker, stalling the window |
| Speed control: speed drop / Scarf | Lowers enemy speed or gives one fast attacker | Cheap and flexible | Punisher traits, hitting the setter first |
| Redirection | Draws single-target moves to a tanky ally | Protects a setter or sweeper for 1-2 turns | Spread moves, redirect-ignoring moves, killing the redirector, powder-immune types, Taunt |
| Disruption: first-turn flinch, intimidate, taunt, sleep | Steals a turn from one foe, debuffs the others | First-turn tempo is the biggest lever in doubles | Flinch-immune creatures, correctly timed Protect, mirror disruptor |
| Setup sweeper | Buffs itself, then wins | Win condition of offence | Phazing, taunt, priority, intimidate, bulky answer |
| Wallbreaker | Raw damage that breaks standard checks | Opens a wall for a cleaner | Resist plus intimidate, sash, faster priority |
| Pivot (hit then swap) | Hits, swaps to a teammate | Keeps momentum, escapes bad matchups | Faster kills, hazards on the swap-in, flinch on the incoming slot |
| Tank / wall | Absorbs hits, resists key types, recovers | Time against stronger offence; anchors balance | Wallbreakers, status attrition, setup past it |
| Cleric / support | Heals, cures, screens | Wins attrition; deeper late game | Disruption, taunt, killing the support first |
| Hazard setter / removal (singles) | Residual damage on every switch-in; remover clears | Rewards forcing switches | Reflect-style traits, removal, immunity items, faster offence |
| Priority attacker | Strikes first regardless of speed | Finishes weakened foes; beats Trick Room and Tailwind setup | Priority-blocking fields, bulk, intimidate |
| Spread attacker | Hits both foes | Most efficient doubles damage; bypasses redirection | Wide-guard protection, resistances, sash |
| Revenge killer / scarfed attacker | Enters after a faint and picks off weakened foes | Keeps pace in switch-heavy formats | Faster revenge killers, bulk |

Role mix in sampled teams [TALLY from write-ups]:

- Cischke (1st, Worlds 2025): 2 fast aces, 1 fast spread support with speed drop, 1 scarf spread attacker, 1 sleep + redirection tank, 1 Trick Room setter/pivot with spread-block, 1 slow guts attacker.
- Brok (13th): 2 aces, 1 taunt partner, 1 redirector with sleep, 1 bulky attacker, 1 tank. Wins damage trades.
- Han (Ice Rider Trick Room, 2025): TR setter ace, scarfed fast attacker for non-TR turns, intimidate/flinch support, sleep redirector (min speed so it works under TR), sash fast attacker, ground closer.

---

## 4. Example top-placing teams as role compositions

(Event, placing and player are citations only; compositions are my reading of the cited write-ups or team lists.)

1. **Dual-mode hybrid, fast mode + Trick Room mode** (1st, Worlds 2025 Masters, Cischke). Roles: fast physical ace with self-speed and sun, fast special attacker with speed drop and sash, choice-scarf spread attacker, TR setter with a spread-block and strong pivoting, bulky sleep redirector, slow guts attacker. Plan: lead the fast mode; fall to TR mode when behind on speed or in a bad matchup; the setter doubles as resilient pivot. Synergy: the two aces cover each other's type weaknesses. Bad matchups: electric ace with encore and speed drop, a bulky ground-ace lead, disruptor leads (author adjusted EVs and items).
2. **Two-ace goodstuffs offence** (13th, Brok, Worlds 2025). Roles: ghost/psychic ace on sash, bulky steel/fighter ace, fast taunt partner, bulky electric attacker, rock/grass redirector with taunt, grass/poison sleep redirector. Plan: win damage trades; redirect and sleep to buy turns. Bad matchups: both-ace mirrors (speed ties), sun teams with a sitrus-berry sleeper, hard Trick Room.
3. **Trick Room with a fast alternate mode** (Han, Worlds 2025). Roles: TR setter and ace, scarfed fast electric attacker, flinch-intimidate support, min-speed sleep redirector, sash fast attacker, ground cleaner. Plan: set TR with ace or redirector; support wins turn 1; cleaner finishes. Best matchups per author: ghost spread ace + bulky metal ace teams. Neutral: electric + ground aces. Worst: rain with a fast legendary, teams with a rock redirector, clear-amulet ground ace.
4. **Fast offence with support** (2nd, Evans, Worlds 2025): spread ace, physical ace with self-speed, flinch support, bulky electric attacker, sleep tank, ground attacker. (Team list only.)
5. **Trick Room with a disruptor** (3rd, Kimura, Worlds 2025): TR ace, sash disruptor, flinch support, terrain/priority support, fast flexible attacker. (Team list only.)
6. **Sun + Tailwind balance** (best record 15-2, 2026 NA International, per Pikalytics): sun-boosted fire/flying Mega ace, dragon-ground bruiser, fairy Tailwind-style support with healing, dark/steel bruiser, water/ghost attacker, rock/flying Mega with Tailwind. Plan: 4 turns of Tailwind plus sun, slow bruisers finish.
7. **Sun + Trick Room** (15-1, Indianapolis 2026): weather setter, fire/flying Mega, ground attacker, fast flinch support, grass TR setter, ghost/fairy slow attacker. Two speed modes, sun in both.
8. **Two near-identical priority offences** (3rd and 4th, Weed and Leite, Worlds 2026): ice/ghost Mega with priority denial, fire/grass Mega, water/ghost attacker, dark/steel bruiser, rock fast attacker, fast support. Plan: fast pressure plus priority control.
9. **Champion balance** (1st, Yamazaki, Worlds 2026): dragon Mega, fairy Mega, ghost/water attacker, dark/steel bruiser, fast dark/ice support, ground attacker.

---

## 5. Outcome data we can use

### 5.1 What is actually measured

- Per-creature win rates cluster near parity. At a 4,254-player Champions event, common picks sat at about 48-54%, e.g. Incineroar 51.4% over ~9,300 recorded games; Sneasler 48-49% across several events; Garchomp 51.5% in one [DATA, Pokemon Zone]. With many players, no creature should sit above ~55% or below ~45% in a healthy meta.
- Swiss records: Worlds 2025 top 16 all 8-2 or 9-1; Worlds 2026 top 16 all 8-3 or better over 11 Swiss rounds [DATA]. Cut thresholds imply ~75-85% Swiss win rate for top players, so skill matters even when creatures are near 50%.
- Team preview matters: 6-choose-4 plus lead choice gives 90 preview decisions per player, and preview "can drastically alter" the battle [DATA, VGC-Bench]. A team-specific agent beat a 64-team generalist 0.698 of the time, and agents were ~100% exploitable [DATA]: tailored plans beat generalists and rock-paper-scissors dynamics exist.
- A pure damage calc [DATA]: a spread ace hits a bulky intimidate support for 66-78% of its HP, a guaranteed 2HKO. So aces take about 2 hits to remove a standard bulky unit.
- Fake Out plus a restricted lead is described as the opening pattern of most top teams [QUAL, pokestats]. Speed ties decided several mirror games [QUAL, Brok].

### 5.2 Archetype matchups (mostly qualitative)

Nothing published gives a reliable matrix.

- Tailwind offence is said to have a "significant advantage" over Trick Room (pokestats, unverified); another guide argues TR hard-counters speed doubling. Practical reading [QUAL]: TR wins when it sets on turn 1-2 and gets 4 turns of reversed order; it loses to a flinch, a taunt, priority or a faster closer. Han's TR team: best into a ghost spread ace plus bulky metal ace with a Tailwind-ish support; worst into rain with a fast legendary and teams with rock redirectors. TR is not a counter-all.
- Balance with first-turn disruption has "consistent matchups" into most things [QUAL, vgccoach].
- Singles: stall beats offence, offence beats balance, balance beats stall [QUAL, Smogon]. Hyper offence needs shared checks and fears one bulky phazing/intimidate answer.

### 5.3 Game length and decisiveness

- No source published turn counts for current formats. The only data point is an ADV OU singles median of 33 turns, P90 65 (a Reddit analysis, older generation, off-target) [DATA].
- Estimates for us [EST]: VGC doubles median 7-10 turns (P10 ~5, P90 ~14); current OU singles median 20-30 (hyper offence 10-15, stall 40+).
- Speed control is near-mandatory: 52% of the Reg M-A top-25 run Tailwind, 36% Trick Room, 36% sun, many combine two [TALLY]. Winning the speed-control exchange on turns 1-2 probably maps to 62-70% game win [EST].
- Lead/bring choice probably swings a game 10-20 points between best and worst choice [EST].
- Bo3 maths (derived): single-game p of 0.55, 0.60, 0.65, 0.90 gives Bo3 favourite wins of 57.5%, 64.8%, 71.8%, 97.2%.

---

## 6. Mapping to Creature Arena

### 6.1 How each role translates

Arena facts: 120 x 80 m map, ~3 s turns, range bands, projectile travel and spread, terrain, benched creatures land after a delay and are vulnerable, 8 elements, SIMPL pools.

| Competitive concept | Arena translation |
|---|---|
| Tailwind-style speed control | Team buff: move speed, Stamina regen and cooldown rate x1.5 for 4 turns (12 s). Costs the caster a turn of firing. Counter: kill the caster, or a slow zone. |
| Trick Room-style speed control | Ground zone (~25 m radius, 5 turns) that inverts initiative: the slowest creature fires and lands first, faster ones lose cooldown rate. Counter: a field-breaking strike, silence, or dash priority. |
| Redirection | Taunt-aura or decoy: enemy single-target fire and Prowess target choice within the aura favour the guard for 2 turns. Area and arcing fire ignore it. |
| First-turn flinch | Short-range stun usable only during the first turn after landing or arena start; enemy loses ~1 s of fire. Counter: stand off at range, or a steadfast trait. |
| Intimidate | On landing, enemies within 15 m lose damage or Morale for 3 turns. Rewards pivoting, since landing is risky. |
| Setup sweeper | Self-buff for damage and speed, costs Stamina and a turn. Counter: debuffs, barriers, taunt-denial. |
| Wallbreaker | High per-shot damage, long cooldown, slow projectile; needs cover and support. |
| Pivot | Strike then recall; replacement lands with reduced delay, pivot pays Stamina. Counter: a trap or slow on the landing zone. |
| Tank / wall | Large HP, barrier or damage reduction, short range; holds a choke or high ground. |
| Cleric | Heal over time within 20 m, cure debuffs, restore Morale; Prowess picks heal targets. |
| Hazards / removal | Terrain traps on the bench landing zone (damage or slow to landing creatures); remover is an area-clearing ability. Uses the landing-delay mechanic directly. |
| Priority attacker | Dash-strike ignoring cooldown and speed fields; short range. |
| Spread attacker | Wide cone or burst with falloff: bypasses decoys and punishes clumping; projectile spread weakens it at long range. |
| Revenge killer | Fast short-range striker with a landing buff; bonus damage to wounded targets. |
| Weather | A field (rain, sun, frost, sand) lasting ~8 turns that buffs one element and weakens another: ember+sun, tide+rain, frost+snow, stone+sand. |

SIMPL notes: Stamina limits maneuvers and pivots; Instinct governs range judgement; Morale gates obedience and is the target of intimidate and the output of clerics; Prowess governs focus fire and is what decoys hijack; Legend gating means each lineup can field only one or two "ace" creatures (like Reg I's two restricted slots).

Guardrails from the research:

- Ace budget: at most 1-2 aces per lineup.
- Every speed control needs a hard counter in the pool, otherwise TR or Tailwind teams dominate.
- First-turn stun and a redirector should be common (11 of 16 top teams had the flinch support).
- Preview and bring choice must matter (pick 4 of 6 in 2v2).
- Keep per-creature win rates at 45-55% in simulated play.

### 6.2 Six team archetypes

| Team | Competitive analogue | Plan |
|---|---|---|
| A. Inversion | Trick Room teams (Han, Kimura) | Set an initiative-inversion field behind a decoy; slow heavy hitters win inside it |
| B. Gale | Tailwind / fast offence | Speed buff, fast spread and priority attackers, win before the buff expires |
| C. Dual-mode hybrid | Cischke, Worlds 2025 | Fast mode versus slow mode, a shared pivot switches plans |
| D. Balance | Brok, Yamazaki | Two aces, redirector, disruptor, tank, flex; wins trades |
| E. Weather | Rain and sun teams | Field setter, element-boosted attackers, a hazard remover |
| F. Bastion | Smogon stall / Elephant | Heal, barrier, traps and slow attrition; beats hyper offence, loses to balance |

### 6.3 Original creature slots (role slots only, 28 concepts)

Stat sketch scale: speed F/M/S (fast, medium, slow); bulk frail/medium/bulky; range S (<15 m), M (15-40 m), L (40+ m).

**Team A: Inversion**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_tr_setter_1` | Field setter + ace | artillery | shade | S, bulky, L | Initiative-inversion zone; heavy spread burst |
| `role_tr_decoy_1` | Redirector | bulwark | bloom | S, bulky, S | Taunt-aura; sleep dart |
| `role_tr_breaker_1` | Slow wallbreaker | bruiser | stone | S, bulky, S-M | Heavy melee, armor brace, quake burst |
| `role_tr_breaker_2` | Slow special hitter | gunboat | ember | S, medium, M | Wide cone blast stronger below half HP |
| `role_tr_support_1` | Fast flinch/intimidate support | skirmisher | shade | F, medium, S | Landing stun, landing debuff, recall |
| `role_tr_closer_1` | Cleaner | berserker | stone | S, medium, S | Damage buff per kill; charge |

**Team B: Gale**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_gale_caller_1` | Speed-buff setter | skirmisher | gale | F, frail, M | Team speed/cooldown buff 4 turns; dodge |
| `role_gale_spread_1` | Spread attacker | artillery | volt | F, frail, M-L | Arcing burst over a line; survive-once trait |
| `role_gale_priority_1` | Priority striker | stalker | frost | F, frail, S | Dash-strike ignoring cooldown and fields |
| `role_gale_ace_1` | Fast ace | gunboat | ember | F, medium, M | Self-speed ramp; high-damage beam |
| `role_gale_pivot_1` | Pivot | skirmisher | tide | F, medium, M | Strike then recall, cheaper bench landing |
| `role_gale_revenge_1` | Revenge killer | stalker | shade | F, frail, S | Finisher dash; bonus damage to wounded |

**Team C: Dual-mode hybrid**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_hyb_pivot_1` | Mode-switch pivot + short field setter | warden | shade | M, bulky, M | Short inversion zone; wide barrier; recall |
| `role_hyb_ace_1` | Fast ace | gunboat | ember | F, medium, M | Self-buff; field assist |
| `role_hyb_slow_1` | Slow strong attacker | bruiser | stone | S, bulky, S | Damage buff when hurt; heavy melee |
| `role_hyb_decoy_1` | Redirector + sleep | bulwark | bloom | S, bulky, S | Taunt-aura; sleep dart |

**Team D: Balance**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_bal_ace_1` | Ace A | artillery | shade | F-M, medium, L | Spread burst; one-use survive trait |
| `role_bal_ace_2` | Ace B (bulky) | bruiser | stone | M, bulky, M | Slam burst; armor brace |
| `role_bal_disrupt_1` | Disruptor | skirmisher | gale | F, medium, S | First-strike stun; ability silence |
| `role_bal_tank_1` | Tank / cleric | warden | bloom | S, bulky, M | Heal over time; damage-reduction barrier |

**Team E: Weather**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_wx_setter_1` | Rain-like field setter | gunboat | tide | M, medium, M | 8-turn tide field; pivot |
| `role_wx_abuser_1` | Field abuser | skirmisher | tide | F in field, frail, M | Speed doubles in field; wide shot |
| `role_wx_sun_1` | Sun-like field ace | artillery | ember | M, medium, L | Field-buffed beam; spread burst |

**Team F: Bastion**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_bas_wall_1` | Trap setter | bulwark | stone | S, bulky, S | Traps on enemy landing zones; barrier |
| `role_bas_wall_2` | Remover + tank | warden | gale | M, bulky, S | Clears traps and fields; heal |
| `role_bas_attrit_1` | Attrition attacker | stalker | frost | M, bulky, M | Slow-damage aura; slow zone |

**Counter slots (must exist in the pool)**

| ID | Role | Archetype | Element | Stat sketch | Signature abilities |
|---|---|---|---|---|---|
| `role_ctr_silence_1` | Field-breaker | stalker | shade | F, frail, S | Cancels an enemy field or buff by striking the caster |
| `role_ctr_phazer_1` | Pushback / forced swap | warden | gale | M, medium, M | Burst that forces a bench swap |

---

## 7. Measurable targets for a tuning loop

All targets are for simulated tournaments (Swiss, several hundred matches per pairing, 2v2 first, then 3v3 and 6v6).

| # | Target | Value | Source |
|---|---|---|---|
| 1 | Single-creature win rate across all lineups | 45-55%, median creature 49-51% | [DATA] Champions events 48-54% |
| 2 | Single-creature usage in top lineups | none in more than ~45-50% | [DATA] Reg M-A top usage 41-51%; cap is [EST] |
| 3 | Speed-control teams (Inversion or Gale) share of top lineups | 60-80%; hybrids 15-30% | [TALLY] 52% Tailwind, 36% TR |
| 4 | Inversion vs Gale | Inversion wins 45-55%, never above 60% | [QUAL] conflicting guides; [EST] |
| 5 | Gale vs Balance | Gale 40-50% | [EST] |
| 6 | Balance vs Inversion | Balance 50-60% | [QUAL] vgccoach; [EST] |
| 7 | Bastion vs Gale | Bastion 55-65% | [QUAL] Smogon cycle; [EST] |
| 8 | Bastion vs Balance | Bastion 35-45% | [QUAL] Smogon cycle; [EST] |
| 9 | Archetype vs full field | no archetype more than 8 points from 50% | [EST] |
| 10 | Median game length 2v2 | 7-10 turns (P10 5, P90 14) | [EST] |
| 11 | Median game length 1v1 / 6v6 | 4-7 / 14-20 turns | [EST] |
| 12 | Bo3 favourite when single-game p = 0.60 | ~65% | derived (maths) |
| 13 | Skilled lineup/lead picker vs random picker | 58-65% win | [EST]; VGC-Bench shows plans matter |
| 14 | Best vs worst lead/bring choice | 10-20 point swing | [EST] |
| 15 | Winner of the first speed-control exchange (turns 1-2) | 62-70% win, not more | [EST] |
| 16 | First-strike stun or redirector present in top lineups | at least 60% | [TALLY] flinch support on 11 of 16 teams |
| 17 | Mirror games decided by an initiative/speed tie | below 20% | [QUAL] Brok; [EST] |
| 18 | Best Swiss entrant win rate over ~11 rounds | 75-85% | [DATA] Worlds 2026 cut records |
| 19 | Distinct archetypal lineups within 3 points of the best | at least 5 | [EST] |
| 20 | Swapped-in creature killed during landing window | 8-15% of swaps in 2v2 | [EST] |

Recommended loop: run all pairings of teams A-F with the AI handler profiles at 30+ seeds per pairing, build the 6x6 matrix, check targets 4-9, then tune field duration, landing delay and cooldown rates first, and individual creature stats last.

---

## Sources

1. Victory Road, 2025 Worlds top cut: https://victoryroad.pro/2025-worlds/
2. Victory Road, Cischke team report: https://victoryroad.pro/2026/08/27/giovanni-cischke-worlds/
3. Victory Road, Brok report: https://victoryroad.pro/2025/10/31/aaron-brok-worlds/
4. Victory Road, Han report: https://victoryroad.pro/2026/01/15/kevin-han-worlds/
5. Victory Road, 2026 Worlds top cut: https://victoryroad.pro/2026-worlds/
6. Pikalytics, Reg M-A top teams: https://www.pikalytics.com/ai/topteams/gen9championsvgc2026regma
7. Pikalytics, Reg M-A Bo3 top teams: https://www.pikalytics.com/ai/topteams/gen9championsvgc2026regmabo3
8. Pikalytics, Reg M-A usage: https://www.pikalytics.com/ai/pokedex/gen9championsvgc2026regma
9. Smogon usage stats, Gen 9 OU March 2026: https://www.smogon.com/stats/2026-03/gen9ou-1825.txt
10. Smogon, Stat Strats 2: https://www.smogon.com/articles/stat-strats-2
11. Smogon forum, Gen 9 OU archetypes: https://www.smogon.com/forums/posts/9954486/
12. Smogon forum, archetype cycle: https://www.smogon.com/forums/posts/10670654
13. Smogon SV OU tournament usage thread: https://www.smogon.com/forums/threads/sv-ou-tournaments-usage-statistics.3723410/latest
14. Smogon turn-counter thread (no figures): https://www.smogon.com/forums/threads/average-turn-counter-for-tournaments.3737682
15. VGC-Bench (arXiv): https://arxiv.org/html/2506.10326v3
16. pokestats 2026 meta analysis (unverified guide): https://pokestats.cc/guides/vgc-2026-meta-analysis
17. vgccoach Trick Room guide (unverified guide): https://vgccoach.pro/articles/trick-room-team-vgc-2026
18. Pokemon Zone, Grand Champions Festival Encore (win rates, via search result): https://www.pokemon-zone.com/champions/tournaments/the-grand-champions-festival-encore/
19. MetaVGC guides (via search result): https://www.metavgc.com/guides
20. Not loaded (403): https://bulbagarden.net/threads/2026-pokemon-vgc-world-championships-results-and-teams-takuma-yamazaki-is-your-2026-world-champion.311448/
