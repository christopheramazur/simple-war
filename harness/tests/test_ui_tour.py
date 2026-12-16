"""hx ui tour (sw-nlv4.13) with the Godot run mocked: the fake writes the lint.json ui_tour.gd would."""

import json
from pathlib import Path

import pytest

from hx import paths
from hx.cli import VERBS, build_parser
from hx.commands import godot as godot_cmd
from hx.commands import ui


def lint(**shots) -> dict:
    """lint.json shape: shots={'01_menu.png': {'outside': ['a', 'b']}} -> counts and items per kind."""
    return {"window": "(1280, 720)", "scale": 1.0, "missed": [],
            "shots": {name: {k: {"count": len(items.get(k, [])), "items": items.get(k, [])} for k in ui.KINDS}
                      for name, items in shots.items()}}


CLEAN = lint(**{"01_main_menu.png": {}, "02_options.png": {}})
CUT = lint(**{"01_main_menu.png": {}, "02_options.png": {"cut_text": ["Label 'Window mode' needs 90 px, has 60"]}})


def fake_godot(monkeypatch, per_variant: dict[str, dict | None], code: int = 0) -> list[list[str]]:
    """Each run writes per_variant[<variant folder name>] as lint.json (None: writes nothing).
    The root is the fake repo (HX_REPO_ROOT), so default output lands in the test's tmp dir."""
    calls: list[list[str]] = []
    monkeypatch.setattr(godot_cmd, "_console", lambda: (paths.repo_root(), Path("godot.exe")))
    monkeypatch.setattr(godot_cmd, "import_if_stale", lambda exe, root, timeout: None)

    def fake_run(exe, root, args, timeout, headless=True):
        assert headless is False  # the tour draws PNGs: it needs a real renderer
        calls.append(list(args))
        out = Path(args[args.index("--out") + 1])
        data = per_variant.get(out.name)
        if data is not None:
            (out / "lint.json").write_text(json.dumps(data), encoding="utf-8")
        return code, ["Godot Engine v4.7.2", "ui_tour: 2 shots"]
    monkeypatch.setattr(godot_cmd, "_run", fake_run)
    return calls


def run_verb(argv: list[str]):
    args = build_parser().parse_args(["ui", "tour", *argv])
    return args._mod.run(args)


# --- parsing ---------------------------------------------------------------

def test_registered():
    assert "ui" in VERBS


@pytest.mark.parametrize("name, size, scale", [
    ("720", "1280x720", 1.0), ("720@1.5", "1280x720", 1.5), ("800", "1280x800", 1.0),
    ("1080", "1920x1080", 1.0), ("1080@2", "1920x1080", 2.0), ("uw", "2560x1080", 1.0),
    ("1366x768@1.25", "1366x768", 1.25),
])
def test_parse_variant(name, size, scale):
    assert ui.parse_variant(name) == {"name": name, "size": size, "scale": scale}


@pytest.mark.parametrize("bad", ["4k", "720@big", "720@9", "x720"])
def test_parse_variant_rejects(bad):
    with pytest.raises(ValueError):
        ui.parse_variant(bad)


def test_default_variants_are_first_three_of_matrix():
    names = [v["name"] for v in ui.parse_variants(ui.DEFAULT_VARIANTS)]
    assert names == ui.MATRIX.split(",")[:3] == ["720", "720@1.5", "800"]


def test_parse_variants_dedupes_and_rejects_empty():
    assert [v["name"] for v in ui.parse_variants("720, 800,720")] == ["720", "800"]
    with pytest.raises(ValueError):
        ui.parse_variants(" , ")


def test_parse_kinds_and_sections():
    assert ui.parse_kinds("outside,cut_text") == ["outside", "cut_text"]
    assert ui.parse_kinds("none") == []
    with pytest.raises(ValueError):
        ui.parse_kinds("overlap")
    assert ui.parse_sections("menu,options") == ["menu", "options"]
    assert ui.parse_sections(None) == []
    with pytest.raises(ValueError):
        ui.parse_sections("menu,shop")


def test_tour_args():
    v = ui.parse_variant("720@1.5")
    assert ui.tour_args(v, Path("C:/x/720@1.5"), ["menu"]) == [
        "--out", "C:/x/720@1.5", "--size", "1280x720", "--scale", "1.5", "--only", "menu"]
    assert "--only" not in ui.tour_args(v, Path("C:/x"), [])


# --- lint summarising ------------------------------------------------------

def test_stop_name_drops_number_and_extension():
    assert ui.stop_name("05_options.png") == "options"
    assert ui.stop_name("12_battle1_focused.png") == "battle1_focused"
    assert ui.stop_name("odd.png") == "odd"


def test_summarise_and_totals():
    s = ui.summarise(lint(**{"01_a.png": {"outside": ["x", "y"], "small_text": ["z"]}, "02_b.png": {"outside": ["w"]}}))
    assert s["a"]["outside"] == 2 and s["a"]["small_text"] == 1 and s["a"]["cut_text"] == 0
    assert ui.totals(s) == {"outside": 3, "cut_text": 0, "small_text": 1, "small_target": 0}


def test_summarise_uses_count_not_capped_items():
    d = lint(**{"01_a.png": {"outside": ["x"]}})
    d["shots"]["01_a.png"]["outside"]["count"] = 45  # the tour caps items at 30 but counts them all
    assert ui.summarise(d)["a"]["outside"] == 45


def test_regressions_match_by_stop_and_report_new_items():
    before = ui.summarise(lint(**{"01_menu.png": {"outside": ["old"]}, "02_options.png": {}}))
    now = ui.summarise(lint(**{"01_menu.png": {"outside": ["old"]}, "02_tooltip.png": {"small_text": ["t"]},
                               "03_options.png": {"cut_text": ["new cut"]}}))
    rows = ui.regressions(now, before)
    assert {(r["shot"], r["kind"]) for r in rows} == {("options", "cut_text"), ("tooltip", "small_text")}
    assert next(r for r in rows if r["shot"] == "options")["new"] == "new cut"


def test_fixed_findings_are_not_regressions():
    before = ui.summarise(lint(**{"01_menu.png": {"outside": ["a", "b"]}}))
    now = ui.summarise(lint(**{"01_menu.png": {"outside": ["a"]}}))
    assert ui.regressions(now, before) == []


# --- the verb, Godot mocked ------------------------------------------------

def test_clean_run_passes_and_passes_args(fake_repo, monkeypatch):
    calls = fake_godot(monkeypatch, {"720": CLEAN, "720@1.5": CLEAN, "800": CLEAN})
    r = run_verb(["--only", "menu,options"])
    assert r.exit_code == 0
    assert len(calls) == 3
    first = calls[0]
    assert first[:2] == ["-s", ui.TOUR] and first[2] == "--"
    assert first[first.index("--size") + 1] == "1280x720" and first[first.index("--only") + 1] == "menu,options"
    assert Path(first[first.index("--out") + 1]) == fake_repo / ui.DEFAULT_OUT / "720"
    assert [t["variant"] for t in r.tables["totals"]] == ["720", "720@1.5", "800"]
    assert r.tables["shots with findings (-v: all)"] == []


def test_cut_text_at_720_fails_the_gate(fake_repo, monkeypatch):
    fake_godot(monkeypatch, {"720": CUT})
    r = run_verb(["--variants", "720"])
    assert r.exit_code == 1
    gate = next(c for c in r.checks if c.name == "gate 720")
    assert gate.status == "fail" and "1 outside/cut_text finding(s) in 1 shot(s)" == gate.detail
    assert r.tables["gate findings"][0]["shot"] == "options"
    assert r.tables["shots with findings (-v: all)"] == [
        {"variant": "720", "shot": "options", "outside": 0, "cut_text": 1, "small_text": 0, "small_target": 0}]


def test_findings_outside_the_gate_do_not_fail(fake_repo, monkeypatch):
    fake_godot(monkeypatch, {"720@1.5": CUT, "720": CLEAN})
    assert run_verb(["--variants", "720,720@1.5"]).exit_code == 0


def test_fail_on_none_and_other_kinds(fake_repo, monkeypatch):
    fake_godot(monkeypatch, {"720": CUT})
    assert run_verb(["--variants", "720", "--fail-on", "none"]).exit_code == 0
    assert run_verb(["--variants", "720", "--fail-on", "small_text"]).exit_code == 0


def test_baseline_counts_only_regressions(fake_repo, monkeypatch, tmp_path):
    base = tmp_path / "before"
    (base / "720").mkdir(parents=True)
    (base / "720" / "lint.json").write_text(json.dumps(CUT), encoding="utf-8")
    fake_godot(monkeypatch, {"720": CUT})
    r = run_verb(["--variants", "720", "--baseline", str(base)])
    assert r.exit_code == 0  # the same cut as before is not a regression
    assert "regressions" not in r.tables and not any(k.startswith("shots") for k in r.tables)

    worse = lint(**{"01_main_menu.png": {"outside": ["Button 'Quit' at [0,700 80x40]"]},
                    "02_options.png": {"cut_text": ["Label 'Window mode' needs 90 px, has 60"]}})
    fake_godot(monkeypatch, {"720": worse})
    r = run_verb(["--variants", "720", "--baseline", str(base)])
    assert r.exit_code == 1
    assert r.tables["regressions"] == [{"variant": "720", "shot": "main_menu", "kind": "outside", "before": 0,
                                        "after": 1, "new": "Button 'Quit' at [0,700 80x40]"}]


def test_baseline_single_audit_folder(fake_repo, monkeypatch, tmp_path):
    """An audit folder (shots/1280x720) holds lint.json directly; usable when one variant runs."""
    (tmp_path / "lint.json").write_text(json.dumps(CUT), encoding="utf-8")
    fake_godot(monkeypatch, {"720": CUT})
    r = run_verb(["--variants", "720", "--baseline", str(tmp_path)])
    assert r.exit_code == 0 and not any(c.name.startswith("baseline") for c in r.checks)


def test_missing_lint_fails_and_stale_lint_is_cleared(fake_repo, monkeypatch):
    vdir = fake_repo / ui.DEFAULT_OUT / "720"
    vdir.mkdir(parents=True)
    (vdir / "lint.json").write_text(json.dumps(CLEAN), encoding="utf-8")  # from an earlier run
    (vdir / "01_main_menu.png").write_bytes(b"")
    fake_godot(monkeypatch, {"720": None}, code=1)
    r = run_verb(["--variants", "720"])
    assert r.exit_code == 1
    assert next(c for c in r.checks if c.name == "tour 720").detail.startswith("no lint.json (exit 1)")
    assert not (vdir / "01_main_menu.png").exists()


def test_missed_stops_warn(fake_repo, monkeypatch):
    d = dict(CLEAN, missed=["button 'Arena' on MainMenu"])
    fake_godot(monkeypatch, {"720": d})
    r = run_verb(["--variants", "720"])
    assert r.exit_code == 0
    assert any(c.name == "missed 720" and c.status == "warn" for c in r.checks)


@pytest.mark.parametrize("argv", [["--variants", "4k"], ["--only", "shop"], ["--fail-on", "overlap"],
                                  ["--baseline", "no/such/dir"]])
def test_usage_errors_exit_2(fake_repo, monkeypatch, argv):
    calls = fake_godot(monkeypatch, {})
    r = run_verb(argv)
    assert r.exit_code == 2 and calls == []
