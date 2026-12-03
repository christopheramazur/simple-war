"""hx art concept: wireframe folders, prompts, settings and commands (no GPU), plus the engine when numpy and Pillow are installed."""

import json
import sys
from pathlib import Path

import pytest

from hx import concept, localmodel, worker
from hx.cli import build_parser
from hx.commands import art

CFG = {"concept": {"wireframe": "hovertank", "anim": "idle", "choices": 2, "style": "pixel art", "size": 256},
       "concept_preset": {"quick": {"choices": 1, "facings": "e"}}}


def touch(body, *names):
    for n in names:
        f = body / f"{n}.png"
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(b"x")


@pytest.fixture
def wires(tmp_path):
    body = tmp_path / "wires" / "hovertank"
    touch(body, *(f"idle/stand_{f}" for f in concept.FACINGS), "move/ground_east", "move/hover_takeoff_east", "move/hover_east")
    (body / "wireframe.toml").write_text('subject = "a hover tank"\n[anim.move]\norder = ["ground", "hover_takeoff", "hover"]\n[notes.move]\nhover = "Floating"\n')
    return tmp_path / "wires"


def plan(wires, **opts):
    return concept.plan(CFG, wires, wires.parent / "out", name="t", wireframe=None, opts=opts)


@pytest.mark.parametrize("stem,want", [("hover_takeoff_east", ("hover_takeoff", "east")), ("east", ("", "east")), ("flat", ("flat", "")),
                                       ("1_contact_northwest", ("1_contact", "northwest")), ("stand_up", ("stand_up", ""))])
def test_split_stem(stem, want):
    assert concept.split_stem(stem) == want


def test_every_picture_becomes_a_job_in_toml_order(wires):
    p = plan(wires, anim="move")
    assert [j["key"] for j in p["jobs"]] == ["move__ground__east", "move__hover_takeoff__east", "move__hover__east"]
    assert p["images"] == 6
    assert "Floating." in p["jobs"][2]["prompt_key"] and "hover takeoff" in p["jobs"][1]["prompt_key"]


def test_all_facings_and_the_key_picture(wires):
    p = plan(wires)
    assert [j["facing"] for j in p["jobs"]] == concept.FACINGS and p["key"] == "idle__stand__southeast"
    assert "facing left" in next(j for j in p["jobs"] if j["facing"] == "west")["prompt_turn"]


def test_append_override_and_style(wires):
    assert plan(wires)["prompt"] == "a hover tank. pixel art."
    assert plan(wires, append="rusty")["prompt"] == "a hover tank. pixel art. rusty."
    over = plan(wires, override="a red crab")
    assert over["prompt"] == "a red crab." and "green background" in over["jobs"][0]["prompt_key"]
    assert plan(wires, style="ink")["prompt"] == "a hover tank. ink."


def test_mirror_halves_the_side_views(wires):
    p = plan(wires, mirror=True)
    assert p["images"] == 10
    assert {j["facing"]: j["mirror_of"] for j in p["jobs"]}["northwest"] == "idle__stand__northeast"


def test_mirror_draws_a_left_view_that_has_no_twin(wires):
    assert all(not j["mirror_of"] for j in plan(wires, mirror=True, facings="w,n")["jobs"])


def test_flags_beat_presets_beat_defaults(wires):
    p = plan(wires, preset="quick")
    assert p["choices"] == 1 and [j["facing"] for j in p["jobs"]] == ["east"]
    assert plan(wires, preset="quick", choices=3)["choices"] == 3


@pytest.mark.parametrize("opts", [{"anim": "swim"}, {"facings": "up"}, {"choices": 0}, {"size": 100}, {"preset": "nope"}, {"frames": "zzz"}])
def test_bad_settings(wires, opts):
    with pytest.raises(concept.ConceptError):
        plan(wires, **opts)


def test_check_finds_a_missing_facing(wires):
    touch(wires / "hovertank", "move/ground_west")
    assert any("move/hover: missing west" in m for m in concept.check(wires / "hovertank"))


def test_new_body_empty_copied_and_taken(wires):
    assert (concept.new_body(wires, "crab", None) / "attack").is_dir()
    assert (concept.new_body(wires, "boat", "hovertank") / "move" / "hover_east.png").exists()
    with pytest.raises(concept.ConceptError):
        concept.new_body(wires, "crab", None)


def test_seed_wireframes_are_complete():
    assert {"human", "quadruped_beast", "biped_beast", "insect_beast", "bird", "tank"} <= set(concept.bodies(art.WIRES))
    for b in concept.bodies(art.WIRES):
        assert concept.check(art.WIRES / b) == []
        assert concept.anims(art.WIRES / b)[:3] == ["idle", "move", "attack"]


def test_config_defaults_are_valid(tmp_path):
    for preset in [None, *art.config()["concept_preset"]]:
        assert concept.plan(art.config(), art.WIRES, tmp_path, name="x", wireframe=None, opts={"preset": preset} if preset else {})["images"] > 0


def test_link_and_bar(tmp_path):
    assert concept.link(tmp_path, False).startswith("file:///") and "\x1b]8;;file:///" in concept.link(tmp_path, True)
    assert art.bar("PROGRESS 8 32 600 design 1: idle") == "[######..................] 8/32 design 1: idle, about 10 min left"


# ---------------- command ----------------

@pytest.fixture
def setup(tmp_path, wires, monkeypatch):
    log = []
    monkeypatch.setattr(art, "config", lambda: {"root": str(tmp_path / "root"), "python": "py", **CFG})
    monkeypatch.setattr(art, "WIRES", wires)
    monkeypatch.setattr(worker, "delegate_lock", lambda: tmp_path / "lock")
    monkeypatch.setattr(art, "bonsai_busy", lambda: False)
    monkeypatch.setattr(art, "free_mib", lambda: 12000)
    monkeypatch.setattr(localmodel, "alive", lambda *a, **k: True)
    monkeypatch.setattr(localmodel, "stop", lambda *a: log.append("stop"))
    monkeypatch.setattr(localmodel, "start", lambda *a: (log.append("start"), (True, ""))[1])

    def fake(cmd):
        log.append(cmd)
        return 0, ['SUMMARY {"images": 16, "failed": 0, "designs": [{"design": 1}]}']
    monkeypatch.setattr(art, "engine", fake)
    return tmp_path / "root" / "concepts", log


def verb(*argv):
    return art.run(build_parser().parse_args(["art", *argv]))


def test_prints_settings_and_link_before_drawing(setup, capsys):
    root, log = setup
    r = verb("concept", "a", "--append", "rusty")
    err = capsys.readouterr().err
    assert r.exit_code == 0 and r.tables["designs"] == [{"design": 1}]
    assert "a hover tank. pixel art. rusty." in err and "file:///" in err and "append" in err
    assert (root / "a" / "concept.json").exists() and log[0] == "stop" and log[2] == "start"


def test_dry_run_draws_and_saves_nothing(setup, capsys):
    root, log = setup
    assert verb("concept", "a", "--dry-run").exit_code == 0
    assert log == [] and not root.exists() and "SETTINGS" in capsys.readouterr().err


def test_same_name_needs_resume_and_resume_keeps_settings(setup):
    root, log = setup
    verb("concept", "a", "--seed", "7")
    assert verb("concept", "a").exit_code == 2
    assert verb("concept", "a", "--resume", "--seed", "8").exit_code == 2
    assert verb("concept", "a", "--resume").exit_code == 0
    assert json.loads((root / "a" / "concept.json").read_text())["seed"] == 7


def test_like_uses_the_key_picture_of_a_design(setup):
    root, _ = setup
    verb("concept", "a")
    raw = root / "a" / "images" / "idle__stand__southeast__d2_raw.png"
    raw.write_bytes(b"x")
    assert verb("concept", "b", "--like", "a:2", "--anim", "move").exit_code == 0
    assert json.loads((root / "b" / "concept.json").read_text())["like_file"] == str(raw)
    assert verb("concept", "c", "--like", "a:1").exit_code == 2


def test_append_and_override_cannot_be_combined():
    with pytest.raises(SystemExit):
        build_parser().parse_args(["art", "concept", "--append", "a", "--override", "b"])


def test_wireframe_commands(setup):
    assert verb("wireframe", "list").tables["wireframes"][0] == {"body": "hovertank", "anims": "idle 1f, move 3f", "pictures": 11}
    assert verb("wireframe", "check").exit_code == 0
    assert verb("wireframe", "new", "crab", "--like", "hovertank").exit_code == 0
    assert verb("wireframe", "new").exit_code == 2


def test_status_working_stalled_stopped(setup, monkeypatch):
    import time
    root, _ = setup
    monkeypatch.setattr(localmodel, "vram_used_mib", lambda: 1)
    assert verb("status").data["concept"] == "no unfinished run"
    verb("concept", "a")

    def write(age):
        (root / "a" / "progress.json").write_text(json.dumps({"done": 1, "total": 4, "label": "x", "updated": time.time() - age, "limit": 600}))
    write(5)
    assert "stopped" in verb("status").checks[0].detail
    (root.parent.parent / "lock").write_text("hx art")
    assert verb("status").exit_code == 0
    write(5000)
    assert "stalled" in verb("status").checks[0].detail


def test_pick_checks_its_input(setup):
    _, log = setup
    assert verb("pick", "nobody", "1").exit_code == 2
    verb("concept", "a")
    assert verb("pick", "a", "2", "idle__stand__east=1").exit_code == 0 and log[-1][-3:] == [str(setup[0] / "a"), "2", "idle__stand__east=1"]
    assert verb("pick", "a", "2", "bad").exit_code == 2


# ---------------- engine ----------------

@pytest.fixture
def engine(monkeypatch):
    pytest.importorskip("numpy")
    pytest.importorskip("PIL")
    monkeypatch.syspath_prepend(str(Path(art.ENGINE).parent))
    monkeypatch.setattr(sys, "dont_write_bytecode", True)
    import concept as engine
    return engine


def real_plan(tmp_path, **opts):
    p = concept.plan(art.config(), art.WIRES, tmp_path, name="t", wireframe="tank", opts={"choices": 2, "check": False, "retries": 1 if opts.get("facings") == "e,w" else 0, **opts})
    concept.save(p)
    return p, Path(p["folder"])


def fake_drawing(engine, monkeypatch, fail=()):
    import numpy as np
    from PIL import Image
    calls = []
    monkeypatch.setattr(engine.walk, "start_comfy", lambda: "proc")
    monkeypatch.setattr(engine.walk, "kill", lambda p: None)
    monkeypatch.setattr(engine.walk, "graph", lambda name, seed, prompt, refs, **k: {"refs": refs, "prompt": prompt})

    def job(g, dest, seed, limit=0):
        calls.append((dest.stem, len(g["refs"])))
        if dest.stem in fail:
            return None
        a = np.zeros((256, 256, 4), np.uint8)
        a[80:200, 60:140] = (200, 120, 40, 255)
        Image.fromarray(a).save(dest)
        Image.fromarray(a).resize((1024, 1024)).save(dest.with_name(dest.stem + "_raw.png"))
        return dest
    monkeypatch.setattr(engine.walk, "run_job", job)
    return calls


def test_engine_key_first_then_references_then_outputs(engine, tmp_path, monkeypatch):
    p, folder = real_plan(tmp_path, mirror=True)
    calls = fake_drawing(engine, monkeypatch)
    assert engine.act_run(folder) == 0
    assert calls[0] == ("idle__stand__southeast__d1", 1) and all(n == 2 for _, n in calls[1:5]) and len(calls) == 10
    for f in ("choices.png", "results.json", "design_1/sheet.png", "design_2/sheet.json", "design_1/turntable.gif", "design_1/idle__stand__west.png"):
        assert (folder / f).exists(), f
    from PIL import Image
    assert Image.open(folder / "images" / "idle__stand__west__d1.png").getbbox()[0] == 256 - 140  # flipped
    calls.clear()
    engine.act_run(folder)  # resume: nothing left to draw
    assert calls == []
    engine.act_pick(folder, 2, {"idle__stand__east": 1})
    assert (folder / "final" / "sheet.png").exists()


def test_engine_skips_a_design_whose_key_failed_and_resumes(engine, tmp_path, monkeypatch):
    p, folder = real_plan(tmp_path)
    calls = fake_drawing(engine, monkeypatch, fail=("idle__stand__southeast__d1",))
    assert engine.act_run(folder) == 1
    assert len(calls) == 2 + 8  # the failed picture is tried twice, then its design is skipped
    calls = fake_drawing(engine, monkeypatch)
    assert engine.act_run(folder) == 0 and len(calls) == 8


def test_engine_restarts_comfy_once_and_gives_up_after_two_bad_pictures(engine, tmp_path, monkeypatch):
    p, folder = real_plan(tmp_path, facings="se,e,n")
    calls = fake_drawing(engine, monkeypatch, fail=("idle__stand__east__d1", "idle__stand__north__d1"))
    starts = []
    monkeypatch.setattr(engine.walk, "start_comfy", lambda: starts.append(1) or "proc")
    with pytest.raises(engine.Stuck):
        engine.act_run(folder)
    assert len(calls) == 5 and len(starts) == 4


def test_engine_survives_a_page_open_in_a_viewer(engine, tmp_path, monkeypatch, capsys):
    from PIL import Image

    def locked(*a):
        raise OSError(22, "Invalid argument")
    monkeypatch.setattr(engine.os, "replace", locked)
    engine.save_image(Image.new("RGB", (4, 4)), tmp_path / "choices.png")
    assert "could not update" in capsys.readouterr().out and list(tmp_path.iterdir()) == []


def test_engine_redraws_a_picture_turned_the_wrong_way(engine, tmp_path, monkeypatch):
    import numpy as np
    from PIL import Image
    p, folder = real_plan(tmp_path, facings="e,w", choices=1)
    calls = fake_drawing(engine, monkeypatch)
    wires = {j["facing"]: j["wire"] for j in p["jobs"]}

    def job(g, dest, seed, limit=0):
        calls.append(dest.stem)
        sk = engine.silhouette(Image.open(wires["east" if "west" in dest.stem and seed < 50000 else ("west" if "west" in dest.stem else "east")]), 256)
        a = np.zeros((256, 256, 4), np.uint8)
        a[sk] = (200, 120, 40, 255)
        Image.fromarray(a).save(dest)
        Image.fromarray(a).resize((1024, 1024)).save(dest.with_name(dest.stem + "_raw.png"))
        return dest
    monkeypatch.setattr(engine.walk, "run_job", job)
    assert engine.act_run(folder) == 0
    assert calls == ["idle__stand__east__d1", "idle__stand__west__d1", "~idle__stand__west__d1"]
    assert all(r["flags"] == [] for r in json.loads((folder / "results.json").read_text()).values())
    assert not list((folder / "images").glob("~*"))


def test_engine_measure_flags(engine):
    import numpy as np
    from PIL import Image
    wire = Image.new("RGB", (64, 64), (52, 222, 64))
    wire.paste((90, 90, 90), (20, 20, 40, 50))
    a = np.zeros((64, 64, 4), np.uint8)
    assert "empty" in engine.measure(a, wire)["flags"]
    a[20:50, 20:40] = 255
    assert engine.measure(a, wire)["flags"] == []
    a[:, :3] = 255
    assert {"cut off", "loose bits"} <= set(engine.measure(a, wire)["flags"])
    b = np.zeros((64, 64, 4), np.uint8)
    b[45:60, 45:60] = 255
    assert "off pose" in engine.measure(b, wire)["flags"]


def test_wireframes_redraw_to_the_committed_files(engine, tmp_path):
    import wireframes
    for b, (_, anims) in wireframes.BODIES.items():
        assert wireframes.fit(*wireframes.BODIES[b])[0] > 0
        assert set(anims) == {"idle", "move", "attack"}
    assert wireframes.draw("tank", tmp_path) == 40
    east = wireframes.view((0, 0, 1), 90)
    assert east[0] > .99 and wireframes.view((1, 0, 0), 0)[0] > .99  # faces right; its left is the viewer's right
