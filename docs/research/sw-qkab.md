# sw-qkab: where addons/custom_graph_editor comes from, and how worktrees get it

Bead: sw-qkab (research for sw-oc11, sw-blu9, sw-8xof). Result: a finding, no code changed.

**Status (sw-aefx, 2026-12-27):** option 2 is done. The owner said "if we are using it, vendor it", and the addon is used (`war_data_panel.gd`, `trigger_graph.gd`). The gitlink is gone and the 104 files are tracked at `addons/custom_graph_editor/`, pinned to `17b1921`; see `addons/custom_graph_editor/VENDORED.md`.

## Question

`addons/custom_graph_editor` is a gitlink (mode 160000) with no `.gitmodules`. Where does it come from, is its source recorded anywhere, which step in the WIP commits deletes the gitlink, and which of three fixes should be used: a `.gitmodules` with the URL, vendoring the addon as plain files, or copying or linking it from the main checkout?

## Answer

**Recommend vendoring the addon as plain files (option 2).** Remove the gitlink, add the 104 files of the addon as ordinary tracked files, keep its MIT `LICENSE`, and record the upstream commit in the addon's notes. It needs no remote and no account, it makes the addon a normal part of every worktree, and it removes the gitlink that all three beads trip over. Converting a gitlink to plain files has precedent in this repo: `GD-Agentic-Skills` is now a plain tree (`git ls-tree HEAD GD-Agentic-Skills` shows `040000 tree`), and the comment in `merge_main` (`harness/src/hx/autopilot.py`) describes the same conversion for it.

The source **is recorded**, just not in this repo: the gitlink points at upstream commit `17b1921` of `github.com/tehelka-gamedev/godot-custom-graph-editor` (author Tehelka, tag `v0.6.1-beta`). Nothing local records the URL, but the commit exists upstream, and the local folder is byte-identical to that commit's `addons/custom_graph_editor` tree.

The WIP deletions are **not explained**. Eight WIP commits delete the gitlink, and I could not reproduce the deletion with any git operation (details below). The fixes above sidestep the problem; a guard in `save_wip` is still worth having.

## Evidence

**Where the gitlink came from.**
- `git log --diff-filter=A -- addons/custom_graph_editor`: first added in `8cd8529f` ("red commit", 2026-03-22), a one-line diff (`addons/custom_graph_editor | 1 +`). Later re-added by hand in commits such as `2a048808`, `40a4e4a5`, `591f2f4d`, `6a9b7070` and `915f4b43`. No commit ever tracked the addon's files as plain files on `main`.
- `git log --all -- .gitmodules`: zero commits. The repo has never had a `.gitmodules`.
- `.git/config` has no `submodule.*` entries, and the main checkout has no `.git/modules`.
- The addon folder in the main checkout is a plain folder with no `.git` inside, 104 files, 378K.
- `addons/custom_graph_editor/plugin.cfg` says `author="Tehelka"`, `version="0.6.1-beta"`. `LICENSE` is MIT, "Copyright (c) 2025 Tehelka".

**Upstream match (read-only clone of `tehelka-gamedev/godot-custom-graph-editor`, bare, `--filter=blob:none`).**
- `git cat-file -t 17b1921a2184663551648982c21bc0a7da16b40a` → `commit`. The commit is "CHANGELOG: Add info for v0.6.1-beta" (2025-12-30, Tehelka). Tags containing it: `v0.6.1-beta`, `v0.7.0-beta`, `v0.8.0-beta`, `v0.9.0-beta`.
- `git archive 17b1921a… addons/custom_graph_editor` extracted and compared with `diff -rq` against the main checkout's folder: no differences, 104 files on each side.
- The commit is not in this clone's object store (`git cat-file -e` fails here, and the object store is shared by all worktrees). Git has no `.gitmodules` to say where to fetch it from, so a new worktree's gitlink folder is left empty.
- The Godot Asset Library lists the addon too (version 0.7.0-beta, MIT). It is newer than the pinned commit, so upgrading is a separate decision.

**Where the deletions come from.**
- `git log --diff-filter=D -- addons/custom_graph_editor`: eight commits, all `WIP(…): autopilot session ended`: `71a3b83c`, `136a8ea2`, `5a699158`, `9c4ced1f`, `2751191c`, `13f4506a`, `3cfe1edf`, `7df9595f`. Each changes one file: `addons/custom_graph_editor | 1 -`. Where I checked the parent (`9c4ced1f` ← `40a4e4a5` "restore custom_graph_editor gitlink", a hand-made restore), the deletion came right after a restore; I did not check the parents of the other seven.
- The WIP writer is `save_wip` (`harness/src/hx/autopilot.py`, about line 573): `git add -A` then `git commit`. It records whatever the index holds, so the entry was already gone from the index before this step. Neither `autopilot.py`, `swarm.py` nor `repo.py` calls `rm --cached`.
- **Tests run on git 2.56.0 (scratch repos under `/tmp`, removed afterwards):**
  - gitlink, folder absent, `git add -A` → gitlink kept (status shows ` D`).
  - gitlink, folder empty → kept.
  - gitlink, folder with a file → kept (`git add -A` does not add the folder's files either).
  - `git stash push -u` then `git stash pop`, and `git reset --hard` → entry kept.
  - `fill_gitlinks`-style worktree, folder removed by the `merge_main` rmtree step, then `git merge main` → entry kept.
- So the two hypotheses in the beads (`sw-8xof`: "`git add -A` with the folder absent records a deletion"; `sw-oc11`: "the path was empty") are **not** reproduced. The step that removes the index entry is still unidentified.

**Current copy step.** `fill_gitlinks` (`harness/src/hx/swarm.py` and `repo.py`, commit `1a0cf6f5`) copies gitlink folders from the main checkout into a new worktree with `shutil.copytree`. It is only a copy, so it fixes empty worktrees (the `sw-oc11` symptom); it does not touch the index, so it cannot stop the WIP deletions (`sw-8xof`).

## Options compared

| | 1. `.gitmodules` with the URL | 2. Vendor as plain files | 3. Copy or link from main checkout |
|---|---|---|---|
| What changes | Add `.gitmodules` (`url = https://github.com/tehelka-gamedev/godot-custom-graph-editor`, `path = addons/custom_graph_editor`); main folder becomes a real submodule clone | `git rm --cached` the gitlink, `git add` the 104 files; keep `LICENSE` | Nothing new; `fill_gitlinks` already copies |
| Needs owner account or remote | No account (public URL). Needs network on every fresh clone | No | No |
| Fresh worktree gets the addon | Only after `git submodule update --init`; `git worktree add` does not run it, so `fill_gitlinks` stays | Yes, from git itself | Yes, but as a copy, so worktrees can drift from main |
| WIP deletion (`sw-8xof`) | Not fixed: the gitlink still sits in the index | Path is no longer a gitlink; a lost file shows as a file deletion | Not fixed |
| Upgrades | `git submodule update` to a new pin | Manual copy, with the upstream commit noted | Manual, plus the copy |
| Repo size | Negligible | About 378K of text added once | None |

Option 1 is the cleanest on paper, but it keeps the failure mode and adds a network dependency to every worktree. Option 3 is already in place and only papers over the empty folder. Option 2 is the smallest change that removes the cause.

## Not settled

- The command that drops the index entry during an autopilot session. Candidates not yet tested: `git rm --cached`, `git read-tree`, `git checkout -- <path>` with a gitlink, or conflict resolution in a merge that Claude runs by hand. The autopilot transcripts for the eight sessions would show which.
- Whether the owner wants the addon pinned at `v0.6.1-beta` or upgraded to `v0.9.0-beta` when vendoring (the vendored copy is a choice, not a fact this research settles).
- Whether the owner accepts vendoring. This is a repo-level change, so it needs the owner's yes; no account or remote is needed to make it.

## Recommendation and follow-up beads

1. **Vendor `addons/custom_graph_editor` as plain files** (option 2), pinned to upstream `17b1921` (`v0.6.1-beta`), with `LICENSE` kept. Needs the owner's yes. Filed as a follow-up bead below.
2. **Guard `save_wip`:** refuse to commit a deletion of any gitlink path and restore it first (addresses `sw-8xof` even if the trigger is not found). Filed as a follow-up bead.
3. **Do not** add `.gitmodules` unless the owner wants the addon to track upstream releases; if so, `fill_gitlinks` must also run `git submodule update --init`.

Beads `sw-oc11`, `sw-blu9` and `sw-8xof` are not closed here; they should be closed (or re-scoped) by whoever takes the follow-ups.
