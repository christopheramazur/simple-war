# 12 Controls research: radial menus, context commands and hotkeys

Goal (owner, sw-l1su): command each creature each turn with one click, or
two for a complex maneuver, and make the archetype maneuvers (dodge, dash,
charge, brace) commandable. This note reads established designs and turns
them into the arena's control scheme; section 5 is what was built.

## 1. Radial (pie) and marking menus

- **Direction beats distance.** Pie menus put every item at the same
  distance from the pointer, so selection depends on direction only; Fitts's
  law favours them over linear menus (large targets right next to the
  pointer). Callahan, Hopkins, Weiser and Shneiderman measured them about 15%
  faster with fewer errors than linear menus (CHI 1988;
  https://en.wikipedia.org/wiki/Pie_menu,
  https://blog.dshr.org/2018/05/pie-menus.html).
- **Item counts.** Even counts up to 8 (12 at most) work well; marks stay
  accurate on 8-item menus up to two levels deep, 4-item menus up to four
  (Kurtenbach and Buxton; https://billbuxton.com/MMUserLearn.html,
  https://research.autodesk.com/app/uploads/2023/03/the-limits-of-expert.pdf_recyw5wL6ekPqcE4Q.pdf).
  Keep each ring at 8 and avoid nesting where a hotkey or a target click
  can carry the second choice instead.
- **Press-hold-release and the novice-to-expert path.** A marking menu pops
  up only after a short press-and-wait; an expert who knows where an item
  sits just flicks that way and releases, without waiting. Marks were about
  3.5 times faster than menu selection, and experts still pop the menu now
  and then to refresh their memory
  (https://www.microsoft.com/en-us/research/?p=286127,
  https://people.eecs.berkeley.edu/~fox/summaries/ui/marking_menus.html).
  That only works when **an item always sits in the same direction**: the
  ring must have fixed slots, not a list that reflows with what a creature
  happens to have.
- **Click-click versus hold-release.** Both should open the same ring:
  click-click for learners (and touchpads), hold-drag-release for experts.
  A release (or click) in the centre cancels; Valve's radial guidance also
  asks for an easy way out without activating anything
  (https://partner.steamgames.com/doc/features/steam_controller/radial_menus).
- **Learnability caveat.** Pies are harder to learn than linear menus at
  first (https://en.wikipedia.org/wiki/Pie_menu), so every wedge shows its
  name and its hotkey, and the hotkeys reach the same commands.

## 2. RTS context commands and hotkeys

- **Smart right-click.** The right button on a target does the obvious
  thing: ground moves, an enemy attacks. It is never a silent order on the
  unit's own body: SC2 and WC3 treat a right click on an own unit as
  follow/assist or nothing. Attack-move ("A then click", fights everything
  on the way) and shift-queued orders round it out
  (https://liquipedia.net/starcraft2/Micro_(StarCraft),
  https://www.beyondallreason.info/commands/attack).
- **Ability targeting with auto-approach.** WC3 and Dota: an ability aimed
  past its cast range makes the unit walk until it is in range, then cast
  (https://www.hiveworkshop.com/threads/cast-range-object-editor-range-vs-actual-max-range.355348/post-3633576);
  Dota Underlords likewise walks a caster toward a target before casting
  (https://dotaunderlords.fandom.com/wiki/Ability). The order belongs to
  the simulation (a pending cast that fires once in range), not to the UI.
- **Command card and grid hotkeys.** SC2's grid layout maps the keyboard
  to the command card's positions (Q top left, and so on), so the hand learns
  positions, not letters
  (https://us.forums.blizzard.com/en/starcraft/t/please-share-your-protoss-keyboard-grid/622,
  https://tl.net/forum/sc2-strategy/404476-fleet-keys-refined-hotkey-systems).
  MOBAs keep abilities on Q W E R. Mnemonic keys (H hold, A attack, M move)
  stay common for orders.
- **Quick cast.** A key pressed with the pointer already over a valid
  target casts at once (one keystroke); with nothing valid under it, it arms
  the aim and the next click targets (two actions).
- **Control groups and cycling.** Number keys select units and Tab cycles,
  so a unit is chosen without a click.

## 3. Turn-based tactics

- **Click a unit, see your options.** Show movement and attack reach on
  selection so the player instantly knows what is feasible
  (https://nexe.gamedev.net/forums/topic/675460-question-regarding-ui-turn-sequence-in-tbs-games).
  XCOM 2 colours the reachable area by how much of the turn it costs and
  lets the player hover a tile before committing
  (https://www.gamepressure.com/xcom2/movement/za848f).
- **Telegraph honestly, prefer clarity.** Into the Breach's team put
  clarity first, "sacrifice cool ideas for the sake of clarity"
  (https://gamedeveloper.com/design/-i-into-the-breach-i-dev-on-ui-design-sacrifice-cool-ideas-for-the-sake-of-clarity-every-time-).
  A preview of our own side's feasibility may use only what the player
  knows now: current positions, reach and range, the creature's own pools
  and cooldowns, never the opponent's plan.
- **One-click move-and-act.** Tactics games fold the approach into the
  action: target an enemy out of reach and the unit walks up and acts, with
  the preview saying so before you commit.

## 4. Recommendations for the arena

1. **Right-click never silently orders on an own creature.** On the
   selected creature it opens that creature's ring; on another own creature
   it selects it.
2. **One gesture per creature.** Right-press on an own creature and drag:
   releasing on a foe attacks it, on the ground moves there, on an ally
   guards it. No prior selection needed. Pausing on the target (HOLD_S)
   opens that target's ring for the dragged creature, picked on release: the
   two-step complex order in one stroke.
3. **Fixed 8-slot rings** (compass slots) so flicks become muscle memory:
   own ring N fight freely, NE/E/SE abilities 1-3 (Q W E), S hold, SW fall
   back, W the archetype maneuver, NW advance. Target rings keep the
   abilities in the same three slots and the maneuver in W (charge at a foe,
   dash to a spot). Empty slots stay empty, so nothing moves.
4. **Feasibility in every ability label and the intent line**: in range,
   closes N m first, or out of reach (disabled), judged in the API from the
   current positions only.
5. **Approach-then-cast in the sim**: an ability use flagged `approach`
   waits as a pending cast and fires the first tick it is in range; the
   `use` order walks the creature in.
6. **Maneuvers as orders**: an order may say `"maneuver": true` (use it now)
   or `false` (hold it back); without it the creature judges.
7. **Remappable keys** (GUIDE, DefaultKeys.arena_commands) shown in the
   Controls help: Q W E abilities (quick cast under the pointer), D
   maneuver, A attack, M move, G guard, H hold, F fight freely, B fall back,
   V advance, T high ground, 1-3 select a creature, Tab / Shift+Tab cycle.

## 5. As built (sw-l1su.97, .98, .100, .101, .102)

| Action | Clicks |
|---|---|
| Attack a foe, move, guard (any creature) | 1 right-drag from the creature to the target |
| Same, creature already selected | 1 right click on the target |
| Ability on a foe in reach or closable | 1 key (pointer on the foe) or 2 (key, click) |
| Hold, fall back, fight freely, maneuver | 1 key, or a ring flick (press, flick, release) |
| Complex: dash to a spot, charge a foe, ability on a target | 2: drag to the target, pause, release on the wedge |

See `src/presentation/arena/arena_plan.gd` (the seat's order vocabulary) for the rings and keys,
`ArenaMatch.use_check` for feasibility and `BattleState.pending_casts` for
approach-then-cast.
