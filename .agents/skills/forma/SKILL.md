---
name: forma
description: Model props and hard-surface objects for Simple War (crates, sites, buildings, vehicles, weapons, terrain pieces) with forma, a headless modelling tool, and export them as .glb for Godot plus a preview PNG. Use for any new 3D mesh or model in this project. Not for sprites of units, rigging, animation or painting skins: that is `hx art skin` / `hx art walk` (Blender).
---

# forma in Simple War

forma turns a short script (Forma-Pipe) into a watertight model in milliseconds, with a four-view preview and a blueprint, and no GUI. It replaced Blender as the project's modelling tool on 2026-12-05 (owner's choice). Blender stays only for what forma does not do: rigging, posing, animating, painting and rendering unit sprites (`hx art skin`, `hx art touchup`, `hx art walk`).

The language, primitives, selectors and recipes are in [upstream.md](upstream.md) (forma's own skill, v0.4.5). Read it before the first model of a session, or run `harness/bin/hx forma spec` for the short reference (`--topic deform|curves|uv|remesh|scene` for the rest).

## How to run it here
- Always through `harness/bin/hx forma <forma arguments>`. It uses the pinned npm build in `harness/tools/forma` (installed on first use with `npm ci`). Do not use `npx forma-3d` (unpinned) or the MCP server unless the owner sets it up.
- Paths: pass Windows paths (`C:\...` or repo-relative); the tool runs under Node.
- One call builds, checks, previews and exports:
  `harness/bin/hx forma eval --strict --critique --scene --out assets/models/<name>/<name>.glb --render assets/models/<name>/<name>.png --draw assets/models/<name>/<name>.svg assets/models/<name>/<name>.forma`
- Keep the `.forma` script next to its outputs: the script is the source; the `.glb` is regenerated from it.
- Look at the PNG (Read tool) before calling a model done. Never deliver a model that fails `--strict` (`WT=ok NM=0` in the output).

## Project conventions
- Units are metres (forma's default). Size models to the game's scale: a rifleman is about 1.8 m tall; give the size in the bead or task notes.
- forma is Z-up; `.glb` export converts to Godot's Y-up, so models import standing upright. Put the base at z = 0 (`z0=0`, `align_z0(0)`), centred on x and y, so the Godot origin is the footprint centre.
- Name parts plainly (`hull`, `turret`); prefix helpers with `_` so they stay out of the export. Use `--scene` whenever a model has more than one part.
- Materials: flat colours with `mat(...)` (sRGB 0..1). Keep the palette muted and readable from the game's camera; no textures (forma has no image textures).
- Godot side: `.glb` files under `res://` import as scenes. Gameplay data stays in `data/` packages; a model is art, referenced by content, never a source of rules (AGENTS.md §5).
- Licence: forma is GPL-3.0-or-later and is used as a tool only. Nothing of forma ships in the game; models it outputs are ours.

## What forma cannot do (use something else)
- Rigs, bones, poses, animation, shape keys: none. Unit sprites stay on `hx art skin` (Blender).
- Rendering at an arbitrary camera angle or with toon shading: the preview has fixed views only (`quad`, `front`, `back`, `left`, `right`, `top`, `iso`). Game sprites at 8 facings come from the Blender pipeline or from Godot.
- Painted or image textures, UV painting, baking: none (`unwrap()` makes UVs; colour is per material).
