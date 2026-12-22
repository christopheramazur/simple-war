import pytest

from hx import recipes as rc

RECIPE = {
    "args": ["name", "brief"], "defaults": {"choices": "4"},
    "steps": [
        {"id": "concept", "run": ["art", "concept", "{name}", "--append", "{brief}"]},
        {"id": "choose", "kind": "vision-pick", "image": "{img}", "count": "{choices}", "brief": "{brief}", "out": "design"},
        {"id": "pick", "run": ["art", "pick", "{name}", "{design}"]},
    ],
}


@pytest.fixture
def env(tmp_path, monkeypatch):
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    img = tmp_path / "choices.png"
    img.write_bytes(b"png")
    return img


def test_fill_and_arguments(env):
    assert rc.fill(["a", "{x}-{y}"], {"x": 1, "y": "b"}) == ["a", "1-b"]
    with pytest.raises(rc.RecipeError, match="--set z="):
        rc.fill("{z}", {})
    with pytest.raises(rc.RecipeError, match="2 argument"):
        rc.new_run("sprite", RECIPE, ["only-one"], {})
    run = rc.new_run("sprite", RECIPE, ["tank", "rusty"], {"choices": "3", "img": str(env)})
    assert run["vars"]["choices"] == "3" and run["vars"]["name"] == "tank"
    assert rc.plan(run, RECIPE)[2]["does"] == "hx art pick tank <from choose>"


def test_execute_runs_steps_and_resumes_after_a_failure(env):
    run = rc.new_run("sprite", RECIPE, ["tank", "rusty"], {"img": str(env)})
    ran = []
    codes = iter([0, 1, 0])  # concept ok; the first pick fails; the resumed pick works

    def hx(argv, log):
        ran.append(argv)
        return next(codes)

    ok, msg = rc.execute(run, RECIPE, log=lambda m: None, hx_runner=hx,
                         pick_call=lambda prompt, img: '{"design": 2, "reason": "clean silhouette"}')
    assert not ok and "hx do --resume" in msg and run["done"] == ["concept", "choose"]
    assert run["vars"]["design"] == 2 and run["vars"]["pick_reason"] == "clean silhouette"
    saved = rc.load_run(run["id"])
    ok, msg = rc.execute(saved, RECIPE, log=lambda m: None, hx_runner=hx, pick_call=None)
    assert ok and ran == [["art", "concept", "tank", "--append", "rusty"], ["art", "pick", "tank", "2"],
                          ["art", "pick", "tank", "2"]]


def test_vision_pick_rejects_out_of_range(env):
    step = RECIPE["steps"][1]
    with pytest.raises(rc.RecipeError, match="out of range"):
        rc.vision_pick(step, {"img": str(env), "choices": "4", "brief": "b"}, lambda m: None,
                       call=lambda p, i: '{"design": 9}')
    with pytest.raises(rc.RecipeError, match="no design"):
        rc.vision_pick(step, {"img": str(env), "choices": "4", "brief": "b"}, lambda m: None, call=lambda p, i: "hmm")


def test_repo_recipes_parse():
    recipes = rc.load()
    assert {"sprite", "sprite-update", "wireframe-body"} <= set(recipes)
    for r in recipes.values():
        assert all("id" in s and ("run" in s or "kind" in s) for s in r["steps"])
