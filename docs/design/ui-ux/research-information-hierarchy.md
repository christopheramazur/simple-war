# Information hierarchy and progressive disclosure in strategy game UI

Research notes for Simple War (Steam Deck design target, 1280x720 minimum). Each rule is an action plus a one-line reason. Items marked "(inference)" are my own synthesis, not a finding from a source.

## 1. Deciding what goes where

| Tier | Holds | Test |
|---|---|---|
| Always on screen (rest) | State the player must read to choose the next action | Would a wrong decision follow if this were hidden? |
| Hover / focus | The why behind a number or icon | "What is this?" / "Why this value?" |
| Click / select | Management of one thing (squad, feature, battle) | Does the player need to change something? |
| Submenu / own screen | Setup, comparison, reference, history | Rarely used, or needs more than one panel of room |

- **Show glanceable state at rest, explanation on hover, management on click.** Each tier answers a different question (what is happening, why, what can I do); mixing them is what overfills screens.
- **Rest view: one to three numbers per object, chosen by decision value.** For a squad card, probably health, current order and one alert flag. Pools, fire modes and sight wait for hover. Why: every extra number competes with the ones that matter.
- **Prefer a glyph, bar or colour at rest over text; put the exact number in the tooltip.** Bars read faster and take less room.
- **Two levels of disclosure is the practical maximum.** NN/g finds that three or more levels leave users lost. Simplify first, or group advanced items into categories.
- **Make the path to the next level visible and labelled.** A button or chevron beats a hidden gesture.
- **Decide the split by frequency and evidence, not guesses.** NN/g recommends task analysis, usage frequency, then usability tests. For us: note which stats playtesters actually read and promote or demote them.
- **Offer one route to each secondary view.** Several routes to the same place confuse users (NN/g).
- **Keep interdependent controls together.** If two things are always used together (an order and its target), do not split them across tiers.
- **Never hide what happened.** A strategy-UI dos-and-don'ts piece names "units die and nobody says why" as a failure. A combat log or hover breakdown is required.
- **Do not go so minimal that players hunt.** Disclosure hides secondary things, never primary ones.
- **Per-stat rule:** acted on every turn = rest; checked when something looks wrong = hover; edited = click; compared across many objects = its own screen.

Applied to Simple War (inference):
- Overworld rest: hex, owner, commander marker, convoy marker, contested flag. Hover: garrison size, supply. Click: side panel with orders. Full stat tables: War Data.
- Battle rest: squad health bar, current order, danger flag. Hover: SIMPL pools, fire mode, accuracy, range. Click: squad card with orders. Full sheet: a details tab.

## 2. Tooltip design

### Timing
- **Hover delay about 300-500 ms for mouse.** Published defaults: PatternFly 300 ms, SAP Fiori and Visa up to 500 ms, Google Blockly 750 ms. Why: it stops tooltips flickering while the cursor travels.
- **Show instantly on keyboard or controller focus.** Visa specifies immediate display on focus; focus is deliberate.
- **Zero delay for icon-only controls with no label.** PatternFly notes this; nothing else explains them.
- **Suggested start values (inference):** 400 ms first tooltip, 150 ms for a neighbouring one while one is open, 0 ms on focus. Make it a setting and tune in playtests. No NN/g number was found.

### Nested and lockable tooltips
- **Let keywords inside tooltips have their own tooltips.** Crusader Kings 3 introduced this because strategy tooltips use jargon that itself needs explaining.
- **Offer two lock modes.** CK3 has a timer lock (default; nested tooltip stays after a configurable delay) and an action lock (a click, such as middle-click, pins it). Victoria 3's UX diary lists a third, "mouse tendency", as a design option. CK3's team framed action lock as the opt-in mode for experienced players. Why: newcomers get help automatically, veterans stop being interrupted.
- **Teach the lock early.** Old World players praise its middle-click tooltip lock, yet one forum user said that lesson should be the first tutorial. A feature nobody finds is not a feature.
- **Cap nesting depth (about 3) and close on any outside click.** Players report CK3 nested tooltips sticking open after several levels. Test for it.
- **Never cover the target or the End Turn button.** A Civ 5 player complained a hover summary hides End Turn on small screens. Anchor beside the target and clamp to the viewport.

### Content structure (common practice, my synthesis)
1. **Header:** name and icon.
2. **Value:** the number or state, large, one line.
3. **Breakdown:** signed rows (base +60, cover -15, suppression -10 = 35%). XCOM mods added exactly this to hit chance, and players wanted it always open.
4. **Source:** where each term came from (terrain, effect, commander).
5. **Hint line (dim):** how to act or lock ("Click to open").

- **Sort breakdown rows by size of effect.** The Perfect Information XCOM mod does.
- **Show the number the simulation really uses.** XCOM players distrust UIs where displayed chance disagrees with outcome. With our deterministic sim, show the exact figure, or an honest range.
- **Keep to about 6-8 lines (inference);** more goes behind lock or click.
- **Never rely on colour alone.** Pair red/green with +/- signs.

### Disabled buttons
- **Every disabled control says why and what unlocks it.** Basis and other design systems advise a tooltip, helper text or inline message naming the condition ("Needs 2 supply at this depot").
- **Keep it focusable.** A natively disabled control cannot take focus or hover, so no tooltip can attach (Twilio Paste discussion). Use aria-disabled style: dim it, keep focus and hover, block the action. In Godot, keep the button enabled but styled dim, and check the condition in the handler (inference).
- **For complex reasons, leave it enabled and answer the press with a message.** Several sources prefer this.
- **Hide only what can never apply.** Disabled means "not now"; hidden means "not here" (Smashing Magazine).

### Controller and Steam Deck (no source found; inference, verify on device)
- **Focus equals hover.** Gamepad focus shows the tooltip with no delay.
- **One button expands or locks the focused tooltip** (for example Y); the same press or B closes it. This replaces middle-click.
- **Right stick scrolls a locked tooltip.**
- **Show the button prompt in the hint line, only when a gamepad is the active device.**
- **Touch:** long-press = hover, tap = click. No essential information may live only in hover.

## 3. Panels and HUD layout

- **One contextual panel for the selected object.** A strategy-UI piece recommends a unified pane for details and commands and warns against splitting commands and info across disconnected areas. The war room side panel should change content with selection, not add more panels.
- **Show macro and micro together.** The same piece asks UIs to show both layers without screen switching. For us: overworld plus picture-in-picture battle, with an adaptive side panel.
- **Tabs for peer views of one object; accordions for optional detail inside one view (inference).** Tabs: Squad / Orders / Stats. Accordions: Fire modes, Effects.
- **Accordions default closed and remember the player's last state per section.** Players who always open Stats should not reopen it each time.
- **Four or five tabs at most, with the common case first (inference).**
- **Fixed panel size, content scrolls inside; never resize the panel to its content.** "Screens that do not fit their content" is our known problem. A fixed region plus a cap on rest content is more predictable than reflow (inference).
- **Avoid modal stacks.** Use non-modal panels, inline expansion, or one visible Back. Reserve modals for destructive confirms (inference).
- **Same-size cards for squads and convoys.** Compact at rest (name, health bar, order icon, alert), expand in place on select.
- **Group notifications; make each clickable (jump to location); do not make them blockers.** Total War: Troy's team found that gating End Turn behind clearing notifications could take 20+ clicks late in a game. Detaching them removed the reminder veterans relied on, so they grouped them instead. Troy playtesting also had a newcomer spend 40 minutes on turn one unable to find how to end the turn.
- **Never let an important event happen off screen unannounced** (strategy UI dos and don'ts). Every feed entry gets a location jump.
- **Severity tiers (inference):** battle started or squad lost = badge until seen; routine events = feed line; trivia = log only.
- **Old World lesson:** reviewers praise its tooltips and event text yet call the interface dense and jargon-heavy. Plentiful tooltips do not fix a crowded rest view.

## 4. Turn-based clarity

- **Show what will happen before commit.** Into the Breach's readability approach is to show the player what the enemy will do next, so every loss feels like the player's own mistake (Subset Games interviews). We cannot show enemy orders in a simultaneous game, but we can show our own plan resolved.
- **Draw planned orders on the map, not in text.** Path, attack-move line, hold marker, fall-back arrow, plus a ghost at the end position. Frozen Synapse lets players preview their orders and simulate guesses about the enemy; Phantom Brigade's notes describe a ghost slid along a path. Why: the map is where players think.
- **Offer a timeline scrub of the planned turn.** Enemies hidden, or grey last-known ghosts as Frozen Synapse does for unseen units (inference for fog rules).
- **Label previews "if unopposed."** Simultaneous resolution means they are not guarantees.
- **Keep End Turn always reachable, with an idle-squad count badge ("3 idle").** Pressing it with idle squads shows a non-modal inline confirm naming them, with a jump to the first. Civ 5 players asked for an unused-units warning, but one noted such prompts annoy in multiplayer, so make it a setting and skip it under a timer.
- **Make ready and unready explicit.** After committing, the button reads "Ready - waiting"; pressing again un-readies and reopens orders until all sides lock (inference).
- **Put status flags on card and map alike:** no orders, under fire, low supply. Same icons in both.
- **Show a clickable "since last turn" summary.** Simultaneous resolution hides cause and effect.

## 5. Anti-patterns

- Everything at rest "in case players want it" (our current problem).
- Essential information only in tooltips; touch and controller players may never see it.
- Tooltips that cover their target or End Turn; tooltips that flicker across a grid.
- Disabled buttons with no reason.
- Three or more drill-down levels, or several routes to one secondary view (NN/g).
- Splitting interdependent controls across tabs or screens (NN/g).
- Modal over modal; modals that block End Turn.
- Gating End Turn behind clearing notifications (Troy), or removing reminders entirely.
- Panels that resize with content, causing layout jumps.
- Hidden hotkeys or gestures with no visible control; show the key in the tooltip and keep a visible control for every action.
- Displayed numbers that differ from the sim.
- Colour-only signals; tiny text on Deck.
- Hiding outcomes (units die, no reason given).
- Many tooltips used to excuse a crowded screen (Old World).

## 6. Per-screen checklist

1. List every datum. Tag each R (rest), H (hover), C (click), S (own screen).
2. About seven R items per object group at most.
3. Every R icon has an H tooltip: header, value, breakdown, source.
4. Every disabled control gives a reason.
5. Everything reachable by gamepad focus alone.
6. End Turn visible and unobstructed, idle count shown.
7. No modal opens another modal.
8. The rest view fits at 1280x720 with no scrolling.

## Evidence quality
- Hover-delay numbers come from design systems, not games.
- CK3 lock details come from a forum quotation of the dev diary plus the Victoria 3 UX diary summary; the Victoria 3 page itself would not load.
- Into the Breach and Frozen Synapse points come from interviews and previews; the GDC talk was not available as text.
- XCOM points come from mod descriptions, not Firaxis.
- Gamepad tooltip rules are inference.

## Sources
- NN/g, Progressive Disclosure: https://www.nngroup.com/articles/progressive-disclosure/
- NN/g, Why disabled buttons hurt UX: https://www.nngroup.com/videos/why-disabled-buttons-hurt-ux-and-how-to-fix-them/
- Smashing Magazine, Hidden vs. Disabled: https://smashingmagazine.com/2024/05/hidden-vs-disabled-ux/
- Basis design system, disabled buttons: https://design.basis.com/patterns/disabled-buttons
- Twilio Paste discussion: https://github.com/twilio-labs/paste/discussions/765
- SAP Fiori timing: https://www.sap.com/design-system/fiori-design-web/v1-154/foundations/interaction/timing
- Visa tooltip usage: https://design.visa.com/components/tooltip/usage/
- PatternFly tooltip guidelines: https://www.patternfly.org/2022.07/components/tooltip/design-guidelines
- Blockly Tooltip.HOVER_MS: https://developers.google.cn/blockly/reference/js/blockly.tooltip_namespace.hover_ms_variable
- Paradox, Victoria 3 Dev Diary 29: https://forum.paradoxplaza.com/forum/developer-diary/victoria-3-dev-diary-29-user-experience.1506484/
- Paradox, CK3 Dev Diary 16: https://admin-forum.paradoxplaza.com/forum/developer-diary/ck3-dev-diary-16-tutorials-and-tooltips-and-encyclopedias-oh-my.1345581
- PC Gamer on CK3 learnability: https://pcgamer.com/the-crusader-kings-3-team-is-working-hard-to-make-the-game-easier-to-learn
- Obsidian forum quoting CK3 lock modes: https://forum.obsidian.md/t/nested-popovers/573
- Old World: https://www.quartertothree.com/fp/2021/07/01/bringing-new-eyes-to-old-world/ and https://cogconnected.com/?p=278467
- Game Developer, UI strategy game dos and don'ts: https://www.gamedeveloper.com/design/ui-strategy-game-design-dos-and-don-ts
- Game Developer, Evolving the UX/UI of Total War Saga: Troy: https://gamedeveloper.com/production/deep-dive-evolving-the-ux-ui-of-i-a-total-war-saga-troy-i-using-player-feedback
- Into the Breach design postmortem (GDC 2019): https://www.gdcvault.com/play/1025772/
- Kicktraq, making of Into the Breach: https://kicktraq.com/articles/redirect/35147
- Gamasutra, FTL to Into the Breach: https://gamasutra.com:443/business/how-subset-games-made-the-jump-from-i-ftl-i-to-i-into-the-breach-i-
- Extended Information Redux (XCOM 2 mod): https://catalogue.smods.ru/archives/430510
- Frozen Synapse previews: https://www.pcgamer.com/frozen-synapse-preview/ and https://www.pocketgamer.com/articles/050498/r/
- Phantom Brigade simultaneous turns: https://lute-mauve-px9l.squarespace.com/simultaneous-turn-combat-system
