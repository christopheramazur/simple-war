# 2. Rules Spec

The simulation's rules. This document is authoritative over the code: if they disagree, either the code is a bug or this document needs a decision-log entry. Numbers given here are **starting defaults held in data**, not constants (R5Q3, R6Q6).

## 2.1 Foundations
- **Determinism** (R1Q7): the same inputs plus the same seed give the same result on every machine. Sim state uses fixed-point integers with **FPDR (Fixed Point Defined Rounding)** (R4Q8). There are no floats in the simulation.
- **No hidden randomness** (R2Q6): chance is replaced by modifiers and deterministic accumulators ("every Nth hit is a crit", R5Q5). Seeds exist only for content generation (map templates).
- **Space** (R2Q5): battles use continuous fixed-point space. The overworld is a hex grid; each hex is a **plot** (R3Q22).
- **Simulation scale** (R1Q9): every model (**Unit**) is simulated. The **Squad** is how units are organized for command. Individual Unit data overrides squad defaults.
- **Transparency** (R1Q3, R3Q10): every calculation exposes its terms for context-aware tooltips. The displayed number is the used number.

## 2.2 The turn and the pulse
### Clock
- By default, the overworld and every battle share one **pulse**: one overworld turn equals one turn in each battle (R2Q3). Independent clocks are a configurable option (R2Q3).
- The turn and timing system is isolated, so the overworld and battles can run separately or together (R2Q1).

### Turn sequence
1. **Planning** (R3Q1, R4Q3): about 60 s by default, with a reserve top-up system. Players issue orders in every context they're in.
   - The server forecasts interactions continuously as orders are drafted and keeps a reaction dictionary. Forecasts show *Vacuum* (pending sinks) and intent ghosts (R4Q3, R6Q2).
   - **Forecast:** `IntentForecast` runs the coming turn on a scratch copy with the player's drafted orders.
     - **Output:** each own squad's path as ghosts, plus the contacts it would make, with the reactions it could use.
     - **Fog:** enemies the player can't see yet are taken out of the copy, so the forecast never reveals them. Other players' drafts stay secret, so their squads keep their current orders.
     - **Not yet:** *Vacuum* forecasts.
   - **Parallel-battle bonus** (R4Q2): being in more battles adds planning time, asymptotically: +10 s for the 2nd battle, a little less for each one after, reaching +60 s total at 10 battles, then +1 s per extra battle.
	- **Configurable**: Parallel activities and their bonuses are configurable, data-driven values.
   - **Deployment** (U1Q9, U1Q30): a battle planned for the first time is also deployed in this Planning (§2.4 Deployment).
2. **Ready / timeout:** final validation of all orders (R4Q3).
3. **Reveal and reaction window** (R2Q4, R3Q4): the sim pauses after reveal, and players scan all battles and issue reactions.
   - **What a reaction is:** a restricted order, triggered by interactions that the revealed orders create (for example, A and B come into range). It costs the squad and/or the commander.
   - **Limits:** there is one reaction timing and no counter-reactions, except niche abilities.
   - **Only visible triggers:** a squad can react only to an enemy squad its player already sees when orders are revealed. A contact with an enemy still hidden at Reveal is no opportunity, so the window never hints at unseen enemies.
   - **UI:** a radial popup on reactable squads, plus a scrollable reaction queue.
   - **Marks and queue:** reactable squads are marked with "!" (or the queued reaction's glyph). Clicking one opens the radial: each reaction is a glyph plus its name. The side panel lists every opportunity across battles as the queue, and clicking an entry jumps to its battle and squad. A selected reactable squad (clicked, or picked from the queue) shows what it would react to: a dashed line to each triggering enemy, ringed and labelled "trigger".
   - **Timing:** the window doesn't draw on reserve time and can be asymmetric, with more battles giving more time (R3Q1). It is configurable off (R2Q4).
   - **Auto-reactions:** conditional-trigger orders are rejected as too deep; contextual auto-reactions are intended to exist only as upgrades or unit abilities (R2Q4).
   - **Order at Reveal** (U1Q30, draft 03 as written): deployments, then vision, then reinforcements, then orders; the reaction window then opens on what is visible.
4. **Execute:** time-sliced simulated resolution (R1Q8). Watching playback isn't timed. Ranked may skip straight to results (R3Q2).
   - **Watching is reading, not acting** (R3Q2 as amended by U1Q32): playback only shows a turn that has already resolved, so watching never changes it. During playback of a battle or of the overworld:
     - **Allowed:** every camera control (pan, zoom, centre, follow) and every information view: hover tooltips, the hex and feature panels, squad cards, inspection windows, battle relations, the glossary, and selecting things to inspect them.
     - **Refused until Planning:** anything that plans or acts: orders, routes, reactions, deployments, purchases, owner actions, rally changes and production choices. Their controls are disabled and say why.
   - **Watching a battle** (U1Q6, U1Q7, U1Q32): the battle camera pans and zooms as in Planning, and the player can hover and select squads. Selection made while watching carries into the next Planning (U1Q37).
   - **What a squad is doing about another** (U1Q8; U1Q37): see §2.6 "Pair relations". During playback, the relations are those of the moment being shown.
5. **Turn summary:** a brief per-turn change summary (R3Q2). After Intermission it collapses to a menu icon, and every past summary stays browsable (R4Q1).
6. **Intermission** (R4Q1): its own step, without touching reserve. Configured for 30 s (10 s ranked) by default; when at least 50% of players are ready, it drops to 3 s if not already under 3 s. Legend consequence choices are offered here (R6Q4).

### Cross-context changes
Cross-context changes (reinforcements, transfers, battle results) apply at fixed pulse points in canonical order (R7Q12, R7Q13).

## 2.3 Commanders, armies and battleforces
- **Commanders** (R3Q3, R1Q10): commanders anchor armies and have abilities, though not every ability category and not all usable on the battlefield. Reactions are tied to the commander. The player has a self-insert commander, but campaigns may cast them as others.
- **Armies grow** across a campaign, and a story may carry an army into the next one (R2Q1).
- **Battleforce** (R2Q1): the share of an army that fights in a given battle. Battleforce caps come from campaign or battle rules. Auto-fill defaults to "strongest until the cap", with archetype presets that sort on squad features, and player presets that persist.
- **Staying or dropping off** (R2Q1, R5Q9):
  - **Staying:** the commander stays in the battle, giving commander bonuses and reinforcements from the rest of the army. The *army's* presence is what enables reinforcements (R3Q3).
  - **Dropping off:** the commander drops the battleforce off and leaves. They can leave at the start of any turn while the commander squad isn't deployed. Leaving frees overworld movement.
  - **Garrisons:** drop-off covers every case where forces are needed but oversight isn't, including neutral garrisons that cause battles (R5Q9).
- **Story-essential commanders** (R2Q13): they revive only on easy; otherwise their death fails the mission.
- **Friendly commanders** sharing a hex trade squads and items freely during planning (R7Q9).
- **Armies:**
  - **Composition:** an army is the commander's own squad plus the squads it holds, up to its template's `army_cap`. The own squad doesn't count toward the cap and is never traded.
  - **Losses persist:** squads keep their losses between battles until refitted.
  - **Starting armies** come from the commander template's `army`.
  - **Trading:** two of a player's commanders on one hex, neither in a battle, trade squads during planning. A trade takes effect at once, within the receiver's cap. Trading with allies waits for campaigns.
  - **Hidden from enemies:** what a hostile army holds is never shown, even when its commander is in sight (R5Q9). Allies see each other's armies.
- **Battleforces:**
  - **Caps:** the map's `battleforce` sets the most squads and the most total **strength**. Strength is a squad's Value scaled by its units alive.
  - **Lead:** the commander's own squad leads the battleforce and counts toward the caps, unless the plan keeps it out (the drop-off case).
  - **Auto-fill:** strongest first, adding every squad that still fits, so a weakened squad can still fill the last gap. A wiped-out squad never fights.
  - **Archetype presets** (`battleforce_preset` data) rank squads by the first `prefer` feature they have and never pick an `avoid` one. A squad's features are its legend archetype, doctrine and keywords.
  - **Player presets** are saved by name with the game. A player's own preset wins a name clash with a data preset.
  - **Hand-picking:** a plan may list squads instead of using auto-fill, as long as they fit the caps.
  - **Plans persist** across turns. When a commander is pulled into an engagement, its battleforce is picked from the plan and marked deployed there. Ending the engagement releases it.
  - **Fog:** only the owner (and allies) learn what was deployed.
- **Drop-offs and detachments:**
  - **Planning:** a commander plans one drop-off a turn: after a route step (or before moving), on that hex or 1 hex off the route. Off the route, it costs that hex's movement cost, and the route's later steps must still fit the budget. Shortening the route past the drop-off cancels it. A battle tile takes no drop-offs.
  - **What drops:** the battleforce as planned, with the commander's own squad kept out. A commander with nothing else to drop can't plan one.
  - **Timing:** the drop-off happens on the movement timeline, and later steps come that much later. A commander pulled into an engagement before then drops nothing.
  - **Detachment:** the dropped squads leave the army and hold the hex without a commander. A second drop-off by the same player there joins the same detachment. A detachment stays put unless rallied or steered as a convoy (§2.9).
  - **Garrison:** a detachment never takes features (only commanders flip control, R7Q8). A hostile commander entering its hex stops and engages it first.
  - **Fighting:** a detachment dropped onto guards, or meeting hostile forces, is pulled into the engagement. Its strongest squads fight, within the battleforce caps. The commander that dropped it stays free.
  - **Results:** survivors stay on the hex. A detachment on the losing side of a decided battle scatters, and one with no squads left is gone. Draws leave it.
  - **Pick-up:** during planning, a commander of the same player on the hex takes squads back into its army, within its cap. An emptied detachment is gone.
  - **Fog:** a detachment is a sight source: a garrison sees 1 hex, a caravan 3 (its band kind, U1Q27). Enemies in sight see that it is there, but never what it holds.

## 2.4 Battles
### Start and duration
- Battles begin at the start of a turn (R2Q1).
- **Battles from engagements:**
  - **Start:** an engagement made during a turn becomes a battle at the start of the next one. Its players plan their battle orders in the same planning phase as the overworld.
  - **Shared pulse:** each turn's Execute runs one battle turn in every battle, applies the battles that ended, then resolves the overworld turn. On turns with battles, the reaction window opens after Reveal: reinforcements and every battle's orders apply at Reveal, each battle's coming turn is forecast, and players react across all their battles. A player with nothing to react to is ready at once, and turns without battles skip the window. Each player's battle count sets its bonus planning and reaction time.
  - **Battlefield:** the first feature on the hex with a `battlefield`, else the map's `battle_scenario`. Sides take the scenario's two deployment areas in order: players ascending, then neutral guards.
  - **Sides:** every player with squads deployed in the engagement. A hex's neutral guards fight at full strength as a neutral side.
  - **Losses carry:** a squad fights with only the units it has left.
  - **Unopposed:** an engagement with only one side (such as a battle activity on an unguarded hex) is won at once.
  - **Results:** survivors return to their armies with their remaining units; destroyed and scattered squads are gone.
    - **Defeat:** a commander whose own squad is gone is defeated, and the rest of its army scatters.
    - **Guards:** beating a hex's guards clears them for good.
    - **Winners** left on the hex then take its features and caches.
    - **Draws** end the engagement with nothing cleared.
  - **Reinforcements:** a commander staying in its battle (its own squad deployed) can send squads from the rest of its army. They join at its side's deployment area before the next battle turn, where the player placed them or at its centre (Deployment, below), while its squads still fighting are under the battleforce squad cap. Nothing joins by itself: the player sends each squad during Planning, from the reserves list beside the battle's orders, and the battle menu says when reserves can join.
  - **Joining late:** a player who enters a battle tile after the battle began becomes a new side before the next battle turn.
    - **Where** (U1Q36, sw-2080.1): it arrives on the battlefield edge its commander came from. The commander stepped onto the battle tile from a neighbouring hex, and that direction points at an edge on screen: east (E) on the east edge, north-east or north-west (NE, NW) on the top edge, west (W) on the west edge, south-east or south-west (SE, SW) on the bottom edge. The strip is as long as the first deployment area's strip, flush to its edge. Joiners whose commanders came from the same direction share that zone.
      - **No entry:** a side that no commander stepped in with (a detachment dropped on the tile, or a commander already there) keeps the old rule: it arrives at whichever of these is farthest from every squad already fighting, the first on a tie: the scenario's deployment areas, then a strip of the same size along the middle of the top edge, then the bottom edge.
    - It places its squads in its zone itself (Deployment, below); squads it doesn't place spread along the zone and face the middle of the field.
    - **The clock doesn't restart:** the battle's turn limit and scores carry on, so a side that joins late has fewer turns.
    - **Everyone is hostile:** a battle has no teams yet, so allies who join the same battle would fight each other.
  - **Leaving:** a commander whose own squad isn't deployed may leave during planning and move that turn. Its battleforce fights on, and survivors return to its army when the battle ends. If its commander left, they form a convoy rallied to it instead (R8Q3).
- A typical battle is about 8 turns:
  - T1: scouting and positioning.
  - T2: first casualties.
  - T3–5: main engagement and reinforcements.
  - T6: the victor emerges.
  - T7+: rout and scoring.
- A hard cap on simultaneous battles is found empirically through performance testing (R2Q1).

### Deployment (U1Q9, U1Q30, U1Q31)
A battle starts with a deployment step: each side places its squads inside its deployment area before battle turn 1 (U1Q9).
- **Fair sides (sw-763l, sw-mv0m.8):** the two ends of a battlefield are half-turn images of each other: turn the field by 180° and side 1 stands where side 2 stood. Formations have a left and a right, so a left-right reflection is not fair. Four rules keep it so; with them, equal armies with equal orders on a point-symmetric map (the crossroads, §2.14) fight an exact mirror image to the end (`test_fair_sides`).
  - **Each side deals its squads from its own left to its own right** (`BattleSetup.deal`). Sides therefore list their squads in the same order, in scenarios and in battles from the overworld, whose armies come in list order. Before this only `duel_crossroads` was fair, because its second list was reversed by hand; in the battles of a campaign the east had won nearly every first fight between equal running armies, and with it the match.
  - **Ties broken by position count from the side's own corner** (`BattleRules.turned`): routes, zone choices, and the place a squad takes beside a point that is taken. A point on the line between two cells is such a tie: it belongs to the farther cell as each side sees it (`BattleRoute._cell` turns the point, not its cell). Zone centres are whole numbers, so they lie on the corner of four cells.
  - **Work limited per tick is dealt out one side at a time**, never from one list (firing positions, §2.15), so neither side waits for the other.
  - **Units keep their order when one dies** (`BattleUnits.despawn`), so losses never shuffle who fires first in one side's squads only.
  - Measured with one AI on both seats, 20 seeds of `skirmish_seeded`: seat 1 to seat 2 won 9 to 7 (Aggressive; 1 to 15 before), 7 to 9 (Balanced), 8 to 8 (Defensive).
- **Mirror-neutral centroids (sw-d5za):** FPDR rounds ties away from zero, which is not point-symmetric in absolute coordinates: the mirrored pair's averages can round one raw unit apart. A squad's centroid (`Centroids.update`) therefore rounds its ties away from the battle's mirror point, the centre of the sides' deployment boxes (the map centre when there are none). A tie is a centroid exactly half a raw unit off, so the rule changes only battles that hit one, and the reflected sum rounds to the reflection of the rounded sum. A scenario's boxes should be centred on its map, as the crossroads' are (x 8 to 292, y 22 to 128 around (150, 75)); until sw-mv0m.8 they sat half a metre to the north. `test_centroid_symmetry` checks the identity and the duel's mirrored centroid pairs at tick 1. Every other average still rounds FPDR's way; only centroids and their sums need the mirror. Seat skew after the fix (sw-d5za, same 24 seeds with deployment jitter 2): seat 1 won 12 of 24 duels (50%), where the half-turn deployment and claim order had left 38% (9 of 24). The fire_distribution lab (batch b20261225-045950) reads seat 1 in all 54 settings, but every setting ran seed 1 only, so that is one duel repeated, not skew evidence; the earlier 12-of-54 figure came from a different batch and is not comparable.
- **When** (U1Q30): in the Planning phase in which the battle is first planned (the one after the engagement became a battle). It is not an extra turn: the same Planning also drafts battle turn 1's orders, as in Steel Division's phase 0. The battle's turn limit is unchanged.
- **Hidden and simultaneous** (U1Q30): both sides place at once. While a battle is deploying, a player sees their own squads, every side's deployment area, the terrain and the zones, but no enemy squad, even one that would be in sight. Placements are secret like orders. Battle turn 1's orders therefore can't target an enemy squad (none is visible); move, attack-move, hold and the other orders work.
- **What is placed:** each squad's position (its formation anchor) and its facing, anywhere in the side's deployment area (U1Q30). The anchor snaps to the nearest cell the squad can enter (§2.14). Squads may share ground, since nothing blocks (§2.14). The sim takes any facing and the UI snaps it to 8 directions; formation shape is the squad template's until squads have formations of their own (U1Q37).
- **Defaults** (U1Q31): every squad starts at its automatic place: the scenario's `placed` position if it has one (its cell, or the nearest one it can enter), else the even deal over the rest of the area, as today. Placed entries are defaults the player may move, unless `locked: true` pins them. Battles started from the overworld ignore `placed` (Data Model §3.5). A squad the player doesn't move stays there, and a timeout keeps whatever has been placed. AI controllers and neutral guards use the automatic places unless their controller places them (U1Q37).
- **Reveal** (U1Q30): placements apply first, in canonical order (players ascending, then squad ID), then vision is computed, then reinforcements and orders apply as usual. The reaction window that follows sees the revealed deployment. An enemy seen at Reveal is a valid trigger (§2.2 "Only visible triggers").
- **Joining late** (U1Q36, sw-2080.1: the entry-direction zones are in; sw-2080.2: simultaneous placement for every joiner is in; sw-2080.3: flank reserves and forward deployment, below): a player who becomes a new side (Joining late, above) deploys the same way into its arrival zone in the Planning before it arrives. The zone is chosen when that Planning starts (squads don't move between Execute and Reveal) and shown to that player only. Each joiner's zone is worked out alone, from its own entry direction (or the no-entry rule, above), so there is no seat order between joiners: joiners from one direction share a zone. A squad may be placed only inside its own side's zone; where two joiners share a zone, their squads may stand on the same ground, since nothing blocks (§2.14).
- **Reinforcements** (U1Q37): a squad sent as a reinforcement may be given a place (and facing) inside its side's deployment area when it is sent. Otherwise it arrives at the area's centre as today. It appears at Reveal.
- **Flank reserves** (U1Q36, sw-2080.3; numbers are autopilot defaults for the owner to tune): from the ruleset's `flank_reserve_turn` on (core: battle turn 2; 0 turns it off), a reinforcement of a side already in the battle may also be placed in that side's flank strip: of the two edge strips across the side's own edge (top and bottom for a side on the west or east edge), the one nearer the centre of the enemy squads, the first on a tie. A reserve sent in Planning of that turn lands there at its Reveal; sent earlier, it is refused there. Joiners keep their entry zone only. The player picks the flank by placing the squad in it.
- **Forward deployment** (sw-2080.3): a squad template's `deploy_forward_m` (core: 30 m on the scout and marksman teams, about one deployment-strip depth; 0 for the rest) widens that squad's area by that much toward its side's facing, clipped to the field, both in the battle-start deployment and when it arrives as a reinforcement or joiner. Arc battles (the Creature Arena) keep the arc. The `scout` legend archetype is only a label; the field is what places.
- **Scenario switch** (U1Q30): a scenario's `deployment` is `open` (default) or `fixed` (no step: squads start at their automatic places, for scripted and tutorial battles; Story battles stay `fixed` until the tutorial teaches deployment). An ambush start that skips deployment is a later option.
- **Determinism** (U1Q30): placements are inputs like orders (validated by the sim, logged, saved with the battle and replayed). Automatic places are exactly today's deployment, so a battle with no placement input runs as before.
- **Time** (U1Q30): deployment uses the Planning timer. A player gets `deployment_bonus` extra seconds (clock config; default 15 s, 10 s ranked) for each battle they deploy in that Planning, on top of the parallel-battle bonus.
- **Turning after deployment** (built, 2026-12-05): a hold, move or attack-move order may carry `facing` (a binary angle), the way the squad faces once it stands. A hold with a facing turns the squad where it stands; a move walks facing its way and turns at its point. The units wheel into the turned formation at their own turn rate. An order without a facing clears the last one; attack and fall back face their own way. In the war room E / Shift+E turn the selection an eighth of a turn (placements while deploying, then the facing its orders end on), drawn as an arrow at the order's end.

### Victory conditions (R7Q6)
These are data. The starting set:
- **Annihilation:** a side has no squads on the field and none in reinforcement.
- **Turn limit:** the scenario sets it (default 10). The primary score decides the winner, and the secondary score breaks ties.
- **Score target:** reaching a set number of Victory Points wins immediately.
- **Withdrawal:** a commander leaves with the whole battleforce.

### End-of-battle hooks (R7Q6, R8Q3)
Data-driven behaviour hooks decide what happens to each side's remaining forces.
- **Losers:** for now, the only hook is **scatter permanently**. Future hooks:
  - become re-recruitable at production features
  - rejoin a re-hired commander
  - become scattered overworld battleforces
- **Winners:** they rejoin their commander's army. A dropped-off battleforce becomes a **convoy** that can be rallied to the commander along with any spoils.

## 2.5 Scoring: Influence and Value (R6Q10, R7Q5)
- **Primary and tiebreaker:** each scenario picks one of two scoring options as primary; the other breaks ties. A weighted combination may come later.
- **Influence:** gained by squads fulfilling objectives, mainly by holding **zones**.
- **Value:** gained by destroying enemy Value.

### Zone resolution (each turn, each zone)
1. **Vacuum:** if the zone's influence is at or above the capture threshold, it sinks by its decay (default 10). Below the threshold there is no vacuum (correction to R7Q5, 2026-11-10). Example: a CR-10 squad contested by a CR-1 squad nets 9 a turn: 9, then 18 (captured), then 18 − 10 + 9 = 17, and so on.
2. **Capture Rate:** each faction's **Capture Rate (CR)** is summed over its squads that *end* the turn in the zone, with squad, faction, zone, commander and tag modifiers applied. Human infantry has CR 10 by default. Some units have CR 0, such as the planetary AI's robots in Angelfall (R7Q7).
3. **Net push:** the strongest faction pushes influence toward itself by its CR minus the strongest opposing CR.
4. **Capture:** a zone is captured when influence reaches the threshold (default 10) for a faction.
5. **Buffer:** the holder's influence can fill above the threshold up to a buffer (default 10). The buffer must be eroded before a contest can flip the zone, so a CR-1 squad can't contest a CR-10 squad forever through the drain.
6. **Scoring:** every captured zone scores Victory Points that turn. You score the turn you capture. A zone stays held after you leave until decay or a rival erodes it.

Decay, threshold and buffer are zone data.

## 2.6 Combat
### Accuracy (R3Q7, R4Q9)
**Changing (MF1):** aim that moves between shots, and friendly fire, are specified in §2.16; this section stays in play until they are built. Accuracy is the product of four factors: unit, weapon, activity and enemy state or abilities. Examples:
- Moving full-auto fire lands more hits, at worse accuracy, than stationary aimed bursts.
- A point-blank ambush on an unaware target is best.
- Robotic vector calculators ignore their own movement.
- A Lawbringer in a Ruined zone is unfamiliar with their fallback sidearm.
- Intangible targets ignore mundane bullets.

Crits are deterministic "every Nth hit" accumulators (R5Q5). There are no generic +1 upgrades. Gear is per unit: five plasma rifles from a cache arm five units (R3Q7).

### Weapons (R6Q8)
- Each fire mode has its own stats.
- Reload cycles are modelled.
- Ammunition exists only for consumables.
- Simple drop-in damage and simple area-of-effect, StarCraft II / Warcraft III style (R3Q6).

### Where shots leave and where weapons point (owner, 2026-12-31)
Data places every shot; nothing about it is taken from a unit's art. One rule (`Muzzle`) answers for the simulation, the shot gate, line of fire and everything drawn.
- **Muzzle** (weapon): how far in front of the unit's centre and to its right the shot leaves.
- **Mount** (unit template): where the weapon sits on the body, which way it rests, and the arc it can swing through.
- **Arc** (weapon): how far it covers, centred on its rest direction. No arc means all round. The narrower of weapon and mount counts.
- **Looks** (squad template): each member may face its own way from the squad's facing, such as a rear guard.
- **Out of arc:** a unit whose arc does not cover its target holds fire ("turning to aim"), and a squad with a limited arc turns toward the enemy it engages.
- **Every shot flies in every mode of play.** It hits the first body on its path, so a shot that misses its man can hit the next one. Accuracy sets the spread, not a chance to hit.
- **Shown as it was:** the interface draws the flight the simulation recorded, from muzzle to where it ended.

### Damage and defence order (R7Q1)
Each hit passes through the target's **Defensive Profile** (R5Q7) in this order:
1. **Evasion:** takes its percent off the hit, with the cover the target stands in added to it (95% at most). Neither changes the chance to hit: a shot that reaches a unit always does something. Damage nobody aimed (a status at work, thorns, a fall) ignores both (owner, 2026-12-31, for now; before, every nth hit was avoided).
2. **Block:** a percentage chance to block a percentage amount, Path of Exile style.
3. **Resistance:** per damage type.
4. **Flat** reduction.
5. **Percentage** reduction.
6. **Floor:** a minimum damage per damage type, as data. It defaults to 0, so immunity is allowed.
7. **Temporary HP:** wards and shields soak first.
8. **Hit Points.**
9. **Absorption:** Diablo 2 style. After taking damage of a type, a flat or percentage amount of it is restored as health.

### Fire distribution (U1Q14, U1Q16)
How a squad's hits are spread across the units of the squad it engages.
- **In play:** each unit fires at the nearest unit it can hit, skipping units its squad's queued damage this tick already covers (`nearest`, the default until sw-pd2l.7; `prowess` is the default now). The ruleset's `fire.policy` selects the targeting policy: `nearest`, `focus` (built sw-pd2l.4, off by default) or `prowess` (built sw-pd2l.5, U1Q15, U1Q17, U1Q18; focus quality and coordination set by fire discipline, §2.8 Prowess). `focus` is the kill-priority, best-fit and area rules below at full quality: every unit sees its squad's queued hits and fires at the first unit in kill priority. A squad's runtime `fire_policy` override (set by workshop patches today) beats the ruleset. The fire range measures it: rifle against rifle first kill tick 10, mean kill 35 (nearest 60, 60); the rifle mirror duel 6–0 against `nearest`, from either side; the mortar wipe stays at tick 120.
- **Default policy** (U1Q33): the ruleset's `fire.policy` is `prowess` (§2.8 Prowess), the default since sw-pd2l.7 (sim baseline era 14, `data/sim/BASELINE.md`), after the Pressure Lab sweep of fire distribution (D6). At Neutral (Prowess start 52), prowess kills 7.6 to 8.6 per 100 damage against nearest's 7.6, so it is no worse on kills. `nearest` stays selectable (the ruleset value or a squad override) and is what the frozen rules fixture pins.
- **Accepted as written (U1Q37):**
  - **Two levels:** the squad picks the enemy squad (attack target, else sticky, else nearest in reach); each ready unit then picks a victim within it. The victim rule is a **targeting policy**, data-selected by the ruleset (`fire.policy`).
  - **What a shooter knows:** only enemy units its side sees; their current HP and Defensive Profile; and, when coordinated (§2.8 Prowess), the hits its own squad has already queued this tick. Never a target's evasion or block accumulators.
  - **Remaining HP:** a unit's HP minus the *expected* effective damage queued on it this tick: each queued hit run through the Defensive Profile without evasion and block (resistance, flat, percentage and floor count; temporary HP and absorption do not). Raw damage does not count: a unit with heavy armour is not covered by hits its armour mostly stops (sw-pd2l.3). A unit is **covered** when its remaining HP is 0 or less. Covered units are skipped while another victim is in reach.
  - **Kill priority:** candidates in reach, lowest remaining HP first, then lowest unit ID. For mixed damage, a hit that can finish a unit prefers the unit it overshoots least.
  - **Area of effect:** a fire mode with an area picks the victim whose radius holds the most units its hit would finish, then the most useful damage (each unit's expected damage up to its remaining HP). Under `focus` the squad's ready area shooters are planned together at the start of the volley (greedy, then one round of moving each shot to its best victim given the others, where that raises the volley's kills or useful damage), so a unit that needs two splashes is not stranded by a greedy first pick (sw-pd2l.4).
  - **Simultaneous fire:** all hits of a tick apply together after fire. A hit on a unit already killed that tick is **wasted**; with the damage beyond the killing hit's need it makes up **overkill**. Damage granularity sets an unavoidable floor (a 3-damage hit needs 12 damage for a 10 HP unit).
  - **Shown:** tracers show where a squad's fire goes; the inspection window shows the squad's focus width and coordination and their terms (§2.1 Transparency).

### Defined conditions
Example: **Bad Hit** = a hit greater than 50% of the unit's HP (R3Q10).
- The tooltip shows "(5 HP)" on a 10 HP unit and "(Any Hit)" on a 1 HP unit.
- A +25% *base* HP buff counts towards the threshold; +25% *temporary* HP does not.
- "Sturdy" doubles the threshold, and the tooltip shows it in green as beneficially modified.

### Other combat rules
- **Terrain, line of sight, cover** (R3Q8): these apply. Movement types use feature cost tables (R6Q8).
- **Range and vision** (2026-11-17): a squad engages enemies its *side* can see (shared spotting), within its weapon range. In range means unit to unit (U1Q28, sw-txnj.5): some armed unit of the squad has some living unit of the enemy squad within its own weapon's range, so a squad engages as its first unit comes into range, not when the squads' centres are a weapon range apart.
  - **Direct fire:** each shooter also needs its own line of sight to the unit it hits.
  - **Indirect fire:** a fire mode flagged `indirect` (the mortar) needs no line of sight. A spotted target in range is enough, so spotters matter to artillery.
  - **Attack orders** (U1Q11, U1Q28, U1Q29; details U1Q37): see §2.15 Closing to fire. Each armed unit of an attacking squad walks to its own firing position, within the squad's coherency radius, and opens fire there on its own as soon as it can. A unit has a shot when its own weapon reaches a living unit of the engaged squad (outside its minimum range) and it has a line to that unit, or the weapon is indirect. The anchor advances until every armed unit has a firing position. Squads built around one long weapon still stop at that weapon's range; mixed squads walk their short weapons in.
    - **In play until it is built:** an attacking squad stops to fight once it has a shot (target in reach, and an indirect weapon or a unit with a clear line). It keeps standing while its weapons reload or cool down. It closes in only when no unit has a shot, so slow weapons that can't fire on the move don't walk into the enemy.
  - **Shown:** with one squad selected, each visible enemy is marked "in range" (it has a shot), "no line of fire" (in reach, but no unit has a line), and "spotted" when only allies see it. The marks come from the same rule (LineOfFire) the attack orders use. They show in Planning, and during playback (U1Q8; U1Q37 for playback).
  - **Pair relations** (U1Q8; U1Q37): with a squad selected (or inspected) and another hovered, a tooltip lists what each is doing about the other; the right-click comparison menu lists all of it. Each line is one *relation fact*, and each fact names the rule it comes from:
    - **Range** (§2.6 Range and vision): in range, no line of fire, too close (inside a fire mode's minimum range), or out of range with the gap in metres; with how many of the selected squad's units have a shot. From the per-unit shot gate the fire pass uses.
    - **Sight** (§2.7): sees it with its own eyes, or only through allies' spotting.
    - **Targeting** (§2.6 Attack orders): firing at it, or aiming at it but not firing, with the hold-fire reason (reloading, cooling down, no line of fire, ...); or ordered to attack it and closing in; or, with no attack order, it is the enemy the squad would engage next (the same nearest-visible-in-reach rule the sim uses).
    - **Under fire** (§2.6): the hovered squad fired at the selected one recently.
    - **Fleeing** (§2.6, fall back): falling back or withdrawing away from it, when it is the enemy the fall-back runs from.
    - **Moving toward / away** (behaviour only): which way it is moving relative to the other squad.
    - **Coming contact** (§2.2 Forecast, Planning only): the forecast contact between the two, its time and outcome summary, with the forecast caveat beside it.
    - **Reaction** (§2.2 reaction window only): the hovered enemy triggers a reaction of the selected squad, or a queued reaction targets it.
  - **Same rules, not a copy** (U1Q8): relation facts are computed by the functions the simulation runs (shot gate, target pick, fall-back threat, LineOfFire, the forecast), never by a parallel formula. During playback they are computed on the battle state at the moment shown (U1Q37).
  - **Fog** (U1Q37): relations exist only between squads the viewer can see. About an enemy squad, only what its behaviour shows: whether it fired at a squad, whether it is moving, which way, and what its public weapon range reaches. Never its orders, its chosen target before it fires, its hold-fire reasons or its reload. This is the rule `BattleActivity.squad_seen` already applies to activity.
- **Readying** (R7Q3): a data-driven behaviour in which a squad needs some time before a separate behaviour becomes available, like a siege-mode transformation or building ammunition. While readying, a squad can create Prowess Vacuum, as data. Interrupting a readying squad floats the interrupter's Prowess.
- **Scavenging** (R3Q7): free for now. Survivors pick up squad upgrades, and limited upgrades are re-equipped up to the maximum on the turn after casualties (R4Q10).

## 2.7 Vision, Detection and Concealment
- **Sight** (R8Q1): every squad has a sight radius, limited by line of sight. Sight reveals normal enemies and lifts the fog of war.
  - **Scale** (owner, 2026-12-05, sw-iqil): sight is large compared with range and movement, so a battle is mostly about who sees whom first. The yardstick is the line rifle squad, which sees about twice its rifle's range (80 m against 40 m). Other squads are set from their senses, not their weapons:

    | Sees | Squads |
    |---|---|
    | Further than a rifle squad | scouts (110 m), marksmen with optics (120 m), angels (100 m), robot sensors (90 m) |
    | As far as a rifle squad | line infantry: rifle, assault, heavy weapons, rocket and engineer teams (80 m) |
    | Less far | mortar crews heads-down on the tube, who rely on spotters (70 m); untrained civilians (50 to 60 m) |

  - **Battlefields** are sized to match: deployment areas are about 200 m apart on Crossroads (300 × 150 m), so the sides start out of each other's sight. Arena pits stay small, and everything in them is in sight by design.
  - **Built** (sw-arse): each tick the vision pass reads every squad's sight and detection reach once, and a squad tests only the enemy squads in a grid around it whose cells are as wide as the longest reach. Same result as testing every pair, at 2.4 ms instead of 24 per tick for 160 squads (`docs/design/u1/firing-positions-los.md`).
- **Detection and Concealment** (R7Q4) are *abilities* some squads have, natively or through abilities or equipment. They are not universal stats.
  - **Detection:** reveals concealed squads within its radius. Its source defines the radius and how Instinct affects it.
  - **Concealment:** its source defines how terrain traits, activities and Instinct affect it.
  - **Cost:** an active Detection or Concealment sinks Instinct. A source that costs 0 is on by default.
  - **As abilities (E3Q7):** both are toggled abilities whose bundles modify two squad stats, `concealment_pct` and `detection_radius`. Terrain and activity modifiers are effect conditions (on a feature, moving, firing within 2 s). Two engine rules apply: Instinct relative to Neutral shifts concealment by about ±25 points, clamped to 0–95%, and Instinct efficacy scales the detection radius.
  - **Toggling** (R8Q2): toggling is a planning order. It takes effect at execute start and is hidden from opponents, who only see its effects.
  - **Auto-off** (R8Q2): when Instinct reaches Broken, or another data-defined band, the effect breaks. Players can configure auto-off rules, such as "after X turns" or "when Instinct is below X".
- **Ambush:** an attack begun while the target hasn't detected the attacker (R6Q1).
- **Intercept:** a charge against an enemy squad that is itself charging one of yours (R6Q1).
- **Information hiding:** disguise, hallucination and cloak abilities plug into this system (R2Q18).

## 2.8 SIMPL pressure systems
Five squad-level pressure systems (R5Q2, R5Q8):
- **S**tamina (formerly Endurance)
- **I**nstinct (formerly Reflex)
- **M**orale
- **P**rowess
- **L**egend

### The shared contract (R4Q4, R5Q1)
- **Pool:** each system is a pool with a capacity. Its percentage maps to five bands:

| Band | Range |
|---|---|
| Surging | 90–100% |
| Primed | 65–89% |
| Neutral | 40–64% |
| Fraying | 15–39% |
| Broken | below 15% |

- **Verbs** (R6Q2): actions and events **Float** a pool (add pressure) or **Sink** it (create vacuum). A pending sink shown in a forecast is **Vacuum**. Crossing into the top band is a **Surge**; crossing into the bottom band is a **Break**.
- **Drift:** every system starts at Neutral and drifts toward it at its own rate.
- **Parameters:** each squad's pools have a starting value, a neutral value, a drift rate and a sensitivity profile (R5Q8). Everything is parameterised for the Pressure Lab (R5Q3, R6Q6).
- **No direct band multipliers** (R5Q4): effects come from composition. If high Instinct raises a squad's accuracy, that squad's data says so. Sensitivity profiles and band traits are content paths.
- **Leaders** (R5Q2, R6Q5): when a surge benefit needs an individual, the squad's unit tagged `leader` uses it. The tag is validated at squad instantiation. When a squad has no leader, it falls back to the highest-proficiency unit, then the lowest ID.
- **Ledger** (R6Q3): all pressure flows are source-tagged into a per-battle ledger, which consequence selection and analytics read.

### Morale: the governor (R4Q4, R5Q1, R5Q3)
- **Generation:** mainly a base rate. Not every commander feeds Morale. Holding objectives is a source for some squads, not universally.
- **No direct damage link:** Morale isn't tied to damage, losses or being attacked, to avoid perverse incentives. Combat affects it only at second order.
- **The only channel between systems:** on a fixed tick interval during Execute, Morale pays into below-Neutral systems, weighted by capacity × deficit. It leeches from above-Neutral systems.
- **Broken Morale:** it leeches pressure from the other systems, so capability degrades according to each squad's strengths and weaknesses. There are no arbitrary failed charges or ignored orders.
- **Later:** contagion and battle-event inputs (R5Q3).

### Stamina (R3Q7, R4Q5)
- **Sinks:** high exertion such as sprinting, sustained running, climbing, building and digging. Stamina can also take damage directly.
- **Effect:** at Neutral, a squad runs at 100% speed and efficacy. Vacuum proportionally reduces the run bonus and dig, climb and build speeds.
- **Recovery:** below Neutral, Stamina receives proportionally more of Morale's distribution.

### Instinct (R4Q6, R5Q5, R7Q4)
Reaction and precision.
- **Affects:** detection range, damage point, the moving-accuracy penalty, turn radius and speed.
- **Sinks:** shooting on the move, being selected for a reaction, and running Detection or Concealment.
- **Split later?** It stays one stat; a Precision split happens only if needed. Aiming draws on Instinct, Prowess and Stamina (MF1Q1, §2.16).

### Prowess (R6Q1, R7Q2, R7Q3, U1Q15)
Battlefield presence: a squad's effect on the shape and flow of battle beyond raw numbers, including how well it distributes its fire (U1Q15).
- **Fire discipline** (U1Q15, U1Q17, U1Q18; sw-pd2l.5; U1Q37; numbers are data):
  - **Efficacy:** Prowess value / Neutral, from 0 up to capacity / Neutral (about 1.9 by default). Unlike Instinct it rises above 1.
  - **Focus quality** q = discipline × efficacy, clamped to 0–1. A unit fires at the nearest of the first K candidates in kill priority (in area modes, in area score), where K = 1 + (1 − q) × (candidates − 1). The fraction of K is carried by a per-unit accumulator (`acc_focus`), so the fuzz is deterministic (R2Q6). q = 1 is the kill-maximising distribution (U1Q14, U1Q15); q = 0 is plain nearest-target fire, spread thin (U1Q16).
  - **Coordination** c = coordination × efficacy, clamped to 0–100%; a squad with `datalink` ignores efficacy. Each unit volley adds c to a per-unit accumulator (`acc_coord`); when it reaches 100 the unit sees its squad's queued hits this volley (and follows the area plan), and 100 is taken off. Otherwise it sees only HP already lost and may pile onto a unit that is about to die: overkill (U1Q16, U1Q18).
  - **Defaults:** ruleset `fire.discipline_pct` 58 and `fire.coordination_pct` 90 (sw-8aek; was 70). 58 is the lowest discipline at which the Surging floor (90, Neutral 52) still gives q = 1, so Surging is exactly focus.
  - **Squad override:** a squad template's `fire` object sets `discipline_pct`, `coordination_pct` and `datalink` (Data Model §3.3); the stats `squad.fire.discipline_pct` and `squad.fire.coordination_pct` are what effects modify.
  - **Arithmetic:** q, K and c are integer permille with defined rounding, like all sim maths (§2.1).
  - **By band, with the defaults** (discipline 58%, coordination 90%): Neutral focuses on a few units with some fuzz (q ≈ 0.5–0.7, c ≈ 55–85%) (U1Q17); Surging is exactly focus (q = 1, c = 100%) and swaps off covered units at once (U1Q18); Fraying spreads and overkills (q ≈ 0.2–0.45, c ≈ 20–50%); Broken is worse still.
  - **Which way a squad fails is content:** a low-discipline squad (`hf_militia`, discipline 30) spreads its fire; a high-discipline, low-coordination squad (zealots) piles on; a datalinked squad (`cr0_patrol`, coordination 100 with `datalink`) keeps coordination at 100%.
  - **No direct band multipliers (R5Q4):** discipline and coordination are squad stats that effects can modify; efficacy is continuous, and is not a band multiplier.
  - **When it applies** (U1Q33): fire discipline is the `prowess` policy. It has been the default since sw-pd2l.7 (baseline era 14); before that the default was `nearest` (§2.6 Fire distribution).
- **Not a float** (U1Q37): kills and efficient volleys do not float Prowess, which would snowball (compare Morale's no-damage link).
- **Sinks:** using magic, readying special attacks or abilities, and commander duels. General melee is not a sink.
- **Floats:**
  - enemy squads reacting to your orders, such as a revealed charge turning their attack-move into a retreat
  - intercepts
  - ambushes
  - interrupting an enemy's readying
- **Duels:** out of the design space for now (R7Q2).

### Legend (R4Q7, R5Q6, R6Q3, R6Q4)
- **Squad-level, outside Morale governance.** Sensitivity profiles tune what touches Legend and what Legend touches.
- **Archetypal actions only for now:** Legend moves on actions that fit the squad's archetype. Damage dealers dealing damage, tanks tanking, scouts revealing and ambushing, sappers hitting buildings and vehicles.
- **Persistent effects:** holding pressure gives minor in-battle bonuses. Only a Surge or a Break makes a persistent change.
- **Consequences:**
  - **Story categories, not bonus/malus.** Persistent changes feed the squad's story. Example: an honour guard's broken Legend lowers its fire priority for enemy autobattle. That hurts its story but enables a break-away gambit through overwhelming fire.
  - **Choosing:** at Intermission, three options are offered and the player picks one.
  - **Tags:** consequences carry loose associative tags (Reputation, Doctrine, Bond, Kit, Burden), not forced groupings.
  - **Unchosen options:** the two unchosen options are archived and later combined into Angel versions of the squad (§2.11).
  - **Upgrades:** surge upgrades are applied in an Intermission popup when immediate; when a refit is needed, they get a notice line instead (R4Q10).
- **Avoid boring pools:** consequence pools shouldn't produce "the killer kills faster". The pool is influenced by what is boosting Morale.
- **Later:** a deep dive is pending.

## 2.9 Overworld
### Map and features
- **Map** (R3Q22, R4Q12): hex plots carry **features**, which come from map-generation passes, player activity and natural events. Features are not prescriptive terrain types. Maps come from seeded templates (R3Q13).
- **Routes** (R4Q12, R4Q13): a commander's planned hex path.
  - **Quick actions along the route:** drop off a battleforce, including up to 1 hex off the route at a movement cost; pick up caches; claim unheld sites beside it (see Claim).
  - **Activities:** refit, recruit, a commander-led battle, converting a resource node. These require ending the route on the hex.
  - **Battle tiles:** routing onto a battle tile ends all movement. To route elsewhere, that segment has to be removed.
- **Interaction timing** (R6Q14):
  - **Uncertain outcomes** (negotiation, battle, interactive events) are presented at the start of a turn in which the player has a commander uncontested on the hex.
  - **Stable outcomes** (pickups, captures) happen as a commander routes through. Settings an owner keeps on its features (production output, rally points) and owner actions are made during planning from anywhere, with no commander (U1Q24).
- **Control** (R6Q14, R7Q8): only Commanders flip a controllable feature. One that somebody holds has to be entered. One that nobody holds is also taken from beside the route (Claim, below). A garrisoned feature needs an engagement first.
- **Names** (quality pass, 2026-12): commanders, towns, mines, forts and the like have names, so the player reads "the mine at Ravenmere", never a number or a grid reference.
  - **Where they come from:** a commander kind or site kind may name a pool; the match seed deals from it, each name once. A map can name a hex itself (the story's places). A second site on a hex shares its place's name.
  - **Squads** are counted as they are raised, per side and kind ("2nd Rifle squad"). The squad a commander leads carries the commander's name.
  - **Fog:** a player learns a commander's or a place's name when they first meet it. An enemy's squads are only ever named by kind.
  - Names are identity, not rules: nothing reads them, and dealing them changes no other roll.
- **Turn order:** a turn resolves as movement, then activities, then production; then uncertain features are offered for the next turn.
  - **Caches** are picked up automatically by any commander passing through, ending on or claiming an unguarded hex. Stable outcomes are configured while drafting the route and happen as the commander moves.
  - **Activities** are planned per commander. A commander performs one only if it ends the turn on the planned hex and isn't in a battle; the feature's `activity_cost` in Value is paid then.
    - **Convert** replaces the feature with its `converts_to` feature, owned by the player.
    - **Battle** starts an engagement on the hex.
    - **Recruit** names one of the feature's `recruits`. The squad joins at full strength if the army has room, for `activity_cost` plus the option's cost.
    - **Refit** restores every squad of the army to full strength, for `activity_cost` plus `refit_cost` per unit restored. Planning checks the cost against the army's losses at the time; resolving charges for the losses then.
  - **Owner actions** (U1Q24, amended by U1Q35; in the sim since sw-63wt.9): a feature's owner may use it without a commander. Actions are planned during Planning and resolved after activities, before production. A feature lists which ones it allows in `owner_actions`; the vocabulary is closed:
    - **Buy:** one option of its `recruits` (a squad) or its `sells` (items, `count` per purchase).
      - **Stock (U1Q35, dwelling growth):** every owned turn the feature adds `growth` squads of each recruit option to its stock (default 1; 0 = none). A remote buy of a squad takes one from the stock and costs the option's cost plus the feature's `remote_markup` percent (default 25, rounded up).
      - **Investment:** with no stock, a squad buy is an investment instead. It costs the plain recruit cost now and adds `turns` (default 2; 0 = none) units of work to that squad. Each owned, unengaged turn does one unit of work on each investment, as production does, and a squad is raised every `turns` units.
      - **Items** cost their `sells` cost plus the markup and need no stock.
      - Buying in person stays the commander's `recruit` activity, at the plain price, straight into the army.
    - **Hire** (quality pass, 2026-12): a commander from its `hires`, at the listed cost plus the same `remote_markup`, so hiring in person stays the cheaper way. They stand on the feature's hex with their starting army, as if hired there in person. A hire takes no stock and is not capped per turn; it is cancelled for the same reasons.
    - **Rally point:** set or clear where the feature's output goes (its supply line; see Production and logistics). Already an owner setting; listed here so the UI offers it per feature.
    - **Output:** choose which `produces` option it makes.
    - **Limits:** there is no per-turn cap on buys (U1Q35 dropped it); a feature takes as many buys as its stock, its investments and the Value allow. The Value is paid when the action resolves, not when planned. Planning refuses a buy that alone costs more than the player's Value now; several buys that together cost more are allowed, and the later ones are cancelled.
    - **Resolution order:** players in seat order (ascending), each player's features by ascending feature ID, each feature's buys in the order planned. Each buy pays as it resolves, so the order decides which buys a short purse still covers.
    - **Where a bought squad or item goes:** like produced output. Without a rally point it joins the owner's garrison on the feature's hex (a new garrison if none). With one, it leaves next turn as a caravan on that line. Items go into that garrison's or caravan's War Chest.
    - **Cancelled, with nothing paid, when:** the feature is no longer the player's (captured during movement this turn); the hex is engaged (a battle is there); the hex is contested (a hostile commander, or a hostile garrison or caravan with squads, is on it when the action resolves); or the player lacks the Value. The owner sees the reason as an event (`owner_action_cancelled`: not your feature, engaged, contested, no longer offered, no stock and no investment, not enough Value).
    - **Fog-safe reasons:** a contested hex is reported only as "contested", never naming the commander or band that contests it, so an enemy the owner does not see stays unseen. Cancellations are shown to the owner and its allies only.
    - **Fog:** an owned feature always sees its own hex, so planning never acts blind. Enemies see a bought squad or item appear as a garrison or caravan, never what it holds.
    - **Not remote:** refit, convert, battle and answering offers still need a commander on the hex (U1 synthesis defaults 05-Q3, 05-Q4). Hiring did too until the quality pass of 2026-12: walking a commander back to a village to hire the next one was the largest source of backtracking.
  - **Production:** every controlled feature pays its owner its `value_per_turn`, including one taken this turn.
  - **Offers:** after a turn resolves, each uncertain feature is offered to the one player whose free commanders stand on its hex. A hex with hostile commanders, or an engaged one, gets no offer. The player answers during planning with one of the feature's `choices`, once per offer; the map's triggers decide what the answer does.
- **Hexes are places made of features** (U1Q20; U1Q37): a hex shows the features it holds as separate things, not as one terrain colour. Each feature has a drawing `layer`:
  - **Ground** (plains, forest, hills, lake): the hex's surface. The ground with the highest `draw_order` is drawn as the hex's tile.
  - **Path** (roads): drawn as a strip from the hex centre to each side whose neighbour holds a feature it `connects` with.
  - **Site** (village, mine, barracks, depot, caches, camps, shrines): an object drawn in a slot of the hex, selectable on its own.
  - The layer and layout are drawing only: the rules never read them. Movement cost, sight, control and activities are unchanged.
- **Arrangement** (U1Q21, U1Q22; U1Q37, numbers are data): sites take slots from a fixed table by how many sites the hex has (1–7). They are ordered by `layout_priority` (higher first), then template ID. An eighth or later site shares the last slot with a "+n" badge.
  - **Roads:** on a hex with a path, the arrangement keeps its shape and moves as a group out of the road's way, towards the middle of the widest gap between road directions, and shrinks slightly to fit. Any site still on the road is pushed off it.
  - **Map overrides:** a map may place any site at an exact point in its hex (`at` on its `place` pass). Play never changes the arrangement.
- **Selecting a feature** (U1Q23; U1Q37): any known site can be selected by itself, on the map or in the hex's panel; both highlight it. Selecting a feature also selects its hex. What the player can do with it depends on owning it (Owner actions).

### Guards and movement
- **Guards** (R4Q14, R5Q9, R6Q11, R6Q12): entering a guarded hex triggers an engagement. What overworld forces will do is never revealed before engagement.
- **Banking movement:** commanders whose plan was cut short bank 50% of their unused movement points, capped at one turn, and it expires after the next turn.
- **Neutrals only:** guard and garrison rules apply only to neutral garrisons and features.
- **Chase and intercept** (R3Q22): commander-vs-commander pursuit needs a chase/intercept handler. This is to be specified.
- **Movement:**
  - **Simultaneous routes:** every route resolves at once, in movement-point time. A commander enters each hex when it has spent that hex's cumulative cost, so whoever gets there first arrives first. Ties go to the lower commander ID.
  - **Stopping:** a commander stops on entering a battle tile (joining it), a guarded hex (starting a guard engagement), or a hex holding a hostile commander at that moment, including one about to leave it. So two hostile commanders can't swap hexes or pass each other. Everyone on a hex where an engagement starts or is joined stops there.
  - **Banking:** only a commander stopped with route steps left banks. Arriving on the planned last hex, or being found there by an enemy, is not a cut plan.
  - **Control:** a commander that passes through or ends on an unguarded hex takes its controllable features.
  - **Claim** (quality pass, 2026-12): a commander has a claim radius (`claim`, 1 hex for every core commander). Along its route it also takes the sites nobody holds, and picks up the caches, that lie within that radius, without entering them. So a road through a valley collects what stands beside it, and nobody has to zigzag.
    - **Not claimed from beside:** a site someone holds, a guarded hex, a battle, a hex with hostile squads on it, or one that a free hostile commander is as close to claiming. Someone has to step onto those.
    - **Order:** claims are settled once everyone who enters a hex at that moment has, so it never matters who is worked out first.
  - **Pace** (quality pass, 2026-12): a commander moves about as far in a turn as it can see. Over open ground a full turn ends within the sight it started with; by road it ends within what it could make out from there (sight plus survey). It is a rule for content, checked by a test for every commander on every core map; the great cross, where half the map is road, is the one exception.
  - **Pathfinding** for route drafting is the cheapest path, with ties broken by plot index. It doesn't avoid guards, because the player sees the feature but never what its forces will do, and it never continues through a battle tile.
- **Fog of war** (R8Q4):
  - **Sight sources:** commanders, controlled features, garrisons and caravans each have a sight radius in hexes (their effective sight, `OverworldStats`). A source always sees its own hex, so every controlled hex gives at least self-vision (U1Q26).
  - **Allies:** vision is shared with allies.
  - **Memory:** explored hexes keep their last-seen state.
  - **Four tiers** (quality pass, 2026-12): a hex is **in sight**, **explored** (seen before, shown as last seen), **surveyed** (made out from afar) or **unknown**.
  - **Survey:** beyond its sight a source makes out the lie of the land for a few hexes more (`survey`): the ground, the roads and the landmarks, but not who holds them, no forces and no finds. Surveyed hexes stay known.
  - **Landmarks:** towns, forts, mines, depots and barracks show from survey range. Caches, camps, shrines and vaults have to be seen up close, so there is still something to scout for.
  - **Vantage:** high ground adds to the sight of whoever looks from it (hills: 1 hex).
  - **Contacts:** a hostile force that leaves a player's sight stays on that player's map where it was last seen, marked as a last sighting with its age, for `contact_turns` (3). It goes when the hex is seen empty. One seen walking out of sight is marked on the hex it stepped to. A force that dies unseen keeps its mark until then.
  - **Battle hexes:** their contents are hidden without sight.
  - **Sight:**
    - **Radius only:** sight is a radius in hexes; overworld terrain doesn't block it yet. Every source sees its own hex. An owned feature is a source; a neutral one isn't. Garrisons and caravans are sources too.
    - **Memory** records each explored hex's features (and owners) and the turn they were last seen. It's recorded at the start and end of every turn and around every hex a commander enters, so hexes glimpsed on the way are explored too. Commanders are never remembered, only seen.
    - **Battle tiles are public:** every player knows where battles are, because a route onto one ends there. What's in a battle (who and why) needs sight.
    - **Orders use what the player knows.** Pathfinding, route costs and planned activities see explored hexes as last seen, surveyed ones as made out, and unknown ones as open ground. Movement uses the truth, so a route into an unseen lake stops at its shore without banking.
    - **Events:** a player sees an event about its own or an allied commander or player, or on a hex it saw at the moment it happened (a scout that passed at dawn is not told of a capture at dusk). Other battle starts and ends arrive reduced to where.
    - **Allies** are players on the same team; until campaigns set teams, everyone is hostile.

### Production and logistics (R5Q10, R6Q13)
- **Distributed production:** production is spread across the map, Civilization-like, without tending cities. Features provide production and recruitment activities, like visiting HoMM dwellings and mines.
- **Configuring:** some features let the player select, upgrade or change their output. Most can set up rally routes, or **supply lines**, carried by **convoys**.
- **Convoy merging:** convoys on the same hex along the same supply line merge for interaction, with squads configurable together and items forming one war chest, until they split.
- **Intent:** this design encourages multiple commanders, consolidating battleforces and protecting supply lines.
- **For now:** simple squad, item and resource tiles. Faction or allegiance variants come later.
- **Production and convoys:**
  - **Production:** a feature's `produces` lists squads it can make. Its owner selects one (the first by default). Each turn it advances one step; on reaching the option's `turns`, the squad is made for the option's `cost` in Value. While the owner can't pay, it waits, ready to go. While its hex is engaged, production holds its progress and makes nothing.
  - **No supply line:** produced squads join the owner's detachment holding the feature's hex, which garrisons it until a commander picks them up.
  - **Supply lines:** the owner sends a feature's output to a plot or to one of its commanders. Each squad leaves as a convoy on that line, and changing the line redirects convoys already on it. Capturing the feature resets its output and progress, and its line lapses.
  - **Rallies:** a player sends any of its detachments to a plot or a commander, which makes it a convoy; rallying it nowhere halts it. Survivors of a commander that left its battle rally to it (R8Q3).
  - **Steering:** a player selects any of its garrisons or convoys and moves it like a commander. It follows a route of hexes, through waypoints, at its movement points as a caravan. Steering makes it a caravan. A route may take several turns, and it is used up as the convoy walks. A steered convoy takes the player's way, guards and all. Right-clicking one of the player's commanders sends the convoy to join its army.
  - **What convoys can't do:** convoys and garrisons never take controllable features, pick up caches or perform hex activities (recruit, hire, refit, convert, battle). Only commanders do. A convoy still fights what it meets.
  - **Caravans** (U1Q27; band kinds and sight landed with sw-63wt.2, payload with sw-63wt.3): a squad group without a commander is a **band**. A band is either a **garrison** (holding a hex) or a **caravan** (made to travel; "convoy" is an alias). The kind is data (`band` templates) and gives the band its base sight and movement points.
    - **Becoming a caravan:** a garrison sent somewhere (rally, steering, a supply line) becomes a caravan. A caravan that halts stays a caravan: it keeps its sight and can be steered again.
    - **Holding a hex:** a halted caravan holds its hex like any detachment: it fights what enters, and a commander there picks squads up from it. It is not the hex's garrison, though: drop-offs, production and arriving caravans join the garrison (or form one beside it), never a halted caravan.
    - **Becoming a garrison:** a caravan that reaches its plot joins the player's garrison there, or becomes that garrison if there is none.
    - **Removal** (sw-iqz6.1): a caravan with no squads and no War Chest items is removed at once, so an empty caravan never lingers on the map. This holds on delivery, on a commander picking it up, when its last squad is handed over, when its chest is taken or seized, and when its commander is lost. A caravan whose squads did not all fit stays. A chest-only caravan stays until its chest is taken or seized. Its steered route goes with it. Garrisons are not caravans and are not removed this way.
    - **Walking:** each turn a caravan walks the cheapest path it knows, around hexes it knows are guarded, for its movement points. It moves on the commanders' timeline, after commanders at equal times.
    - **Payload:** what a band carries are components: its squads, their equipped items, and its War Chest. Each squad (and each item it equips) may add to the band's overworld stats (`overworld` contributions). A scout team adds 1 sight to a caravan, up to the band kind's cap.
    - **Effective stats:** systems read a band's effective sight and movement (base + payload, capped), never the raw data. Its tooltip shows each term.
  - **Meeting a commander:** a convoy sent to a commander walks to where that commander's planned route ends this turn, not to where it stood. A commander that enters the hex of a convoy sent to it picks the convoy up there and carries on.
  - **Interception:** like any detachment, a convoy entering a hex with hostile forces or guards, or entered by a hostile commander, is pulled into an engagement and stops. Survivors of a battle it wins carry on.
  - **Arrival:** at its plot, a convoy becomes a garrison, joining the player's garrison there. At its commander's hex, its squads join the army up to the cap, and the rest halt there. A convoy whose commander is gone halts where it is. A convoy left with no squads and no chest is removed instead of halting (sw-iqz6.1).
  - **Merging:** after movement, convoys of one player on the same hex and line merge into one.
  - **Fog:** caravans are sight sources (3 hexes by default, the `band_caravan` kind). Enemies in sight see a convoy and where it moves, but not what it holds or where it's going.
  - **Items:** an option may produce items instead of a squad (`count` per batch). They go into the War Chest of the receiving detachment or convoy, and travel the same supply lines.

### Economy (R2Q15, R5Q11, R6Q15)
- **Value is the sole resource.** It recruits commanders and squads and buys equipment. Supplies, Materiel and Manpower collapse into Value for now.
- **Story experiments:** collectible assets at merchants, trading production for Value, and meta-campaign investments.
- **The real scarcity** is multitasking.
- **Extensibility:** the architecture stays extensible toward deep resource modelling.

### Inventory: the War Chest (R4Q10)
- **The army's inventory:** sortable and filterable, with icons and hover tooltips. A detail view lets you equip valid units.
- **Equipped tab:** organised by squad, for swapping.
- **Availability:** usable anywhere on the overworld outside battle.
- **Refitting** vehicles, monsters and unique units needs special plots.
- **Later:** auto-equip rules.
- **Items and chests:**
  - **Items are per-unit gear** (R3Q7): one item equips one unit and fills one of its three slots. A weapon item replaces the unit's weapon, a defense item its defense, and a kit adds its bundles. An item's `fits` limits which units may carry it (by unit ID, unit tag or squad faction).
  - **Chests:** every commander, detachment and convoy has a War Chest. Identical items in one place stack. Equipped items belong to their squad and travel with it, through trades, drop-offs and convoys.
  - **Equipping:** a commander outside battle equips items from its chest to squads of its army that aren't in a battle, and unequips them back. A squad takes as many as it has units that fit with the slot free, at full strength. The army view lists each squad's items (the equipped tab), and the chest view lists, per stack, the squads with room for it (the detail view).
  - **Casualties:** a squad keeps its items. In battle they go to its first surviving members that fit, leaders first. A refitted squad carries them all again. A destroyed squad's items are scavenged into its commander's or detachment's chest.
  - **Trading:** friendly commanders sharing a hex hand items over during planning (R7Q9). A commander takes the whole chest of its player's detachment on its hex; one left with nothing is disbanded. A convoy reaching its commander hands over its chest; merging convoys merge chests (R6Q13). A caravan left with nothing once its chest is handed over is removed (sw-iqz6.1).
  - **Pickups:** a feature with `items` is a cache: the first commander through takes them into its chest and the feature is removed. The pickup event lists what it found, for the UI to offer equipping.
  - **Unguarded chests:** a detachment or convoy with no squads can't fight. A hostile commander on its hex, or else a hostile detachment with squads, seizes its chest; guards destroy it.
  - **Lost:** a defeated commander's chest, and a destroyed or defeated detachment's, are lost with them.
  - **Fog:** allies see chests and equipped items; enemies never do.

## 2.10 Magic and Ruin in play (R1Q15, R2Q8, R4Q21)
- **Zones:** plots and battlefield areas carry a magic condition: Law (normal), Ruined or Null.
- **Ruin** is a zone condition. It raises costs, lowers efficacy and restricts types, regardless of how the magic is accessed, like denial-of-service or 500 errors. Ruin effects are ordinary effects in the effect language (§2.13), selected through tags.
- **Null:** no magic works.
- **Raw magic** doesn't become available where the Law fails, except in "wacky" scripted circumstances.

## 2.11 Angels in play (R3Q17, R5Q6, R6Q17)
- **Driven by behaviour data:** Angels are an undirected narrative force (not a player faction), driven by behaviour data through the trigger system.
  - **Angels in the overworld:** triggers place and remove features, so Angels can appear as guarded `hex_angel_host` features in front of resources. Its guard is a placeholder until the Angel roster. Stealing items and the inverted auto-resolve still need their own actions.
- **Interference:** they act as filler interference. They give battle in front of resources, eat turn timers with nonsense dialogue, and steal or move overworld items.
- **Inverted auto-resolve:** a commander with no battleforce can temporarily disperse Angels by engaging them. This is required to clear movement-blocking Angels in the Angelfall mission, but it doesn't work in the final key battles.
  - **Engaging with no battleforce:** a commander engages with no battleforce by planning the built-in `none` preset without its own squad (`lead` off).
    - **Dispersible guards:** if every guard on the hex has `dispersal_turns`, they are dispersed (`guard_dispersed`, for triggers to count) and come back after that many full turns (`guard_returned`). The commander takes the hex.
    - **Any other guard holds:** the engagement ends with no battle. Before this rule, a commander with no squads cleared any guard.
- **Guards in battle:** the neutral side's squads take orders from `GuardController` at each Reveal, deterministically from their own observation.
  - **Every guard** attacks the nearest enemy squad it sees.
  - **Hunters** (keyword `hunter`, the Angels) go for squads with the `civilian` keyword first, and when they see nobody they sweep to the nearest zone they don't hold.
- **Accumulation:** every Angel not fought becomes one to face later. In the preventable-Angelfall campaign, Angel forces are added or replaced with squads built from the player's unchosen Legend consequences.

## 2.12 Disconnects (multiplayer) (R6Q23, R7Q10, R7Q11)
- **Pause:** the game pauses and gameplay locks. Lobby chat stays available, showing the dropped player's status.
- **Countdown and vote:** after a 30 s reconnect countdown, the remaining players vote:
  - **Drop:** an AI takes over immediately. Not available in ranked.
  - **End:** return to the multiplayer screen.
  - **Return to lobby:** the same players and settings.

  Players may keep waiting. The vote needs majority+1, dropping to a simple majority after another 30 s. End and Return-to-lobby both count toward ending.
- **Host drop:** host migration runs first, then the flow above, authoritative from the new host.
- **Ranked:** a vote-ended match is a forfeit for the disconnected side, and void if everyone dropped. There are no penalties until usage data exists.

## 2.13 The effect language (E1–E4)
One language describes every simulation-side effect: abilities, statuses, equipment, traits and keywords, terrain features, zone conditions (including Ruin), Legend consequences, commander abilities and overworld feature effects. Items, weapons and abilities share effects the way they do in Brotato (E1Q1). The campaign trigger layer (§3.5) stays separate and *invokes* effects.

### Effects and bundles (E1Q2, E2Q13)
- An **effect** is: operation, target, magnitude, condition, duration, stacking, tags, source.
- Abilities, statuses, items and features are named **bundles** of effects. Bundles are package templates: referenced by ID, inheritable, schema-validated.
- The vocabulary (operations, selectors, conditions) is **closed** and engine-provided. Data never holds formulas. New vocabulary arrives with engine updates, and later through opt-in Lua operations (E1Q4).
- **Magnitudes** are a constant, or a constant **per stack**. Stack counts come from auras, selector counts, accumulator values or pool values. There is no separate scaler category (E4Q2).
- **No chance** (E1Q6): accumulators replace it, and their counters are visible.
- **Tags** go on everything: effects, abilities, weapons, damage. Selection, resistances, restrictions, Ruin and Null all work through tags. The tag list is a moddable registry with glossary entries (E1Q7, E2Q10).

### Stats (E1Q3, E3Q1, E3Q2, E3Q4)
- Effects touch **registered stats** only. The registry is derived from the schemas and covers every stat, each with a glossary name, unit, rounding, min/max and scope (unit or squad). A value without a data field gets one, with a sensible default. For example, a reaction's cost is `ability.activation.costs.instinct`.
- Systems read **effective values**, never raw data.
- HP, temporary HP and every pool are fixed-point. One decimal is shown only when the value is fractional. Death is at HP ≤ 0, and thresholds compare exact values.
- **Ratio-keeping:** when a maximum changes, every current/max pair keeps its ratio, unless the effect is flagged *restores*. Example: 17.5/22.5 becomes 11.66/15 when a +50% increased max wears off.

### Modifier order (E2Q1)
PoE-style wording: **"% increased"** values add together; each **"% more"** multiplies separately.

base → flat → summed increased → each more in turn → override → clamp → one rounding.

Every step is recorded in a **trace**, which the inspection window shows. Showing the calculation is the answer to PoE's opacity.

### Applying changes (E2Q2)
Lasting effects change computed values. Damage and other one-off changes are **queued** against their owner, and the owning system applies them; for example, the health system applies damage. All fire in a tick therefore lands simultaneously.

### Selectors, hooks, stacking, durations (E2Q3–E2Q7, E3Q10)
- **Selectors** order results deterministically: distance, then ID. "Within a distance of tagged allies/enemies" is tracked only out to the furthest range any active effect uses.
- **Hooks:** an effect may trigger further effects one level deep (hard chain depth 1), with optional cooldowns. More hooks can be added later, and the depth rule may be relaxed.
- **Stacking:** refresh (the default), stack, independent, or strongest, counted per source or per target.
- **Durations:** time; overworld **distance** (hexes the holder enters by its own movement); and story-campaign **banks** (per profile and namespaced, with cross-campaign reads declared in the manifest; story campaigns only) (E3Q9).
- **No conversion** in v1: only "extra damage as type X" (E2Q8).

### Accumulators (E2Q9)
Fields: starting value, value, step size, counted event (second, attack, hit, health lost, distance, squad casualty, …), threshold and reset condition. Tooltips name the event, e.g. "next in 2 hits", "next after 10 metres", "next after losing 10 hit points".

### Abilities (E2Q10, E3Q6, E3Q7)
- An ability is a bundle plus an **activation**: costs, cooldown, charges, ready time, range, targeting, toggle.
- Abilities are planning orders validated against their activation. Toggles (Detection, Concealment) and reactions are abilities.
- **Readied states:** what the state does, how long it lasts and which conditions lose it are all data.
- **Activation:**
  - **Using an ability:** an order's ability entry is checked against cooldown, charges, costs, targeting and range, then applied at execute start. A squad-targeted bundle is held by the target and sourced from the user.
  - **Toggles:** a toggle pays upkeep every tick while on. It switches off when a pool it sinks reaches its auto-off band.
  - **Reactions:** a reaction pays its costs (Instinct, default from the ruleset) when it fires on contact. Its bundle sees the trigger as "other". Reaction bundles use the `order` operation: hold, fall back, or attack the selected squad.
  - **Readying:** readying sinks the squad's Prowess every second (the Vacuum), then applies the bundle as the readied state. Its `lose_on` events (move, attack, damaged, casualty) cancel readying or end the state. An enemy that interrupts readying floats its own Prowess.
  - **Instant bundles:** a bundle with only on-application effects and no duration is released as soon as it has acted.
  - **Stats:** activation numbers are `ability.activation.*` stats, so effects can change them for a whole squad.

### Text and inspection (E1Q5, E2Q3, E2Q11, E2Q12, E3Q8)
- Rules text is generated from data via localised templates with glossary terms and live values. Authors write flavour text only.
- Show calculated numbers, never words like "recently".
- Anything visible is inspectable, except deception-tagged effects, which show their disguise.
- An **inspection window**, available in planning and playback, gives per-unit breakdowns behind tabs or unit cards. Comparison tooltips show how unit and squad stats would change.
- The UI only formats values it receives from the Game API; it never computes them.
- **The inspection call:** `BattleSession.inspect(player, squad)` returns, for one squad:
  - **Strength:** living units against the template's starting count, e.g. "7 / 8 units".
  - **Squad and per-unit stats:** each with base, effective value and the step trace. Trace terms name the bundle each modifier came from, and every fire mode is listed.
  - **Effects held:** stacks, remaining ticks, rules text and accumulator progress, e.g. "Next in 2 hits".
  - **Own squads only:** pools and abilities (state, cooldown, charges, effective costs, rules text).
  - **Visibility:** own squads are always inspectable; enemy squads only while seen. For anyone but the owner, deception-tagged bundles appear as their disguise, in the effects list and in the traces.

## 2.14 Battle space (O1Q8, O1Q9)
**Status:** the grid, passability and routing are specified here; the owner said to build them on 2026-11-16. Deployment: a squad's anchor and each of its units start on the nearest cell the squad can enter, so a deployment area painted over a wall or water still fields the side. Charges are not built. It fills the gap behind §2.6's "terrain, line of sight and cover apply".

### The grid
- **Cells:** a battlefield is a grid of 1-metre cells. Each cell holds one terrain feature. Positions stay continuous fixed-point; the grid is what terrain, cover, line of sight and routing read.
- **Fixed during a battle:** terrain doesn't change once a battle is set up, so line of sight and routes are answered from data derived from it once per battle (sw-arse: a byte per cell plus 64 KiB for line of sight; route plans cached per map). Changing terrain mid-battle (destructible cover, smoke) would need those rebuilt; nothing does yet.
- **Authored maps:** a battlefield's cells come from a painted map (Data Model §3.5).

### Passability
- **Per movement type:** each movement profile has a cost per terrain feature (R6Q8). A cost of 0 means that movement type can't enter the feature. So a lake stops infantry and not flyers, with no separate rule.
- **Deployment and orders:** a squad can't deploy on, or be ordered to, a cell its slowest member can't enter. An order to such a point is moved to the nearest cell it can reach.

### Routing
- **Squads route, units follow.** When an order is applied, the squad plans a route for its formation anchor: the cheapest path for its slowest member's movement type, around impassable terrain and preferring cheaper ground. Units keep steering to their formation slots.
- **Deterministic:** integer costs only; equal-cost routes are broken by cell index.
- **Moving targets:** a squad attacking another squad re-plans when its target has moved more than a set distance (data; default 8 m) from where the route was planned to.
- **Forecasts:** the planning forecast runs the same movement, so its ghosts show the route the squad will take.
- **Fog:** a route is planned on what the side knows (§2.16 Fog of war). Where a battle has no fog of war, which is every format until MF1 is switched on, that is the true terrain: only squads are hidden.
- **Routing:** `BattleRoute` plans on the 1-metre cells, one straight leg at a time.
  - **Legs:** the squad walks straight to a waypoint and plans the next leg when it gets there. A leg is the farthest point on the cheapest cell path that it can walk straight to at no more cost. On open ground that is the destination itself, so squads move as they did before.
  - **Costs:** entering a cell costs 10, or 14 diagonally, times the cell's cost for the squad. A squad pays what its slowest member pays, and can't enter what any member can't. Diagonal steps never cut a corner.
  - **Unreachable points:** the squad goes to the nearest cell it can reach: the closest ring of cells around the point that has one, then the least straight distance, then the lowest cell index.
  - **A squad standing on an impassable cell** steps out to the nearest passable one first.
  - **Impassable features:** a feature marked `impassable` costs 0 for every movement type that doesn't list its own cost for it. The core data has `wall` and `water`.
  - **Not state:** a leg depends only on the map, the squad's costs and the two cells, so plans are cached with the rules and never saved or hashed. The squad's current leg is state.
  - **Measured** (200 × 100 map, one plan): about 17 ms across open ground with forests, about 48 ms through a comb of walls, 2 µs when cached. A plan happens once per leg, not per tick.

### Navigation data (sw-pjrr)
What the router can know before anybody moves is **baked once per battlefield and saved with it**, and every battle, forecast and planner of that battlefield shares the one bake (`BattleNav`).
- **What it holds,** per route class: the cost and connected region of each cell, the gate graph with its in-sector path trees (`RouteGates`, the coarse layer of the hierarchical A*), and the **clearance** of each cell: how far the nearest obstacle more than 4 cells long or wide is. Smaller ones (pillars, boulders) are left out: units step round those one by one.
- **Where it is saved:** in the package's `nav` folder, written by `hx godot run res://src/tools/bake_nav.gd` after a map, terrain feature or movement profile changes (a test fails until it is run). Other maps (mods, maps being edited) are baked on first use and kept in `user://nav`.
- **Never stale:** a bake is found by the hash of the terrain and costs it was made from, so an edited map simply has none yet. Terrain changed during a battle is baked again in memory and never saved.
- **Deterministic:** loading gives exactly what baking would.
- **Not the overworld:** paths over its true terrain would give away what a player hasn't explored (§2.9). There, a search is kept while what the player knows stays the same, and continues from where it stopped (`HexSearch`).
- **No per-destination flow fields:** a field over a whole battlefield for each destination costs more than the plans it replaces. The baked in-sector trees do that job, and squads sharing an order share one route (Clusters).
- **Measured** (`src/tools/bench_nav.gd`, 300 x 150 m): setting a battlefield up takes 30 ms from disk and 0.2 ms when already in memory, against 1,650 ms to bake it.

### Formations fit the ground (sw-pjrr)
A route is planned for the anchor; the formation around it is fitted to the ground (`FormationFit`), so a squad flows through a gap instead of pressing against its sides.
- **With room, nothing changes:** the formation is as its template says.
- **Without:** each side draws in to the room on its side. When that would put slots closer than 55% of their spacing, the side folds back like a hinge, so in a narrow place both sides trail the anchor as files.
- **Ahead of time:** the room a few metres along the leg counts too, less the nearer it is (a 45° funnel). A squad narrows on its way to a doorway and opens up after it.
- **Slots are always on ground the squad can enter.** One that lands on an obstacle moves towards the anchor.
- **Continuous and in order** (amended by §2.16 A squad in motion): slots glide and never swap, so units don't cross each other, and separation keeps them unstacked.
- **Not state:** a function of the anchor, facing and leg. Nothing is saved or hashed.
- **Measured** (rifle squads on a 60 x 40 m field, before → after): four squads sent to one point past a block never settled (units circled it, turning 267° per metre walked) → settled in 1.9 turns at 11° per metre; through a 5 m corridor, units 3.6 m from their slots on average → 2.3 m.

### What v1 leaves out
- **Body blocking** (specified in §2.16, MF1Q7): units and squads don't block each other's movement or routes. Units are kept apart by separation (Separation and coherency, below), squad-mates too, so two squads sent to one place interleave instead of stacking; nothing stops a squad walking through another.
- **Elevation:** there is no height. The map format reserves an elevation layer (Data Model §3.5) so it can be added without a format change. Adding it is a rules decision, not a presentation one.
- **Formation width:** a route is planned for the anchor point, so the route itself doesn't widen for a wide formation. The formation fits the ground instead (above).

### Unit movement (sw-ll4.16)
- **Terrain collision:** a unit can't enter a cell its own movement type can't (cost 0). If its step would, it slides along the wall on one axis (x first) when that is open, else it stands still for the tick. A unit already on an impassable cell (deployed or displaced there) may leave it.
- **Coherency:** formation slots lie on ground the squad can enter (Formations fit the ground). There is no separate leash distance: slots are at most a formation's width from the anchor.
- **Units round walls** (built, sw-txnj.18): a unit whose step toward its goal (slot, firing position, or the anchor when out of coherency) runs into terrain asks the squad's route planner (`BattleRoute.next_waypoint`, the same cached plans the anchor uses, by the squad's route class) for the next waypoint and steps along that leg, sliding along it if the step clips a corner. A unit out of coherency also follows the route while the straight line to its anchor is not clear (corner-safe), so it doesn't flip between the route and a line that clips a corner a few steps on. A rifle line through a 6 m doorway to a point off the door's axis now arrives whole (it left units 25 m behind).
- **Not built:** body blocking (separation only pushes units apart, sw-txnj.12).

### Separation and coherency (U1Q10)
**Status:** the coherency radius (sw-txnj.4), separation (sw-txnj.12) and squad footprints (sw-txnj.13) and clusters (sw-txnj.14) are built. "What v1 leaves out → Body blocking" (O1Q8) and "Unit movement → Coherency" above still hold.
- **No body blocking** (in play; MF1Q7 replaces it for enemies, §2.16 Bodies meeting). Units and squads never block movement or routes. Routes stay static and cached (§2.14 Routing).
- **Separation** (built, sw-txnj.12): after units steer to their slots, a unit closer than its separation radius to another unit is pushed apart along the line between them, half the overlap each. Squad-mates are pushed too (sw-txnj.20, ruleset `same_squad_separation`, default on: owner 2026-11-28, sw-lonr), so units converging on slots or firing positions never stand on top of each other. Measured before the flip (sw-txnj.20): fp_dps damage within a few percent either way; separation cost at 208 units 0.38 ms off, 0.46 ms on.
  - **Radius by size class** (ruleset `separation_m`, a unit's `size_class`, default medium): small 0.4 m, medium 0.6 m, large 1.2 m, huge 2.4 m. A class `separation_m` leaves out separates at a quarter of its body size. A squad's behaviour for its current order can set its own radius instead (`separate`, §2.15; sw-txnj.17). A pair keeps the larger of its two radii apart.
  - **Body size** (ruleset `body_m` by size class, sw-txnj.20; small 2.0 m, medium 2.6 m, large 3.4 m, huge 4.8 m): how big a unit is drawn. It is separate from the separation radius (owner 2026-11-28). The battle observation carries it per unit (`body`), and the battle view draws every unit at its body size times the zoom, clamped only by zoom (10 to 160 px), never by its neighbours, back to front by y (sw-txnj.21). A creature may set its own `size_class`.
  - **Pushes:** computed from the positions after units step, summed per unit, capped at the unit's speed (at least its walk speed per tick, so a standing unit can be nudged), and applied together, so row order doesn't matter. Integer math.
  - **Walls:** a push never enters a cell the unit can't (the terrain-collision slide rule applies: x first, then y, else the push is dropped).
  - **Tie-breaks:** units on the same point push along the lower unit ID's facing: that unit steps forward, the other back.
  - **Walking past:** a push on a unit that moved this tick that runs against its heading turns sideways (the side it already leans to, its right if straight back), keeping its length, so two units walking head-on step around each other instead of locking.
  - **Standing beside:** a unit is **crowded** while a unit of another squad stands within 1.5 × their separation distance. A crowded unit of a squad whose anchor stands counts as arrived within its separation radius of its slot or firing position, so it stays beside the other squad's unit instead of stepping back into it (and firing on the move) every other tick. The flag is state (`crowded`, set by each tick's pass).
  - **While arriving** two units stepping onto one point can overlap for a tick, since a push is capped at the unit's speed: 0.32 m at worst in `separation_clump`; settled, no pair is under the distance.
- **Squad footprints** (built, sw-txnj.13): two friendly squads ordered to the same point are given points one footprint apart: the nearest free ring position, then the one nearest the squad (its approach side, so a follower doesn't walk round the point; sw-txnj.13 attempt 3, which also brought the utility AI back to beating an idle player), then the lowest cell index. A footprint is the formation's width (twice its half-width, at least one spacing). Only move and attack-move points count; the first squad in the order batch keeps its point, and a squad whose point is unchanged keeps it. The points are set at execute, so the forecast ghosts show them.
  - **Claim order (sw-763l):** the first squad in the batch keeps its point, so the order batch decides who takes the point. The engine keeps that rule. The zone controller (the baseline profile) sends its attack-moves nearest squad first, ties by the side's frame position, never by squad list, so the claim is mirror-neutral. Before this, the first-listed squad of each side always took the zone centre, and the duel was decided by seat (seat 2 won all 108 Pressure Lab runs of `fire_distribution`).
- **Coherency radius** (U1Q10, U1Q29; data per formation; default (U1Q37): the formation's half-width + 4 m): how far a unit may be from its squad's anchor. Under attack orders, units seek their firing positions inside it (§2.15 Closing to fire).
- **Coherency:** a unit more than its squad's coherency radius from the anchor heads straight for the anchor (this exists, §2.14 Unit movement). The anchor also slows to half speed while any unit is out of coherency, so squads don't string out around corners (a graded pull replaces this, §2.16).
- **Clusters** (built, sw-txnj.14): squads given one shared order (a multi-select move) share one route plan and keep their offsets from the cluster's lead squad, which is the lowest row. A cluster's leg is the lead squad's leg.
  - **Shared order:** move and attack-move orders in one order list with the same `cluster` key (an integer; the planner gives each multi-select move its own key). A cluster of one is no cluster; any new order takes a squad out of its cluster. The squads hold the lead's squad ID (`cluster`, state).
  - **Offsets** are the differences of the order points (after footprints). While the lead walks a waypoint leg, a member walking its order point takes the leg to its place by the lead's leg end (lead's leg end plus offset); if it can't stand there or walk there straight, the nearest point toward the lead's leg end that it can (so the members close up to file through a doorway), else it plans its own way. On the lead's last leg each member walks its own route to its own point.
  - **Pace:** the cluster walks at the pace of its slowest walking member. While a member lags (it is farther from its point than the lead is from its own by more than its coherency radius) the rest walk at half that pace, as an anchor waits for its units. A member ahead of the lead never holds it back.
  - **Losses:** the lead is the lowest row still active on a move or attack-move order, so a lead that dies or takes another order hands the plan to the next row.
  - Attack-move members that engage follow their own closing rules (§2.15) until they walk their point again.
- **Budget:** separation uses a uniform 2 m spatial hash rebuilt each tick (wider if a size class needs it), at about one bucket pass per unit. The target is ≤ 0.2 ms per tick at 200 units on desktop, so a 100-tick forecast stays ≤ 20 ms on top of today's.
  - **Measured** (sw-txnj.12, `docs/design/u1/scripts/separation_cost/`; Crossroads, two blocks closing on attack-move, 300 ticks, desktop): 0.16 ms per tick at 208 units (worst tick 0.5 ms), 0.09 ms at 104, 0.03 ms at 32.
  - **Workshop:** `separation_clump` (gate): two rifle squads sent to one point end no closer than 0.6 m.

### Charges
A **charge** is an Attack order while the squad is still closing on its target. This is the meaning Intercept (§2.7) already uses. Melee has no rules of its own in v1: a short-range weapon is a weapon with a short range.

## 2.15 Orders and squad behaviours (U1Q1, U1Q2, U1Q10–U1Q13)
**Status:** U1Q11–U1Q13 settled the intent, and U1Q28 and U1Q29 settled how attack orders close and open fire: per-unit firing positions within coherency, each unit firing as it comes into range. Details not tagged with another owner decision were accepted as written (U1Q37). Measurements: `docs/design/u1/01-battle-orders-and-behaviour.md` §1, until the U1 workshop scenarios for orders and damage output replace them. Owner answers: `docs/design/u1/answers.md`.

### Orders and their trade-offs (U1Q37)
Every order is a promise about movement. Damage output follows from it; no order has a hidden damage penalty.

| Order | Moves | Fires | Trade-off (intended) |
|---|---|---|---|
| **Hold** (idle becomes separate, MF1Q5, §2.16) | Never. Units may turn. | At anything in reach, standing modes. | Best accuracy and first volley; does nothing out of range. |
| **Move** | To the point, ignoring enemies. | On the move at anything in reach, with moving modes only. Weapons without one stay silent. | Fastest arrival; accuracy × Instinct efficacy, and it sinks Instinct. |
| **Attack-move** | Toward the point; its units take firing positions to fight (Closing to fire, below). | Each unit with standing modes once at its firing position. No moving volley on arrival. | Gives up ground for damage. Stops chasing past its leash. |
| **Attack** | Follows the target squad; its units take firing positions against it (Closing to fire). | The target first. Other enemies only while the target is out of reach. | Focus over efficiency. |
| **Run** (a modifier of Move, Attack-move, Attack) | At run speed scaled by Stamina (R4Q5). | As its order; moving modes while running. | Speed for Stamina. Attack-move and Attack still stop to fight. |
| **Fall back / Withdraw** | Away / off the edge. | Never. | Survival. |

- **Reactions keep the modifier:** a Retarget reaction keeps the squad's run flag (U1Q2). Halt is a hold, where running means nothing, and fall back always runs.

### Intent orders (built, sw-l1su.95.1)
Orders that say what a squad should do rather than where. Any battle takes them (the Game API, AI controllers, workshop scripts, the Creature Arena). Each one becomes one of the orders above against the state the turn starts from, when it is checked and again when it is applied at Reveal. The input log keeps the intent. `BattleIntents`.

| Intent | Becomes |
|---|---|
| **Engage** (optional foe) | Attack on the named foe, or on the nearest foe with none. Attack-move on a foe that isn't seen yet, so the squad closes in. Hold with no foe. |
| **Advance** | Attack-move on the nearest foe; the field's centre when there is none. |
| **High ground** | Move to the centre of the nearest cell on the field's highest level. Hold on a flat field, or when the squad already stands there. |
| **Guard** (an ally) | Attack-move to where the ally stands; to its own spot with no ally. |
| **Use** (an ability aimed at a squad or a point; optional squad it is aimed at; optional hostile) | Out of range but able to close in this turn: move to 1.5 m inside the ability's reach, in whole metres (attack-move when hostile). Otherwise, when hostile and aimed at a foe on the field with an ability it can use, engage that foe. Else hold. Hostile defaults to aimed at a foe, or with no squad, an ability that doesn't affect allies only. The use itself rides in the order's abilities. Reach is judged only from what the side knows now (`OrderReach`). sw-4upn.3. |

- **Checking an order (sw-4upn.3):** `BattleSession.check_order` (and `BattleOrders.checked`) tells any planning UI or controller what the battle would make of an order now, without keeping it: the basic order it stands for, or the refusal. An intent that can't resolve holds, and a refused fall-back holds instead. The Creature Arena checks its creatures' orders this way.
- **What an intent may aim at:** only foes the side sees, unless the battle's format sets `handlers_see_field`. The Creature Arena's formats set it, because the handlers watch the whole field.
- **Other fields carry over:** run, abilities and cluster always. Keep carries over only onto an attack or attack-move, and facing only onto a hold, move or attack-move.

### Closing to fire (U1Q11, U1Q29)
The default for Attack-move and Attack. A squad with an engaged enemy and time left in the turn keeps advancing until each of its armed units can use its firepower. This is the marine arc of U1Q11.
- **Firing positions** (U1Q29): each armed unit seeks its own **firing position**: the nearest point it can reach, within the squad's coherency radius (§2.14) of the anchor, from which it has a shot at a unit of the engaged squad. A shot is the per-unit shot gate: range, minimum range, and a line of fire or an indirect mode. The unit walks there and opens fire on arrival (Volley phase, below). A unit that has a shot from where it stands stays.
- **Anchor** (U1Q29): the anchor advances along its route while any armed unit has no firing position inside the coherency radius. It stops once every armed unit has one, or already has a shot.
- **Hysteresis** (U1Q29): once stopped, the anchor moves again only after a unit has lacked a firing position for at least 1 s.
- **No achievable position** (U1Q29): a unit that can't get a shot from anywhere inside coherency (a minimum range it can't clear, say) doesn't hold the anchor. Units with no weapon never do.
- **Losing the shot** (U1Q29): a unit whose shot is gone (its target moved, its line blocked) seeks a new firing position within coherency. It returns to its slot when the squad's order no longer engages.
- **Search** (U1Q29): deterministic and cheap. Candidate points lie on rings around the unit's slot, toward the target, inside coherency and enterable for its movement type; the first with a shot wins, by ring and then angle index. Its cost is measured with the movement work and must fit that budget.
- **Leash** (U1Q29): attack-move never closes more than its **chase leash** (ruleset `chase_leash_m`; default 15 m) past its point: engaged and closing, its anchor heads for the engaged squad, at most the leash from the point. Attack has no leash. Hold never moves units off their slots.
- **Stand-off** (U1Q37): a firing position respects the fire mode's minimum range through the shot gate, plus the behaviour's stand-off margin. Squads that keep enemies at a distance (mortars, marksmen) do it with `keep_distance` (Squad behaviours, below).
- **Fog**: only enemy squads the side sees count (the engaged squad must be seen).
- **Built** (sw-txnj.5): candidates are the unit's own spot, its slot, then rings 2 m apart up to the coherency radius, 7 angles over the forward half circle (0, ±30, ±60, ±90°). A shot from a point is a range and minimum-range test against every living target unit, then one line-of-fire trace to the nearest one (none for an indirect standing mode). A weapon with a minimum range keeps a 5 m stand-off beyond it. Each unit is re-evaluated every 5 ticks (staggered by its slot and its squad's number on its side); a unit holding a position re-checks only that point; at most 2 full searches and 4 repeated looks per tick per battle, dealt out one side at a time (§2.4 Fair sides); a unit too far for any ring to reach lacks a position without a search. A unit's position is dropped as soon as the anchor's move leaves it outside coherency. The squad-wide "stand while firing" stop is gone: each unit stays at its firing position while its weapon cycles. Line of sight (sw-arse) is answered by a jump walk over a per-cell distance-to-blocker field and a fixed 64 KiB answer cache per battle, both derived from the terrain (never saved or hashed); every answer is the same as the cell-by-cell walk's.
- **Measured** (sw-arse, `docs/design/u1/scripts/fp/los_scale.gd`; both sides attack-moving across Crossroads tiled to keep density, 300 ticks, desktop; report `docs/design/u1/firing-positions-los.md`): a battle tick costs 6.5 ms at 40 squads (7.6 before), 14.4 at 80 (19.3) and 31.7 at 160 (53.2, when vision's pair loop was quadratic); firing positions 0.2–0.5 ms of it, line of sight 0.08–0.29 ms. Battles share nothing: k battles cost k times one.
- **Firing on arrival** (U1Q37): a unit reaching its firing position uses its standing mode on the next tick it can fire. It doesn't spend a moving volley on the arrival tick.
- **Shown** (U1Q37): the forecast ghost shows where the squad will stop and where its units will stand, and the hold reasons show who is "moving to fire".

### Volley phase (U1Q28)
- **Staggered by movement:** each unit opens fire on its own the first tick it meets the conditions to fire: an enemy unit in range, a line of fire or an indirect mode, a fire mode allowed at its current motion, and its timers ready. It never waits for squad-mates. So a homogeneous squad advancing in formation opens with a ragged, staggered volley as each unit comes into range, and its units' reload and cooldown cycles stay out of phase afterwards.
- **No slot stagger:** hit accumulators are not offset by slot. Stagger comes from movement only. Squads that start the battle already in range (both holding) may still volley together; that is accepted, and revisited only if a playtest shows it reads badly.
- **Fire distribution is measured with it:** fire-distribution numbers (§2.6, §2.8 Prowess) are measured with movement-driven stagger, and coordination must still show an effect there.

### Squad behaviours (U1Q12, U1Q29; vocabulary built, sw-txnj.9)
An order runs a **behaviour**: an ordered list of **components** from a closed, engine-provided vocabulary, each with data parameters. Mods compose components; they never add code (Data Model §3.7). Each squad template names a behaviour per order, falling back to the default (today's closing to fire, the values in brackets below).

| Component | Phase | Parameters [default] | What it does |
|---|---|---|---|
| `firing_position` | unit | `coherency_m` or `extra_m` [the formation's radius], `stand_off_m` [5], `cadence_s` [0.5], `hysteresis_s` [1] | Each armed unit seeks a firing position within coherency of the anchor, at least `stand_off_m` beyond a minimum range, re-evaluated every `cadence_s`; the anchor moves while a unit lacks one, and once stopped only after `hysteresis_s` (Closing to fire, above). `coherency_m` replaces the formation's radius, `extra_m` adds to it. |
| `keep_distance` | move | `min_m`, `max_m` [none] | Stands off, or backs away, to keep the engaged squad in a band (mortars, snipers). |
| `leash` | move | `chase_m` [Attack-move: the ruleset's `chase_leash_m`; other orders none] | Limits how far past the order point the squad pursues. |
| `fire_on_move` | fire | `allow` [true] | Whether moving modes may fire under this order. |
| `stand_while` | move | `firing` [true], `reloading` [false] | Units with a shot stand while they fire; the squad also stands while a unit reloads. |
| `separate` | unit | `radius_m` [the size-class radius] | Separation (§2.14). |

- **Built** (sw-txnj.9): the vocabulary, validation and compile to per-template, per-order arrays. The core humanity squads name `line_attack_move` and `line_attack`, which spell out the defaults.
- **Read by movement and fire** (sw-txnj.10; the defaults change no outcome, harness hashes equal): a squad uses the behaviour of its *current* order. `firing_position` sets the coherency radius the squad keeps under that order (anchor wait, unit return, the engagement broadphase too), the stand-off, the re-evaluation cadence and the hysteresis. `leash` applies to Attack-move, the only order with a point to leash to. `keep_distance` measures anchor to engaged squad centroid: closer than `min_m`, the anchor backs straight away to `min_m`; farther than `max_m`, it closes and does not stand for firing positions; outside the band the squad takes no firing positions (it walks in formation, firing on the move) and takes them again inside it. `fire_on_move(false)` gives a unit no fire mode while it moves (the hold reason is "moving to fire"). `stand_while(firing = false)` takes no firing positions at all: the squad keeps walking and fires on the move; `stand_while(reloading)` holds the anchor while any armed unit reloads (not while backing off). `separate` sets the squad's separation radius under that order (fixed metres; unset or -1 keeps the size class), read by separation (§2.14) and the crowded-arrival rule (sw-txnj.17).
- **Superseded** (U1Q29): `advance(quorum_pct)` and `step_out` are gone; the anchor's hysteresis is a `firing_position` parameter.

Archetype defaults (built, sw-txnj.11):

Archetype behaviours, as built in `humanity.json` (sw-txnj.11; the line keeps `line_attack_move` / `line_attack`):

| Archetype | Attack-move / Attack (built) |
|---|---|
| Infantry (line) | the defaults: `firing_position(stand_off_m 5)`, `fire_on_move(true)`, `stand_while(firing)`; attack-move leash is the ruleset's 15 m |
| Indirect (mortar) | `firing_position(stand_off_m 5)`, `keep_distance(min_m 25)` (min range 20 m + 5), `fire_on_move(false)`, `stand_while(firing, reloading)` |
| Short-range / melee (assault) | the line's components with `firing_position(extra_m 3)`: a 3 m wider coherency radius; leash and stand-off unchanged |
| Marksman | the line's components with `keep_distance(max_m 65)` (range 70 m − 5) |

- **Roles** (U1Q29): the archetypes keep their roles. Mortars keep their distance and stand while reloading, marksmen prefer their maximum range, and assault squads have a larger coherency radius. Workshop gates pin each archetype's DPS (`archetype_mortar`, `archetype_marksman`, `archetype_rifle_line`, `table_b_assault`). The numbers are not yet playtested.

- **Order of evaluation:** components run in vocabulary order in their phase, squads in row order, units in row order. Arithmetic is integer and fixed-point.
- **Forecasts:** they run the same behaviours, so the ghosts show them.
- **Target choice:** which enemy unit each shooter picks is not a behaviour component; it is §2.6 Fire distribution.

## 2.16 Movement, aim and firing lanes (Round MF1)
**Status:** specified 2026-12-30. Built so far: the tick rate, simulated flight for every shot, and one squad's movement (Footprints, A squad in motion, Narrow gaps, Idle, Hold and Stop; sw-ln92.3), which plays only where the ruleset says `movement.model: "momentum"`, and many squads together (Bodies meeting, opposite flows, pace; sw-ln92.4), which also needs `bodies.blocking: true`; and the three aims, aiming and trigger control (sw-ln92.6), with `fire.aim_model: "persistent"`. No package does yet: it becomes the default at the end of the round. Until a part is built, the section it replaces stays in play and points here. Numbers are starting values held in data, to be tuned in the workshop (Harness §5.7). Build order: `docs/design/mf1/02-prompts.md`.

**Direction:** battles move toward an autobattler. The player sets intent; squads move, aim and make room for each other by themselves. Player settings for this come after the behaviour feels right (MF1Q9).

### Ticks (MF1Q4)
- **20 ticks per second** (built, sw-ln92.1; the ruleset's `ticks_per_second`, a multiple of 10). A battle turn is 10 seconds, so 200 ticks; the arena's 3 seconds are 60. The frozen test fixture stays at 10, which keeps the code honest about both rates.
- **Timings are data in seconds,** compiled to ticks (`Timing`, built). Changing the tick rate does not change how fast a weapon reloads. A duration that is not a whole number of ticks is a content error, never rounded.
- **Beats** (built): budgets and cadences in code (firing position checks, route replans, forecast samples) count tenths of a second, so they keep their pace at any rate.
- **Not everything runs every tick.** Motion, projectiles and trigger timers do. Lane checks, routes, slot choices and coordination run on staggered cadences, dealt fairly between sides (§2.4). Measurements decide which.

### Footprints and bodies (MF1Q2, MF1Q8)
- **Footprint:** the ground a unit occupies. A trooper's is a 1 × 1 m square (MF1Q14). Units never overlap, friends included (MF1Q12).
- **Projectiles** have a size of their own, any size, and sweep a path as they fly. A rifle round is 0.1 m wide (MF1Q10).
- **One shape, separable uses:** movement and hits both read the footprint by default; data may set a separate hit shape. Drawn size (`body_m`) decides neither.
  - *Built (sw-ln92.3):* `footprint` on a unit, or by size class in the ruleset (`movement.footprint_m`). The square keeps to the map's axes and does not turn with the unit. A turning square and a circle can be chosen in data; they are compared in `docs/design/mf1/04-one-squad.md`.
- **Body plan:** a unit is one or more parts, each with a shape. Most units have one part. A snake is a chain of tightly linked parts, a swarm many loose ones, a gas cloud a part that doesn't block. A unit has one set of hit points however many parts it has, and one shot hits it at most once unless the weapon says otherwise.
  - *Built (sw-ln92.5), with the momentum model:* `footprint` with several parts. In a **chain** each part stands a fixed distance behind the one before, over the very ground the first part walked, so a snake gets through a gap only if its widest part does. **Loose** parts each walk to a place of their own round the first, which slows for the one farthest behind. A body that isn't **solid** blocks nobody and is blocked by nobody, but walls still stop it. Orders, aim and hit points belong to the first part; a shot that hits any part hits the unit, once. No weapon says otherwise yet.
- **Ways of moving** are data in one system: costs per terrain and height, acceleration, turning, weight band, and which obstacles the unit steps over, climbs, flies over or flows through. Creatures and soldiers use the same system.
  - *Built (sw-ln92.5):* numbers on the movement profile, never a kind of creature. An obstacle states its height and the size of its openings; a profile states what it gets over or through and at what cost (`crosses`), how high it always flies (`cruise_m`), whether it may stay aloft after a take-off (`can_fly`), its loss of speed uphill, whether falls hurt it, and its weight band. A unit that cruises is in the low air band for shots and bodies. Details: `docs/design/mf1/07-bodies.md`.

### A squad in motion (brief, MF1R16, MF1R17)
- **Momentum:** units have velocity that carries over, limited by acceleration and turn rate.
- **Springy coherency:** a unit is pulled toward its slot harder the farther it is from it. The front slows in proportion to how far the rear trails, until the slowest or most held-back units set the pace. Nobody is ever sped up beyond their own speed, and fast units don't circle while waiting. This replaces the half-speed step in §2.14 Coherency.
- **Local steering:** near obstacles and crowds, units steer by a small local field or search. Beyond that distance the baked routes decide (§2.14 Navigation data).
- **Slots may be traded** inside a squad when that clears firing lanes. Trading stops within 2 m of arrival, so units don't dance. This amends §2.14 "slots never swap".
  *Built (sw-ln92.8):* only units of different kinds or weapons trade, one pair a second at most, and never from a firing position.
- *Built (sw-ln92.3):* everything above except trading slots for firing lanes; units of one kind trade places when that shortens both their ways. The formation is laid along the way the front came, so a squad narrows before a gap, files through it and widens behind it. In a crowd, whoever has the least way left goes first and the others make room.
- **Spacing** (starting value): open formations keep at least 1 m of clear ground between soldiers, 2 m from centre to centre (`movement.clear_ground_m`, MF1Q14). A squad whose own spacing is wider keeps it. A formation that names no coherency radius gets one that reaches 6 m past its farthest place.

### Narrow gaps (MF1Q6, MF1R14, MF1R15)
1. When a route is planned, a cheap check compares its narrowest clearance with the squad: how many files fit, how long the column gets, and whether that stays inside coherency.
2. If the squad doesn't fit, it plans a way around, using what its side knows. The longest acceptable detour is a tunable number, unlimited to start. With no known way, it goes looking through unknown ground (Fog of war, below).
3. If what it knows rules out every way, it moves as close as it can and is **blocked**: an icon on the squad and an event alert say so. Planning shows it before the turn runs.
4. It never strings out silently. Casualties, or a change in what its side knows, reopen the check.
- *Built (sw-ln92.3):* all four, with everything known (fog of war comes later). Widths a trooper squad needs with the starting values: 1 to 5 units 1 m, 10 units 2 m, 20 units 4 m, 50 units 5 m (deep formations; a line, whose coherency radius is longer, gets through 2 m at any size). The map is made of 1 m cells, so no opening refuses a single 1 m body.
- **Opposite flows in one gap:** the squad nearer the exit goes first; the other queues outside.
  - *Built (sw-ln92.4):* a gap is a stretch too narrow for the two squads side by side. The one with less way left to its own exit goes first; the other stands 3 m before its entry (`movement.gap_wait_m`) until all of the first are out, or, going the same way, until all of them are in. A squad caught inside that has to let another through backs out. In the open friends walk through each other, but where three or more squads cross, only as many go in at once as leave it at 20 units (`movement.cross_units`).

### Fog of war (MF1Q11)
- **Three states** for each part of a battlefield, per player, named as on the overworld (§2.9):

| State | The player sees |
|---|---|
| **Unknown** | Black. Nothing, terrain included |
| **Explored** | Terrain and structures as last seen, dimmed. No units |
| **In sight** | Everything Sight reveals now (§2.7) |

- **Changes stay hidden:** terrain or structures that change in explored ground keep their old look until they are in sight again.
- **Start:** a player begins with what its deployed squads see. Objectives are marked from the start, on black ground.
- **Routes use what the side knows:** explored ground as last seen, unknown ground as open at a tunable cost. So a squad with no known route walks toward the most promising unknown ground, reveals it, and plans again. It is blocked only when what it knows rules out every way.
- **Movement and shots use the truth.** A squad that meets a wall it didn't know about stops and plans again.
- **Nothing leaks:** a client receives only its player's view, terrain included. Forecasts, route previews, refused orders, blocked alerts and AI controllers all work from that same view.
- **What each side knows is battle state:** saved and hashed, because routes depend on it.
- **Formats may switch it off.** The Creature Arena's handlers watch the whole field.
- **How ground comes into view is the sim's to say** (owner, 2027-01-02). What a side knows changes at once. For showing it, the sim records each change: which square, from and to what, and over which ticks. A squad on its way sees farther a square at a time, so each change lasts as long as its walk from the last square did, and the edge moves evenly with it (up to `fog.reveal_most_s`, 4 s). Otherwise a change takes `fog.reveal_s`, 1 s. Every view draws that at the battle's own time, so pausing, seeking or speeding up shows the same fog at the same moment.
- *Built (sw-ln92.12):* all of it, behind the ruleset's `fog.enabled` (off in `standard`), which a battle format's `fog` outranks. What a side has seen is kept in 4 m squares; unknown ground costs 3 times open ground; a squad plans again at most every 2 s when something new changes its way, and at once when its way is cut. Try it: main menu, Skirmish, the map "Seeded skirmish: fog of war (trial)". Measurements: `docs/design/mf1/06-fog-of-war.md`.

### Bodies meeting (MF1Q7, MF1Q12)
- **Friends slip past** by giving way (MF1Q12): each steers to a consistent side early enough to slide by, and standing friends step aside. Their footprints never overlap. Where there is no room to pass, one waits (MF1R12, MF1R14). This replaces separation's soft push, which lets units overlap for a moment.
- **Enemies block.** What happens depends on momentum and **weight bands**, looked up in a table:

| Moving unit meets an enemy that is | Result |
|---|---|
| Similar weight, idle or holding | Solid: go around |
| Similar weight, moving | They butt heads, then slide past unless their headings are exactly opposed |
| Lighter | Shoved aside; the mover slows (a tank pushes a rifleman at 0.6 of its speed) |
| Heavier | Solid, and the mover may be shoved |

- **Pushing has a route cost,** so a heavy squad can weigh pushing through four riflemen against walking around them.
- **Only seen enemies count in a route.** Unseen ones are met by surprise.
- **Cut off:** a unit separated by enemies fights where it stands and rejoins when a route opens (MF1R18).
- *Built (sw-ln92.4):* all but the fighting of a unit cut off. The table is data (`bodies.meeting`), by weight band: the unit's size class unless it names a `weight_band`.
  - **Steering:** a unit looks 4 m ahead (`movement.look_m`) for others it would run into and passes each on the side it is on already, dead ahead on the right, so both of a pair choose sides that part them. An enemy squad that stands is passed on one side as a whole.
  - **Shoving:** the lighter unit is moved on and aside, up to four in a row, and walks back to its place afterwards. The heavier one keeps 100 % less `bodies.push_resist_pct` of its pace while they touch: 100, 60, 40 or 10 % against small, medium, large or huge. The arena's melee push reads the same table.
  - **Exactly opposed** means within 3 degrees. Two such equals stay locked until an order or a death parts them.
  - **Routes:** twice a second a squad looks 16 m along its way for seen enemies that stand there. Solid ones close the ground; ones it can shove make it dearer, by the pace lost and half as much again (`bodies.push_cost_pct`). The enemy it was sent against is not walked round. No way round in reach: it stops at them.

### Idle, Hold and Stop (MF1Q5)
- **Idle:** a squad with no order, or whose orders are finished. It notices enemies coming toward it and prepares to fire. How early depends on Instinct and Prowess, within its vision and weapon range. It may shuffle to form a firing line, inside coherency, with its centroid within 3 m of where it went idle.
- **Hold:** never moves. Units may turn, change target or change fire mode.
- **Stop:** a new order that makes a squad idle where it stands. It can be given directly or queued.
- **Chained orders:** a squad takes a queue of orders and works through it.
  - *Built (sw-ln92.3):* an order carries what follows it (`then`), or joins the end of the chain (`queue`). The chain stays across the end of a turn, and any new order replaces it. The next order starts when the front arrives, so waypoints flow; a Stop in a chain first lets the squad close up. Nothing can follow Hold or Withdraw. A blocked squad keeps its chain and waits. An order that can no longer be given when its turn comes is skipped. The forecast plays the chain as far as the turn reaches. The game has no buttons for Stop and chains yet.
- **Pace** (MF1R21): squads ordered together move at the same speed, set by the slowest (default), or at their own speeds.
  - *Built (sw-ln92.4):* `"pace": "own"` on the orders of a cluster. The game has no button for it yet.

### The three aims (MF1R10)
- **Omniscient aim:** the directions in which this shot would hit, given where the target is, its movement and the projectile's speed. Friends in the way take directions out. If none is left, the shot can't succeed.
- **Speculative aim:** where the unit believes the target is and will be, and so where it wants its shots (MF1Q15). It comes from the squad's Instinct and Prowess and the target's distance and movement, and from nothing else: while those don't change, it doesn't move.
- **Effective aim:** where the shot really goes, after recoil, movement, fatigue and corrections.

Judgement uses speculative aim. Hits use effective aim. Friendly fire comes from the gap between them, never from a separate roll.

### Simple aim (owner, 2027-01-02)
Shooting is built up again from a few simple parts. This replaces Aiming below if the owner accepts it; until then the two are values of one switch (`fire.aim_model`: `offsets` or `persistent`).
- **True aim:** the line on which the shot meets the target if the target keeps moving as it does. Unless the target changes its movement, a shot along it hits.
- **Speculative offset:** how far from true the attacker takes its target to be. One function returns it. For now it is a value of the unit, which may be zero; later it comes from Instinct, Prowess and what the unit has seen of that enemy, and shrinks as it watches. Evasion, cover and ambush will work through it.
- **Offset patterns:** lists of offsets read by the clock, one for the weapon's recoil and one for the unit's own movement. The movement pattern applies only while the unit moves (owner, 2027-01-02).
- **Effective aim** is true aim plus those offsets: the path the shot takes.
- **Recoil's pattern and recoil's Stamina cost are separate systems.**
- Each offset can be scaled, to zero too: for every unit in the ruleset (`fire.offsets`, for testing), and for one unit by effects (`unit.aim_speculative_pct`, `unit.aim_recoil_pct`, `unit.aim_movement_pct`).
- *Built (sw-ln92.25):* all of it. Measurements: `docs/design/mf1/11-simple-aim.md`.

### Aiming (MF1Q1, MF1R1, MF1R7)
- **Aim persists** between shots. Recoil, the unit's own movement and the target changing course push it away from true; corrections bring it back.
- **Corrections have two separate qualities:** how often one heads toward true, and how close to true it lands. Both are deterministic, by accumulator (R2Q6). Together they should give a machine gunner who never settles in full auto, a snap-shooter who hits true on a rhythm, and a brute who rarely does but keeps a tight spread.
- **Pools:** Instinct drives noticing, tracking and how often corrections come. Prowess drives how good they are, and judgement. Stamina drives recoil fatigue. This split is a starting point.
- **Unit and weapon stats** scale those effects, so individuals in a squad can differ: recoil control, bracing, a component that cuts Stamina drain.
- **Weapon support is composable:** firing arc, mounted, braced and stabilised are separate properties. A tripod may cut Stamina drain and leave an arc that is slow to swing.
- **New target:** aim resets and is acquired again (default). Swinging a firing arc counts as repositioning.
- **Caps** on every growth and correction term keep extremes sensible. A carbine fired slowly by a good shot is hardly affected.
- *Built (sw-ln92.6):* all of it, as numbers in the ruleset's `fire.aim` and in `handling` on weapons and units. The two qualities make all three characters; no third was needed. Over a long flight a unit leads by the target's usual course of the last 2 s instead of its latest step, so zigzags don't fool good shooters more than bad ones. Pools count in points against an ordinary squad's (52 of 100), not by their share of the squad's own Neutral, so an elite at 80 of 160 aims better than a line squad at its Neutral (MF1Q16). Measurements: `docs/design/mf1/08-aim.md`.

### Trigger control (MF1R2, MF1R4)
- A unit fires while its speculative aim is good enough, holds the trigger until it isn't, then lets the weapon settle.
- A burst is one attack and always finishes.
- In full auto, the unit eases off when it recognises a kill, then acquires the next target. Recognition time comes from Instinct and Prowess.
- A charge-up weapon commits when it starts. Friends who see it charging avoid crossing.
- *Built (sw-ln92.6):* all except friends avoiding a charging weapon. A unit that can't settle fires anyway after a while (`patience_s`), and the fire mode is chosen by the same values. Hold reasons: settling, swinging, charging, and not having seen that the target is down.

### Friendly fire (MF1Q3, MF1R3, MF1R5, MF1R6)
- **Projectiles hit whatever they meet:** friend, target or another enemy, before the target or beyond it. There is no exemption for squad-mates. Lobbed shots pass over bodies and hurt everyone around the landing point.
- **Same damage:** a friendly hit goes through the normal damage order (§2.6), tagged `friendly_fire`.
- **What follows is a table,** not scattered checks. For friendly fire now: Hit Points, death and Stamina lost to wounds apply; score, Morale, Prowess and Legend don't.
- *Built (sw-ln92.7), behind `fire.friendly_fire`:* rounds are as wide as `round_m` (0.1 m). The table is `Health.AFTER`. No "hit", "kill", "damaged" or "casualty" effect of either side hears of a friendly hit, so none can be fed by shooting friends, but a wound still ends what being hurt ends (sleep, a held ability). A friendly hit doesn't count toward a crit. Abilities that fly as projectiles follow the same rule.

### Lane discipline (MF1R4, MF1R8, MF1R9, MF1R11)
- **Fire mask:** each unit carries one flag per reason not to fire. The per-tick check reads flags; geometry runs only when one may have changed. The player sees the same reasons.
- **A friend in the lane** normally holds fire. A unit with poor Instinct and Prowess may judge the lane safe when it isn't. Friends fighting an enemy hand to hand count as in the way.
- **Blocked shot:** the unit takes time to notice and to act (about 1 second for infantry). It may then pick another target, change fire mode, step aside or fire through. Weapon, state, Instinct and Prowess decide. On Hold it doesn't step aside.
- **Unseen friends** can be hit like any other. A poor squad doesn't know they are there. Squads with high Instinct and Prowess remember or sense them: they keep a last known position and heading, trusted less with time.
- *Built (sw-ln92.7), behind `fire.lane_discipline`:* the unit tests the line to where it believes its target is, leaving room for its weapon's own error. Prowess decides how much room, Instinct how far ahead in time it looks for friends walking in, both how fast it acts. The longer it holds, the less room it asks for, and in the end it fires through. Behind a friend who charges a weapon it only waits. Hitting a friend it couldn't see tells it where that friend is. Measurements: `docs/design/mf1/09-friendly-fire.md`.

### Firing lanes and coordination (brief, MF1R12, MF1R13, MF1R19, MF1R20)
- **Inside a squad:** units arrange to block each other as little as possible, on the way and on arrival, within coherency, terrain and the facing they will end in. Squads that gain nothing skip it: no enemy in any firing arc, or weapons that can't fire on the move.
- *Built (sw-ln92.8), behind `fire.squad_lanes`:* once a second a squad with a foe in or near reach weighs staggering its rows or drawing up in one to three ranks: clear lanes against walking, within the room and the coherency. It draws up anew only once it fights. A lane is worth more to the unit that keeps up more damage, and half as much on the way. A unit at its firing position behind a mate looks for a better spot near by. Squads told to hold, lone units and lobbed weapons are left alone. Numbers: `fire.arrange`.
- **Coordination range:** friendly squads of one player whose coherency areas overlap act as one squad for lanes. They separate again at 1.25 times that distance. Groups chain without a size cap.
- **Moving together** means roughly the same direction (within 45°) or a similar destination. The pull toward lanes fades to nothing by 90°. Squads crossing or going separate ways put movement first.
- **Yielding:** squads that aren't shooting make room for those that are. Priority: retreating, charging a weapon, firing, moving, idle. Waits end after 2 seconds, and movement wins.
- **Weapon awareness:** full auto may drop to single shots to fire through gaps; units pause before crossing a charging weapon.
- **Idle squads** make small moves so that all of them can fire.
- **Out of coordination range** there are no shared lanes. Only the shooter's skill protects friends.
