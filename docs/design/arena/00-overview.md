# Creature Arena: overview, settled defaults and merged build order

- **Epic:** sw-l1su.
- **Brief and legal line:** `BRIEF.md`.
- **Design write-ups** (Haiku 5.5 delegates, 2026-12-01; about 53,000 words in total). Each one maps its topic onto the engine, names the gaps with file references, and sets out workshop tests and a build order.

| File | Topic |
|---|---|
| `01-formats-and-roster.md` | Formats, the roster, recalling and deploying, win conditions |
| `02-moves-and-resources.md` | Moves, area shapes, the damage formula, stat stages, move points, pools, melee |
| `03-ai-and-handler-traits.md` | Autobattler temperaments, handler traits, the three control modes, tournaments |
| `04-types-status-environment.md` | The element chart, statuses, weather, element terrain |
| `05-terrain-height-melee.md` | Moves that change the terrain, obstacles, burrowing, elevation, melee space |

## Where the write-ups disagree, and the default taken

These are the defaults that beads build on; the owner can overturn any of them.

| Topic | Write-ups | Default |
|---|---|---|
| Elements | 01: ten; 02: a five-element pentagon, then ten; 03: four, then six; 04: eleven | Start with the five-element pentagon. Grow to 04's eleven by data alone. The chart uses only the values 200, 50 and 0, so products stay exact. |
| Energy and aura | 01: Stamina and Legend; 03: Stamina and Prowess; 02: a pool registry | **Pool registry** (02 step 7). The five existing pools are its first entries. Energy is per handler and shared; momentum (aura) is per creature. No arena pool borrows a main-track pool's name. |
| Win at the turn cap | 01: value of the fainted enemies; 03: share of HP | Count of creatures still standing, then share of HP, then a draw. Simple to read; each format can choose its own rule. |
| Active and reserve | 01: per format; 03: 2 active and 4 reserve | Set per format (1v1, 2v2, 3v3 and 6v6, from a roster of 6). |
| Switching | 01: planning phase only, in v1; 03: a voluntary switch costs an arrival turn | Planning phase only. Replacing a fainted creature is free; a voluntary switch takes the landing delay in 01. |
| Turn length | 02: 30 ticks (3 s) | 30 ticks for arena formats; it's a format field. |
| AI scoring | 02 and 03: integers only for the arena controller | Integers only. The core utility AI keeps its floats until a separate bead says otherwise. |
| Stat stages | 02: integer stages with a cached effective value | As 02. This doesn't wait on sw-sepf, though sw-sepf still goes first because sweeps multiply stat reads. |
| Handler traits | 03: one per handler, with a strength dial | As 03. "Toxic Stall" is called **Venom Stall**. |
| Package | 01, 03 and 04: `data/packages/arena/` | A separate package. Core battles are unchanged until a main-track bead opts in. |
| Tunnels, barriers, Shellguard, body blocking | 05 D2 to D6 | As proposed in 05: tunnels are public; barriers block sight and do not soak shots; Shellguard absorbs every damage type; there is no body blocking. |

## Owner decisions (2026-12-01, sw-l1su.1)

1. **No damage spread.** There is no random draw and no seed-set cycle; 02's spread proposal is dropped. A move's damage depends on the creature's inherent stats and on how it is doing at that moment: pools (energy and momentum), stat stages and statuses all feed the formula through the stats and pressure systems. The forecast and inspection show each factor.
2. **Elevation is built now.**
   - It's a ruleset toggle. The main track defaults it to off for now, and core battles stay hash-equal with it off.
   - Every Creature Arena format, scenario and test runs with elevation on, in the sim and in the graphics.
   - Arena maps carry height data from the start.
3. **Runtime terrain is approved,** for the arena and for Simple War's own battles. Add or improve whatever terrain the work needs. Update or retire old tests that assume static terrain rather than working around the new behaviour.

## Engine findings worth knowing outside the arena

- **Victory with reserves:** `turn_resolution.gd` counts only squads on the field, so a side with reserves left could lose (01 G4).
- **Melee:** the sim has none; every hit is ranged fire (02 G-8).
- **AI:** `UtilityBattle` never uses abilities or reactions, gives every squad the same parameters, and scores in floats (03).
- **Runtime terrain (done, sw-l1su.5):** `BattleState` holds the overlay records and `terrain_epoch` (hashed and saved while nonzero), `BattleRoute.invalidate` drops the affected route classes, a squad whose leg a change cuts is replanned within 2 per tick, and the line-of-sight field rebuilds once per batch of changes. Tests: `tests/sim/test_terrain_overlay.gd` (T16, T17 in part). 05 G1 and G2 are closed; G1's per-sector gate rebuild is not done (whole class rebuild instead).
- **Toxic ticks (fixed, sw-l1su.6):** toxic ticked 0, 1, 2, 3, 4 rather than 1 to 5 (04 G9). A "second" accumulator now counts whole seconds before that tick's periodic effects read it. Tests: `tests/sim/test_effects_runtime.gd` (S8 and S10).
- **Checked, not a bug (sw-l1su.7):** SimMetrics credits `squad_damaged` to the attacking player, as its header says. The event's `squad` is the attacker (HealthSystem's "attacker|target" key); `target` is the damaged squad. The counter now reads `arow`/`ap`, and `test_fire_metrics.gd` pins that the damaged side gets no fire credit. The 03 G17 claim was a misreading.
- **Pool registry (done, sw-l1su.3):** `BattleRules.pool_ids` is the five SIMPL pools, then every `pool` template sorted by ID. A battle stores a registry pool only if its ruleset lists it in `pools` (in `BattleState.pool_store`, hashed and saved only when non-empty), so core battles stay hash-equal with the arena package loaded. Handler pools are one per player; a flow on any of its squads reaches it, and its ledger keys start `P<player>`. The arena's pools are `arena_energy` and `arena_momentum` (core already has an `energy` tag). Readying's pool is `activation.readying_pool`. Tests: `tests/sim/test_pool_registry.gd` (W-E1, W-E2, W-M2, W-M3).
- **Bench and roster-aware victory (done, sw-l1su.8):** `BattleSquads.slot` (declared with `declare_sparse`, so it is hashed only once a squad sets it): -1 unslotted (core), `BENCH` = 0 (alive, not active), 1 and up = a field slot. `is_active` is false for a bench squad, so it does not move, fire, see or get targeted. `check_victory` counts a side's living bench as reserves: a side with a bench creature is not out, by annihilation or by withdrawal. Withdrawn squads are never counted. G3 and G4 are closed; the workshop form of test A3 (a scenario `bench` list and a scripted faint) is not built, and the forced switch and recall are build steps 4 and 5 (sw-l1su.9 and the switch bead). Tests: `tests/sim/test_arena_bench.gd`.
- **Handler commands and forfeit (done, sw-l1su.9):** `BattleSession.submit_handler` takes `switch` and `forfeit` commands, checked by `HandlerCommands` (one switch per turn; forfeit not counted against it; a forfeit needs a two-sided battle). The turn's list is held to the end of Execute (saved and replayed). Reveal logs each command as a `handler_command` event. A forfeit ends the battle at the end of its turn, reason `forfeit` (a draw if both forfeit), and drops a same-turn switch. A switch is validated and held as `pending` until sw-l1su.10 executes it. G14 and G15 are closed. Tests: `tests/sim/test_arena_handler.gd` (B5, the second-switch refusal). The format data's `handler_commands` and `victory.forfeit` are not read yet (formats are not compiled into battles).
- **Switching, v1 approximation (done, sw-l1su.10):** a `switch` is checked when given (`BattleSwitch.refusal`, the 01 §2.7 reasons as the command's error text) and executed at Reveal after the orders (`BattleSession._reveal_switches`). The recall is at the start of the turn, not tick 0; the incoming creature lands for deploy + landing ticks (50): it cannot act or fire, and takes `landing_damage_pct` (125) of damage over the last 20 (`BattleSquads.act_tick`, `bonus_tick`, `switched_turn`, sparse, hashed only once set). The recall lock is `switched_turn` and `recall_lock_turns`. A scenario's `format` supplies the switch block (`BattleRules._compile_format`); no format gives the 01 §2.11 defaults. Landing gates firing and engaging, not reactions or abilities (a gap). Tests: `tests/sim/test_arena_switch.gd`; workshop A1 in `data/sim/workshop/arena_switch_landing.json`. Tick-exact entry is step 8 (G6).
- **Preview, picks, leads and reveal on use (done, sw-l1su.11):** a creature template with a `unit` compiles into a one-unit squad (`ArenaCreatures`), appended after every core squad and unit so no core index moves (core battles hash as before with the arena package loaded; `test_core_battles_stay_hash_equal`). Until moves run in the sim (sw-l1su.16) the creature borrows that unit's movement, defence and weapon; its hp and Value are its own, and the weapon stands for its first damaging move (its "strike"). A scenario's `teams` (one team sheet per side, its side lists no squads) fill the sides (G1). Such a battle opens in a preview (`BattleState.previewing`, phase `PREVIEW`, clock not started): every creature waits on the bench; `BattleSession.submit_picks` takes `{lead, roster?}`, checked by `ArenaPreview.pick_error` (a refused pick clears the last one); the preview ends when both are ready or the format's `preview.timer_s` runs out on logged `advance` input (time past it is not carried into Turn 1). A handler with no valid pick gets the roster-order default, logged as `preview_default` (a replay derives it again). Leads go to the format stands (side 1 as written, other sides the half-turn; the side's facing, not the stand's `facing`); the rest of the roster is benched, creatures picked out are withdrawn. Disclosure (G2): `observe` carries `teams` cards: names, elements, Value and team size for everyone; stats and unrevealed moves only for the owner. A move is revealed the first time it is used (`BattleState.revealed_moves`, hashed and saved only when set; `move_revealed` event); for now a creature uses its strike when it fires. Team sheets come only from the scenario: a saved player team passed in at battle start is not built. Tests: `tests/sim/test_arena_preview.gd` (B1, B2, B3).
- **Forced switches and faint timers (done, sw-l1su.12; arena 01 §2.8, step 7):** a switch into a field slot that a faint emptied is forced (`BattleSwitch.is_forced_slot`): it recalls nothing, skips the recall lock and landing, and does not count against `per_turn`. `HandlerCommands.check` refuses one bench creature sent in twice in a turn (`already sent in this turn`). While a side has a forced slot, its Planning is capped at the format's `forced_timer_s` (30 s) by a per-player cap on `PulseClock` (`set_planning_cap`, saved with the clock). Decision: the cap covers the whole Planning of that side, orders included, because the clock has one Planning phase per player; a separate choice timer would need a clock change. A forced slot still open when Planning ends (timeout, or readying without a choice) takes the roster-order default at Reveal (`BattleSession._fill_forced_defaults`), logged as `forced_default` (a replay derives it again) and marked `default` on the `handler_command` event. Mutual and double faints are covered; a faint with no bench leaves no prompt. Tests: `tests/sim/test_arena_forced.gd` (A8, A9, A12 and the edges). Not built: the workshop forms of A8, A9 and A12 (the workshop runner has no Planning, timer or default path, and no scripted faint), and the prompt and banner (sw-l1su.38).
- **Strike op and damage formula (done, sw-l1su.16; build step 3):** `ArenaFormula` (pure integers, Q16 steps, round half up) and the `strike` effect op (`ArenaStrike`, queued through `Health.queue`). The op takes power, element (a damage_type tag) and accuracy_pm inline; reading them from the owning move waits for the move runs bead. Stats are the creature template's `attack` and `defence` (default 100). The accuracy accumulator is `acc_hit`, and every sixteenth landed hit is a crit (`hits`). Chart values are percent (200 is a double) and are read as permille times 10. No spread (owner): W-F8 is a no-spread check. Not yet in: stage columns (W-F5 and W-F6 are formula-level, sw-l1su.18), the momentum and pool modulation the owner asked for, and the forecast and trace factors. Tests: `tests/sim/test_arena_strike.gd`.
- **Workshop:** it loaded only the core and rules-fixture packages (02 G-14). Done in sw-l1su.2: `arena` is a workshop package, and `WorkshopScenario.PACKAGE_NEEDS` loads core beside it.

## Merged build order

The beads under sw-l1su follow this order, and their dependencies enforce it:

- **Phase 0, foundations:** the package, schema kinds and workshop mapping; the pool registry; the integer scorer; terrain overlays and route invalidation; checking the two possible bugs.
- **Phase 1, formats:** the bench and roster-aware victory; the handler command channel; switching; preview; forced switches; entry at a tick; win conditions.
- **Phase 2, moves:** area shapes; the strike op; the element matchup step; stat stages; move points and loadouts; melee contact.
- **Phase 3, status and environment:** status bundles; exclusive statuses and locks; weather; element terrain overlays.
- **Phase 4, terrain moves:** boulders and demolition; barriers; Shellguard; burrowing and tunnels; hazards; elevation and how it's shown.
- **Phase 5, AI:** temperaments and abilities in the scorer; the handler trait layer; mixing direct orders with the AI; switching and targeting AI; metrics and tournaments.
- **Phase 6, presentation:** targeting indicators; slot cards and recall effects; status, weather and matchup forecast chips.
- **Phase 7, main-track payoff:** commander traits, and weather and terrain in story battles.
