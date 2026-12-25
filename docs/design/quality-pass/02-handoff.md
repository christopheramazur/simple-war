# Quality pass: hand-off

Written 26 Dec 2026, when the usage limit stopped the work. What was done and
why is in `01-log.md`; this is what is left, and the design for it.

## Where it stands

- Branch `quality-pass-2026-12`, draft PR 3. Steps 1 to 6 of the plan are done
  (fog and movement, motion, names, map look, sound).
- Step 7, panels and skirmish setup, has its **groundwork only**: the widgets
  (`UiPanel`, `UiChip`, `UiIcon`, `UiFold`, `UiBars`, the `buttons` table in
  `styles.json`), frames that follow each other (`after`), a small window's own
  arrangement (`small`), a word beside a frame's title (`set_note`), and player
  layouts saved as changes only. **No screen uses the new widgets yet**, so the
  war room looks as it did.
- The full suite last passed at `36ccfd3d`, before the groundwork. Since then
  only the tests of the touched parts were run. Run it before merging.

## Next: the war room's panels as data

**Selection.** Replaces `command_panel.gd`. A read-only `SelectionModel`
(`commander(cid)`, `band(did)`, `hex(plot, fid)`) returns a Dictionary that names
its spec: `selection_commander`, `selection_band` or `selection_hex` in
`data/ui/panels/`. One `UiPanel` shows it.

- Commander: movement as text and bar; what the site at the route's end offers,
  as toggle rows (lit = planned, again = cancel); the army as chips, where a
  click chooses whether a squad fights (hand-picked list, empty = preset `none`,
  the own squad's chip sets `lead`); "Hand-picked" in the preset list while a
  list is set; reinforcements folded with a count.
- Band: place, chips, heading, sight, moves, Halt.
- Hex: one line for ground and road; sites as rows with their glyph. A hex with
  one site shows its details without selecting it, so a right click does not
  silently set that site's rally point.
- `WarRoomActions`: one table from action name to method, through `room.orders`
  and `room.contexts`, in place of `CommandPanel`'s 11 signals. A test checks
  that every action in the shipped war room specs has a handler.

**Commanders** (status: in battle, moving, no orders) and **Battles** (whole
names, "Pin" instead of "PiP") become specs too.

**Events.** One `EventFeed` model in place of `BattleAlerts` and `messages`:
turn headings, newest first, repeats as "×n", alerts as entries marked new. A
click goes to the battle, or to the place on the map. Open question: feed lines
link glossary terms now, and clickable rows would lose that.

**Commanders without orders.** A button beside End turn, "1 without orders",
that goes to the next one; key N is free.

**Hex card.** Not over a dialogue, and not over the route's cost label.

**Shipped arrangement** (`data/ui/layouts/war_room.json`, not changed yet):
commanders top left with selection `after` it; minimap top right with battles
`after` it; events bottom left, folded in a small window; orders and replay stay.
This keeps the map's right side free, where a route's end now lies under the
Selection panel at 1280×720.

## Then: skirmish setup

- Split the opponent's style (Balanced, Aggressive, Defensive) from a difficulty
  level held as data: masks, fuzz and limits only, never cheats (GDD B1Q9). Show
  with `hx sim run` variants that the levels differ in strength.
- A map preview drawn by `OverworldMinimap`, with size, players and sites.

## Tests that pin the old panels

`test_war_room_feature_select`, `test_war_room_owner_actions`,
`test_war_room_overworld_playback` (125 to 185), `test_war_room_readability`,
`test_angelfall_ui`, `test_ui_layout`, `test_battle_alerts`, `test_battle_feed`,
`test_match_replay` (195 to 225), `test_war_room_refresh`,
`test_war_room_reserves`, `test_war_room_ui` (620 to 650),
`sim/test_overworld_payload` (`CommandPanel.sight_text`). The file lists in
`test_ui_strings` (`SOURCES`) and `test_ui_styles` (`SCREENS`) name the scripts
that go. The UI tour presses buttons by their text.

## Found, not fixed

- `inspect_plot` gives detachments no `band`, so the hex card always says the
  unknown word for one. Add it, and `tmpl` to `_feature_facts`.
- An unaffordable owner action has its reason as an English sentence; it should
  be the code `OverworldOwnerActions.NO_VALUE`.
- English still in code: `pin_card.gd`, the outcome banner in
  `war_room_log_presenter.gd`, order notes in `war_room_orders.gd`.
- `replay_viewer.gd` labels zones "P1", "P2"; `options_screen.gd` says it runs
  standalone but has no scene.
- `arrive` also captures an ally's site.

## Not checked

- **Nobody has listened to the sounds.** They were only measured. Tools, Sound
  board plays each one.
- An exported build with sound, and whether it holds the package art.
- The new frame rules by eye: only tests cover them.

## Before merging

- GDD: 08 §8.2, §8.3, §8.3a ("As built" still says a layout missing a panel is
  not used), §8.5; 04 and 03 for the panel spec, `buttons`, `after`, `small`,
  `whole` and the changes-only layout file. Decision log, `data/ui/` unit.
- Bring the PR text up to date: it predates motion, names, map look and sound.
- Saves and replays from before this pass do not load (the content hash
  changed). Say so in the PR.
- Remove the worktree `qp-base` with `hx worktree remove`, and the empty folder
  `tmp_probe/`.
- Autopilot is stopped (`hx autopilot start`). Its `deploy_drill` batch
  `b20261225-060116` for `sw-upjh` was left running: compare `tune_p1_short0`
  with `deploy_smart` and `tune_p2_short0` with `deploy_p2`, then close the bead.
