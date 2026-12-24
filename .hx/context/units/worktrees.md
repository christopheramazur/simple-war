+++
id = "worktrees"
order = 66
fixed = false
+++
## 6. Working rules: worktrees
- **Clean up a worktree when its work is finished** (merged, or dropped), in the same session: `hx worktree remove <path>`, run from the main checkout. It removes the folder, git's record and the uv cache entries built from it; the branch stays. Don't use plain `git worktree remove` or `rm -rf`: they leave the uv cache entries, and sometimes the folder.
  - `hx worktree clean` lists every finished worktree and why the others are kept; `--apply` removes them. It keeps uncommitted files, commits that `main` lacks, unfinished beads and anything used in the last 24 hours.
  - Before `--force`, look at what the folder holds. Ledger or transcript files need the owner's OK.
  - Autopilot's merge gate already does this for the beads it merges.
