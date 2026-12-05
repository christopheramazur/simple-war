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


def test_port_layers_adds_every_layer_sheet(setup, monkeypatch):
    pkg, calls = setup
    block = {**BLOCK, "layers": [{"slot": "weapon", "anims": {"idle": "sprite_beast_weapon_idle"}}]}
    monkeypatch.setattr(art, "engine", lambda cmd: (calls.append(cmd), (0, [json.dumps(block)]))[1])
    r = verb("quad-a", "beast", "--package", "zoo", "--layers")
    assert r.exit_code == 0 and calls[0][-1] == "--layers"
    man = json.loads((pkg / "manifest.json").read_text(encoding="utf-8"))
    assert man["assets"]["sprite_beast_weapon_idle"] == "art/sprites/beast_weapon_idle.png"


FRAMES = """
import sys
from pathlib import Path
from PIL import Image
folder, box = Path(sys.argv[1]), tuple(int(x) for x in sys.argv[2].split(","))
folder.mkdir(parents=True)
for d in ["east", "southeast", "south", "southwest", "west", "northwest", "north", "northeast"]:
    for i in range(2):
        im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        im.paste((200, 50, 50, 255), box)
        im.save(folder / f"idle_{i}_{d}.png")
"""


def test_port_engine_crops_layers_to_the_bodys_box(tmp_path):
    """The weapon sticks out past the body: the shared box holds both, and the anchor stays on the body's feet.
    Runs on the art pipeline's Python (it has Pillow; the harness does not)."""
    import subprocess
    from pathlib import Path

    try:
        py = art.config()["python"]
    except Exception:
        py = ""
    if not py or not Path(py).exists():
        pytest.skip("no art pipeline Python configured")
    skin, pkg = tmp_path / "skin", tmp_path / "pkg"
    for sub, box in (("human", "20,10,40,50"), ("human.body", "20,10,40,50"), ("human.gun", "30,20,60,26")):
        subprocess.run([py, "-c", FRAMES, str(skin / "sprites" / sub), box], check=True)
    out = subprocess.run([py, str(art.PORT_ENGINE), str(skin), str(pkg), "man", "--scale", "1", "--layers"],
                         capture_output=True, text=True, check=True).stdout.splitlines()
    block = json.loads(out[-1])
    assert block["layers"] == [{"slot": "weapon", "anims": {"idle": "sprite_man_weapon_idle"}}]
    assert (block["w"], block["h"]) == (60 + 2 - 18, 50 + 2 - 8), "union of body and gun, 2 px pad"
    assert (block["ax"], block["ay"]) == (32 - 18, 50 - 8), "feet: the body's lowest row"
    sizes = subprocess.run([py, "-c", "import sys; from PIL import Image; print([Image.open(f).size for f in sys.argv[1:]])",
                            str(pkg / "art" / "sprites" / "man_idle.png"), str(pkg / "art" / "sprites" / "man_weapon_idle.png")],
                           capture_output=True, text=True, check=True).stdout.strip()
    want = (block["w"] * 2, block["h"] * 8)
    assert sizes == str([want, want])
    assert (pkg / "art" / ".gdignore").exists()
