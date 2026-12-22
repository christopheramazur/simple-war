import pytest

from hx import body_author as ba


def human_as_body() -> str:
    ex = ba.example()
    src = ex[ex.index("def human(anim, i):"):].replace("def human(anim, i):", "def body(anim, i):", 1)
    return src + '\n\nANIMS = {"idle": ["stand"], "move": STEPS}\n'


def test_the_built_in_example_passes_the_guard():
    ba.check_source(human_as_body())


@pytest.mark.parametrize("src, why", [
    ("import os\ndef body(a, i): return []\nANIMS = {}", "Import"),
    ("def body(a, i): return open('x')\nANIMS = {}", "open"),
    ("def body(a, i): return Path('x')\nANIMS = {}", "Path"),
    ("def body(a, i): return a.__class__\nANIMS = {}", "__class__"),
    ("def body(a, i): return [].__len__()\nANIMS = {}", "__len__"),
    ("def body(a, i): return (lambda: 1)()\nANIMS = {}", "Lambda"),
    ("def body(a, i): return []", "ANIMS"),
    ("ANIMS = {}", "body"),
])
def test_the_guard_refuses(src, why):
    with pytest.raises(ba.UnsafeBody, match=why):
        ba.check_source(src)


def test_extract_code():
    assert ba.extract_code("Here:\n```python\nx = 1\n```\nthanks") == "x = 1\n"
    assert ba.extract_code("x = 2") == "x = 2\n"


def test_author_keeps_the_best_round(tmp_path, monkeypatch):
    monkeypatch.setattr(ba, "BODIES_DIR", tmp_path / "_bodies")
    good = human_as_body()
    replies = iter(["```python\nimport os\n```", f"```python\n{good}```", f"```python\n{good}```"])
    scores = iter(['{"match": 7, "problems": ["arms short"]}', '{"match": 5, "problems": ["worse"]}'])

    def render(name, src, python, out):
        (out / name / "idle").mkdir(parents=True)
        for v in ba.VIEWS:
            (out / name / "idle" / f"stand_{v}.png").write_bytes(b"png")
        return True, ""

    monkeypatch.setattr(ba, "render", render)
    monkeypatch.setattr(ba.subprocess, "run", lambda *a, **k: type("P", (), {"returncode": 0})())
    out = ba.author("blob", "a blob", "python", rounds=3, call=lambda p: next(replies),
                    look=lambda p, imgs: next(scores), log=lambda m: None)
    assert out["ok"] and out["best_round"] == 2 and out["match"] == 7
    assert out["history"][0]["error"].startswith("the code was refused")
    assert (tmp_path / "_bodies" / "blob.py").read_text() == good
