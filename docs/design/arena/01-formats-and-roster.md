# Creature Arena 01: battle formats, rosters, recall and deploy

**Status:** proposed, for the owner's review. Nothing here changes code, the GDD or beads.
**Scope:** the shape of a battle: how many creatures are on the field, how many a handler brings, how the team is previewed and picked, how a creature is recalled and another deployed, what a fainted creature does to the battle, and how the win conditions read. Creature stats, moves and elements belong to the other arena write-ups, and this document only names them where the rules need them.
**Audience:** the owner, who designs the game, and the agents who will build it.

## Legal line

This is a side project. It must not use anyone's intellectual property. Every name in this document is ours.

- We say **creature**, **handler**, **capture orb**, **recall beam**, and the elements **Ember, Tide, Bloom, Volt, Stone, Gale, Frost, Venom, Mind, Shade**.
- Every example creature and move is invented: **Cindermole**, **Shellguard**, **Tidewisp**, **Mossbound**, **Voltrill**, **Frostle**, **Burrow Strike**, **Cinder Puff**, **Shell Wall**, **Static Lash**.
- The mechanics described are generic: type matchups, switching, recall, forced replacement, timers, forfeit and turn limits. No franchise name, creature, move, item, logo or location appears anywhere.

If a later write-up needs a name that is not on this list, invent one. Do not borrow one.

## How to read the numbers

Every number is a starting point for tuning, not a decision. Numbers are integers, because the sim runs on fixed-point integers with no floats (same seed, same result). Times are in **ticks**. A battle turn in Simple War is `ticks_per_turn` ticks; this document was written for **100 ticks per turn**, the same as the duel scenarios in `data/packages/core/defs/scenarios.json`; the arena plays 30 ticks a turn by default, and the turn length is a match option (Short 20, Normal 30, Long 50: the format's `turn_lengths`; 02 §1.1). Percentages are whole numbers: `125` means 125 percent.

Every choice marked **Owner decision** is one the GDD does not settle yet. Each one has a recommended default, so the build can start on the default and the owner can change it later through data.

---

## 1. What the player sees and does

### 1.1 Before the battle: team building

1. A handler builds a **team** of up to **6 creatures**. A team is saved with the game, like a player preset for a battleforce (GDD 02 §2.3, "Player presets are saved by name").
2. The handler picks a **format** (1v1, 2v2, 3v3 or 6v6). The format decides how many creatures are on the field at once. The rest wait on the **bench**.
3. The handler sees a simple card for each creature: name, element, Value, HP, and its known moves. Moves the handler has not used yet are shown as "unrevealed" only in the opponent's view. In the handler's own view, all moves are shown.

### 1.2 The start: team preview, picking and lead selection

Before Turn 1 there is a short **preview phase**. It is its own step, not part of the first Planning. It has its own timer (default 60 s).

1. **Preview.** Each handler sees the opponent's team: creature names, elements, Value and how many creatures the opponent brings. The opponent's moves stay hidden until used. The opponent's creature stats are never shown.
2. **Picking.** If the format lets the handler pick (see the `roster` field in section 3), the handler chooses which creatures of the team enter the battle. The default is no pick: all brought creatures enter.
3. **Lead selection.** The handler chooses which roster creatures start on the field, and in which slot order. Slot 1 is the **lead**. The lead stands at the front of the handler's stand row (section 2.4).
4. Picks are **hidden and simultaneous**, like deployment placements (GDD 02 §2.4 "Deployment"). Neither handler sees the other's choice until Reveal.
5. If a handler does not pick in time, the sim uses the default: the first `active` creatures of the roster, in roster order. The default is an input the sim logs, so replays and hashes stay the same.

### 1.3 Each turn: Planning, Reveal, Execute

Every turn follows the WeGo structure in GDD 02 §2.2:

1. **Planning.** The handler gives:
   - at most **one handler command** (a switch, or a forfeit), and
   - **per-creature orders** for each creature on the field (move, attack, hold and so on, section 2.5).
2. **Reveal.** Every command and order is shown to both handlers. The recall and deploy schedule of this turn becomes public. Both handlers now know who is leaving, who is coming, and when.
3. **Reaction window.** In v1 there are no switch reactions. Creatures keep their normal reactions (GDD 02 §2.2, step 3).
4. **Execute.** The tick schedule runs: recall, deploy, landing, then the orders.

### 1.4 What the player watches

- Each slot shows one creature card: sprite, HP bar, element, and a status line.
- The **bench strip** shows the other roster creatures. Fainted creatures are greyed out with a mark.
- A switch shows a **recall beam** on the outgoing creature at tick 0, and a **stand shimmer** on the incoming creature from tick 30. The shimmer shows the ticks left until it can act.
- A creature in landing shows a landing badge and the ticks left until it can act.
- A forced replacement shows a prompt with a timer at the start of the next Planning.

### 1.5 The win screen

The HUD shows, at all times:

- creatures left on each side: fielded, bench and landing all count (section 2.9);
- the turn number and the turn limit;
- the score that decides a turn-limit win (Value of fainted enemies, section 2.9).

---

## 2. The rules, precisely

### 2.1 Vocabulary

| Term | Meaning |
|---|---|
| **Handler** | The player's seat in the arena. One handler per side in v1. The handler has no squad of its own. |
| **Creature** | One battle unit with its own HP, pools, moves and element. Built as a one-unit squad (section 3.3). |
| **Team** | Up to 6 creatures a handler brings. |
| **Brought** | The number of creatures in the team (1 to 6). |
| **Roster** | The creatures that enter the battle for this handler. Equal to brought unless the format picks. |
| **Active** | The number of creatures on the field for this handler at once (the format's `active`). |
| **Slot** | A place on the field for one active creature. Slots are numbered 1 to `active`. |
| **Stand** | The fixed point where a slot's creature is placed. A creature arriving in a slot appears on that slot's stand. |
| **Bench** | Roster creatures that are alive and not on the field. |
| **Fainted** | A creature whose HP reached zero. It cannot return. |
| **Recall** | Removing an active creature from its slot. The creature goes to the bench, keeping its HP and pools. |
| **Deploy** | Putting a bench creature into an empty or recalled slot. |
| **Landing** | The short period after a deploy when the creature is on the field but cannot act. |
| **Switch** | A recall and a deploy in the same slot, in one command. |
| **Forced switch** | A deploy the handler must make after a slot empties through a faint. |
| **Forfeit** | The handler gives up. The other handler wins. |

### 2.2 Formats

A format sets the number of creatures on the field and the bench size. One handler per side in every format.

| Format | Brought | Roster | Active per side | Bench at start | Switches per turn |
|---|---|---|---|---|---|
| 1v1 | up to 6 | 6 | 1 | 5 | 1 |
| 2v2 | up to 6 | 6 | 2 | 4 | 1 |
| 3v3 | up to 6 | 6 | 3 | 3 | 1 |
| 6v6 | 6 | 6 | 6 | 0 | 0 |

Rules:

1. A team must bring at least `active` creatures. A 3v3 team with 2 creatures is refused at the preview.
2. In 6v6 every handler must bring exactly 6, and no creature may be benched. Switching is off. A creature that faints leaves its slot empty for the rest of the battle.
3. In the other formats, the roster is the brought team. Each format can set `roster` lower than `brought` to make picking meaningful. Tuning option: in 2v2, `roster: 4` (pick 4 of 6). **Owner decision:** default all formats to roster 6 (as above) or to a pick. Recommended default: roster 6 for the first build, so the core rules are tested without picking.
4. The number of switches per turn counts only voluntary switches, not forced ones. Forced switches are free of the per-turn limit, because they happen at the start of the next turn.

### 2.3 Team preview and picking

1. The preview phase runs once, before Turn 1. It takes the preview timer (default 60 s). It is not part of the first Planning.
2. Each handler sees the opponent's team as in section 1.2. A move is shown to the other handler the first time it is used (its **reveal on use**). After that the move is on the card for the rest of the battle.
3. Picks and leads are inputs. They are validated, logged and saved with the battle, like placements (GDD 02 §2.4 "Determinism").
4. Validation:
   - the roster has `roster` creatures, all from the team, no duplicates;
   - the lead list has `active` roster creatures, no duplicates, in slot order;
   - a creature that is already fainted cannot be picked (it cannot be in a team in v1; reserved for later);
   - an empty or bad pick refuses the whole preview for that handler, and the default applies.
5. The timeout default is the first `active` creatures in roster order. Ties are broken by roster order. No random choice is ever made for a timeout.

### 2.4 Lead selection and the stands

1. The creatures chosen to start take slots 1 to `active`. Slot 1 is the lead.
2. Each slot has a fixed **stand** point in the handler's zone. The stand is where a creature in that slot is placed. In 2v2 the lead stands in front, the second slot behind and to the side.
3. The lead is also the first creature a battle tie-break looks at. If two orders are due in the same tick and no other rule decides, the lower slot number goes first. This keeps the order deterministic.
4. The lead has no special stat or ability in v1. Abilities that care about the lead are a later option.

### 2.5 Turn structure: handler commands and creature orders

The turn gives each handler two kinds of input. They are different, and they are checked differently.

**Handler commands** apply to the side, not to one creature.

| Command | Phase | Effect |
|---|---|---|
| `switch` | Planning | Recall the creature in a slot and deploy a bench creature there (section 2.6). |
| `forfeit` | Planning | The handler concedes. The battle ends at once (section 2.9). |

There is at most **one `switch` per handler per turn**. A second switch in the same turn is refused. `forfeit` is not counted against that limit, and it can be given in any Planning (section 2.9).

**Creature orders** are the orders of the existing battle system (GDD 02 §2.15): `hold`, `move`, `attack_move`, `attack`, `fall_back`. Each active creature gets at most one order per turn, and abilities are used as they are now (`abilities` list on the order).

- `withdraw` is **not** allowed in the arena. The recall beam replaces it. The format lists the allowed orders in `orders_allowed`.
- A slot being switched this turn has its creature orders voided. The UI says so ("orders void: switching").
- A creature switched in this turn takes no order this turn. Its order for the next turn is set in the next Planning. Until then it holds.

### 2.6 Switching: recall and deploy

A switch in Planning, executed in the turn after Reveal. All times are ticks inside the turn.

| Tick | What happens |
|---|---|
| 0 | **Recall.** The outgoing creature leaves its slot. It cannot act or be hit from this tick on. Its HP and pools are kept. Every attack that targeted it this turn finds no target (section 2.10). |
| 0 to 29 | The slot is empty. The other slots act normally. |
| 30 | **Deploy.** The incoming creature appears on the stand. It can now be targeted. It cannot act. |
| 30 to 49 | **Landing.** Vulnerable window: it cannot act and takes `landing_damage_pct` (default 125) percent of normal damage. |
| 50 | It is fully active. From here it holds, until the next turn's orders. |

The numbers are tuning starting points:

- `recall_ticks`: 0 (the outgoing creature is gone at tick 0).
- `deploy_ticks`: 30. The time between recall and the first tick the incoming creature is on the field.
- `landing_ticks`: 20. The vulnerable, cannot-act window after deploy.
- `landing_damage_pct`: 125.

A switch therefore costs the slot's whole turn of action: the outgoing creature does not act, and the incoming creature does not act until tick 50. The turn's damage from the slot is lost. That is the price of a switch.

**Build note.** Version 1 cannot place an entry at a tick. The engine's reinforcements and arrivals appear at Reveal, at battle-turn granularity (see section 4, gap G6). Version 1 therefore uses this approximation:

- the outgoing creature is removed at the start of the turn (tick 0);
- the incoming creature is placed at the start of the turn with a `landing` bundle that stops its actions for `deploy_ticks + landing_ticks` (50 ticks) and applies the damage bonus for the last `landing_ticks` of that period;
- the incoming creature is targetable from the start of the turn (a small difference from the table above, accepted in v1 and removed when G6 lands).

### 2.7 Switch rules: when a handler can switch

A voluntary `switch` is accepted only if **all** of the following hold. Each failing rule gives a reason, and the reason is shown in the UI.

1. The battle is past the preview (Turn 1 Planning or later).
2. The format allows switching (`switches_per_turn` is at least 1).
3. The handler has not already used its one command this turn.
4. The target creature is on the bench, alive and not fainted. Reason if not: `fainted`, `already on field`, or `not in roster`.
5. The target creature is not locked. Reason: `locked: switched in last turn` (see rule 6).
6. **Recall lock.** A creature switched in during turn N cannot be recalled voluntarily in turn N+1. It may be recalled from turn N+2 on. This stops a handler from cycling creatures every turn for free. Forced switches are not affected by the lock, because the slot is already empty.
7. The slot holds an alive creature that is not landing, or the slot is empty because of a faint (then the switch is a forced switch, section 2.8).
8. A switch moves one bench creature in and one slot creature out, in one command. There is no swap of two active creatures; moving two creatures takes two turns.

**Not allowed:**

- switching into a fainted creature;
- switching in 6v6;
- switching during the reveal, reaction or execute phases.

**Owner decision: reaction switch.** In v1, switching is a planning-only command. A later format flag, `switch_reaction: true`, would let a handler switch in the reaction window, using the normal reaction timing and costs (GDD 02 §2.2 "What a reaction is"). That makes switching a dodge against revealed attacks. Recommended default: off in v1, tested in the workshop before it is turned on.

### 2.8 Fainting, forced switches and replacement

1. A creature faints when its HP reaches zero. Its squad row is marked destroyed, and `squad_destroyed` is pushed (`src/sim/battle/health_system.gd`). The creature cannot return.
2. The slot empties for the rest of the turn. There is no replacement inside the same turn, because the handler's Planning has already closed.
3. At the next Planning, the handler must choose a replacement if any bench creature is alive. This is a **forced switch**. It is a `switch` command with no recall, because the slot is already empty.
4. A forced switch has the same timing as a voluntary deploy, from tick 0 of the new turn: deployed at tick 30 (v2), or at the start of the turn with the landing bundle (v1, section 2.6).
5. **Forced-switch timer.** The forced prompt has its own timer, `forced_timer_s` (default 30 s). It is shorter than the normal Planning timer, so a handler cannot stall a battle with a faint. The timer must be a per-phase override, not the global Planning timer (section 4, gap G11).
6. **Timeout.** If the handler does not choose in time, the sim picks the first alive bench creature in roster order and logs it as an input.
7. **No bench left.** If the handler has no alive bench creature, the slot stays empty. If the side has no creature fielded, benched or landing, the side is out (section 2.9).
8. **Two faints in one turn.** If two slots empty in one turn, the forced prompt covers both slots. Each slot gets its own choice, in slot order.
9. **Mutual faint.** If both handlers lose a creature in the same tick, both get a forced switch at the next Planning. Neither side loses unless it has no creature left at all.
10. **Faint during landing.** A creature can faint while it is landing (it is targetable). Its slot then empties at once, and the next Planning gives a forced switch. The landing window is the risk of a switch, and this is the cost of it.

### 2.9 Win conditions

The arena uses the existing victory vocabulary (GDD 02 §2.4 "Victory conditions") with these settings.

**Annihilation.** A side is out when it has **no creature fielded, landing, or on the bench**. A side with a bench creature alive is **not** out, even when its field is empty. This is the most important rule in the arena. The GDD's annihilation rule already counts squads in reinforcement (GDD 02 §2.4, "Victory conditions"). The code meets that for overworld reinforcements, because they are in the squad table by the end-of-turn check. The arena's bench is the case it does not cover: `check_victory` counts only fielded squads, so a faint that empties the field would end the battle before the forced switch (section 4, gap G4). Fixing it is the first engine task in section 9.

**Withdrawal.** Off in the arena (`withdrawal: false`). A recall is not a withdrawal. A benched creature must never count as having left the battle.

**Forfeit.** A `forfeit` command ends the battle at once. The other side wins with the reason `forfeit`. Forfeit is allowed in every format. **Owner decision:** whether a forfeit should be allowed in ranked matches. Recommended default: yes, and it is a plain loss for the forfeiting side.

**Turn limit.** The battle ends at `turn_limit` (default 20 for 1v1 and 2v2, 25 for 3v3 and 6v6). The winner is the side with the higher primary score. The primary score in v1 is **Value of fainted enemies** (the engine's `value` score, `battle_scenarios.gd` victory block, `primary: value`). The tiebreaker is `influence`, which is zero in the arena, so an exact tie is a **draw** (winner 0). A later version should score "creatures left" or "HP remaining share" as a primary score (section 4, gap G10).

**Score target.** Off in v1 (`score_target: 0`). An arena that ends early on a score is a later option.

**Creature Value.** Each creature has a Value. The primary score counts the Value of enemy creatures that have fainted. A creature recalled and kept on the bench does not add to the score. A creature that never fainted counts nothing.

### 2.10 Edge cases and their resolution

These cases are decided here, so the build does not need to guess. Each one is a workshop or harness test (section 7).

1. **Attack on a recalled creature.** An attack order whose target has left its slot this turn has no target. The attacker does `hold` for that tick and logs `target lost`. It never retargets by itself.
2. **Attack on a stand that is empty.** A creature may attack a stand that is empty. The attack misses with no damage, and the reason shows in the log.
3. **Attack on a landing creature.** Allowed. Landing damage applies. The landing creature cannot respond.
4. **Ability readying on recall.** A recalled creature that is readying an ability loses the readying (`lose_on: recalled`, a new event, gap G9).
5. **Timed effects on recall.** Effects that last "until the creature leaves the field" end on recall. Effects with a time duration keep running on the bench. Side-wide effects (weather, hazards, zone effects) are unaffected by any switch.
6. **Pools and HP.** A creature keeps its HP and pool values while benched. A creature does not regain HP by benching (no healing on switch in v1).
7. **Recall of a creature that is attacked the same turn.** The recall happens at tick 0, before any attack lands, so the creature takes no damage that turn. Incoming attacks on the slot find no target.
8. **Two switches for the same slot in one turn.** Refused. One command per handler per turn.
9. **Switch to a creature that is also being switched in by the other side.** Not possible. Each side has its own bench.
10. **Forced switch with no alive bench creature and no fielded creature.** The side is out. The battle ends by annihilation at the end of the turn.
11. **Turn limit reached in the same turn as a faint.** The annihilation check runs before the turn-limit check (`turn_resolution.gd`), so an annihilation wins over a turn-limit score.

### 2.11 Starting numbers, all in one place

| Setting | Default | Range to try |
|---|---|---|
| Team size (brought) | 6 | 3 to 6 |
| Roster (entered) | 6 | brought (no pick) to 4 |
| Active per side | 1, 2, 3, 6 | per format |
| Preview timer | 60 s | 30 to 90 s |
| Forced-switch timer | 30 s | 15 to 45 s |
| Ticks per turn | 100 | 100 only (match duel scenarios) |
| Deploy delay | 30 ticks | 0 to 50 |
| Landing window | 20 ticks | 0 to 40 |
| Landing damage | 125 percent | 100 to 150 |
| Recall lock | 1 turn | 0 to 2 |
| Switches per turn | 1 (0 in 6v6) | 1 to active |
| Turn limit | 20 (1v1, 2v2), 25 (3v3, 6v6) | 10 to 30 |

---

## 3. The data

Gameplay lives in data, never in scenes (AGENTS.md §5). The arena is its own package, `data/packages/arena/`, so that nothing in it leaks into official content and so that it runs as a mod package. A package has a manifest, schema validation and declared dependencies (GDD 03 §3.7). The arena depends on `core` for the ruleset, the squad schema and the glossary.

Everything below is a proposal. Numbers are integers, and each `values` object follows the template shape the package already uses (`id`, `kind`, `values`, optional `parent`, GDD 03 §3.1).

### 3.1 The format record (`battle_format`)

A format is a new template kind. A scenario refers to a format, and the format supplies the sides, the bench, the switch rules and the victory settings. Adding a format means adding data, not code.

```json
{
  "id": "format_2v2",
  "kind": "battle_format",
  "values": {
    "name": "Doubles",
    "brought": 6,
    "roster": 6,
    "active": 2,
    "handlers_per_side": 1,
    "preview": {
      "timer_s": 60,
      "show_opponent": "roster",
      "moves_reveal": "on_use",
      "pick": false
    },
    "lead": {
      "tie_break": "slot"
    },
    "switch": {
      "per_turn": 1,
      "recall_lock_turns": 1,
      "recall_ticks": 0,
      "deploy_ticks": 30,
      "landing_ticks": 20,
      "landing_damage_pct": 125,
      "reaction": false,
      "forced_timer_s": 30,
      "forced_default": "roster_order"
    },
    "orders_allowed": ["hold", "move", "attack_move", "attack", "fall_back"],
    "handler_commands": ["switch", "forfeit"],
    "field": {
      "width": 24,
      "height": 16,
      "ticks_per_turn": 100
    },
    "stands": [
      {"slot": 1, "x": 5, "y": 8, "facing": 0},
      {"slot": 2, "x": 5, "y": 12, "facing": 0}
    ],
    "stand_sides": [
      {"player": 1, "stands_mirror": false},
      {"player": 2, "stands_mirror": true}
    ],
    "victory": {
      "turn_limit": 20,
      "primary": "value",
      "score_target": 0,
      "annihilation": true,
      "withdrawal": false,
      "forfeit": true,
      "tie": "draw"
    },
    "end_hooks": {
      "loser": "scatter"
    }
  }
}
```

Notes on this sketch:

- `stands` lists one stand per slot for one side. `stands_mirror` gives side 2 the half-turn of side 1, as the fair-duel rule does (GDD 02 §2.4, "Fair sides"). This keeps the arena fair on a point-symmetric field.
- `loser: scatter` matters for the battle level: a losing side's creatures are removed, which is the same result the arena would have after a defeat. A later option is to keep them.
- `handler_commands` is a list of commands the format accepts. `withdraw` is not in `orders_allowed`.

### 3.2 The team sheet (`arena_team`)

A team is an input, not a template. It is saved with the player's game, like a battleforce preset. It is validated when the battle is built.

```json
{
  "handler": 1,
  "format": "format_2v2",
  "team": ["cindermole", "shellguard", "tidewisp", "mossbound", "voltrill", "frostle"],
  "roster": ["cindermole", "shellguard", "tidewisp", "mossbound", "voltrill", "frostle"],
  "lead": ["cindermole", "shellguard"]
}
```

- `team` lists the brought creatures, by creature template ID. Maximum 6, at least `active`.
- `roster` is the set that enters. Without a pick it equals `team`.
- `lead` is the slots in order: the first entry is slot 1 (the lead). It has `active` entries, each in `roster`.

Each entry names a creature template, not an instance. A creature instance is created when the battle is built, from its template.

### 3.3 The creature (a one-unit squad)

Each creature is a squad template with one unit. This reuses the squad's HP, pools, orders, formation and abilities. A creature is the unit, so "the squad fainted" and "the creature fainted" are the same event.

```json
{
  "id": "cindermole",
  "kind": "squad",
  "parent": "arena_creature_base",
  "values": {
    "name": "Cindermole",
    "text": "A small heat-shelled creature that wakes its burrow at the first spark.",
    "units": 1,
    "unit_hp": 60,
    "element": "ember",
    "value": 4,
    "moves": ["burrow_strike", "cinder_puff"],
    "keywords": ["creature"],
    "behaviours": {
      "move": "creature_move",
      "attack": "creature_attack"
    }
  }
}
```

Notes:

- `element` refers to a damage type or element tag from the element write-up (sw-l10, damage types are data). This file does not define elements.
- `value` is the creature's Value, which feeds the primary score (section 2.9).
- `moves` names ability or weapon templates, which the move write-up defines.
- `arena_creature_base` is an assumed parent that holds the arena defaults (pools, formation). Its exact fields follow the squad schema (`src/sim/data/data_schema.gd`, squad fields).

**Pools.** The brief names energy and aura as pools. The engine has five fixed pools: Stamina, Instinct, Morale, Prowess and Legend (`src/sim/data/data_schema.gd:22`, `src/sim/battle/battle_squads.gd:12-20`). Version 1 maps the arena's energy to Stamina and aura to Legend, and labels them in the glossary. A data-defined pool list is a later engine change (section 4, gap G12).

### 3.4 The handler command (sent, not stored)

Handler commands are inputs, validated like orders:

```json
{"type": "switch", "slot": 2, "in": "voltrill"}
{"type": "forfeit"}
```

They are logged with the turn and the phase, like orders (`BattleSession._log`), so the initial snapshot and the input log rebuild any later state.

### 3.5 The battle scenario that uses a format

A scenario keeps its map, zones and victory block. It adds one field, `format`, and the sides come from the teams:

```json
{
  "id": "arena_doubles_field",
  "kind": "scenario",
  "values": {
    "name": "Arena: doubles field",
    "ruleset": "standard",
    "map": "arena_field_24x16",
    "ticks_per_turn": 100,
    "format": "format_2v2",
    "deployment": "fixed",
    "zones": [],
    "sides": [],
    "victory": {
      "turn_limit": 20,
      "primary": "value",
      "score_target": 0,
      "annihilation": true,
      "withdrawal": false
    },
    "end_hooks": {
      "loser": "scatter"
    }
  }
}
```

- `sides` is empty in the template. At battle build, the sides are filled from the two `arena_team` records (section 4, gap G1).
- `deployment: "fixed"` is set in v1, because the lead's stand is the deployment. Placement is a later option.
- `zones` is empty. The arena has no capture zones in v1.

### 3.6 Triggers in the arena (optional, later)

The trigger vocabulary (`src/sim/triggers/trigger_rules.gd`, CHECKS and ACTIONS) can script arena events. Two examples fit the current vocabulary:

```json
{
  "id": "arena_first_faint_note",
  "on": "squad_destroyed",
  "where": {},
  "if": [{"check": "squad_alive", "squad": "cindermole", "player": 1, "op": "==", "value": 0}],
  "do": [{"action": "message", "key": "arena.first_faint", "text": "First faint.", "player": 0}],
  "max_fires": 1
}
```

```json
{
  "id": "arena_landing_bundle",
  "on": "squad_spawned",
  "where": {},
  "if": [],
  "do": [{"action": "apply_bundle", "bundle": "landing_state", "player": "$player"}],
  "max_fires": 0
}
```

The key names in these sketches (`if`, `do`, `check`, `action`) follow the trigger template as the Data Model describes it (GDD 03 §3.4 and the trigger notes). Confirm the exact field names against `src/sim/triggers/trigger_rules.gd` before writing any real trigger. The second sketch assumes the `squad_spawned` event that `spawn_squad` pushes and a `landing_state` bundle, which does not exist yet. Neither is needed for v1, which handles landing in the switch code itself (section 2.6). Triggers are useful for scripted arena events, such as a tutorial creature that faints on a set turn.

A triggers note: the trigger vocabulary has no `squad_recalled` event and no check for "creatures left on side". Both are needed for arena HUD text and tutorials (section 4, gap G13).

---

## 4. Engine mapping and gaps

This section maps each arena concept to what exists in `src/`, and names every gap. File references are to the current code. Line numbers may drift.

### 4.1 Where the arena runs

The arena is a **battle**, not an overworld match. It runs through the battle Game API:

- `src/api/battle_session.gd` (`BattleSession`): `submit_orders` (line 103), `submit_deployment` (line 128), `ready` (line 156), `advance` (line 166), `forecast` (line 177), `observe` (line 287), `inspect` (line 451), `save`, `replay_inputs`. This is the entry point for a standalone battle. The workshop uses the same primitives (`src/api/workshop/workshop_run.gd`).
- `src/api/match_driver.gd` drives a whole overworld match through `OverworldSession`. The arena does not need an overworld. It is a battle with a format, so it does not go through `MatchDriver`.

The overworld deploy, reinforce, arrival and leave calls do not fit the arena, though they are the closest existing features:

- `OverworldSession.reinforce` (`src/api/overworld_session.gd:576`) sends a squad from a commander's army into a battle, and only while the commander is in the battle and under the battleforce cap (`overworld_orders.gd:227`, `reinforce_error`).
- `OverworldSession.submit_arrival` (line 605) and `arrival` (line 651) place squads joining a battle, inside a side's arrival area (`overworld_battles.gd:176-265`).
- `OverworldSession.leave_battle` (line 729) lets a commander whose own squad is not deployed leave.
- `OverworldSession.submit_battle_deployment` (line 486) places squads before Turn 1 (`battle_deploy.gd`).

These are commander-army concepts. The arena's handler is not a commander and has no army. So the arena reuses the **battle-level** pieces (BattleDeploy's placement rules, the reinforcement arrival at Reveal, the squad table) and not the overworld calls. The overworld calls stay the model for one case: an arena duel started from a map feature (a later option).

### 4.2 Mapping table

| Arena concept | What exists | Where | Gap |
|---|---|---|---|
| Creature | One-unit squad | `battle_squads.gd` (alive, HP, pools) | None for the shape. Pools are fixed (G12). |
| Creature order | `BattleOrders` types `hold`, `move`, `attack_move`, `attack`, `fall_back`, `withdraw` | `battle_orders.gd` (`TYPES`, `validate`, `_apply_one`) | Remove `withdraw` in the arena through `orders_allowed`. |
| Handler command | None | — | G14 |
| Preview and lead pick | Deployment step (hidden placements, Turn 1 Planning) | `battle_deploy.gd`, `battle_session.gd:128` | G2 |
| Bench | `withdrawn` flag (a walk-off) | `battle_squads.gd:98-99` | G3 |
| Recall | `withdraw` walks the squad off, over time | `battle_orders.gd` | G5 |
| Deploy | Reinforcement at Reveal, at the side's area | `overworld_session.gd:576`, `battle_deploy.gd` | G6, G7 |
| Landing | Bundles and durations | `data_schema.gd` (effect durations, Data Model §3.4) | G9 |
| Faint | `squad_destroyed` event at alive = 0 | `health_system.gd:150-165` | None |
| Forced switch | None | — | G11, G14 |
| Annihilation | Counts fielded squads only | `turn_resolution.gd:75-101` | G4 (critical) |
| Withdrawal victory | Counts withdrawn squads | `turn_resolution.gd:89` | Turn off in arena (no engine change). |
| Forfeit | Ranked disconnect forfeit only | `disconnect_flow.gd:172-182` | G15 |
| Turn limit | `turn_limit` in victory | `battle_rules.gd:269`, `battle_scenarios.gd:39-46` | None |
| Primary score | Influence or Value | `turn_resolution.gd` `_primary` | G10 |
| Planning timer | One global `planning_ms` | `clock_config.gd:7` | G11 |
| Team sheet | Scenario `sides` is a fixed list of squad templates | `battle_scenarios.gd` (sides loop) | G1 |
| Format record | Scenario template only | `data_schema.gd:401`, scenario kind at line 765 | G12 (schema kind) |
| Triggers | Events and checks listed in section 3.6 | `trigger_rules.gd:48-61` | G13 |
| Lose-on events | `move`, `attack`, `damaged`, `casualty` | `data_schema.gd:94`, `abilities.gd:187-231` | G9 |

### 4.3 Gaps, numbered

Each gap says what is missing, where, and what the fix looks like. The gaps are ordered by how early the build needs them.

**G4. Annihilation counts only fielded squads (critical, first).**
`turn_resolution.gd`, `check_victory` (lines 75–101): `fielded` counts a squad only if `is_active` (not destroyed and not withdrawn) and alive. A benched creature needs its own state (G3), so it is not counted. A faint that empties the field would end the battle with a bench creature still alive. The fix: count a side's living bench and landing squads (the new states from G3) as alive for annihilation. Do not count `withdrawn` squads. A real withdrawal must keep its current result, so the normal withdrawal victory stays as it is. The fix needs a test first (test A3, section 7).

**G3. No bench state, only the `withdrawn` flag.**
`battle_squads.gd:98-99`: a squad is active only if not destroyed and not withdrawn. The arena needs a state that means "on the bench, alive, keeps its HP", distinct from "left the battle" (`withdrawn`), which the withdrawal victory and the scatter hook read (`turn_resolution.gd:89` and `:169`). The fix: a `slot` column (0 for bench, 1..active for the field) and a derived state (`on_field`, `bench`, `landing`, `fainted`), with `withdrawn` kept for real withdrawals only. This must be saved and hashed like other columns (SoaTable snapshot, `src/sim/core/soa_table.gd`).

**G5. No instant recall order.**
`battle_orders.gd`, `TYPES`: `withdraw` makes a squad walk off the field over time. There is no order that removes a squad at tick 0. The fix: a handler command `switch` (G14) that sets the recall at the start of Execute, before any tick, and then queues the deploy.

**G6. Deploys appear at Reveal, not at a tick.**
Reinforcements and arrivals (`overworld_session.gd:576`, `:605`; `battle_deploy.gd`) enter at Reveal, at battle-turn granularity. Timed entry at tick 30 needs an entry tick per squad (a column, for example `entry_tick`) and a step in the tick loop that brings the squad in when `state.tick` reaches it. Version 1 avoids this with the landing bundle (section 2.6). Version 2 adds the entry tick. The main-track payoff is that the same mechanism also gives overworld reinforcements a sub-turn arrival, if the owner wants it.

**G7. Placement is a deploy rectangle, not a stand point.**
`overworld_battles.gd:249` (`place_error`) checks a placement against the side's area rectangle. An arena deploy goes to the slot's stand, a single point. The fix is small: a format's `stands` are used as the only valid place for a slot, and `place_error` accepts a point only when it equals that stand. This is policy in `battle_deploy.gd`, not a new system.

**G1. Sides come from a static list, not a team sheet.**
`battle_scenarios.gd` (sides loop) reads `sides[].squads`, a fixed list of squad templates from the scenario. The arena builds each side from a team sheet (section 3.2) at battle start: the roster, the lead, and the team's creature instances. The fix: a builder step, before `BattleScenarios.compile`, that fills `sides` from the two team sheets and records the lead order. Picks are inputs, so the builder is pure: same teams and seed give the same battle.

**G2. No preview step, and deployment hides the enemy.**
`battle_deploy.gd` hides every enemy squad while the battle is deploying (`hides`, header lines 15–17). The arena's preview shows the opponent's roster names, elements and Value, but not positions and not moves. So it needs a preview phase with its own disclosure rule: show roster identity, hide everything else, and reveal a move on first use. The fix: a `preview` phase in `BattleSession` before Turn 1 (its own timer, see G11), and a disclosure filter in `observe` (line 287). Lead picks go through the same validation as placements.

**G8. The handler has no entity.**
The sim has players and squads, but no handler. The arena needs one handler per side, with one command slot per turn and a team sheet. The fix can be small: a `handler` record per player in `BattleState` (a column table, like other tables), holding the team, the roster, the command slot and the lock for each slot. It is not a commander, so it does not join the overworld army code.

**G9. Lose-on events and until-recalled durations.**
`data_schema.gd:94` lists the `lose_on` events: `move`, `attack`, `damaged` and `casualty`. The arena needs `recalled` and `landed` (for readying). Effects also need a duration that ends when the squad leaves the field (`until_left_field`). The effect language's durations are time, distance or campaign bank (Data Model §3.4). The fix: add the two events to `LOSE_EVENTS` and the handling in `abilities.gd:187-231`, and add one duration kind to the effect schema.

**G10. The primary score has no creature-count or HP option.**
`turn_resolution.gd`, `_primary` (line 124 area): the primary score is influence or Value destroyed. A turn-limit winner based on creatures left, or on remaining HP share, needs a third score. The fix: add `creatures` and `hp_share` to the score list (`trigger_rules.gd:62` `SCORES`, and `_primary`). Version 1 uses Value destroyed, which needs no change.

**G11. Timers are global, and a timeout must be a logged default.**
`clock_config.gd:7` sets one `planning_ms` (60 000) for every Planning. The arena needs a preview timer (60 s), a forced-switch timer (30 s) and a normal Planning timer, each per phase. A timeout must become a logged input, so the replay and the hash are the same. The fix: per-phase timer overrides in `ClockConfig`, and the default-pick rules (roster order) run at the timeout, logged like any input.

**G12. Pools and schema kinds are fixed.**
Two schema gaps:
- The five SIMPL pools are fixed (`data_schema.gd:22`, `battle_squads.gd:12-20`). The arena's energy and aura are mapped to Stamina and Legend in version 1. A data-defined pool list is a later, larger change, because pool columns are in the table.
- The schema has no `battle_format`, `arena_team` or creature kinds (`data_schema.gd:401`, the `KINDS` table). Each new kind needs a schema entry and validation. This is small and should land first (build step 1).

**G13. The trigger vocabulary lacks recall and side-count events.**
`trigger_rules.gd:48-61` has no `squad_recalled` or `squad_landed` event, and no check for "living creatures on a side". The HUD text and tutorial triggers need them. The fix: two events and one check, all pushed or read from the same tables as G3. Optional for v1.

**G14. Handler commands are not orders.**
`BattleSession.submit_orders` (line 103) takes an array of squad orders, checked by `BattleOrders.validate` (`battle_orders.gd:187`). A handler command (switch, forfeit) is not keyed by squad, so it needs its own list, its own validation (one per turn, lock, roster) and its own log kind. The fix: a `submit_handler(player, commands)` method on `BattleSession`, sharing the planning check (line 105) and the log (`_log`, line 553).

**G15. No forfeit in battle.**
Ranked disconnects forfeit a side (`disconnect_flow.gd:172-182`), but a battle has no player-initiated forfeit. The fix: a `forfeit` handler command (G14) that ends the battle with a new reason, `forfeit`, through `TurnResolution._finish` (`turn_resolution.gd:159`).

**Also to verify, not a gap yet:** an attack order whose target leaves the field mid-turn. The arena rule (section 2.10, rule 1) needs "target lost, hold for the tick". Check that `BattleOrders` and `CombatSystem` already treat a destroyed target this way (`combat_system.gd:85` and `firing_positions.gd:136-148` check destroyed and withdrawn targets). If the same check covers `withdrawn` (which recall will set), the rule holds with no change. Test A11 proves it.

---

## 5. AI and autobattler behaviour

### 5.1 The AI handler

The AI uses the same controller profiles as the rest of the game (`data/packages/core/defs/profiles.json`, played by `src/api/profile_controller.gd`). A profile has layers, and each layer runs one process (GDD 03 §3.6). The arena adds one process, `roster`, to the battle layer. It is a utility process, like the existing `utility` (`src/api/utility_battle.gd`), so it fits the same mask and fuzz rules.

The AI gets the same view as a human. It sees the opponent's species, elements and Value, the moves that have been used, and its own team. It never reads hidden stats.

### 5.2 Decisions the AI makes

1. **Preview pick.** Score each candidate lead against the opponent's visible roster. The score is an element matchup estimate (the element write-up gives the multiplier), times Value, plus a small bonus for creatures that have a move the opponent has not seen. Then pick the top `active` creatures in that order. Fuzz (from the profile) can move it among near-equal picks.
2. **Voluntary switch.** Switch out a creature when all of these hold: it is below `switch_low_hp_pct` (default 30 percent) of its HP, a bench creature has a better element matchup against the visible opposing active creature, the recall lock is clear, and the switch does not give the opponent a free hit on a creature that could still win the fight. The last test is a short estimate, not a search (as the utility battle uses a quick estimate with no lookahead).
3. **Forced switch.** Choose the bench creature with the best matchup against the opposing active creature. Ties go to roster order, so the choice is deterministic for the same seed.
4. **No switch spam.** The profile's `switch_bias` (default 0) adds a cost to any switch. A tuned profile with a high bias switches only in emergencies.

These are data parameters in the profile, not script (`switch_low_hp_pct`, `switch_bias`, `matchup_weight`). They are tuned in the harness like the other profile parameters.

### 5.3 The autobattler

The autobattler is an arena battle where both handlers are AI profiles. The human picks the team, the format and the scenario, then watches. It needs nothing new beyond the `roster` process, and it is the first thing the harness runs.

- The team builder offers AI-built teams: the AI builds a 6-creature team within a Value budget.
- Autobattler matches are fast: no Planning timer waits, no reaction window, and each handler's commands come from its profile.
- The harness reports the battle as the existing sim metrics do (won, drew, lost, forfeited, and turns; `src/api/sim_metrics.gd`). It adds one arena metric: switches per battle, and forced switches per battle, so the switching rules can be tuned from data.

### 5.4 Fairness

Because the AI is fogged like a human, an AI-vs-AI result is a fair test of the rules, not of the AI's knowledge. A rule that is only good because the AI sees more than a human would show as a biased result on the harness. The workshop checks it: run the same matchup with both handlers AI, then with one handler scripted, and compare.

---

## 6. Presentation and clarity

The player must always be able to read the battle. These are the things that must be visible, and how.

| What | Where and how |
|---|---|
| Who is on the field | Slot cards on the stand row. Each card: sprite, element, HP bar, status icons. |
| Who is on the bench | A strip below the field. Alive creatures show HP. Fainted creatures are greyed out with a cross. |
| Who can be switched to | Greyed bench entries with a reason tag: `fainted`, `locked: switched in last turn`, `no command left`. |
| What a switch will do | A preview line in the switch menu: "Recall Cindermole at tick 0. Shellguard stands at tick 30. Acts at tick 50." |
| Recall and deploy timing | A thin timeline under the field for the turn. Ticks 0, 30 and 50 are marked. The outgoing creature fades at 0. The incoming one shimmers in at 30 and turns solid at 50. |
| Vulnerable window | The landing creature has a visible badge with "landing: N ticks" and a damage tint. It is not a hidden rule. |
| Void orders | An order cancelled by a switch shows "orders void: switching" on the slot. |
| Forced switch | At the start of the next Planning, a banner "Choose a replacement for slot 2" and the forced timer. The timeout default is named ("the first bench creature will be sent in"). |
| Reveal of moves | A move shows on the opponent's card the first time it is used, with a short "revealed" tag. |
| Win progress | "Creatures left: 3 / 6" under each handler's name. The primary score is shown as "Value fainted: 5 : 3". |
| Why the battle ended | The end screen names the reason in plain text: annihilation, turn limit (with the score), or forfeit. |
| Log | Each turn writes one line per switch ("Recalled X; Y deployed at tick 30; landing until tick 50") and one per faint. The log is the replay's text view. |

Clarity rules:

1. Show the schedule, not a rule. A player should see "tick 30" and "tick 50" on screen, not read them in a help text.
2. Name the reason for every refusal. A greyed-out switch with no reason is a bug.
3. Never hide a timer. A forced-switch timer is always visible during the forced prompt.
4. The opponent's switch is public at Reveal. Its incoming creature's identity is visible when it appears at tick 30, not before, so the handler still has a reason to watch the stand.

Presentation work is checked with the UI mock tool (`hx godot mock`), which writes a PNG under `Game Design Document/Mocks/`. The workshop has a visual check too (`docs/design/u1/02-visual-assessment-and-workshop.md`). The arena's presentation follows `dist` §4: the UI emits signals, the simulation listens, and the UI holds no game state.

---

## 7. Test scenarios for the workshop and harness

Two kinds of test:

- **Workshop scenarios** (`data/sim/workshop/<id>.json`), read by `WorkshopScenario` and run by `WorkshopRun`. These are micro-battles with scripted orders, checked with probes (`src/api/workshop/workshop_probes.gd`). The workshop has no reaction window and no preview, so these tests cover the switch mechanics and the fight.
- **Harness scenarios** (`hx sim run`), full battles with AI profiles and seeds, reported in DuckDB. These cover the win conditions and the balance.

Each test gives a concrete set-up and an expected outcome. "Expected" is what the sim must report, not a guess about balance.

### 7.1 Workshop scenarios (mechanics)

**A1. Switch timing.** 2v2, side 1 has Cindermole in slot 1 and Shellguard in slot 2, and Tidewisp on the bench. Turn 2: script a switch in slot 1 to Tidewisp.
- Expected: at tick 0 Cindermole is off the field. Ticks 0 to 29 show slot 1 empty. Tidewisp is on the field from tick 30 and cannot act until tick 50.
- Pass rule: a `hold` probe for Tidewisp at ticks 30 to 49 reports the reason `landing`, and at tick 60 it reports no hold. The reason code `landing` is new and must be added to `workshop_probes.gd` (`hold` reasons) with this test.

**A2. Landing damage.** As A1, and an enemy Shellguard fires at Tidewisp during ticks 30 to 49. Run the same shot at tick 60 (fully active) with Tidewisp at the same HP.
- Expected: damage in landing is `125` percent of the damage at tick 60, within the fixed-point rounding of one unit. Probe `damage` over the window gives the ratio.

**A3. Annihilation counts the bench (regression for G4).** 1v1. The lead has 1 HP and is hit to zero at turn 3. The side has 5 bench creatures alive.
- Expected: at the end of turn 3 the battle is **not** over. Turn 4 Planning offers a forced switch. Before the G4 fix this test fails with "annihilation" at the end of turn 3. Keep this test as the first gate.

**A4. Recall lock.** 1v1. Turn 2: switch to Tidewisp. Turn 3: script a switch back to the first creature.
- Expected: turn 3's switch is refused with reason `locked: switched in last turn`. The rest of the turn runs. Turn 4's switch is accepted.

**A5. Refused switches.** Four cases in one run:
- switch to a fainted creature: refused, `fainted`;
- switch to a creature already on the field: refused, `already on field`;
- two switch commands in one turn: the second refused;
- switch in 6v6: refused, no bench.
- Expected: each refusal names its reason, and the turn still runs with the rest of the orders.

**A6. Void orders.** 2v2. Slot 1 is ordered to attack an enemy. In the same turn, slot 1 is switched.
- Expected: the attack order is void (log: `orders void: switching`). The slot's outgoing creature does not fire. The incoming creature does not fire (landing).

**A7. Attack on a recalled target.** 2v2. Side 2 attacks side 1's slot 1 creature. Side 1 switches slot 1 in the same turn.
- Expected: side 2's attack finds no target at tick 0 and holds for the tick (log: `target lost`). No crash, no damage to the incoming creature from that attack. The hash is the same for the same seed on three runs.

**A8. Faint and forced switch.** 1v1. The lead faints in turn 2. At turn 3 Planning, no command is given.
- Expected: the forced prompt runs for `forced_timer_s`. On timeout, the first bench creature in roster order deploys at the start of turn 3 (landing from tick 0). The timeout is logged as an input.

**A9. Mutual faint.** 1v1. Both leads faint at tick 40 of turn 5.
- Expected: both sides have bench creatures. Turn 6 Planning gives both a forced switch. The battle continues. Neither side is out (G4).

**A10. Faint in landing.** 1v1. A switched-in creature faints during landing (tick 40 of its switch turn).
- Expected: the slot empties at once. The next Planning gives a forced switch. The landing window is the risk, as section 2.8 rule 10 says.

**A11. Landing in the first turn.** The first creature is switched in at turn 1 (after the preview). Expected: landing applies, and the turn-1 switch is accepted (the preview has passed).

**A12. Forced switch in 2v2, two slots at once.** Both slot 1 and slot 2 faint in turn 4. Turn 5 Planning gives two choices, slot by slot.
- Expected: both choices are accepted in slot order. If the handler picks the same bench creature for two slots, the second is refused.

**A13. Mirror fairness.** Both sides run the same team, with mirrored stands (`stands_mirror`). Ten seeds, both sides scripted with identical policies.
- Expected: no seat wins more than 60 percent of the ten seeds. A larger run (24 seeds) is the harness check (7.2).

### 7.2 Battle-level tests (the Game API)

**B1. Preview hides moves.** Before Turn 1, `observe(2)` for player 1's team: names, elements and Value are present; moves are absent; stats are absent. After a move is used in Turn 1, the next `observe` shows that move on the card.

**B2. Lead selection.** A 2v2 team of six picks two leads. The battle's slot 1 is the first lead. The default pick on timeout is the first two of roster order. Replays of the logged input reproduce the same starting slots.

**B3. Preview validation.** A team with 1 creature in a 2v2 is refused. A pick with a duplicate creature is refused. A lead list with a creature not in the roster is refused. The refused handler gets the default (section 2.3).

**B4. Turn-limit score.** 2v2, turn limit 20. At turn 20 side 1 has fainted two enemy creatures of Value 4 each (score 8), and side 2 has fainted one (score 4). Expected: side 1 wins with reason `turn_limit`. If both sides have the same score, the result is a draw (winner 0).

**B5. Forfeit.** Handler 2 forfeits in turn 4. Expected: the battle ends at the end of that turn with reason `forfeit` and winner 1. Variant: handler 2 gives a switch and then a forfeit in the same turn. Expected: the forfeit is accepted, the switch is dropped, and the log says so. **Owner decision:** whether a forfeit overrides a switch given in the same turn. Recommended default: it does.

**B6. Determinism.** The same teams, seed and input log give the same state hash after every turn, on three runs and after a save and reload at turn 3.

**B7. Replay.** `replay_inputs` on the saved input log reproduces the battle's hashes turn by turn, including a forced-switch timeout.

**B8. Lose-on recalled.** A creature readying an ability is switched out. Expected: readying is cancelled, the ability does not fire, and the log names the cause. In v1 every arena ability treats `recalled` as a lose event, so the rule has no exceptions to test.

### 7.3 Harness runs (balance and autobattle)

Use `hx sim run` with variants, and `hx sim report`. Every run uses at least 24 seeds.

**H1. Format spread.** Run the four formats (1v1, 2v2, 3v3, 6v6) with two AI profiles (a switching profile and a non-switching profile). Metric: win rate of the switching profile per format. Expected direction: the switching profile wins more often in 1v1 and 2v2, where a bench is useful, and the gap is smaller in 6v6, where switching is off. Record the numbers as the first baseline.

**H2. Switch cost.** Vary `landing_damage_pct` (100, 125, 150) and `deploy_ticks` (0, 30, 50) with the switching profile. Metric: switches per battle and win rate. A good cost makes switching a choice: the switching profile should not switch in more than a third of turns in a balanced run.

**H3. Recall lock.** Compare `recall_lock_turns` 0 and 1. Metric: switches per battle. With no lock, switches per battle should rise sharply. That tells the owner the lock is doing its job.

**H4. Autobattler soak.** Run 200 autobattler battles per format with random teams from a Value budget. Expected: every battle ends (annihilation, turn limit or forfeit). No battle runs past the turn limit, and no battle hangs. Any hang is a failing test, and it is kept as a regression.

**H5. Fairness with stands.** 24 seeds, both seats, `stands_mirror` on and off. Expected: with mirroring on, neither seat wins more than 60 percent (the fair-duel rule in GDD 02 §2.4 is the model).

---

## 8. Main-track payoff

Building the arena gives Simple War these things, in the order the main game would use them:

1. **Roster-aware annihilation (G4, G3).** The main game has the same question: an army whose squads are all away should not be declared out while reserves are still on their way. The arena fix makes that case explicit and tested.
2. **A handler command channel (G14).** Overworld commanders already give orders by commands (`set_battleforce`, `reinforce`, `rally`). A typed command channel is the same pattern for battles, and it makes a battle-level "pull back" or "retreat with a reserve" possible in the main game.
3. **Per-phase timers and logged timeouts (G11).** The main game uses one Planning timer. Per-phase timers let the main game time a reaction or a forced choice without touching the global clock. A logged timeout default is the same rule that makes every reserve top-up replayable.
4. **Sub-turn entry (G6).** Overworld reinforcements and arrivals appear at Reveal today. A tick-level entry lets a main-track reinforcement come in part way through a turn, for example at a flank.
5. **Until-left-field durations and lose-on recalled (G9).** Some main-track effects should end when a squad leaves a battle (a detachment's bonus, a convoy's aura). These are the same two hooks.
6. **Data-defined formats (section 3.1).** A `battle_format` record is also the answer to a question the main game will ask: "what is a 2-squad skirmish?" A format is data, not code, so Angelfall and skirmish maps can share one vocabulary.
7. **The preview step (G2).** A preview that shows identity and hides positions is useful for the main track's hidden armies. Today the enemy is hidden in a battle; a preview tells the player what they face without giving away the deployment.
8. **Workshop coverage of switching timing.** The workshop already measures tick-level firing and landing. Adding recall and deploy to its probes makes switching testable in the same way as the main track's combat.

None of these needs the arena to ship. Each one can be built and tested on the arena first, then used in the main game.

---

## 9. Build order

Each step is small, separately testable, and about one task-sized bead. Each step ends with its tests passing and the arena still running the steps before it. Steps 1 to 4 need no tick-level work, so they can be built and merged first.

**Step 1. Schema for the arena kinds.** Add `battle_format`, `arena_team` and the creature kind to the data schema (G12). Add a validation test: a good format loads, a format with `active` above `brought` is refused, a creature with no `element` is refused.
*Test:* the schema tests pass; a bad format returns the named error.

**Step 2. The arena package.** Create `data/packages/arena/` with a manifest, three creatures (Cindermole, Shellguard, Tidewisp), four moves, `format_1v1`, `format_2v2`, `format_3v3`, `format_6v6`, and one scenario per format on the existing `arena_field`. No behaviour yet, only data.
*Test:* the package loads with `hx godot check`; every format resolves to a scenario.

**Step 3. Bench state and roster-aware annihilation.** Add `slot` and the derived state to the squad table (G3). Change annihilation to count bench and landing creatures (G4). Write test A3 first, watch it fail, then fix it.
*Test:* A3 passes; the existing battle tests still pass (no normal battle changes).

**Step 4. The handler command channel and forfeit.** Add `submit_handler` to `BattleSession` (G14), with validation, one command per turn and the log. Add `forfeit` with reason `forfeit` through `_finish` (G15).
*Test:* B5 passes; a second command in a turn is refused (part of A5).

**Step 5. Recall and the landing approximation.** Add the `switch` command: recall at the start of Execute (G5), deploy at the start of the turn with the landing bundle (section 2.6, version 1). Add the recall lock and the refusal reasons (section 2.7).
*Test:* A1 (approximate timing), A4, A5, A6 pass.

**Step 6. Preview, picking and leads.** Add the preview phase with its own timer (G2, G11), the roster pick (default off), the lead list and the reveal-on-use rule for moves. Fill the sides from the team sheets (G1).
*Test:* B1, B2, B3 pass.

**Step 7. Forced switches and faints.** Add the forced prompt, the forced timer and the logged timeout default (G11). Handle two faints in one turn and mutual faints.
*Test:* A8, A9, A12 pass.

**Step 8. Tick-level entry.** Add `entry_tick` (G6) and replace the landing approximation with the tick schedule of section 2.6. Add the landing damage multiplier as a tick-window effect.
*Test:* A1 (exact ticks), A2 and A10 pass. Remove the approximation.

**Step 9. Attack on a recalled target.** Check and, where needed, extend the target-lost handling so a recalled target counts as lost (section 2.10, rule 1).
*Test:* A7 passes; the hash is the same on three runs.

**Step 10. Win conditions and scores.** Add the turn-limit score for creature counts or HP share (G10) as a second option, and keep Value as the default. Add the draw on an exact tie.
*Test:* B4 passes with both score options.

**Step 11. Lose-on recalled and until-left-field durations (G9).** Add the two events and the duration kind.
*Test:* B8 passes; the abilities test suite still passes.

**Step 12. Presentation.** The slot cards, bench strip, timeline, reasons, forced banner and end screen. Run `hx godot mock` for the battle view and check it at phone and desktop widths.
*Test:* the mock PNG is written; every item in section 6's table is visible in the mock.

**Step 13. AI handlers.** Add the `roster` process to the battle layer of the profiles (section 5), with the preview pick, the voluntary switch and the forced pick. Run the autobattler soak (H4).
*Test:* H4 passes (every battle ends, no hangs); H1 gives a first baseline.

**Step 14. Balance and fairness runs.** Run H2, H3 and H5. Record the chosen numbers in the data, not in code. Write the tuning notes in the task record with `hx task note`.
*Test:* the harness reports are saved; the numbers in section 2.11 are updated or confirmed.

**Optional later steps** (not in the first build): the switch reaction (section 2.7, owner decision), a pick from a larger team, multiple handlers per side, a data-defined pool list (G12), and triggers for arena events (G13).

---

## 10. Open questions for the owner

Each question has a recommended default. The build can start on the defaults.

1. **Roster default.** All six brought creatures enter in 1v1 to 3v3 (recommended), or a pick of fewer? (Section 2.2.)
2. **Switch as a reaction.** Planning-only in v1 (recommended), or a reaction in the window after Reveal, with the normal reaction costs? (Section 2.7.)
3. **Forfeit with a switch.** Forfeit overrides a switch given in the same turn (recommended). (Section 7.2, B5.)
4. **Forfeit in ranked.** Allowed, as a plain loss (recommended). (Section 2.9.)
5. **Moves in the preview.** Moves shown on first use (recommended), or all moves shown in preview. (Section 1.2.)
6. **Energy and aura.** Mapped to Stamina and Legend in v1 (recommended), or a data-defined pool list first? (Section 3.3, G12.)
7. **Primary score.** Value of fainted enemies in v1 (recommended), creature count or HP share later. (Section 2.9, G10.)
8. **Landing damage.** 125 percent (recommended start), tuned in H2.
9. **Turn limits.** 20 for 1v1 and 2v2, 25 for 3v3 and 6v6 (recommended start).

## Summary of what must change first

The arena's core rules need five engine changes, in this order: roster-aware annihilation (G4), a bench state separate from withdrawal (G3), a handler command channel (G14), an instant recall (G5), and the preview and team-sheet sides (G1, G2). The rest are either data (formats, teams, creatures) or small additions (forfeit, events, timers, schema kinds). Every change is also a main-track improvement, not an arena-only feature.
