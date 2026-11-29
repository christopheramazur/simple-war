"""clear_generated_uids: untracked Godot .uid files in main must not block a branch's fast-forward."""
import subprocess

from hx import swarm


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
    assert swarm.clear_generated_uids("feat", root=r) == ["a.gd.uid"]
    _g(r, "merge", "--ff-only", "feat")
    assert (r / "a.gd.uid").read_text() == "uid://branch\n"
    assert (r / "keep.gd.uid").exists() and (r / "notes.txt").exists()


def test_nothing_to_clear(tmp_path):
    r = tmp_path
    _g(r, "init", "-q", "-b", "main")
    _g(r, "config", "user.email", "t@t"); _g(r, "config", "user.name", "t")
    (r / "a.gd").write_text("x\n"); _g(r, "add", "."); _g(r, "commit", "-qm", "a")
    _g(r, "branch", "feat")
    assert swarm.clear_generated_uids("feat", root=r) == []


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
    assert swarm.merge_main(wt, "autopilot/x").returncode == 0
    assert (wt / "skills" / "d.md").read_text() == "vendored\n" and (wt / "mine.txt").exists()


def test_merge_main_clears_untracked_files_main_adds(tmp_path):
    r, wt = tmp_path / "main", tmp_path / "wt"
    r.mkdir(); _repo(r)
    _g(r, "worktree", "add", "-q", "-b", "autopilot/y", str(wt))
    (wt / "b.gd.uid").write_text("uid://generated\n"); (wt / "scratch.txt").write_text("keep\n")
    (r / "b.gd.uid").write_text("uid://main\n"); _g(r, "add", "b.gd.uid"); _g(r, "commit", "-qm", "uid")
    assert swarm.merge_main(wt, "autopilot/y").returncode == 0
    assert (wt / "b.gd.uid").read_text() == "uid://main\n" and (wt / "scratch.txt").exists()


def test_merge_main_leaves_a_real_conflict_aborted(tmp_path):
    r, wt = tmp_path / "main", tmp_path / "wt"
    r.mkdir(); _repo(r)
    _g(r, "worktree", "add", "-q", "-b", "autopilot/z", str(wt))
    (wt / "a.gd").write_text("branch\n"); _g(wt, "commit", "-qam", "b")
    (r / "a.gd").write_text("main\n"); _g(r, "commit", "-qam", "m")
    assert swarm.merge_main(wt, "autopilot/z").returncode
    assert not _g(wt, "status", "--porcelain").strip()  # aborted cleanly
