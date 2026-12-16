"""Repository operations shared by hx autopilot and hx human (sw-vh75.8): git, a cross-process file lock,
the merge gate (main merged in, the checks a change needs, fast-forward, push), the backlog picker and bd calls.

Moved here from hx.swarm when the swarm (a temporary run that ended 2026-11-24) was retired.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from contextlib import contextmanager
from pathlib import Path

from hx import paths

ROOT = paths.main_root()
WT_ROOT = ROOT.parent / f"{ROOT.name}-worktrees"
STATE = ROOT / "harness" / "data" / "repo"  # lock files
# Files a headless agent's branch may not change (the merge gate refuses it): guardrails and the gateway.
PROTECTED = {"harness/src/hx/gateway/litellm_hooks.py", "harness/config/providers.toml",
             "harness/src/hx/commands/delegate.py", "harness/src/hx/gateway/pacer.py", "opencode.json", ".mcp.json",
             "harness/context/units/approvals.md", "harness/src/hx/repo.py"}
_PATH = re.compile(r"\b((?:src|harness|data|tests|addons|docs)/[\w./-]*\w)")


def log(msg: str) -> None:
    print(f"[repo] {msg}", file=sys.stderr)


def event(kind: str, **kw) -> None:
    log(f"{kind} {json.dumps(kw, default=str)}")


@contextmanager
def file_lock(name: str, timeout: float = 600, stale: float = 900):
    """Cross-process lock: agents run `hx swarm merge` in their own processes."""
    p = STATE / "locks" / f"{name}.lock"
    p.parent.mkdir(parents=True, exist_ok=True)
    t0 = time.time()
    while True:
        try:
            fd = os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            os.write(fd, str(os.getpid()).encode())
            os.close(fd)
            break
        except FileExistsError:
            try:
                if time.time() - p.stat().st_mtime > stale:
                    p.unlink(missing_ok=True)
                    continue
            except OSError:
                pass
            if time.time() - t0 > timeout:
                raise TimeoutError(f"lock {name} busy")
            time.sleep(0.5)
    try:
        yield
    finally:
        p.unlink(missing_ok=True)


def git(*args: str, cwd: Path = ROOT, check: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, encoding="utf-8",
                          errors="replace", check=check, timeout=600)


def fill_gitlinks(wt: Path) -> list[str]:
    """Gitlink folders (GD-Agentic-Skills, addons/custom_graph_editor) are empty in a new worktree, and in the main
    checkout they are plain folders without their own .git. Copy them in: a separate copy, never a link back."""
    import shutil
    done = []
    for line in git("ls-files", "-s", cwd=wt).stdout.splitlines():
        if not line.startswith("160000 "):
            continue
        path = line.split("\t", 1)[1]
        src, dst = ROOT / path, wt / path
        if not src.is_dir() or (dst.exists() and any(dst.iterdir())):
            continue
        try:
            shutil.copytree(src, dst, dirs_exist_ok=True, ignore=shutil.ignore_patterns(".git"))
            done.append(path)
        except OSError as e:
            log(f"fill_gitlinks {path}: {e!r}")
    return done


def merge_main(wt: Path, branch: str) -> subprocess.CompletedProcess:
    """`git merge main` in the worktree. If untracked files are in the way (a gitlink folder that fill_gitlinks
    copied in and main has since made plain files, as sw-c9l did with GD-Agentic-Skills; or generated .uid files),
    clear them and try once more: they are copies or generated, and main's tracked version wins. Caller holds the
    git lock; on failure the merge is aborted."""
    import shutil
    args = ("merge", "--no-edit", "-m", f"Merge main into {branch}", "main")
    r = git(*args, cwd=wt)
    out = r.stdout + r.stderr
    if not r.returncode or "untracked working tree files would be overwritten" not in out:
        if r.returncode:
            git("merge", "--abort", cwd=wt)
        return r
    git("merge", "--abort", cwd=wt)
    main_tree = git("ls-tree", "-r", "-t", "--name-only", "main", cwd=wt).stdout.splitlines()
    main_set = set(main_tree)
    for line in git("ls-files", "-s", cwd=wt).stdout.splitlines():  # gitlinks that main now tracks as folders
        if line.startswith("160000 "):
            path = line.split("	", 1)[1]
            if path in main_set and (wt / path).is_dir():
                shutil.rmtree(wt / path, ignore_errors=True)
    for line in out.splitlines():
        if line.startswith("	"):
            f = wt / line.strip()
            if f.is_file() and line.strip() in main_set:
                f.unlink(missing_ok=True)
    r = git(*args, cwd=wt)
    if r.returncode:
        git("merge", "--abort", cwd=wt)
    return r


def _checks_for(changed: list[str]) -> list[list[str]]:
    checks = []
    # the Godot check's own tooling counts as game code: a lint change that only ran pytest turned main red (sw-iqv)
    if any(not f.startswith(("harness/", "docs/", ".beads/")) or f.startswith("harness/godot/")
           or f == "harness/src/hx/commands/godot.py" for f in changed):
        # not ["bash", "harness/bin/hx", ...]: Windows resolves a bare "bash" in System32 (WSL) before PATH
        # a fresh worktree has no .godot import cache: GUT cannot see class_names until an import runs
        checks.append(["uv", "run", "--project", "harness", "--quiet", "hx", "godot", "check"])
        checks.append(["uv", "run", "--project", "harness", "--quiet", "hx", "godot", "test"])
    if any(f.startswith("harness/") for f in changed):
        checks.append(["uv", "run", "--project", "harness", "pytest", "-q", "-x"])
    return checks


class MergeRed(ValueError):
    """The tests failed on the branch with main merged in; main is untouched."""

    def __init__(self, check: str, msg: str) -> None:
        super().__init__(msg)
        self.check = check


def merge_branch(branch: str, wt: Path, timeout: int, protected: frozenset[str] | set[str] = frozenset()) -> tuple[list[str], str]:
    """Bring main into `branch` (checked out at `wt`), run the tests there, then fast-forward main, push, and remove
    the worktree and branch. Main never goes red. Returns (check names, push error or ""). Shared by the swarm and
    hx autopilot; both take the same `git` lock, so their merges never interleave."""
    env = {k: v for k, v in os.environ.items() if k != "HX_REPO_ROOT"}
    for _ in range(3):
        with file_lock("git"):
            if git("rev-list", "--count", f"HEAD..{branch}").stdout.strip() in ("", "0"):
                raise ValueError(f"{branch} has no commits that main lacks; reject it or re-spawn")
            r = merge_main(wt, branch)
            if r.returncode:
                raise ValueError("main does not merge cleanly into the branch. Redo it on the new main, or ask the "
                                 "worker to resolve it: " + (r.stdout + r.stderr)[-400:])
        changed = git("diff", "--name-only", "main...HEAD", cwd=wt).stdout.split()
        if bad := [f for f in changed if f in protected]:
            raise ValueError(f"the branch changes protected swarm guardrail files {bad}; reject it (only the user changes these)")
        checks = _checks_for(changed)
        for c in checks:
            t = subprocess.run(c, cwd=wt, capture_output=True, text=True, encoding="utf-8", errors="replace",
                               stdin=subprocess.DEVNULL, timeout=timeout, env=env)
            if t.returncode:
                raise MergeRed(" ".join(c[-2:]), f"tests failed on the merged branch ({' '.join(c[-2:])}); main is "
                               f"untouched. Send it back to a worker or reject it. Tail:\n" + (t.stdout + t.stderr)[-1500:])
        with file_lock("git"):
            clear_generated_uids(branch)
            ff = git("merge", "--ff-only", branch)
            if ff.returncode:
                if git("merge-base", "--is-ancestor", "HEAD", branch).returncode:
                    continue  # main moved while we tested: merge it in and test again
                raise ValueError("fast-forward of main failed (uncommitted changes in the main checkout?): "
                                 + (ff.stdout + ff.stderr)[-400:])
            p = git("push", "-q", "origin", "HEAD")
            git("worktree", "remove", "--force", str(wt))
            git("branch", "-D", branch)
        if any(c[-2:] == ["godot", "check"] for c in checks):
            refresh_import(env, timeout)
        return [" ".join(c[-2:]) for c in checks], ("" if not p.returncode else p.stderr[-200:])
    raise ValueError("main kept moving during the tests; run the merge again")


def clear_generated_uids(branch: str, root: Path = ROOT) -> list[str]:
    """Delete untracked Godot `.uid` files in the main checkout that `branch` adds. Godot writes them on import
    (refresh_import, an open editor), so a branch that commits the same file would otherwise fail the fast-forward
    ("untracked working tree files would be overwritten"). They are generated, so the branch's copy wins."""
    added = git("diff", "--name-only", "--diff-filter=A", "HEAD", branch, cwd=root).stdout.split()
    untracked = set(git("ls-files", "--others", "--", *[f for f in added if f.endswith(".uid")], cwd=root).stdout.split()) \
        if any(f.endswith(".uid") for f in added) else set()
    for f in untracked:
        (root / f).unlink(missing_ok=True)
    return sorted(untracked)


def refresh_import(env: dict[str, str], timeout: int) -> None:
    """Re-import the main checkout after a merge fast-forwarded it. Only the worktree was imported by the gate, so a
    class_name or asset the merge added is missing from main's .godot cache until something imports it: the game
    run from this checkout then fails to compile scripts that use it (a skirmish wouldn't start). Best effort."""
    try:
        r = subprocess.run(["uv", "run", "--project", "harness", "--quiet", "hx", "godot", "check"], cwd=ROOT,
                           capture_output=True, text=True, encoding="utf-8", errors="replace",
                           stdin=subprocess.DEVNULL, timeout=timeout, env=env)
        if r.returncode:
            event("import_failed", tail=(r.stdout + r.stderr)[-300:])
    except (OSError, subprocess.TimeoutExpired) as e:
        event("import_failed", tail=str(e)[-300:])


def _overlaps(a: set[str], b: set[str]) -> bool:
    return any(x == y or x.startswith(y + "/") or y.startswith(x + "/") for x in a for y in b)


def bead_paths(text: str) -> set[str]:
    """Repo paths a bead's text names (files or folders), to keep two workers off the same files."""
    return {p.rstrip("/.") for p in _PATH.findall(text or "")}


def pick_ready(ready: list[dict], open_beads: list[dict], busy_texts: list[str], c: dict, skip: set[str] = frozenset()) -> dict | None:
    """The next bead the supervisor may spawn on its own, or None. `ready`: `bd ready --json`.
    `open_beads`: every non-closed bead (to find parents with open children). `busy_texts`: bead texts of
    queued and running workers (their named paths must not overlap). `skip`: beads with a worker job.

    Skips epics, parents with open children, beads flagged for a human, the excluded labels (by default
    `swarm-harness`: guardrail work the swarm may not do) and parents (the design-interview epic), and
    design interviews. Order: priority, bugs first, designer-accepted proposals, then oldest."""
    w = c.get("workers", {})
    bad_labels = set(w.get("refill_exclude_labels", ["needs-human", "swarm-harness"]))
    bad_parents = set(w.get("refill_exclude_parents", ["sw-p2q"]))
    parents = {b.get("parent") for b in open_beads if b.get("parent")}
    busy = set().union(*(bead_paths(t) for t in busy_texts)) if busy_texts else set()

    def ok(b: dict) -> bool:
        labels = set(b.get("labels") or [])
        return (b.get("issue_type") != "epic" and b["id"] not in parents and b["id"] not in skip
                and not labels & bad_labels and b.get("parent") not in bad_parents
                and not b.get("title", "").lower().startswith("design interview")
                and not _overlaps(bead_paths(f"{b.get('title', '')}\n{b.get('description', '')}"), busy))

    def key(b: dict) -> tuple:
        return (b.get("priority", 4), b.get("issue_type") != "bug", "swarm-proposed" not in (b.get("labels") or []),
                b.get("created_at", ""))
    cands = sorted((b for b in ready if ok(b)), key=key)
    return cands[0] if cands else None


def _bd_json(*args: str) -> list[dict]:
    r = subprocess.run(["bd", *args, "--json"], cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                       errors="replace", stdin=subprocess.DEVNULL, timeout=120)
    if r.returncode:
        raise RuntimeError(f"bd {' '.join(args)}: {r.stderr.strip()[-200:]}")
    return json.loads(r.stdout or "[]")


def _bd(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["bd", *args], cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                          errors="replace", stdin=subprocess.DEVNULL, timeout=120)
