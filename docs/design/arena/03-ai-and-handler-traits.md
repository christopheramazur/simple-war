# Creature Arena 03: autobattler behaviour, handler traits and control modes

**Status:** proposed (side project, not a release). Awaiting owner review.
**Read with:** `BRIEF.md` in this folder. Engine references are to this Simple War checkout.
**Scope:** how creatures choose their own actions, how a handler's traits bias those choices, how direct orders blend with both, and how to test it with the workshop and the harness.

---

## 0. Summary

- A creature is a one-unit squad. A handler is a commander with no fighting squad of its own.
- There are three control modes on one decision process:
  1. **Autobattler:** each creature scores its own legal actions with its **temperament** (a creature-level weight set and movement rules).
  2. **Handler-assisted:** the same scoring, with the handler's **trait** multiplying some weights on every creature it fields. A strength dial (0 to 150%) sets how hard the trait pulls.
  3. **Direct:** the player orders chosen creatures. Everything else uses mode 2, or mode 1 when no trait is set.
- Every decision is an integer weighted sum over a closed list of **considerations** (0 to 1000 each). Weights, gates and trait multipliers are data. Ties go to the first candidate in a fixed list, so the same inputs give the same orders.
- The design reuses the utility AI (`UtilityBattle`), the profile mask format (`ProfileController`), the fire policies (`TargetPolicy`) and the effect language (bundles, hooks, stacking). It needs a per-creature scope, abilities in the AI, switching, a few selectors and two observation fields. Section 4 lists 21 gaps.
- Eight handler traits are worked through in section 5 with data, a visible tell, workshop gates, harness metrics and expected ranges.
- Tests have three layers: workshop gates (mechanics, pass or fail), harness metrics per trait, and AI-vs-AI tournaments (balance, with counter predictions that may be wrong).
- The build order has 22 steps. Steps 1 to 4 need no simulation change.

**Naming decision:** the brief's "Toxic Stall" is renamed **Venom Stall**. It keeps the idea in our own element vocabulary, and the old term is too close to a known franchise's strategy name.

---

## 1. What the player sees and does

### 1.1 Before the battle

- **Team:** 2 creatures are active on the field. Up to 4 more wait in reserve. A reserve creature is not visible to the enemy until it enters.
- **Trait:** one handler trait, or none. It is locked when the battle starts.
- **Assist strength:** 0 to 150%, default 100%. It only matters when a trait is set.
- **Placement:** the existing deployment step (`BattleDeploy`), or the automatic places.

The Skirmish screen shows the handler's trait as a profile card, as it already shows the shipped AI profiles (`profile_card_mock`).

### 1.2 During the battle

Each turn runs the usual planning, reveal, execute and resolve. In planning the player sees:

- each creature's **control badge**: `AUTO`, `ASSIST` or `ORDERED`;
- for each active creature: HP, element, stamina and prowess bands, ability cooldowns in turns, and status stacks;
- for each seen enemy active creature: element, position, public activity and HP (gap G12);
- the enemy reserve count, as a number only (gap G13);
- the orders as ghosts, from the existing intent forecast.

The player can order any creature (move, attack, attack-move, hold, fall back, use an ability, or switch it for a reserve), or leave it to the AI. Assist strength cannot change mid-battle.

### 1.3 The three modes from the player's side

| | Autobattler | Handler-assisted | Direct |
|---|---|---|---|
| What decides a creature's action | Its temperament | Temperament, pulled by the handler trait | The player's order; otherwise mode 2 or 1 |
| Player input each turn | None | None (trait set before battle) | Orders for any creature, any turn |
| Standing trait rules | Off | On | Off for creatures ordered this turn |
| The player's real lever | Team and placement | Team, placement, trait, strength | Every order |

Direct control does not turn the AI off. It only decides which creatures the AI speaks for.

### 1.4 Watching the AI

Each AI order shows its top two considerations with their numbers, for example "Attacks Brinehorn: 3.5 of 15 HP; Ember is weak to Tide." Nothing is described with words like "soon" or "recently" (the GDD 02 §2.13 text rule).

---

## 2. The rules

Numbers are starting points. Every one is data.

### 2.1 Creatures and handlers

1. A **creature** is a squad with one unit. The unit template gives HP, size class, defence (with element resistances), movement and one basic weapon. The squad template gives abilities, element, temperament and behaviours.
2. A **handler** is a commander. Its own squad is empty in the arena (decision D1), so the utility AI's leader rules do not apply.
3. A handler fields up to 6 creatures (`army_cap` 6). Two are active. Each creature has one basic attack and up to three abilities.
4. Creature HP is 10 to 18 (start value 14). Each creature has one element (section 3.2), one temperament (section 5.1), and an optional fire policy (the existing per-squad `fire_policy`).
5. A handler trait applies to every creature the handler fields.

### 2.2 The turn

1. A turn is 100 ticks, 10 seconds at 10 ticks per second (the `standard` ruleset).
2. The battle cap is **12 turns**. At the cap, the side with more creature HP left, as a share of its starting HP, wins. Equal shares are a draw. This differs from the fitness rule in `data/sim/criteria.json`, where a turn-limit draw scores as a loss for both sides (decision D10).
3. Each creature gets at most one order. Each active slot may instead get one switch order.
4. Orders are checked at reveal by `BattleOrders.validate`, the same check human orders get.
5. **Faint replacement is automatic.** A defeated active creature is replaced at the start of the next turn by the strongest living reserve (by HP share, then lowest ID). This is the existing reinforcement rule with a battleforce cap of 2.
6. A **voluntary switch** is a switch order (rule 2.6), not a replacement.

### 2.3 Control modes, exactly

For each creature, at planning, the action is chosen in this order:

1. **Direct.** If the player ordered it this turn, that order is used. If the order fails validation, the creature falls to rule 2 for the turn.
2. **Assisted.** Otherwise, if the handler has a trait and strength above 0, the creature is scored with the trait's multipliers scaled by strength (section 2.4, step 3).
3. **Autobattler.** Otherwise the creature is scored with its temperament alone.

Trait rules (hooks, section 3.7) are switched off for a creature ordered this turn (D6). Direct orders are free in version 1. An order commits the creature, and the enemy's forecast can see committed orders at reveal (GDD 02 §2.2).

### 2.4 How a creature chooses

The decision runs once per creature per planning phase. It has no lookahead.

**Step 1. Candidate list.** Built in this canonical order, and every candidate is legal when built:

1. `hold`
2. `attack(t)` for each seen enemy squad `t`, by squad ID ascending
3. `ability(a, t)` for each ability that is ready (cooldown ended, charges left), affordable (rule 2.5), and in range of `t`, in ability order then target ID
4. `fall_back`
5. `switch(r)` for each reserve `r` the handler can send (rule 2.6), by reserve ID ascending
6. `shield_move(ally)` for Protective creatures (section 5.2.8)

**Step 2. Considerations.** Each candidate gets a value 0 to 1000 for each consideration in section 3.5, or 0 where the consideration does not apply.

**Step 3. Effective weight.** For creature weight `i`:

```
W_i = temperament_weight_i  x  trait_mult_i'  x  gate_i(state)      (permille)
trait_mult_i' = 1000 + (trait_mult_i - 1000) x strength / 100
```

Each factor product is divided by 1000 and rounded half up. With no trait, `trait_mult_i'` is 1000. With no gate, the gate is 1000.

**Step 4. Raw score.** `raw(o) = sum over i of (W_i / 1000) x C_i(o)`. The normalised score divides by `sum of W_i / 1000`, which is the same for every candidate of one creature. So it does not change the choice.

**Step 5. Distance.** Attacks and moves are multiplied by `1000 / (1000 + 3 x d / reach)`, as `UtilityBattle._gain` does.

**Step 6. Choose.** A later candidate replaces the best only if strictly better. So the earliest candidate in step 1's order wins a tie.

**Step 7. Stickiness.** The last choice gets a 10% bonus, so it does not flip between near-equal options. This needs decision memory (gap G15).

**Worked example.** Cindermole (Bold, Ember, HP 14/14, stamina 100) faces Brinehorn (Tide, HP 15/15). Cinder Burst (6 damage, 3-turn cooldown, 20 stamina) is cooling on turn 1 and ready on turn 2.

- Ember Jet does 2 damage at accuracy 0.7, 2.5 shots a turn, so 3.5 expected per turn. `damage_share` = 3.5 / 15 = 233.
- Brinehorn's Brine Jet does 5 every 2 turns. Cindermole is weak to Tide, so each cast does 6.7, or 3.3 a turn. So `safety` = 1000 - (3.3 / 14 x 1000) = 762.
- Ember is weak to Tide, so `matchup` = 0 for the attack.
- Cinder Burst will be ready next turn, so the hold candidate's `wait` = 400 (6 damage on 15 HP).
- Bold's weights: `damage_share` 900, `safety` 300, `wait` 500, `resource_left` 150.

Turn 1 raw scores (before the distance factor):

| Candidate | damage_share | safety | wait | resource_left | Raw sum |
|---|---|---|---|---|---|
| attack (Ember Jet) | 209.7 | 228.6 | 0 | 150 | **588.3** |
| hold | 0 | 228.6 | 200.0 | 150 | 578.6 |

Turn 2, with Cinder Burst ready:

| Candidate | damage_share | safety | wait | resource_left | Raw sum |
|---|---|---|---|---|---|
| ability (Cinder Burst) | 360.0 | 228.6 | 0 | 120 | **708.6** |
| attack (Ember Jet) | 209.7 | 228.6 | 0 | 150 | 588.3 |
| hold | 0 | 228.6 | 0 | 150 | 378.6 |

The turn 1 margin is small (588 against 579), which is where stickiness and fuzz matter.

### 2.5 Move choice: cooldowns and resources

1. **Readiness.** An ability is offered only when its cooldown has ended and it has charges left. The engine checks the same at execute start (`Abilities.validate_use`), so the AI never offers one that will fail.
2. **Affordability.** An ability costs stamina (the energy stand-in) or prowess (the aura stand-in, decision D3). The AI offers it only if the pool stays at or above the Fraying top, 39%, after paying. A creature with the `spender` tag may go to 15%, the Broken line.
3. **Resource consideration.** `resource_left` is the pool percentage left after the candidate's costs, scaled to 1000. Frugal temperaments weight it high.
4. **Waiting.** While an ability is cooling and will be ready within one turn, hold and cheaper candidates get that ability's value as `wait`. A creature does not throw away its turn on a weak attack when its big ability is one turn away.
5. **Prowess cost.** Prowess also drives fire distribution (GDD 02 §2.8). A creature that casts spreads its shots worse. This is intended. Gate W4 measures it.

### 2.6 Switch decisions

1. **Options.** Each slot can switch to any living reserve, once per turn. A slot that switched in the last 2 turns cannot switch again (switch sickness).
2. **Timing.** At execute start the outgoing creature leaves with the `WITHDRAWING` activity. It is not defeated and does not count as a loss. The incoming creature enters at the outgoing creature's anchor on the same tick, under the **arrival lock** for one turn: it cannot attack or use abilities, but it can be hit. Its cooldowns are set to at least one turn.
3. **Considerations.** `switch_gain` (incoming matchup against the predicted enemy active, minus outgoing matchup, rescaled with 500 neutral; section 2.8), `safety` of the slot after the switch, `escape` (1000 if the outgoing creature is in reach of more damage than the incoming one would take), `recover` (the incoming creature's HP share when the outgoing one is badly hurt), and `resource_left`.
4. **Cost.** The arrival lock makes the switch cost real. The temperament weights decide whether it is worth it. Hold is listed first, so a switch never ties with it.
5. **Hooks.** A trait rule can raise a switch's weight. It cannot force a switch.

### 2.7 Target choice and element matchups

Matchups enter in two places.

1. **Candidate score.** `matchup` is 1000 when the target is weak to my element, 0 when I am weak to its element, and 500 otherwise. Weakness is a negative `defense.resist_pct` (section 3.2).
2. **Fire distribution.** When a creature attack-moves and has several enemies in reach, `TargetPolicy` chooses each volley's victim. Its `focus` and `prowess` policies rank by `DamagePipeline.preview`, which already includes resistances. So the engine already favours the target the creature is strong against. Nothing extra is needed.

### 2.8 Reading the opponent

The AI reads the enemy only through the battle observation (`BattleSession.observe_state`), so the rule binds the AI and the player alike. It keeps a small public read per enemy handler, rebuilt each planning phase:

1. **Active elements.** Each enemy active creature's element (public).
2. **Observed switches.** Each enemy slot change, recorded with the matchup the outgoing creature had then.
3. **Switch propensity.** Switches made at a matchup disadvantage divided by the turns spent at one. Prior 300 per 1000 for the first 3 observations, then the observed value.
4. **Prediction.** If an enemy active creature is at a disadvantage against one of mine, its predicted replacement is an **unknown reserve** with the average element seen so far (uniform when none is seen). The UI labels it as a prediction, with its number.

The prediction is a prior, and it only changes `switch_gain`. All of it is integer counting. A full forecast (`Reactions.forecast_run`, one scratch turn) is too costly per candidate, so it is reserved for an optional decision between two switch candidates (step 15).

### 2.9 Determinism and ties

1. **Integers only.** Weights, multipliers, gates, considerations and scores are permille or whole numbers. The one division is the rounded one in step 3. Rounding is half up.
2. **Fixed candidate order** (section 2.4, step 1), then **strict replacement**, so ties go to the earliest.
3. **Stickiness and switch sickness** are saved decision memory (G15).
4. **Fuzz** is integer: `score += next_below(2F + 1) - F` on the permille scale, from a seeded `SimRng`. The default `F` is 0. The AI factory's fuzz uses floats, which the arena does not (G3).
5. **No hidden state.** The scorer reads only the observation and its own memory.

### 2.10 Starting numbers

| Quantity | Start value | Note |
|---|---|---|
| Turn | 100 ticks (10 s) | `standard` ruleset |
| Battle cap | 12 turns | arena scenario |
| Active slots | 2 | battleforce cap 2 |
| Reserve | up to 4 | army cap 6 |
| Creature HP | 14 (10 to 18) | unit `hp` |
| Basic attack | damage 2, accuracy 700, cooldown 40 ticks, range 25 m, magazine 60, reload 20 ticks | 3.5 expected per turn uncontested |
| Ability cooldown | 2 to 3 turns | `cooldown_s` 20 to 30 |
| Ability cost | 10 to 25 points | pool capacity 100 assumed, to confirm |
| Venom | 1 damage every 2 s, 20 s, max 3 stacks | 1.5 a second at 3 stacks |
| Weakness | resist -33 | the whole matchup table |
| Fall back | 70% HP lost (Bold), 20 m away | `BattleOrders.FALL_BACK_DISTANCE` |
| Switch sickness | 2 turns | per slot |
| Arrival lock | 1 turn | no attack or ability |
| Stickiness | 10% | step 7 |
| Distance factor | 3000 permille | `1 + 3d/reach` |

---

## 3. The data

Content is JSON in the package format. The arena gets its own package, `data/packages/arena/`, so its element tags and creatures never load into core (decision D2). Shapes follow `humanity.json`, `effects.json` and `profiles.json`. Key names marked "to confirm" must be checked against `DataSchema` in step 1.

### 3.1 Package

```json
{"id": "arena", "name": "Creature Arena (side project)", "requires": ["core"],
 "files": ["defs/elements.json", "defs/creatures.json", "defs/abilities.json",
           "defs/temperaments.json", "defs/handler_traits.json", "defs/profiles.json",
           "defs/scenarios.json", "defs/terrain.json"]}
```

### 3.2 Elements and matchups

Elements are damage types. `DataSchema` builds the damage type list from tags flagged `damage_type`, so the arena adds its own tags. The four MVP elements are Ember, Bloom, Tide and Stone; Venom and Gale come later.

```json
{"templates": [
  {"id": "ember", "kind": "tag", "values": {"name": "Ember", "damage_type": true}},
  {"id": "bloom", "kind": "tag", "values": {"name": "Bloom", "damage_type": true}},
  {"id": "tide",  "kind": "tag", "values": {"name": "Tide",  "damage_type": true}},
  {"id": "stone", "kind": "tag", "values": {"name": "Stone", "damage_type": true}},
  {"id": "cinder_hide", "kind": "defense", "values": {"resist_pct": {"tide": -33}}},
  {"id": "moss_hide",   "kind": "defense", "values": {"resist_pct": {"ember": -33}}},
  {"id": "brine_hide",  "kind": "defense", "values": {"resist_pct": {"bloom": -33}}},
  {"id": "stone_hide",  "kind": "defense", "values": {"resist_pct": {}}}
]}
```

The matchup is a three-cycle with Stone neutral: Ember beats Bloom, Bloom beats Tide, Tide beats Ember. A weakness is a negative resistance. `DamagePipeline._mitigate` computes `d - round(d x res / 100)`, so -33 is a 33% increase. The schema has no lower bound on `resist_pct`, so a negative value should be legal. Confirm in the step 5 test.

### 3.3 Creatures

```json
{"templates": [
  {"id": "ember_jet", "kind": "weapon", "values": {
    "name": "Ember jet", "range": 25, "damage_type": "ember", "magazine": 60, "reload_ticks": 20,
    "modes": {"jet": {"shots": 1, "cooldown_ticks": 40, "accuracy": "0.7", "damage": 2}}}},
  {"id": "cindermole_unit", "kind": "unit", "values": {
    "name": "Cindermole", "hp": 14, "size_class": "small", "defense": "cinder_hide",
    "movement": "foot", "weapon": "ember_jet"}},
  {"id": "cindermole", "kind": "squad", "values": {
    "name": "Cindermole", "element": "ember", "members": {"cindermole_unit": 1},
    "abilities": ["cinder_burst", "mend_pulse"],
    "temperament": "temper_bold", "tags": ["creature", "ember"]}},

  {"id": "brinehorn_unit", "kind": "unit", "values": {
    "name": "Brinehorn", "hp": 15, "size_class": "medium", "defense": "brine_hide",
    "movement": "foot", "weapon": "brine_jet"}},
  {"id": "brinehorn", "kind": "squad", "values": {
    "name": "Brinehorn", "element": "tide", "members": {"brinehorn_unit": 1},
    "abilities": ["brine_jet_ability"], "temperament": "temper_wary", "tags": ["creature", "tide"]}}
]}
```

The names are ours. Mossbeak (Bloom, HP 16) and Shellguard (Stone, HP 18) follow the same shape. The brief's other examples (Sludgemoth, Gustfin) come in steps 7 and 17.

### 3.4 Abilities and statuses

An ability is a bundle plus an activation (GDD 02 §2.13).

```json
{"templates": [
  {"id": "cinder_burst", "kind": "ability", "values": {
    "name": "Cinder Burst", "bundle": "cinder_burst_hit",
    "activation": {"range_m": 20, "cooldown_s": 30, "charges": 0, "costs": {"stamina": 20}}}},
  {"id": "cinder_burst_hit", "kind": "bundle", "values": {
    "name": "Cinder Burst", "tags": ["attack"],
    "effects": [{"op": "damage", "damage_type": "ember", "amount": 6, "target": {"select": "other"}}]}},

  {"id": "brine_jet_ability", "kind": "ability", "values": {
    "name": "Brine Jet", "bundle": "brine_jet_hit",
    "activation": {"range_m": 25, "cooldown_s": 20, "costs": {"stamina": 12}}}},
  {"id": "brine_jet_hit", "kind": "bundle", "values": {
    "name": "Brine Jet", "tags": ["attack"],
    "effects": [{"op": "damage", "damage_type": "tide", "amount": 5, "target": {"select": "other"}}]}},

  {"id": "mend_pulse", "kind": "ability", "values": {
    "name": "Mend Pulse", "bundle": "mend_pulse_heal",
    "activation": {"range_m": 0, "cooldown_s": 30, "costs": {"prowess": 25}}}},
  {"id": "mend_pulse_heal", "kind": "bundle", "values": {
    "name": "Mend Pulse", "tags": ["recover"],
    "effects": [{"op": "heal", "amount": 4, "target": {"select": "self"}}]}},

  {"id": "venom", "kind": "bundle", "values": {
    "name": "Venom", "tags": ["debuff", "status", "venom"],
    "duration": {"seconds": 20},
    "stacking": {"policy": "stack", "max_stacks": 3},
    "effects": [{"op": "damage", "damage_type": "venom", "amount": 1, "when": "every", "every_s": 2}]}},

  {"id": "stone_screen", "kind": "bundle", "values": {
    "name": "Stone screen", "tags": ["aura", "buff"],
    "duration": {"turns": 2},
    "effects": [{"op": "modify", "stat": "defense.resist_pct.kinetic", "mod": "flat", "amount": 25,
                 "target": {"select": "allies", "within": 12}}]}},

  {"id": "shell_bulwark", "kind": "bundle", "values": {
    "name": "Shell bulwark", "tags": ["buff", "protect"],
    "duration": {"turns": 2},
    "effects": [{"op": "modify", "stat": "defense.flat", "mod": "flat", "amount": 1,
                 "target": {"select": "allies", "within": 12}}]}}
]}
```

- `venom` copies the shape of `bleeding` in `effects.json`. Each stack deals 1 damage every 2 s for 20 s, so 10 per stack. Three stacks deal 1.5 a second.
- Selectors here (`self`, `other`, `allies within N`) exist. A "lowest-HP ally" selector does not (G7).
- The four MVP creatures' abilities: Cindermole (Cinder Burst, Mend Pulse), Mossbeak (Spore Lash, Shell Bulwark), Brinehorn (Brine Jet), Shellguard (Stone Screen, Shell Bulwark). Sludgemoth (Sludge Spit, Venom) and Gustfin (Gale Call, weather) are added later.

### 3.5 Considerations and gates (closed vocabulary)

Every candidate is scored on this list. It is engine-provided and closed, as the effect vocabulary is (GDD 02 §2.13). Weights per consideration are data.

| Consideration | Range | Measures | Applies to |
|---|---|---|---|
| `damage_share` | 0 to 1000 | expected effective damage (preview) / target's remaining HP, capped | attack, damaging ability |
| `kill` | 0 or 1000 | 1000 when expected damage is at least remaining HP | attack, damaging ability |
| `matchup` | 0, 500, 1000 | 1000 target weak to me; 0 I am weak to it; else 500 | attack, damaging ability |
| `safety` | 0 to 1000 | 1000 minus expected damage taken next turn, as a share of my HP | every candidate |
| `wait` | 0 to 1000 | best value of a cooling ability ready within one turn | hold, cheaper candidates |
| `status` | 0 or 1000 | 1000 when the status adds a stack below the max | status ability |
| `protect` | 0 to 1000 | lowest ally's missing HP share, when in reach of a shield or screen | shield, screen, shield move |
| `recover` | 0 to 1000 | my missing HP share | heal, healthier switch |
| `resource_left` | 0 to 1000 | pool percentage left after costs | every candidate |
| `escape` | 0 or 1000 | 1000 when the move takes me out of more damage than I would take | fall back, switch |
| `switch_gain` | 0 to 1000 | incoming vs outgoing matchup against the predicted enemy, 500 neutral | switch |
| `weather_fit` | 0 to 1000 | my creatures helped by weather minus the enemy's, 500 neutral | weather ability |
| `stay` | 0 or 1000 | 1000 when the candidate keeps the creature in its anchor radius | hold, attack, shield move |

Gates use the piecewise-linear form of the AI factory's gates (`data/sim/fitness/default.json`). New condition names are needed (step 2): `own_hp_pct`, `target_hp_pct`, `ally_low_pct`, `stamina_pct`, `prowess_pct`, `weather_fit`.

### 3.6 Temperaments

A temperament is a creature's built-in behaviour profile. It is the autobattler mode.

```json
{"templates": [
  {"id": "temper_bold", "kind": "temperament", "values": {
    "name": "Bold",
    "weights": {"damage_share": 900, "kill": 700, "matchup": 400, "safety": 300,
                "wait": 500, "protect": 100, "resource_left": 150},
    "gates": [
      {"consideration": "kill", "condition": "target_hp_pct", "points": [[0, 1500], [50, 1000], [100, 600]]},
      {"consideration": "safety", "condition": "own_hp_pct", "points": [[0, 1800], [50, 1000], [100, 600]]}],
    "params": {"fall_back_pct": 70, "run": true, "fire_policy": "nearest", "leaders": false},
    "behaviours": {"attack_move": "line_attack_move", "attack": "line_attack"}}},

  {"id": "temper_stalker", "kind": "temperament", "values": {
    "name": "Stalker",
    "weights": {"damage_share": 700, "safety": 800, "matchup": 500, "stay": 300, "resource_left": 200},
    "params": {"fall_back_pct": 50, "run": false, "fire_policy": "focus", "leaders": false},
    "behaviours": {"attack_move": "stalker_attack_move", "attack": "stalker_attack"}}}
]}
```

The `behaviours` are the existing squad components (GDD 02 §2.15): `keep_distance`, `leash`, `firing_position`, `stand_while`, `fire_on_move`. A Stalker uses `keep_distance` (min 12 m, max 30 m). The MVP set is Bold, Wary (safety high, falls back at 35%), Stalker and Steadfast (stay high, falls back at 90%).

### 3.7 Handler traits

A trait changes weights for every creature the handler fields, and can set parameters, stat changes and closed-vocabulary rules.

```json
{"templates": [
  {"id": "trait_aggressive", "kind": "handler_trait", "values": {
    "name": "Aggressive", "text": "Presses the attack and accepts losses. Falls back late.",
    "mult": {"damage_share": 1500, "kill": 1200, "safety": 500, "stay": 500},
    "params": {"fall_back_pct": 60, "run": true}}},

  {"id": "trait_venom_stall", "kind": "handler_trait", "values": {
    "name": "Venom Stall", "text": "Puts Venom on enemies and keeps its own creatures at range. Heals and shields when hurt.",
    "mult": {"status": 2000, "recover": 1500, "protect": 1500, "damage_share": 600, "safety": 1200, "stay": 900},
    "params": {"fall_back_pct": 45, "run": false}}},

  {"id": "trait_hit_and_run", "kind": "handler_trait", "values": {
    "name": "Hit-and-Run", "text": "After a hit, the creature falls back. The handler swaps it out when a reserve is ready.",
    "mult": {"switch_gain": 2000, "escape": 1500, "damage_share": 800, "safety": 1100},
    "params": {"fall_back_pct": 80},
    "rules": [{"when": "hit", "op": "order", "order": "fall_back", "cooldown_s": 10,
               "target": {"select": "self"}}]}},

  {"id": "trait_fortress", "kind": "handler_trait", "values": {
    "name": "Fortress", "text": "Holds ground behind screens. Falls back late and not far.",
    "mult": {"stay": 2000, "protect": 1500, "safety": 1300, "damage_share": 700},
    "params": {"fall_back_pct": 40, "run": false, "leash_m": 8}}},

  {"id": "trait_weather_setter", "kind": "handler_trait", "values": {
    "name": "Weather Setter", "text": "Sets a weather that favours its own element, and presses while it lasts.",
    "mult": {"weather_fit": 2000, "damage_share": 800}}},

  {"id": "trait_glass_cannon", "kind": "handler_trait", "values": {
    "name": "Glass Cannon", "text": "Every creature hits harder and has less HP. It never falls back.",
    "mult": {"damage_share": 1400, "kill": 1400, "safety": 400},
    "params": {"fall_back_pct": 101},
    "stats": [{"stat": "unit.hp", "mod": "increased", "amount": -40},
              {"stat": "weapon.modes.*.damage", "mod": "more", "amount": 40}]}},

  {"id": "trait_opportunist", "kind": "handler_trait", "values": {
    "name": "Opportunist", "text": "Focuses the weakest enemy in reach and finishes it.",
    "mult": {"kill": 1600, "damage_share": 800, "matchup": 1200},
    "params": {"fire_policy": "focus", "fall_back_pct": 60}}},

  {"id": "trait_protective", "kind": "handler_trait", "values": {
    "name": "Protective", "text": "Shields the lowest ally in reach and stands between it and the nearest enemy.",
    "mult": {"protect": 2000, "stay": 700, "damage_share": 700, "safety": 900},
    "params": {"fall_back_pct": 50}}}
]}
```

Field rules:

- `mult` is a permille multiplier per consideration (1000 means no change).
- `params` overrides temperament parameters. The trait is the handler's choice, so it wins.
- `stats` uses the `modify` op with `increased`, `more` or `flat`. It applies once, at placement.
- `rules` uses only the existing `HOOK_EVENTS` (`attack`, `hit`, `damaged`, `kill`, `casualty`) and `order` takes `hold`, `fall_back` or `attack` (`DataSchema.ORDERS`). A `withdraw` order is gap G6.
- Each trait is also a bundle with a permanent duration and `tags: ["trait"]`, like `hardy` in `effects.json`, so rules text and stacking are reused.

Weather (Gale Call and the Weather Setter's weather) is a battle-scoped record (G9), not a bundle. Its effect uses a `when_element` filter on `modify`, a new field (G9).

### 3.8 Controller profile and variant

```json
{"templates": [
  {"id": "arena_profile_aggressive", "kind": "controller_profile", "values": {
    "name": "Aggressive handler", "handler_trait": "trait_aggressive", "assist": 100,
    "team": {"active": ["cindermole", "brinehorn"], "reserve": ["mossbeak", "shellguard"]},
    "battle": {"process": "creature"}, "deploy": {"process": "role"}}}
]}
```

```json
{"name": "arena_aggressive_vs_venom_stall",
 "text": "Aggressive handler (player 1) against Venom Stall (player 2), arena field.",
 "controllers": {"1": {"profile": "arena_profile_aggressive"},
                 "2": {"profile": "arena_profile_venom_stall"}}}
```

The `team` key is new (G19). Variants can patch stats and pick profiles today, but not armies.

---

## 4. Engine mapping and gaps

### 4.1 Mapping

| Arena idea | Existing piece | File | Note |
|---|---|---|---|
| Creature | one-unit squad | `humanity.json`, `battle_squads.gd` | no change |
| Handler | commander with no own squad | `overworld.json`, `profile_controller.gd` | `leaders` off (D1) |
| Active slots, reserve | battleforce cap, reinforcements | `profile_controller.gd` `reinforcements`, `battle_deploy.gd` | cap 2 |
| Energy, aura | Stamina, Prowess pools | `pools.gd`, GDD 02 §2.8 | D3 |
| Element | damage type tag | `data_schema.gd`, `damage_pipeline.gd` | new package only |
| Matchup | `resist_pct` | `battle_unit_profiles.gd`, `_mitigate` | negative is weakness |
| Moves | abilities with activation | `abilities.gd`, GDD 02 §2.13 | not in AI (G1) |
| Status | bundle with stacking | `effect_rules.gd`, `effects.gd` | no status kind (G10) |
| Temperament movement | behaviour components | `battle_squads.gd`, GDD 02 §2.15 | `keep_distance`, `leash` exist |
| Target choice | fire policy | `target_policy.gd` | `focus` for Opportunist |
| Opponent read | observation, forecast | `battle_session.gd`, `intent_forecast.gd`, `reactions.gd` | enemy HP hidden (G12) |
| Decision | utility AI | `utility_battle.gd`, `profile_controller.gd`, `sim_criteria.gd` | scope and floats (G2, G3) |
| Mask and gates | profile mask | `sim_criteria.gd`, `profiles.json` | trait format is the mask format |
| Deploy by role | role placement | `utility_deploy.gd` | Fortress |
| Reactions | Halt, Fall back, Retarget | `reactions.gd`, `equipment.json` | AI returns `[]` (G1) |
| Hooks | `HOOK_EVENTS` with `order` | `effects.gd` `_order`, `data_schema.gd` | no `withdraw` (G6) |
| Metrics | fire counters, series | `sim_metrics.gd` | new counters (G17) |
| Workshop | scenario files | `data/sim/workshop/`, `src/api/workshop/` | `arena` package (G18) |
| Tournaments | variants, batches | `data/sim/variants/`, `sim_variant.gd` | team key (G19), matrix lab (G20) |

### 4.2 Gaps

Numbered for the build order.

- **G1. The AI does not use abilities or reactions.** `UtilityBattle.orders` builds `{squad, type, x, y, target, run}` only, and `reactions()` returns `[]`. *Change:* ability and reaction candidates in `utility_battle.gd`. The order dict already has an `abilities` field (`BattleOrders` header). Steps 5 and 6.
- **G2. Scope is one controller, not one creature.** One `mask`, one `fall_back_pct`, one `run` and one `leader_margin` for every squad. *Change:* `UtilityBattle.params_for(squad_id)` with the profile as default, so default squads give identical orders (a hash-equal gate, as sw-txnj.10 did). Step 3.
- **G3. Floats in the decision.** `utility_battle.gd` and `sim_criteria.gd` use `float`, and fuzz draws a float. Orders are sim input, so the arithmetic should be exact. *Change:* the arena scorer is integer (step 2). The AI factory keeps its floats, so its results do not change.
- **G4. No handler layer.** *Change:* a `handler_trait` kind read by `ProfileController` and applied per creature after the mask. Step 9.
- **G5. No switch as one step.** Withdraw and reinforcement exist, but not a swap onto the same slot with an arrival lock. *Change:* a `switch` order in `BattleOrders` that withdraws the outgoing creature and places the incoming one. Step 13.
- **G6. Hook orders cannot withdraw.** `DataSchema.ORDERS` is `hold`, `fall_back`, `attack`. *Change:* add `withdraw` to `ORDERS` and `_order` (`effects.gd`). Note a hook `fall_back` already works, since `_order` calls `set_order` at any time. That is the MVP of Hit-and-Run.
- **G7. Selectors cannot sort by HP or filter by tag.** `SELECTS` orders by distance, then ID. Protective and Opportunist need HP order; Glass Cannon's tag rule needs a tag filter. *Change:* `sort` and `tag` in `effect_rules.gd` `_selector`. Step 11.
- **G8. Pools are closed.** `DataSchema.SIMPL` is five pools. Version 1 maps energy and aura onto stamina and prowess (D3). A new pool is a later schema change.
- **G9. No battle-scoped state.** No weather, no barriers; terrain is static. *Change:* a `weather` record on `BattleState` read through a stat modifier, plus the `when_element` filter. Step 17. Barriers are deferred.
- **G9b. No "cannot act" state.** The arrival lock and the Fortress screen need one. *Change:* a `disable` stat read by the fire pass and `Abilities.can_use`, or the readying state (GDD 02 §2.13) reused. Decide in step 13.
- **G10. Statuses are bundles, not a kind.** Venom works as a stacking debuff. But there is no `status` tag used by metrics, and no per-turn stack-turn count. *Change:* tag statuses and count stack-turns (step 18). *Done (sw-l1su.36):* the `status` bundle tag counts; `SimMetrics` sums `arena.status_stack_turns` and a `status_stacks` series.
- **G11. Element tags in a second package.** Mechanics exist. Confirm the damage type list builds correctly with core and arena both loaded. Step 1.
- **G12. Enemy HP is hidden in the observation.** `observe_state` gives `hp_lost` and `hp_max` for own squads only. GDD 02 §2.6 says a shooter knows "only enemy units its side sees; their current HP and Defensive Profile". So the rule allows it and the observation does not provide it. `kill` needs it. *Change:* add these for seen enemies, matching the rule. Step 2.
- **G13. Enemy reserves are invisible.** Reserves are not squads until they enter. *Change:* a public `reserve_count` per enemy handler, with an explicit fog decision. Step 15.
- **G14. Enemy reserve identity is unknown.** Only the element prior in section 2.8 is available. This is a design limit, not a change (section 10).
- **G15. Decision memory is not saved.** `ProfileController.save_state` covers the RNG, faults and script steps. Stickiness and switch sickness need per-creature memory saved too, or a loaded game plays differently. Step 2.
- **G16. Shield move needs a point.** Protective's move is a computed point with integer geometry, and a candidate kind. *Change:* `shield_move` using `Fixed.distance` and integer interpolation. Step 12.
- **G17. Arena metrics are missing.** `SimMetrics` has fire counters but no stack-turns, switch count or fall-back count. Its `squad_damaged` branch was suspected of keying counters on the **damaged** player. Checked in sw-l1su.7: it keys on the attacker, as the header says (the event's `squad` is the attacker). The locals were renamed to `arow`/`ap` and `tests/sim/test_fire_metrics.gd` pins it, so damage-share numbers can be trusted. The rest of G17 still stands. Step 18. *Done (sw-l1su.36):* `arena.damage_share`, `status_stack_turns`, `switches`, `forced_switches`, `fall_backs`, `distance_moved` on every battle `SimMetrics` watches, and per side in `hx arena tourney`.
- **G18. Workshop packages.** A workshop scenario's `package` takes `rules-fixture` or `core`. It needs `arena`. Step 1.
- **G19. Variants cannot choose armies.** Add a `team` key applied at scenario build (`sim_variant.gd`, `battle_setup.gd`). Step 18. *Done (sw-l1su.36):* `controllers.<p>.team` (a list, or `{"active", "reserve"}`), else the named profile's `team`, becomes the side's team sheet; a variant's `package` (`arena`) picks the content. Arena handlers only play through `ArenaMatch` (the tourney), not `hx sim run`.
- **G20. Labs sweep patches, not controller pairs.** A round robin needs a matrix of pairs. Step 19. Until then, a generated list of variant files does the job.
- **G21. The AI reads only at planning time.** A creature cannot react to a mid-turn change except through a hook or a reaction. This matches the existing AI and is fine for version 1. Hit-and-Run's full form needs G6.

### 4.3 Decisions I made

- **D1. No fighting handler.** The utility AI keeps a commander's own squad back as a "leader" (`_leaders`). In the arena that would make a creature cautious for the wrong reason, so leaders are off.
- **D2. A separate arena package.** Core stays as it is, and nothing arena-specific ships.
- **D3. Energy is stamina, aura is prowess.** It avoids widening the pool list (G8). Casting lowers fire discipline (GDD 02 §2.8), which I accept as a real cost. Gate W4 measures it.
- **D4. Two active, four in reserve.** Two is the smallest team where Protective and Fortress mean anything.
- **D5. Faint replacement is free; voluntary switching costs a turn.** A loss is already the player's problem. A voluntary switch is a choice, so it pays the arrival lock.
- **D6. Direct orders beat standing rules for that turn.** Otherwise a player loses control of a creature the moment they take it.
- **D7. One trait per handler in version 1.** Two traits would double the balance work.
- **D8. Venom Stall, not Toxic Stall** (see the summary).
- **D9. Integer scoring, no lookahead.** This matches the existing AI's choice (A2Q6). A forecast is kept for one optional step.
- **D10. Turn cap 12, decided by HP share.** It avoids the fitness rule's loss-for-both on a draw, which would penalise stalling for reasons that are not about play.

---

## 5. AI and autobattler behaviour

### 5.1 Temperaments: the pure autobattler

With no orders and no trait, a creature acts on its temperament. The temperament belongs to the creature's species template, not to the handler. It sets:

1. **Weights** for each consideration (section 3.6).
2. **Gates** on those weights, from its own and its target's HP and the pool bands.
3. **Parameters:** fall-back threshold, run flag, fire policy, leaders (off).
4. **Movement:** the behaviour components that shape its attack-move and attack.

| Temperament | Character | Key weights (permille) | Movement and rules | Visible tell |
|---|---|---|---|---|
| Bold | attacks early and often | damage_share 900, kill 700, wait 500 | line behaviour; falls back at 70% HP lost | closes to range as soon as it can |
| Wary | keeps its HP | safety 900, damage_share 500, resource_left 250 | falls back at 35% | attacks only weak or safe targets |
| Stalker | shoots from range | safety 800, damage_share 700, stay 300 | `keep_distance` 12 to 30 m; focus fire | holds range; backs off when closed on |
| Steadfast | holds ground | stay 900, safety 500, protect 400 | falls back at 90%; prefers hold | stays on its spot and guards the nearest ally |

Traits multiply these baselines. A Bold creature under a trait is still Bold.

**Autobattler test.** Two handlers with no trait and the same team must play differently by temperament alone (stage C, section 7.3).

### 5.2 Handler traits, in depth

Each trait has its idea, how it decides, its tell, a test, metrics and an expected result. Expected results are hypotheses. A miss means the numbers or the rule are wrong, not the test.

#### 5.2.1 Aggressive

**Idea.** Press the attack. Trade HP for damage and retreat late.

**How it decides.** `damage_share` and `kill` go up, and the value of `safety` goes down. A Bold attack's raw score rises by about half of its `damage_share` term, and hold barely moves, so attacks win. The 60% fall-back line keeps creatures in the fight.

**Tell.** Attacks in the first turn of contact. Few fall-backs. Creatures are often low when lost.

**Test.** Gate `arena_aggressive_first_strike`: an Aggressive Brinehorn 10 m from an enemy attacks on turn 1 (`activity` ENGAGED or CLOSING_IN; `first_shot` at most 2 s).

**Metrics.** Fall-backs at most 0.5 times Plain's. Damage share 55% to 65%. Turns to first kill below Plain's.

**Expected.** Against Plain, 50% to 60%. Against Venom Stall, wins in 8 turns or fewer at least 55% of the time, and loses 12-turn fights.

#### 5.2.2 Venom Stall

**Idea.** Wear the enemy down. Put Venom on it, keep distance, heal, shield, and let the status do the work.

**How it decides.** `status` at 2000 makes a Venom cast beat a plain attack against any target below three stacks. `safety` at 1200 keeps the creature at range. `recover` at 1500 makes Mend Pulse attractive below 60% HP. It needs a Venom creature on the team (Sludgemoth, step 7).

**Tell.** Venom icons with stack counts and turns left. Long fights, creatures backing off and healing, small HP changes on both sides.

**Test.** Gate `arena_venom_stacks` (step 7): three attackers land Venom on one target in turn 1, a fourth in turn 2 is refused at three stacks, and the 20 s after turn 1 deal 30 damage. Gate `arena_heal_when_hurt` (step 8): a Stall creature under 60% HP casts Mend Pulse within one turn if it can.

**Metrics.** Stack-turns inflicted (G17), above zero against Plain's zero. Status share of damage 25% to 40%. Battle length 2 turns more than Plain. Heals at least 1 per battle.

**Expected.** Against Plain, 45% to 55%. Against Aggressive, wins 12-turn fights at least 55% and loses 6-turn fights.

#### 5.2.3 Hit-and-Run

**Idea.** Strike, then get out. The creature hits, falls back out of reach, and is swapped for a fresh one when a reserve is ready.

**How it decides.** The `hit` rule makes the creature fall back right after its hit, within the turn. `switch_gain` and `escape` at 2000 and 1500 make the swap win when a reserve matches the enemy better. A fall-back threshold of 80% means it does not retreat from damage, only from its own hit.

**Tell.** A creature hits and moves away. Frequent switches. The forecast ghost shows the fall-back as an arrow.

**Test.** Gate `arena_hit_and_run_leave` (MVP, step 14): after the first hit at turn 1, `activity` is `FALLING_BACK` and the distance from the target is at least 20 m. Gate `arena_hit_and_run_once`: a second hit within 10 s does not add a second fall-back order. Gate `arena_hit_and_run_swap` (full form): the hitter is `WITHDRAWING` at the start of turn 2 and the reserve is active at its anchor.

**Metrics.** Switches at least 2 per battle when two reserves exist. Damage taken per damage dealt 0.8 or less. Share of first hits in each engagement.

**Expected.** Against Plain, 45% to 55%. Against Opportunist on cover, 55% or more. Against Aggressive on open ground, 45% or less.

#### 5.2.4 Fortress

**Idea.** Hold a line. Screens protect the group, and the enemy has to come.

**How it decides.** `stay` at 2000 makes holds and short attacks win. The `leash` of 8 m limits the attack-move. Fortress creatures use deploy by role (`UtilityDeploy`): concealed creatures go to cover, short-range ones to the front edge.

**Barriers.** The brief mentions barriers. A barrier would be a placed obstacle that blocks fire and movement. The engine has only static terrain (G9), so version 1 has screens only.

**Tell.** A tight group. A 25% screen icon over allies. The enemy's damage lands on the front creature.

**Test.** Gate `arena_fortress_anchor` (step 16): a Fortress creature ordered 30 m past its point moves at most 8 m. Gate `arena_screen_resist`: an ally in the screen takes 25% less kinetic damage (compare, factor 0.8).

**Metrics.** Distance moved at most 0.5 times Plain's. Front creature takes 60% or more of the team's damage. Hold on at least half of turns.

**Expected.** On cover, 50% to 60% against Plain. On open ground, 40% to 50%. Against Glass Cannon, loses 5-turn fights below 45%, and wins 8-turn fights above 55%.

#### 5.2.5 Weather Setter

**Idea.** Change the field. The handler sets a weather that helps its own element and hurts the enemy's, for three turns.

**Data.** Gale Call (Gustfin, prowess 20, cooldown 40 s) sets a battle-scoped weather `gale`: Gale creatures +15% damage, other creatures -10%, for 3 turns (G9).

**How it decides.** `weather_fit` is the share of the handler's creatures that the weather helps, minus the enemy's share, rescaled with 500 neutral. The ability is offered only at a fit of +300 or more. The trait's weight of 2000 on `weather_fit` makes it pay.

**Tell.** A weather banner with the element, turns left and the bonus as numbers. Matching creatures show a bonus arrow.

**Test.** Gate `arena_weather_turns` (step 17): damage per turn from one shooter, with no weather bonus at turn 4. Gate `arena_weather_damage`: a Gale creature under Gale does 15% more damage (compare, factor 1.15).

**Metrics.** Weather active on 50% of turns or more when the team fits. Matching-element share of damage 10 points above Plain's.

**Expected.** On a matching team, 50% to 60%. On a mixed team, 45% to 50%.

#### 5.2.6 Glass Cannon

**Idea.** Hit hard and die early.

**How it decides.** The stat changes in section 3.7 (HP -40%, damage +40%) make each creature a bigger threat, and `kill` and `damage_share` rise. `fall_back_pct` 101 means the HP rule never triggers. `escape` is still a score, so a huge threat can still move a creature.

**Tell.** Creatures die quickly and deal damage first. The first kill comes early.

**Test.** Gate `arena_glass_cannon_stats` (step 12): HP is 60% of the template and damage 140% (probe `damage`). Gate `arena_glass_cannon_no_fall_back`: no `FALLING_BACK` in the window under fire.

**Metrics.** First kill at least 30% earlier than Plain's. Creatures lost one or more above Plain's. Kills per shot above Plain's.

**Expected.** Against Plain, 45% to 55%, with high variance. Against Fortress in fights of 5 turns or fewer, 55% to 65%. Over 8 turns, below 45%.

#### 5.2.7 Opportunist

**Idea.** Focus the weakest enemy and finish it.

**How it decides.** The trait sets all its creatures to `focus` fire (`target_policy.gd`): the finishing hit with least overshoot first, then lowest remaining HP, ties to lowest unit ID. Its `kill` weight matches that choice, and a gate lifts `kill` further when the target is at or under 40% HP.

**Tell.** Creatures pile onto one enemy until it drops, then move on.

**Test.** Gate `arena_opportunist_focus` (step 11): with enemies at 4 and 15 HP in reach, the 4 HP one is shot first (`first_kill`). Gate `arena_opportunist_no_overkill`: overkill at most 0.7 times the nearest policy's (compare, `<=`).

**Metrics.** Overkill at most 0.7 times Plain's. Waste share at most 0.7 times. Kills per volley above Plain's.

**Expected.** Against Plain, 50% to 60%. Against Hit-and-Run, 45% to 50%, since the swaps dodge the focus.

#### 5.2.8 Protective

**Idea.** Shield the most hurt ally and stand between it and the enemy.

**How it decides.** `protect` at 2000 pulls toward an ally below 50% HP. Shell Bulwark is aimed at the lowest-HP ally in 12 m (G7). The `shield_move` candidate puts the creature on the line between that ally and the nearest enemy, at a point from the ally's side (G16).

**Tell.** A shield icon on the lowest ally. The Protective creature moves into the gap in front of it.

**Test.** Gate `arena_protect_lowest` (step 11): the shield lands on the 40% ally, not the 90% one. Gate `arena_protect_moves_between` (step 16): the creature ends closer to its ally than to the enemy, within 8 m of the ally.

**Metrics.** Lowest-ally survival 2 turns more than Plain's. Mitigation (the `mitigation` counter) up.

**Expected.** Over 6 turns, 50% to 60% against Plain. Under 6 turns, 45% to 50%. Against Glass Cannon, 55% or more in long fights.

### 5.3 Traits as weights, and strength

A trait is a mask overlay. The profiles in `profiles.json` already use this format: `profile_aggressor` sets `force_ratio` and `value_efficiency` bases and gates. A handler trait is the same format, applied per creature, with the closed consideration list.

1. A trait changes weights, gates and parameters. It never changes the candidate list.
2. Effects on a consideration are multipliers, so traits multiply. Version 1 has one trait (D7).
3. **Strength** is a dial from 0 to 150, applied as in section 2.4 step 3. 0 is autobattler, 100 is the trait as written, 150 is the top of the balance range.
4. Rules are not strength-scaled. A rule fires or does not.

Strength makes a trait learnable (a player can start at 50%), and it is the balance knob (section 7.4).

### 5.4 Making each trait visibly different

Someone watching a battle, with trait names hidden, should be able to name the trait. Each trait's tell (section 5.2) is the test, and the metrics confirm it. Each trait must differ from Plain by a clear margin on its **signature** metrics:

| Trait | Signature (against Plain) |
|---|---|
| Aggressive | damage share +10 to 15 points; fall-backs at most 0.5 times |
| Venom Stall | stack-turns above zero; battle 2 turns longer; heals at least 1 |
| Hit-and-Run | switches at least 2; damage taken per dealt 0.8 or less |
| Fortress | distance at most 0.5 times; front creature 60% or more of damage taken |
| Weather Setter | weather on 50% of turns or more; matching share +10 points |
| Glass Cannon | first kill 30% earlier; creatures lost +1 |
| Opportunist | overkill at most 0.7 times; kills per volley up |
| Protective | lowest-ally survival +2 turns; mitigation up |

A trait that matches Plain on its signature has failed, whatever its win rate.

---

## 6. Presentation and clarity

1. **Control badge** on each creature: `AUTO`, `ASSIST` or `ORDERED`, as a word, an icon and a border. Never colour alone (WCAG AA, `hx visual lint`).
2. **Trait card** on the handler: name, strength as a percent, and a one-line rule text generated from data, with numbers: "Fortress, 100%: holds ground; falls back below 40% HP; screens allies within 12 m."
3. **Why this order:** the top two considerations as text with numbers, built from the scorer's trace. The UI formats values it receives and computes none (GDD 02 §2.13).
4. **Ability state:** cooldown in turns and the pool percentage after cost, as numbers.
5. **Status:** Venom stacks and turns left, as a number and an icon.
6. **Element:** name, icon and multiplier ("x1.33 weak") on every creature and attack.
7. **Switch:** outgoing and incoming creature, and the arrival lock with its turns. An enemy switch is shown as a prediction with its number.
8. **Forecast ghosts:** a creature's trait rule shows as a dashed arrow marked "if hit".
9. **Enemy reserve count:** a number only.
10. **Weather:** a banner with element, turns left and bonuses as numbers.

Tests: `hx godot mock` for each state (AUTO, ASSIST and ORDERED creatures; a switch; Venom stacks; weather). Its greyscale and colour-blind PNGs catch colour-only failures. `hx visual lint` for overlaps and contrast. A short playtest with trait names hidden, recorded with `hx task note`.

---

## 7. Test scenarios

Three layers, each with its own job: workshop gates prove each mechanic; harness metrics show each trait plays as its tell says; tournaments test balance and counters.

### 7.1 Workshop gates

Files `data/sim/workshop/arena_<id>.json`, with `"package": "arena"` (G18). Each starts `pending` and is promoted to `gate` when its step lands.

| Gate | Step | Proves | Probe or compare |
|---|---|---|---|
| `arena_temperament_bold_closes` | 4 | Bold attacks early | `activity` at t1 ENGAGED or CLOSING_IN; `first_shot` at most 2 s |
| `arena_temperament_stalker_range` | 4 | Stalker keeps 12 m | `distance` at t3, min 12 |
| `arena_element_matchup` | 5 | Weak target takes 1.33 times | `damage` on a weak target vs a neutral one, compare `>=` 1.3 |
| `arena_ability_affordable` | 6 | Ability used only when ready and affordable | a 10-stamina creature does not cast a 20-cost ability |
| `arena_venom_stacks` | 7 | Stack cap and 30 damage | `damage` over t1-t2 on the target, min 28, max 32 |
| `arena_heal_when_hurt` | 8 | Stall heals under 60% | `hp` rises after the cast |
| `arena_switch_lock` | 13 | Arrival turn does nothing | `shots` over the arrival turn is 0 |
| `arena_switch_withdraw` | 13 | Outgoing creature withdraws | `activity` at t1 `WITHDRAWING` |
| `arena_hit_and_run_leave` | 14 | Hit, then fall back | `activity` `FALLING_BACK` at t1; `distance` at least 20 m |
| `arena_hit_and_run_once` | 14 | Rule cooldown | second hit adds no second order (order log) |
| `arena_hit_and_run_swap` | 14 | Hit, then swap | `WITHDRAWING` at t2; reserve active at the anchor |
| `arena_fortress_anchor` | 16 | Fortress stays in 8 m | `moved` over t1 at most 8 |
| `arena_screen_resist` | 16 | Screen 25% kinetic | `damage` with and without screen, compare `<=` 0.8 |
| `arena_protect_moves_between` | 16 | Shield move | `distance` to ally under 8 m |
| `arena_weather_turns` | 17 | Weather ends after 3 turns | turn 4 has no bonus (compare with turn 1) |
| `arena_weather_damage` | 17 | Matching element +15% | `damage` with and without, compare `>=` 1.15 |
| `arena_glass_cannon_stats` | 12 | HP 60%, damage 140% | `damage` ratio to Plain, compare `>=` 1.4 |
| `arena_glass_cannon_no_fall_back` | 12 | No fall back under fire | never `FALLING_BACK` in the window |
| `arena_opportunist_focus` | 11 | Finishes the weakest first | `first_kill` on the 4 HP enemy before the 15 HP one |
| `arena_opportunist_no_overkill` | 11 | Less overkill | `victims.overkill` compare `<=` 0.7 |
| `arena_protect_lowest` | 11 | Shield on lowest ally | bundle on the 40% ally (probe to add) |
| `arena_predict_switch` | 15 | Prediction raises switch_gain | candidate score compare (probe to add) |

A gate that fails points at its mechanic, not at the trait's numbers. A `pending` gate that passes is an unexpected pass, and it is time to promote it.

### 7.2 Harness metrics

Per player, per run, once the counters exist (step 18):

| Metric | Source | Definition |
|---|---|---|
| `damage_share` | fire counters, keying fixed (G17) | own damage dealt / total damage dealt |
| `status_stack_turns` | per-turn series (G10, G17) | enemy stacks summed over turns |
| `switches` | new `switch` event (G5) | voluntary switches that took effect |
| `fall_backs` | `BattleActivity`, sampled per turn | creature-turns `FALLING_BACK` |
| `distance_moved` | workshop `moved` probe, or position series | total displacement |
| `weather_turns` | series (G9) | turns with this player's weather up |
| `first_kill_tick` | SimMetrics kills | earliest kill |
| `overkill`, `waste_share`, `kills_per_shot`, `mitigation` | existing fire counters | as named |
| `lowest_ally_survival` | series | turn the most-hurt creature falls, or battle end |
| `battle_turns`, `win` | existing | turns played; 1, 0 or 0.5 by HP share |

Run with `hx sim run <scenario> --variant <name> --seeds 1-6`, then `hx sim report --metric 'arena.<name>'`.

### 7.3 AI-vs-AI tournaments

**Set-up.** Nine handler setups: Plain (no trait) and the eight traits, each with its own team. Three maps: `arena_field` (open, 80 m by 60 m), `arena_crossroads` (cover, built from `crossroads_map` with arena terrain tags), and `duel_crossroads` as a control with known metrics. Each pairing runs with the two handlers swapped between players 1 and 2. Seat win rates must match within 5 points: a seat bias bug is on record (GDD 02 §2.14, claim order: seat 2 won all 108 runs before the fix). Turn cap 12, win by HP share (D10).

- **Stage A, each trait against Plain:** 8 pairings x 2 seats x 3 maps x 6 seeds = **288 runs.**
- **Stage B, round robin on `arena_field`:** 36 pairings x 2 seats x 6 seeds = **432 runs.**
- **Stage C, temperament mirror, no trait:** 6 pairings x 2 seats x 2 maps x 6 seeds = **144 runs.**

**Stage A expectations** (hypotheses):

| Trait vs Plain | Win rate | Signature |
|---|---|---|
| Aggressive | 50% to 60% | damage share +10 to +15; fall-backs at most 0.5 times |
| Venom Stall | 45% to 55% | stack-turns above 0; battle +2 turns |
| Hit-and-Run | 45% to 55% | switches 2 or more; damage taken per dealt 0.8 or less |
| Fortress | 50% to 60% on cover; 40% to 50% open | distance at most 0.5 times |
| Weather Setter | 50% to 60% on a fitting team | weather on 50% of turns |
| Glass Cannon | 45% to 55%, high variance | first kill 30% earlier |
| Opportunist | 50% to 60% | overkill at most 0.7 times |
| Protective | 50% to 60% over 6 turns; 45% to 50% under | lowest-ally survival +2 turns |

**Stage B counter predictions.** A row is confirmed when the named winner reaches 55% in the stated battle length.

| Prediction | Battle length | Winner at 55% or more |
|---|---|---|
| Aggressive beats Venom Stall | 8 turns or fewer | Aggressive |
| Venom Stall beats Aggressive | 12 turns | Venom Stall |
| Glass Cannon beats Fortress | 5 turns or fewer | Glass Cannon |
| Fortress beats Glass Cannon | 8 turns or more | Fortress |
| Opportunist beats Hit-and-Run | any | Opportunist (50% or more) |
| Hit-and-Run beats Opportunist | on cover | Hit-and-Run |
| Protective beats Glass Cannon | 8 turns or more | Protective |

**Stage C expectation.** No temperament is above 60% against all others, and each beats at least one other at 55% or more.

**Reading results.** If a signature does not move, the trait's mechanics are wrong, so fix the rule or weight, not the test. If a win rate is out of band but the signature holds, it is a balance problem and goes to the lab. A wrong counter prediction is useful, and it goes in the task notes.

### 7.4 Balance lab

Labs follow `data/sim/labs/*.json`, with the matrix kind (G20):

- **`arena_trait_strength`:** each trait at strength 50, 100 and 150 against Plain. Good traits sit near 50% at 100.
- **`arena_temperament_weights`:** Wary's `safety` at 600, 900 and 1200.
- **`arena_venom_numbers`:** Venom damage per stack at 1 and 2, duration 10 s and 20 s. Shows whether the stall depends on the number or the cap.

---

## 8. Main-track payoff

1. **Commander personalities.** The three overworld commanders in `overworld.json` each get a trait on their card: the Field commander as Fortress (its line holds), the Outrider as Hit-and-Run (scouts strike and fall back), and the Siege captain as a Stalker-style Opportunist. A player reads the personality before the battle.
2. **Named AI opponents.** The shipped profiles already map onto traits: `profile_aggressor` is Aggressive, `profile_turtle` is Fortress, and `profile_utility` is Plain. Their masks are already the trait format. The existing `aggressor_vs_turtle` variant becomes the first regression for the trait layer, and the Skirmish screen can show each AI's personality.
3. **Doctrine.** Legend consequences tagged Doctrine are persistent story changes (GDD 02 §2.8). A squad that surged in battle can keep a temperament afterwards. This needs a link from a consequence to a temperament, not a new rule.
4. **Archetypes as temperaments.** The main game's archetype behaviours in `humanity.json` (line, mortar, marksman, assault) are temperaments in all but name, and both use the same components. An auto-played main-game squad with a chosen temperament is an accessibility option.
5. **Assisted main game.** A commander trait gives the auto-fill for unordered squads a personality. This is an option, not a rule change.
6. **AI factory.** Factory genomes already mutate masks and parameters (GDD 05 §5.4). Traits and temperaments can be evolved in the same way, and a control-style descriptor can join the MAP-Elites archive, after the arena passes its tests.

The arena's element table, creatures and handler-only rules stay in the side project, under the legal line in `BRIEF.md`.

---

## 9. Build order

Each step is small and testable alone. After each: `hx godot check`, the named GUT tests, and `hx workshop run` for any named gate.

1. **Arena package and elements.** `data/packages/arena/` with element tags, the four creatures, their units and weapons. Check it loads with core and the damage type list is right (G11, G18). *Test:* loader test in `tests/sim/`.
2. **Integer scorer.** A pure module (proposed `src/api/creature_utility.gd`): considerations, weights, gates, candidate list, tie-break, stickiness, integer fuzz. Plus `hp_lost` and `hp_max` for seen enemies (G12) and decision memory in `save_state` (G15). *Test:* GUT on the section 2.4 example (588.3, 578.6, 708.6) and tie order.
3. **Per-squad parameters.** `UtilityBattle.params_for(squad_id)` (G2). *Test:* existing sim tests keep identical hashes.
4. **Temperaments live.** Temperament kind and loader; Bold, Wary, Stalker, Steadfast in autobattle. *Test:* gates `arena_temperament_bold_closes`, `arena_temperament_stalker_range`.
5. **Element matchups.** Resist tables; `matchup`; confirm negative resist (section 3.2). *Test:* `arena_element_matchup`.
6. **Abilities in the scorer.** Readiness, affordability, `wait` (G1, section 2.5). Cinder Burst and Mend Pulse only. *Test:* `arena_ability_affordable`.
7. **Venom.** Sludgemoth, Sludge Spit, the Venom bundle, the status tag and stack-turn series (G10). *Test:* `arena_venom_stacks`.
8. **Heal and shield.** Mend Pulse and Shell Bulwark. *Test:* `arena_heal_when_hurt`.
9. **Handler trait layer.** `handler_trait` kind, strength, `ProfileController` wiring (G4). *Test:* the `utility` variant keeps its hashes with no trait.
10. **Direct orders merged.** Player orders for some creatures; the rest keep AI orders; trait rules off for ordered creatures (D6); a failed order falls back to the AI. *Test:* GUT on `BattleOrders` and the merge.
11. **Selectors by HP and tag.** `sort` and `tag` (G7); Opportunist's focus and gate; Protective's lowest ally. *Test:* `arena_opportunist_focus`, `arena_opportunist_no_overkill`, `arena_protect_lowest`.
12. **Stat traits and Glass Cannon.** Trait `stats` at placement; `shield_move` (G16). *Test:* `arena_glass_cannon_stats`, `arena_glass_cannon_no_fall_back`.
13. **Switching.** `switch` order, withdraw, arrival lock (G5, G9b). Switch sickness, one switch per slot. *Test:* `arena_switch_lock`, `arena_switch_withdraw`.
14. **Hit-and-Run.** MVP: the `hit` rule with `fall_back`. Full form: `withdraw` in `ORDERS` (G6) and the swap. *Test:* `arena_hit_and_run_leave`, `_once`, then `_swap`.
15. **Read the opponent.** The public read, `switch_gain`, the reserve count with its fog decision (G13). *Test:* `arena_predict_switch`. Optional: a forecast between two switch candidates.
16. **Fortress.** Stone Screen, Fortress, `stay` and `leash`, deploy by role. No barriers. *Test:* `arena_fortress_anchor`, `arena_screen_resist`, `arena_protect_moves_between`.
17. **Weather.** Battle-scoped weather (G9), Gustfin and Gale Call, Weather Setter. *Test:* `arena_weather_turns`, `arena_weather_damage`.
18. **Metrics and team key.** Arena counters in `SimMetrics`; the `squad_damaged` keying fix (G17); the `team` key (G19). *Test:* `hx sim run duel_crossroads` shows the new metrics; a 6-seed Plain mirror shows no seat bias.
19. **Tournament stage A.** Variant files for the eight traits against Plain; matrix lab (G20). *Test:* the stage A table, with any miss noted.
20. **Stages B and C.** Round robin on `arena_field` and the temperament mirror. *Test:* the counter table recorded; wrong predictions noted.
21. **Presentation.** Badges, why-tooltips, trait card, ability and status lines (section 6). *Test:* mocks for each state; `hx visual lint`; the trait-naming playtest.
22. **Main-track link.** Commander traits; the three profiles mapped to traits; `aggressor_vs_turtle` as a regression. *Test:* existing variants run, with metrics moving only where traits were added.

---

## 10. Open questions for the owner

These do not block the build. The defaults are what the document assumes.

1. **Command budget.** Direct orders are free. Should a handler have a limited order pool? Default: free.
2. **Temperament per species or per individual?** Default: per species, so one name always plays the same way.
3. **Weather scope.** Default: whole battle. Per zone is richer and more work (G9).
4. **Win rule.** Default: HP share at the cap (D10). Elimination only, with a draw at the cap, is the alternative.
5. **Reserve visibility.** Default: a count shown to the enemy (G13).
6. **Element count.** Default: four for the MVP, six by step 17. The brief lists ten.

---

*End of document. Engine references and numbers are proposals until the steps in section 9 test them.*
