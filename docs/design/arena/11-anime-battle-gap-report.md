# 11 Where the arena still falls short of complex anime creature battles

Status: **research and design note** (sw-l1su.74, 2026-12-09). No game code or data changed. It compares the tactical beats of twelve widely praised battles from the source anime with the Creature Arena as it stands after sw-l1su.65 to .73, names what the arena cannot yet express, and proposes mechanics for it.

**Legal line** (`BRIEF.md`): sections 1 to 3 name episodes, characters and creatures **for analysis only**, as `research/competitive-teams.md` does. Sections 4 to 6 contain no franchise names, creatures or move names: they describe mechanics and roles in our own terms.

## 11.1 Method and sources

1. **Picking the episodes.** Fan and critic rankings of the best battles (ComicBook, WatchMojo, Cultured Vultures, Sportskeeda) were read for the battles they single out for *tactics* rather than spectacle, and that list was widened to one or two battles per series so the eras' different battle styles are covered: early gym battles that turn on the field, the long league full battles, a double battle, the silent-command battle, the defensive-technique rematch, and the late-series weather and once-per-battle power battles. Twelve battles were kept.
2. **Summaries.** For each battle, the episode guide on Serebii or the official episode page on pokemon.com was read in full where it loaded; Bulbapedia and the fandom wiki refused direct fetches (403 and 402), so their content was reached only through search-result digests and is used as corroboration. Where sources disagree on a detail, the report says so or leaves the detail out. Every description below is a paraphrase.
3. **Our side.** `00-overview.md` (sw-l1su.65 to .73), `06`, `07`, `08`, `09`, `10` and `03` §2.8 and §3.7, checked against the code where it mattered: `src/api/arena/arena_match.gd` (`forecast`, `_entries`, `_handler_commands`), `src/sim/battle/projectile_system.gd`, `src/sim/arena/arena_terrain.gd`, `src/sim/arena/arena_strike.gd`, `src/sim/battle/pools_system.gd`, `data/packages/arena/defs/archetypes.json` and `formats.json`.
4. **The comparison.** Each beat was reduced to the mechanic it needs, then marked **yes** (the arena expresses it today; the mechanic is named), **partly** (what is missing is said) or **no**. Shortfalls were clustered into themes and ranked by how many of the twelve battles rely on them and how central they are to a battle *feeling clever*: a choice that beats a stronger foe by reading, timing or using the field.

**Sources** (episode numbering differs between sites: Bulbapedia codes are used here, Serebii's numbers are in brackets):

- Rankings: [ComicBook, best battles ranked](https://comicbook.com/anime/news/best-pokemon-battles-in-the-anime-ranked); [ComicBook, championship battles](https://comicbook.com/anime/news/10-best-pokemon-championship-battles); [WatchMojo, league battles](https://www.watchmojo.com/articles/top-10-pokemon-league-battles); [Cultured Vultures](https://culturedvultures.com/best-battles-pokemon-anime/); [Sportskeeda top 10](https://sportskeeda.com/pokemon/top-10-pokemon-anime-battles-time).
- EP005: [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/EP005); [ComicBook recap](https://comicbook.com/anime/news/pokerecap-showdown-in-pewter-city).
- EP238: [Serebii 240](https://serebii.net/anime/epiguide/johto/240.shtml) (read in full); [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/EP238).
- EP270: [Serebii 272](https://serebii.net/anime/epiguide/johto/272.shtml) (read in full); [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/Can%27t_Beat_the_Heat!).
- AG070: [Serebii 346](https://serebii.net/anime/epiguide/houen/346.shtml) (read in full); [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/AG070).
- AG100: [Serebii 376](https://serebii.net/anime/epiguide/houen/376.shtml) (read in full); [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/AG100).
- AG169 and AG170: [Bulbapedia AG170](https://bulbapedia.bulbagarden.net/wiki/AG170); [Serebii 447](https://www.serebii.net/anime/epiguide/kanto/447.shtml).
- DP102: [pokemon.com](https://www.pokemon.com/us/animation/seasons/11/episode-50-shield-with-a-twist); [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/Shield_with_a_Twist!).
- DP186 to DP188: [Bulbapedia DP186](https://m.bulbapedia.bulbagarden.net/wiki/DP186); [Bulbapedia DP188](https://bulbapedia.bulbagarden.net/wiki/DP188); [pokemon.com](https://www.pokemon.com/us/animation/seasons/13/episode-31-battling-a-thaw-in-relations); [TV Tropes recap](https://tvtropes.org/pmwiki/pmwiki.php/Recap/PokemonS13E31BattlingAThawInRelations).
- XY025: [Serebii 828](https://serebii.net/anime/epiguide/xy/828.shtml); [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/XY025); [pokemon.com](https://www.pokemon.com/uk/animation/seasons/17/episode-24-climbing-the-walls).
- XY130 and XY131: [Serebii 934](https://www.serebii.net/anime/epiguide/xy/934.shtml); [Bulbapedia XY131](https://bulbapedia.bulbagarden.net/wiki/XY131); [pokemon.com](https://www.pokemon.com/us/animation/seasons/19/episode-38-down-to-the-fiery-finish).
- JN109: [pokemon.com](https://www.pokemon.com/us/animation/seasons/25/episode-19-aim-for-the-eight) (read in full); [Serebii 1198](https://serebii.net/anime/epiguide/pokemon/1198.shtml); [Bulbapedia](https://m.bulbapedia.bulbagarden.net/wiki/JN109).
- JN132: [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/JN132); [pokemon.com](https://www.pokemon.com/uk/animation/seasons/25/episode-38-partners-in-time); [TV Tropes recap](https://tvtropes.org/pmwiki/pmwiki.php/Recap/PokemonS25E38PartnersInTime).

**Limits.** Summaries are second-hand; nobody watched the episodes for this note. A few beats rest on one source and are marked *(one source)*. The list leans to the main character's battles because that is where summaries are most detailed.

## 11.2 The twelve battles

Beat IDs (P1, N3, ...) are used in the coverage matrix.

| # | Episode | The battle, in brief | Tactical beats |
|---|---|---|---|
| 1 | **EP005** "Showdown in Pewter City" (Indigo League, 1997) | Ash's Pikachu against Brock's huge rock serpent Onix, twice. The first time Onix pins Pikachu and Ash gives up to save it. In the rematch a stray electric attack starts a fire, the gym's sprinklers come on, the soaked Onix becomes vulnerable to electricity and collapses. | **P1** a grapple that pins a creature until the handler yields. **P2** the handler forfeits to protect a creature. **P3** an attack sets off a change in the room (fire, then sprinklers). **P4** the soaked foe is newly weak to the attacker's element. **P5** the handler hesitates to land the finishing blow; the foe's handler calls off the fight. |
| 2 | **EP238** "Nice Pryce, Baby!" (Johto; Serebii 240) | Ash against Pryce on an ice field with a pool and ice mounds. Cyndaquil chases Dewgong into the water to beat it, then loses to Piloswine's wind. Pikachu slips on the ice at first, then runs between the mounds so Piloswine's aimed wind keeps missing and only ices the mounds; when Pryce switches to a wide blast, Pikachu slides under it, clings on and shocks at point-blank range. Pryce concedes. | **N1** a foe hides underwater. **N2** a frozen creature thaws itself with its own heat. **N3** following the foe into the water to hit it. **N4** a wind attack cancels a flame stream and blows the creature into a rock mound. **N5** speed on ice backfires (slipping). **N6** using obstacles to bait repeated misses, which reshape the field. **N7** the foe changes from a focused to a wide attack; the creature ducks under it and grabs. **N8** the handler concedes to spare his creature. |
| 3 | **EP270** "Can't Beat the Heat!" (Johto, Silver Conference final round; Serebii 272) | The end of a six-on-six full battle on a rock field between Ash and Gary. Rotations: Muk is withdrawn to rest and comes back; Snorlax smashes through a fire trap; Scizor outpaces slow beams. Last round: Charizard, at a type disadvantage, stays airborne out of the water jets, scorches the rocks around Blastoise until they melt and box it in; Gary's water cools the field and fills it with steam; when it clears Blastoise hides in its shell, and Charizard throws it. | **G1** hiding behind a rock that the foe's attack breaks. **G2** a creature smothers the foe, then is withdrawn to rest and returns later. **G3** one spinning move used both to escape a hold and to dodge. **G4** a beam powers through a ring-of-fire trap. **G5** a creature bounces over a beam using its tail. **G6** a fast creature dodges slow beams. **G7** fire forces a flier higher, and the attacker follows it up. **G8** a throw fails on a foe too heavy to lift. **G9** a ground-shaking move does not reach a flier. **G10** heating the ground until it becomes impassable around the foe. **G11** the foe's water on the hot ground makes a steam cloud that hides the field. **G12** withdrawing into a shell to dodge, then being thrown. |
| 4 | **AG070** "Balance of Power!" (Advanced Generation; Serebii 346) | Ash against Norman's three slow-but-strong creatures. Ash notices Slakoth's lazy sway and times his attacks to it; a frozen Pikachu is recalled and Torkoal's fire beats the ice; Pikachu lets Vigoroth's slash land so its skin paralyses Vigoroth; Grovyle survives a huge blow, its low-HP power surges, and the last two blows land together. | **B1** reading the foe's rhythm and attacking in its idle beats. **B2** recalling a disabled creature and answering with a counter. **B3** a big wind-up attack is dodged and the user is punished at once. **B4** taking a contact hit on purpose to trigger a passive punishment. **B5** using a quick move to change the tempo. **B6** the foe endures a hit to land a big counter-blow. **B7** a low-HP power-up turns the round. **B8** simultaneous final blows; the more hurt creature falls first. |
| 5 | **AG100** "Solid as a Solrock" (AG; Serebii 376) | Ash's Pikachu and Swellow against the twins Tate and Liza's Solrock and Lunatone, a double battle in a room of hanging planets. The twins' paired beams collide and cancel and they argue; Ash attacks in the gap. Later a light wall bounces Pikachu's bolt back, so Ash has Pikachu ride Swellow, draws power from a storm cloud and charges both foes at once. | **D1** hanging obstacles that knock creatures around. **D2** allies' attacks interfere with each other. **D3** one creature pulls its partner out of a double attack. **D4** a barrier reflects a shot back at its shooter. **D5** one creature rides another and fights from its back. **D6** drawing power from the weather (a storm cloud). **D7** a joint charge that strikes both foes. |
| 6 | **AG169 and AG170** "Talking a Good Game!" / "Second Time's the Charm!" (Battle Frontier; Serebii 446, 447) | Ash against Anabel, who commands her creatures by telepathy. Ash loses the first match, then trains a plan against her team. In the rematch Espeon is told to watch Pikachu closely and then strike; the fight turns when Pikachu's attack knocks out the lights and the startled Espeon is finished off. | **A1** the foe's orders are silent, so its intent cannot be read from the handler. **A2** studying a known opponent and preparing a plan between matches. **A3** a creature told to wait, watch and strike at the opening. **A4** a sudden change in the room (darkness) shakes a creature's nerve. |
| 7 | **DP102** "Shield with a Twist!" (Diamond and Pearl) | Ash's rematch with Fantina. Expecting her sleep move, Ash has prepared the *Counter Shield*: his creature spins on its back while firing, turning its own stream into a spinning shield. Fantina has studied the trick and uses other moves to break through it; Ash's Chimchar keeps attacking from behind a fresh fire shield and wins. | **S1** preparing a counter for a move the foe is known to use. **S2** an attack turned into a defence (spinning stream as a shield). **S3** the foe learned the pattern from last time and adapts. **S4** shield first, then attack from behind it. **S5** a different move breaks the shield, and breaking it costs the foe tempo. |
| 8 | **DP186 to DP188** Ash vs Paul, Lily of the Valley quarter-final ("Familiarity Breeds Strategy!", "A Real Rival Rouser!", "Battling a Thaw in Relations!") | Three episodes of six-on-six. Paul has studied Ash and claims to read every move. Hazards poison Ash's Infernape on entry; Gliscor dives through a barrage of pins; Infernape combines digging with a flaming charge to hit from below; Paul's Electivire copies the spinning shield, uses a protect move and traps Infernape's arm with its tail. Ash has Infernape take a point-blank bolt on purpose to set off its low-HP power, and it wins while nearly collapsing. | **L1** a handler predicting the other's habits. **L2** hazards that hurt creatures switching in. **L3** charging through a barrage. **L4** two moves combined (underground, then a charge from below). **L5** the foe copies a defensive technique. **L6** a protect move and a tail grapple. **L7** deliberately taking a hit to reach a low-HP power-up. **L8** exhaustion: the winner can barely stand; the rival creature wants a proper finish. |
| 9 | **XY025** "Climbing the Walls!" (XY; Serebii 828) | Ash climbs a rock wall to reach Grant's cliff-top gym. Having seen Onix's rock-dropping move before, he trained Froakie to leap up and across the dropped rocks to reach Onix. Against Tyrunt, Pikachu climbs the falling meteor rocks *(one source: an image caption)*. | **W1** a vertical arena. **W2** the foe's placed rocks used as stepping stones. **W3** training for a move seen in scouting. **W4** using the foe's incoming projectiles as footholds. |
| 10 | **XY130 and XY131** Kalos League final, Ash vs Alain ("Down to the Fiery Finish!"; Serebii 933, 934) | A six-on-six final. Pikachu is worn out after beating two of Alain's creatures. The last round is Greninja in its bond form, a power-up that depends on handler and creature acting as one, against a Mega-evolved Charizard: Greninja's clones are burned away by a sweeping flame, both creatures trade huge blows, both stagger, and Greninja falls first. | **K1** attrition: a creature tires over several rounds. **K2** decoy clones against a sweeping attack that clears them. **K3** a long exchange of heavy hits decided by who stays up. **K4** a bond form: the creature's power comes from its tie with its handler. |
| 11 | **JN109** "Aim for the Eight!" (Journeys; Serebii 1198) | Ash against Raihan, a weather specialist, three-on-three. A sandstorm blinds Dragonite and Flygon hits it unseen; Goodra calls rain *(both from Bulbapedia digests)*. Ash's Gengar recovers and uses the once-per-battle giant form; it and Goodra knock each other out. Lucario answers Raihan's giant Duraludon with a new technique and wins. | **R1** weather that blinds, so a creature is hit from cover. **R2** weather changed mid-battle by different creatures. **R3** when to spend a once-per-battle power. **R4** a double knock-out trade. **R5** a new answer to the foe's trump. |
| 12 | **JN132** "Partners in Time!" (Journeys, Masters Eight final) | Ash against Leon. Both handlers time their single giant-form use; Pikachu's giant form beats Cinderace's, leaving each with one creature. The last round is the two handlers' first partners against each other, ended by an exchange of their strongest attacks. | **T1** both handlers holding a trump and timing it. **T2** the partner bond as the deciding factor. **T3** the final exchange of signature strikes. |

## 11.3 Beat-by-beat coverage matrix

Our terms: a **turn** is 30 ticks (3 s); orders are given per creature per turn, judged by `ArenaJudgement`, and re-tasked mid-turn only when a target leaves or a switch-in lands (`ArenaRetask`). Reactions are off in every arena format (`"reaction": false` in `formats.json`).

### Shots and moves that interact

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| Dodge a slow attack by moving | N6, G6, B3 | **partly** | Natural-weapon shots fly (`ProjectileSystem`), so a moving creature makes slow shots and lobs miss for real (07 §7.6). But ability strikes are instant (`ArenaStrike` queues damage at once): wind-up exists, flight does not, so a big ability cannot be dodged. The Dodge maneuver is +45 evasion for 2 s, fired when a foe is within reach + 4 m, not a sidestep from an incoming shot. |
| Two attacks collide and cancel | N4, D2 | **no** | Shots only test creatures' bodies and walls; they never meet each other. |
| A barrier reflects a shot | D4 | **no** | Listed as later in 07 §7.7. |
| An attack turned into a shield; shield first, then attack | S2, S4, L5 | **no** | Nothing in the sim blocks a shot except walls; Shell Up and Brace are resist and evasion buffs. Protect (sw-l1su.27) is an absorb shield, not a volume that stops shots. |
| A different move breaks the shield | S3, S5 | **no** | Follows from the row above. |
| Charge through a barrage or a fire trap | L3, G4 | **partly** | Charge (+100 % speed, +25 % damage) and the band logic let a creature close under fire; there is no "pierce" that destroys or shrugs off the shots it meets, and no zone trap to break out of. |
| Hop over a beam | G5 | **no** | No airborne or jump state. |
| Decoy clones against a sweeping attack | K2 | **no** | Area bursts exist (the counter half), decoys do not. |
| Incoming projectiles used as footholds | W4 | **no** | Cinematic; see 11.4 theme 1 for the part worth building (shots as objects other creatures react to). |
| Body-block a shot aimed at an ally | D3 | **partly** | A direct shot hits the first *foe's* body on its path, so a creature that stands in the line does take the hit. No order or AI rule does it on purpose; Interpose is only a resist buff. |

### Reading, baiting and hidden intent

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| Foe's intent cannot be read | A1 | **no, the opposite** | `ArenaMatch.forecast` runs the coming turn with the AI's real orders (`_entries` appends `_handler_commands(AI)`), and the intent ghosts draw every path, shot and ability of both sides. The player sees exactly what the opponent will do. The AI does commit without seeing the player's orders, so the turn is simultaneous, but the disclosure removes every guess. |
| Read the foe's rhythm and hit in its gaps | B1 | **partly** | Wind-ups (0.3 to 1.0 s) and cooldowns are real and shown on cards; but the player orders once per 3 s turn, so exploiting a 1 s gap needs a conditional order. |
| Bait a commitment, then punish | B4, N7, A3 | **partly** | Retaliation (Barbed Hide, Charged Hide) punishes whoever hits; there is no "wait until the foe winds up, then act" order, and reactions are off. |
| Predict the foe's habits; adapt to a known pattern | L1, S1, S3 | **partly** | The preview shows elements; the AI keeps no public read of the foe (03 §2.8 is unbuilt, sw-l1su.35) and has no lead choice (sw-l1su.78). |
| Study and prepare between matches | A2, W3, S1 | **no** | No memory across matches, no scouting, no prepared plan. |
| A quick move to change the tempo | B5 | **yes** | Speed fields, inversion (Undertime), slow fields, Dash, Frost Flicker's 0.3 s wind-up. |

### The field: terrain, element reactions, weather

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| Hide behind cover that attacks break | G1 | **partly** | Boulders and barriers have hp and break to rubble, and they stop direct shots (`los`). Only melee `demolish` damages them (`ArenaTerrain.damage_cell` has one caller); shots and bursts that hit a wall leave it whole. |
| An attack sets off a change in the room; soaking makes a foe weak | P3, P4 | **partly** | Drench (a foe takes 30 % more from Volt) is the soaking half, as a debuff. Nothing in the field reacts to an element: element terrain (sw-l1su.24) is open. |
| Heat the ground into a barrier; water on it makes steam that hides the field | G10, G11 | **no** | Placed terrain (`place_terrain`) is chosen by the ability, never produced by an element meeting the ground. Sight-blocking clouds do not exist (Shadow Rampart is an opaque wall). |
| Missed attacks reshape the field | N6 | **no** | Shots never change terrain. |
| Ice that makes speed backfire | N5 | **partly** | Rime (Frost Field) costs movement; nothing slides or overshoots. |
| Thrown into an obstacle | N4, D1 | **partly** | Knock-back is a `fall_back` order plus a Morale hit; Boulder Toss pushes units out of its square. No impulse, no wall-slam damage. |
| Moving hazards in the arena | D1 | **no** | Overlays are placed and expire; none move. |
| The foe's placed rocks used as stepping stones | W2 | **no** | Placed features are impassable and carry no height; elevation (a reach bonus) comes only from the map. |
| Weather that changes the fight | R2, D6 | **partly** | Rain and sun are fields (`08` §8.3) held by the caster over a ring, ending when it is recalled; they change element resist, speed and fire rate. The battle-wide weather record is open (sw-l1su.23). Nothing draws power *from* weather. |
| Weather that blinds | R1 | **partly** | Sight and concealment modifiers exist (tall grass, Murkveil's brand, sight debuffs); no weather lowers sight. |
| A sudden change in the room shakes nerve | A4 | **partly** | Morale hits exist (Dread Howl, Rout Gale); no environmental event causes them. |

### Vertical and hidden space

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| A flier stays out of reach; a ground-shaking move misses it | G7, G9, final round of EP270 | **no** | `creature_glide` is a movement cost profile; every creature is on the ground and every area effect reaches it. |
| Hide underwater or underground; follow the foe in | N1, N3, L4 | **no** | Burrow is open (sw-l1su.28); deep pools are only terrain cost. |
| A vertical arena; climbing | W1 | **partly** | The vale has a three-level plateau and the elevation reach bonus; Take the High Ground is an order. Nothing to climb beyond the map's own heights. |

### Combinations and off-label use

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| Two moves chained into one | L4, G3, S2 | **no** | One ability per order per turn; abilities never modify each other. |
| An ally combination (ride, joint charge, paired beams) | D5, D7, D2 | **partly** | Auras and buffs stack (Slipstream, Hunting Call, weather + setter); allies cannot carry each other, and allied shots never meet. |
| A move used for something it was not made for (fire to trip sprinklers, water to cool the ground, a stream as a shield) | P3, G11, S2 | **no** | An ability does exactly its bundle; there is no interaction table through which effects meet the field or each other. |

### Handler, bond and trumps

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| Forfeit or concede to protect a creature | P2, N8 | **partly** | `forfeit` exists (sw-l1su.9). It means nothing to the creature: there is no relationship to win or lose. |
| Obedience and will (refusal, wanting to finish) | L8, P5 | **partly** | Judgement: obeys, balks, goes wilful or beyond, from Morale, training and boldness against danger; insisting adds nerve (06 §6.4). Training is a fixed grade; nothing grows or remembers. |
| A bond form; power from the handler's tie | K4, T2 | **no** | Legend evolution is fed by the archetype's own deeds (damage, tanking, healing), not by the handler. |
| A once-per-battle trump timed by the handler | R3, R5, T1 | **partly** | Evolutions are one-charge, but they fire by themselves when Legend is Surging; the handler cannot hold or time them. |
| Attrition and exhaustion | K1, L8 | **yes** | SIMPL pools: Stamina limits running and maneuvers, readying sinks Prowess, the Morale governor drains when pools run low (sw-l1su.70); the forecast and SIMPL bars show it. |

### Contact, switching and status

| Beat | Seen in | Arena | Mechanic, or what is missing |
|---|---|---|---|
| Grapples, holds, throws, weight | P1, G2, G3, G8, L6, N7 | **partly** | Clamp is a strike plus a `hold` order and a slow; nothing gates it by size or weight, there is no throw, no escape move, no engagement lock (sw-l1su.20). |
| Point-blank finish | N7, L7 | **yes** | Point-blank bursts (Horn Discharge, Glacial Slam, Furnace Vent) and the bites. |
| Passive punishment on contact | B4 | **partly** | Retaliation damage on the `damaged` hook; no contact distinction and no status (paralysis is sw-l1su.21). |
| Low-HP power-up, triggered on purpose | B7, L7 | **partly** | Last Gasp heals when low; Culling Dash and Avalanche Rush hit harder on a *wounded foe*. No creature grows stronger when it is itself low. |
| Endure, protect | B6, L6 | **partly** | Last Gasp is a heal, not survive-at-1 (08 §8.5); protect is sw-l1su.27. |
| Freeze and self-thaw | B2, N2 | **partly** | Sleep and stun are hold plus a fire-rate penalty; cleanse exists (Lifting Breeze). No freeze status (sw-l1su.22). |
| Recall a disabled creature | B2 | **yes** | One switch a turn, recall lock, landing delay and landing damage (sw-l1su.10, .68, .69). |
| Withdraw to rest, return refreshed | G2 | **no** | A benched creature's pools are frozen: `PoolsSystem.run` skips squads that are not active, and HP does not return. Benching buys nothing but safety. |
| Hazards that hurt switch-ins | L2 | **partly** | Scree Scatter slows landers on the foe's landing ground; traps deal no damage (sw-l1su.29 is open). |
| Poison and burn attrition | L2 | **yes** | Burn and rot every second (`10` §10.3). |
| Double battles | all of AG100 | **yes** | 2v2 and 3v3 formats with fields, pack calls, bodyguard buffs. |

**Tally.** Of 49 rows: 6 yes, 24 partly, 19 no. The yes rows are about attrition, speed, recall and formats: the arena now *plays* like a full battle. The no rows are almost all about one creature's action meeting another's, or meeting the field.

## 11.4 Ranked gap themes and proposals

Ranking: how many of the twelve battles lean on the theme, then how central it is to a battle feeling clever. Theme 2 sits above theme 3 although one fewer battle uses it, because it decides whether the player makes clever choices at all; theme 3 is also already half-planned in open beads. Sizes: **S** about a day, **M** a few days, **L** a week or more. Every proposal keeps the sim deterministic and fixed-point, puts behaviour in data (closed vocabularies in `data/packages/arena/`), and keeps core battles hash-equal (new columns sparse and hashed only when set).

### Theme 1. Shots and moves that interact (8 of 12 battles)

The beats that make the battles memorable are one creature's attack meeting another's: cancelled, reflected, blocked by a spinning stream, shrugged off by a charge, dodged by reading its flight. sw-l1su.65 made natural-weapon shots real objects; abilities still land instantly and nothing meets anything. This is also the owner's planned "complex unit behaviours on projectile interactions", so it ranks first.

- **1a Abilities fly (M; sim, data, UI).** A strike or burst ability may carry a `delivery` block (`speed_mps`, `arc`, `spread_mrad`, as weapon modes do). The strike op then launches a shot record carrying the compiled effect, and `ProjectileSystem` applies it on impact. The wind-up plus flight time is what a foe can read and dodge. Instant delivery (speed 0) stays the default, so existing abilities do not change.
- **1b Shots meet shots (M; sim, data).** Each mode or delivery gets a `weight` (default: damage × speed, so a slow heavy lob beats a dart). In `ProjectileSystem`, two foes' direct shots whose segments pass within the sum of their radii meet: the lighter is destroyed and the heavier loses that much weight; an equal meeting destroys both. Lobbed shots never meet direct ones (they fly over). Deterministic: pairs in shot-ID order. A per-mode `meets: false` keeps cheap bullets out of it.
- **1c Wards (M to L; sim, data, UI).** A new effect op `ward` held by a bundle: an arc or ring around the holder for its duration, with `mode` `block` (shots that cross it end) or `reflect` (the shot's owner and velocity flip), `hp` (weight it absorbs before it breaks), and `breaks_on` tags (lobbed, area, a given element). That one op gives the spinning shield, the light wall that bounces bolts back, a shield-then-strike rhythm (the holder may fire out of its own ward) and the counter-move that breaks it. Drawn as an arc that thins as its hp falls.
- **1d A sidestep that reads the shot (M; sim, API).** Dodge becomes physical: when a foe's shot or delivered ability will reach the creature after more than its reaction time (from Instinct and training), it steps across the line of flight by its body size plus the spread, paying Stamina. The judged intent decides whether it is *allowed* (a well-trained skirmisher reads slow shots; a training-1 bruiser does not). Reads only `BattleState.shots`, which is deterministic state. sw-l1su.62 (the judged lead) is the shooter's side of the same duel.
- **1e Piercing charges (S; data, sim).** A `pierce` tag on a bundle: while held, the creature's body destroys shots of lower weight that hit it, taking their damage reduced by a percent. A charge through a barrage becomes a choice with a cost.
- **1f Decoys (M to L; sim, API, UI).** A `decoy` op places body-only stand-ins (no weapon, a few hp) near the user; foes pick among real and decoy targets with their Prowess focus rule (K candidates), area hits clear them. Later.

### Theme 2. Reading, baiting and hidden intent (6 of 12)

Half the battles are won by reading the other side: its rhythm, its habit, the moment it commits. Today the arena shows the player the opponent's exact next turn, and the player orders once per 3 s, so there is nothing to read and no way to wait for a tell.

- **2a A fog of intent (S to M; API, UI).** The intent ghosts stay exact for the player's own creatures. The opponent's ghosts come from a *prediction*: the AI's turn re-run with orders the player could infer (each foe judged as fighting freely with its last turn's target and the public read of 03 §2.8), drawn in a distinct dashed style and labelled as a prediction. The handler's command grade (or a later "read" stat) can widen what is shown (paths only, then targets, then abilities). The sim is untouched; `forecast` only changes which AI entries it feeds the fork. Simultaneous commitment is already true (`_handler_commands(AI)` never reads the player's orders).
- **2b Conditional orders within a turn (M to L; sim, API, UI).** An order may carry one or more `when` triggers from a closed vocabulary, checked every tick: `foe_winds_up` (within R m), `shot_incoming` (ETA under N ticks), `foe_lands`, `ally_below_pct`, `foe_in_reach`, `foe_ward_down`. Its `then` is a stance, an ability, a dodge, a hold or a re-target. The number of trigger slots and how reliably a creature notices (a delay in ticks) come from training and Instinct: intent drawn from training. Built like `ArenaRetask` (a system in the move phase that rewrites orders and logs a `trigger` event), so replays need nothing new. The main game's reaction vocabulary (GDD 02 §2.2, visible triggers only) is the model.
- **2c Tells (S; UI).** A wind-up shows on the field to both sides as a growing ring (ability) or a crouch marker (maneuver) during playback and in the ghosts; with 2b this is what a creature waits for.
- **2d A remembered opponent (M; API, harness).** The AI handler keeps the 03 §2.8 public read across a match (sw-l1su.35 builds it) and, in a best-of-three, across games: lead, switch propensity, which abilities came first. The tournament runner can then report how much of a team's win rate comes from adapting.

### Theme 3. A field that reacts (7 of 12)

Fire melts, water douses and steams, ice slicks, rock breaks, weather blinds: the field is a participant. The arena has runtime terrain and elevation, but terrain only changes when an ability *places* it.

- **3a Element reactions as data (M to L; sim, data).** This is sw-l1su.24's scope, widened: every element impact (shot landing, burst, strike on a unit standing on a cell) looks up `(element, cell's overlay or base tag) → reaction` in a data table: Ember on bramble or grass → burning (damage per second, spreads one cell a turn); Ember on rime → shallows; Tide on burning → steam (opaque, passable, 2 turns); Volt on wet → conducts to every unit on connected wet cells; Frost on shallows → ice. Steam and smoke give the sight-denial plays; repeated misses build up terrain as in N6. Notes added to sw-l1su.24.
- **3b Weather with sight (S once sw-l1su.23 lands; data).** A dust or blizzard weather lowers sight and raises concealment battle-wide; rain wets cells (feeding 3a). Notes added to sw-l1su.23.
- **3c Slippery ground (S to M; sim, data).** A movement profile key `slide_pct` per feature: on ice, a creature's speed buffs push it past its goal and widen its turning, so a dash on ice can backfire.
- **3d Impulse and wall slams (M; sim).** A `push` op with a distance; a unit stopped early by an impassable cell or another body takes `slam` damage scaled by the distance left. It belongs with the melee bead (sw-l1su.20).
- **3e Shots chip cover (S; sim).** See 11.5.

### Theme 4. The handler bond and trumps (6 of 12)

The owner wants the handler relationship to grow. In the battles it decides the ends: conceding to spare a creature, a bond form, the timing of the one trump. Today training is a fixed grade, Legend evolutions fire by themselves, and a forfeit costs nothing but the match.

- **4a A bond value (M; API, save, a little sim).** Each creature on a saved team (sw-l1su.47) carries `bond` 0 to 100. It grows when the creature's orders are obeyed and work out, when it wins, and when the handler protects it (recalls it before a faint, concedes with it low); it falls when the handler insists it into balked danger and it faints, or when it sits benched for many matches. Bond adds to nerve in judgement next to training (06 §6.4) and lowers the threshold for going beyond. Battles stay pure: bond is an input written into the scenario's team sheet, so replays are unchanged.
- **4b A handler-called surge (S to M; API, sim, UI).** The evolution stays one charge, but once Legend is Primed or better the *handler* may call it (an order flag `surge`); at high bond it can be called earlier, and a creature fighting freely calls its own only at Surging, as now. The AI handler times it with the matchup (a surge when the foe's best creature is on the field). This makes R3, R5 and T1 decisions rather than events.
- **4c Will (S; data, after 4a).** A creature with high bond and Morale that is winning its exchange may refuse a recall once ("wants to finish"), shown as a wilful note: the anime's rival pride, from existing judgement plumbing.

### Theme 5. Vertical and hidden space (5 of 12)

Fliers out of reach, burrowers, a creature riding another, hopping over a beam. Elevation is built, but every creature stands on the ground.

- **5a An altitude state (L; sim, data, UI).** A sparse squad column `alt` (0 ground, 1 low air, 2 high air) for creatures with a flying body. Ground-only effects (traps, terrain cost, ground-shaking bursts, rubble) skip altitude above 0; lobbed shots and creatures with `reach_air` hit them; air-to-ground fire takes the elevation reach bonus. `take_off` and `land` are maneuvers paid in Stamina, so staying aloft is a pool cost. Burrow (sw-l1su.28) is altitude −1 with its own rules; underwater in deep pools is the same state on water cells.
- **5b A hop (S after 5a).** A maneuver that sets altitude 1 for about 0.5 s: hops a line shot or a ground burst. With 1d and 2b it is the beam-hop of G5.
- **5c Standing on placed rock (S to M; sim).** Placed features may carry `height_m` (boulder 2, barrier 1) read by `Elevation`, and a creature with a climbing profile may stand on them: the foe's wall becomes the climber's high ground (W2).

### Theme 6. Combinations and off-label use (5 of 12)

Two moves chained, two allies joined, a move used for something else. Much of the "off-label" half falls out of themes 1 and 3 (a stream that meets shots, fire that meets the ground); the rest needs sequencing.

- **6a Two-step orders (M; API, sim, data).** An order's ability may name a `then`: a second ability that starts when the first resolves, if affordable. A data `combo` table lists pairs that produce a different bundle when chained (burrow then a charging strike from below; a spin stance then a stream = a ward from 1c), unlocked by training grade. The AI and fighting freely use known combos; the player discovers them.
- **6b Ally assists (M to L; sim, API).** A `carry` order: a small creature rides a larger ally (shared position, the rider fires, the mount moves), ended by a hit over a threshold. A joint strike: two allies' hits on one target within 0.5 s add a combo bonus. Allied shots meet under 1b, so a pair that fires across each other interferes (D2).

### Themes 7 to 9 (fewer battles, mostly in open beads)

- **7 Contact and grapples** (5 of 12; sw-l1su.20). Add to that bead: a size-class gate on holds and throws (a hold fails on a creature two classes heavier), a throw that deals damage from the height it reaches, and an escape that a spinning or fast creature can use.
- **8 The switching economy** (3 of 12). Bench rest (11.5); damaging hazards are sw-l1su.29; AI switching and leads are sw-l1su.35 and .78.
- **9 Status and HP thresholds** (3 of 12; sw-l1su.21, .22, .27). Add a low-HP power-up as data (11.5).

## 11.5 Cheap wins

Each is small, mostly data or one call site, and makes a beat from the matrix playable.

1. **Shots chip cover (S, sim).** When a direct shot stops at a breakable overlay cell, or a burst lands within its radius, call `ArenaTerrain.damage_cell` with the shot's damage. Cover that is shot at breaks (G1), and misses reshape the field a little (N6). Arena only: core has no breakable overlays.
2. **Bench rest (S, sim).** Let `PoolsSystem` drift a benched creature's pools toward neutral at a format rate (`bench_drift_pct`, say 50 %), so withdrawing a tired creature and bringing it back later is a real play (G2). Arena only; it changes arena hashes.
3. **A fog of intent, minimal form (S, API).** Until 2a's prediction is built, `forecast` can feed the AI's last-turn entries (re-judged) instead of its real ones, and the opponent's ghosts can be drawn dashed and labelled "if it does as last turn". This alone restores the guess.
4. **Smoke and steam as placed terrain (S, data).** A passable, opaque, short-lived feature placed by a Tide or Ember ability (a "scald cloud") gives the sight-denial plays of G11 and R1 before 3a exists.
5. **Low-HP power-ups (S, data).** A held bundle applied by a self ability with one charge and `condition: hp_below_pct 33` on its modifies (weapon damage, ability power for its element). The condition exists (Last Gasp); fix sw-l1su.77 first so heals reset it.
6. **Tells in playback (S, UI).** Draw ability wind-ups as a growing ring on the user, from the `ability_used` events the playback already has.
7. **Size gate on holds (S, data).** Give Clamp and the other holds a `condition` on the target's size class, so a small creature cannot pin a giant (G8).

## 11.6 Suggested next beads

Filed under the epic sw-l1su:

| Id | Bead | Theme | Size | Touches |
|---|---|---|---|---|
| sw-l1su.80 | Arena projectile interactions v1: shots meet shots, wards that block or reflect, piercing charges (1b, 1c, 1e) | 1 | M to L | `ProjectileSystem`, effect ops, bundles, BattleFx |
| sw-l1su.81 | Arena abilities fly and creatures sidestep what they can read (1a, 1d) | 1 | M | `ArenaStrike`, `ProjectileSystem`, `ArenaJudgement`, ability data |
| sw-l1su.82 | Arena fog of intent: the opponent's ghosts are a prediction, not its real plan (2a, cheap win 3) | 2 | S to M | `ArenaMatch.forecast`, `JudgementLayer` |
| sw-l1su.83 | Arena conditional orders: in-turn triggers from a closed vocabulary, slots from training (2b, 2c) | 2 | M to L | a new arena system beside `ArenaRetask`, order data, plan picker |
| sw-l1su.84 | Arena handler bond and a handler-called surge (4a, 4b) | 4 | M | team sheets and saves, `ArenaJudgement`, order flag, cards |
| sw-l1su.85 | Arena altitude: fliers, hops and standing on placed rock (5a to 5c) | 5 | L | squad column, area and terrain filters, `Elevation`, data |

Notes added to existing beads instead of new ones: sw-l1su.24 (element reactions from every impact, steam and smoke, 3a), sw-l1su.23 (weather that lowers sight and wets cells, 3b), sw-l1su.20 (size gate, throws, escapes, wall slams, 3d and theme 7).

Not filed, ready to file when wanted: the cheap wins 1, 2, 4, 5, 6 and 7 as one "arena cheap wins from the gap report" bead; two-step orders and ally assists (theme 6), best after themes 1 and 2 exist.
