# Design Interview: Decision Log

Append-only record of decisions settled in the design interview (task sw-d46), one section per round. Answers are the designer's, condensed. This log is input to the consolidated GDD rewrite and is not itself the GDD.

## Settled (Round 1)
- R1Q1 Digital-only; tabletop rules become reference, rewritten as digital specs.
- R1Q2 SP story campaign = primary draw. Architecture must support a lasting competitive scene (HoMM/SOVL-scale, not e-sports) and a UMS/mod-campaign scene: comprehensive editor, "gratuitous scripting and asset use". SP data balanced separately from MP data.
- R1Q3 HoMM/Total War audience. Full access to the real calculations; verbosity setting; displayed result == used result. Replace randomness with modifiers/multipliers and deterministic patterns ("xth occurrence, every 5th after"). No vague labels: state conditions ("one bad hit from breaking") with hoverable, context-specific defined terms. Difficulty comes from timers + opponent decisions, not hidden info about rules.
- R1Q4 Input-agnostic, fully rebindable functional UX via GUIDE (drag-select on stick/touch too). Modern RTS/TBS command set: select by type/on-screen/control group, move in formation / to new formation, camera bookmarks, consolidated multi-squad ability menus, etc.
- R1Q5 Everything free except story campaigns + cosmetic non-P2W content (faction skins). Not profit-driven.
- R1Q6 Parallel play is THE differentiating pillar; solo/challenge runs become high-stimulation puzzles.
- R1Q7 Determinism non-negotiable.
- R1Q8 Simulated time-sliced WeGo execute. Vision: whole-campaign replay rendering overworld movement + all battles in real time in one unified view.
- R1Q9 Per-model sim; Squad = command unit; Unit overrides squad defaults.
- R1Q10 Player creates a self-insert Commander, but campaigns may cast the player as other commanders, or several. Tutorial "Angelfall": Jeff, conspiracy theorist on a backwater planet, last person outside the hangars, evacuating civilians for the planetary AI locked out of hangar controls. Jeff recurs. Characters/plots not yet written: this interview should shape them.
- R1Q11 Parent factions playable, splinters = doctrine layer; Ruin/Legivore/Tree non-playable threats; Angels/Voidfarers neutral/event.
- R1Q12 Time-linear SC/BW-style story starting with a human character. Ambition (stretch): story state machine flexible enough for faction-order-independent play.
- R1Q13 Story = EoAT; tutorial in a "first contact" sub-era just before EoAT. Earlier eras exposition only.
- R1Q14 Fraying Law makes local reality flexible; re-enacting legends makes legendary results possible and self-perpetuating. Explains militia vs warmachines. Existential war; humanity survives by overcoming impossible odds repeatedly.
- R1Q15 Magic: Raw = primal narrative force, can do anything, needs massive ritual framework to direct. First = Law, OS with registry + audits. Second = illicit/fragmented access to Law endpoints via narrative backpressure, ritual shims, exploits (NOT degraded capability). Ruin = scouring: raises costs, lowers efficacy, restricts types; Null = no magic. Ruin effects as (effect descriptor, target descriptor, magnitude). Plots and battlefield areas vary; Ruin ~ DoS/500 errors regardless of access path.
- R1Q16 Yes: after shared understanding, repair corruption, move stale docs to History/, rewrite consolidated GDD + decision log.

## Settled (Round 2)
- R2Q1 Armies grow over a campaign (HoMM/SC); story may carry armies across campaigns. Battleforce caps from campaign/battle rules. Commander picks a battleforce, then either drops it off (can leave at start of any turn if commander squad not deployed) or stays for commander bonuses + reinforcements from remaining army; leaving frees overworld movement. Battles begin at start of a turn (sync). Battleforce auto-fill: default strongest-until-cap, archetype presets sorting on squad features, player presets persist. Typical battle ~8 turns (T1 scout/position, T2 first casualties, T3-5 main engagement + reinforcements, T6 victor emerges, T7+ rout/scoring) ≈ 10 min at full timers. Hard cap empirical (perf testing across systems/graphics levels), not early concern. Story mission ~40 min (varies). Skirmish ~2 h (30 min–8 h+ configurable). Ranked like HotA Jebus Cross/Duel; expected default ranked = single battle, pre-built armies; full ranked match 30–40 min ending in a decisive battle (deception vs timing). Turn/timing system must be flexible + isolated so overworld/battles can run separately or together for experimentation.
- R2Q2 Timers in all modes; difficulty scales; untimed accessibility option flagged; challenge/ranked locked.
- R2Q3 Shared pulse (B) default; independent clocks (A) as configurable option.
- R2Q4 KEEP reaction window (paused sim after reveal; players scan all battles and issue reactions); configurable off. Conditional-trigger orders rejected as too deep; contextual auto-reactions OK as upgrades/unit abilities.
- R2Q5 Continuous fixed-point space. R2Q6 No hidden RNG; accumulators; seeds only for content gen.
- R2Q7 Legend = yes; revisit in depth (narrative + game).
- R2Q8 Law is built on raw magic and governs access; where Law fails, magic fails — raw does NOT become available (except wacky circumstances).
- R2Q9 Timeline error. Humans long-lived (functionally immortal on established planets). First contact → Angelfall ≤1000 yrs; EoAT shortly after Angelfall (5–30 yrs fits). Separate timeline grilling session to come.
- R2Q10 First contact = Lawbringer diplomats + Law extended over human space. Angelfall = humanity's broken history + Law-divination-circumvention tools (proto-Legivore) + Law's narrative pressure → lensing showing counterfactuals = "angels" (things people wish they'd done/said; "messengers from nonsense"). Unaddressed, angels build a counternarrative (sand barrier vs water). Angelfall = planetary failure → evacuation; spreads from where Law weakest; eventually whole systems. Tutorial = early Angelfall on frontier planet; Jeff spotted the pattern via schizoid paranoia; shows absurd options can be right, but he's wrong about everything else; mishandled → retreats to seclusion, stops helping.
- R2Q11 yes. R2Q12 experiment, solid start.
- R2Q13 Yes, but story-essential commanders revive only on easy; otherwise their death fails the mission (HoMM/SC).
- R2Q14 yes. R2Q15 minimal now, architected to be extensible toward deep resource modeling (audience loves it).
- R2Q16 Decide modding architecture EARLY. Study Factorio (Lua, perf) and SC2 Galaxy. Start with data/asset mods; dedicated question wave on modding. [research agent running]
- R2Q17 yes. R2Q18 yes + info-hiding abilities (disguise, hallucinate, cloak).
- R2Q19 yes + multi-battle UX: fast swap, tab through, arrange/show several battles at once. Camera context rules: follow commander → tab into its battle → swap battles → exit returns to followed commander; selecting another commander in a battle exits to that commander; deselect-all (allowed anywhere) exits to the current battle's overworld location.

## Settled (Round 3)
- R3Q1 ~60 s default plan budget; keep reserve top-up shape; cadence is general case, not max reserve. Need mitigation for players in many battles. Reaction window is a "treat" for players in battles: does NOT draw reserve; can be asymmetric (more battles → more reaction time). Encourage engaging with parallelism.
- R3Q2 Playback NOT counted against timers. Watching real-time execution locks out overworld view/interaction; ranked likely skips to results after reactions. After resolve: a brief per-turn change summary step.
  - Amended by U1Q32 (2026-11-24): watching locks out planning and activity, not viewing; the camera and every information view work during playback.
- R3Q3 Commanders have abilities (not all battlefield / not every category). Commanders anchor armies; the ARMY's presence enables reinforcements. Future maybe: army drops battleforce without commander (limited). Reactions tied to commander: start with it.
- R3Q4 Reactions = restricted orders triggered by interactions arising from revealed orders (e.g., A and B come into range). Involved squads get a reaction opportunity if player is attentive. UI: radial popup w/ clear icons on reactable squads; scrollable reaction queue. Cost to squad and/or commander. One reaction timing, no counter-reactions except niche abilities. Stats wave needed (tabletop abstractions remain).
- R3Q5 Not one Pressure gauge: multiple systems — Morale, Endurance, Reflex, Mythos. Goal: don't overwhelm; designers tune squads/engagements to "feel right" without prescriptive optimization.
- R3Q6 SC2/WC3-style drop-in fine; "FPDR" + simple AoE now; later explore Dawn of War weapon-type × armour-type interactions.
- R3Q7 Accuracy = unit × weapon × activity × enemy state/abilities. Examples: moving full-auto > hits but worse accuracy than stationary aimed burst; ambush point-blank on unaware target best; robotic vector calculators ignore movement; Lawbringer in Ruined zone unfamiliar with fallback sidearm; intangible ignores mundane bullets. No generic +1 upgrades; gear per-unit (5 plasma rifles from cache → 5 units fire them). Big units: Mythos/performance-based or expensive overworld plot upgrades. Endurance = pressure vs high-exertion (sprint, sustained running, climbing, building, digging). Reactions under Reflex. Baseline Competence removed. Scavenging free for now (survivors pick up squad upgrades); wargear logistics later as setting/mode.
- R3Q8 yes (terrain/LOS/cover).
- R3Q9 Separate discovery session (different format) on effect language; study Path of Exile; look for pitfalls.
- R3Q10 yes; context-aware formula tooltips. Example: Bad Hit = hit > 50% of unit HP → shows (5HP) on 10HP unit, (Any Hit) on 1HP; +25% BASE HP buff counted (6.25HP), +25% TEMP HP not; "Sturdy" doubling threshold shows 10HP in green (beneficially modified).
- R3Q11 No dedicated servers (no cheap option for a free game). Draw on BAR & HoMM. Separate server/client from the start, even SP: client only receives/simulates what its server tells it. Every player runs a server deferring to an authoritative host (host can change during game); local sim progresses while awaiting host state; client gets partial updates from local server immediately, eventual consistency with host. Cheating fog requires being/impersonating host → flag vectors (seed-determined host timesharing, conflicting host claims). Plus replay auditing (data-value mismatches vs versioned data), BAR-like replay hosting site + community reports. Remove cheaters rather than prevent every attack.
- R3Q12 yes (Duel first, Campaign Duel, Glicko-2, pinned rulesets). R3Q13 yes (seeded template map gen). R3Q14 yes (utility AI).
- R3Q15 Simple War does NOT conclude the story. Humanity = latecomer + catalyst for the Legivore, destroying magic at its root, rippling out, calling back predators long gone from this corner of reality. Halo-like scope. Core theme: how do individuals/organizations reconcile an all-out fight for existence with staying human, when defeat could leave nothing to know what human was. Story outline needs updating.
- R3Q16 Lawmakers = old stub. Lawbringers: primarily Gardener, any species can join (magically ascertained/reinforced dedication; First Magic compensates for physical/intellectual limits). First human Lawbringers = future story beat. Org sustaining the Law's rituals, divisions: diplomacy, peacekeeping, humanitarian aid, warfare. Game: separate faction from Gardeners, NO subfactions; each Lawbringer identical, or a named character with emergency powers.
- R3Q17 Angelfall builds over long time; locally unstoppable once triggered; enough Lawbringers backed by a node and unsabotaged could stop one. Player prevents an Angelfall ~once in the story (dramatic). Angels = filler/interference: battles in front of resources, nonsense dialogue eating turn timers, stealing/moving overworld items/resources. Every angel not fought becomes one to face later → the preventable-Angelfall campaign (consequences win or lose). Jeff easter egg (if relationship maintained, shortly before that campaign): "angels almost never show up to a battle they can't lose". Mechanic: auto-resolve/surrender normally favours big armies (enemies may disband); angels invert it — a commander with NO battleforce can temporarily disperse angels by engaging; needed to clear movement-blocking angels in the Angelfall mission; doesn't work for the final key battles. Angelfalls rare. Counterfactual-mirror proposal "largely correct".
- R3Q18 yes (disposition in sim; Dialogic presentation only).
- R3Q19 Legivore named for what people see (devouring Law) but actually KILLS MAGIC (acetone on styrofoam). Can etch restrictions out of the Law locally; simplest use: render down & burn. Ruined areas = Law scoured beyond function; magic scoured entirely = null zone. Narrative refs need checking.
- R3Q20 yes (context stack).
- R3Q21 Star chart retired; overworld more granular. Battlefields: start 2D isometric, desaturated terrain for squad/unit contrast, simple assets; better presentation later.
- R3Q22 Hex-grid overworld; each hex = a plot (keep nomenclature). Need chase/intercept handler for commander interactions.

## Deferred sessions (user-named)
- Timeline grilling session. - Effect-language discovery session (PoE study).

## Settled (Round 4)
- R4Q1 Intermission: own step, doesn't touch reserve. Cap default 30 s (non-ranked), 10 s ranked. If >=50% players ready → drop to 3 s (if not already lower). After intermission, summary collapses to a menu icon; all past turn summaries browsable there and during intermissions.
- R4Q2 Per-battle time bonus asymptotic: 2nd battle +10 s, each next slightly less, reaching +60 s total at 10 battles; beyond that +1 s per battle.
- R4Q3 Forecast continuously: as orders are planned (not locked), server forecasts interactions, keeps a reaction dict, revalidates through planning; final validation at ready/timer-out, then reactions offered. Same intent-ghost visuals as planning. UI refined in playtest.
- R4Q4 Pressure systems share one implementation; start at neutral, seek neutral homeostasis. Morale = governing system: floats systems that lose pressure, leeches from pressurized ones; NOT tied directly to damage/losses/being attacked (avoid perverse incentives). 5 unequal bands for all systems: Surging 90-100%, Primed 65-89%, Neutral 40-64%, Fraying 15-39%, Broken <15%. Broken morale leeches pressure from other systems → capability degrades per squad strengths/weaknesses (no arbitrary failed charges/ignored orders). Combat effects on morale shown as second-order. Morale generates N pressure units/turn; distributes proportionally (by capacity, toward equalizing %); systems don't equalize with each other — Morale is gate/governor.
- R4Q5 Endurance suffers direct damage + exertion ("vacuum"). Neutral = 100% speed/efficacy; vacuum proportionally reduces run bonus, dig/climb/build speed etc. relative to action cost; Endurance below neutral receives proportionally more of Morale's distribution.
- R4Q6 Reflex pressured by reaction + precision: affects detection range, damage point, moving-accuracy penalty, turn radius/speed, maybe crit chance/damage. Pressured by shooting on the move, being selected for Reaction, overwatch/detection abilities. Possibly split Reflex/Awareness vs Precision/Nimbleness.
- R4Q7 Legend (unit stat) to be designed. Holding pressure in battle → minor bonuses; only Surge or Break gives any persistent effect.
- R4Q8 FPDR = Fixed Point Defined Rounding (not a damage model).
- R4Q9 accuracy model yes.
- R4Q10 Army inventory ("War Chest"?): sort/filter list, icons + hover tooltips; click → detail with equip-to-valid-units. Equipped tab by squad for swapping. Manage anytime on overworld outside battle. Pickups show equip option. Auto-equip rules later. Limited upgrades re-equipped up to max next turn after casualties. Refitting = special overworld plots for vehicles/monsters/unique units. Legend surge upgrades/evolutions in intermission popup if immediate; if refit needed, a notice line.
- R4Q11 yes + need battle test harness + metrics to analyse results vs configuration changes.
- R4Q12 Hexes have FEATURES (from map-gen passes, player activity, natural events), not prescriptive terrain types. "Route" = commander's planned hex path; quick actions on route (drop off battleforce, pick up caches); Activities (refit, recruit, commander-led battle, convert resource node) require ending the route there.
- R4Q13 Yes + battleforces may be dropped off up to 1 hex from route (costs movement). Routing onto a battle tile ends all movement; must remove that segment to route elsewhere.
- R4Q14 yes (neutral guards).
- R4Q15 Zoom past threshold with a battle hex in context (selected/centered hex, selected commander on battle hex) → transition to that battle at default zoom. Battles menu for direct focus. PiP movable battle displays remain.
- R4Q16 Need not be gecs, but data-oriented stack driving composable archetypes preferred. "Testing framework" = its own question wave (QA, perf, balance, feel; bulk scenarios vs changes). User unsure where the perf research came from.
- R4Q17 Accepted; need not be lockstep — fighting-game predict/buffer/reconcile.
- R4Q18 Unclear on "three rounds"/"desync tooling"; research Slay the Spire (+Godot) modding & Workshop (haiku subagent running).
- R4Q19 Wants explanation of packages vs plain JSON ingestion before deciding.
- R4Q20 yes, but ranked allows ONLY official widgets/tools.
- R4Q21 Ruin = zone condition. Gardeners were late bloomers; galaxy/universe already picked over by early gods and their predators. World Tree = an early god (self-sustaining, self-limiting narrative). Stragglers called back by the rapidly unbinding Law (echoes of its impending birth+death), not the Legivore directly.
- R4Q22 Legivore BEFORE the story (main cause of Angelfalls; why the Law dies instead of reaching apotheosis). Separate narrative pass needed. Themes: First Empire never imagined it could get so bad → loses trust in itself; Law on brink of apotheosis. Tearers' horrors shook faith in divination (some interacted with divinations). Legivore undivinable (devoured divining magic) → divergence became the FIRST ANGEL. Law's pressure: careful dam for apotheosis → ocean of burning kerosene. Avoidance paths lay against the Law; Lawbringers followed impossible futures. All until Law's demise primed to become the LAST ANGEL (Law as it Could Have Been, perverted). Lawbringers denied humanity magic/tech (divined war, billions lost); showed humans their seeding, failed waystones, the embryonic veil; honesty culture; "guide but not provide" → humanity's entitlement erupted ("birthright"). Law vented pressure onto primitive human planets as harmless manifestations. Angels thought to have whispered the first Legivore to madmen; first deployment severed Sol's Law from the Empire; self-replicating probes; trillions of Legivore ramjets, most intercepted; countless worlds ruined. Empire triage: severed divination streams, ruined conveyance; zero-trust, manual rites, Gardener lives consumed; Law dragged backward at apotheosis; showed visions of ruin/betrayal → first Lawbringer splinter: TRUE BELIEVERS. Humanity saw none; angels vanished (Law couldn't vent) → pressure built unchecked; humanity rejoiced. Then first Angelfall = tutorial (Jeff).
- R4Q23 Human factions: HUMANITY FIRST (Legivore faction; fringe dissidents, shadowy benefactors, terrorist splinter cells; Legivore stockpile; powerful charismatic commanders, discounted infantry/gear, weak upgrades/heavy armour; independence/superiority propaganda vs Empire colonizers; officers dissatisfied with CHI in contact with True Believers/warmongers; gateway for other factions onto non-Law worlds; first into the fray; where player hardship choices matter most — defy leadership, beat odds). CHI = Conglomerate for Human Integration (UTG-backed cooperative w/ Lawbringer ties; most advanced military, Lawbringer-trained operatives, limited First Magic; humanitarian "good guys"; bonus objectives pull attention, high-maintenance characters & bureaucrats for every penny, denied the superweapon; traditional campaign). THE ENLIGHTENED (glimpsed the Law, think they can do better; want a brilliant strategist to play warlord, end war fast, unfreeze UTG-frozen assets, settle far from the Law to prove it). Message must go deeper than shallow themes.
- R4Q24 yes. R4Q25 Lawbringers/Angels not traditional factions. Lawbringer campaigns: raid-boss-tier individual commanders + few auxiliaries/constructs. PvP Lawbringers = commander power, BW-Protoss-like (rigid, force pace, punish, snowball). Angels = undirected narrative faction.
- R4Q26 yes except Angels not a player faction at all.


## Settled (Round 5)
- R5Q1 Pressure contract accepted: per-system pool with capacity; % maps to 5 bands; actions/events create vacuum or add pressure; each system drifts toward Neutral at its own rate; Morale is the only channel between systems (pays into below-Neutral systems weighted by capacity × deficit, leeches from above-Neutral); exchange runs on a fixed tick interval during Execute.
- R5Q2 ALL pressure systems are squad-level. When a surge benefit needs an individual (e.g. an Instinct surge's single crack shot, a Legend surge's special ability/upgrade), a "leader" unit is elected from the squad to use it.
- R5Q3 Morale generation: primarily a base rate. Not all commanders feed morale. Holding objectives is a source for some squads, not universal. Contagion and battle-event inputs dropped for now (deeper systems later). Parameterise every value in morale/pressure maths to find which tropes emerge (stability pull growing with distance? surge resets after a turn vs escalating cost? bespoke band ranges, neutral value, start point per squad?). All of it data-driven and easy to audit and edit.
- R5Q4 No direct band multipliers in the system. Effects are a function of composition: if high Instinct raises a squad's accuracy, that squad's data says so. Sensitivity profiles and band traits are content paths to build out.
- R5Q5 Yes: one stat for now (split Precision later only if needed); crits as deterministic "every Nth hit" accumulators.
- R5Q6 Name: Legend. Squad-level, like all pressure systems; sensitivity profiles tune what touches Legend and what Legend touches. Surge/Break give persistent changes, but not "Scars" (too 40K): consequence categories that feed the squad's story, not strictly bonus/malus. Example: an honour guard's broken Legend lowers its fire priority for enemy autobattle, hurting its story but enabling a break-away gambit through overwhelming fire. For now Legend only floats/sinks from archetypal actions (damage dealers dealing damage, tanks tanking, scouts revealing/ambushing, sappers hitting buildings/vehicles). Need easy nomenclature for rising/falling (Float/Sink?). Consequence pools match the squad archetype, but beware boring results ("the killer kills faster"); if Legend moves through Morale, the pool should be influenced by what is boosting Morale. Leave room for analytics to plug into pressure systems. Story: track Legend surges/breaks across the campaign; in the Angelfall mission, add or replace angel forces with squads built from the options NOT chosen (offer 3, pick 1; the other 2 combine into the angel version).
- R5Q7 Health layers yes, except armour: replace "flat reduction from gear" with a DEFENSIVE PROFILE grouping layers: flat DR, % DR, evasion, healing and absorption, resistances, other typical stats.
- R5Q8 Per unit: HP, Defensive Profile, Size Class, Movement Profile (movement types and speeds, acceleration, deceleration, turning rate), Offensive Profile (base proficiencies, equipped weapon statistics), Traits, Equipment. Per squad: Morale, Endurance, Reflex, Prowess, Legend (each with starting value, neutral value, drift rate, sensitivity profile), Total Hit Points, Formation Profile (formation, coherence, stance/mode), Keywords (status effects likely here too), Value, Capture Rate (for contesting objectives). Retire the old Statline, weapon_skill, Baseline Competence. RENAME pressure systems to SIMPL: Stamina (was Endurance), Instinct (was Reflex), Morale, Prowess (new), Legend.
- R5Q9 The drop-off rule covers every case where the commander isn't needed to oversee but forces are: neutral garrisons/guards that cause battles make the player either commit the commander or drop off a battleforce. Do NOT reveal what overworld forces will do before engagement (if a route plans through, the player learns nothing extra). Instead, bank a portion of movement points for commanders whose plan was cut short by a battle or a garrison negotiation. Maybe experiment later with conditional "move on after winning" planning; hesitant without testing.
- R5Q10 Not HoMM towns as hex features; closer to Civilization-style production without tending cities. Hex features provide production and recruitment activities where the player negotiates logistics (like visiting HoMM dwellings/mines). Some let the player select, upgrade or change what is produced; most production can set up routes for items and squads to rally to a location or commander. Distributed logistics encourages multiple commanders, consolidating battleforces, protecting supply lines. Future: faction/allegiance variants (e.g. a Humanity First feature hostile to other species, a government armoury with support tiers). For now: simple squad / item / resource tiles. Revisit consolidated build trees if this doesn't work.
- R5Q11 Start simple: VALUE is the primary resource: recruit commanders and squads, buy equipment. Story may experiment with: collectible assets traded at merchants, trading controlled-feature production for Value at a ratio, and investments (meta-campaign currency aligned with faction resources, giving a Value stipend or bonuses). The real scarce resource is multitasking; battles are already limited by battleforce Value. Supplies/Materiel/Manpower collapse into Value for now; trial other economies once the core loop settles or needs spice.
- R5Q12 Yes: one Humanity faction, three splinters (Humanity First, CHI, Enlightened) on a shared core roster.
- R5Q13 Spine is fine for eventually. Start with ONLY Angelfall: build the campaign tools, using Angelfall to learn what's convenient or inscrutable.
- R5Q14 Yes, foreshadowing only. World Tree = a god that stayed: crippled transcendence, self-sustaining, local apotheosis, can be materially eradicated; passed over like a sea anemone/urchin, not worth picking apart. Returning predators = bottom-feeders: transcendent beings who accept material existence for fewer threats and more abundant low-quality sustenance. World Tree followers may be a future faction. Only the Law, the Law As It Could Have Been, or the Legivore can divert the predators.
- R5Q15 Yes: True Believers = campaign-only antagonist using Lawbringer assets.
- R5Q16 Human base faction fleshed out for Duel, with Humanity First / CHI / Enlightened as variant options. Lawbringers next.
- R5Q17 Needs more research first. GECS examples were the original prototype plan. Archetypes as templates for composition and communication ("infantry archetype with x variants"): a repository of them is useful. Systems = functions that mutate state; call order owned by the caller (asked: does "fixed" mean consistent and repeatable? — yes). Unclear on the benefit of separate overworld/battle worlds. GDScript for now; native only on hitting limits. [research running]
- R5Q18 Solid; open to better serverless predict/reconcile options. [research running]
- R5Q19 Yes + harness runs must produce replays for visual inspection.
- R5Q20 Yes; later extend QA to test against map templates.
- R5Q21 Yes. R5Q22 Yes: decision log lives in the repo, committed each round.

## Settled (Round 6)
- R6Q1 PROWESS = battlefield presence: your effect on the shape and flow of battle beyond raw combat. Sinks: using magic, readying special attacks/abilities, commander-vs-commander engagements (duels cost so much focus that the commander's wider presence is at stake); NOT general melee. Floats: enemy squads reacting to your orders (e.g. your charge is revealed and the target reacts by turning an attack-move into a retreat), intercepting, ambushing. Intercept = a charge against an enemy squad that is itself charging one of your squads. Ambush = an attack where the target has not detected the attacker. (Details later.)
- R6Q2 Float / Sink verbs; Vacuum for pending sinks in forecasts; Surge / Break for band crossings.
- R6Q3 Legend outside Morale governance; all pressure flows source-tagged into a per-battle ledger; consequence selection and analytics read it.
- R6Q4 Yes (Reputation, Doctrine, Bond, Kit, Burden; offer 3 at Intermission; unchosen pair archived for Angels). NOTE: keep these as loose associative TAGS on consequences, not forced groupings.
- R6Q5 Squads with a leader carry a unit tagged `leader` at the data level, validated when the squad is instantiated. Highest-proficiency / lowest-ID sort is the fallback for benefits defined without multi-model squads in mind.
- R6Q6 Yes: fully parameterised SIMPL pools + Pressure Lab in the harness.
- R6Q7 Defensive order: Evasion → Block (PoE-style % chance + % amount) → Resistance → Flat → Percentage → Hit Points. Absorption = Diablo 2 style: after taking damage of a type, a flat or % amount of it is restored as health. ("Minimum damage" unclear to user.)
- R6Q8 Yes (per-mode weapon stats, reload cycles, consumables-only ammo; movement types with feature cost tables).
- R6Q9 Yes (Keywords static; Statuses transient from the effect language).
- R6Q10 Two scoring options to start; one primary, the other tiebreaker (weighted combination maybe later): INFLUENCE (squads fulfilling objectives; zone control speed from Capture Rate of squads in the zone; influence gained from zones controlled) and VALUE (destroying enemy value). Zone progress = capture rate of all squads ENDING in the zone, modified at squad and faction level (zone/commander abilities, tags, faction). Defaults: human infantry CR 10; zone captured at 10 influence; a sink (e.g. 10 influence vacuum) applied to the zone's existing influence before squad rates are summed; a buffer (10 to start) that can fill so 1 opposing CR cannot contest a 10 CR squad indefinitely via the drain. Order: vacuum existing influence → each faction's capture rate → captured? by whom → score captured zones for Victory Points. You score the turn you capture, and a zone can stay held for a while after you leave if nobody interferes.
- R6Q11 Yes: entering a guarded hex triggers engagement; 50% banking of unused MP, capped at one turn, expires after next turn.
- R6Q12 Yes, for NEUTRAL garrisons and features only.
- R6Q13 Yes, all data-driven. Convoys on the same hex along the same supply line MERGE for interaction (squads configurable together for army/battleforce, items form one war chest) until they split.
- R6Q14 Uncertain-outcome features (negotiation, battle, interactive events) are presented at the START of a turn in which the player has a commander uncontested on that hex. Stable-outcome features (production, resource pickups) are interacted with during planning, when routing through them (including setting up supply lines). For now, any controllable feature switches to a commander's control when the commander moves through the hex.
- R6Q15 Value is simply what we use now; deepen later by data patches (e.g. separate battleforce value from purchase value).
- R6Q16 Yes: Angelfall first vertical slice. R6Q17 Yes: Angels on behaviour data via the trigger system. R6Q18 Yes: archetypes with parent+overrides, ≤3 deep, flattened at load, copied at spawn.
- R6Q19 Mostly yes, BUT state objects don't talk: systems read state and register events on appropriate queues/buses. (User asked for any case where state must communicate outside that arrangement.)
- R6Q20 Yes: per-turn lockstep, local prediction for UI, epoch host migration, no rollback.
- R6Q21 Yes: Steam lobbies + Networking Sockets/SDR via GodotSteam behind a transport interface. No spike needed: GodotSteam supports Godot 4.7.
- R6Q22 Yes: minimal serverless rating service, co-signed results, sampled replay audits, Steam leaderboards display-only.
- R6Q23 Multiplayer disconnect: lobby + chat stay available in a window (talk, see the dropped player's status). Game pauses; gameplay locked (no planning, no ending turns). 30 s reconnect countdown, then remaining players vote: DROP the player (immediate AI takeover, game continues; not available in ranked), END the game (back to multiplayer mode screen), RETURN TO LOBBY (new lobby with those players, same settings). Players may just keep waiting. End and Return-to-lobby both count toward ending. Vote needs majority+1, dropping to simple majority after another 30 s so nobody is held hostage (e.g. 2v2: opponents vote end, teammate votes drop → end wins).
- R6Q24 Build an AI FACTORY: rapidly test large permutations of gameplay profiles, genetic-algorithm / GAN fashion. Seed a profile with a scripted order list, an activity-preference profile, or another decision process, each optionally with deterministic fuzzing. Track activity against many scoring criteria, including criteria that change over the game (e.g. exploration undervalued early → reward tiles visited / fog revealed without outweighing fighting or building), and MASK how much criteria the process sees to create AI difficulties/"feels" and to filter decision noise (e.g. process A is brutal on criteria 1-3 but sloppy on 1-4). Top priority: play the game very fast; all graphics/UX live outside the base API/system/simulation layers, which accept inputs from an AI controller and return state changes to it.
- R6Q25 Yes: v1 mods are data + assets (schema-validated, manifest, own asset loader, no .pck); "Play with Mods", separate saves, no achievements/ranked with mods, replays record mod list; Lua later behind opt-in.
- R6Q26 Yes: official content ships in the mod package format.

## Settled (Round 7)
- R7Q1 Yes: Evasion → Block → Resistance → Flat → Percentage → Floor (per damage type, data, default 0 so immunity is allowed) → Temporary HP → Hit Points → Absorption (D2-style restore).
- R7Q2 Commander duels are OUT of the design space for now. Only fixed point: Prowess will be involved. User to design later.
- R7Q3 Readying = a data-driven behaviour: some time is required before a separate behaviour becomes available to the squad (cf. SC siege mode transform, Reaver building Scarabs). Prowess vacuum while readying is data-driven. Interrupting a readying ability floats the interrupter's Prowess. Implementation details later.
- R7Q4 Detection and Concealment are ABILITIES some squads have (native, ability or equipment), not universal stats. The player toggles each on; an active one sinks Reflex. A source that sinks 0 Reflex is on by default. The Detection source defines its radius and how Reflex affects it. The Concealment source defines how terrain traits, activities and Reflex affect it. Ambush and intercept build on these.
- R7Q5 Yes: per-zone vacuum → faction CR sum (squads ending in zone, modified) → net push (strongest minus strongest opposing) → capture at threshold → buffer above threshold → score captured zones. Decay, threshold, buffer are zone data.
- R7Q6 Victory conditions are data-driven (annihilation, turn limit, score target, withdrawal as starting set). Behaviour hooks decide what happens to the defeated side's remaining forces when a battle ends short of annihilation. Future options: scatter permanently; retreat and become re-recruitable at appropriate production facilities; stay in the commander's army when the commander is re-hired; become scattered battleforces on the overworld (large war engines, special squads). For now only ONE hook: scatter permanently.
- R7Q7 Yes: evacuation = civilian squads + Influence-scoring hangar zones + scripted triggers. Also planetary-AI robotic forces aid Jeff and guard civilians; they have CR 0, so civilians must be present for shuttles to take off.
- R7Q8 Yes: only Commanders flip control by passing through; garrisoned features need an engagement first.
- R7Q9 Yes: friendly Commanders on a shared hex trade squads and items freely during planning (same mechanism as convoy merging).
- R7Q10 Yes on vote-ended ranked = forfeit for the disconnecting side, void if all dropped. BUT do not build penalties or player rating models until there is user and usage data: disconnects may be our implementation's fault and players must not be punished for what they can't control.
- R7Q11 Yes: host migration first, then the standard pause/countdown/vote flow, authoritative from the new host.
- R7Q12 Yes: per-context event queues + a pulse-level bus with fixed application points in canonical order; presentation subscribes, never writes.
- R7Q13 Yes: no direct state-to-state communication, ever; cross-context transfers are events applied by a transfer system at the pulse boundary.
- R7Q14 Yes: one headless Game API (inputs; visibility-filtered observations + events; fast-forward clock) serves human UI, AI, network, tests and the AI factory; presentation is one client.
- R7Q15 Yes: controller profiles are data (decision process + parameters + fuzz seed), composable.
- R7Q16 Yes: genetic algorithm + competitive co-evolution + hall of fame; no neural networks initially.
- R7Q17 Yes: criteria library, state-conditioned weight schedules, masks, full lineage recorded.
- R7Q18 No fixed match-count target. First build a solid API, metric library and test scenarios, then BENCHMARK what this machine achieves; optimise if low. The real throughput target is HOW QUICKLY SCORING GAINS ARE ACHIEVED (measures both run speed and metric nuance). DuckDB storage and the go-native escalation stand, used only after optimisations and scoring tweaks run out.
- R7Q19 Yes: shipped AIs are curated factory outputs labelled by difficulty and feel, separate sets per ruleset, deterministic, lineage recorded.

## Settled (Round 8)
- R8Q1 Yes: universal Sight + line of sight drives fog; Detection is the extra layer that reveals concealed squads.
- R8Q2 Yes (toggles are planning orders, act at execute start, hidden from opponents) BUT auto-off triggers when Reflex reaches Broken (or another data-defined default band), not 0. Players can configure auto-off behaviour and defaults, e.g. after X turns, when Reflex falls below X.
- R8Q3 Yes: winners rejoin their Commander's army. A dropped-off battleforce becomes a CONVOY (like production supply lines) and can be rallied to the Commander along with any spoils. Uses the end-of-battle hook mechanism.
- R8Q4 Yes: hex sight sources, shared allied vision, last-seen memory for explored hexes, battle-hex contents hidden without sight.
- R8Q5 Yes (snapshot at pulse boundary, per-turn autosave, SP saves during planning, ironman/challenge autosave only, resumable MP saves, replays = snapshot + inputs) PLUS saves keep the input/telemetry log alongside the snapshot, as replays do, so a save state can be rebuilt by re-simulation without relying on the snapshot alone (e.g. partially corrupt save).
- R8Q6 Order: (1) sim core → (2) Game API + headless Duel battle scenario → (4) minimum presentation to watch replays → (6) Angelfall overworld + battles → (3) metric library + harness runs → (5) first AI factory loop. At some point the campaign editor that lets us build out Angelfall is also needed.
- R8Q7 Yes: authoring tools as Godot editor plugins/data tools first; in-game player editor later on the same data formats and validators.
- R8Q8 Yes: opt-in anonymous telemetry (disconnect causes, match length, crashes, performance; never chat or personal data) to the free-tier serverless service; unrated competitive queue with recorded results until data justifies a rating model.
- R8Q9 Yes: Windows on Steam primary, Steam Deck design target, native Linux later; no Mac/console. Mobile is a poor fit (clicking, window management); a mobile version, if ever, would centre on the autobattle portions.
- R8Q10 Yes (translation keys from day one, English at launch; scalable UI/text, colour-blind-safe palettes, never colour alone, untimed option) PLUS every individual HUD/UI portion is configurable, as are all input methods and mappings.
- R8Q11 Audio, art direction and UI aesthetics each need a major dedicated pass. The audio layer works like presentation: it checks what it should be doing; nothing below it cares what it does.
- R8Q12 Yes: archive old data/defaults JSON to History/; rebuild defaults from the new schema (Humanity Duel roster + Angelfall, archetype templates). (A stray "12)" followed the answers; treated as no change.)
- R8Q13 Yes: remove gecs; keep dialogic, gut, guide; evaluate godot-rts-entity-controller for selection/command UI ideas, remove if unused; update AGENTS.md addon row.
- R8Q14 Yes: GDD rewrite = Vision & Pillars, Rules Spec, Data Model, Systems Architecture, Harness & AI Factory, Narrative Bible, Glossary (tooltip term source), Decision Log; old docs to History/.
- R8Q15 Yes: bd epic per system, milestone tasks per the R8Q6 order, tasks labelled with the decision IDs they implement.
- R8Q16 Yes: each deferred topic (timeline, effect language, narrative/audio/art/UI aesthetics, AI factory wave, Legend deep dive, commander duels) becomes its own interview task after the GDD rewrite; effect language first.
- R8Q17 Yes: one-screen summary next, then the user's go-ahead before anything is built or rewritten.

## Post-interview corrections
- 2026-11-10 (corrects R6Q10 / R7Q5): zone vacuum applies ONLY when the zone's influence is at or above the capture threshold. Example from the designer: a CR10 squad contested by a CR1 squad nets 9: 9, then 18 the turn after, then decay 10 to 8 and fill back to 17, etc.

## Effect-language interview (sw-p2q.1)
### Settled (Round E1)
- E1Q1 Yes: ONE effect language for all sim-side effects (abilities, statuses, equipment, traits/keywords, terrain features, zone conditions, Legend consequences, commander abilities, overworld feature effects). The campaign trigger layer stays separate and invokes effects. Designer's reference: Brotato, where items, weapons and abilities all share and implement the same effects.
- E1Q2 Yes: an effect = op, target, magnitude, condition, duration, stacking, tags, source. Abilities, statuses, items and features are named bundles of effects.
- E1Q3 Yes: declared stat registry (glossary name, unit, rounding, min/max, unit or squad scope); effects touch registered stats only; systems read effective values (M2 combat/movement code to be refactored onto it).
- E1Q4 Yes: closed, engine-provided vocabulary (ops, selectors, conditions, scalers); no free-form formulas in data; new vocabulary from engine updates, later opt-in Lua ops.
- E1Q5 Yes: rules text is always generated from structured data via localised templates with glossary terms and live values; authors write flavour text only.
- E1Q6 Yes: no chance in the language; accumulators replace it and their counters are visible.
- E1Q7 Yes: tags on everything (effects, abilities, weapons, damage); selections, resistances, restrictions and Ruin work through tags; tags are a moddable registry with glossary entries.
### Settled (Round E2)
- E2Q1 Both kinds, PoE-style wording "% increased" / "% more", fixed order (base -> flat -> increased pool -> each more -> override -> clamp -> one rounding). PoE's confusion comes from not being able to show the calculation; the visual step trace is the answer.
- E2Q2 Designer's model: lasting effects change the computed value, which systems read and cache through the order of operations (10 base HP +5 base +50% increased max = 22.5/22.5). Damage is pushed onto a queue for the unit and a HEALTH SYSTEM (the owner) applies it (22.5 -> 17.5/22.5). When a max-value modifier wears off, the current/max RATIO is kept (17.5/22.5 -> 11.66/15).
- E2Q3 Yes, plus: "within a distance of tagged allies/enemies" is only tracked out to the furthest range of an effect that uses it. Show calculated numbers instead of words like "recently". A dedicated inspection window (planning and playback) gives per-unit breakdowns behind tabs or unit cards; a strategy game can afford what an ARPG can't.
- E2Q4 Yes: v1 selectors with deterministic ordering (distance, then ID).
- E2Q5 Yes: v1 hooks, hard chain depth 1, optional cooldowns. More hooks later; depth rule may be relaxed or managed differently later.
- E2Q6 Yes: refresh (default) / stack / independent / strongest, per-source or per-target.
- E2Q7 Yes, plus a DISTANCE duration on the overworld (persists for N hexes traversed) and a story-mode BANK (like SC2 banks) to carry data between campaigns (cf. Raynor's Gone Roguelike, StarCraft: Rogue mods).
- E2Q8 No conversion in v1; "extra damage as type X" only.
- E2Q9 Accumulator fields: starting value, value, step size, counted event (second, attack, hit, health lost, distance, ...), threshold, reset condition (resets outside a threshold event, e.g. after a time or when interrupted by a hit). Tooltip names the event: "next in 2 hits", "next after 10 metres", "next charge", "next after losing 10 hit points", "next squad casualty"; event-to-wording matching may be rough at first.
- E2Q10 Yes: ability = bundle + activation (costs, cooldown, charges, ready time, range, targeting, toggle); Ruin/Null act through tags.
- E2Q11 Less critical than PoE (small stat/affix pool); show comparison tooltips of how unit/squad stats change. Keep scopes explicit as good practice.
- E2Q12 Yes: visible means inspectable, except deception-tagged effects (show their disguise).
- E2Q13 Yes: bundles are package templates, referenced by ID, inheritable, schema-validated.
### Settled (Round E3)
- E3Q1 Yes: HP, temporary HP and all pools are fixed-point; one decimal shown only when fractional; death at HP <= 0; thresholds compare exact values.
- E3Q2 Yes: every current/max pair keeps its ratio when the max changes, unless the effect is flagged "restores".
- E3Q3 Systems sit ABOVE the state: they hold no state of their own (they may have state-like context), but each piece of state has a responsible system, and anyone who wants to mutate it registers an event against that system. Data-oriented stack still required without gecs: user asked for an explanation of the current implementation, to work toward convergence (Round E4).
- E3Q4 Derive the stat registry from schemas, and register ALL stats there: anything without a data field (e.g. a reaction cost) gets a data field with sensible defaults or calculations for whatever uses it.
- E3Q5 User questioned why magnitude scalers need tooling; likely a consequence of composition or naming. Explained in Round E4.
- E3Q6 Yes, plus: what the readied state does, and for how long, is data-defined; readied states can be lost under data-defined conditions.
- E3Q7 Yes: abilities are planning orders validated against activation; toggles and reactions migrate onto abilities.
- E3Q8 Yes: the presentation layer sits on state and the game's APIs; whenever the UI needs a value it gets it from a source and never computes its own; it only formats and presents. User asked for a cheap visual prototyping workflow for UI mocks (local image generation, or token-cheap Godot canvas prototypes) to reason about UI visually.
- E3Q9 Yes: namespaced profile banks; cross-campaign reads declared in the manifest; story campaigns only.
- E3Q10 Yes: distance durations count hexes the holder enters by its own movement.
- E3Q11 Yes: build the effect engine (registry + modifier engine with traces; fixed-point HP/pools + ratio; owner-applies with simultaneous damage; bundles/status/ability schema; port detection/concealment/reactions; Game API inspection call) before resuming M4.
### Settled (Round E4)
- E4Q1 Not now: the broad data-oriented convergence (one enforced writer per field, typed inboxes everywhere, zones/players/ledger as tables, a stats system owning effective values) is left as-is. Maintainability, performance, extensibility and readability get a review later. The narrower E2Q2 decision stands: damage is queued and applied by the health system, so fire is simultaneous.
- E4Q2 Yes: no scaler category. Magnitudes are constants or "per stack"; stack counts come from auras, selector counts, accumulator values or pool values.
- E4Q3 Yes: UI mocks are throwaway Godot Control scenes fed by Game API data, rendered headless to PNG, several variants per contact sheet. Local image generation is kept for the art pass.
- E4Q4 Yes: the inspection window is the first contact sheet (2-3 layout variants), made while the effect engine is built.
- E4Q5 Yes: one-screen summary, then confirmation, then GDD update, task filing and build.
### Settled (Round A1: AI factory and testing framework, sw-p2q.4)
- A1Q1 First loop is simple: the AI learns to win a game. Faster wins score more; leaving the game is penalised. Scoring criteria for completion come next; balance and test-campaign work come later, one step at a time.
- A1Q2 Overworld and battles together from the start. Basic template: an open overworld of about 10 hexes high by 20 wide.
- A1Q3 A profile's mask limits what the AI thinks it is scored against: it can hide criteria, change their weights, or both, and can change over the course of the game. Masks set strength and also promote diverse decision-making against one scenario.
- A1Q4 Yes: the fuzz seed adds deterministic decision noise (tie-breaks, small weight jitter); fuzz strength is a gene.
- A1Q5 Faction is not a separating factor. Start with 10 profiles; each generation randomly picks 2 of them (duplicates allowed, weighted toward older profiles) as side 1 and side 2.
- A1Q6 Start with the proposed criteria library (win, VP margin, Value efficiency, objective time, tempo, pressure health, exploration, economy) and state-conditioned weight schedules; workshop it in a separate session with a dedicated search of comparable projects (HoMM, Civilization and similar AIs).
- A1Q7 Runs are set by resource allocation plus number of iterations, at selectable intensities (background while the user works, up to about 90% of machine resources); an interrupted run saves its results and stops cleanly between iterations.
- A1Q8 Yes: curated profiles as package data (a moddable `controller_profile` kind); every evaluated genome, its lineage, scores, criteria, mask and schedule in DuckDB; an export promotes a genome to package data.
- A1Q9 Regression metric baselines run on demand only for now.
- A1Q10 Record per-system performance trends; budgets are revisited later.
- A1Q11 Feel testing is human playtests for the foreseeable future.
### Settled (Round B1: AI fitness criteria, sw-p2q.7)
Research and the full criteria tables: `ai-fitness-criteria-research.md`. The designer accepted every recommendation.
- B1Q1 One criteria library, two uses: FITNESS (what the GA selects on, per training run, with a weight schedule) and DECISIONS (what a profile's utility process weighs, through its mask). Each criterion has an end-of-game form and a decision-time form estimated from the observation.
- B1Q2 Fitness = Result + 0.25 x Speed (wins only) + 0.1 x Margin + lambda x (scheduled strategic criteria). Lambda starts at 0.3 and anneals to 0 over about 50 generations, or sooner once the population beats the hall of fame more than 60% of the time. Reason: victory-based fitness beat proxy fitness in StarCraft and Planet Wars GP work.
- B1Q3 A turn-limit draw scores as a loss for both sides (anti-stall); a slow loss earns nothing.
- B1Q4 Forfeiting or quitting the game scores -1 (below a loss). Withdrawing a battleforce from a battle is a legitimate move with no direct penalty; its Value consequences still count.
- B1Q5 Library v1. Outcome: Result, Speed, Margin (battle VP / overworld Value). Strategic: Value efficiency, Force ratio, Objective control, Economy, Exploration, Commander safety, Tempo/initiative (low weight), Pressure differential (own vs inflicted, never own alone, per R4Q4).
- B1Q6 Schedules: weight = base x product of gates; each gate is a piecewise-linear curve over one condition, held at least k = 3 turns (hysteresis). Conditions: overworld and battle turn, first contact, fog revealed %, force ratio, commander threatened, Value banked, ahead/behind (also gates infeasible goals off).
- B1Q7 Anti-gaming guards: Value destroyed counts enemy players only (neutrals and civilians tracked separately); Exploration saturates at a target %; Economy rewards Value earned, not banked; Value efficiency with no fighting = neutral 0.5.
- B1Q8 Diversity: hall of fame plus a MAP-Elites-style behaviour archive (aggression x expansion, caution optional); curated "feels" come from archive cells. AlphaStar-style exploiter slots not adopted for now (an option to revisit).
- B1Q9 Difficulty comes from masks, fuzz strength and visible behaviour limits (commander caps, think budget). No resource or information cheats.
- B1Q10 Build the missing metrics: per-player result; battle metrics inside overworld runs; per-turn series; per-player milestones; objective hold time; Value split by victim; idle turns; forfeit events.
- B1Q11 Evaluation protocol: every pairing plays both sides on at least 3 seeds or map variants; a hard per-decision think-time limit; NTBEA as an optional tuner for small genomes (masks, schedule knots). Until sw-884.5 lands, map variation carries the variance.

### Settled (Round A2: AI factory loop and genome, sw-p2q.4)
- A2Q1 Leaving the game: the game API keeps every player action, resign included; no carve-outs at the API level. The AI framework discourages leaving instead: a forfeit scores -1 (B1Q3), and in the factory a profile that crashes or goes over its think-time limit also counts as forfeiting. Battle withdrawal stays a legal move.
- A2Q2 Skirmish overworld win: a side wins when every enemy commander is defeated (duel-style skirmish). The run's turn cap still ends an undecided game as a draw, which scores as a loss for both (B1Q3). A Victory Point target from held features was not adopted for now.
- A2Q3 Maps: a 10x20 template that generates a map from the match seed, with mirrored starts and seed-scattered features, so profiles can't overfit one layout. One authored mirror map comes first, for debugging.
- A2Q4 Starting forces and economy: each side starts with one commander and a fixed battleforce; production features are on, so gathering and spending resources are AI actions from the first loop.
- A2Q5 One profile (genome) spans both layers: an overworld section and a battle section; the profile that moves a commander fights that commander's battles.
- A2Q6 Order choice: generate candidate orders and score each with a quick estimate of the masked, weighted criteria (SimCriteria). No simulated lookahead; add it only if the AIs plateau.
- A2Q7 Generation: about 20 age-weighted pairings (A1Q5); a profile's fitness is averaged over its matches; the worst 2-3 are replaced by mutated or crossbred children of the best; age = generations survived; retired top profiles join the hall of fame and are sometimes drawn as opponents.
- A2Q8 Masks are part of the genome (what the AI thinks it is scored on), random at birth and rarely mutated; selection always uses the real fitness.
- A2Q9 Running: `hx factory run --intensity background|normal|max --generations N` (background = 1-2 Godot processes at below-normal priority; max = about 90% of cores). Ctrl+C or `hx factory stop` lets running matches finish, saves the generation and exits; `hx factory resume` continues from the saved generation.
- A2Q10 A whole factory run is reproducible from its run seed (pairings, mutations, map seeds).

## Ownership review (2026-11-15, sw-6ss)
New owners took over the project and reviewed the code, then the GDD. "Settled" entries are the owners' decisions. "Proposed" entries are drafted in the documents and await review; they are not decisions yet. The review's notes from before reading the GDD are in `docs/reviews/2026-11-15 pre-GDD review.md`.

### Settled (Round O1)
- O1Q1 MVP is skirmish against the AI, before Angelfall. Skirmish shows what the rules can carry before a story leans on them, and its maps drive the editor tools that are then used to rework Angelfall. Ranked, networking, Lawbringers and Legend consequences are parked until the MVP is played.
- O1Q2 The MVP is a complete thin slice: main menu, skirmish setup, the match, results, save and load, replays, and options menus (controls, display and UI scale, language, colours).
- O1Q3 Start in 2D. The map view is kept separate from the panels so the renderer can be swapped; gameplay height would be a rules change.
- O1Q4 UI foundations use Godot's built-ins (Theme, TranslationServer, ConfigFile, split containers) and the installed GUIDE addon, not new plugins.

### Proposed (Round O1, awaiting review)
- O1Q5 Map format: painted maps as JSON templates with a per-map palette and one text row per map row, in named layers (`terrain`; `elevation` reserved). The scenario stays a separate template. Generation passes remain as an optional base layer that painted cells override. This adds hand-authored maps to R3Q13's seeded templates.
- O1Q6 Map editor: a Maps tab in the War Data screen (terrain painter, objects, trigger form, "Play this map"), built on PackageEditor. Tiled only as a later importer.
- O1Q7 Trigger vocabulary grows (spawn, remove and order squads, apply bundles, timers, overworld spawns and gifts) but stays closed and engine-provided.
- O1Q8 Battle space: 1-metre cells; passability per movement type through cost 0; squads route their formation anchor with a deterministic integer search and units follow; no unit collision and no elevation in v1.
- O1Q9 A charge is an Attack order while closing; melee has no rules of its own in v1.
- O1Q10 Damage types become tags from the moddable tag registry (E1Q7), replacing the four hard-coded types in the code.

### Revised and settled (2026-11-16)
The owner reviewed the proposals, changed the map format and said to start building.
- O1Q11 (replaces the palette-and-rows draft of O1Q5) A battle map is an ordered list of shapes with explicit coordinates, not painted text rows. Each entry carries its own properties, so an empty map is valid, a door needs no `door_left` and `door_right` palette entries, and buildings are composed rather than enumerated. Built in sw-ll4.2. Details chosen while building:
  - Rectangles are `x`, `y`, `w`, `h`, as scenario terrain and overworld passes already were, not `x_to`, `y_to`.
  - One property, `facing` (n, e, s, w), instead of orientation, placement and facing. Compass names stay unambiguous when a map is turned or mirrored. Whether a wall piece is straight, a corner or an end follows from its neighbours and is not authored.
  - Composition is by stamps: a map placed inside another, turned in quarter turns.
  - Walls and doors occupy cells, one feature per cell. Edge walls and a second structure layer are left for later, with elevation.
  - Overworld maps need no new format: their passes are already a shape list.
- O1Q6 stands, with the editor saving painted cells as merged rectangles and placing stamps as objects.
- O1Q8 settled and built (sw-ll4.4): squads route on the 1-metre cells, one straight leg at a time. An attacker aims at where its target was until the target has moved 8 m (`route_replan_m`), where it used to follow it every tick.

## Round U1: owner brief (2026-11-23)
The owner's brief (`docs/design/u1/brief.md`) asked for features to be fleshed out for the swarm and the autopilot, with research and review delegated. Five drafts and an integration plan (`docs/design/u1/00-synthesis.md`) turned it into proposals, now labelled in the documents. "Settled" entries are the owner's statements; the proposals and open questions await review. Answers get the next IDs after U1Q27, in the order answered, with the question's label beside them.

### Settled (Round U1)
- U1Q1 Whether attack-move, run or hold change damage output is unclear. Anything but walking straight at the enemy seems to lower it sharply. Confirm it.
- U1Q2 Picking a target and retargeting also seem to lower damage output. Confirm it.
- U1Q3 A framework for judging battles' visual clarity at several stages is a priority.
- U1Q4 Use the local Bonsai model to judge stills or short recordings where it can, because there will be a lot of visual work.
- U1Q5 A workshop for single components of unit behaviour is wanted, usable both visually and through the API.
- U1Q6 During execution the player can still zoom and move the map.
- U1Q7 During execution the player can select squads.
- U1Q8 With one squad selected and another hovered, a tooltip or a right-click comparison menu shows their current and possible interactions (in or out of range, targeting, fleeing), from what is actually going on.
- U1Q9 Battles get a deployment step at the start.
- U1Q10 Movement and commands need refining. Flesh out coherency and collision rules for pathfinding and clustering.
- U1Q11 An infantry squad on attack-move that sees an enemy it can't yet attack, and has movement left, uses that movement to reach a position it can attack from, like marines on attack-move in StarCraft II.
- U1Q12 Other squads may have other default behaviours per command. Build behaviours to be composable where possible.
- U1Q13 Getting U1Q11's feel right comes before building the rest.
- U1Q14 For a squad firing at an enemy squad, there is an optimal spread of its attacks that kills the most units.
- U1Q15 Under optimal Prowess conditions the attacker fires in that optimal way.
- U1Q16 The worse arrangements are overkill and fire spread so thin that nothing dies.
- U1Q17 At Neutral Prowess a squad focuses on a few units with some fuzz, scaled by its base Prowess: high is better, low is worse.
- U1Q18 A Surging squad overkills less (it swaps targets faster). A Fraying one overkills more.
- U1Q19 Long-term and hard, but worth it for distinct gameplay modes and feel.
- U1Q20 Hexes are much larger: composable entities that hold and show the feature entities they are made of.
- U1Q21 Features have a default arrangement in a hex. Map creation can override it; play cannot.
- U1Q22 On a hex with a road, the arrangement keeps its shape, offset out of the road's way by the road's direction.
- U1Q23 Each of several features on a hex is selectable on the map and in the hex's sidebar, and is highlighted in both.
- U1Q24 Some owned features can be used without a commander present: buying items and squads, and updating rally points.
- U1Q25 Overworld movement comes down a bit, caravans especially. Overworld vision goes up a bit.
- U1Q26 Controlled hexes give at least self-vision. Features add more by kind (mine 1, barracks 2, village or caravan 3, more with scouts in a caravan), with sensible configurable defaults per entity.
- U1Q27 A caravan is an entity. Its payload is components that systems read to grant behaviours and capabilities.

### Proposed (Round U1, awaiting review)
- Closing to fire: attack-move and attack close until units carrying the squad's fire quorum (100% of standing damage per second) each have a shot, with a stand-off, a 15 m attack-move leash, hysteresis and a 3 m per-unit step-out; no moving volley on arrival; a Retarget keeps the run flag (Rules Spec §2.15). Quorum and step-out superseded by U1Q29.
- Separation and coherency: separation between squads without body blocking, friendly destination spacing, a coherency radius with anchor slow-down, and shared routes for multi-select orders (Rules Spec §2.14).
- The behaviour vocabulary: orders run behaviours composed from a closed set of components, with archetype defaults, as a `behaviour` template kind (Rules Spec §2.15, Data Model §3.4).
- Visual assessment and the behaviour workshop: staged captures checked against a truth snapshot, a rubric and judges (Bonsai where the vision bench trusts it), and workshop scenarios as data with gate, pending and explore status, plus an F6 scene (Harness §5.6, §5.7; Systems Architecture §4.9).
- Pair relations and playback relations: relation facts from the simulation's own functions, fog-filtered, shown on hover and in a comparison menu, in Planning and during playback; camera, hover and selection during playback (Rules Spec §2.2, §2.6; Systems Architecture §4.4).
- The deployment model: hidden, simultaneous placement in the Planning that drafts battle turn 1 (Rules Spec §2.4; open question OQ-3). Settled by U1Q30, U1Q31.
- Fire distribution via discipline and coordination: kill priority, covered units, and Prowess-scaled focus quality and coordination, with `nearest` kept as today's policy (Rules Spec §2.6, §2.8; Data Model §3.3, §3.4).
- Hex composition and layout: features drawn by layer in slots, road offsets, map `at` overrides, per-feature selection, and a larger hex view with detail bands (Rules Spec §2.9; Data Model §3.5; Systems Architecture §4.8, §4.9).
- Owner actions: remote buy (with a markup), rally point and output, from anywhere during Planning (Rules Spec §2.9; Systems Architecture §4.4).
- Bands and caravans: garrison and caravan band templates, payload contributions such as scouts adding caravan sight, and one reader of effective overworld stats (Rules Spec §2.9; Data Model §3.5; Systems Architecture §4.2).
- The tuning numbers: slower overworld movement (caravans 30 points) and more sight by kind (features, bands, commanders), measured on `skirmish_mirror` (U1 draft 05).
- The non-blocking defaults in the synthesis §3b (fire quorum by standing damage per second, separation only, frame strips, local golden images, the remote-buy markup and the rest) apply unless the owner says otherwise.

### Open questions (Round U1)
Each blocks the U1 tasks named in the synthesis §3a. The recommended default follows each.
- OQ-1 (answered: U1Q28) Volley phase: keep lockstep volleys, or stagger each unit's hit accumulator by formation slot? Default: keep lockstep for now; decide after a spike measures both with focus fire in place.
- OQ-2 (answered: U1Q29) Attack-move feel: squad anchor quorum (100% of standing damage per second) plus a 3 m step-out and a 15 m leash, or true per-unit stopping that leaves formation? Default: the quorum model, judged in the workshop scene once closing to fire lands.
- OQ-3 (answered: U1Q30) Deployment model: deploy in the same Planning that drafts battle turn 1, hidden and simultaneous, anywhere in the side's area, with every side's area shown (turn-1 orders can't target enemy squads)? Default: yes; a separate deployment pulse can become a clock option later.
- OQ-4 (answered: U1Q31) Placed squads (sw-tdz): accept that task's six suggested answers, plus "placed entries are deployment defaults; `locked: true` pins them"? Default: yes to all.
- OQ-5 (answered: U1Q32) Overworld camera during playback: may it pan and zoom while a turn plays (no selection, no orders)? This amends R3Q2. Default: allow the camera only.
- OQ-6 (answered: U1Q33) Switch the default fire policy from `nearest` to `prowess`, a global balance change? Default: accept after the Pressure Lab sweep, in one commit with a new baseline era.

### Settled (Round U1 answers, 2026-11-24)
The owner answered OQ-1 to OQ-6. Owner's words and readings: `docs/design/u1/answers.md`. Where an answer differs from the synthesis's recommendation, it supersedes the synthesis on that point.
- U1Q28 (OQ-1) Units of a squad with a homogeneous attack profile attack as they come into range, so a moving squad's attacks are staggered. Reading: each unit opens fire on its own the first tick it meets the conditions; no squad quorum and no artificial slot stagger; squads already in range at the start may volley together.
- U1Q29 (OQ-2) Each unit moves to find a firing position within the squad's coherency, and attacks as it meets the conditions to. Reading: per-unit firing positions within the coherency radius of the anchor; the anchor advances while any armed unit lacks one (1 s hysteresis); the 15 m attack-move leash stays; replaces the fire quorum and the 3 m step-out.
- U1Q30 (OQ-3) Yes: deployment happens in the Planning that drafts battle turn 1, hidden and simultaneous, anywhere in the side's area, with every side's area shown; turn-1 orders can't target unseen enemy squads.
- U1Q31 (OQ-4) Yes: sw-tdz's six suggested answers for placed squads stand, and placed entries are deployment defaults that `locked: true` pins.
- U1Q32 (OQ-5) Allow camera controls and information panels, tooltips and the like during playback and execution, but no planning or activity. Reading: battle and overworld; every camera control and information view works, orders, routes, reactions, deployments, purchases, owner actions, rally changes and production choices don't. Amends R3Q2.
- U1Q33 (OQ-6) Yes: the default fire policy switches to `prowess` after the Pressure Lab sweep, in one commit with a new baseline era.
- GDD settlement (sw-08jt.8, 2026-11-27): no owner answers beyond U1Q28–U1Q33. The deployment text that U1Q30 applies as written (Rules Spec §2.4 Reveal, Reinforcements, Scenario switch, Determinism, Time, and Order at Reveal; Data Model §3.5 `deployment`) had its "proposed" tags removed and now carries U1Q30, except Reveal and Reinforcements, which stay proposed for now. Joining late stays proposed: main's sw-bafi.13 added a rule for two joiners in one Reveal (ascending player order), which no owner answer covers. Reveal and Reinforcements sit on the lines directly above and below that edit, so tagging them here made the branch conflict with main; they take U1Q30 once main's Joining late text is merged (one-line tag change each). Still proposed, and waiting for review or a later answer: the placement details not named in a reading (AI and guard placement, formation shape, selection carried into Planning), Fire distribution's kill priority, Prowess fire discipline, the Pair relations fog rules, the coherency default, Stand-off, Firing on arrival and Fog in §2.15, and the workshop, relation, hex and owner-action items in Systems Architecture and Data Model. The E-track points named on beads (E2 halted caravans, E3 payload behaviours, E5 zoom, E8 remote_markup) have no owner answer in the repo, so their text stays as it is until the owner answers.
- GDD settlement (sw-08jt.8, 2026-12-01): no new owner answers since U1Q33. Reveal (Rules Spec §2.4) now carries U1Q30: it is the same sequence as Order at Reveal, which U1Q30 already settled, and main now holds the Joining late text, so the hold from 2026-11-27 is lifted. Reinforcements stays proposed: U1Q30 answers turn-1 deployment, and placing a reinforcement when it is sent is a new rule that draft 03 itself marks proposed. Joining late stays proposed for its ascending-player-order sentence. Renumbered draft 04's brief tags P2, P4 and P5 (the old prefix plus P) in Rules Spec §2.6 and §2.8 and in the Data Model fire discipline row to U1Q15, U1Q17 and U1Q18, the same owner statements; draft 04 says the integrator renumbers them. A search for the old prefix returns nothing in the GDD; draft 04 keeps its own tags as the source record. Not decided here, need owner answers: E2 halted caravans (sw-63wt.2), E3 payload behaviours (sw-63wt.3), E5 zoom (sw-63wt.5), E8 remote_markup (sw-63wt.9).

- U1Q34 (2026-12-16, sw-08jt.8) Caravan sight does not depend on whether the caravan is moving or halted: its base sight (3) plus what its squads contribute through payload (U1Q27: `sight`, `movement_points`; scouts and marksmen +1 sight). Settles E2 and E3 as built (sw-63wt.2, sw-63wt.3); two contribution stats are enough for now.
- U1Q35 (2026-12-16) Owner purchases work like dwelling growth: a feature accumulates available squads over turns. With no commander there for them to join, its owner may remote-buy as many available squads as they want at the 25% markup; otherwise they invest in future squads at the regular buy-over-turns price. Amends U1Q24: the one-remote-buy-per-feature-per-turn cap goes (E8's 25% stays). Purchase events become one data-driven model for any purchase (squads, upgrades, items, resource trades), if they are not already. Build: sw-673l.
- U1Q36 (2026-12-16) A side's battle deployment zone comes from the direction its overworld commander entered the tile. All players place their squads at the same time, with no seat order; zones of different players may overlap. Reserves can come in from the flanks as turns go on, and scouts and other vanguard units get forward placement abilities. Replaces the ascending-player-order rule for two joiners in one Reveal (sw-bafi.13). Build and the overlap design: sw-2080.
- U1Q37 (2026-12-16) Accept as written the Round U1 rules that were built and still marked proposed: reinforcement placement when sent (sw-2080 revisits it with flank reserves), fire discipline with the 58/90 defaults, the hex layout slot table, formation shape from the squad template, AI and guard placement, pair relations and their fog (and relations during playback), fire distribution, Prowess not floated by kills, hexes drawn as features with site selection and placement, the half-width + 4 m coherency default, and the orders table with stand-off, firing on arrival and the forecast display. GDD 02 and 03 carry U1Q37 in place of "proposed"; only Joining late (U1Q36) and the owner-action cap (U1Q35) remain marked for change.

## Decision: dialogue presentation (sw-62i, 2026-12-02)
- Owner (2026-12-02): delegate a review of whether replacing Dialogic works better. An Opus 5.5 (medium) review recommended KEEP_CONTROLS, and the decision follows it. **Dialogue playback is the plain-Controls `DialoguePanel`, not Dialogic.** This amends the Dialogic presentation named in R3Q18 and R8Q13; the principle of R3Q18 (state lives in the sim, presentation only) is unchanged. Reasons: the sim already interprets the graph (`OverworldSession.dialogue_view`, `dialogue_begin`, `dialogue_pick`, which log inputs for replay and save progress in `state.dialogues`); Dialogic would be a second interpreter with its own variable store and cursor, so two sources of truth; no content uses Dialogic yet (`dtl_directory` and `dch_directory` are empty); the installed Dialogic is 2.0-Alpha (Godot 4.5+).
- Consequence: Dialogic stays an unused addon for now. Whether to remove it, or keep it only as a skin, is a follow-up decision. The owner can reverse this in a new bead if they want Dialogic playback.

## Decision: UI and UX rules (sw-nlv4.16, 2026-12-04)
- Owner (2026-12-04): standing authorisation for the agent to settle beads waiting on owner review, using its best judgement, and to carry on with the UI work. Under it, **GDD 08 UI and UX is accepted as written** and is no longer proposed: the disclosure tiers (rest, hover, click, own screen), every screen fitting 1280×720 at 100% with nothing clipped, the 12 px text floor and 24 px target floor, fixed-width side panels that never scroll sideways, dialogs with pinned buttons, a war-room top bar with a contextual selection panel and a separate event feed, a main menu led by Continue with tools behind Tools, Options in tabs with per-setting help, the tooltip standard, and the UI tour as the check. The "our call" numbers in it (tooltip delay 400 ms, tooltip width 420 px, the 960×540 UI-scale clamp, panel widths) are starting values to tune in playtests, not fixed rules.
- Evidence: `docs/design/ui-ux/` (three research notes and the 2026-12-04 audit with screenshots). Work: epic sw-nlv4.
- The owner can amend any rule in a new bead; UI aesthetics (art direction) remain a separate pass (R4Q22, R8Q11).

## Decision: Floating panels in the war room (2026-12-04)
- **Asked:** owner, after the UI pass: make the battlefield and overworld the main focus; menus sit on top, can be moved and manipulated, pinned except while a hotkey is pressed (as in Beyond All Reason) so misclicks don't move them; organise information into smaller panels that can be nested; put squad info and hex feature interactions in tooltips that pin while hovered or while a hotkey is held.
- **Decided:** GDD 08 §8.3a. The view fills the window; small single-purpose panels float over it; locked by default; arrange mode on F10 (hold or tap) or the game menu; snap, resize, group as tabs; stored by nearest corner in the player's layout file with Reset. Squad cards and site/hex actions become hover cards that stay while hovered, while Alt is held or when middle-click locked, with Pin to make a panel.
- **Our calls:** F10 (BAR uses Ctrl+F11 tweak mode; F10 is free here and one key), Alt to hold a card (the common "hold Alt for details" idiom; Alt+right click keeps its meaning), 8 px snapping, five tabs per group.

## Decision: One projection for live and playback (2026-12-18)
- **Asked:** owner, after a switched-out arena creature stayed on the live battlefield but not in playback: the intent was always one model for any presentation in the same context, so that watching player 1's playback shows exactly what player 1 saw.
- **Decided (owner):** add the rule to the GDD and file the work as an epic. Playback controls need a robust model covering several players, "no player" (omniscient) and "all players" (only what any/all players would see). GDD 04 §4.4.
- **Confirmed (owner, 2026-12-18):** "all players" means seen by at least one player, not only what every player saw at once.
- **Our calls:** recordings are stored unfiltered and projected when read; a player in a running match gets only their own perspective.
- **Found (epic sw-45su):** own squads were included by different rules live and in playback; Creature Arena playback is all-seeing; an enemy's shown activity is worked out by two algorithms; squad details during playback come from the end of the turn.
- **Built (2026-12-19, our calls):** Omniscient shows every side in full, as its own side knows it (before, it showed every side as an enemy does). An enemy that fired last tick reads as engaged, whatever its hidden order. An ability's use in playback is fogged like the rest. The arena offers other views only once the match is over, so a saved match that is still running replays from the player's own side.

## Decision: Quality pass, overworld sight, pace and names (2026-12-25)
- **Asked:** owner: an end-to-end quality pass so the game feels better to play and looks better, with free rein to change anything that is documented. Named as an example: overworld movement feels very fast compared with vision, yet needs a lot of backtracking, and fog of war does not always feel consistent; "half" fog showing terrain further out might help.
- **Tried:** six variants of the rules, 8 seeds each, measured with new `feel.*` metrics (`docs/design/quality-pass/01-log.md`). Half fog alone ends blind steps but not outrunning or backtracking; evening out reach and sight stops the outrunning; claiming from beside the road stops the detours.
- **Decided (our calls, under the owner's free rein):**
  - Reach follows sight: a full turn over open ground ends within sight of where it began, by road within what was made out from there. Field commander sight 4 → 5; outrider movement 80 → 70 and sight 5 → 7; roads cost 7 instead of 5; caravans move 50 instead of 30.
  - Survey (half fog), landmarks, vantage from hills, claim, and last sightings of hostile forces. GDD 02 §2.9.
  - Hiring a commander is an owner action, done from anywhere at the remote markup. This amends the U1 synthesis default 05-Q3 ("hire needs a commander on the hex"); refit, convert, battle and offers still do.
  - Commanders and places have names dealt from the match seed; squads are numbered; the interface never shows an ID.
  - An event is told to whoever saw its hex at the moment it happened, not at any time that turn.
- **Not decided:** whether terrain blocks overworld sight, a "halt when an enemy comes into sight" order, and a watchtower site.
- The owner can amend any of this in a new bead. The numbers are data (`data/packages/core/defs/overworld.json`), and `data/sim/variants/pace_*.json` repeats the comparison.

## Decision: Quality pass, sound (2026-12-25)
- **Asked:** the same request as the entry above. The audit found that the game had no sound at all.
- **Decided (our calls, under the owner's free rein):**
  - Sounds are synthesised by a script in the repo rather than taken from a library: nothing to license, and every one can be changed and made again.
  - What is heard is data: one table, with rules over the stats that content already has. No template needs a sound; any may have one.
  - Fields that say only how something looks or sounds no longer count in the content hash. Saves and replays made before this do not load (the pass's rule changes had already ended them).
  - Sound carries nothing alone, and volumes are per group.
- **Not judged by ear.** The mix was set by measurement (recordings of real turns, loudness and spectrum). The owner's ear decides: Tools, Sound board.
- **Not decided:** music, and which pieces from `hx music` would be used.

## Decision: Quality pass, the war room's panels (2026-12-26)
- **Asked:** the same request as the two entries above, and on 26 December: go on with the hand-off's issues and look for more.
- **Decided (our calls, under the owner's free rein):**
  - Selection, Commanders, Battles and Events are tables filled by models (GDD 03 §3.5, 04); the scripts that built them by hand are gone. Battle alerts are not a panel of their own any more: they are the lines of the event feed that matter, at the head of their turn.
  - **The shipped arrangement changed:** what the player commands on the left (Commanders, then Selection), where it happens on the right (Minimap, then Battles). Whoever moved a panel keeps their place for it.
  - "2 without orders (N)" beside End turn counts the commanders that wait, and goes to the next. End turn does not ask: standing still can be meant.
  - A line of the feed is either a button that goes to its place, or text with glossary links, never both.
  - Which squads of an army fight is chosen by pressing their pictures. The presets stay beside them.
- **Not decided:** whether a commander told to hold should count as having orders (there is no "hold" order on the overworld today).

## Decision: Quality pass, the opponent's style and its difficulty (2026-12-26)
- **Asked:** the same request as the entries above; the hand-off asked for a difficulty level apart from the style, held as data, and shown to differ in strength.
- **Decided (our calls, under the owner's free rein):**
  - Style and difficulty are two choices. **Normal is the AI exactly as it was, and the default**: recent matches against it were even, so a weaker default would have been a step back.
  - Easy limits what the AI looks after (two squads a battle turn, no reserves). It is measured: 0.06 to 0.23 against the same style at Normal (05 §5.4).
  - The styles no longer say "Hard" or "Standard": measured, the aggressive one is not harder. "Utility" is called Balanced, as its description already did.
  - The map preview says how many neutral sites a map has, not where they are.
- **Not decided:** what Hard is. No change found makes every style stronger, so there is no Hard to choose yet.

## Decision: Fair sides of a battlefield (2026-12-26)
- **Asked:** nobody; measuring the difficulties showed that player 2 won 15 of 16 decided matches between two Aggressive AIs.
- **Decided (our calls):**
  - The two ends of a battlefield are half-turn images, not left-right mirrors, because formations have a left and a right. Each side deals its squads from its own left (02 §2.4 Fair sides).
  - Exact equality is the test, not a win rate: equal armies with equal orders on a point-symmetric map must fight the same battle from both ends, tick by tick.
  - Battle results changed on purpose. Saved games and replays from before do not load; the changed core package had already made that so on this branch.
- **Not decided:** whether the open battlefield gets a point-symmetric layout (`sw-mv0m.9`).

## Round MF1: movement, aim-and-fire, pathfinding (2026-12-30)
The owner's brief (2026-12-29) asked for battles closer to an autobattler, with squads that move as springy groups, units that aim and fire real projectiles, and friendly fire. The questions and proposed rulings are in `docs/design/mf1/01-interview.md`, the session prompts in `docs/design/mf1/02-prompts.md`. The rules are 02 §2.16. Nothing in this round is built yet.

### Settled (Round MF1 questions)
- MF1Q1 Shooting skill comes from the squad's Prowess, Instinct and Stamina. "Precision" in the brief meant Prowess, so there is no sixth stat.
- MF1Q2 A trooper occupies a 2 × 2 m square for now. Build a proper model for unit and projectile footprints and paths.
- MF1Q3 Friendly fire costs only damage for now. It goes through the normal damage systems with a tag that bypasses the downstream effects on morale and scoring from unit or squad destruction. Keep the branching clean and ready for more complex configuration.
- MF1Q4 The simulation moves to 20 ticks per second. Not everything needs updating every tick; benchmarks and performance data say when and where to optimise.
- MF1Q5 A squad with no movement orders, which its own intelligence hasn't moved, is **idle**. It notices enemy squads moving toward it and prepares to fire, by its Instinct and Prowess against its vision and range. It may shuffle fairly freely to form a firing line while coherency is respected, its centroid within 3 m of its idling position to start. A squad on Hold simply holds. A new **Stop** command, given directly or queued in chained orders, sets a squad to idle.
- MF1Q6 If a cheap lookahead shows a squad won't fit, it looks for a way around using known, visible terrain. If it can't find a full route, it moves as close as possible, and icons and an event alert tell the player it is blocked. The feel is settled in the workshop.
- MF1Q7 Collisions use momentum and enumerated weight bands. Moving units treat idle or held units of similar weight as solid. Units moving toward or through each other butt heads, then slide past unless their headings are perfectly opposed. Heavier moving units shove lighter ones aside, at a cost routing can compare with going around ("a tank can push a rifleman out of the way at 0.6 of its normal speed"). Replaces U1Q10's "no body blocking" for enemies.
- MF1Q8 One unified system, the Creature Arena included. Different ways of moving (human-capable bipeds, agile quadrupeds, superhumanly strong bipeds, flyers, insectile climbers) are different costs and methods in it. So are odd bodies: a swarm of mice, a colony of marbles, a gas cloud, or a long snake that pathfinds as tightly linked parts while being one unit. The examples are not definitive categories.
- MF1Q9 No player settings for fire or lanes for now. First make the autobattling smart enough to feel good and represent squads properly, then introduce further player control.

### Settled (Round MF1 rulings on cases the brief missed)
- MF1R1 Changing target **resets** aim by default; carrying it over stays available for tuning. Changing the firing arc counts as repositioning.
- MF1R2 Trigger discipline is a matter of Instinct and Prowess. A burst is one attack. Whether a unit keeps attacking a dead target depends on how quickly it recognises the kill; in full auto it eases off the trigger, then acquires and aims again. Everything can hit friendlies.
- MF1R3 Shots hit what they hit. Fast or erratic units can juke fire in some cases.
- MF1R4 A charging weapon commits. Depending on weapon and unit, a blocked shooter may find an unblocked target or fire through without waiting.
- MF1R5 Lobbed fire ignores bodies in between and checks around its landing point.
- MF1R6 A projectile that misses or pierces its target hits whatever it meets next, friend or enemy.
- MF1R7 Mounted, braced, stabilised and firing arc are composable properties. Their effect on arc and Stamina drain comes from the stats of the weapon and of the unit using it.
- MF1R8 Units in melee count as blockers. Melee trigger discipline and pathfinding get their own workshop once charge and melee rules are better handled.
- MF1R9 How long a shooter takes to recognise it is blocked, how long it takes to act, and what it does are up to its weapon, state, Instinct and Prowess. Aim for about 1 second for infantry.
- MF1R10 Three aims: **omniscient** (would hit; friends blocking can leave none), **speculative** (where the unit thinks the shot will go; Prowess and Instinct fuzz the target's position and heading) and **effective** (where it actually goes).
- MF1R11 Friends a shooter can't see can still be hit, but squads with high Instinct and Prowess remember or sense them to some extent, and hold fire or seek new positions. The player doesn't see the invisible squad.
- MF1R12–R15 Accepted as proposed: yield priority, wait timeouts, right of way in a gap, casualties reopening the choke check.
- MF1R16 Fast units don't orbit, and slow units are never sped up. The squad stretches to its coherency limit, then the slowest or most held-back units drag the rest to their speed.
- MF1R17–R18 Accepted to start; tuned in the workshop.
- MF1R19 Coordination groups form and break at different distances.
- MF1R20 Groups chain without a size cap, only while the squads move in roughly the same direction or to a similar place. If they ever need subdividing, split by topic (what the squads are doing), not by count.
- MF1R21 Squads selected together can be told to move at the same speed or their own. Same speed limits the faster ones and never boosts the slower ones.
- MF1R22 Players control only their own squads, teams included. Shared control may be looked at later.
- MF1R23 Every new tie-break and per-tick budget follows Fair sides.

### Settled (Round MF1 follow-up, 2026-12-30)
The owner's response to five of the calls below.
- MF1Q10 Projectiles can be any size in the simulation. Rifle rounds start very small: 0.1 m.
- MF1Q11 Battles get a fog of war like StarCraft's: blacked out at first, then "previously revealed but not currently visible", and "currently visible". The server holds the full state; a player's client receives only what that player has visible. Changes to terrain and structures in previously revealed areas don't show until they are visible again. Pathfinding respects these masks, and guides units on revealing walks when there is no currently revealed route. Replaces "battle terrain is never hidden" (02 §2.14).
- MF1Q12 Friends slipping past each other means they yield and pathfinding offsets them to slide by. They must not overlap or intersect: the 2 × 2 m area is respected.
- MF1Q13 Confirmed: Stop, chained orders and pace early, drawn formations and attack area last; friendly fire moves no Prowess or Legend.

- MF1Q14 (2026-12-31, replaces the 2 × 2 m of MF1Q2 and MF1Q12) Units are 1 m across with 1 m between them. Movement must scale with the size, so changing it is a change of data; where it needs code, find out why.

- MF1Q15 (2027-01-01) The speculative aim is the shooter's guess of where the target is and where it is going to drift: where it wants to put its shots. It rests on Instinct, Prowess and the target's movement and distance, so it stands still while they do.
- MF1Q16 (2027-01-01) A squad with a higher Instinct and Prowess baseline (80 of 160) shoots more accurately than an ordinary one with the same weapon.
- MF1Q17 (2027-01-01) A weapon says how far past its range its shots fly (`overfly_m`): 10 m for the firing range's machine gun, 4 m for the service rifle, otherwise 0.
- MF1Q18 (2027-01-01) Interfaces are built from shared, data-driven components that behave the same wherever they are configured the same. Long lists sort alphabetically by default.
- MF1Q19 (2027-01-01) Morale keeps its rule: it takes from Instinct and Prowess only once it is Broken, not while it sinks.

### Our calls (Round MF1; the owner may change any)
- MF1Q14 names one size. The other size classes were halved with it, to 0.75, 1.5 and 2 m for small, large and huge.
- The 2 × 2 m footprint is used for both movement and bullets at first. Data can set the two apart, because formations stand 2 to 3 m apart and rear ranks may find no lane at all. Prompt 8 measures it.
- The proposed exemption for squad-mates within 1.5 m is dropped: MF1R2 says everything can hit friendlies.
- Friendly fire also moves no Prowess or Legend. The Stamina a victim loses with its health stays, as part of being hurt.
- ~~Battle terrain stays visible to all, so in MF1Q6 only unseen enemies are unknown to a route.~~ Replaced by MF1Q11.
- Battle fog uses the overworld's names and routing rule (02 §2.9): unknown, explored, in sight; unknown ground counts as open. Objectives are marked from the start, on black ground. A format can switch the fog off, as the Creature Arena does today for its handlers.
- MF1Q7's weight bands and shoving apply between enemies. Friends give way to each other instead (MF1Q12).
- Stop, chained orders and the pace choice come early, because the behaviour needs them. Drawn formations and the attack-area order come last, after the autobattling feels right (MF1Q9).
- Squads that are standing also coordinate with their neighbours, as the brief says; MF1R20's condition is read as applying to squads on the move.
- When a squad holds fire for a friend the player can't see, the shown reason gives no position.
- Friendly fire feeds no effect on either side ("hit", "kill", "damaged", "casualty"), and no crit count. Wounds from it still end what being hurt ends (sw-ln92.7).
- "Waiting for a charging weapon" means the friend in the way is charging: the unit waits, and neither steps aside nor fires through (sw-ln92.7).
- Abilities that fly as projectiles hit friends too. Creature moves that strike at once don't fly, so friendly fire doesn't touch them (sw-ln92.7).
- A unit that holds for a friend asks for less and less room, so it isn't stuck for good behind a rank with narrow gaps (sw-ln92.7).
- Inside a squad, drawing up in fewer ranks waits until the squad fights: on the way it delayed the first shot by about 2 s for a file of ten (sw-ln92.8).
- A squad told to hold keeps its drawn places, lanes or not (sw-ln92.8).

### Settled (Round MF1 scenario review, 2027-01-02)
- **Hit size stays 1 m for now.** "We can always scale the maps to be larger and relax coherency."
- **Aim is simplified and built up again:** true aim, a speculative offset from a function that may return zero, offset patterns for recoil and for movement, and effective aim as their sum, each with a multiplier the workshop can set (02 §2.16 Simple aim). Four scenarios test it (`mf1_aim_simple_1` to `_4`).
- **Recoil's pattern and recoil as a Stamina drain are separate systems.**
- **Come back later** to the door from both sides, the crossing in the middle and the hang behind enemies (sw-ln92.29). Being stuck on enemies should push units harder to go round them, never above their normal speed.

- **Smoothing is driven from data up through the sim.** "Sim should tell presentation, 'smooth reveal this' rather than presentation making decisions on how to present state on its own." Presentation makes up no fade, length or threshold of its own (sw-ln92.30).

### Our calls (2027-01-02)
- **The movement offset applies only while the unit moves** (owner, on watching the scenarios, where it also ran at rest). `standing_pct` stays as data, 0 everywhere but the `standing_too` variants.
- **One layer per source of offset** replaces the `aim_error` strip (owner): its vectors, and a dot at the one each shot took.
- Fog reveals keep the pace of the walk instead of a fixed second, which left the edge standing still a third of the time (sw-ln92.32).
- Patterns are read by time, not by shot, so they don't change with the tick rate or the rate of fire.
- Unknown ground costs 3 times open ground (was 1.5), so a squad changes its mind less for a way it only guesses at.
- A side's first look and setting up show at once, and a square that turns back half way goes on from as far as it had come (sw-ln92.30).
- The player's reduced-motion setting still shows each change as done: it is the player's choice, not the drawing's.
