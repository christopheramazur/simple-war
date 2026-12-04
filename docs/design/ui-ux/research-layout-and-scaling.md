# Responsive layout, scaling and readability for Simple War (Godot 4.7)

Scope: PC strategy game, Steam Deck (1280x800) as the design target, 1280x720 minimum window, up to 4K and ultrawide. Each rule is followed by a one-line reason. Items marked **(our call)** are recommendations derived from the sources, not numbers a source states.

## 1. Numbers to design against

### Text size
- **Never ship text below 9 px tall at 1280x800.** Valve's Steam Deck review treats this as the hard floor for the smallest on-screen character. Why: it is the pass/fail line for Deck Verified.
- **Aim for 12 px or more at 1280x800 for all text players must read.** Valve names 12 px as the recommended size. Why: 9 px passes review but strains on a 7-inch screen.
- **Measure "px" as body height** (top of the tallest ascender to the bottom of the lowest descender), not the `font_size` number. Xbox defines it that way. Why: the same `font_size` measures differently per font.
- **Xbox PC minimums: 18 px at 1080p, 36 px at 4K** (body height). Consoles: 26 px at 1080p. Why: the strictest published PC figure, and exactly 1.5x Valve's 12 px at 720p.
- **(our call) Author at a 1280x720 base; 12 px is the smallest base size, 14 px is body, 16+ is headings.** At 1080p these become 18/21/24 px, which meets the Xbox PC minimum. Why: one base size satisfies both the Valve and Xbox figures.
- **Offer a text/UI scale option up to 200%** and make layouts survive it. Xbox asks that players can scale text to 200% with no lost content, and that glyphs and icons scale with it. Valve also recommends configurable text size. Why: the standard accessibility ask; it also covers 4K and far-away monitors.
- **At 200%, scrolling in one direction is acceptable; scrolling in both directions to read one panel is not.** Why: Xbox's own rule for scaled UI.
- **Do not bake text into images** (logos excepted). Why: it cannot scale, be re-contrasted, or be localised.

### Line length and spacing (blocks of more than two lines)
- **Max about 80 characters per line (40 for CJK).** Why: Xbox's minimum for readable blocks.
- **Line spacing at least 1.5x within paragraphs; paragraph spacing at least 2x the line spacing; letter spacing 0.12 em; word spacing 0.16 em.** Why: Xbox minimums if players cannot adjust these. (our call) Apply them to prose (dialogue, descriptions); keep stat tables tighter.
- **Left-aligned text, sentence case; all-caps only for one or two word labels.** Why: Xbox guidance; centred or justified blocks are harder to scan.
- **Ship at least one plain sans-serif font with full character sets for every supported language.** Why: Xbox font rules; missing glyphs show as boxes.

### Contrast (Xbox XAG 102)
- **Normal text and meaningful visuals: 4.5:1.** Large text (36 px at 1080p on PC) and disabled text: 3:1. Input and placeholder text: 4.5:1.
- **Offer a high-contrast mode at 7:1.** Why: the published target for that mode.
- **Measure against the lightest part of a non-solid background.** Why: text over gradients or map art fails at its worst spot.
- **Never carry meaning by colour alone** (teams, hex ownership, health): add shape, pattern or icon. Why: colour-blind players; Xbox XAG 102/103.
- **Put a solid or semi-opaque backing behind text drawn over the map or battle view**, opacity adjustable if feasible. Why: the scene behind is always changing, so contrast cannot otherwise be guaranteed.

### Hit targets
- **Mouse: at least 24x24 px at the target resolution, or enough spacing between smaller targets.** WCAG 2.2 sets this for web CSS pixels. Why: the only formal desktop number.
- **Touch and controller-first screens: 44x44 px.** WCAG's enhanced target size and Apple's default for touch are both 44; Apple's absolute minimum is 28; Meta suggests padding to 48 dp. Why: fingers are far less precise than a cursor.
- **(our call) At the 1280x720 base: buttons at least 36 px tall, list rows at least 32 px, small icon buttons (hex map, editor tools) with a 32 px hit area even if the art is 16 px.** Why: the Deck touch screen is a real input, and 1080p scaling keeps these comfortable.
- **The hit area may exceed the drawn art**: use padding or `custom_minimum_size`, not bigger art. Why: dense strategy UIs need small visuals, not small targets.
- **Controller focus:** every interactive control needs `focus_mode`, a visible focus style and sensible `focus_neighbor_*` paths. Why: Valve requires full controller access in the default config, with matching glyphs.

## 2. Godot 4 specifics

### Project settings (Display > Window)
- **Base size 1280x720, Stretch Mode `canvas_items`, Aspect `expand`.** Why: Godot's docs recommend `canvas_items` plus `expand` for non-pixel desktop games and say `expand` suits ultrawide and tall screens. (The docs' example base is 1920x1080; we pick 1280x720 so the Deck target is the 1.0 scale and nothing is authored smaller than it will be shown.)
- **Set `get_window().min_size` to the base size at startup.** Why: stops the window shrinking below what the layouts were built for; Godot's docs suggest this pattern for apps.
- **Use `canvas_items`, not `viewport`, for UI.** Why: `viewport` renders at base size then scales the bitmap, so text blurs above 720p.
- **Drive the player's UI-scale option with `Window.content_scale_factor`** (default 1.0). It multiplies on top of the stretch scale, and Godot's docs point to exposing it in options for accessibility. Why: the supported global "make everything bigger" lever.
- **The logical size shrinks as scale grows.** Logical viewport = window size / (stretch scale x `content_scale_factor`). A 1280x720 window at 200% shows a 640x360 layout. Why: this is the real worst case and what cuts content off.
- **(our call) Clamp the scale options so the logical viewport never falls below about 960x540**, and grey out larger choices. Why: 200% on a 720p window cannot fit any dense screen.
- **`GUI > Theme > Default Theme Scale` is read only at startup**, so do not use it as a runtime setting. Why: from Godot's docs.
- **Keep Stretch Scale Mode `fractional` (default).** `integer` is for pixel art. Why: windows like 1440p need non-integer scaling.

### Theme
- **One default font and `default_font_size` in the project Theme, plus type variations for Heading, Body, Caption.** Never hard-code `font_size` overrides in scenes. Why: a single place to enforce the 12 px floor.
- **(our call) Add a text-scale multiplier applied to the Theme font sizes**, separate from `content_scale_factor`. Why: lets players grow text without growing every margin and icon, which helps tight panels.
- **Use theme constants for spacing** (`separation`, `margin_*`), not per-scene numbers. Why: spacing then scales with the theme.

### Containers and anchors
- **Root of each screen: a Full Rect `Control` (anchors 0 to 1) holding a `MarginContainer` for the safe margin.** Why: everything inside follows the window.
- **Build with `VBoxContainer`, `HBoxContainer`, `GridContainer`, `HFlowContainer`; use anchors only to pin a few corners.** Why: containers compute minimum sizes; manual offsets do not.
- **Let size flags divide space:** `SIZE_EXPAND_FILL` on the flexible child, `size_flags_stretch_ratio` for proportional splits (2:1 map to panel). Why: from Godot's container docs.
- **Use `custom_minimum_size` for floors, never a fixed `size`.** Why: containers override `size` and `position` of their children, so values set in code are reset.
- **Wrap anything that can exceed the window height in a `ScrollContainer`** holding a single `VBoxContainer` with horizontal `SIZE_EXPAND_FILL`; disable horizontal scrolling where unwanted (`horizontal_scroll_mode`). Why: it scrolls instead of clipping.
- **Give the `ScrollContainer` a bounded size** (expand-fill in its parent, or a `custom_minimum_size` height). Why: an unconstrained one grows to its content and never scrolls.
- **Use `HFlowContainer` for toolbars, tag rows and button rows.** Why: it wraps like text instead of overflowing.
- **Use `AspectRatioContainer` only for art that must keep proportions** (portraits, minimap). Why: the rest of the UI should fill, not letterbox.
- **`CenterContainer` keeps children at minimum size**, so pair it with a `custom_minimum_size` width for menus. Why: documented behaviour.

### Text controls
- **`Label.autowrap_mode` = Word (Smart) for text of unknown length, and give it a width** via `custom_minimum_size.x` or an expanding parent. Why: an autowrapping label with no width constraint collapses to a thin column or zero height; forum reports are common.
- **Do not combine `clip_text` with autowrap** unless the label's vertical size flag is fill. Why: a forum report shows it collapsing to 1 px so the text vanishes.
- **Use `text_overrun_behavior` = Trim Ellipsis for single-line items with a width** (list rows, unit names), with a tooltip holding the full text. Why: ellipsis tells the player text is missing; clipping does not.
- **`RichTextLabel`: `fit_content` for panels that size to their text; a scrolling area for long logs.** Why: otherwise it does not report its text height to the parent.
- **Test with long strings:** a 30-character unit name, German-length labels, 200% scale. Why: the cheapest overflow detector.

### Pitfalls
- **Setting `position` or `size` in code on a container child** is overwritten at the next layout pass. Use `custom_minimum_size`, size flags, or `set_deferred`.
- **Manual anchors inside a container** fight the container; pick one system per subtree.
- **Nested `ScrollContainer`s** make wheel and focus behaviour unpredictable; one per panel.
- **Minimum-size bloat:** one child with a big `custom_minimum_size` (or a long non-wrapping label) raises every ancestor's minimum, so content leaves the screen. Find it by printing `get_combined_minimum_size()` up the tree.
- **Mouse filter:** a transparent full-rect container on `STOP` swallows clicks; use `IGNORE` or `PASS` on decorative containers.
- **Layout is deferred:** read `size` after a frame or two (`await get_tree().process_frame`), not in `_ready()`.

## 3. Layout patterns that survive resizing

- **(our call) Safe margin of 2-3% per edge, at least 16 px at base.** PC has no hard overscan, but TVs and handhelds can crop. Put it in the root `MarginContainer` so one place controls it.
- **Menus: a centred column with a maximum width of about 480-640 px at base and `custom_minimum_size` on buttons.** Why: buttons stretched across 21:9 are hard to track.
- **Dialogs: max height about 80-90% of the viewport, body in a `ScrollContainer`, button row pinned outside it.** Why: confirm buttons must never scroll away.
- **(our call) War room: a fixed 320-380 px side panel (`custom_minimum_size.x`) and an expanding centre.** Why: panel text stays readable and the extra width goes to the battle view. Use stretch ratios only where both sides scroll.
- **Ultrawide:** with `expand`, extra width becomes extra viewport. Show more map in the world camera, keep menus and dialogs centred with a max width, and anchor HUD clusters to the left and right edges. Why: a stretched 16:9 layout leaves gaps and strands far-edge HUD.
- **Avoid letterboxing (`keep`) on desktop.** Why: it wastes the screen; Godot's docs steer desktop games to `expand`.
- **Narrow windows (4:3 or narrower):** stack panels vertically or switch to a compact layout below a width threshold. Why: fixed side panels eat too much of a narrow view.
- **Tabs (War Data editor, workshop):** scrollable tab content, short labels, and `TabBar.scrolling_enabled` for overflow. Why: tab rows overflow first at 720p.
- **Dense tables (squad stat cards):** fixed numeric columns right-aligned, the name column `SIZE_EXPAND_FILL` with ellipsis. Why: numbers must not wrap; names can truncate.
- **Event feed and logs:** a scrollable `RichTextLabel` with bounded height. Why: new lines cannot push other UI around.
- **Bottom-anchored controls:** anchor to the root's bottom edge, not a fixed Y. Why: the viewport grows vertically on taller windows.

## 4. Test matrix and automated checks

### Matrix (window size x UI scale)
| Window | UI scales | Why |
|---|---|---|
| 1280x720 | 100%, 150%, 200% | Minimum window; worst case (logical 640x360 at 200%, or the clamp) |
| 1280x800 | 100%, 150% | Steam Deck native |
| 1920x1080 | 100%, 150%, 200% | Most common PC |
| 2560x1440 | 100%, 200% | Common PC |
| 3840x2160 | 100%, 200% | 4K |
| 2560x1080, 3440x1440 | 100% | Ultrawide 21:9 |
| 1024x768 | 100% | Narrow, only if the window may go below 16:9 |

- **Decide and record which combinations are unsupported** (for example 200% at 720p, via the clamp). Why: an impossible combination is a design decision, not a layout bug.
- **Prioritise screens:** war room, skirmish setup, options, results, War Data tabs, workshop, dialogue. Why: the densest ones break first.

### Automated checks
- **Per screen and cell, a GUT test (run via `hx godot test`):** instance the scene, set the window size and `content_scale_factor`, wait two frames, then walk the `Control` tree.
- **Assertions per visible `Control`:**
  - its global rect is inside the viewport unless a `ScrollContainer` ancestor owns it;
  - `size >= get_combined_minimum_size()` (a violation means a parent is clipping it);
  - a label with ellipsis or `clip_text` is flagged if the font's string width exceeds `size.x`;
  - sibling interactive controls do not overlap by more than a few pixels;
  - interactive controls meet the minimum hit size;
  - every theme font size is at least 12 (9 is the absolute floor).
- **Root fit check:** each screen root's `get_combined_minimum_size()` must not exceed the smallest logical viewport allowed. Why: the most direct test of "does it fit".
- **Screenshots:** `get_viewport().get_texture().get_image().save_png(...)` needs a rendering window (not `--headless`), so use the `hx godot mock` approach that opens a window briefly. Save one PNG per screen per matrix cell.
- **Compare with approved baselines** by tolerant image diff, and add an edge-band check (non-background pixels in the outermost 1-2 px suggest content running off-screen).
- **Contrast check from the Theme**, not pixels: compute ratios from text and background colours; assert 4.5:1 for text styles and 3:1 for disabled. Why: cheap and deterministic.
- **Pseudo-localisation:** rerun the layout test with every string doubled or padded. Why: finds overflow before translation exists.
- **Manual pass each milestone** on a real Deck or a 1280x800 window, read at arm's length. Why: Valve's rule assumes about 30 cm viewing.
- **Editor aid:** set the embedded game to Stretch to Fit, and use Window Width/Height Override for small test windows (from Godot's docs).

## 5. Anti-patterns

- Hard-coded `size`/`position` for panels, or pixel offsets tuned at 1080p only.
- Authoring at 1080p or higher and shrinking down: fonts fall under 12 px at 720p.
- `viewport` stretch for a text-heavy UI (blurry text).
- `keep` aspect (letterbox) on desktop, or stretching a 16:9 layout across ultrawide.
- Fixed-height panels with variable content and no `ScrollContainer`.
- `clip_text` used to hide overflow instead of wrap, scroll, or ellipsis with a tooltip.
- An autowrapped label with no width constraint.
- One huge `custom_minimum_size` forcing a whole window layout wider than the screen.
- Transparent full-rect containers with mouse filter `STOP`.
- Text under 12 px for "secondary" info (stat labels, event feed, tooltips); in a strategy game these are exactly what players must read.
- Meaning carried by colour alone; contrast tested on menus but not on text over the map.
- Text baked into images or atlases.
- A UI scale option that is never tested at its extremes.
- Hit areas sized to the art (16 px icon, 16 px click) in a game that supports touch.
- Testing only in the editor window at your own monitor's resolution.

## Sources
- Steamworks, Steam Deck / Steam Machine compatibility review: https://partner.steamgames.com/doc/steamdeck/compat
- Godot docs, Multiple resolutions: https://docs.godotengine.org/en/stable/tutorials/rendering/multiple_resolutions.html
- Godot docs, Size and anchors: https://docs.godotengine.org/en/stable/tutorials/ui/size_and_anchors.html
- Godot docs, Using containers: https://docs.godotengine.org/en/stable/tutorials/ui/gui_containers.html
- Godot docs, Label class: https://docs.godotengine.org/en/stable/classes/class_label.html
- Godot forum, wrapping Label in ScrollContainer: https://forum.godotengine.org/t/wordwrapping-label-in-scrollcontainer-wrapping-at-every-new-word-and-not-at-end-of-container-custom-minimum-size/41330
- Godot forum, container won't change its height: https://forum.godotengine.org/t/container-wont-change-its-height/45396
- Xbox Accessibility Guideline 101, text display: https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/101
- Xbox Accessibility Guideline 102, contrast: https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/102
- WCAG 2.2, Target Size (Minimum): https://www.w3.org/WAI/WCAG22/Understanding/target-size-minimum.html
- Game Accessibility Guidelines, adjustable font size: http://gameaccessibilityguidelines.com/allow-the-font-size-to-be-adjusted/
- Apple HIG, designing for games (touch target sizes): https://developer.apple.com/design/human-interface-guidelines/designing-for-games
- Meta Horizon accessibility (48 dp hit area): https://developers.meta.com/horizon/design/accessibility/

Verification notes: Valve and Xbox numbers and the Godot stretch settings were read from the pages above. WCAG's 24/44 px figures are web CSS pixels, used here only as the nearest published reference. The Label/`clip_text` collapse and ScrollContainer sizing advice rests on forum reports (Godot 4.2 to 4.6) plus general container behaviour, so re-verify on 4.7. No GDC talk on scalable UI was located, so none is cited.
