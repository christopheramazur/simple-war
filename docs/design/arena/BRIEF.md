# Creature Arena side project: brief for the design write-ups

**What it is:** a side project inside Simple War. It is a creature-battle scenario in the style of the well-known monster-collecting battle games. We use it to build a flexible framework for scenarios and battle rules, tested on cases that everyone recognises. It is **not** a release, and it must not use anyone's intellectual property.

## Legal line (hard rule)

- **Allowed:** game mechanics in general terms. Examples: elemental type matchups, move points, switching, status conditions, weather, abilities.
- **Not allowed:** any franchise name, creature, character, move name, item name, logo, art, sound or location.
- **Use our own names:**

  | Use | Not |
  |---|---|
  | "creature" | the franchise's word for them |
  | "capture orb" or "recall beam" | the franchise's ball |
  | "handler" | trainer |
  | elements such as Ember, Tide, Bloom, Volt, Stone, Gale, Frost, Venom, Mind, Shade | the franchise's type names |

- **Invent original creatures and moves** for every example: "Cindermole", "Burrow Strike", "Shellguard". Never take or trace a franchise one.

## Where it sits in Simple War

- **The game:**
  - a Godot 4.7 RTS/WeGo hybrid;
  - deterministic fixed-point battle simulation;
  - data-driven JSON content packages;
  - squads of units with orders, abilities, reactions and pools (resources);
  - battle terrain;
  - an overworld that starts battles.
- **Read first:**
  - `Game Design Document/README.md`, then:
    - `02 Rules Spec.md` (battle rules);
    - `03 Data Model.md` (the package schema);
    - `04 Systems Architecture.md` (sim layers, determinism, the client/server split);
  - `docs/reviews/2026-11-23 sim data-oriented review.md`.
- **Code to look at (read, don't change):**
  - `src/sim/battle/`: abilities, effects, pools, reactions, deploy, terrain, damage, target policy, formation, movement;
  - `src/sim/effects/`: stats and modifiers;
  - `src/sim/triggers/`: the scenario triggers vocabulary;
  - `src/api/workshop/`: the behaviour workshop that runs scenarios and variants;
  - `src/api/utility_battle.gd`: the utility AI;
  - `data/packages/core/`.
- **Map, don't reinvent:**
  - **Units and squads:** a creature is probably a one-unit squad, or one unit.
  - **Commands:** a handler's commands are orders and reactions.
  - **Resources:** move points, energy and aura are pools.
  - **Recall and deploy:** these are deploy, reinforce and leave.
  - **Types:** element types build on data-driven damage types and resist stats (sw-l10).
- **Name the gaps:** say what the engine lacks and what would need to change.

## How to write

- **Audience:** the owner (the game's designer) and the agents who will implement this.
- **Style:** plain English, short sentences. Use headings, numbered rules, tables and small JSON sketches of proposed data. Leave out filler and marketing tone.
- **Length:** about **10,000 words**.
- **Required sections:**
  1. What the player sees and does.
  2. The rules, precisely, with numbers to start tuning from.
  3. The data: JSON sketches in the style of the package format.
  4. Engine mapping and gaps, with file references.
  5. AI and autobattler behaviour, where relevant.
  6. Presentation and clarity: what must be visible, and how.
  7. Test scenarios for the workshop and harness: concrete set-ups and expected outcomes.
  8. Main-track payoff: what this gives Simple War's own battles.
  9. A build order: small, separately testable steps, each roughly one task-sized bead.
- **Determinism:** fixed-point integers, no floats in the sim, the same seed gives the same result.
- **Data as data:** no scripts in content.
- **Write only your one file** under `docs/design/arena/`. Don't edit code, the GDD or beads, and don't commit.
