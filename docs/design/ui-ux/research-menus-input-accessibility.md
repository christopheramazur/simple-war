# Research: menu flow, onboarding, controls discoverability, feedback, accessibility

Scope: Simple War (Godot 4, Steam Deck as design target, GUIDE rebinding, turn-based hex and isometric strategy). Each rule has a one-line "why". "(source)" means checked in a listed source; "(practice)" means common industry practice or design judgement, not a measured finding.

## 1. Main menu and setup screens

- **Keep the top level to 5 to 7 items.** Why: short lists scan fast and fit a d-pad; more than 7 needs grouping. (practice, Nielsen "recognition over recall")
- **Put "Continue" first and focused by default when a save exists.** Why: returning players are the majority and want one press to resume. With no save, focus "New game"/"Story"; disable Continue with a reason (see 4).
- **Suggested order:** Continue, Story, Skirmish, Load game, Replays, Workshop (Map editor, Creature Arena, Behaviour workshop), Options, Quit. Why: play first, tools grouped in one entry, settings and exit last. Authoring and test tools stay out of a newcomer's first glance.
- **Reach gameplay without several menu levels.** Why: GAG basic guideline. (source) Skirmish setup is one screen with defaults prefilled, a "Random" choice for opponent, map and seed, a map preview, a one-line opponent description, and a large Start button. Why: fewer decisions for newcomers; seed stays available for experts and replays.
- **Esc / controller B means "back one level" everywhere and never discards data silently.** On the top level, Esc should focus Quit rather than quit. Why: predictable escape is Nielsen's "user control and freedom".
- **Confirm only destructive or costly actions:** quit with unsaved progress, overwrite or delete a save or replay, abandon a match. Default focus goes to Cancel; buttons name the action ("Delete save", not "Yes"). Why: confirming routine steps trains players to click through.
- **Prefer undo to confirmation where possible** ("Save deleted. Undo"), with a non-timed way to undo (see 6). Why: faster and safer than a dialog.
- **Focus and navigation (XAG 112, GAG):** (source)
  - Focus is always visible and always exists; on opening a screen, focus the primary item.
  - Focus order follows reading order; up/down in lists, left/right for siblings or tabs.
  - Wrap at list ends for short menus (under about 10 items); stop at ends for long scrolling lists so players keep their place. (practice)
  - Every UI area is reachable with the same input method as gameplay, including editor tabs.
  - Remember the last focused item when returning from a submenu.
  - LB/RB switch tabs on tabbed screens, with the glyphs shown on the tab bar.
- **Touch targets:** large and well spaced (GAG basic). (source) A working floor is about 44 to 48 px at 1x on a 1280x800 Deck screen. (practice)

## 2. Options menu

- **Categories, in this order:** Gameplay, Controls, Display, Audio, Accessibility, Language. Merge Graphics into Display until there are more than about 6 graphics settings. Why: players expect these names. (practice)
- **Accessibility gets its own top-level tab,** and its key items (UI scale, text size, colour-blind palette) are also offered in first-run setup. Why: options nobody finds do not help.
- **Show the effect live:** UI scale, text size, palette, contrast and playback speed apply at once or in a preview panel. Why: players judge by sight.
- **Apply/revert only for risky settings (resolution, fullscreen, UI scale):** apply, then "Keep these settings? Reverting in 10 s", default Revert, with the timer extendable or disable-able (untimed option). Safe settings (volume, speed) apply instantly with no Apply button. Why: a mixed model confuses players; split by risk.
- **"Reset to defaults" per tab, with confirm,** and mark changed values with a dot or "modified" text, not colour alone.
- **One-line description per setting in a fixed help area that updates on focus,** not only on hover. Why: hover tooltips do not exist for controller or touch.
- **Ranges with numbers:** text scaling about 100% to 200%, UI scale about 75% to 150%, layouts reflow without clipping at maximum. Why: GAG advanced "adjustable font size"; resizable interface is intermediate. (tiers: source; ranges: practice)
- **Playback speed in steps** (0.5x, 1x, 2x, 4x, instant) plus "skip animation". Why: GAG basic "adjust game speed". (source)
- **Pick default control scheme and UI scale by detected device** (Deck versus desktop) at first run; store per device if needed.

## 3. Controls discoverability

- **Contextual hints that change with mode and device.** The war room hints line shows only what applies now (unit selected, choosing a target, in a menu) with glyphs for the last-used device, read from live GUIDE bindings so rebinding updates it. Why: static text is wrong after rebinding and wrong for half the players. (practice)
- **Show 3 to 5 hints at once,** most likely first, with "More" opening the full list. Why: a full hint bar becomes noise. (practice)
- **Switch glyphs the moment the player changes device;** never show glyphs for an unconnected device.
- **Controls reference screen:** group by task (Camera, Select and move, Combat, Turn, Interface), action name then binding per device, filterable once over about 25 actions, reachable from pause, war room and Options. Why: one canonical place beats scattered tutorial text.
- **No walls of text:** short verb labels ("Select", "End turn"), glyphs, one controller diagram. Why: nobody reads dense lists mid-game.
- **Rebinding (XAG 107, GAG basic):** (source)
  - Every action, every device, including menu navigation, no hardcoded exceptions.
  - Click an action, press the new input, show "Press a button, Esc cancels".
  - Show conflicts at once with swap or cancel; never steal a binding silently.
  - "Reset this action" and "Reset all"; presets (Default, Left-handed, One-handed) and more than one saved profile.
  - Hold versus toggle for any hold action; single press instead of combos or repeats (GAG intermediate: key actions on digital controls).
  - The rebind screen itself must stay reachable even after bad rebinding.
- **Strategy-specific:** all mouse actions exist on keyboard and controller: d-pad moves focus tile to tile on the hex grid, shoulders cycle units, one button jumps to the next unit awaiting orders. Why: Deck play depends on it and it removes pixel-precise pointing.

## 4. Feedback

- **Each control has distinct states** (normal, hover/focus, pressed, disabled, selected) that differ by more than colour: border weight, icon (check mark, bracket), shape, position. Why: GAG basic, no essential information by colour alone. (source)
- **Focus indicator:** 2 to 3 px outline or bracket, at least 3:1 against surroundings, same look for hover and focus. (practice; 3:1 is the XAG 102 floor for inactive text)
- **Disabled controls stay visible and say why** ("Needs a saved game", "Choose a map first"), shown in the help area on focus. Why: a grey button with no reason is a dead end.
- **Contrast (XAG 102):** about 4.5:1 for normal text, 3:1 for large text and inactive/disabled text, a high-contrast mode reaching 7:1. (source)
- **Loading:** for anything over about 1 second (map, save, replay, AI turn) show activity and what is loading ("Loading map: Crossroads"), with Cancel where possible. Show whose turn it is during AI turns with a speed-up/skip control. Why: Nielsen "visibility of system status".
- **Errors:** say what failed, why, and what to do ("This save is from a newer version. Update or pick another save."); keep the player's input; never show a bare code.
- **Empty states:** a message plus next step ("No saves yet. Start a Skirmish; the game saves every turn." with a Skirmish button). Same for Replays, Maps, match logs.
- **Confirmations/toasts** ("Saved", "Binding changed") stay at least 3 to 5 seconds or until dismissed and are also kept in a log. Why: slow readers miss brief toasts.
- **Order feedback:** each command gets an immediate visual and audio response (path preview, target highlight, damage preview); invalid actions say why. Why: planning-heavy play needs previews to prevent mistakes.
- **Undo:** unit moves and orders can be undone until committed, with visible Undo/Redo; ending a turn with unspent actions asks once. (practice, Nielsen user control)

## 5. Onboarding for a complex strategy game

- **Three layers:** a short interactive tutorial for the core loop, contextual hints when a mechanic first matters, and an always-available glossary. Why: sources favour gradual in-context teaching and a separate reference layer for refreshers. (source)
- **Tutorial:** interactive (GAG basic), skippable, replayable from the menu; one new idea per step after the player does the last; played inside a real small match, not slides; never forced on returning players; uses the same device glyphs as the hint bar. (source for interactive; rest practice)
- **Contextual hints:** appear once at the moment of need, anchored near the relevant UI, dismissible with one input, kept in a "Hints" log, with a setting to turn off or reset. (practice)
- **Glossary with hoverable terms (CK3 "tooltips in tooltips", Civilopedia-style pages):**
  - Game terms in any text (morale, suppression, terrain types) are links; hovering shows a short definition and terms inside it nest further. CK3 has two ways to keep a nested tooltip open (timer lock, the default, and action lock) and treats nesting as something experts can switch off. (source)
  - Controller and touch have no hover: an "inspect" button opens the tooltip, focus moves between terms inside it, Back closes one level.
  - Encyclopedia pages generate from the same data packages as the rules, so modded content is documented automatically (CK3 does this). (source)
  - Keep tooltips to 1 to 3 lines, numbers first, with the source of a total shown. (practice)
- **First-run flow:** one quick screen for language, UI scale, text size, colour-blind palette and control scheme with live preview, then "Play tutorial" primary and "Skip" secondary; remember the answers. Why: accessibility options must come before the first frustration. (practice)
- **Make the first game gentle:** default the first Skirmish to a small map and an easy AI profile, with difficulty changeable mid-game (GAG intermediate). (source)

## 6. Accessibility checklist (Game Accessibility Guidelines tiers)

Items are from the GAG full list unless marked (project). (source)

**Basic**
- Remappable controls.
- Readable default font size; high contrast between text/UI and background.
- No essential information by colour alone (teams, hex ownership, status, damage: add shape, pattern, icon, label).
- Large, well-spaced interactive elements for small and touch screens.
- All UI reachable with the gameplay input method; simple controls or a simpler alternative.
- Interactive tutorial; several difficulty levels; adjustable game speed.
- Subtitles for important speech, clearly presented; no speech input required.
- Game starts without several menu levels.

**Intermediate**
- Contrast option; choice of text colours (at least low and high contrast).
- Resizable (and ideally rearrangeable) UI.
- Difficulty changeable mid-game; many gameplay variables exposed (AI profile, resources, fog).
- Key actions on digital controls; more than one input device at once.
- Customisable subtitles available before sound plays.
- Colour-blind-safe palette with selectable alternative (project goal, not a numbered GAG item).

**Advanced**
- Fine font size adjustment.
- Screen reader / text-to-speech for menus and the hex board (read selected unit, tile and available actions). Why: the board is the hardest part to reach without sight.
- Simple control schemes for switch or eye tracking.
- No precise timing needed: actions allowed while paused, or skip.

**Strategy-specific (project)**
- Untimed single-player; any multiplayer timer adjustable and extendable; animations skippable.
- Persistent turn log and "since your last turn" summary, so memory is never required.
- Reduce-motion option (no screen shake or camera sweeps); avoid flashing above about 3 flashes per second (WCAG-derived figure).
- Every sound cue has a visual cue and the reverse.

## Top rules

1. Continue first, 5 to 7 top-level items, Esc/B goes back one level, destructive actions confirm with Cancel focused.
2. Every screen works with keyboard, mouse, controller and touch; focus is visible and set by default.
3. Control hints and the Controls screen are built from live GUIDE bindings and device glyphs.
4. Disabled and empty states say why and what to do; states never rely on colour alone; text contrast at least 4.5:1.
5. Layer onboarding: skippable interactive tutorial, one-time contextual hints, data-driven glossary with nested tooltips that work by focus as well as hover.

## Sources

- Game Accessibility Guidelines, full list: https://gameaccessibilityguidelines.com/full-list/
- Xbox Accessibility Guidelines overview: https://learn.microsoft.com/en-us/gaming/accessibility/guidelines
- XAG 101 Text display: https://learn.microsoft.com/da-dk/gaming/accessibility/xbox-accessibility-guidelines/101
- XAG 102 Contrast: https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/102
- XAG 107 Input: https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/107
- XAG 112 UI navigation (via the XAG overview search): https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/112
- Crusader Kings 3 dev diary 16, tutorials, tooltips and encyclopedias: https://admin-forum.paradoxplaza.com/forum/developer-diary/ck3-dev-diary-16-tutorials-and-tooltips-and-encyclopedias-oh-my.1345581
- PC Gamer on CK3 learnability: https://pcgamer.com/the-crusader-kings-3-team-is-working-hard-to-make-the-game-easier-to-learn
- Game UX tutorial design (Inworld): https://inworld.ai/blog/game-ux-best-practices-for-video-game-tutorial-design
- Onboarding techniques (Roblox): https://create.roblox.com/docs/production/game-design/onboarding-techniques
- Onboarding for games (Apple): https://developer.apple.com/app-store/onboarding-for-games/
- Nielsen's 10 usability heuristics (background, not fetched): https://www.nngroup.com/articles/ten-usability-heuristics/

Gaps: AbleGamers, Can I Play That, GDC talks and The Gamer's Brain were not fetched; rules attributed to them are marked (practice). XAG 112 and the exact XAG 101/102/107 pages were seen only as search summaries; check the full pages before citing numbers externally.
