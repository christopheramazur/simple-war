# Vendored: custom_graph_editor

This folder is a plain copy of the upstream addon, committed as ordinary files
(it used to be a gitlink with no `.gitmodules`, which left worktrees empty).

- Upstream: https://github.com/tehelka-gamedev/godot-custom-graph-editor
- Pinned commit: `17b1921a2184663551648982c21bc0a7da16b40a` (tag `v0.6.1-beta`)
- Licence: MIT, Copyright (c) 2025 Tehelka (see `LICENSE`, kept unchanged)
- Files: 104, byte-identical to that upstream commit's `addons/custom_graph_editor` tree
- Used by: `addons/simple_war_tools/war_data_panel.gd` (`graph_editor.tscn`) and
  `src/tools/trigger_graph.gd`

To upgrade, copy the new upstream tree over this folder, keep `LICENSE`, and update
the pinned commit above.

Decision: owner, 2026-12-27 (bead sw-aefx): "if we are using it, vendor it."
