# Quality pass, December 2026: working log

Branch `quality-pass-2026-12` (from `afb0c6d6`). Autopilot was stopped for the pass (`hx autopilot start` turns it back on). Its 400-seed `sw-upjh` batch was left running in its own worktree.
The staged `.claude/settings.json` change is the owner's: never commit it from here.

## Measuring
- `OverworldFeel` (`src/api/overworld_feel.gd`) adds `feel.*` rows to every overworld harness run: blind steps, outrun moves, backtracking, surprises, idle turns, sites per 100 steps.
- Use `skirmish_seeded` for many seeds: its map is generated from the seed. `skirmish_mirror` and `test_vale` are the same map every time, so their games are alike (not identical: seeds 1 and 2 ran alike, seed 3 did not) and extra seeds say less.

### Baseline (2026-12-25, utility AI on both sides)
| Map | steps a move | outrun % | blind % | revisit % | surprise % | sites per 100 steps | first contact | turns |
|---|---|---|---|---|---|---|---|---|
| skirmish_seeded (8 seeds) | 4.1 | 40.5 | 7.6 | 13.4 | 39.1 | 14.8 | 2.4 | 12.0 |
| skirmish_mirror | 3.9 | 43.8 | 4.8 | 29.0 | 0 | 11.3 | 4 | 16 |
| test_vale | 4.1 | 50.0 | 12.1 | 12.1 | 0 | 0.4 | 1 | 10 |

## Overworld: sight, pace and backtracking (O1, O4, O5, O6)

### What was tried
Batch `b20261225-081713`: `skirmish_seeded`, 8 seeds a variant, utility AI on both sides (`data/sim/variants/pace_*.json`, kept as the record; `hx sim run skirmish_seeded --variant pace_full --seeds 8` repeats one).

| | shipped | survey only | even pace | + claim | full | slow |
|---|---|---|---|---|---|---|
| blind steps % | 7.6 | 0 | 0.6 | 0 | 0 | 0 |
| moves past sight % | 40.5 | 53.1 | 2.1 | 20.8 | 20.8 | 15.2 |
| steps on hexes walked before % | 13.4 | 31.9 | 8.4 | 7.7 | 7.7 | 11.5 |
| sites per 100 steps | 14.8 | 14.0 | 16.7 | 25.3 | 25.3 | 24.3 |
| turns | 12.0 | 13.8 | 11.5 | 11.8 | 10.9 | 12.8 |

- **Half fog alone is not enough.** It ends blind steps, but the AI (and the numbers) still outrun sight and walk back more.
- **Evening out reach and sight** is what stops outrunning (40.5% → 2.1%).
- **Claiming from beside the road** is what stops detours: sites per 100 steps go from 15 to 25.
- The 21% left with claims is three seeds in which both armies ran down the road: road reach (7) is past sight (5) by design, and inside what is surveyed (9).

**Limits.** Eight seeds, AI against AI; the spread is wide (outrun ±12 to ±35). One commander a side, so these games say nothing about remote hire, hills as vantage points or faster caravans: rule tests cover those, play does not yet. The share of fights that were surprises (25 to 63%) is noise at this size.

### What was adopted (the `pace_full` numbers)
- **Pace rule:** a turn over open ground ends within sight of where it began; a turn by road ends within what was made out from there. `tests/sim/test_overworld_pace.gd` checks it for every commander on every core map. The great cross (256×256, base cost 7) is the named exception.
- **Survey** (new stat, commanders and bands): ground and landmarks are made out beyond sight, forces and finds are not. A third knowledge tier beside unexplored and explored; routes and move costs use it.
- **Landmarks** (site flag): towns, forts, mines and depots show from afar; caches, camps and vaults have to be found.
- **Vantage** (ground stat): hills add a hex of sight.
- **Claim** (new stat): a commander takes unowned, unguarded, uncontested sites and caches beside its path. Held sites still have to be entered.
- **Contacts:** where a hostile force was last seen stays on the map for `contact_turns` (3).
- **Hire as an owner action:** a place that hires does so for its owner from anywhere.
- **Caravans move 50** (was 30), as fast as the field commander they feed; the maps' `convoy_movement: 30` overrides are gone, so the band template is the one source.
- **Roads cost 7** (was 5). On the great cross that takes a 50-point commander from 25 to 12 hexes a turn by road. No document gave a reason for the old speed; it followed from a flat −5 on a base cost of 7.

| | movement | sight | survey | claim |
|---|---|---|---|---|
| Field commander | 50 | 4 → 5 | 4 | 1 |
| Outrider | 80 → 70 | 5 → 7 | 5 | 1 |
| Siege captain | 40 | 4 | 3 | 1 |
| Jeff | 45 | 4 | 3 | 1 |

### Rules found wrong on the way
- **Events were told to anyone who had seen the hex at any moment of the turn.** A scout that had passed at dawn was told of a capture at dusk. The turn now keeps a sight log (`OverworldSightLog`: who looked from where, when) and an event is told to whoever saw the hex at that moment.
- **A force that walked out of a standing watcher's sight left no mark.** It is now noted on the hex it stepped to.
- **Contacts depended on list order.** Of two forces stepping at the same moment, the one processed first saw the other where it had been, so the seats were not equal. Contacts now settle once per moment, like claims.

## Playback (O2, O3, O7)
- `OverworldFilm` (`src/api/overworld_film.gd`) turns the observations before and after a turn into frames. A frame is an ordinary observation of its moment, so the map, the minimap and the hex card can show it without a playback mode. It knows only what the player was told.
- Checked against the rules: its own reconstruction of the turn's end matched the real observation in 494 films (11 games on the three small maps, 1 on the great cross; every player's view, the union and the all-seeing one). That check is what found the list-order bug above.
- Cost: 2 to 8 ms a turn on the small maps, up to 74 ms on the great cross; a frame under 1 ms for a player.
- Events now carry what they changed (`cache_picked`, `items_picked`, `feature_converted`, `commander_moved`), so a client can show the state before them.

## The view: one part per job (O2, O3, O6, O7)
`ContextView` was 1,500 lines and mixed the overworld with battles, so the overworld's state moved out of it before anything was added:

| Part | Owns |
|---|---|
| `HexCamera` | Where the overworld is looked at from: hex centres, the plot at a point, plots in view, clamping, zoom about the cursor |
| `HexBoard` | What lies on each hex: site layouts, roads, the lanes forces stand in, the detail bands (`data/ui/hex_layout.json`) |
| `HexFog` | How clearly each hex shows: one number from 0 (unknown) over 1 (made out from afar) and 2 (seen before) to 3 (in sight), which eases to its target. The ground shader, the glyphs and the minimap all read it, so they never disagree. Looks: `fog` in `data/ui/terrain_look.json` |
| `WarRoomPlayback` | The turn being played: time, turn, film per view, battles. It replaced a dictionary that nine scripts read |

- **Half fog on screen:** ground made out from afar is drawn dim and hatched, with its landmarks as ghost glyphs and no owner.
- **The map plays the film:** fog, sites and forces show what the player knew at that moment. A turn in which nothing was seen to happen ends at once.
- **The camera follows** the player's own forces through a turn (setting `follow_moves`, on by default), and stops when the player pans or zooms.
- **Last sightings** are drawn as a broken "?" ring in the side's colour that pales with age, with how many turns ago; never as a token.

## Motion (O8)
- `UiMotion` with `data/ui/motion.json`: how long things take to move or fade, in one table. The **Reduced motion** setting makes them all 0.
- `CameraLag`: a camera glides to where it should be. The overworld, the battle view and the arena use the same one.
- `KeyPan`: held keys pan smoothly at the player's **Panning speed**, in every view that pans.
- Options pages are built from the settings table, so a new setting is one entry there plus its text.

## Names (I1, I2)
- **Rules:** content may give a commander kind or a site kind a pool of names (`name_pool`: 57 officers, 406 frontier places). `OverworldNames` deals them from the match seed, each once, with a random stream of its own, so no other roll changes. A map can name a hex itself (`called`): Angelfall now has Dustwell, Larkspur, Highmoor and Port Halcyon.
- **Squads** are counted as they are raised ("2nd Rifle squad"); the one a commander leads is theirs ("Voss's rifle squad"). Only their own side knows these: an enemy's stays "rifle squad".
- **What a player may know:** the observation carries only names of commanders and places its player has met (`obs["names"]`), so a name never gives a hidden army away.
- **One place for words:** `MapNames` (`src/api/map_names.gd`) turns IDs into words for one viewer: "2 hexes north of Ashford", "the enemy's garrison", "Battle of Millwick", "2nd Battle of Millwick". The event feed, alerts, hex card, panels, battle screen and match log all ask it. Eight scripts had their own version of this before.
- **Sentences are data:** every event line is a row in `locales/en.csv` (`event.ow.*`), and refusals are reason codes with their own rows, so nothing is worded in the rules.

| Before | Now |
|---|---|
| Commander 0 took the a site at (6,1) | You took the mine at Ravenmere. |
| Battle 1 · Commander 2: army 2/6 squads | Battle of Coldstead · Dlamini, field commander |
| Hex (2,4) | East of Westhaven |

### Found on the way
- **The hex card could stretch to the full height of the screen** (1,986 px instead of 192) whenever the screen refreshed under the pointer. Wrapped text is as tall as a column until it is laid out, and the card reported no change once its new text ended up as tall as the old. Fixed in `PinCard`, so the battle's squad card is covered too.
- **Buttons and hints named fixed keys** ("End turn (Space)") although the player can rebind them. A text now says `{key.end_turn}` and `KeyBindings.fill` puts in the player's own key; a test checks that every such name is a real action, and that no other text spells out a key.
- **The main button said "End turn" whatever it did.** It now reads End turn, Play the turn (after reactions), Skip (while a turn plays, and then not in the bright colour) or Next turn (replay), at one width.
- **During reactions the hint line still said "Right click: move there"** over the overworld.
- An unquoted comma cut `mark.spotted_text` short on screen. A test now checks that every row of the locale file is one key and one text.

## What a move will take (O5)
- While a route is drawn, the sites it will take get a dashed ring in the player's colour (pale where a rival could prevent it), and the label counts them: "27 of 50 movement · takes 2". Planned routes show the same rings, so a turn can be checked before it is ended.
- `OverworldOutlook.takes` works it out from the player's own observation with the rules' own tests (`OverworldMovement.takeable`, `claim_contested`), so it cannot promise what the rules refuse, and tells nothing the player does not know. `WarRoomDrafts` keeps the answer per drafted route.

## Look (L2 to L4)
- **Ground has a pattern** besides its colour: woods, ruins, water, stones, tufts, hills, dunes. One table (`data/ui/terrain_look.json`), one packed texel per cell, one shader include (`ground.gdshaderinc`) for the battlefield and the overworld, so a forest looks like the same forest in both. Told apart without colour: `hx godot mock res://src/presentation/mocks/terrain_look_mock.gd` writes the sheet in colour, grey and two kinds of colour blindness.
- **The country around a battlefield** is drawn dimmer and fades out (`_surround`), with a pale line at the field's edge. A battle no longer floats in black.
- **The field keeps clear of the banner,** and the key to its ground goes under it. A panel that lies over the view says so in the layout file (`"covers": true`).
- Cost at 1080p on an RTX 3060: 0.29 ms for a battlefield, 0.58 ms for the overworld.

## Words on the maps
Every text on a battlefield or the overworld now goes through one queue (`LabelQueue`) and one layout (`LabelLayout`), whoever says it: name plates, what a mark means, forecast numbers, a creature's intent, zone names, place names, route costs. Before, eleven places drew their own text over each other's.
- **Ranks:** selected, hovered, own, enemy, note (what a mark means), area, aside (the ground under a creature, said only where there is room). A text tries its places in turn, keeps off squads, tokens, sites and panels, and while a turn plays it keeps the place it had, so none hops.
- **Health goes with the name.** When a plate moves below or beside its squad, its bar goes with it instead of lying over the neighbour. A creature that fights alone has one bar, its own, and no "1/1".
- **Sides and zones in words:** "The centre · unheld", "Rifle squad 8/8 · enemy". Scenario zones can have a `name`.

## Where forces stand on a hex
- **The sizes drawn come from the layout.** `HexLayout` kept 100 thousandths of a hex clear for a token that was drawn at 240, so a commander on a road covered the village beside it, and two tokens on a hex covered each other. The table (`data/ui/hex_layout.json`) now says how large sites and tokens are by how many there are, and nothing else decides it.
- **Movers stand in a row** (`HexLayout.lane`, `stand`): on the road, under the sites, or in the middle of a hex without any. As one comes, the others make room by the part it is there, so nothing jumps. The viewer's own stand on the left and an enemy on the right; however many of one's own are there, an enemy among them is shown before "+1".
- **Sites on a road hex settle together.** Each used to be pushed off the road alone, so three on a straight road ended up on top of each other and shrank to half size. Pushed off each other as well, all 63 road shapes with 1 to 7 sites fit (`test_hex_layout.gd` checks every one at the sizes drawn).

## Sound (L1)
The game had none. It now has 85 cues in 145 files, all synthesised (`.hx/tools/sound/`), and hears itself through one table (`data/ui/sound.json`). GDD 08 §8.9 says what is heard; GDD 04 §4.8 names the parts.
- **Structure:** screens and rules make no sound. Controls get theirs by watching the tree, the map from told events, a battle from the same `BattleFx` that draws it, content from its stats. Orders in the war room now all end in one function (`WarRoomOrders._answer`: status line, log, sound, refresh) instead of eleven copies of it.
- **Mix, measured on 30 s recordings** (`sound_tour.gd`, `measure.py`; LUFS at the shipped volume):

| | first mix | now |
|---|---|---|
| battle: whole / loudest | -29.7 / -22.0 (End turn was the loudest thing) | -26.3 / -18.9 (gunfire is) |
| map | -30.0 / -21.5 | -26.1 / -19.6 |
| arena | -33.4 / -28.8 | -28.8 / -20.7 |
| menu | -30.6 / -24.7 | -31.1 / -26.9 |
| highest peak | -6.7 dBFS | -6.3 dBFS |

- Godot halves a sound that has a place on the screen (it shares it between the two sides), which had put every shot 6 dB under every button.
- **Nobody has listened to it yet.** Whether a sound is pleasant or right cannot be measured: Tools, Sound board plays each one and sets its loudness.
- Settings: four volumes and "Sound in the background" (Options, Sound). A setting now applies only what it touches, so dragging a volume does not set the window up again at every step. Sliders are part of the theme.

### Found on the way
- **Shots in flight were never drawn in the Creature Arena.** Since the overkill tint (sw-pd2l.11), drawing asked every shot for `covered`, which a simulated bolt or lob did not have, so drawing stopped at the first one with an error. Fixed in `BattleFx`; a test draws flights now.
- Five tool scripts each had a copy of the same argument reader: one now (`CliArgs`).

## Panels: the groundwork (I3)
What the panels below are built from; it changed nothing on screen by itself.

- **More of a panel can be data.** A `UiPanel` spec can now hold buttons, toggles, check boxes, dropdowns, chips, icons, lists, rows and sections that fold and stay as the player left them. A control only names an action and its arguments; the screen decides what it does. Button looks are a table too (`buttons` in `styles.json`).
- **A player's layout holds only what they changed.** Any fold used to save the whole arrangement, so the player stayed on that version's layout, and the file was refused as soon as the game gained a panel. Old files still work: a new panel looks for a free place beside what the player moved.
- **Frames can follow each other** (`after`), have their own arrangement in a small window (`small`), and show a word beside the title (`set_note`).
- **Fixed:** the Selection panel stayed hidden after a commander was picked until the mouse moved, because a hidden control does not report that it grew.
- **Fixed:** a panel's `reload()` ran Godot's own `GDScript.reload()`. It is `forget()` now, here and in the theme and sound tables.

## The war room's panels (I3, I4)
- **Each panel is a table and a model.** `data/ui/panels/*.json` says which widgets it has; a model that only reads (`SelectionModel`, `CommanderList`, `EventFeed`) gives the words and numbers; `WarRoomActions` turns a press into an order. `command_panel.gd` with its eleven signals and `battle_alerts.gd` are gone.
- **Selection:** an army is a row of pictures, lit when the squad fights. What the site at a route's end offers is a list of toggles, each with its reason when it cannot be done. A hex with one site shows it without selecting it, so a right click no longer sets that site's rally point by accident.
- **Events by turn,** newest first, what matters at the head. A line goes to its place.
- **"2 without orders (N)"** beside End turn goes to the next commander that waits.
- **Arrangement:** what you command on the left, where it happens on the right. The map's texts and hover cards keep clear of the panels.

## Owner's requests of 26 December
- **Options keep their size.** The help line under the settings reserved a guessed 46 px; three-line texts made the dialog grow and jump on hover. `UiHelpLine` measures every text it may say at its own width and keeps that much room. The main menu and the skirmish setup had the same fault and use it too. `test_the_dialog_never_changes_size` points at every setting of every tab, at two window sizes.
- **Random lineups bring four abilities** each (`ArenaAI.drawn_loadout`), and the strip shows how full each loadout is.
- **Creatures are dragged into place** in the Creature Arena, on the field and from their cards; the recruit window's lineup is arranged the same way. The view could already do it (the main game's deployment): the arena had never told it which squads may be dragged.
- **The UI tour drags with real pointer events** and ignores the pointer of whoever is at the computer. That found what the unit tests could not: a portrait kept drags from reaching its card.

## The opponent: style and difficulty (I5)
- **Two choices instead of one**, side by side, each with one line at rest and its details on hover. The setup opens on the last choice of the session, and its size no longer depends on what is chosen.
- **Every map has a preview:** the minimap's own picture with starts and owned sites, size, players, number of sites, and "New terrain" for maps the seed makes. The great cross takes a second to generate, so large maps are made on a worker thread.
- **Measured before labelled** (`skirmish_seeded`, 40 matches a case, both seats, against the plain AI):

| | score |
|---|---|
| the same (control) | 0.50 |
| no reserves | 0.21 |
| orders for one squad a turn / two | 0.20 / 0.25 |
| no reserves and orders for two (**Easy**) | 0.23 |
| fuzz 40 / fuzz 80 | 0.57 / 0.50 |
| Aggressive / Defensive | 0.57 / 0.51 |
| `risk` 0.6 / 0.4 | 0.65 / 0.64 |
| the factory's two best profiles (run `f20261114-120625`) | 0.68 / 0.71 |

- Limits do not add up: no reserves and little attention together are no weaker than either alone.
- **Found on the way:**
  - The replay's picker made the opponent's name from its ID, and its tip spelled out the key V.
  - **Players 3 and 4 had no colour:** on the great cross both were off-white on the map, and the gold of one's own on the minimap. They are lilac and white now, chosen by measured distance (also for colour-blind eyes) from both sides, the neutral, the gold and every ground; player 4 is square like player 2.
  - **"Continue" offered a save that could not be loaded.** A save holds orders, so it only plays out with the content it was made with. Saves and match logs now say which that was, and the menu greys out what it can't open, with the reason.

## Fair sides: the seat that won before the first shot
Measuring the difficulties showed it: with the Aggressive style on both seats, player 2 won 15 of 16 decided matches (20 seeds of `skirmish_seeded`). The player is always seat 1, and the Aggressive opponent runs.

- **Where it was decided:** in the first battle of nearly every match, two rifle squads against two on the open field (`ow_field`). One squad against one was exactly even; two were not, from the first tick.
- **How it was found:** a battle between equal sides, with every unit compared to its twin at the other end after every tick, prints the first difference in each column. Each cause moved that tick further back, until there was none.

| Cause | First difference |
|---|---|
| Both sides dealt their squads from the top of the field: a reflection, not a half turn. Only `duel_crossroads` was right, its second list reversed by hand. Deployment areas also sat half a metre north of the centre, and a tie beside a taken point went to the top left corner | tick 1 |
| Searches for a firing position (2 a tick) came from one list, side 1's units first, and units looked again on ticks set by their row in the table | contact (tick 87 to 251) |
| A dead unit's row was filled with the last row, always one of side 2's, which shuffled who fires first in side 2's squads | the first death |
| Two sides walking to one zone centre, which lies on the corner of four cells, took the same cell of the map instead of mirrored ones | tick 304, the first bend of a route |
| None left: five different squads a side, running or walking, for the enemy or for the zones, end as exact mirror images | |

- **After:** seat 1 to seat 2 won 9 to 7 (Aggressive), 7 to 9 (Balanced), 8 to 8 (Defensive). `test_fair_sides` keeps it so and names the tick, the units and the column that break it.
- A workshop gate had written the bias down as a known residual ("side b keeps five of eight, one fewer than side a"). It is gone: both keep six.
- **Left:** the open field's woods and ruins mirror left to right, not by a half turn, so equal armies with scouts are not exactly even there (`sw-mv0m.9`).
- **Found on the way:** reading a battle that had just ended by score or time could read another squad's units, or none (a script error), because the loser's units had left and the lists by squad were old.

## The last tour (76 screens at three sizes)
- **1280×720 and 1280×800:** nothing outside its frame, nothing cut.
- **1280×720 at 150%** had 276 findings, all from four frames that a small window narrows below what they hold: the battle's Squad panel showed "Neutral 5" for 52. Those frames have a size of their own there now (`small` in the layout tables), and the arena's recruit window leaves room for the buttons under the lineup. What is left are the hint lines at the bottom, which end in "…".
- **The tour's drag of a creature's card** landed wherever the computer's own pointer rested, because Godot asks the system for the pointer when a control is dropped. The tour moves its window under the pointer for that.

## Plan (order of work)
1. **Overworld sight and pace (O1, O4, O5, O6).** Done.
2. **Playback truth (O2, O3, O7).** Done.
3. **Camera (O8).** Done.
4. **Names (I1, I2).** Done.
5. **Sound (L1).** Done; needs the owner's ear.
6. **Look (L2 to L4).** Done.
7. **Panels and setup (I3 to I6).** Done.
8. **Fair battlefields.** Done; found while measuring the difficulties.

What is left is in `02-handoff.md`.
