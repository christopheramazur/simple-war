# Live UI editing

The running game can reload `data/ui` as you save files, so the owner and Claude
can change how a screen looks and see the result without a restart. The match,
the selection and any open windows stay as they are. This is a development tool:
it only runs from the project folder with the `--ui-live` argument, never in an
exported build.

Code: `src/presentation/ui/ui_live.gd` (autoload `UiLiveMode`). Tests:
`tests/presentation/test_ui_live.gd`.

## Start it

From the repo root in Git Bash:

```bash
# A window you can see and click (the usual way)
./Godot_v4.7.2-stable_win64.exe --path . -- --ui-live

# Straight into a scene, still live
./Godot_v4.7.2-stable_win64.exe --path . res://src/presentation/angelfall/angelfall.tscn -- --ui-live
```

The console prints `UiLive: watching res://data/ui; requests and remarks in <folder>`.
That folder is `%APPDATA%/Godot/app_userdata/Simple War/ui_live/`. In Git Bash:

```bash
LIVE="$APPDATA/Godot/app_userdata/Simple War/ui_live"
```

Without `-- --ui-live` the autoload removes itself on its first frame. An export
has no `editor` feature, so it is off there even with the argument
(`UiLive.wanted`).

## What is watched

About twice a second the game checks every `.json` file under `data/ui`. It
compares the MD5 of each file to the last poll and reloads the ones that changed:

| File | What reloads |
|---|---|
| `data/ui/panels/*.json` | that panel spec (`UiPanel`); the war room redraws its panels |
| `data/ui/styles.json`, `data/ui/themes/*` | the theme (`UiTheme`), applied to the window again |
| `data/ui/layouts/war_room.json` | the war room frames are rebuilt; panels, map and open windows are kept |
| `motion.json`, `sound.json`, `terrain_look.json`, `hex_layout.json`, `map_marks.json` | that table's cache is dropped and read again on next use |

**A broken file keeps the last good look.** If a file does not parse, or a panel
or layout fails validation, its cache is left alone. The error appears in red at
the top left of the window and in `status.json`:

```json
{"time": "...", "used": ["res://data/ui/panels/x.json"], "errors": ["styles.json: line 3: ..."]}
```

Fix the file and save it again: the error clears on the next poll.

## Screenshot on request

Create an empty `request` file. Within half a second the game writes:

```bash
touch "$LIVE/request"
# then read
"$LIVE/shot.png"    # the window as it is (a schematic of the panel boxes when headless)
"$LIVE/shot.json"   # time, scene, size, errors, and the visible panels
```

Each entry in `shot.json` → `panels` is a frame or a data panel:

```json
{"kind": "panel", "id": "selection_commander", "file": "res://data/ui/panels/selection_commander.json", "rect": [8, 220, 288, 300]}
{"kind": "frame", "id": "commanders", "file": "res://data/ui/layouts/war_room.json", "rect": [8, 56, 288, 160]}
```

The request file is removed once it has been answered, so wait until
`"$LIVE/request"` is gone before reading.

## Remarks (F8)

1. Press **F8**. A hint at the top says to click a control.
2. Click the control you mean. A text box opens.
3. Type the remark and press **Enter**. **Esc** cancels.

Each remark is saved as:

- `"$LIVE/remarks/<stamp>.json"`: the remark, plus the control's class and
  rect, its panel and that panel's data file, its frame and layout file, and
  its style (`theme_type_variation`);
- `"$LIVE/remarks/<stamp>.png"`: a screenshot taken at that moment;
- a line in `"$LIVE/remarks.md"`, one per remark, to read in one go.

## The loop with Claude

1. The owner starts the game live (above) and plays to the screen in question.
2. The owner marks what bothers them with F8, or tells Claude in chat.
3. Claude reads `remarks.md` and the remark JSON. That says which file to edit,
   for example `data/ui/panels/selection_commander.json` or the `HudLabel`
   entry in `styles.json`.
4. Claude edits the file. The game picks it up within half a second.
5. Claude asks for a screenshot (`touch "$LIVE/request"`), reads `shot.png` and
   `shot.json`, and checks `status.json` for errors.
6. The owner looks at the live window and says yes, no, or "more".

Repeat steps 3 to 6. The game never restarts, so the match is still there.

## How a session ends

- **Keep it:** check that nothing broke, then commit the `data/ui` changes:
  ```bash
  hx godot test --dir tests/presentation
  hx ui tour                   # the lint at 720 and 800 must stay clean
  git add data/ui && git commit -m "<bead>: <what changed on screen>"
  ```
- **Drop it:** `git checkout -- data/ui` (the game reloads the old look live).
- **Not done yet:** each remark that is left becomes a bead
  (`bd create "UI: <remark>" -d "<panel>, <file>; see remarks/<stamp>.png"`).
  Then clear `"$LIVE/remarks.md"` and `"$LIVE/remarks/"` so the next session
  starts fresh.
- A remark that needs code rather than data (a hard-coded size or colour) is a
  bead too. Name the script and line in it.

## Limits

- Layout rebuilds are live in the war room only (it joins the `ui_live` group
  through `ui_live_reload`). The main menu and the creature arena take theme
  and style changes and answer screenshots, but their layouts change only on a
  restart.
- The war room backdrop is not restyled live.
- A transient frame pinned open may close when the layout is rebuilt.
- Sizes, positions and colours set in scripts (`custom_minimum_size`, `Color(`)
  are not live. They are listed in bead sw-iqz6.5's notes. The ones worth
  moving into `data/ui` have their own beads.
