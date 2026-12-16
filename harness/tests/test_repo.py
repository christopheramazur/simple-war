"""clear_generated_uids: untracked Godot .uid files in main must not block a branch's fast-forward."""
import subprocess

from hx import repo


def _g(root, *a):
    return subprocess.run(["git", *a], cwd=root, capture_output=True, text=True, check=True).stdout


def test_untracked_uid_the_branch_adds_is_cleared_and_ff_succeeds(tmp_path):
    r = tmp_path
    _g(r, "init", "-q", "-b", "main")
    _g(r, "config", "user.email", "t@t"); _g(r, "config", "user.name", "t")
    (r / "a.gd").write_text("x\n"); _g(r, "add", "."); _g(r, "commit", "-qm", "a")
    _g(r, "checkout", "-qb", "feat")
    (r / "a.gd.uid").write_text("uid://branch\n"); _g(r, "add", "."); _g(r, "commit", "-qm", "uid")
    _g(r, "checkout", "-q", "main")
    (r / "a.gd.uid").write_text("uid://imported\n")  # what an import in the main checkout writes
    (r / "keep.gd.uid").write_text("uid://other\n")  # untracked, but the branch doesn't add it
    (r / "notes.txt").write_text("mine\n")
    assert subprocess.run(["git", "merge", "--ff-only", "feat"], cwd=r, capture_output=True).returncode  # blocked
    assert repo.clear_generated_uids("feat", root=r) == ["a.gd.uid"]
    _g(r, "merge", "--ff-only", "feat")
    assert (r / "a.gd.uid").read_text() == "uid://branch\n"
    assert (r / "keep.gd.uid").exists() and (r / "notes.txt").exists()


def test_nothing_to_clear(tmp_path):
    r = tmp_path
    _g(r, "init", "-q", "-b", "main")
    _g(r, "config", "user.email", "t@t"); _g(r, "config", "user.name", "t")
    (r / "a.gd").write_text("x\n"); _g(r, "add", "."); _g(r, "commit", "-qm", "a")
    _g(r, "branch", "feat")
    assert repo.clear_generated_uids("feat", root=r) == []


def _repo(r):
    _g(r, "init", "-q", "-b", "main")
    _g(r, "config", "user.email", "t@t"); _g(r, "config", "user.name", "t")
    (r / "a.gd").write_text("x\n"); _g(r, "add", "."); _g(r, "commit", "-qm", "a")


def test_merge_main_clears_a_gitlink_folder_main_now_tracks(tmp_path):
    """sw-c9l: main turned the GD-Agentic-Skills gitlink into plain files; an old branch's worktree holds a filled
    copy of the folder, which used to block `git merge main` for every resumed autopilot bead."""
    r, wt = tmp_path / "main", tmp_path / "wt"
    r.mkdir(); _repo(r)
    sha = _g(r, "rev-parse", "HEAD").strip()
    _g(r, "update-index", "--add", "--cacheinfo", f"160000,{sha},skills"); _g(r, "commit", "-qm", "gitlink")
    _g(r, "worktree", "add", "-q", "-b", "autopilot/x", str(wt))
    (wt / "skills").mkdir(exist_ok=True); (wt / "skills" / "d.md").write_text("copy\n")  # what fill_gitlinks does
    (wt / "mine.txt").write_text("x\n"); _g(wt, "add", "mine.txt"); _g(wt, "commit", "-qm", "own work")
    _g(r, "rm", "-q", "--cached", "skills"); (r / "skills").mkdir(exist_ok=True)
    (r / "skills" / "d.md").write_text("vendored\n"); _g(r, "add", "skills"); _g(r, "commit", "-qm", "vendor")
    assert repo.merge_main(wt, "autopilot/x").returncode == 0
    assert (wt / "skills" / "d.md").read_text() == "vendored\n" and (wt / "mine.txt").exists()


def test_merge_main_clears_untracked_files_main_adds(tmp_path):
    r, wt = tmp_path / "main", tmp_path / "wt"
    r.mkdir(); _repo(r)
    _g(r, "worktree", "add", "-q", "-b", "autopilot/y", str(wt))
    (wt / "b.gd.uid").write_text("uid://generated\n"); (wt / "scratch.txt").write_text("keep\n")
    (r / "b.gd.uid").write_text("uid://main\n"); _g(r, "add", "b.gd.uid"); _g(r, "commit", "-qm", "uid")
    assert repo.merge_main(wt, "autopilot/y").returncode == 0
    assert (wt / "b.gd.uid").read_text() == "uid://main\n" and (wt / "scratch.txt").exists()


def test_merge_main_leaves_a_real_conflict_aborted(tmp_path):
    r, wt = tmp_path / "main", tmp_path / "wt"
    r.mkdir(); _repo(r)
    _g(r, "worktree", "add", "-q", "-b", "autopilot/z", str(wt))
    (wt / "a.gd").write_text("branch\n"); _g(wt, "commit", "-qam", "b")
    (r / "a.gd").write_text("main\n"); _g(r, "commit", "-qam", "m")
    assert repo.merge_main(wt, "autopilot/z").returncode
    assert not _g(wt, "status", "--porcelain").strip()  # aborted cleanly


# pick_ready and bead_paths, kept from the retired swarm tests (sw-vh75.8)
C = {"workers": {"max_parallel": 1, "max_open": 4, "auto_refill": True, "refill_idle_min": 10, "review_timeout_min": 90,
                 "refill_exclude_labels": ["needs-human", "swarm-harness"], "refill_exclude_parents": ["sw-p2q"]},
     "orchestrator": {"heartbeat_s": 3600}, "run": {"end_at": "2099-01-01T00:00:00+00:00"}}


def bead(id, priority=2, type="task", labels=None, parent=None, title="t", description="", created="2026-11-01"):
    return {"id": id, "priority": priority, "issue_type": type, "labels": labels, "parent": parent, "title": title,
            "description": description, "created_at": created}


def test_bead_paths():
    text = "Fix `src/sim/battle/combat_system.gd` and tests/sim/test_x.gd; see harness/src/hx/repo.py. Not foo/bar."
    assert repo.bead_paths(text) == {"src/sim/battle/combat_system.gd", "tests/sim/test_x.gd", "harness/src/hx/repo.py"}


def test_pick_ready_filters():
    ready = [bead("sw-epic", 0, type="epic"), bead("sw-par", 0), bead("sw-h", 0, labels=["needs-human"]),
             bead("sw-g", 0, labels=["swarm-harness"]), bead("sw-p2q.2", 0, parent="sw-p2q"),
             bead("sw-di", 0, title="Design interview: timeline"), bead("sw-job", 0),
             bead("sw-overlap", 0, description="edit src/presentation/war_room/squad_card.gd"),
             bead("sw-ok", 3)]
    open_beads = ready + [bead("sw-par.1", parent="sw-par")]
    busy = ["worker on src/presentation/war_room"]
    assert repo.pick_ready(ready, open_beads, busy, C, skip={"sw-job"})["id"] == "sw-ok"


def test_pick_ready_order():
    ready = [bead("sw-old", 1, created="2026-11-01"), bead("sw-prop", 1, labels=["swarm-proposed"], created="2026-11-05"),
             bead("sw-bug", 1, type="bug", created="2026-11-09"), bead("sw-p0", 0, created="2026-11-10")]
    order = []
    while ready:
        b = repo.pick_ready(ready, ready, [], C)
        order.append(b["id"])
        ready = [x for x in ready if x is not b]
    assert order == ["sw-p0", "sw-bug", "sw-prop", "sw-old"]
