"""hx art port: a finished skin into a game package (sheets plus manifest assets, sw-l1su.51)."""

import json

import pytest

from hx.cli import build_parser
from hx.commands import art

BLOCK = {"anims": {"idle": "sprite_beast_idle", "move": "sprite_beast_move"}, "w": 120, "h": 72, "fps": 8, "ax": 60, "ay": 68}


@pytest.fixture
def setup(tmp_path, monkeypatch):
    (tmp_path / "skins" / "quad-a" / "sprites" / "quad").mkdir(parents=True)
    pkg = tmp_path / "repo" / "data" / "packages" / "zoo"
    pkg.mkdir(parents=True)
    (pkg / "manifest.json").write_text(json.dumps({"id": "zoo", "data": [], "assets": {"old": "art/old.png"}}), encoding="utf-8")
    monkeypatch.setattr(art, "config", lambda: {"root": str(tmp_path), "python": "py"})
    monkeypatch.setattr(art, "repo_root", lambda: tmp_path / "repo")
    calls = []

    def fake(cmd):
        calls.append(cmd)
        return 0, ["progress", json.dumps(BLOCK)]
    monkeypatch.setattr(art, "engine", fake)
    return pkg, calls


def verb(*argv):
    return art.run(build_parser().parse_args(["art", "port", *argv]))


def test_port_adds_the_sheets_to_the_manifest_and_returns_the_block(setup):
    pkg, calls = setup
    r = verb("quad-a", "beast", "--package", "zoo")
    assert r.exit_code == 0
    assert r.data["sprite"] == BLOCK
    assert calls[0][3].endswith("zoo") and calls[0][4] == "beast"
    man = json.loads((pkg / "manifest.json").read_text(encoding="utf-8"))
    assert list(man["assets"]) == ["old", "sprite_beast_idle", "sprite_beast_move"], "appended, order kept"
    assert man["assets"]["sprite_beast_move"] == "art/sprites/beast_move.png"
    assert b"\r\n" not in (pkg / "manifest.json").read_bytes()


@pytest.mark.parametrize("argv", [("nope", "beast", "--package", "zoo"), ("quad-a", "Bad-Name", "--package", "zoo"),
                                  ("quad-a", "beast", "--package", "none"), ("quad-a", "beast", "--package", "zoo", "--scale", "2")])
def test_refusals(setup, argv):
    pkg, calls = setup
    assert verb(*argv).exit_code == 2 and not calls
