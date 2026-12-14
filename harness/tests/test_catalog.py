import json

import pytest

from hx import catalog as ct
from hx import context as cx


@pytest.fixture
def repo(tmp_path, monkeypatch):
    units, skills = tmp_path / "units", tmp_path / "skills"
    units.mkdir()
    (units / "rules.md").write_text('+++\nid = "rules"\norder = 1\n+++\n## Rules\n- be kind\n', encoding="utf-8")
    (skills / "forma").mkdir(parents=True)
    (skills / "forma" / "SKILL.md").write_text('---\nname: forma\ndescription: "Model props, with forma."\n---\n# x\n')
    monkeypatch.setattr(cx, "UNITS", units)
    monkeypatch.setattr(ct, "SKILLS", skills)
    monkeypatch.setattr(ct, "GD_SKILLS", tmp_path / "none")
    monkeypatch.setattr(ct, "PROVIDER_FILES", [])
    monkeypatch.setattr(ct, "CATALOG", tmp_path / "catalog.json")
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    return units, skills


def test_front_matter():
    assert ct.front_matter('---\nname: a\ndescription: "b: c"\n---\nbody') == {"name": "a", "description": "b: c"}
    assert ct.front_matter("no front matter") == {}


def test_skills_become_index_units_and_go_away_with_the_skill(repo):
    units, skills = repo
    changed = ct.sync_skill_units()
    unit = units / "skill-forma.md"
    assert changed == [unit] and "Model props, with forma." in unit.read_text()
    assert ct.sync_skill_units() == []  # idempotent
    u = {x.id: x for x in cx.load_units()}["skill-forma"]
    assert not u.fixed and u.experiment == "ctx.skill-forma"
    (skills / "forma" / "SKILL.md").unlink()
    assert ct.sync_skill_units() == [unit] and not unit.exists()


def test_catalog_meta_drafts_and_accept(repo):
    ct.sync_skill_units()
    cat = ct.build()
    assert {e["id"]: e["kind"] for e in cat["entries"]} == {"rules": "rule", "skill-forma": "skill-index"}
    assert len(ct.needs_draft(cat)) == 2
    reply = '{"summary": "s", "triggers": ["t"], "category": "skill", "depends_on": ["rules", "ghost"], "guardrail": false}'
    d = ct.draft(next(e for e in cat["entries"] if e["id"] == "skill-forma"), ["rules", "skill-forma"], lambda p: reply)
    assert d["depends_on"] == ["rules"]  # unknown ids dropped
    assert [e["id"] for e in ct.needs_draft(ct.build())] == ["rules"]
    assert ct.accept(["skill-forma"]) == ["skill-forma"]
    saved = {e["id"]: e for e in json.loads(ct.CATALOG.read_text())["entries"]}
    assert saved["skill-forma"]["meta"]["summary"] == "s" and saved["skill-forma"]["meta"]["stale"] is False
    # the source changes: the accepted metadata is kept but marked stale, and a new draft is needed
    (repo[0] / "rules.md").write_text('+++\nid = "rules"\norder = 1\n+++\n## Rules\n- be brief\n', encoding="utf-8")
    (repo[1] / "forma" / "SKILL.md").write_text('---\nname: forma\ndescription: "Props."\n---\n')
    ct.sync_skill_units()
    fresh = {e["id"]: e for e in ct.build()["entries"]}
    assert fresh["skill-forma"]["meta"]["stale"] is True
    assert {e["id"] for e in ct.needs_draft(ct.build())} == {"rules", "skill-forma"}


def test_repo_catalog_is_current():
    assert ct.load_catalog().get("entries") == ct.build()["entries"], "catalog.json is stale: run hx context sync"


def test_install_hooks_is_idempotent_and_keeps_existing_content(tmp_path):
    from hx.commands.context import HOOK_LINES, install_hooks
    (tmp_path / "pre-commit").write_text("#!/bin/sh\n# bd block\nexit 0\n")
    assert install_hooks(tmp_path, check=True) == {"pre-commit": "missing", "post-commit": "missing"}
    assert install_hooks(tmp_path) == {"pre-commit": "added", "post-commit": "added"}
    pre = (tmp_path / "pre-commit").read_text().splitlines()
    assert pre == ["#!/bin/sh", "# bd block", HOOK_LINES["pre-commit"], "exit 0"]
    assert install_hooks(tmp_path) == {"pre-commit": "installed", "post-commit": "installed"}
