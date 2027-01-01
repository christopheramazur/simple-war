# 8. UI and UX

How every screen should present information and take input. Vision and Pillars ("Input and UI", R1Q4, R8Q10) sets the goals: input-agnostic controls, a configurable HUD, scalable text, colour-blind-safe palettes, never colour alone, the untimed option. Systems Architecture §4.8 records what the war room does today. This document turns those goals into rules a screen can be checked against.

**Status: settled (sw-nlv4.16, 2026-12-04; decision log, "Decision: UI and UX rules").** Numbers marked "our call" are starting values to tune in playtests. The rules come from three research notes in `docs/design/ui-ux/` (information hierarchy, layout and scaling, menus/input/accessibility). Where a number is "our call" rather than a published figure, it says so. The first audit against these rules, with screenshots, is `docs/design/ui-ux/audit-2026-12-04.md`. UI aesthetics (art direction) remain a separate pass (Vision, Presentation direction; R4Q22, R8Q11): this document covers layout, hierarchy, input and feedback, not style.

## 8.1 Disclosure tiers
Every datum on a screen belongs to one tier. Mixing tiers is what overfills screens.

| Tier | Holds | Test |
|---|---|---|
| **Rest** (always shown) | State the player needs to choose the next action | Would a wrong decision follow if this were hidden? |
| **Hover / focus** | The why behind a number or icon | "What is this?" or "Why this value?" |
| **Click / select** | Managing one thing (a squad, a feature, a battle) | Does the player need to change something? |
| **Own screen or submenu** | Setup, comparison, reference, history, tools | Rarely used, or needs more than one panel of room |

- **Rest shows one to three values per object**, chosen by how often they decide something. A squad at rest: strength, health, current order and one alert flag. SIMPL pools, fire modes, sight and effects are hover or card content.
- **Prefer a bar, glyph or count at rest; put the exact number in the tooltip.**
- **At most two levels of disclosure** below rest (tooltip, then nested tooltip or card tab). Deeper than that, players get lost.
- **Never hide what happened.** Losses, captures and refusals always reach the event feed with a reason; disclosure only hides secondary detail.
- **Nothing essential lives only in a hover.** Controller and touch have no hover: the same content is reachable by focus or an inspect button.
- **Per-stat rule:** acted on every turn → rest; checked when something looks wrong → hover; edited → click; compared across many objects → its own screen.
- **Developer and debug information** (file paths, template ids, seeds, profile internals, match-log locations) is never at rest on a player screen. It goes behind a debug toggle, the War Data tools, or an "Advanced" disclosure.

## 8.2 Layout and scaling
- **Base resolution 1280×720** (Steam Deck 1280×800 is the design target). Stretch `canvas_items`, aspect `expand` (already the project settings). `Window.min_size` is the base size.
- **Every screen fits 1280×720 at 100% UI scale with no horizontal scrolling and nothing clipped.** Vertical scrolling is allowed inside a bounded region (a list, a feed, a card body), never for the screen as a whole.
- **UI scale** (`content_scale_factor`) may not shrink the logical viewport below 853×480 (our call: that is 150% at 1280×720, the largest supported combination). Choices that would are greyed out with the reason. 200% needs a window of at least 1920×1080.
- **Text:** 12 px is the smallest size at the 1280×720 base (Valve's recommended size at 1280×800; its hard floor is 9 px). Body text 14 px, headings 16 px and up. Measured as rendered height, not the font-size number.
- **Hit targets:** at least 24 px on a side for mouse (WCAG 2.2); buttons 36 px tall, list rows 32 px, icon buttons a 32 px hit area even if the art is 16 px (our call). Touch-first screens 44 px.
- **Contrast:** 4.5:1 for normal text, 3:1 for large and disabled text, 7:1 in the high-contrast theme. Text drawn over the map or battle view has a solid or semi-opaque backing.
- **Lines** of prose at most about 80 characters. Left-aligned, sentence case.
- **Menus and dialogs** are centred columns 440–640 px wide at base (our call). A dialog's body scrolls inside a bounded region; its action buttons (Back, Apply, Close, Start) are **pinned outside the scroll** and always visible.
- **A dialog keeps its size** (quality pass, 2026-12): pointing at things, scrolling and changing tabs never resize or move it. A line whose words change with the pointer (what a setting, map or difficulty means) is a `UiHelpLine`: it takes room for the longest text it may say, up to four lines. A page longer than the dialog scrolls.
- **Side panels** (menus, editors; the war room uses floating panels, §8.3a) have a fixed width (300–380 px at base) and scroll inside. They never resize with their content and never scroll horizontally: long text wraps or ends in an ellipsis with the full text in a tooltip.
- **On wide screens**, extra width goes to the map or battle view; menus and dialogs stay centred at their maximum width; HUD clusters anchor to the window edges.
- **Godot:** containers, size flags and `custom_minimum_size` decide layout; code never sets `size` or `position` on a container's child. Autowrapped labels always have a width. `clip_text` is replaced by `OVERRUN_TRIM_ELLIPSIS` plus a tooltip. One `ScrollContainer` per panel.

## 8.3 Screen structure
- **One contextual panel for the current selection.** It changes content with the selection and the context (overworld, battle, playback); it does not stack every section at once. A battle in focus shows battle content, not overworld movement or battleforce settings.
- **Tabs** for peer views of one object (at most five, the common one first, on one row). **Collapsible sections** for optional detail inside one view, closed by default, remembering the player's last state.
- **A persistent top bar** in the war room holds what is true all game: turn and phase, the player's side and resources or score, and End turn with a count of things still unordered. End turn is always visible and never covered by a tooltip, alert or dialogue.
  - **The main button says what it does now** (quality pass, 2026-12): "End turn" in Planning, "Play the turn" after the reactions, "Skip" while a turn plays (then in the plain button style: the turn is the thing to watch), "Next turn" in a replay. It keeps one width, so nothing beside it moves.
  - **Value** (built, sw-f7ud) comes first, at the left end: what the player holds and what its sites pay a turn ("Value 12 (+5 a turn)"), in every context. While a turn plays out it stays at what the turn began with. A replay view of several players lists each one's.
  - **"2 without orders (N)"** (quality pass, 2026-12) stands beside End turn while commanders wait for an order this turn: not in a battle, no route and nothing else to do. A press, or the key, goes to the next of them. It is a reminder only: End turn never asks.
- **The event feed is its own region**, not the bottom of the selection panel. As built (quality pass, 2026-12):
  - **By turn, the newest first**, each under its number. In a turn, what matters comes first: a battle begins (⚔) or ends (■), you lost squads or a commander (⚠). The rest follows as it happened.
  - **Every line is a sentence** from the locale file with names filled in: "You took the mine at Ravenmere.", "A battle begins 2 hexes north-east of Coldstead." The same line several times in a turn is said once, with "×3". One type size for every line.
  - **A line that is about a place or a battle is a button** that goes there: to the battle while it lasts, else to the hex, which it selects. A line about neither is plain text, and only there do game terms link to the glossary.
  - **New lines** are what matters in a battle the player is not watching. They stand out by colour beside their sign, and the panel's title counts them ("2 new"). They stop being new when the player goes there, or after the time set in Options ("until marked as seen" puts a button in the panel).
- **No modal over a modal.** Modals are for destructive confirmations and end-of-match results. Help, options and lists open as single overlays with one Back.
- **Detail by zoom in the battle view** (sw-iqil): what a unit gets depends on how many pixels a 2.6 m soldier has at the current zoom. Under 11 px (a whole field in view), a squad is one team-framed counter with its icon over a dot per unit, its name and its health. From 11 px, each unit is its still icon with its own health bar and status tray. From 26 px, units with animated art are drawn animated, facing their way, with their kit. Sprite sheets carry mipmaps and filter linearly, so a shrunken soldier does not shimmer. A unit's height is the same at every detail level (sw-iqz6.9): its still icon and its animated sprite stand the same height in metres at the zoom, and it is never lifted for its ground level (a pennant shows the level). Nothing resizes a creature (its squad's count, a death, a neighbour); a size that means something in play is shown by a mark, tint or outline, and a real change of size comes from an effect in the data.
- **Floating text in the views** never overlaps other floating text, whoever says it (quality pass, 2026-12): name plates, what a mark means, forecast numbers, intents, zone and place names, route costs. They go through one queue (`LabelQueue`) and one layout (`LabelLayout`).
  - **Ranks:** selected > hovered > own > enemy > note (what a mark means) > area > aside (worth saying only where there is room). What has no free place collapses to a glyph or yields.
  - **Places:** a text tries its places in turn (a plate: above, below, right, left of its squad) and keeps off squads, tokens, sites and panels where it can. While things move it keeps the place it had.
  - **A squad's health bar goes with its name.** One that fights alone has its unit's bar only, and no count.
- **Whose it is, in words** (quality pass, 2026-12): "You", "the enemy", "the guards", never "P2", except where a replay shows several players. An enemy's plate says so ("Rifle squad 8/8 · enemy"). Zones are named by the scenario (`name`) and say who holds them ("The centre · unheld").

- **Names, never IDs** (quality pass, 2026-12): a commander, place, battle or squad is called by its name everywhere ("Dlamini, field commander", "Battle of Coldstead", "2nd Rifle squad"). Somewhere without a name is told from the nearest place the viewer knows ("2 hexes north of Ashford"); a grid reference appears only far from every known place. `MapNames` is the one place these words come from.

### The overworld view (quality pass, 2026-12)
- **Fog in four steps**, one brightness for a hex's ground, sites and minimap cell: in sight (full), explored (dimmed, as last seen), surveyed (dimmer and hatched, with landmarks as ghost glyphs and no owner), unknown (dark). A change fades over `fog_fade`. The looks are data (`fog` in `data/ui/terrain_look.json`).
- **Battlefields** with fog of war (Rules Spec §2.16) use three of those steps: in sight, explored (dimmed, no units) and unknown (black, with objectives marked on it). They fade the same way (`FieldFog`; `field_*` in the same file).
- **Last sightings** of hostile forces are a broken "?" ring in the side's colour that pales with age, with how many turns ago ("-2"). They never look like a token.
- **A turn plays as it happened:** fog, sites, forces and the minimap show what the player knew at that moment. A turn in which nothing was seen ends at once.
- **The camera follows** the player's own forces while a turn plays (setting "Map follows your moves", on by default), until the player pans or zooms.
- **Detail bands** by hex size (`labels` in `data/ui/hex_layout.json`): glyphs only, then rings and badges, then names of places and commanders. At the default zoom names show. The hovered or selected hex says its place and its sites on a plate.
- **Badges** on every force: the side's number above, its squads below; the same for commanders, garrisons and caravans.
- **Where forces stand:** side by side in one row, on the hex's road, under its sites, or in the middle of a hex without any. The viewer's own are on the left, an enemy on the right, up to three and then "+n"; every side there is shown before any has a second one. A token is as large as their number allows and never covers a site or another token. When one comes, the others make room as it walks.
- **Names keep clear:** a place's name stands at the top of its hex, else below it, and is left out where only a panel or a token would be in its way. A commander's name stands under its token, else beside or above it.
- **What a move will take:** the sites a drawn or planned route takes have a dashed ring in the player's colour (pale where a rival may prevent it), and the route's label counts them ("27 of 50 movement · takes 2").

### The ground (quality pass, 2026-12)
- **Pattern before colour:** each terrain has a base colour, a roughness and a pattern (woods, ruins, water, stones, tufts, hills, dunes), the same on the overworld and in battle (`data/ui/terrain_look.json`). Patterns tell terrains apart without colour (sheet: `Mocks/terrain_look.png`).
- **A battlefield lies in its country:** the ground goes on around it, dimmer and fading, with a pale line at the field's edge.
- **The field keeps clear of what covers the view** (panels, the phase banner). Its key of terrains stands under it.

### Motion
- How long things take to move or fade is one table, `data/ui/motion.json` (`UiMotion`). **Reduced motion** (Options, Accessibility) makes every entry 0: changes show at once.
- Cameras glide to where they should be, the same way in the overworld, battles and the arena. Held keys pan smoothly, at the player's **Panning speed**.

## 8.3a Floating panels (war room)
Owner direction 2026-12-04 (decision log, "Floating panels"): in the war room the overworld or battlefield **is the screen**. Panels float over it, small and single-purpose, where the player puts them. The model is the widget layouts of RTS games such as Beyond All Reason (Spring's tweak mode): fixed during play, arranged on purpose.
- **The view fills the window.** No column takes width from it. Panels are drawn over the view with a solid backing (§8.2 contrast), and the battle camera fits the field to the whole window.
- **Small panels, one job each:** Turn (the top bar), Battles (each with its state, reserves that could join, and Pin for a small view of it), Commanders (each with what it does this turn), Minimap (the whole overworld: explored land, owners, own commanders, battles and the view's rectangle; a click or drag centres the camera on that plot), Selection (the selected commander, force, convoy or site, or the hex), Orders (battle orders and deployment), Events (the feed, §8.3), Squad (the focused battle's score and zone, and the squad looked at). Each declares the contexts it shows in (overworld, battle, playback). A panel with nothing to show is not there.
- **A panel is a table, not a script** (quality pass, 2026-12): `data/ui/panels/<name>.json` says which widgets it has, in what order and under which condition; a model (a dictionary of ready words and numbers) fills them; a press names an action, which one table in the war room carries out (`WarRoomActions`). Selection, Commanders, Battles and Events are made this way (Data Model 03 §3.5).
- **Pinned by default.** During play a panel cannot be moved or resized, so a misclick on its frame does nothing. Its title bar only folds and unfolds it.
- **Arrange mode** unlocks every panel: hold **F10** (panels unlock while it is held) or tap it to toggle; the game menu has "Arrange panels" for players who cannot hold a key. In arrange mode each panel shows an outline, a drag title and a resize corner; panels snap to the window edges and to each other (8 px); a hint line says how to finish. Esc or F10 ends it. Game input on the view is paused while arranging.
- **Grouping (nesting):** in arrange mode, dropping a panel's title on another panel's title makes them tabs of one panel; dragging a tab out makes it a panel again. At most five tabs in a group (§8.3).
- **Placement survives resizing:** a panel is stored by the window corner it is nearest to and its offset from that corner, and is kept inside the window when the window shrinks. The arrangement is saved per player (`user://ui_layouts/war_room.json`, the same layout file) and "Reset panels" in the game menu and Options restores the shipped one.
- **Detail lives in hover cards, not panels** (§8.1 tiers): hovering a squad shows its card; hovering a site or hex shows what it is and what can be done there (buy, make, rally, supply). A card **stays while the pointer is on it or on its way to it** (a short grace path), **while Alt is held**, or when locked with a middle click, so its buttons can be used. "Pin" on a card turns it into a panel the player can place like any other. Controller and keyboard reach the same card through focus and an inspect button (§8.1).
- **As built (sw-vwye, 2026-12-05):**
  - The shipped arrangement (`data/ui/layouts/war_room.json`; quality pass, 2026-12): **what you command on the left, where it happens on the right**. Top-left, Commanders with the Selection under it, or Squad in a battle; top-right, the Minimap with the Battles under it; Events bottom-left, Orders and Replay bottom-right. A panel fits its content up to the height it was given, and never runs past the window or into a panel below it on the same side; it scrolls inside instead. That holds in arrange mode too, so every resize corner can be reached.
  - **After:** a panel may be told to come right after another in its corner (`after`), so a column closes up when the first one shrinks or hides. One moved by hand stays where it was put.
  - **Small windows** (under 1000 × 600 interface px) may have their own say for a panel (`small`): Events starts folded there.
  - **Only the player's changes are saved** (quality pass, 2026-12): what they moved, resized, folded or grouped. A panel they left alone follows the shipped arrangement when that improves, and a new panel turns up in its place.
  - **What the view keeps clear:** the map and the battlefield are fitted beside the space the panels may take (their full size), so nothing moves when a panel fills or empties. Texts on the map keep out from under the panels as they are at that moment, and never leave the window while they have a place inside it.
  - Arranging snaps a panel's edge onto the window's edges or another panel's edges when it comes within 8 px (`UiFrames.EDGE_REACH`); a resize moves only its bottom and right edges. An edge that snapped stays exactly there; any other edge goes to the 8 px grid (sw-vwye.7). Reset is in arrange mode's hint bar.
  - Controls help lists the hover card's keys: hold Alt (or the rear paddle, Paddle 3 by default) keeps a card open, middle-click locks it, P pins it (sw-vwye.7).
  - A hover card sits beside its hex or squad, on the first side (right, left, below, above) where it hides least of the panels, a dialogue and the route's cost.
    - **The overworld hex card is docked** (stopgap, sw-iqz6.4, owner 2026-12-27: "tooltip popup on hex hover obscures middle of screen"; the war room UX pass decides for good). It stands at one window corner, top-right under the top bar (over the Minimap's spot while it shows), at most 268 px wide, so it never covers the central third of the view at 1280×720 or 853×480; when that corner would cover the hex it describes it takes the mirrored corner. Where, how wide, and docked or beside the hex is `data/ui/hover_cards.json` (`"place": "beside"` restores the card beside the hex). Pin, Alt-hold and the middle-click lock work as before. Squad cards and other tooltips still sit beside what they describe. For each of the player's own sites the hex card adds an "Orders for <site>" button, which selects the site so its buy, make and rally orders show in Selection.
  - The squad hover card is the short card (strength, activity, health, pools, reach); a click opens the whole card in the Squad panel. With a squad selected, hovering another shows the pair-relation tip instead of a card.
  - A pinned card becomes a panel titled with what it shows and the turn. It is a snapshot with a close button, lasts for the session, is never saved, and does not group.
- **Key reminders (sw-af41, owner 2026-12-05):** the keys for pinning and arranging are written small and faint where they apply, from the live bindings, so they are learnt in passing:
  - **P** pins the hover card that shows, as its Pin button does. The key sits in the Pin button's corner, with "hold Alt · middle-click: lock" beside it ("middle-click: unlock" while locked).
  - Each floating panel shows the arrange key (**F10**) just before its fold button, and the fold button's tooltip says what the key does. The reminder hides while arranging, when the hint bar's "Done (F10)" names the key.
  - A reminder never takes the pointer.
- **Army and squad windows (sw-iqz6.2, HoMM-style submenus):** the Selection panel stays short; the whole of an army opens in a window over the map.
  - **The army window** opens from the **Army** button beside the selected commander, garrison or caravan in Selection, or with **O**. It lists every squad: chip (its picture), name, units alive of its size and strength, and the items it carries. A commander's window adds its trait, its details and its War Chest; a band's adds what it sees. It is a table (`data/ui/panels/army_window.json`, model `SelectionModel.army`).
  - **The squad window** opens from a squad's **Details** button in the army window, a **right click** on any squad chip (Selection or army window; the chip's tooltip says so), or **O** with a chip focused. It is the battle's squad card (`InspectionTabs`: units alive, health, weapons, abilities, SIMPL pools) as the squad would enter a battle now, then what it does on the overworld: items, the commander leading it, what it adds to a band's sight, movement and survey. **Previous / Next** step through the army without closing.
  - **One level back:** Esc or a right click on a window closes only the top one, so the squad window goes back to the army window and then to the map. Both windows only look; orders stay in Selection.
  - **Fog:** the numbers come through the API (`GameClient.inspect_army_squad`). An enemy army shows only what the observation holds (its squad chips when seen, else "not seen"), and an enemy squad's window says nothing more.

## 8.4 Tooltips
- **Delay about 400 ms for mouse** (our call from design-system defaults of 300–500 ms), 150 ms when moving to a neighbouring tooltip, **0 ms on keyboard or controller focus**. The delay is a setting.
- **Fixed shape:** header (name and icon), value (large, one line), breakdown (signed rows, largest first: base 60, cover −15 = 45%), source of each row, then a dim hint line ("Click to open"). About six to eight lines; more goes behind a lock or a click.
- **Maximum width about 420 px at base (our call), text wraps.** A tooltip never spans the window.
- **Placed beside the target, clamped to the window**, never covering the target or End turn.
  - **The rule (sw-o0oz, owner 2026-12-05): a tooltip never covers what it describes.**
  - **What is hovered:**
    - an ordinary control;
    - one row of a list or tree, or one tab;
    - a glossary term in a line of text;
    - a status mark;
    - everything a squad draws: its units' art at their size, the bars over them, its counter and its name plate.
  - **Too big to be one object:** a control wider or taller than 40% of the window, such as the map or a whole panel, is not treated as the object. A box around the pointer stands in for it.
  - **The cursor's arrow** is kept clear too.
  - **Where it goes:** the tooltip tries below the object, then above, then right, then left, and takes the first side where it fits whole inside the window. Along that side it lines up with the pointer.
  - **Hover cards** use their own order (right, left, below, above), so a squad's card and its relation tip do not land on each other.
  - **Godot's own tooltips** are moved to that place as they open (UiTooltip.beside).
- **Nested tooltips** for glossary terms inside tooltips (GDD 07), depth at most three, lockable by a click (middle click or a controller button) as well as by a timer. Any click outside closes them.
- **A chip that opens more** (sw-iqz6.2): a squad chip whose right click opens its squad window ends its tooltip with a dim "Right click: details" line; a left click still does what it always did (the battle's `fights`).
- **Show the number the simulation uses.** The simulation is deterministic; a displayed figure never differs from the one resolved.
- **Never colour alone:** a beneficial modification is green *and* signed (+), a harmful one red *and* signed (−).
- **Disabled controls say why.** Every disabled button keeps hover and focus and shows its reason (as the owner actions already do: "not enough Value (costs n, you have m)").

## 8.5 Menus and flow
- **Main menu:** five to seven entries. **Continue** first and focused when an autosave exists that this version can load (one of another version is greyed out and says why, as in the lists of saves and replays); then Story, Skirmish, Load game, Replays, Tools (Map editor, arena workshop, behaviour workshop, sound board), Options, Quit. Authoring and test tools sit behind Tools.
- **Skirmish setup is its own screen**, reached from the menu, with defaults filled in: the opponent's **style** and its **difficulty**, side by side (one player-facing line for each at rest; the profile's details and what a difficulty limits on hover), the map with a preview, and the seed under "Advanced". One large Start button, pinned. It opens on what was chosen last in the session, and nothing chosen in it changes its size.
  - **Map preview** (quality pass, 2026-12): the map as the minimap will draw it, with each side's start and the sites it owns, beside its size, the number of players and of sites (which kinds, on hover). It says how many neutral sites there are but not where: finding them is part of the match. "New terrain" rolls another seed, for a map that the seed makes. A large map is made beside the game and appears when it is ready.
  - **Kind** (sw-l1su.95.3): a campaign on a world map, or **battle only**: one battle of two teams on one field, as in the Creature Arena. Battle only sets a format, your team (a saved team sheet, a random draw, or recruit in the arena), the opponent's AI handler and its team (saved, random, or drawn by its handler). Teams and handlers are package data (`team_sheet` and `controller_profile` templates), editable in the War Data editor.
- **Esc or controller B goes back one level** everywhere. At the main menu it focuses Quit rather than quitting.
- **Confirm only destructive or costly actions** (delete or overwrite a save, abandon a match, quit with unsaved progress). The default focus is Cancel; the buttons name the action ("Delete save"), not "Yes".
- **Options** are grouped into tabs: Gameplay, Controls, Display, Sound, Interface, Accessibility, Language. A fixed help area says what the focused or pointed-at setting does; the dialog never changes size (§8.2). Risky display changes (window mode, size, UI scale) apply with a "Keep these settings?" revert prompt (default Revert, the countdown can be turned off for the untimed option); safe settings apply at once.
- **Lists** (saves, replays, maps) show readable names and friendly dates. Per-item actions (rename, delete) appear for the selected row or behind a "…" button, not on every row.
- **Empty states** say what is missing and what to do ("No saves yet. A skirmish saves every turn." with a Skirmish button). An empty heading is never shown alone.
- **Errors** say what failed, why, and what to do, and keep the player's input.

## 8.6 Input, focus and controls help
- **Every screen works with mouse, keyboard and controller;** touch on the Deck follows (Vision). Focus always exists and is visible; opening a screen focuses its primary control; returning from a submenu restores the last focus.
- **Distinct states:** normal, hover, focus, pressed, toggled on, disabled and selected look different by more than colour (border weight, check mark, bracket). Focus and toggled-on are never the same outline.
- **The hint line** shows three to five controls for the present context, read from the live GUIDE bindings, on one line, with "More (F1)" opening the full list.
- **A text never spells out a rebindable key** (quality pass, 2026-12): it names the action, `{key.end_turn}`, and `KeyBindings.fill` puts in the key the player has on it now. This holds for buttons, hints, banners and tooltips; a test checks every such name.
- **The Controls screen** groups actions by task (Camera, Select and order, Battle, Turn, Interface) as action/binding rows, in columns, with its own Back. It is the same screen from the war room, Story and Options, and it leads to rebinding.
  - **Rebinding as built (sw-ll4.10, 2026-12-24):** Options > Controls lists every action by the screens where its keys are on together (war room and battles with planning; Creature Arena; replay viewer; behaviour workshop). Each action has one rebindable keyboard key, its primary one; second keys (Num +), control groups 0-9 and camera bookmarks stay fixed but count as taken. Click a key (or Enter), press the new one; Escape cancels and can never be bound. A key another listed action has is offered as a swap; a fixed one is refused. Reset per action and Reset all. Gamepad (sw-ll4.31): each action with a default gamepad button has a second column, Gamepad, with the same capture, swap and refusal rules (the East button always goes back and cannot be bound); stick axes stay fixed, and actions with no default button show "no button". Saved in `user://keys.cfg`; open screens rebind at once.
- **No key does two unrelated things in one context.** If Space ends the turn, it does not also advance dialogue while a dialogue choice is open; a dialogue takes the input until it is answered.

## 8.7 Accessibility checklist
From the Game Accessibility Guidelines tiers, the items that apply to Simple War. A screen passes when every Basic item holds.
- **Basic:** remappable controls; readable default text and high contrast; no information by colour alone (teams, ownership, status, damage) or by sound alone; separate volumes for effects, interface and ambience; large, well-spaced targets; every UI reachable with the gameplay input; interactive tutorial; adjustable game speed (turn playback) and the untimed option.
- **Intermediate:** contrast option (the high-contrast theme); resizable UI; colour-blind-safe team palette with alternatives (already in Options); difficulty changeable between matches; key actions on digital controls.
- **Advanced:** separate text-size scale; screen reader for menus and the selected squad or hex; reduce motion; no flashing above three per second.
- **Strategy-specific:** a persistent turn log and a "since your last turn" summary, so memory is never required; playback skippable.

## 8.8 Testing: the UI tour
- **`src/presentation/capture/ui_tour.gd`** plays through the real screens (menu, options, lists, editor, arena, story, a skirmish played by the AI on both sides to its result) and writes a PNG plus a layout lint per stop: controls outside the window or a clipping parent (scrolled content excepted, per axis), text cut short, text under 12 physical pixels, targets under 24.
  `hx ui tour [--variants 720,720@1.5,800] [--only menu,options] [--baseline DIR]` runs it per variant into `docs/design/ui-ux/shots/latest/<variant>/`, prints the lint counts per shot and exits non-zero on the pass rule below (or, with `--baseline`, on regressions only). One variant by hand: `hx godot run res://src/presentation/capture/ui_tour.gd --windowed -- --out <dir> --size 1280x720 --scale 1.0`
  It uses a temporary settings file and writes no save, autosave or match log.
- **Matrix:** 1280×720 at 100% and 150%; 1280×800; 1920×1080 at 100% and 200%; 2560×1080. A change to a screen's layout reruns the tour on the first three.
- **A screen passes** with zero `outside` and `cut_text` findings at 1280×720 and 1280×800, no `small_text` anywhere, and a look at the PNG for overlap the lint cannot see (floating labels, banners over the view).

## 8.9 Sound (quality pass, 2026-12)
- **What sound is for:** it answers the player (an order taken or refused), says that something happened and where (a site taken, an enemy in sight, a battle), and gives a fight weight. **Nothing is said by sound alone:** whatever is heard also shows, so the game plays the same muted.
- **One table** says what is heard: `data/ui/sound.json` (Data Model 03 §3.5). Its *cues* have a loudness, a group, how often they may repeat and how many may sound at once. Everything that makes a sound names a cue.
- **What is heard:**
  - **Controls** by their theme style, else their class. Every ordinary control is the same `press` cue at the same pitch every time (no pitch variation): buttons of any style, tabs, rows, a choice from a list, and End turn. Only a toggle has its own pair, `on` and `off`, the same family and quieter. A new button style is mapped to `press` in the table, and no screen has to ask for a sound. A dialog opens and closes with a sound. A value set by code is silent.
  - **Orders:** taken, taken back or refused, wherever they are given; a squad's selection; planning and a reaction window. End turn is an ordinary press (no separate stamp), so it does not sound louder than the other clicks.
  - **The map:** what the player was told of a turn, by whose it is (a site taken, a site lost, an enemy's flag going up), at the hex and the moment it is shown. An enemy commander coming into sight is heard. The player's own forces are heard on the march.
  - **Battles:** every shot where it is fired and where it lands, hits, misses, deaths, abilities, landings and recalls, wards and clashes. The battle being watched is heard; picture-in-picture views are silent. Quieter when seen from far off.
- **Content sounds like what it does.** The table's rules look at a weapon's or an ability's own stats: a lobbed shot with a wide burst, an energy weapon, a long rifle, a heal. A new weapon or creature sounds right without anybody giving it a sound. A template may name its own (`sound`), and a mod can bring its own files.
- **A crowd is not a wall of noise:** each cue has a least gap and a most voices, and of the interface's sounds only the weightiest of a frame is heard (a refusal beats the press that caused it).
- **A turn that is not played out** (Instant) is heard as one thing: the most important event in the table's order.
- **Volumes** (Options, Sound): the whole, battle and map, buttons and orders, surroundings. Setting one plays a sample. The game is silent while another window is in use, unless **Sound in the background** is on.
- **The sound board** (Tools) plays every cue, says what it is heard for and sets its loudness in the mix; Save writes the table. **The mix is judged by ear, there.**
- **Measuring:** `src/presentation/capture/sound_tour.gd` plays the menu, a skirmish, a battle and an arena match and records what a player would hear, without making a noise; `.hx/tools/sound/measure.py` says how loud it is. Aim: battles and events around -26 LUFS at the shipped volume with the loudest moments near -19, the surroundings 10 dB below them, no peak above -1 dBFS.
- **The sounds are made, not recorded:** `.hx/tools/sound/make_sounds.py` synthesises all of them (nothing to license), each equally loud and checked for clicks, clipping, seams in loops and for being heard on small speakers.
- **Places breathe:** a place's ambience is layers (`data/ui/sound.json` "places") that sound and rest at random: the overworld's wind falls away now and then and birds, insects, leaves, distant water or far thunder take its place. Never all at once, and never silent for more than a few seconds.
- **Not yet:** music (`data/music/`, `hx music`), voices, and closed captions for sounds (nothing needs them while the first rule holds).

## 8.10 Long lists (MF1Q18)
- **One component:** `UiListBar` searches, filters and sorts every long list. What a list offers is its entry in `data/ui/lists.json`; the same entry gives the same behaviour in any screen.
- **A to Z by default,** ignoring capitals and with 2 before 10. Another default needs its reason in the table. "As written" keeps the data's own order.
- **Words** of sorts and filters are `ui.list.<id>` in `locales/en.csv`, the same in every list.
- *Built:* the workshop's Tune tab. The other lists follow.
